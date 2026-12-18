import Foundation
import Combine
import MacBeatsCore

struct MobileSourceInput {
    let track: MobileTrack
    let position: Double
    let rate: Double
    let isPlaying: Bool
    let connectionID: String
    var timeline: MobileLyricsTimeline? = nil
    var timingOffset: Double = 0
    var detail: String = ""
    var canControl: Bool = true
    var canSeek: Bool = true
}

@MainActor
final class MobileAppModel: ObservableObject {
    @Published private(set) var state = MobileStudioState()
    @Published var showConnections = false
    @Published var spotifyClientID = ""
    #if os(iOS) && canImport(MusicKit)
    @Published var musicSearchQuery = ""
    @Published private(set) var musicResults: [MobileAppleMusicResult] = []
    @Published private(set) var musicSearchBusy = false
    private var musicSearchTask: Task<Void, Never>?
    private var musicSearchID = UUID()
    #endif
    let activity = MobileLiveActivityController()
    private enum Source { case demo, mac, appleMusic, spotify }
    private var source: Source = .demo
    private var session = MobileLyricSession()
    private var connectionID = ""
    private var sequence: UInt64 = 0
    private var timer: Timer?
    private var lastSampleUptime: TimeInterval = -.infinity
    private var foreground = false
    private var demoPosition: Double = 0.4
    private var demoUptime = ProcessInfo.processInfo.systemUptime
    private var demoPlaying = true
    private var timingOffset: Double = 0
    private var lookup: Task<Void, Never>?
    private var requestedTrack: MobileTrack?
    private var activityBusy = false
    private var pendingActivityRefresh = false
    private var activitySuspensionRequested = false
    private var lastActivityAttempt = -Double.infinity
    private var sourceSelection: UInt64 = 0
    private var activityObservation: AnyCancellable?
    private let engine: MobileLyricEngine
    #if os(macOS)
    private let macBridge = MacBridgePreviewAdapter()
    #endif
    #if os(iOS) && canImport(MusicKit)
    private let appleMusic = AppleMusicPlaybackAdapter()
    #endif
    #if os(iOS) && canImport(SpotifyiOS)
    private let spotify = SpotifyPlaybackAdapter()
    #endif

    init(automaticallyConnect: Bool = true, cacheDirectory: URL? = nil) {
        let base = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacBeatsMobile", isDirectory: true)
        engine = MobileLyricEngine(cacheDirectory: base.appendingPathComponent("Lyrics", isDirectory: true))
        activityObservation = activity.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.liveActivityStatus != self.activity.status else { return }
                self.state.liveActivityStatus = self.activity.status
            }
        }
        state.liveActivityStatus = activity.status
        #if os(iOS) && canImport(MusicKit)
        appleMusic.onPlaybackStateChange = { [weak self] in
            guard let self, self.source == .appleMusic else { return }
            self.sampleSource(); self.render(); self.publishActivity(force: true)
            self.configureTimer()
        }
        #endif
        guard automaticallyConnect else { return }
        spotifyClientID = UserDefaults.standard.string(forKey: MobileConnectionConfiguration.spotifyClientIDKey) ?? ""
        #if os(macOS)
        if CommandLine.arguments.contains("--demo") { useDemo() } else { useMac() }
        #else
        // No player access or network request until the user chooses a source.
        state.status = "Connect Apple Music or Spotify, or try the original demo."
        state.sourceName = "Not connected"
        state.connectionDetail = "Native YouTube Music is unsupported. Spotify needs your public Client ID. Full-display locked lyrics use iPhone StandBy."
        demoPlaying = false
        #endif
    }

    var actions: MobileStudioActions {
        MobileStudioActions(
            openLyricMode: { [weak self] in self?.state.fullScreenLyrics = true },
            closeLyricMode: { [weak self] in self?.state.fullScreenLyrics = false },
            setStyle: { [weak self] style in self?.state.style = style; self?.publishActivity() },
            seek: { [weak self] in self?.seek(to: $0) },
            playPause: { [weak self] in self?.playPause() },
            useDemo: { [weak self] in self?.useDemo() },
            useMac: { [weak self] in self?.useMac() },
            startLiveActivity: { [weak self] in self?.startActivity() },
            endLiveActivity: { [weak self] in
                guard let self else { return }
                Task { await self.activity.end(); self.state.liveActivityStatus = self.activity.status }
            },
            requestAppleMusic: { [weak self] in self?.connectAppleMusic() },
            openSetup: { [weak self] in
                #if os(iOS)
                self?.showConnections = true
                #endif
            })
    }

    func setForeground(_ active: Bool) {
        guard foreground != active else { return }
        foreground = active
        #if os(iOS) && canImport(SpotifyiOS)
        spotify.setForeground(active && source == .spotify)
        #endif
        if active {
            activitySuspensionRequested = false
            lastSampleUptime = -.infinity
            tick()
        } else if !canRunBackgroundPlayback {
            lookup?.cancel(); lookup = nil; requestedTrack = nil
            expireUnobservedActivity()
        }
        configureTimer()
    }

    private var canRunBackgroundPlayback: Bool {
        #if os(iOS) && canImport(MusicKit)
        return source == .appleMusic && appleMusic.canContinueInBackground
        #else
        return false
        #endif
    }

    private func configureTimer() {
        timer?.invalidate(); timer = nil
        guard foreground || canRunBackgroundPlayback else { expireUnobservedActivity(); return }
        activitySuspensionRequested = false
        // Background work exists only alongside real music owned by this app.
        // No silent audio or timer is used to observe other apps while locked.
        let interval = foreground ? 1.0 / 30.0 : 0.2
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func expireUnobservedActivity() {
        guard !foreground, !canRunBackgroundPlayback, activity.isActive, !activitySuspensionRequested else { return }
        activitySuspensionRequested = true
        Task {
            guard !foreground, !canRunBackgroundPlayback else { return }
            await activity.markStale()
            if !foreground { state.liveActivityStatus = activity.status }
        }
    }

    func open(url: URL) {
        #if os(iOS) && canImport(SpotifyiOS)
        if MobileConnectionConfiguration.isSpotifyCallback(url) {
            guard source == .spotify else { return }
            _ = spotify.receive(url: url)
            state.status = spotify.status
            return
        }
        #endif
        guard let route = MobileLyricRoute(url: url) else { return }
        // An old notification cannot bind old lyrics to a new recording.
        state.fullScreenLyrics = true
        guard let track = state.track,
              route.matches(track: .init(trackID: track.id, sessionID: session.sessionID)) else {
            state.status = "This activity belongs to an earlier session. Showing the current app session."
            return
        }
    }

    private func resetSource(_ newSource: Source) {
        sourceSelection &+= 1
        #if os(iOS) && canImport(MusicKit)
        if newSource != .appleMusic { appleMusic.stopOwnedPlayback() }
        #endif
        #if os(iOS) && canImport(SpotifyiOS)
        if newSource != .spotify { spotify.setForeground(false) }
        #endif
        lookup?.cancel(); lookup = nil; requestedTrack = nil
        source = newSource
        connectionID = ""; session.reset(); sequence = 0; timingOffset = 0
        state.track = nil; state.timeline = nil; state.position = 0; state.lyricPosition = nil
        state.isPlaying = false; state.canControl = false; state.canSeek = false; state.canStartLiveActivity = false
        if activity.isActive { Task { await activity.end() } }
        lastSampleUptime = -.infinity
    }

    private func useDemo() {
        resetSource(.demo)
        demoPosition = 0.4; demoUptime = ProcessInfo.processInfo.systemUptime; demoPlaying = true
        state.isDemo = true
        state.sourceName = "Original demo"
        state.status = "Authored test cues · silent demo, not a measured sync result."
        state.connectionDetail = "Original lyrics are bundled only to test layout, motion, seeking and Japanese text."
        sampleSource(); render()
    }

    private func useMac() {
        #if os(macOS)
        resetSource(.mac)
        state.isDemo = false
        state.sourceName = "Mac Chrome bridge"
        state.status = "Waiting for a fresh Chrome music session."
        state.connectionDetail = "Read-only preview of music.youtube.com, open.spotify.com or music.apple.com on this Mac. Native desktop player selection is not exported by this bridge."
        sampleSource(); render()
        #else
        state.status = "Mac-to-iPhone pairing is not implemented in this foundation. Choose Apple Music or the demo."
        #endif
    }

    private func connectAppleMusic() {
        #if os(iOS) && canImport(MusicKit)
        sourceSelection &+= 1
        let selection = sourceSelection
        Task {
            guard selection == sourceSelection else { return }
            let granted = await appleMusic.requestAccess()
            guard selection == sourceSelection else { return }
            guard granted else { state.status = appleMusic.status; return }
            appleMusic.selectSystemPlayer()
            resetSource(.appleMusic)
            state.isDemo = false; state.sourceName = "Apple Music"
            state.connectionDetail = "Following the Music app while Mac Beats is open. For ongoing locked updates, choose and play a catalog song inside Mac Beats."
            sampleSource(); render()
        }
        #else
        state.status = "Music permission is requested only by the iPhone/iPad app. This Mac preview uses the Chrome bridge or demo."
        #endif
    }

    private func tick() {
        guard foreground || canRunBackgroundPlayback else {
            timer?.invalidate(); timer = nil; expireUnobservedActivity(); return
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        if uptime - lastSampleUptime >= 0.5 {
            lastSampleUptime = uptime
            sampleSource()
        }
        if foreground { render() }
        publishActivity()
        if !foreground && !canRunBackgroundPlayback { timer?.invalidate(); timer = nil; expireUnobservedActivity() }
    }

    private func sampleSource() {
        var next = state
        let input: MobileSourceInput?
        switch source {
        case .demo:
            // A new iOS launch has no source until the user selects Demo.
            guard state.isDemo else { return }
            let elapsed = demoPlaying ? max(0, ProcessInfo.processInfo.systemUptime - demoUptime) : 0
            let position = min(48, demoPosition + elapsed)
            if position >= 48 { demoPlaying = false; demoPosition = 48 }
            input = MobileSourceInput(track: MobileDemo.track, position: position, rate: 1,
                isPlaying: demoPlaying, connectionID: "demo", timeline: MobileDemo.timeline)
        case .mac:
            #if os(macOS)
            input = macBridge.read()
            if input == nil { next.status = macBridge.status }
            #else
            input = nil
            #endif
        case .appleMusic:
            #if os(iOS) && canImport(MusicKit)
            input = appleMusic.read()
            next.status = appleMusic.status
            #else
            input = nil
            #endif
        case .spotify:
            #if os(iOS) && canImport(SpotifyiOS)
            input = spotify.read()
            next.status = spotify.status
            #else
            input = nil
            #endif
        }
        guard let input else {
            session.reset(); connectionID = ""; requestedTrack = nil
            lookup?.cancel(); lookup = nil
            next.track = nil; next.timeline = nil; next.isPlaying = false
            next.canControl = false; next.canSeek = false; next.canStartLiveActivity = false
            next.position = 0; next.lyricPosition = nil
            if next != state { state = next }
            if activity.isActive { Task { await activity.end() } }
            return
        }
        if connectionID != input.connectionID {
            session.reset(); sequence = 0; connectionID = input.connectionID
            lookup?.cancel(); lookup = nil; requestedTrack = nil
        }
        sequence &+= 1
        let sample = MobilePlaybackState(track: input.track, position: input.position, sampledAt: Date(),
            rate: input.rate, isPlaying: input.isPlaying, sessionID: session.sessionID, sequence: sequence)
        guard session.applyPlayback(sample) else { return }
        timingOffset = input.timingOffset
        next.track = input.track; next.isPlaying = input.isPlaying
        next.canControl = source != .mac && input.canControl
        next.canSeek = source != .mac && input.canSeek
        #if os(iOS)
        next.canStartLiveActivity = (input.track.duration ?? 0) > 0
        #endif
        if let timeline = input.timeline {
            if session.timeline != timeline { _ = session.applyTimeline(timeline, sessionID: session.sessionID) }
        } else if (source == .appleMusic || source == .spotify) && requestedTrack != input.track {
            requestLyrics(for: input.track)
            next.status = "Finding recording-matched lyrics…"
        } else if source == .mac {
            // An expired/mismatched publication must not leave its previous
            // timeline stuck on screen even if playback is still fresh.
            session.reset(sessionID: session.sessionID)
            _ = session.applyPlayback(sample)
        }
        next.timeline = session.timeline
        if source == .mac {
            next.status = session.timeline == nil ? "Fresh playback connected; waiting for matching Mac Beats lyrics." : "Live Chrome recording and approved Mac Beats lyric timeline. Read-only preview."
        }
        if next != state { state = next }
    }

    private func render() {
        guard let playback = session.playback,
              let position = playback.interpolatedPosition() else {
            if state.isPlaying { state.isPlaying = false }
            return
        }
        let cue = position + timingOffset
        guard state.position != position || state.lyricPosition != cue || state.isPlaying != playback.isPlaying else { return }
        var next = state
        next.position = position
        next.lyricPosition = cue
        next.isPlaying = playback.isPlaying
        // Timeline only changes on a verified source/lookup result. Avoid
        // republishing an unchanged paused/empty scene thirty times a second.
        state = next
    }

    private func requestLyrics(for track: MobileTrack) {
        lookup?.cancel(); requestedTrack = track
        let expectedSession = session.sessionID
        lookup = Task { [weak self, engine] in
            do {
                let timeline = try await engine.lookup(for: track)
                guard !Task.isCancelled, let self,
                      self.session.sessionID == expectedSession,
                      self.session.playback?.track == track else { return }
                if let timeline, self.session.applyTimeline(timeline, sessionID: expectedSession) {
                    self.state.timeline = timeline
                    self.state.status = "Lyrics from \(timeline.source). Timing labels describe the supplied cues."
                } else { self.state.status = "No verified lyrics found for this recording." }
            } catch {
                guard !Task.isCancelled, let self, self.session.sessionID == expectedSession else { return }
                self.state.status = "Lyrics unavailable: \(error.localizedDescription)"
            }
        }
    }

    private func playPause() {
        if source == .demo {
            let elapsed = demoPlaying ? max(0, ProcessInfo.processInfo.systemUptime - demoUptime) : 0
            demoPosition = min(48, demoPosition + elapsed)
            if demoPosition >= 48 { demoPosition = 0.4 }
            demoPlaying.toggle(); demoUptime = ProcessInfo.processInfo.systemUptime
            sampleSource(); render(); publishActivity(force: true)
        }
        #if os(iOS) && canImport(MusicKit)
        if source == .appleMusic {
            let selection = sourceSelection, identity = session.sessionID, track = session.playback?.track
            Task {
                guard source == .appleMusic, sourceSelection == selection,
                      session.sessionID == identity, session.playback?.track == track else { return }
                await appleMusic.playPause()
                guard source == .appleMusic, sourceSelection == selection else { return }
                sampleSource(); render(); publishActivity(force: true)
            }
        }
        #endif
        #if os(iOS) && canImport(SpotifyiOS)
        if source == .spotify { spotify.playPause(); sampleSource(); render() }
        #endif
    }

    private func seek(to position: Double) {
        guard position.isFinite, state.canSeek, let duration = state.track?.duration else { return }
        let target = min(duration, max(0, position))
        if source == .demo { demoPosition = target; demoUptime = ProcessInfo.processInfo.systemUptime }
        #if os(iOS) && canImport(MusicKit)
        if source == .appleMusic { appleMusic.seek(to: target) }
        #endif
        #if os(iOS) && canImport(SpotifyiOS)
        if source == .spotify { spotify.seek(to: target) }
        #endif
        sampleSource(); render(); publishActivity(force: true)
    }

    private func snapshot() -> MobileActivitySnapshot? {
        guard let playback = session.playback, let duration = playback.track.duration, duration > 0,
              let position = playback.interpolatedPosition() else { return nil }
        let timeline = session.timeline
        let cue = position + timingOffset
        let index = timeline?.activeLineIndex(at: cue)
        let line = index.flatMap { timeline?.lines[$0] }
        let wordIndex = index.flatMap { timeline?.activeWordIndex(in: $0, at: cue) }
        let word = wordIndex.flatMap { line?.words[$0].text }
        let next = index.flatMap { row -> String? in
            guard let lines = timeline?.lines, lines.indices.contains(row + 1) else { return nil }
            return lines[row + 1].text
        }
        return MobileActivitySnapshot(sessionID: session.sessionID.uuidString, trackID: playback.track.id,
            title: playback.track.title, artist: playback.track.artist,
            currentLine: playback.isPlaying ? (line?.text ?? "") : "", currentWord: playback.isPlaying ? word : nil,
            nextLine: playback.isPlaying ? next : nil, source: timeline?.source ?? "Lyrics unavailable",
            timing: timeline?.timingQuality.displayName ?? "No timing", sampledPosition: position,
            duration: duration, isPlaying: playback.isPlaying, style: state.style.rawValue,
            wordTexts: playback.isPlaying && wordIndex != nil ? line?.words.map(\.text) : nil,
            currentWordIndex: playback.isPlaying ? wordIndex : nil)
    }

    private func startActivity() {
        guard snapshot() != nil, let track = session.playback?.track else { return }
        let selection = sourceSelection, identity = session.sessionID
        Task {
            guard foreground, sourceSelection == selection, session.sessionID == identity,
                  session.playback?.track == track, let current = snapshot() else { return }
            await activity.start(snapshot: current)
            state.liveActivityStatus = activity.status
        }
    }

    private func publishActivity(force: Bool = false) {
        if activityBusy {
            if force { pendingActivityRefresh = true }
            return
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        guard activity.isActive, force || uptime - lastActivityAttempt >= 0.1,
              snapshot() != nil, let track = session.playback?.track else { return }
        lastActivityAttempt = uptime
        let selection = sourceSelection, identity = session.sessionID
        activityBusy = true
        Task {
            defer {
                activityBusy = false
                if pendingActivityRefresh {
                    pendingActivityRefresh = false
                    publishActivity(force: true)
                }
            }
            // An old queued request must not update or end a card created for
            // a newly selected source/recording. Re-sample the cue after dispatch.
            guard sourceSelection == selection, session.sessionID == identity,
                  session.playback?.track == track,
                  foreground || canRunBackgroundPlayback, let current = snapshot() else { return }
            let backgroundPlayback = canRunBackgroundPlayback
            await activity.update(snapshot: current, allowBackgroundPlayback: backgroundPlayback,
                                  includeWordChanges: foreground || backgroundPlayback,
                                  sourceObservationUptime: session.playback?.receivedUptime)
            if state.liveActivityStatus != activity.status { state.liveActivityStatus = activity.status }
        }
    }

    func connectSpotify() {
        guard let valid = MobileConnectionConfiguration.clientID(spotifyClientID) else {
            state.status = "Enter the public Spotify Client ID from your developer dashboard."
            return
        }
        #if os(iOS) && canImport(SpotifyiOS)
        guard spotify.isInstalled else {
            state.status = "Install Spotify and sign in before connecting."
            return
        }
        UserDefaults.standard.set(valid, forKey: MobileConnectionConfiguration.spotifyClientIDKey)
        resetSource(.spotify)
        state.isDemo = false; state.sourceName = "Spotify app"
        state.connectionDetail = "Official Spotify App Remote. Connecting opens Spotify and may resume its last song. The connection pauses when Mac Beats is inactive."
        spotify.setForeground(foreground)
        spotify.connect(clientID: valid)
        state.status = spotify.status
        #else
        state.status = "Spotify's native connection is available in the iPhone/iPad target."
        #endif
    }

    func disconnectSpotify() {
        #if os(iOS) && canImport(SpotifyiOS)
        spotify.disconnect(clearAuthorization: true)
        if source == .spotify {
            resetSource(.demo)
            state.isDemo = false; state.sourceName = "Not connected"; state.status = "Spotify disconnected."
        }
        #endif
    }

    func followAppleMusic() { connectAppleMusic() }

    #if os(iOS) && canImport(MusicKit)
    func searchAppleMusic() {
        musicSearchTask?.cancel()
        let query = musicSearchQuery
        let requestID = UUID()
        musicSearchID = requestID
        musicSearchBusy = true
        musicSearchTask = Task {
            defer { if musicSearchID == requestID { musicSearchBusy = false } }
            guard !Task.isCancelled, musicSearchID == requestID else { return }
            guard await appleMusic.requestAccess() else { state.status = appleMusic.status; return }
            do {
                let results = try await appleMusic.search(query: query)
                guard !Task.isCancelled, musicSearchID == requestID else { return }
                musicResults = results; state.status = appleMusic.status
            } catch {
                guard !Task.isCancelled, musicSearchID == requestID else { return }
                state.status = error.localizedDescription
            }
        }
    }

    func playAppleMusic(id: String) {
        sourceSelection &+= 1
        let selection = sourceSelection
        Task {
            guard selection == sourceSelection else { return }
            do {
                try await appleMusic.playCatalogItem(id: id)
                guard selection == sourceSelection else { return }
                resetSource(.appleMusic)
                state.isDemo = false; state.sourceName = "Apple Music in Mac Beats"
                state.connectionDetail = "Actual Apple Music playback owned by Mac Beats. Background lyric updates run only while this audio is playing; system limits still apply to Live Activities."
                lastSampleUptime = -.infinity
                sampleSource(); render(); configureTimer()
                showConnections = false
            } catch {
                guard selection == sourceSelection else { return }
                state.status = error.localizedDescription
            }
        }
    }
    #endif
}
