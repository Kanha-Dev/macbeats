#if os(iOS) && canImport(SpotifyiOS)
import Foundation
import UIKit
import MacBeatsCore
@preconcurrency import SpotifyiOS

/// Spotify's official App Remote SDK. The app disconnects on inactivity as
/// required by its documented lifecycle; it is not a background observer.
@MainActor
final class SpotifyPlaybackAdapter: NSObject {
    private(set) var status = "Configure a Spotify Client ID, then connect."
    private var remote: SPTAppRemote?
    private var delegateProxy: SpotifyDelegateProxy?
    private var delegateGeneration = UUID()
    // Kept only in memory, never in preferences or the transferable project.
    private var accessToken: String?
    var isInstalled: Bool { UIApplication.shared.canOpenURL(URL(string: "spotify:")!) }
    private var configuredClientID = ""
    private var authorization: MobileSpotifyAuthorizationAttempt?
    private var foreground = false
    private var connecting = false
    private var connectionID = UUID()
    private var sequence: UInt64 = 0
    private var stateRevision: UInt64 = 0
    private var sample: MobilePlaybackState?
    private var canSeek = false
    private var pollID: UUID?
    private var pollStarted = -Double.infinity

    func connect(clientID: String) {
        guard let valid = MobileConnectionConfiguration.clientID(clientID) else {
            status = "Enter the public 32-character Spotify Client ID. Never enter a client secret."
            return
        }
        guard foreground else { status = "Open Mac Beats before connecting Spotify."; return }
        guard isInstalled else {
            status = "Install Spotify on this iPhone or iPad, sign in, then connect again."
            return
        }
        disconnect(clearAuthorization: true)
        configuredClientID = valid
        let configuration = SPTConfiguration(clientID: valid, redirectURL: MobileConnectionConfiguration.spotifyRedirectURL)
        let created = SPTAppRemote(configuration: configuration, logLevel: .none)
        remote = created
        authorization = .init(clientID: valid, startedAt: Date(), startedUptime: ProcessInfo.processInfo.systemUptime)
        status = "Continue in Spotify, then return here. Spotify may resume the last song."
        created.authorizeAndPlayURI("", completionHandler: { [weak self, weak created] canAuthorize in
            Task { @MainActor in
                guard let self, let created, self.remote === created else { return }
                if !canAuthorize {
                    self.authorization = nil
                    self.status = "Spotify couldn't open. Check its installation and your registered callback."
                }
            }
        })
    }

    @discardableResult
    func receive(url: URL) -> Bool {
        guard let remote, let attempt = authorization,
              attempt.accepts(url, configuredClientID: configuredClientID),
              let parameters = remote.authorizationParameters(from: url) else { return false }
        // Single use and bounded to an explicit recent user action. The SDK's
        // app-to-app auth does not expose a PKCE/state contract to invent here.
        authorization = nil
        if let token = parameters[SPTAppRemoteAccessTokenKey],
           (16...4_096).contains(token.utf8.count),
           !token.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
            accessToken = token
            status = "Spotify authorized. Connecting to the app…"
            if foreground { beginRemoteConnection() }
            return true
        }
        status = "Spotify authorization was cancelled or failed. Check the Client ID, callback and allowed test user."
        return true
    }

    func setForeground(_ active: Bool) {
        foreground = active
        if active {
            if remote?.isConnected != true, !connecting, accessToken != nil {
                beginRemoteConnection()
            }
        } else {
            // An app-to-app authorization callback may still be returning.
            // Preserve its authorizer, but invalidate all playback delegates.
            invalidateRemote(preserveAuthorizer: authorization != nil)
            status = "Spotify connection pauses when Mac Beats is inactive. Reopen Mac Beats to refresh."
        }
    }

    func disconnect(clearAuthorization: Bool = false) {
        if clearAuthorization {
            authorization = nil; accessToken = nil; configuredClientID = ""
            remote?.connectionParameters.accessToken = nil
        }
        invalidateRemote(preserveAuthorizer: !clearAuthorization && authorization != nil)
        status = "Spotify disconnected."
    }

    private func invalidateRemote(preserveAuthorizer: Bool) {
        // Invalidate before SDK calls: even an immediate disconnect callback
        // cannot mutate the next connection's state.
        delegateGeneration = UUID()
        connecting = false; sample = nil; canSeek = false; pollID = nil
        sequence = 0; stateRevision &+= 1; connectionID = UUID()
        delegateProxy = nil
        remote?.playerAPI?.delegate = nil
        remote?.delegate = nil
        remote?.disconnect()
        if !preserveAuthorizer { remote = nil }
    }

    private func beginRemoteConnection() {
        guard foreground, let token = accessToken,
              MobileConnectionConfiguration.clientID(configuredClientID) != nil else { return }
        invalidateRemote(preserveAuthorizer: false)
        let configuration = SPTConfiguration(clientID: configuredClientID,
            redirectURL: MobileConnectionConfiguration.spotifyRedirectURL)
        // A new SDK object prevents a late callback from the preceding SDK
        // connection being mistaken for an event belonging to this attempt.
        let created = SPTAppRemote(configuration: configuration, logLevel: .none)
        let generation = UUID()
        let proxy = SpotifyDelegateProxy(parent: self, remote: created, generation: generation)
        delegateGeneration = generation
        remote = created
        delegateProxy = proxy
        created.delegate = proxy
        created.connectionParameters.accessToken = token
        connecting = true
        created.connect()
    }

    private func accepts(_ source: SPTAppRemote, generation: UUID) -> Bool {
        foreground && remote === source && delegateGeneration == generation && delegateProxy != nil
    }

    func read() -> MobileSourceInput? {
        guard foreground, remote?.isConnected == true else { return nil }
        refreshPlayerState()
        guard let sample, let position = sample.interpolatedPosition() else { return nil }
        return MobileSourceInput(track: sample.track, position: position, rate: sample.rate,
            isPlaying: sample.isPlaying, connectionID: "spotify-native:\(connectionID)",
            detail: "Spotify App Remote · foreground only", canControl: true, canSeek: canSeek)
    }

    func playPause() {
        guard foreground, let remote, remote.isConnected, let api = remote.playerAPI, let sample else { return }
        let callback: SPTAppRemoteCallback = { [weak self, weak remote] _, error in
            Task { @MainActor in
                guard let self, let remote, self.remote === remote else { return }
                if error != nil { self.status = "Spotify couldn't change playback. Reconnect or use the Spotify app." }
                self.refreshPlayerState()
            }
        }
        if sample.isPlaying { api.pause(callback) } else { api.resume(callback) }
    }

    func seek(to position: Double) {
        guard foreground, let remote, remote.isConnected, canSeek, position.isFinite,
              let duration = sample?.track.duration else { return }
        let target = min(duration, max(0, position))
        remote.playerAPI?.seek(toPosition: Int(target * 1_000), callback: { [weak self, weak remote] _, error in
            Task { @MainActor in
                guard let self, let remote, self.remote === remote else { return }
                if error != nil { self.status = "Spotify didn't allow seeking for this song." }
                self.refreshPlayerState()
            }
        })
    }

    private func refreshPlayerState() {
        guard foreground, let remote, remote.isConnected, let api = remote.playerAPI else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard pollID == nil || now - pollStarted > 2 else { return }
        guard let proxy = delegateProxy else { return }
        let request = UUID(), revision = stateRevision
        let generation = delegateGeneration
        let receivedEventRevision = proxy.stateRevisionSnapshot()
        pollID = request; pollStarted = now
        api.getPlayerState { [weak self, weak remote] result, error in
            Task { @MainActor in
                guard let self, let remote, self.remote === remote, self.foreground,
                      self.pollID == request else { return }
                self.pollID = nil
                // A seek/track event received after this request wins over a
                // potentially older in-flight poll response.
                guard self.accepts(remote, generation: generation),
                      self.delegateProxy === proxy,
                      proxy.stateRevisionSnapshot() == receivedEventRevision,
                      self.stateRevision == revision else { return }
                guard error == nil, let state = result as? SPTAppRemotePlayerState else {
                    self.status = "Waiting for a fresh Spotify playback sample."
                    return
                }
                self.consume(state)
            }
        }
    }

    private func consume(_ state: SPTAppRemotePlayerState) {
        guard foreground, remote?.isConnected == true else { return }
        stateRevision &+= 1
        let item = state.track
        guard !item.isAdvertisement, !item.isEpisode, !item.isPodcast,
              item.uri.hasPrefix("spotify:track:"), !item.name.isEmpty, !item.artist.name.isEmpty,
              item.duration > 0, item.duration <= 86_400_000,
              state.playbackPosition >= 0 else {
            sample = nil; canSeek = false
            status = "Spotify ads, podcasts and unavailable tracks don't show lyrics."
            return
        }
        let duration = Double(item.duration) / 1_000
        let position = Double(state.playbackPosition) / 1_000
        let rate = state.isPaused ? 1 : Double(state.playbackSpeed)
        guard position <= duration + 2, rate.isFinite, (0.1...4).contains(rate) else {
            sample = nil; canSeek = false; return
        }
        let track = MobileTrack(id: item.uri, title: item.name, artist: item.artist.name,
            album: item.album.name, duration: duration, service: .spotify)
        sequence &+= 1
        sample = MobilePlaybackState(track: track, position: position, sampledAt: Date(), rate: rate,
            isPlaying: !state.isPaused, sessionID: connectionID, sequence: sequence)
        canSeek = state.playbackRestrictions.canSeek
        status = "Spotify connected · native playback clock while Mac Beats is open."
    }

    fileprivate func didEstablish(_ appRemote: SPTAppRemote, generation: UUID) {
        guard accepts(appRemote, generation: generation) else { return }
        connecting = false
        connectionID = UUID(); sequence = 0; sample = nil; stateRevision &+= 1
        appRemote.playerAPI?.delegate = delegateProxy
        // Polling provides a fresh snapshot; subscribed events use the proxy's
        // separate receipt revision even while their MainActor task is queued.
        appRemote.playerAPI?.subscribe(toPlayerState: nil)
        refreshPlayerState()
    }

    fileprivate func didFail(_ appRemote: SPTAppRemote, generation: UUID) {
        guard accepts(appRemote, generation: generation) else { return }
        connecting = false; sample = nil; canSeek = false; pollID = nil
        status = "Spotify connection failed. Check Client ID, allowed user and redirect; then reconnect."
    }

    fileprivate func didDisconnect(_ appRemote: SPTAppRemote, generation: UUID) {
        guard accepts(appRemote, generation: generation) else { return }
        connecting = false; sample = nil; canSeek = false; pollID = nil
        status = "Spotify disconnected. Use Connect to return to Spotify."
    }

    fileprivate func didReceive(_ state: SPTAppRemotePlayerState, remote: SPTAppRemote,
                                generation: UUID, eventRevision: UInt64) {
        guard accepts(remote, generation: generation),
              delegateProxy?.stateRevisionSnapshot() == eventRevision else { return }
        consume(state)
    }
}

/// SDK protocols are nonisolated. Hop into the owner's MainActor explicitly;
/// retain this proxy for exactly one SDK object and one connection generation.
private final class SpotifyDelegateProxy: NSObject, SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
    private weak var parent: SpotifyPlaybackAdapter?
    private weak var remote: SPTAppRemote?
    private let generation: UUID
    private let revisionLock = NSLock()
    private var eventRevision: UInt64 = 0

    init(parent: SpotifyPlaybackAdapter, remote: SPTAppRemote, generation: UUID) {
        self.parent = parent
        self.remote = remote
        self.generation = generation
        super.init()
    }

    func stateRevisionSnapshot() -> UInt64 {
        revisionLock.lock()
        defer { revisionLock.unlock() }
        return eventRevision
    }

    private func advanceStateRevision() -> UInt64 {
        revisionLock.lock()
        defer { revisionLock.unlock() }
        eventRevision &+= 1
        return eventRevision
    }

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        guard appRemote === remote else { return }
        let parent = parent, generation = generation
        Task { @MainActor [weak parent, weak appRemote] in
            guard let appRemote else { return }
            parent?.didEstablish(appRemote, generation: generation)
        }
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        guard appRemote === remote else { return }
        let parent = parent, generation = generation
        Task { @MainActor [weak parent, weak appRemote] in
            guard let appRemote else { return }
            parent?.didFail(appRemote, generation: generation)
        }
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        guard appRemote === remote else { return }
        let parent = parent, generation = generation
        Task { @MainActor [weak parent, weak appRemote] in
            guard let appRemote else { return }
            parent?.didDisconnect(appRemote, generation: generation)
        }
    }

    func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let revision = advanceStateRevision()
        let parent = parent, remote = remote, generation = generation
        Task { @MainActor [weak parent, weak remote] in
            guard let remote else { return }
            parent?.didReceive(playerState, remote: remote, generation: generation, eventRevision: revision)
        }
    }
}
#endif
