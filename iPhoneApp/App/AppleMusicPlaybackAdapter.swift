#if os(iOS) && canImport(MusicKit)
import AVFAudio
import Combine
import Foundation
import MediaPlayer
import MusicKit
import MacBeatsCore

struct MobileAppleMusicResult: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let duration: TimeInterval?
    let artworkURL: URL?
}

enum MobileAppleMusicError: LocalizedError {
    case authorizationRequired, catalogSubscriptionRequired, emptyQuery, unknownSong, unavailableSong
    var errorDescription: String? {
        switch self {
        case .authorizationRequired: return "Connect Apple Music first to allow music access."
        case .catalogSubscriptionRequired: return "An Apple Music subscription with catalog playback is required."
        case .emptyQuery: return "Enter a song title or artist."
        case .unknownSong: return "Search again, then choose a song from the current results."
        case .unavailableSong: return "This song is not available for playback in the current account."
        }
    }
}

/// System observation is foreground-only. Background eligibility requires real
/// music played by this app. Neither path observes Spotify or YouTube Music.
@MainActor
final class AppleMusicPlaybackAdapter {
    private enum Mode { case system, owned }
    private enum SystemAPI { case musicKit, mediaPlayer }
    private(set) var status = "Connect Apple Music explicitly to request access."
    var statusString: String { status }
    var onPlaybackStateChange: (() -> Void)?
    var isUsingOwnedPlayer: Bool { mode == .owned }
    var canContinueInBackground: Bool {
        mode == .owned && playbackRequested && !interrupted && catalogAllowed &&
        MusicAuthorization.currentStatus == .authorized && owned.state.playbackStatus == .playing
    }

    private var mode = Mode.system
    private var systemAPI = SystemAPI.musicKit
    private lazy var system = SystemMusicPlayer.shared
    private lazy var library = MPMusicPlayerController.systemMusicPlayer
    private lazy var owned = ApplicationMusicPlayer.shared
    private var songs: [String: Song] = [:]
    private var catalogAllowed = false
    private var playbackRequested = false
    private var interrupted = false
    private var ownsAudioSession = false
    private var operation: UInt64 = 0
    private var searchOperation: UInt64 = 0
    private var observers: [NSObjectProtocol] = []
    private var subscriptionTask: Task<Void, Never>?
    private var ownedPlaybackObservation: AnyCancellable?

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] note in
                let raw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
                Task { @MainActor [weak self] in
                    if raw == AVAudioSession.InterruptionType.began.rawValue {
                        self?.pauseOwned(message: "Audio interrupted. Tap Play to resume.")
                    }
                }
            })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
            object: nil, queue: .main) { [weak self] note in
                let raw = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
                Task { @MainActor [weak self] in
                    if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                        self?.pauseOwned(message: "Audio output disconnected. Tap Play to resume.")
                    }
                }
            })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.mode == .owned else { return }
                    self.stopOwnedPlayback()
                    self.status = "Audio services restarted. Choose a song again."
                    self.onPlaybackStateChange?()
                }
            })
    }

    deinit {
        subscriptionTask?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// Only this method can display the music authorization prompt.
    func requestAccess() async -> Bool {
        guard await MusicAuthorization.request() == .authorized else {
            stopOwnedPlayback()
            status = "Music access is off. You can change it in iOS Settings."
            return false
        }
        observeSubscription()
        status = "Connected. Follow Music, or search and play in Mac Beats."
        return true
    }

    func selectSystemPlayer() {
        stopOwnedPlayback()
        mode = .system
        status = "Following Music while Mac Beats is open."
        onPlaybackStateChange?()
    }

    func search(query: String) async throws -> [MobileAppleMusicResult] {
        try requireAuthorization()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { throw MobileAppleMusicError.emptyQuery }
        searchOperation &+= 1
        let generation = searchOperation
        var request = MusicCatalogSearchRequest(term: String(term.prefix(240)), types: [Song.self])
        request.limit = 20
        let response = try await request.response()
        try Task.checkCancellation()
        try requireAuthorization()
        guard generation == searchOperation else { throw CancellationError() }
        let found = response.songs.filter { !$0.title.isEmpty && !$0.artistName.isEmpty }
        songs = Dictionary(found.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { _, latest in latest })
        status = found.isEmpty ? "No songs found. Try another title or artist." : "Choose a song to play in Mac Beats."
        return found.map { MobileAppleMusicResult(id: $0.id.rawValue, title: $0.title,
            artist: $0.artistName, duration: validDuration($0.duration),
            artworkURL: $0.artwork?.url(width: 512, height: 512)) }
    }

    /// Explicit song selection starts actual audio and can interrupt other music.
    func playCatalogItem(id: String) async throws {
        guard let song = songs[id] else { throw MobileAppleMusicError.unknownSong }
        guard song.playParameters != nil else { throw MobileAppleMusicError.unavailableSong }
        operation &+= 1
        let generation = operation
        try await requireSubscription()
        try Task.checkCancellation()
        guard generation == operation else { throw CancellationError() }
        mode = .owned
        playbackRequested = true
        interrupted = false
        observeOwnedPlaybackIfNeeded()
        owned.queue = ApplicationMusicPlayer.Queue(for: [song])
        do {
            try activateAudio()
            try await owned.play()
            guard generation == operation else {
                // A stop/source switch can happen while MusicKit starts audio.
                // Stop a late completion only if no newer owned play wants it.
                if !playbackRequested { owned.stop(); deactivateAudio() }
                throw CancellationError()
            }
            status = "Apple Music is playing in Mac Beats."
            onPlaybackStateChange?()
        } catch {
            if generation == operation {
                stopOwnedPlayback()
                status = "Apple Music couldn't play: \(error.localizedDescription)"
                onPlaybackStateChange?()
            }
            throw error
        }
    }

    func stopOwnedPlayback() {
        operation &+= 1
        if mode == .owned || playbackRequested { owned.stop() }
        playbackRequested = false
        interrupted = false
        deactivateAudio()
        if mode == .owned { status = "Mac Beats Apple Music playback stopped." }
    }

    /// Passive sampling never prompts for authorization or starts audio.
    func read() -> MobileSourceInput? {
        guard MusicAuthorization.currentStatus == .authorized else {
            if playbackRequested { stopOwnedPlayback() }
            status = "Apple Music permission is required."
            return nil
        }
        if mode == .owned {
            guard catalogAllowed, let entry = owned.queue.currentEntry, let track = track(entry) else {
                status = "Choose an Apple Music song to play in Mac Beats."
                return nil
            }
            guard [.playing, .paused, .stopped].contains(owned.state.playbackStatus), !interrupted else {
                status = "Apple Music is interrupted or seeking. Waiting for a stable sample."
                deactivateAudio()
                return nil
            }
            let playing = owned.state.playbackStatus == .playing && playbackRequested
            if !playing { deactivateAudio() }
            status = playing ? "Apple Music · playing in Mac Beats." : "Apple Music paused or stopped."
            return input(track, position: owned.playbackTime,
                rate: playing ? Double(owned.state.playbackRate) : 1, playing: playing,
                connection: "apple-music-owned", detail: "Apple Music played by Mac Beats")
        }
        return readSystem()
    }

    func playPause() async {
        guard MusicAuthorization.currentStatus == .authorized else { return }
        if mode == .system {
            if systemAPI == .mediaPlayer {
                if library.playbackState == .playing { library.pause() } else { library.play() }
            } else if system.state.playbackStatus == .playing { system.pause() }
            else {
                do { try await system.play() }
                catch { status = "Music couldn't resume: \(error.localizedDescription)" }
            }
            onPlaybackStateChange?()
            return
        }
        if owned.state.playbackStatus == .playing {
            operation &+= 1
            owned.pause()
            deactivateAudio()
            status = "Apple Music paused."
        } else {
            guard owned.queue.currentEntry != nil else { status = "Choose a song first."; return }
            operation &+= 1
            let generation = operation
            do {
                try await requireSubscription()
                try Task.checkCancellation()
                guard generation == operation else { return }
                playbackRequested = true
                interrupted = false
                try activateAudio()
                try await owned.play()
                guard generation == operation else {
                    if !playbackRequested { owned.stop(); deactivateAudio() }
                    return
                }
                status = "Apple Music is playing in Mac Beats."
            } catch {
                if generation == operation { pauseOwned(message: "Music couldn't resume: \(error.localizedDescription)") }
            }
        }
        onPlaybackStateChange?()
    }

    func seek(to position: Double) {
        guard MusicAuthorization.currentStatus == .authorized, position.isFinite, position >= 0 else { return }
        let bounded = min(position, read()?.track.duration ?? position)
        if mode == .owned { owned.playbackTime = bounded }
        else if systemAPI == .mediaPlayer { library.currentPlaybackTime = bounded }
        else { system.playbackTime = bounded }
        onPlaybackStateChange?()
    }

    private func readSystem() -> MobileSourceInput? {
        // A Music app item's metadata and clock come from the same API sample.
        // MusicKit's queue may not contain an item selected outside this app.
        if let item = library.nowPlayingItem, let title = item.title, !title.isEmpty,
           let artist = item.artist, !artist.isEmpty {
            let storeID = item.playbackStoreID
            let id = storeID.isEmpty || storeID == "0" ? "library:\(item.persistentID)" : storeID
            if id != "library:0" {
                guard [.playing, .paused, .stopped].contains(library.playbackState) else {
                    status = "Music is interrupted or seeking. Waiting for a stable sample."
                    return nil
                }
                let value = MobileTrack(id: id, title: title, artist: artist, album: item.albumTitle,
                    duration: validDuration(item.playbackDuration), service: .appleMusic)
                let playing = library.playbackState == .playing
                if let sample = input(value, position: library.currentPlaybackTime,
                    rate: playing ? Double(library.currentPlaybackRate) : 1, playing: playing,
                    connection: "apple-music-system-library", detail: "Music app · foreground connection") {
                    systemAPI = .mediaPlayer
                    status = playing ? "Apple Music · foreground connection." : "Apple Music paused or stopped."
                    return sample
                }
                status = "Waiting for a valid Music app playback clock."
                return nil
            }
        }
        guard let entry = system.queue.currentEntry, let value = track(entry),
              [.playing, .paused, .stopped].contains(system.state.playbackStatus) else {
            status = "No stable song is available. Start Music, or search in Mac Beats."
            return nil
        }
        let playing = system.state.playbackStatus == .playing
        systemAPI = .musicKit
        status = playing ? "Apple Music · foreground connection." : "Apple Music paused or stopped."
        return input(value, position: system.playbackTime,
            rate: playing ? Double(system.state.playbackRate) : 1, playing: playing,
            connection: "apple-music-system", detail: "MusicKit SystemMusicPlayer · foreground connection")
    }

    private func track(_ entry: MusicKit.MusicPlayer.Queue.Entry) -> MobileTrack? {
        guard let item = entry.item else { return nil }
        switch item {
        case .song(let song):
            return MobileTrack(id: song.id.rawValue, title: song.title, artist: song.artistName,
                album: song.albumTitle, duration: validDuration(song.duration),
                artworkURL: song.artwork?.url(width: 512, height: 512), service: .appleMusic)
        case .musicVideo(let video):
            return MobileTrack(id: video.id.rawValue, title: video.title, artist: video.artistName,
                duration: validDuration(video.duration),
                artworkURL: video.artwork?.url(width: 512, height: 512), service: .appleMusic)
        @unknown default: return nil
        }
    }

    private func input(_ track: MobileTrack, position: Double, rate: Double, playing: Bool,
                       connection: String, detail: String) -> MobileSourceInput? {
        guard position.isFinite, position >= 0, rate.isFinite, (0.1...4).contains(rate),
              !track.id.isEmpty, !track.title.isEmpty, !track.artist.isEmpty,
              track.duration.map({ position <= $0 + 1 }) ?? true else { return nil }
        return MobileSourceInput(track: track, position: position, rate: rate,
            isPlaying: playing, connectionID: connection, detail: detail)
    }

    private func validDuration(_ value: TimeInterval?) -> TimeInterval? {
        value.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private func requireAuthorization() throws {
        guard MusicAuthorization.currentStatus == .authorized else { throw MobileAppleMusicError.authorizationRequired }
    }

    private func requireSubscription() async throws {
        try requireAuthorization()
        let subscription = try await MusicSubscription.current
        try requireAuthorization()
        catalogAllowed = subscription.canPlayCatalogContent
        guard catalogAllowed else { throw MobileAppleMusicError.catalogSubscriptionRequired }
        observeSubscription()
    }

    private func observeSubscription() {
        guard subscriptionTask == nil else { return }
        subscriptionTask = Task { [weak self] in
            for await subscription in MusicSubscription.subscriptionUpdates {
                guard !Task.isCancelled, let self else { return }
                self.catalogAllowed = subscription.canPlayCatalogContent
                if !subscription.canPlayCatalogContent && self.playbackRequested {
                    self.stopOwnedPlayback()
                    self.status = "Apple Music catalog playback is no longer available."
                    self.onPlaybackStateChange?()
                }
            }
        }
    }

    private func observeOwnedPlaybackIfNeeded() {
        guard ownedPlaybackObservation == nil else { return }
        // Created only after explicit catalog playback. Control Center and
        // system-originated pause/resume must update background eligibility
        // even when the host has stopped its foreground sampling timer.
        ownedPlaybackObservation = owned.state.objectWillChange.sink { [weak self] _ in
            Task { @MainActor [weak self] in
                // objectWillChange precedes the mutation. Let MusicKit finish
                // publishing before the host reads its authoritative state.
                await Task.yield()
                guard let self, self.mode == .owned else { return }
                self.onPlaybackStateChange?()
            }
        }
    }

    private func activateAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        ownsAudioSession = true
    }

    private func deactivateAudio() {
        guard ownsAudioSession else { return }
        ownsAudioSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func pauseOwned(message: String) {
        guard mode == .owned && playbackRequested else { return }
        operation &+= 1
        owned.pause()
        interrupted = true
        deactivateAudio()
        status = message
        onPlaybackStateChange?()
    }
}
#endif
