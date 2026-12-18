import AppKit
import Carbon
import CryptoKit

/// Source identity is independent of service: the native and browser clocks may
/// both exist, and commands must return to the exact player that supplied one.
enum MusicPlaybackSource: String, CaseIterable, Codable, Sendable {
    case youtubeMusicChrome = "youtube-music-chrome"
    case spotifyChrome = "spotify-chrome"
    case appleMusicChrome = "apple-music-chrome"
    case youtubeMusicSafari = "youtube-music-safari"
    case spotifySafari = "spotify-safari"
    case appleMusicSafari = "apple-music-safari"
    case spotifyApp = "spotify-app"
    case appleMusicApp = "apple-music-app"

    static let nativeSources: [Self] = [.spotifyApp, .appleMusicApp]
    var isNative: Bool { Self.nativeSources.contains(self) }
    var isBrowser: Bool { !isNative }
    var isSafari: Bool { [.youtubeMusicSafari, .spotifySafari, .appleMusicSafari].contains(self) }
    var browserName: String { isSafari ? "Safari" : "Chrome" }
    var serviceName: String {
        switch self {
        case .youtubeMusicChrome, .youtubeMusicSafari: return "YouTube Music"
        case .spotifyChrome, .spotifySafari, .spotifyApp: return "Spotify"
        case .appleMusicChrome, .appleMusicSafari, .appleMusicApp: return "Apple Music"
        }
    }
    var displayName: String {
        switch self {
        case .youtubeMusicChrome, .youtubeMusicSafari: return "YouTube Music · " + browserName
        case .spotifyChrome, .appleMusicChrome, .spotifySafari, .appleMusicSafari: return serviceName + " web · " + browserName
        case .spotifyApp, .appleMusicApp: return serviceName + " app"
        }
    }
    var bundleIdentifier: String {
        switch self {
        case .spotifyApp: return "com.spotify.client"
        case .appleMusicApp: return "com.apple.Music"
        case .youtubeMusicSafari, .spotifySafari, .appleMusicSafari: return "com.apple.Safari"
        default: return "com.google.Chrome"
        }
    }
}

enum NativeMusicAccess: String, Sendable { case allowed, needsPermission, denied, unavailable }

struct NativeMusicPlayerStatus: Sendable, Equatable {
    var isInstalled = false
    var isRunning = false
    var access: NativeMusicAccess = .unavailable
    var isResponding = false
    var message = "Checking app"
    var isConnected: Bool { isRunning && access == .allowed && isResponding }
    var needsAccess: Bool { isRunning && (access == .needsPermission || access == .denied) }
}

struct NativePlayerProcess: Sendable, Equatable {
    let pid: pid_t
    let launchStamp: Double
}

enum NativePlayerState: String, Sendable { case playing, paused, stopped, seeking }

struct NativePlayerReading: Sendable {
    let state: NativePlayerState
    let rawIdentifier: String
    let title: String
    let artist: String
    let album: String?
    let artworkURL: String?
    /// Spotify's scripting duration is milliseconds despite its old dictionary
    /// description; Music's track duration and both positions are seconds.
    let rawDuration: Double?
    let position: Double
    let sampledAt: Double
    let sampledUptime: Double

    func duration(for source: MusicPlaybackSource) -> Double? {
        guard let rawDuration, rawDuration.isFinite, rawDuration > 0 else { return nil }
        let seconds = source == .spotifyApp ? rawDuration / 1_000 : rawDuration
        return seconds <= 86_400 ? seconds : nil
    }
    var isUsable: Bool {
        state != .stopped && !rawIdentifier.isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && position.isFinite && position >= 0 && sampledAt.isFinite && sampledUptime.isFinite
    }
    var isAdvertisement: Bool { rawIdentifier.lowercased().hasPrefix("spotify:ad:") }
}

enum NativeMusicPlayerError: LocalizedError {
    case unavailable, permission, stale, stopped, invalidCommand, event(Int32)
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Open the music app first"
        case .permission: return "Allow Mac Beats to control this app in Setup"
        case .stale: return "The song changed; try the control again"
        case .stopped: return "No current song is playing"
        case .invalidCommand: return "This playback command is unavailable"
        case .event(let code): return "The music app did not respond (\(code))"
        }
    }
}

/// The real implementation uses fixed public scripting-dictionary events.
/// Fixtures replace this boundary without launching or controlling any app.
protocol NativeMusicPlayerBackend: AnyObject {
    func isInstalled(_ source: MusicPlaybackSource) -> Bool
    func process(_ source: MusicPlaybackSource) -> NativePlayerProcess?
    func access(_ source: MusicPlaybackSource, process: NativePlayerProcess, request: Bool) -> NativeMusicAccess
    func read(_ source: MusicPlaybackSource, process: NativePlayerProcess) throws -> NativePlayerReading
    func perform(_ source: MusicPlaybackSource, process: NativePlayerProcess, action: String, position: Double?) throws
}

private struct NativePlayerSession {
    let process: NativePlayerProcess
    let id: String
    var sequence = 0
    var identifier = ""
    var revision = 0
    var previousState: NativePlayerState = .stopped
    var playbackStartedAt: Double?
    var clockAnchor: NativePlayerClockAnchor?
}

private struct NativePlayerClockAnchor {
    let position: Double
    let sampledAt: Double
    let sampledUptime: Double
}

/// Queue-confined polling and command validation. No work here runs on MainActor.
final class NativeMusicPlayerEngine: @unchecked Sendable {
    private let backend: NativeMusicPlayerBackend
    private let clock: () -> (wall: Double, uptime: Double)
    private var sessions: [MusicPlaybackSource: NativePlayerSession] = [:]
    init(backend: NativeMusicPlayerBackend,
         clock: @escaping () -> (wall: Double, uptime: Double) = { (Date().timeIntervalSince1970, ProcessInfo.processInfo.systemUptime) }) {
        self.backend = backend; self.clock = clock
    }

    func poll() -> ([ChromePlaybackSnapshot], [MusicPlaybackSource: NativeMusicPlayerStatus]) {
        var snapshots: [ChromePlaybackSnapshot] = []
        var statuses: [MusicPlaybackSource: NativeMusicPlayerStatus] = [:]
        for source in MusicPlaybackSource.nativeSources {
            var status = NativeMusicPlayerStatus()
            status.isInstalled = backend.isInstalled(source)
            guard let process = backend.process(source) else {
                sessions.removeValue(forKey: source)
                status.message = status.isInstalled ? "Open \(source.serviceName) to connect" : "App is not installed"
                statuses[source] = status; continue
            }
            status.isInstalled = true; status.isRunning = true
            if sessions[source]?.process != process { sessions[source] = NativePlayerSession(process: process, id: UUID().uuidString) }
            status.access = backend.access(source, process: process, request: false)
            guard status.access == .allowed else {
                retireClock(for: source)
                status.message = status.access == .denied ? "Automation permission denied" : status.access == .needsPermission ? "Allow app access in Setup" : "App is not available"
                statuses[source] = status; continue
            }
            do {
                let reading = try backend.read(source, process: process)
                guard backend.process(source) == process else { throw NativeMusicPlayerError.stale }
                status.isResponding = true
                if let snapshot = snapshot(source, process: process, reading: reading) {
                    snapshots.append(snapshot)
                    status.message = snapshot.buffering ? "Connected · buffering" : reading.state == .paused ? "Connected · paused" : "Connected · playing"
                } else { status.message = "Connected · no current song" }
            } catch {
                retireClock(for: source)
                status.message = error.localizedDescription
                if case NativeMusicPlayerError.permission = error { status.access = .denied }
            }
            statuses[source] = status
        }
        return (snapshots, statuses)
    }

    func requestAccess(_ source: MusicPlaybackSource) -> NativeMusicAccess {
        guard source.isNative, let process = backend.process(source) else { return .unavailable }
        return backend.access(source, process: process, request: true)
    }

    func send(action: String, value: Double?, expected: ChromePlaybackSnapshot) throws {
        guard let source = MusicPlaybackSource(rawValue: expected.source), source.isNative,
              expected.isFresh(), !expected.isAdvertisement, expected.nativeConnectionClosed != true,
              let process = backend.process(source), let session = sessions[source],
              session.process == process, session.id == expected.nativeSessionID else { throw NativeMusicPlayerError.stale }
        guard backend.access(source, process: process, request: false) == .allowed else { throw NativeMusicPlayerError.permission }
        let current = try backend.read(source, process: process)
        guard current.isUsable, !current.isAdvertisement else { throw NativeMusicPlayerError.stopped }
        guard mediaIdentifier(source, current.rawIdentifier) == expected.mediaId,
              backend.process(source) == process else { throw NativeMusicPlayerError.stale }
        var position: Double?
        switch action {
        case "playPause", "next", "previous": break
        case "seekTo", "seekOffset":
            guard let value, value.isFinite, let duration = current.duration(for: source), duration > 0 else { throw NativeMusicPlayerError.invalidCommand }
            position = min(duration, max(0, action == "seekOffset" ? current.position + value : value))
        default: throw NativeMusicPlayerError.invalidCommand
        }
        try backend.perform(source, process: process, action: action, position: position)
    }

    private func mediaIdentifier(_ source: MusicPlaybackSource, _ raw: String) -> String {
        source == .spotifyApp ? (raw.hasPrefix("spotify:") ? raw : "spotify:track:\(raw)") : "apple-music:persistent:\(raw)"
    }

    private func retireClock(for source: MusicPlaybackSource) {
        sessions[source]?.clockAnchor = nil
        sessions[source]?.previousState = .stopped
        sessions[source]?.playbackStartedAt = nil
    }

    private func snapshot(_ source: MusicPlaybackSource, process: NativePlayerProcess, reading: NativePlayerReading) -> ChromePlaybackSnapshot? {
        guard var session = sessions[source], session.process == process else { return nil }
        guard reading.isUsable else { retireClock(for: source); return nil }
        session.sequence &+= 1
        if session.identifier != reading.rawIdentifier {
            session.identifier = reading.rawIdentifier; session.revision &+= 1; session.clockAnchor = nil
        }
        let now = clock(), receipt = now.wall, uptime = now.uptime
        // Delayed IPC must not masquerade as a freshly sampled clock.
        let age = max(0, uptime - reading.sampledUptime)
        guard age < 4, receipt - reading.sampledAt >= -1, receipt - reading.sampledAt < 4 else { retireClock(for: source); return nil }
        let duration = reading.duration(for: source)
        let measuredPosition = duration.map { min(reading.position, $0) } ?? reading.position
        let measurement = NativePlayerClockAnchor(position: measuredPosition, sampledAt: reading.sampledAt, sampledUptime: reading.sampledUptime)
        if reading.state == .playing {
            if session.playbackStartedAt == nil || session.previousState == .paused || session.previousState == .stopped {
                session.playbackStartedAt = reading.sampledAt
                session.clockAnchor = measurement
            }
            if let anchor = session.clockAnchor {
                // Small floating-point noise is not playback. Reusing the
                // actual sample anchor also smooths integer-resolution players
                // instead of replaying half a second after every heartbeat.
                if abs(measuredPosition - anchor.position) >= 0.001 || reading.sampledUptime < anchor.sampledUptime {
                    session.clockAnchor = measurement
                }
            } else { session.clockAnchor = measurement }
        } else { session.clockAnchor = measurement }
        session.previousState = reading.state
        let anchor = session.clockAnchor ?? measurement
        let stalled = reading.state == .playing && reading.sampledUptime - anchor.sampledUptime >= 1.5
        let buffering = stalled || reading.state == .seeking
        // A stalled app is still freshly observed and controllable, but its
        // measured song position receives no extrapolation or repeated reset.
        let publishedClock = buffering || reading.state == .paused ? measurement : anchor
        let publishedAge = max(0, uptime - publishedClock.sampledUptime)
        sessions[source] = session
        let identifier = mediaIdentifier(source, reading.rawIdentifier)
        var object: [String: Any] = [
            "protocolVersion": 1, "source": source.rawValue, "tabId": -Int(process.pid), "mediaId": identifier,
            "title": reading.title, "artist": reading.artist, "album": reading.album as Any? ?? NSNull(),
            "artworkURL": reading.artworkURL as Any? ?? NSNull(), "pageURL": "", "duration": duration as Any? ?? NSNull(),
            "position": publishedClock.position, "playbackRate": 1, "paused": reading.state == .paused,
            "buffering": buffering, "isAdvertisement": reading.isAdvertisement,
            "observedAt": publishedClock.sampledAt, "receivedAt": receipt, "sampledAt": publishedClock.sampledAt,
            "sampleMonotonic": publishedClock.sampledUptime, "receivedUptime": uptime, "sampleAgeAtReceipt": min(5, publishedAge),
            "documentID": session.id, "clockRevision": session.revision, "sequence": session.sequence,
            "event": "native-poll", "connected": true, "nativeSessionID": session.id
        ]
        if let started = session.playbackStartedAt { object["playbackStartedAt"] = started }
        return try? JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
    }
}

private final class NativeMusicWorkGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation = 0
    func advance() { lock.lock(); generation &+= 1; lock.unlock() }
    var token: Int { lock.lock(); defer { lock.unlock() }; return generation }
    func accepts(_ token: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return token == generation }
}

@MainActor
final class NativeMusicPlayers {
    private(set) var snapshots: [ChromePlaybackSnapshot] = []
    private(set) var statuses: [MusicPlaybackSource: NativeMusicPlayerStatus] = [:]
    private let worker = DispatchQueue(label: "local.macbeats.native-players", qos: .userInitiated)
    private let engine: NativeMusicPlayerEngine
    private let workGate = NativeMusicWorkGate()
    private var timer: Timer?
    private var generation = 0
    private var inFlight = false

    init(backend: NativeMusicPlayerBackend? = nil) { engine = NativeMusicPlayerEngine(backend: backend ?? AppleEventMusicBackend()) }
    func status(for source: MusicPlaybackSource) -> NativeMusicPlayerStatus { statuses[source] ?? NativeMusicPlayerStatus() }
    func start() {
        guard timer == nil else { return }
        generation &+= 1
        workGate.advance()
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }
    func stop() { timer?.invalidate(); timer = nil; generation &+= 1; workGate.advance(); snapshots = []; statuses = [:] }
    func requestAccess(for source: MusicPlaybackSource) {
        guard source.isNative else { return }
        let current = generation
        let token = workGate.token
        worker.async { [engine, workGate, weak self] in
            guard workGate.accepts(token) else { return }
            _ = engine.requestAccess(source)
            DispatchQueue.main.async { guard let self, self.generation == current else { return }; self.poll() }
        }
    }
    func send(action: String, value: Double? = nil, expected: ChromePlaybackSnapshot,
              completion: @escaping @MainActor (Result<Void, Error>) -> Void) {
        let token = workGate.token
        worker.async { [engine, workGate, weak self] in
            let result = Result {
                guard workGate.accepts(token) else { throw NativeMusicPlayerError.stale }
                try engine.send(action: action, value: value, expected: expected)
            }
            DispatchQueue.main.async { completion(result); self?.poll() }
        }
    }
    private func poll() {
        guard !inFlight else { return }
        inFlight = true
        let current = generation
        worker.async { [engine, weak self] in
            let result = engine.poll()
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                guard self.generation == current else { return }
                self.snapshots = result.0; self.statuses = result.1
            }
        }
    }
}

/// Only PID-addressed AppleEvents are sent, so a background poll cannot launch
/// an app. The permission preflight never prompts; only requestAccess does.
final class AppleEventMusicBackend: NativeMusicPlayerBackend {
    private var metadata: [MusicPlaybackSource: (NativePlayerProcess, String, NativePlayerReading)] = [:]
    private let artworkDirectory: URL
    init(artworkDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/VerciClone/NativeArtwork")) {
        self.artworkDirectory = artworkDirectory
    }
    func isInstalled(_ source: MusicPlaybackSource) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleIdentifier) != nil }
    func process(_ source: MusicPlaybackSource) -> NativePlayerProcess? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleIdentifier).first(where: { !$0.isTerminated }) else {
            metadata.removeValue(forKey: source); return nil
        }
        guard let launchDate = app.launchDate else { return nil }
        return NativePlayerProcess(pid: app.processIdentifier, launchStamp: launchDate.timeIntervalSince1970)
    }
    func access(_ source: MusicPlaybackSource, process: NativePlayerProcess, request: Bool) -> NativeMusicAccess {
        let target = NSAppleEventDescriptor(processIdentifier: process.pid)
        let code = AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), request)
        switch code {
        case noErr: return .allowed
        case OSStatus(errAEEventWouldRequireUserConsent): return .needsPermission
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .unavailable
        }
    }
    func read(_ source: MusicPlaybackSource, process: NativePlayerProcess) throws -> NativePlayerReading {
        let stateCode = try get("pPlS", process: process).enumCodeValue
        let state: NativePlayerState
        switch stateCode {
        case Self.code("kPSP"): state = .playing
        case Self.code("kPSp"): state = .paused
        case Self.code("kPSF"), Self.code("kPSR"): state = .seeking
        default: state = .stopped
        }
        guard state != .stopped else {
            metadata.removeValue(forKey: source)
            return NativePlayerReading(state: .stopped, rawIdentifier: "", title: "", artist: "", album: nil, artworkURL: nil, rawDuration: nil, position: 0, sampledAt: Date().timeIntervalSince1970, sampledUptime: ProcessInfo.processInfo.systemUptime)
        }
        let track = Self.property("pTrk")
        let identityProperty = source == .spotifyApp ? "ID  " : "pPIS"
        let identifier = try get(identityProperty, container: track, process: process).stringValue ?? ""
        guard !identifier.isEmpty else { throw NativeMusicPlayerError.stopped }
        let details: NativePlayerReading
        if let cached = metadata[source], cached.0 == process, cached.1 == identifier { details = cached.2 }
        else {
            let title = try get("pnam", container: track, process: process).stringValue ?? ""
            let artist = (try? get("pArt", container: track, process: process).stringValue) ?? ""
            let album = try? get("pAlb", container: track, process: process).stringValue
            let duration = try? Self.number(get("pDur", container: track, process: process))
            let art: String?
            if source == .spotifyApp { art = try? get("aUrl", container: track, process: process).stringValue }
            else { art = try? artwork(track: track, identity: identifier, process: process) }
            details = NativePlayerReading(state: state, rawIdentifier: identifier, title: title, artist: artist, album: album ?? nil, artworkURL: art ?? nil, rawDuration: duration ?? nil, position: 0, sampledAt: 0, sampledUptime: 0)
            metadata[source] = (process, identifier, details)
        }
        let position = try Self.number(get("pPos", process: process))
        let sampledAt = Date().timeIntervalSince1970, sampledUptime = ProcessInfo.processInfo.systemUptime
        // A next-track event during a multi-property read invalidates the packet.
        guard (try get(identityProperty, container: track, process: process).stringValue ?? "") == identifier else { throw NativeMusicPlayerError.stale }
        return NativePlayerReading(state: state, rawIdentifier: identifier, title: details.title, artist: details.artist, album: details.album, artworkURL: details.artworkURL, rawDuration: details.rawDuration, position: position, sampledAt: sampledAt, sampledUptime: sampledUptime)
    }
    func perform(_ source: MusicPlaybackSource, process: NativePlayerProcess, action: String, position: Double?) throws {
        if action == "seekTo" || action == "seekOffset" {
            guard let position, position.isFinite else { throw NativeMusicPlayerError.invalidCommand }
            let event = Self.event("core", "setd", process: process)
            event.setParam(Self.property("pPos"), forKeyword: Self.code("----"))
            event.setParam(NSAppleEventDescriptor(double: position), forKeyword: Self.code("data"))
            _ = try send(event); return
        }
        let command: String
        switch action { case "playPause": command = "PlPs"; case "next": command = "Next"; case "previous": command = "Prev"; default: throw NativeMusicPlayerError.invalidCommand }
        _ = try send(Self.event(source == .spotifyApp ? "spfy" : "hook", command, process: process))
    }
    private func get(_ property: String, container: NSAppleEventDescriptor? = nil, process: NativePlayerProcess) throws -> NSAppleEventDescriptor {
        let event = Self.event("core", "getd", process: process)
        event.setParam(Self.property(property, container: container), forKeyword: Self.code("----"))
        return try send(event)
    }
    private func send(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.8)
            if let error = reply.paramDescriptor(forKeyword: Self.code("errn")), error.int32Value != 0 {
                if error.int32Value == errAEEventNotPermitted { throw NativeMusicPlayerError.permission }
                throw NativeMusicPlayerError.event(error.int32Value)
            }
            return reply.paramDescriptor(forKeyword: Self.code("----")) ?? NSAppleEventDescriptor.null()
        } catch let error as NativeMusicPlayerError { throw error }
        catch {
            let code = Int32((error as NSError).code)
            if code == errAEEventNotPermitted { throw NativeMusicPlayerError.permission }
            throw NativeMusicPlayerError.event(code)
        }
    }
    private func artwork(track: NSAppleEventDescriptor, identity: String, process: NativePlayerProcess) throws -> String? {
        let first = NSAppleEventDescriptor.record()
        first.setDescriptor(NSAppleEventDescriptor(typeCode: Self.code("cArt")), forKeyword: Self.code("want"))
        first.setDescriptor(NSAppleEventDescriptor(enumCode: Self.code("indx")), forKeyword: Self.code("form"))
        first.setDescriptor(NSAppleEventDescriptor(int32: 1), forKeyword: Self.code("seld"))
        first.setDescriptor(track, forKeyword: Self.code("from"))
        guard let specifier = first.coerce(toDescriptorType: Self.code("obj ")) else { return nil }
        let descriptor = try get("pRaw", container: specifier, process: process)
        let data = descriptor.data
        guard !data.isEmpty, data.count <= 10_000_000, NSImage(data: data) != nil else { return nil }
        try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        let url = artworkDirectory.appendingPathComponent(key + ".image")
        if !FileManager.default.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
        // Keep a bounded local cache; artwork never leaves this machine.
        if let files = try? FileManager.default.contentsOfDirectory(at: artworkDirectory, includingPropertiesForKeys: [.contentModificationDateKey]), files.count > 48 {
            let sorted = files.sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            for old in sorted.prefix(files.count - 48) where old != url { try? FileManager.default.removeItem(at: old) }
        }
        return url.absoluteString
    }
    static func code(_ text: String) -> OSType { text.utf8.reduce(0) { ($0 << 8) | OSType($1) } }
    static func property(_ name: String, container: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(name)), forKeyword: code("seld"))
        record.setDescriptor(container ?? NSAppleEventDescriptor.null(), forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj "))!
    }
    static func event(_ suite: String, _ command: String, process: NativePlayerProcess) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: code(suite), eventID: code(command), targetDescriptor: NSAppleEventDescriptor(processIdentifier: process.pid), returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }
    static func number(_ descriptor: NSAppleEventDescriptor) throws -> Double {
        guard let converted = descriptor.coerce(toDescriptorType: typeIEEE64BitFloatingPoint), converted.data.count == MemoryLayout<Double>.size else { throw NativeMusicPlayerError.invalidCommand }
        let value = converted.doubleValue
        guard value.isFinite else { throw NativeMusicPlayerError.invalidCommand }
        return value
    }
}
