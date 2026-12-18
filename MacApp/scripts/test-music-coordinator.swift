import AppKit

@MainActor private final class BrowserCommandHarness {
    typealias Target = BrowserPlaybackCommandQueue.Target
    static let original = Target(source: "youtube-music-chrome", tabID: 7, documentID: "document-a",
                                 mediaID: "track-a", trackIdentifier: "track-a", nativeSessionID: "session-a")
    var target: Target? = original
    var now = 10.0
    var wall = 1_000.0
    var command: Data?
    var acknowledgment: Data?
    var writes: [Data] = []
    var reads = 0
    var removals = 0
    var writeFails = false
    var readFails = false
    private var nextTimer = 0
    private var timers: [Int: (TimeInterval, @MainActor () -> Void)] = [:]
    var timerCount: Int { timers.count }
    var scheduledCount = 0
    lazy var queue = BrowserPlaybackCommandQueue(io: .init(
        readCommand: { [unowned self] in
            reads += 1
            if readFails { throw CocoaError(.fileReadNoPermission) }
            return command
        }, writeCommand: { [unowned self] bytes in
            writes.append(bytes)
            if writeFails { throw CocoaError(.fileWriteNoPermission) }
            command = bytes
        }, removeCommand: { [unowned self] in removals += 1; command = nil },
        readAcknowledgment: { [unowned self] in reads += 1; return acknowledgment }),
        uptime: { [unowned self] in now }, wallTime: { [unowned self] in wall },
        currentTarget: { [unowned self] in target }, schedule: { [unowned self] delay, action in
            nextTimer += 1; let id = nextTimer
            timers[id] = (now + delay, action); scheduledCount += 1
            return { [weak self] in self?.timers.removeValue(forKey: id) }
        })
    func object(_ bytes: Data? = nil) -> [String: Any] {
        guard let bytes = bytes ?? command else { return [:] }
        return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] ?? [:]
    }
    func ack(id: String? = nil, delivered: Bool = true, ok: Bool = true, receivedAt: Double? = nil) {
        acknowledgment = try! JSONSerialization.data(withJSONObject: ["id": id ?? object()["id"] as! String,
            "ok": ok, "delivered": delivered, "receivedAt": receivedAt ?? wall])
    }
    func advance(_ seconds: Double) {
        let endpoint = now + seconds
        while let next = timers.min(by: { $0.value.0 < $1.value.0 }), next.value.0 <= endpoint {
            let delta = max(0, next.value.0 - now)
            now += delta; wall += delta
            timers.removeValue(forKey: next.key)
            next.value.1()
        }
        wall += endpoint - now; now = endpoint
    }
    func takeScheduledCallback() -> (@MainActor () -> Void)? { timers.values.first?.1 }
}

@MainActor private func browserCommandChecks(_ check: (Bool, String) -> Void) {
    typealias Queue = BrowserPlaybackCommandQueue
    let target = BrowserCommandHarness.original
    do {
        let h = BrowserCommandHarness()
        check(h.queue.enqueue(action: "seekTo", value: 150, target: target), "Browser seek is accepted")
        let seekID = h.object()["id"] as! String
        check(h.queue.enqueue(action: "playPause", value: nil, target: target), "Immediate play is queued after seek")
        check(h.queue.enqueue(action: "next", value: nil, target: target), "Skip retains its position behind seek and play")
        h.advance(0.2)
        check(h.writes.count == 1 && h.object()["action"] as? String == "seekTo", "Pending seek cannot be overwritten by later gestures")
        h.ack(id: "unrelated"); h.advance(0.05)
        check(h.writes.count == 1, "An unrelated acknowledgment cannot advance the queue")
        h.ack(id: seekID, delivered: false); h.advance(0.05)
        check(h.writes.count == 1 && h.object()["id"] as? String == seekID, "Failed delivery retains the same UUID without app-side replay")
        h.ack(id: seekID); h.advance(0.05)
        let play = h.object(), playID = play["id"] as! String
        check(h.writes.count == 2 && play["action"] as? String == "playPause" && playID != seekID, "Page acknowledgment releases play in FIFO order")
        check((play["createdAt"] as! Double) > 1_000.25, "Queued command TTL begins at publication")
        h.ack(id: seekID); h.advance(0.05)
        check(h.writes.count == 2, "A late earlier acknowledgment cannot consume the new UUID")
        h.ack(id: playID, ok: false); h.advance(0.05)
        check(h.writes.count == 3 && h.object()["action"] as? String == "next", "A delivered page failure advances without repeating a toggle")
        h.ack(); h.advance(0.05)
        check(h.command == nil && h.timerCount == 0, "Acknowledged queue drains its owned file and finite timer")
        let reads = h.reads
        h.queue.targetChanged(); h.advance(20)
        check(h.reads == reads && h.timerCount == 0, "Idle source updates do not poll command files")
    }
    do {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "playPause", value: nil, target: target)
        _ = h.queue.enqueue(action: "next", value: nil, target: target)
        let id = h.object()["id"] as! String
        h.ack(id: id, receivedAt: h.wall - 2); h.advance(0.1)
        check(h.writes.count == 1, "Acknowledgment predating this command is ignored")
        h.ack(id: id, receivedAt: h.wall + 2); h.advance(0.1)
        check(h.writes.count == 1, "Implausibly future acknowledgment is ignored")
        h.acknowledgment = Data(repeating: 32, count: 4_097); h.advance(0.1)
        check(h.writes.count == 1, "Oversized acknowledgment cannot release a command")
        h.advance(3)
        check(h.writes.count == 1 && h.command == nil && h.timerCount == 0, "Expired published actions and stale queued actions never receive fresh UUID retries")
        check(h.scheduledCount <= 62, "An unacknowledged action has a bounded three-second polling lifetime")
    }
    do {
        let h = BrowserCommandHarness()
        let foreign = try! JSONSerialization.data(withJSONObject: ["id": "foreign", "createdAt": h.wall])
        h.command = foreign
        for _ in 0..<Queue.capacity { check(h.queue.enqueue(action: "next", value: nil, target: target), "Bounded FIFO accepts one available slot") }
        check(!h.queue.enqueue(action: "previous", value: nil, target: target), "Queue rejects the ninth unconsumed gesture")
        h.advance(3.2)
        check(h.writes.isEmpty && h.command == foreign && h.removals == 0 && h.timerCount == 0, "Unrelated valid command is never replaced or removed, and blocked work expires")
    }
    do {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "next", value: nil, target: target)
        let callback = h.takeScheduledCallback()
        let foreign = try! JSONSerialization.data(withJSONObject: ["id": "new-owner", "createdAt": h.wall])
        h.command = foreign
        h.queue.cancel(); callback?()
        check(h.command == foreign && h.removals == 0 && h.timerCount == 0 && h.writes.count == 1, "Cancellation and stale scheduled callbacks preserve another writer's file")
    }
    let changedTargets: [Queue.Target?] = [
        .init(source: "spotify-chrome", tabID: 7, documentID: "document-a", mediaID: "track-a", trackIdentifier: "track-a", nativeSessionID: "session-a"),
        .init(source: target.source, tabID: 8, documentID: "document-a", mediaID: "track-a", trackIdentifier: "track-a", nativeSessionID: "session-a"),
        .init(source: target.source, tabID: 7, documentID: "document-b", mediaID: "track-a", trackIdentifier: "track-a", nativeSessionID: "session-a"),
        .init(source: target.source, tabID: 7, documentID: "document-a", mediaID: "track-b", trackIdentifier: "track-a", nativeSessionID: "session-a"),
        .init(source: target.source, tabID: 7, documentID: "document-a", mediaID: "track-a", trackIdentifier: "track-b", nativeSessionID: "session-a"),
        .init(source: target.source, tabID: 7, documentID: "document-a", mediaID: "track-a", trackIdentifier: "track-a", nativeSessionID: "session-b"), nil]
    for (index, changed) in changedTargets.enumerated() {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "seekTo", value: 150, target: target)
        _ = h.queue.enqueue(action: "playPause", value: nil, target: target)
        h.target = changed; h.queue.targetChanged(); h.advance(4)
        check(h.writes.count == 1 && h.command == nil && h.timerCount == 0, "Target/session change \(index) cancels owned and queued gestures")
    }
    do {
        let h = BrowserCommandHarness()
        h.command = try! JSONSerialization.data(withJSONObject: ["id": "expired", "createdAt": h.wall - 4])
        _ = h.queue.enqueue(action: "previous", value: nil, target: target)
        check(h.writes.count == 1 && h.object()["action"] as? String == "previous", "Expired unrelated command no longer blocks a fresh gesture")
        let staleCallback = h.takeScheduledCallback()
        h.queue.cancel()
        check(h.command == nil && h.timerCount == 0, "Explicit shutdown retires only the owned command")
        _ = h.queue.enqueue(action: "next", value: nil, target: target)
        staleCallback?()
        check(h.writes.count == 2 && h.object()["action"] as? String == "next", "New work after cancellation uses an independent finite generation")
        h.queue.cancel()
    }
    for followUp in ["next", "playPause"] {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "next", value: nil, target: target)
        _ = h.queue.enqueue(action: followUp, value: nil, target: target)
        h.target = .init(source: target.source, tabID: target.tabID, documentID: target.documentID,
                         mediaID: "next-song", trackIdentifier: "next-song", nativeSessionID: target.nativeSessionID)
        h.ack(); h.queue.targetChanged(); h.advance(0.2)
        check(h.writes.count == 1 && h.command == nil && h.timerCount == 0, "Next→\(followUp) never rebases a queued action onto the next song")
    }
    for malformed in [Data("invalid".utf8), Data(repeating: 32, count: 4_097)] {
        let h = BrowserCommandHarness(); h.command = malformed
        _ = h.queue.enqueue(action: "next", value: nil, target: target); h.advance(3.2)
        check(h.writes.isEmpty && h.command == malformed && h.removals == 0 && h.timerCount == 0, "Unknown command-file ownership fails closed")
    }
    do {
        let h = BrowserCommandHarness(); h.readFails = true
        _ = h.queue.enqueue(action: "next", value: nil, target: target); h.advance(3.2)
        check(h.writes.isEmpty && h.removals == 0 && h.timerCount == 0, "Unreadable pending-file ownership is never overwritten")
    }
    do {
        let h = BrowserCommandHarness(); h.writeFails = true
        _ = h.queue.enqueue(action: "playPause", value: nil, target: target); h.advance(3.2)
        check(h.writes.count == 1 && h.timerCount == 0, "Ambiguous atomic-write failure never replays a toggle with a fresh identity")
    }
    for action in [("seekTo", Double.nan), ("seekOffset", 3_601.0), ("playPause", 1.0), ("unsupported", 0.0)] {
        let h = BrowserCommandHarness()
        check(!h.queue.enqueue(action: action.0, value: action.1, target: target) && h.writes.isEmpty && h.timerCount == 0, "Unsafe browser control is rejected without scheduling")
    }
    for adjustWall in [false, true] {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "next", value: nil, target: target)
        if adjustWall { h.wall -= 2 } else { h.now -= 1 }
        h.queue.targetChanged()
        check(h.command == nil && h.timerCount == 0 && h.writes.count == 1, "Reversed \(adjustWall ? "wall" : "monotonic") clock retires an action without replay")
    }
    for wallJump in [-2.0, 60.0] {
        let h = BrowserCommandHarness()
        _ = h.queue.enqueue(action: "seekTo", value: 150, target: target)
        _ = h.queue.enqueue(action: "playPause", value: nil, target: target)
        h.wall += wallJump // Uptime does not advance during this simulated sleep/clock change.
        h.queue.targetChanged()
        check(h.writes.count == 1 && h.command == nil && h.timerCount == 0,
              "Queued intent cannot acquire a fresh timestamp after a \(wallJump)s wall change with suspended uptime")
    }
    do {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MacBeatsBrowserCommands-" + UUID().uuidString)
        let io = Queue.IO.files(in: directory)
        let queue = Queue(directory: directory, currentTarget: { target })
        defer { queue.cancel(); try? FileManager.default.removeItem(at: directory) }
        var missing = false
        do { missing = try io.readCommand() == nil && io.readAcknowledgment() == nil } catch { }
        check(missing, "Real FileHandle missing-file errors resolve to an available slot")
        check(queue.enqueue(action: "seekTo", value: 150, target: target), "Real file adapter accepts a seek into a new private directory")
        let address = directory.appendingPathComponent("playback-command.json")
        let bytes = try! Data(contentsOf: address)
        let seek = try! JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        check(seek["action"] as? String == "seekTo" && seek["value"] as? Double == 150, "Real adapter atomically publishes the original command contract")
        check(seek["nativeSessionID"] as? String == target.nativeSessionID, "Serialized browser command pins the captured native host session")
        _ = queue.enqueue(action: "playPause", value: nil, target: target)
        check(try! Data(contentsOf: address) == bytes, "Real file adapter keeps a rapid Play behind the seek")
        let acknowledgment = try! JSONSerialization.data(withJSONObject: ["id": seek["id"]!, "delivered": true, "ok": true, "receivedAt": Date().timeIntervalSince1970])
        try! acknowledgment.write(to: directory.appendingPathComponent("playback-command-result.json"), options: .atomic)
        _ = queue.enqueue(action: "next", value: nil, target: target)
        let play = try! JSONSerialization.jsonObject(with: Data(contentsOf: address)) as! [String: Any]
        check(play["action"] as? String == "playPause" && play["id"] as? String != seek["id"] as? String, "Real acknowledgment file releases the next FIFO command")
        queue.cancel()
        check(!FileManager.default.fileExists(atPath: address.path), "Real shutdown removes its UUID-scoped pending file")
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try! Data(repeating: 32, count: 8_192).write(to: address)
        check(try! io.readCommand()?.count == 4_097, "Real adapter bounds a malformed file read to one byte over its protocol limit")
    }
}

private final class FixturePlayers: NativeMusicPlayerBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var playing: [MusicPlaybackSource: Bool] = [:]
    private var positions: [MusicPlaybackSource: Double] = [:]
    private var anchors: [MusicPlaybackSource: Double] = [:]
    private var commands: [(String, String, Double?)] = []
    func set(_ source: MusicPlaybackSource, _ active: Bool?) {
        lock.lock(); defer { lock.unlock() }
        positions[source] = position(source); anchors[source] = ProcessInfo.processInfo.systemUptime; playing[source] = active
    }
    func isInstalled(_ source: MusicPlaybackSource) -> Bool { true }
    func process(_ source: MusicPlaybackSource) -> NativePlayerProcess? {
        lock.lock(); defer { lock.unlock() }
        return playing[source] == nil ? nil : NativePlayerProcess(pid: source == .spotifyApp ? 101 : 102, launchStamp: 1)
    }
    func access(_ source: MusicPlaybackSource, process: NativePlayerProcess, request: Bool) -> NativeMusicAccess { .allowed }
    func read(_ source: MusicPlaybackSource, process: NativePlayerProcess) throws -> NativePlayerReading {
        lock.lock(); defer { lock.unlock() }
        return NativePlayerReading(state: playing[source] == true ? .playing : .paused,
            rawIdentifier: source == .spotifyApp ? "spotify:track:0123456789ABCDEFGHIJKL0" : "AB1234CD5678EF90",
            title: source.serviceName + " fixture", artist: "Own fixture", album: nil, artworkURL: nil,
            rawDuration: source == .spotifyApp ? 60_000 : 60, position: position(source),
            sampledAt: Date().timeIntervalSince1970, sampledUptime: ProcessInfo.processInfo.systemUptime)
    }
    func perform(_ source: MusicPlaybackSource, process: NativePlayerProcess, action: String, position: Double?) throws {
        lock.lock(); defer { lock.unlock() }; commands.append((source.rawValue, action, position))
        let current = self.position(source)
        if action == "playPause" { positions[source] = current; playing[source] = !(playing[source] ?? false) }
        if let position { positions[source] = position }
        anchors[source] = ProcessInfo.processInfo.systemUptime
    }
    private func position(_ source: MusicPlaybackSource) -> Double {
        (positions[source] ?? 5.2) + (playing[source] == true ? max(0, ProcessInfo.processInfo.systemUptime - (anchors[source] ?? ProcessInfo.processInfo.systemUptime)) : 0)
    }
    func lastCommand() -> (String, String, Double?)? { lock.lock(); defer { lock.unlock() }; return commands.last }
}

/// All Safari IPC runs through the real serial adapter. This backend returns
/// only fixture pages and acknowledgments; it never sends Apple Events.
private final class CoordinatorSafariBackend: SafariMusicPlayerBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var source: MusicPlaybackSource?
    private var paused = false, sequence = 0
    private var position = 5.2, anchor = ProcessInfo.processInfo.systemUptime
    private var lastID = ""
    private var commands: [(String, String, Double?)] = []
    private var requests: [Bool] = []
    func set(_ source: MusicPlaybackSource?, paused: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        self.source = source; self.paused = paused; position = 5.2; anchor = ProcessInfo.processInfo.systemUptime
    }
    func isInstalled() -> Bool { true }
    func process() -> NativePlayerProcess? { .init(pid: 303, launchStamp: 1) }
    func access(process: NativePlayerProcess, request: Bool) -> NativeMusicAccess { lock.lock();defer{lock.unlock()};requests.append(request);return .allowed }
    func tabs(process: NativePlayerProcess) throws -> [SafariMusicTab] {
        lock.lock(); defer { lock.unlock() }
        guard let source else { return [] }
        let url = source == .youtubeMusicSafari ? "https://music.youtube.com/watch?v=AbCdEfGhI01" : source == .spotifySafari ? "https://open.spotify.com/track/0123456789ABCDEFGHIJKL0" : "https://music.apple.com/us/song/123456789"
        return [.init(windowID: 30, index: 2, url: url)]
    }
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess) throws -> String {
        lock.lock(); defer { lock.unlock() }
        guard let source else { throw SafariMusicError.stale }
        if script.contains("return 'queued'") {
            guard let start=script.range(of:"c="),let end=script.range(of:";if(location.origin",range:start.upperBound..<script.endIndex),let data=String(script[start.upperBound..<end.lowerBound]).data(using:.utf8),let command=try JSONSerialization.jsonObject(with:data) as? [String:Any],let id=command["id"] as? String,let action=command["action"] as? String else{throw SafariMusicError.invalid}
            lastID=id;let value=command["value"] as? Double;commands.append((source.rawValue,action,value))
            let now=ProcessInfo.processInfo.systemUptime
            position += paused ? 0 : max(0,now-anchor);anchor=now
            if action=="playPause"{paused.toggle()}
            if let value,action=="seekTo"{position=value}
            if let value,action=="seekOffset"{position=min(60,max(0,position+value))}
            return "queued"
        }
        if script.contains("results.get("){return String(data:try JSONSerialization.data(withJSONObject:["id":lastID,"ok":true]),encoding:.utf8)!}
        sequence += 1
        let wall=Date().timeIntervalSince1970,uptime=ProcessInfo.processInfo.systemUptime
        let media=source == .youtubeMusicSafari ? "AbCdEfGhI01" : source == .spotifySafari ? "spotify:track:0123456789ABCDEFGHIJKL0" : "apple-music:song:123456789"
        let document="safari-"+source.rawValue
        let snapshot:[String:Any] = ["mediaId":media,"title":source.serviceName+" fixture","artist":"Own fixture","pageURL":tab.url,"duration":60,"position":position+(paused ? 0:max(0,uptime-anchor)),"playbackRate":1,"paused":paused,"buffering":false,"isAdvertisement":false,"sampledAt":wall,"sampleMonotonic":uptime,"documentID":document,"clockRevision":1,"sequence":sequence,"event":"heartbeat","connected":true]
        var page:[String:Any] = ["snapshot":snapshot]
        if source == .youtubeMusicSafari {
            page["nativeLyrics"] = ["protocolVersion":1,"mediaId":media,"documentID":document,"sourceSequence":sequence,"capturedAt":wall,"revision":"native_fixture_revision","status":"untimed","source":"YouTube Music","lines":[],"plainLines":["Native Safari lyrics","日本語 native text"]] as [String:Any]
        }
        return String(data:try JSONSerialization.data(withJSONObject:page),encoding:.utf8)!
    }
    func lastCommand() -> (String,String,Double?)? {lock.lock();defer{lock.unlock()};return commands.last}
    func commandCount() -> Int {lock.lock();defer{lock.unlock()};return commands.count}
    func prompted() -> Bool {lock.lock();defer{lock.unlock()};return requests.contains(true)}
}

@main enum MusicCoordinatorTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let support = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!).appendingPathComponent("Support")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let suite = "MacBeatsMusicIntegration.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.style = .simple; settings.lockStyle = .simple; settings.alwaysVisible = false; settings.lockLyricsEnabled = false
        let provider = LyricsProvider(cacheDirectory: support.appendingPathComponent("Lyrics"))
        let backend = FixturePlayers(), players = NativeMusicPlayers(backend: backend)
        let safariBackend = CoordinatorSafariBackend()
        let safariPlayers = SafariMusicPlayers(backend: safariBackend, scripts: [:], supportDirectory: support)
        let screen = NSScreen.screens.first!
        let descriptor = DisplayDescriptor(id: "uuid:music-fixture", legacyID: "1", name: "Music fixture", frame: NSRect(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true)
        let second = DisplayDescriptor(id:"uuid:second-fixture",legacyID:"2",name:"Second fixture",frame:NSRect(x:-1280,y:0,width:1280,height:720),scale:1)
        let overlays = OverlayController(topologyProvider: { .init(displays: [descriptor,second]) }, screenProvider: { _ in screen }, observeDisplays: false, presentsWindows: false, usesLockIntegration: false)
        let coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support, lyricsProvider: provider, nativeMusicPlayers: players, safariMusicPlayers: safariPlayers)
        var model: LumnDashboardModel?, sequence = 0, checks: [String] = []
        coordinator.presentationChanged = { model = $0 }
        func check(_ value: Bool, _ message: String) { precondition(value, message); checks.append(message) }
        browserCommandChecks(check)
        func pump(_ duration: Double = 0.7) async throws { try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000)) }
        func web(_ source: MusicPlaybackSource = .youtubeMusicChrome, paused: Bool = false, age: Double = 0) throws {
            sequence += 1
            let home = source == .youtubeMusicChrome ? "https://music.youtube.com/watch?v=AbCdEfGhI01" : source == .spotifyChrome ? "https://open.spotify.com/track/0123456789ABCDEFGHIJKL0" : "https://music.apple.com/us/song/123456789"
            let id = source == .youtubeMusicChrome ? "AbCdEfGhI01" : source == .spotifyChrome ? "spotify:track:0123456789ABCDEFGHIJKL0" : "apple-music:song:123456789"
            let stamp = Date().timeIntervalSince1970 - age
            let data: [String: Any] = ["protocolVersion": 1, "source": source.rawValue, "tabId": 7, "mediaId": id,
                "title": source.serviceName + " fixture", "artist": "Own fixture", "pageURL": home, "duration": 60, "position": 5.2,
                "playbackRate": 1, "paused": paused, "buffering": false, "isAdvertisement": false,
                "observedAt": stamp, "receivedAt": stamp, "sampledAt": stamp, "receivedUptime": ProcessInfo.processInfo.systemUptime - age,
                "sampleAgeAtReceipt": 0, "sequence": sequence, "event": "fixture", "connected": true, "documentID": "web-" + source.rawValue]
            try JSONSerialization.data(withJSONObject: data).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        }
        for source in MusicPlaybackSource.allCases {
            let id = source.serviceName == "YouTube Music" ? "AbCdEfGhI01" : source.serviceName == "Spotify" ? "spotify:track:0123456789ABCDEFGHIJKL0" : source == .appleMusicApp ? "apple-music:persistent:AB1234CD5678EF90" : "apple-music:song:123456789"
            let request = LyricsTrackRequest(title: source.serviceName + " fixture", artist: "Own fixture", album: nil, duration: 60, mediaID: id)
            _ = try await provider.importLyrics(data: Data("[00:05.00]<00:05.00>Own <00:06.00>fixture<00:08.00>\n[00:10.00]<00:10.00>Keep <00:11.00>moving<00:13.00>".utf8), format: "lrc", for: request)
        }
        try web(); coordinator.start(); defer { coordinator.stop() }; try await pump()
        check(model?.musicSourceID == "youtube-music-chrome", "YouTube Music selected and current player labeled")
        check(model?.hasImportedLyrics == true, "Existing YouTube import still wins")
        check(Set(model?.musicPlayers.map(\.id) ?? []) == Set(MusicPlaybackSource.allCases.map(\.rawValue)) && model?.musicPlayers.count == 8, "All eight exact endpoints are reported once")
        var firstProfile = settings.displayLyricModeProfile(for:descriptor);firstProfile.style = .visual;firstProfile.wallpaper = .bluePaint;firstProfile.clockStyle = .digital
        var secondProfile = settings.displayLyricModeProfile(for:second);secondProfile.style = .shinobi;secondProfile.wallpaper = .charcoal;secondProfile.clockStyle = .manga
        settings.setDisplayLyricModeProfile(firstProfile,for:descriptor.id);settings.setDisplayLyricModeProfile(secondProfile,for:second.id)
        let lookupsBefore = coordinator.sourceLookupCount
        coordinator.sendControl("startDisplayLyricMode:"+descriptor.id);coordinator.sendControl("startDisplayLyricMode:"+second.id)
        check(coordinator.activeLyricModeDisplayIDs == Set([descriptor.id,second.id]),"Both fullscreen sessions use their actual monitor IDs")
        let reports = Dictionary(uniqueKeysWithValues:overlays.qualityDiagnostics.map{($0["displayID"] as! String,$0)})
        check(reports[descriptor.id]?["presentedLyricStyle"] as? String == LyricVisualStyle.visual.rawValue && reports[second.id]?["presentedLyricStyle"] as? String == LyricVisualStyle.shinobi.rawValue,"Real coordinator sends independent styles despite ordinary desktop lyrics being off")
        check(reports[descriptor.id]?["modeWallpaper"] as? String == LyricModeWallpaper.bluePaint.rawValue && reports[second.id]?["modeWallpaper"] as? String == LyricModeWallpaper.charcoal.rawValue,"Real coordinator sends independent wallpapers")
        check(reports[descriptor.id]?["presentedCueIndex"] as? Int == reports[second.id]?["presentedCueIndex"] as? Int,"Independent scenes retain one song cue and timing")
        let cueCount = coordinator.livePresentation.frame?.timing.count ?? 0
        check(cueCount > 0 && reports[descriptor.id]?["visualCueCount"] as? Int == cueCount && reports[second.id]?["visualCueCount"] as? Int == cueCount,
              "Both actual renderers receive complete COW cue anchors for display-rate sampling")
        check(abs((reports[descriptor.id]?["visualAnchorPosition"] as? Double ?? -100) - (coordinator.livePresentation.frame?.position ?? 100)) < 0.2,
              "Renderer anchor shares the displayed lyric timeline position")
        check(reports[descriptor.id]?["visualAnchorRate"] as? Double == 1,
              "Renderer receives the selected player's playback rate")
        check(reports[descriptor.id]?["unlockedLyricMode"] as? Bool == true && reports[second.id]?["unlockedLyricMode"] as? Bool == true,"Both unlocked immersive inputs reach actual overlay surfaces")
        let revision = settings.presentationRevision
        coordinator.startDisplayLyricMode(on:descriptor.id)
        check(settings.presentationRevision == revision,"Repeating an active start does not write preferences")
        coordinator.sendDisplayControl("nextLockClockStyle",on:second.id)
        check(settings.displayLyricModeProfile(for:descriptor).clockStyle == .digital && settings.displayLyricModeProfile(for:second).clockStyle != .manga,"Player clock action changes only its display profile")
        check(settings.lyricModeClockStyle == .automatic && settings.lockStyle == .simple,"Fullscreen controls preserve the existing lock-screen profile")
        coordinator.sendDisplayControl("toggleLockControlsCollapsed",on:second.id)
        check(settings.displayLyricModeProfile(for:second).controlsCollapsed && !settings.displayLyricModeProfile(for:descriptor).controlsCollapsed,"Compact player action is display-scoped")
        coordinator.sendDisplayControl("toggleLockLyricMode",on:descriptor.id)
        check(coordinator.activeLyricModeDisplayIDs == [second.id],"Exiting one fullscreen scene preserves the other")
        coordinator.startDisplayLyricMode(on:"uuid:missing")
        check(coordinator.activeLyricModeDisplayIDs == [second.id],"Unavailable requested display never falls back onto another monitor")
        coordinator.sendControl("stopAllDisplayLyricModes")
        check(coordinator.activeLyricModeDisplayIDs.isEmpty && settings.displayLyricModeProfiles.count == 2,"Exit all stops sessions and keeps saved profiles")
        check(coordinator.sourceLookupCount == lookupsBefore,"Display actions do not reload lyrics or change providers")
        backend.set(.spotifyApp, true); try await pump()
        check(model?.musicSourceID == "spotify-app", "New native Spotify playback takes over automatically")
        check(model?.hasImportedLyrics == true, "Native Spotify uses the recording-matched imported timeline")
        let browser = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("browser-lyrics.json"))) as! [String: Any]
        check(browser["mediaId"] is NSNull && (browser["lines"] as? [Any])?.isEmpty == true, "Spotify lyrics are never published into YouTube's panel")
        coordinator.sendControl("seek:22"); try await pump(0.2)
        check(backend.lastCommand()?.0 == "spotify-app" && backend.lastCommand()?.1 == "seekTo" && backend.lastCommand()?.2 == 22, "Seek is delivered only to the selected native Spotify endpoint")
        check(!FileManager.default.fileExists(atPath: support.appendingPathComponent("playback-command.json").path), "Native controls do not create a Chrome command")
        settings.musicAppPreference = "youtubeMusic"; try web(); try await pump(0.25)
        check(model?.musicSourceID == "youtube-music-chrome", "Preferred playing YouTube source wins")
        coordinator.sendControl("seek:18")
        let command = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("playback-command.json"))) as! [String: Any]
        check(command["source"] as? String == "youtube-music-chrome" && command["tabId"] as? Int == 7 && command["documentID"] as? String == "web-youtube-music-chrome", "Chrome controls bind service, tab and document")
        coordinator.sendControl("playPause")
        let stillSeeking = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("playback-command.json"))) as! [String: Any]
        check(stillSeeking["id"] as? String == command["id"] as? String && stillSeeking["action"] as? String == "seekTo", "Real coordinator preserves seek when Play immediately follows it")
        func acknowledge(_ command: [String: Any]) throws {
            try JSONSerialization.data(withJSONObject: ["id": command["id"]!, "ok": true, "delivered": true,
                "receivedAt": Date().timeIntervalSince1970]).write(to: support.appendingPathComponent("playback-command-result.json"), options: .atomic)
        }
        try acknowledge(command); try await pump(0.1)
        let play = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("playback-command.json"))) as! [String: Any]
        check(play["action"] as? String == "playPause" && play["id"] as? String != command["id"] as? String, "Real coordinator releases queued Play only after seek acknowledgment")
        try acknowledge(play); try await pump(0.1)
        check(!FileManager.default.fileExists(atPath: support.appendingPathComponent("playback-command.json").path), "Real acknowledged command queue retires its pending file")
        try web(paused: true); try await pump(0.25)
        check(model?.musicSourceID == "spotify-app", "A paused favorite cannot steal native playback")
        backend.set(.appleMusicApp, true); settings.musicAppPreference = "appleMusic"; try await pump()
        check(model?.musicSourceID == "apple-music-app" && model?.hasImportedLyrics == true, "Apple Music adapter, preference and imported lyrics reach the actual coordinator")
        coordinator.sendControl("seekForward"); try await pump(0.2)
        check(backend.lastCommand()?.0 == "apple-music-app" && backend.lastCommand()?.1 == "seekOffset", "Apple Music controls use the native endpoint")
        for (native, browser) in [(MusicPlaybackSource.spotifyApp, MusicPlaybackSource.spotifyChrome), (.appleMusicApp, .appleMusicChrome)] {
            backend.set(native, true); try web(browser)
            settings.musicAppPreference = native.rawValue; try await pump()
            check(model?.musicSourceID == native.rawValue, "An explicit desktop preference wins for \(native.serviceName)")
            check(model?.musicPlayers.first(where: { $0.id == browser.rawValue })?.status == "Connected · playing", "The web player stays visibly connected while the desktop endpoint is selected")
            settings.musicAppPreference = browser.rawValue; try await pump(0.25)
            check(model?.musicSourceID == browser.rawValue, "An explicit web preference wins for \(native.serviceName)")
            check(model?.musicSourceName.contains("web") == true, "Active browser name explicitly says web")
            let preferences = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("music-source-preference.json"))) as! [String: Any]
            check(preferences["preferredService"] as? String == browser.rawValue, "Endpoint preference reaches the Chrome host")
        }
        backend.set(.appleMusicApp, nil); backend.set(.spotifyApp, nil); try web(.spotifyChrome); settings.musicAppPreference = "automatic"; try await pump()
        check(model?.musicSourceID == "spotify-chrome" && model?.hasImportedLyrics == true, "Spotify web reader, routing and imported lyrics work")
        try web(.appleMusicChrome); try await pump(0.25)
        check(model?.musicSourceID == "apple-music-chrome" && model?.hasImportedLyrics == true, "Apple Music web reader, routing and imported lyrics work")
        let preference = try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("music-source-preference.json"))) as! [String: Any]
        check(preference["preferredService"] as? String == "automatic", "Current source preference is persisted for every native-host acknowledgment")
        // Actual coordinator + Safari actor/serial IPC boundary compete with
        // the existing real Chrome file reader and injected native player.
        backend.set(.spotifyApp,true);try web(.youtubeMusicChrome)
        safariBackend.set(.youtubeMusicSafari);settings.musicAppPreference="youtube-music-safari";try await pump(0.9)
        check(model?.musicSourceID=="youtube-music-safari" && model?.musicSourceName==MusicPlaybackSource.youtubeMusicSafari.displayName,"Exact Safari preference wins against simultaneous Chrome and native playback and labels its actual browser")
        check(model?.hasImportedLyrics==true,"Safari YouTube Music reuses its recording-matched imported word timeline")
        check(model?.musicPlayers.first(where:{$0.id=="youtube-music-chrome"})?.status=="Connected · playing" && model?.musicPlayers.first(where:{$0.id=="spotify-app"})?.status=="Connected · playing","Competing Chrome and native sources stay individually connected")
        let safariPublication=try JSONSerialization.jsonObject(with:Data(contentsOf:support.appendingPathComponent("browser-lyrics.json"))) as! [String:Any]
        check(safariPublication["mediaId"] as? String=="AbCdEfGhI01" && !(safariPublication["lines"] as? [Any] ?? []).isEmpty,"Selected Safari YouTube Music publishes its exact current track and real lyrics to the browser protocol")
        let nativeSafariURL=support.appendingPathComponent("native-youtube-lyrics-safari.json")
        let safariSnapshot=safariPlayers.snapshots.first{$0.source=="youtube-music-safari"}!
        let nativeSafari=NativeYouTubeLyricsReader.readLatest(for:safariSnapshot,fileURL:nativeSafariURL)
        check(nativeSafari?.lyrics?.isUntimed==true && nativeSafari?.lyrics?.lines.first?.text=="Native Safari lyrics","Safari native YouTube file carries a session-bound payload accepted through the actual custom reader URL")
        let nativeBeforeSafari=backend.lastCommand(),safariCommands=safariBackend.commandCount()
        coordinator.sendControl("seek:24");try await pump(0.25)
        check(safariBackend.commandCount()==safariCommands+1 && safariBackend.lastCommand()?.0=="youtube-music-safari" && safariBackend.lastCommand()?.1=="seekTo" && safariBackend.lastCommand()?.2==24,"Actual coordinator seek reaches the Safari adapter exactly once")
        check(backend.lastCommand()?.0==nativeBeforeSafari?.0 && backend.lastCommand()?.1==nativeBeforeSafari?.1 && backend.lastCommand()?.2==nativeBeforeSafari?.2 && !FileManager.default.fileExists(atPath:support.appendingPathComponent("playback-command.json").path),"Safari command does not reach native players or Chrome command files")
        settings.musicAppPreference="youtube-music-chrome";try web();try await pump(0.3)
        check(model?.musicSourceID=="youtube-music-chrome","Exact Chrome preference can replace the same Safari recording without merging endpoints")
        check(!FileManager.default.fileExists(atPath:nativeSafariURL.path),"Leaving Safari YouTube removes its selected-only native cue file")
        for (safari,chrome,native) in [(MusicPlaybackSource.spotifySafari,MusicPlaybackSource.spotifyChrome,MusicPlaybackSource.spotifyApp),(.appleMusicSafari,.appleMusicChrome,.appleMusicApp)] {
            backend.set(native,true);try web(chrome);safariBackend.set(safari);settings.musicAppPreference=safari.rawValue;try await pump(0.9)
            check(model?.musicSourceID==safari.rawValue && model?.musicSourceName==safari.displayName,"Exact \(safari.rawValue) preference wins and retains Safari's source label")
            check(model?.hasImportedLyrics==true,"\(safari.serviceName) Safari uses its matching imported timeline")
            let publication=try JSONSerialization.jsonObject(with:Data(contentsOf:support.appendingPathComponent("browser-lyrics.json"))) as! [String:Any]
            check(publication["mediaId"] is NSNull && (publication["lines"] as? [Any])?.isEmpty==true,"\(safari.serviceName) Safari does not publish its lyrics into the YouTube panel")
            let count=safariBackend.commandCount(),nativeCommand=backend.lastCommand()
            coordinator.sendControl("seekForward");try await pump(0.25)
            check(safariBackend.commandCount()==count+1 && safariBackend.lastCommand()?.0==safari.rawValue && safariBackend.lastCommand()?.1=="seekOffset" && safariBackend.lastCommand()?.2==15,"\(safari.serviceName) Safari controls route to its own adapter")
            check(backend.lastCommand()?.0==nativeCommand?.0 && backend.lastCommand()?.1==nativeCommand?.1 && backend.lastCommand()?.2==nativeCommand?.2 && !FileManager.default.fileExists(atPath:support.appendingPathComponent("playback-command.json").path),"\(safari.serviceName) Safari never writes a native/Chrome gesture")
            safariBackend.set(safari,paused:true);try await pump(0.8)
            check(model?.musicSourceID != safari.rawValue && model?.paused==false,"Paused \(safari.serviceName) Safari favorite yields to another advancing source")
        }
        check(!safariBackend.prompted(),"Coordinator start, preference switching and controls never ask for Safari Automation during passive integration")
        safariBackend.set(nil);backend.set(.spotifyApp,nil);backend.set(.appleMusicApp,nil);settings.musicAppPreference="automatic";try web(.appleMusicChrome);try await pump(0.8)
        check(model?.musicSourceID=="apple-music-chrome","Stopping Safari/native fixture sources restores the real Chrome reader")
        try web(.appleMusicChrome, age: 8); try await pump(0.25)
        check(model?.isConnected == false && coordinator.livePresentation.frame == nil, "Stale playback retires lyrics and source availability")
        let evidence = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/music-coordinator-1.14")
        try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["passed": checks.count, "checks": checks, "scope": "Actual coordinator, injected Safari/native IPC boundaries, simultaneous routes, real Chrome/native cue readers, browser publisher and import provider; no installed player or network used"], options: [.prettyPrinted, .sortedKeys]).write(to: evidence.appendingPathComponent("verification.json"))
        print("PASS music coordinator: \(checks.count) integrated checks")
    }
}
