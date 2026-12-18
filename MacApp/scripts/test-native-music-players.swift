import AppKit

private final class FakeNativeBackend: NativeMusicPlayerBackend {
    var installed: Set<MusicPlaybackSource> = [.spotifyApp, .appleMusicApp]
    var processes: [MusicPlaybackSource: NativePlayerProcess] = [.spotifyApp: .init(pid: 101, launchStamp: 1), .appleMusicApp: .init(pid: 202, launchStamp: 2)]
    var permissions: [MusicPlaybackSource: NativeMusicAccess] = [.spotifyApp: .allowed, .appleMusicApp: .allowed]
    var readings: [MusicPlaybackSource: NativePlayerReading] = [:]
    var permissionRequests: [Bool] = []
    var commands: [(MusicPlaybackSource, pid_t, String, Double?)] = []
    var readError: Error?
    var quitDuringRead = false
    var block: DispatchSemaphore?
    let entered = DispatchSemaphore(value: 0)
    func isInstalled(_ source: MusicPlaybackSource) -> Bool { installed.contains(source) }
    func process(_ source: MusicPlaybackSource) -> NativePlayerProcess? { processes[source] }
    func access(_ source: MusicPlaybackSource, process: NativePlayerProcess, request: Bool) -> NativeMusicAccess {
        permissionRequests.append(request)
        return permissions[source] ?? .unavailable
    }
    func read(_ source: MusicPlaybackSource, process: NativePlayerProcess) throws -> NativePlayerReading {
        entered.signal()
        if let block { precondition(!Thread.isMainThread); _ = block.wait(timeout: .now() + 3) }
        if quitDuringRead { processes.removeValue(forKey: source) }
        if let readError { throw readError }
        return readings[source] ?? Self.reading(source, state: .stopped)
    }
    func perform(_ source: MusicPlaybackSource, process: NativePlayerProcess, action: String, position: Double?) throws { commands.append((source, process.pid, action, position)) }
    static func reading(_ source: MusicPlaybackSource, state: NativePlayerState = .playing, id: String? = nil, position: Double = 12, duration: Double? = nil, age: Double = 0, wall: Double? = nil, uptime: Double? = nil) -> NativePlayerReading {
        NativePlayerReading(state: state, rawIdentifier: id ?? (source == .spotifyApp ? "spotify:track:recording" : "ABC123"), title: "Mixed 日本語 Song", artist: "Artist", album: "Album", artworkURL: "https://example.invalid/cover.jpg", rawDuration: duration ?? (source == .spotifyApp ? 200_000 : 200), position: position, sampledAt: (wall ?? Date().timeIntervalSince1970) - age, sampledUptime: (uptime ?? ProcessInfo.processInfo.systemUptime) - age)
    }
}

private final class ManualNativeClock {
    let baseWall = Date().timeIntervalSince1970
    let baseUptime = ProcessInfo.processInfo.systemUptime
    var elapsed = 0.0
    var wall: Double { baseWall + elapsed }
    var uptime: Double { baseUptime + elapsed }
}

@main
enum NativeMusicPlayerTests {
    static var count = 0
    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) { count += 1; precondition(try! condition(), message) }
    static func fails(_ body: () throws -> Void, _ message: String) { count += 1; do { try body(); preconditionFailure(message) } catch {} }
    static func element(_ doc: XMLDocument, xpath: String) throws -> XMLElement? { try doc.nodes(forXPath: xpath).first as? XMLElement }
    @MainActor static func main() throws {
        let backend = FakeNativeBackend()
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp)
        backend.readings[.appleMusicApp] = FakeNativeBackend.reading(.appleMusicApp, state: .paused)
        let engine = NativeMusicPlayerEngine(backend: backend)
        var result = engine.poll()
        check(result.0.count == 2, "Both native players must be present")
        let spotify = result.0.first { $0.source == "spotify-app" }!
        let music = result.0.first { $0.source == "apple-music-app" }!
        check(spotify.duration == 200 && music.duration == 200, "Spotify milliseconds / Music seconds")
        check(spotify.mediaId == "spotify:track:recording" && music.mediaId == "apple-music:persistent:ABC123", "Stable service identity")
        check(spotify.documentID == spotify.nativeSessionID && UUID(uuidString: spotify.nativeSessionID!) != nil, "Unique native session")
        check(spotify.tabId == -101 && music.tabId == -202, "Native PID endpoints do not pretend to be browser tabs")
        check(spotify.isFresh() && music.isAvailableForPresentation(), "Fresh local clock/presentation")
        check(spotify.title.contains("日本語") && spotify.artist == "Artist" && spotify.album == "Album", "Metadata Unicode")
        check(!spotify.paused && music.paused, "Playing and paused clocks differ")
        check(spotify.estimatedPosition(uptime: spotify.receivedUptime! + 1) >= 12.9, "Playing clock advances")
        check(music.estimatedPosition(uptime: music.receivedUptime! + 1) == 12, "Paused clock stays still")
        check(backend.permissionRequests.allSatisfy { !$0 }, "Polling never requests consent")
        check(result.1[.spotifyApp]!.isConnected && result.1[.appleMusicApp]!.message.contains("paused"), "Honest status")
        try engine.send(action: "playPause", value: nil, expected: spotify)
        try engine.send(action: "next", value: nil, expected: music)
        try engine.send(action: "previous", value: nil, expected: spotify)
        try engine.send(action: "seekTo", value: 9_999, expected: spotify)
        try engine.send(action: "seekOffset", value: -500, expected: music)
        check(backend.commands.map { $0.0 } == [.spotifyApp, .appleMusicApp, .spotifyApp, .spotifyApp, .appleMusicApp], "Commands route to original endpoint")
        check(backend.commands[3].3 == 200 && backend.commands[4].3 == 0, "Seek clamps using seconds")
        fails({ try engine.send(action: "seekTo", value: .nan, expected: spotify) }, "Reject NaN seek")
        fails({ try engine.send(action: "invalid", value: nil, expected: spotify) }, "Reject unlisted action")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, id: "spotify:track:new")
        fails({ try engine.send(action: "next", value: nil, expected: spotify) }, "Never control a replaced song")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, state: .stopped)
        fails({ try engine.send(action: "playPause", value: nil, expected: spotify) }, "Stopped song must not advance")
        result = engine.poll()
        check(result.0.count == 1 && result.1[.spotifyApp]!.message.contains("no current"), "Stopped track is absent")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp)
        backend.permissions[.spotifyApp] = .needsPermission
        result = engine.poll()
        check(result.0.count == 1 && result.1[.spotifyApp]!.needsAccess, "Permission-needed source cannot masquerade as connected")
        _ = engine.requestAccess(.spotifyApp)
        check(backend.permissionRequests.last == true, "Only explicit request can prompt")
        backend.permissions[.spotifyApp] = .denied
        result = engine.poll()
        check(result.1[.spotifyApp]!.message == "Automation permission denied", "Denied status")
        backend.permissions[.spotifyApp] = .allowed
        backend.processes[.spotifyApp] = NativePlayerProcess(pid: 101, launchStamp: 9)
        result = engine.poll()
        check(result.0.first { $0.source == "spotify-app" }!.nativeSessionID != spotify.nativeSessionID, "PID reuse gets a new session")
        fails({ try engine.send(action: "next", value: nil, expected: spotify) }, "Old process session rejected")
        backend.processes.removeValue(forKey: .spotifyApp)
        backend.installed.remove(.spotifyApp)
        result = engine.poll()
        check(result.0.count == 1 && result.1[.spotifyApp]!.message == "App is not installed", "Missing app never launched")
        backend.processes[.spotifyApp] = NativePlayerProcess(pid: 303, launchStamp: 3)
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, age: 5)
        result = engine.poll()
        check(result.0.count == 1, "Stale IPC sample not refreshed by receipt time")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, position: -.infinity)
        check(engine.poll().0.count == 1, "Invalid native position rejected")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, id: "spotify:ad:commercial")
        result = engine.poll()
        let ad = result.0.first { $0.source == "spotify-app" }!
        check(ad.isAdvertisement, "Native Spotify ads suppress lyrics")
        fails({ try engine.send(action: "next", value: nil, expected: ad) }, "No commands on an ad")
        backend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp)
        backend.quitDuringRead = true
        check(engine.poll().0.isEmpty, "Quit during read cannot publish ghosts")
        check(FakeNativeBackend.reading(.spotifyApp, duration: .infinity).duration(for: .spotifyApp) == nil, "Nonfinite duration")
        check(FakeNativeBackend.reading(.appleMusicApp, duration: -2).duration(for: .appleMusicApp) == nil, "Negative duration")
        let spec = AppleEventMusicBackend.property("pnam", container: AppleEventMusicBackend.property("pTrk"))
        check(spec.descriptorType == AppleEventMusicBackend.code("obj "), "Public nested object specifier")
        check(spec.forKeyword( AppleEventMusicBackend.code("seld"))!.typeCodeValue == AppleEventMusicBackend.code("pnam"), "Exact property code")
        check(try AppleEventMusicBackend.number(NSAppleEventDescriptor(int32: 200_000)) == 200_000, "Integer scripting number")
        check(try AppleEventMusicBackend.number(NSAppleEventDescriptor(double: 12.25)) == 12.25, "Double scripting number")

        let dictionaries: [(String, String)] = [("/Applications/Spotify.app/Contents/Resources/Spotify.sdef", "spfy"), ("/System/Applications/Music.app/Contents/Resources/com.apple.Music.sdef", "hook")]
        for (path, suite) in dictionaries where FileManager.default.fileExists(atPath: path) {
            let doc = try XMLDocument(contentsOf: URL(fileURLWithPath: path))
            for (name, code) in [("player state", "pPlS"), ("player position", "pPos"), ("current track", "pTrk"), ("artist", "pArt"), ("album", "pAlb"), ("duration", "pDur")] {
                check(try element(doc, xpath: "//property[@name='\(name)'][@code='\(code)']") != nil, "Dictionary property \(name)")
            }
            for (name, code) in [("playpause", "PlPs"), ("next track", "Next"), ("previous track", "Prev")] {
                check(try element(doc, xpath: "//command[@name='\(name)'][@code='\(suite + code)']") != nil, "Dictionary command \(name)")
            }
            let specific = suite == "spfy" ? [("id", "ID  "), ("artwork url", "aUrl")] : [("persistent ID", "pPIS"), ("raw data", "pRaw")]
            for (name, code) in specific {
                check(try element(doc, xpath: "//property[@name='\(name)'][@code='\(code)']") != nil, "Identity/artwork dictionary property")
            }
            if suite == "hook" {
                check(try element(doc, xpath: "//class[@name='artwork'][@code='cArt']") != nil, "Music artwork element code")
                check(try element(doc, xpath: "//class[@name='track']/element[@type='artwork']") != nil, "Music artwork belongs to current track")
            }
            for (state, code) in [("playing", "kPSP"), ("paused", "kPSp"), ("stopped", "kPSS")] {
                check(try element(doc, xpath: "//enumerator[@name='\(state)'][@code='\(code)']") != nil, "Player state enumeration")
            }
        }
        let stalledBackend = FakeNativeBackend(), manualClock = ManualNativeClock()
        stalledBackend.processes.removeValue(forKey: .appleMusicApp)
        let clockEngine = NativeMusicPlayerEngine(backend: stalledBackend, clock: { (manualClock.wall, manualClock.uptime) })
        func clockSample(_ elapsed: Double, position: Double = 10, state: NativePlayerState = .playing, id: String? = nil) -> ChromePlaybackSnapshot? {
            manualClock.elapsed = elapsed
            stalledBackend.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp, state: state, id: id, position: position, wall: manualClock.wall, uptime: manualClock.uptime)
            return clockEngine.poll().0.first
        }
        let initialClock = clockSample(0)!
        let repeatedClock = clockSample(0.5)!
        check(!repeatedClock.buffering && repeatedClock.observedAt == initialClock.observedAt, "Unchanged poll preserves actual native sample anchor")
        check(abs(repeatedClock.estimatedPosition(at: Date(timeIntervalSince1970: manualClock.wall), uptime: manualClock.uptime) - 10.5) < 0.001, "Native quantized clock interpolates without heartbeat reset")
        check(repeatedClock.playbackStartedAt == initialClock.playbackStartedAt, "Heartbeats retain playback-start epoch")
        check(clockSample(1.49)!.buffering == false, "Coarse one-second clocks are not prematurely stalled")
        let frozen = clockSample(1.5)!
        check(frozen.buffering && !frozen.paused, "Declared playing clock freezes after1.5s without position movement")
        check(frozen.position == 10 && frozen.estimatedPosition(at: Date(timeIntervalSince1970: manualClock.wall + 1), uptime: manualClock.uptime + 1) == 10, "Buffered native clock never advances")
        let stillFrozen = clockSample(5)!
        check(stillFrozen.isFresh(at: Date(timeIntervalSince1970: manualClock.wall), uptime: manualClock.uptime), "Stalled player remains freshly observed and controllable")
        check(stillFrozen.playbackStartedAt == initialClock.playbackStartedAt, "Long buffering does not claim a new start")
        check(clockEngine.poll().1[.spotifyApp]!.message == "Connected · buffering", "Stall status is explicit")
        check(clockSample(5.5, position: 10.0004)!.buffering, "Sub-millisecond jitter does not restart a stalled clock")
        let recovered = clockSample(6, position: 11)!
        check(!recovered.buffering && recovered.position == 11, "Actual position movement recovers immediately")
        check(recovered.playbackStartedAt == initialClock.playbackStartedAt, "Recovery does not steal selection as a new playback start")
        let seeked = clockSample(7, position: 2)!
        check(!seeked.buffering && seeked.position == 2, "Backward seek establishes a new measured anchor")
        check(seeked.playbackStartedAt == initialClock.playbackStartedAt, "Seeking is not a new playback run")
        let paused = clockSample(8, position: 2, state: .paused)!
        check(paused.paused && !paused.buffering && paused.position == 2, "Pause is not stall or seek")
        check(clockSample(20, position: 2, state: .paused)!.buffering == false, "Long paused position is not marked buffering")
        let resumed = clockSample(21, position: 2)!
        check(!resumed.buffering && resumed.playbackStartedAt == manualClock.wall, "Resume resets stall window and records a real playback start")
        check(!clockSample(22, position: 2)!.buffering && clockSample(22.5, position: 2)!.buffering, "Resumed frozen clock gets its own stall deadline")
        let seeking = clockSample(23, position: 2, state: .seeking)!
        check(seeking.buffering && !seeking.paused, "Native fast-forward/rewind is buffering, not paused")
        let afterSeeking = clockSample(24, position: 30)!
        check(!afterSeeking.buffering && afterSeeking.playbackStartedAt == resumed.playbackStartedAt, "Seek recovery retains playback run")
        let nextTrack = clockSample(25, position: 0, id: "spotify:track:next")!
        check(!nextTrack.buffering && nextTrack.clockRevision! > afterSeeking.clockRevision!, "New recording retires old stall anchor")
        check(nextTrack.playbackStartedAt == resumed.playbackStartedAt, "Continuous next recording does not invent a new endpoint start")
        check(clockSample(26, state: .stopped) == nil, "Stopped native player clears clock")
        let restarted = clockSample(27, position: 0, id: "spotify:track:next")!
        check(restarted.playbackStartedAt == manualClock.wall, "Stopped-to-playing gets a fresh playback run")
        stalledBackend.permissions[.spotifyApp] = .denied
        check(clockEngine.poll().0.isEmpty, "Permission loss retires running clock")
        stalledBackend.permissions[.spotifyApp] = .allowed
        check(clockSample(29, position: 0)!.playbackStartedAt == manualClock.wall, "Permission reconnect resets the clock anchor")
        let slow = FakeNativeBackend()
        slow.processes.removeValue(forKey: .appleMusicApp)
        slow.readings[.spotifyApp] = FakeNativeBackend.reading(.spotifyApp)
        slow.block = DispatchSemaphore(value: 0)
        let facade = NativeMusicPlayers(backend: slow)
        let before = ProcessInfo.processInfo.systemUptime
        facade.start()
        check(ProcessInfo.processInfo.systemUptime - before < 0.1, "Native polling must not block UI")
        check(slow.entered.wait(timeout: .now() + 1) == .success, "Background polling started")
        facade.requestAccess(for: .spotifyApp)
        facade.stop()
        check(facade.snapshots.isEmpty, "Stop clears immediately during blocked IPC")
        slow.block?.signal()
        let deadline = Date().addingTimeInterval(0.2)
        while Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        check(facade.snapshots.isEmpty && facade.statuses.isEmpty, "Late poll discarded after stop")
        check(slow.permissionRequests.allSatisfy { !$0 }, "Queued consent request retired at stop")
        print("Native player tests passed: \(count) checks; actual Spotify/Music scripting dictionaries + injected clock/permission/command/lifecycle boundaries. No apps launched, permissions prompted, or live playback changed.")
    }
}
