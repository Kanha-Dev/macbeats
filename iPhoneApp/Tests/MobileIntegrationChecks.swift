import Foundation
import Combine
import MacBeatsCore

@main
struct MobileIntegrationChecks {
    static var checks = 0
    static func check(_ result: @autoclosure () -> Bool, _ message: String) {
        precondition(result(), message)
        checks += 1
    }

    @MainActor static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MacBeatsMobileChecks-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessionID = UUID()
        var link = URLComponents()
        link.scheme = "macbeats"; link.host = "lyrics"
        link.queryItems = [.init(name: "track", value: "source:a/b?x&日本語"), .init(name: "session", value: sessionID.uuidString)]
        let route = MobileLyricRoute(url: link.url!)
        check(route?.trackID == "source:a/b?x&日本語", "Percent-encoded recording ID round-trip")
        check(route?.sessionID == sessionID, "UUID session identity")
        check(route!.matches(track: .init(trackID: route!.trackID, sessionID: sessionID)), "Current link matches")
        check(!route!.matches(track: .init(trackID: route!.trackID, sessionID: UUID())), "Old session rejected")
        check(!route!.matches(track: .init(trackID: "other", sessionID: sessionID)), "Other recording rejected")
        for bad in [
            "https://lyrics?track=a&session=\(sessionID)",
            "macbeats://lyrics.evil?track=a&session=\(sessionID)",
            "macbeats://user@lyrics?track=a&session=\(sessionID)",
            "macbeats://lyrics:80?track=a&session=\(sessionID)",
            "macbeats://lyrics/path?track=a&session=\(sessionID)",
            "macbeats://lyrics?track=a&session=\(sessionID)#x",
            "macbeats://lyrics?track=a&track=b&session=\(sessionID)",
            "macbeats://lyrics?track=a&session=\(sessionID)&extra=true",
            "macbeats://lyrics?track=a&session=bad",
            "macbeats://lyrics?track=&session=\(sessionID)",
            "macbeats://lyrics?track=%0Asecret&session=\(sessionID)",
            "macbeats://lyrics?track=%20a&session=\(sessionID)",
            "macbeats://lyrics?track=\(String(repeating: "a", count: 161))&session=\(sessionID)"
        ] {
            check(MobileLyricRoute(url: URL(string: bad)!) == nil, "Malformed route rejected: \(bad)")
        }

        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let nativeSession = UUID().uuidString
        var frame: [String: Any] = [
            "protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 23,
            "mediaId": "DEMO12345AA", "title": MobileDemo.track.title, "artist": MobileDemo.track.artist,
            "pageURL": "https://music.youtube.com/watch?v=DEMO12345AA", "duration": 48.0,
            "position": 8.0, "playbackRate": 1.0, "paused": false,
            "buffering": false, "isAdvertisement": false, "observedAt": now.timeIntervalSince1970,
            "receivedAt": now.timeIntervalSince1970, "sampledAt": now.timeIntervalSince1970,
            "receivedUptime": uptime, "sampleAgeAtReceipt": 0, "sequence": 7,
            "event": "heartbeat", "connected": true, "nativeSessionID": nativeSession,
            "documentID": "test-document", "clockRevision": 1
        ]
        let fixtureLines: [[String: Any]] = MobileDemo.timeline.lines.map { line in
            ["text": line.text, "start": line.start, "end": line.end,
             "words": line.words.map { ["text": $0.text, "start": $0.start, "end": $0.end] as [String: Any] }]
        }
        var publication: [String: Any] = [
            "protocolVersion": 1, "mediaId": "DEMO12345AA", "title": MobileDemo.track.title,
            "artist": MobileDemo.track.artist, "status": "ready", "source": "Original fixture",
            "timing": "word", "revision": UUID().uuidString, "createdAt": now.timeIntervalSince1970,
            "expiresAt": now.timeIntervalSince1970 + 8, "timingOffset": 0.35, "lines": fixtureLines
        ]
        func writeFrame() throws {
            try JSONSerialization.data(withJSONObject: frame).write(to: directory.appendingPathComponent("playback.json"), options: .atomic)
        }
        func writePublication() throws {
            publication["revision"] = UUID().uuidString
            try JSONSerialization.data(withJSONObject: publication).write(to: directory.appendingPathComponent("browser-lyrics.json"), options: .atomic)
        }
        func read() -> MobileSourceInput? { MacBridgePreviewAdapter(directory: directory).read(now: now, uptime: uptime) }
        try writeFrame(); try writePublication()
        let initial = read()
        check(initial != nil, "Fresh browser input")
        check(abs(initial!.position - 8) < 0.001, "Actual progress excludes lyric offset")
        check(abs(initial!.timingOffset - 0.35) < 0.001, "Separate user cue offset")
        check(initial!.timeline?.timingQuality == .sourceWords, "Supplied timestamps preserved")
        check(initial!.track.service == .youtubeMusic, "Browser service identified")
        var session = MobileLyricSession()
        let playback = MobilePlaybackState(track: initial!.track, position: 8, sampledAt: now, isPlaying: true, sessionID: session.sessionID)
        check(session.applyPlayback(playback, at: now), "Verified bridge sample enters core")
        check(session.applyTimeline(initial!.timeline!, sessionID: session.sessionID), "Shared timeline validation")
        check(session.activeLine(at: now) != nil, "Real timed line resolves")

        var contradictory = fixtureLines
        var contradictoryWords = contradictory[0]["words"] as! [[String: Any]]
        contradictoryWords[0]["timing"] = "estimated"
        contradictory[0]["words"] = contradictoryWords
        publication["lines"] = contradictory; try writePublication()
        check(read()?.timeline == nil, "Explicit estimate cannot be promoted by top-level word flag")
        contradictoryWords[0]["timing"] = "unknown"
        contradictory[0]["words"] = contradictoryWords
        publication["lines"] = contradictory; try writePublication()
        check(read()?.timeline == nil, "Unknown per-word provenance rejected")
        publication["lines"] = fixtureLines; try writePublication()

        publication["mediaId"] = "WRONG1234AA"; try writePublication()
        check(read()?.timeline == nil, "Another video cannot borrow lyrics")
        publication["mediaId"] = "DEMO12345AA"; publication["title"] = "Night Signal (Remix)"; try writePublication()
        check(read()?.timeline == nil, "Version/title mismatch rejected")
        publication["title"] = MobileDemo.track.title; publication["artist"] = "Other Artist"; try writePublication()
        check(read()?.timeline == nil, "Artist mismatch rejected")
        publication["artist"] = MobileDemo.track.artist
        publication["expiresAt"] = now.timeIntervalSince1970 - 1; try writePublication()
        check(read()?.timeline == nil, "Expired lyric publication removed")
        publication["expiresAt"] = now.timeIntervalSince1970 + 80; try writePublication()
        check(read()?.timeline == nil, "Extended untrusted lifetime rejected")
        publication["expiresAt"] = now.timeIntervalSince1970 + 8
        publication["timing"] = "mixed"; try writePublication()
        check(read()?.timeline?.timingQuality == .estimatedWords, "Mixed timing not called exact")
        check(read()?.timeline?.lines.flatMap(\.words).allSatisfy(\.isEstimated) == true, "Unproven mixed cues stay estimates")
        publication["timing"] = "line"; try writePublication()
        check(read()?.timeline?.timingQuality == .line, "Line provenance retained")
        publication["timing"] = "untimed"; try writePublication()
        let untimed = read()!.timeline!
        check(untimed.lines.allSatisfy { $0.words.isEmpty && $0.start == 0 && $0.end == 0 }, "Untimed content receives no fake clock")
        check(untimed.activeLineIndex(at: 8) == nil, "Untimed content cannot highlight")
        publication["timing"] = "word"; publication["lines"] = [["text": "Whole line pretends timing", "start": 0.0, "end": 48.0,
            "words": [["text": "Whole line pretends timing", "start": 0.0, "end": 48.0]]]]
        try writePublication()
        check(!session.applyTimeline(read()!.timeline!, sessionID: session.sessionID), "Whole-line cue cannot pose as word timing")
        publication["lines"] = fixtureLines; try writePublication()

        frame["isAdvertisement"] = true; try writeFrame()
        check(read() == nil, "Ads hidden")
        frame["isAdvertisement"] = false; frame["buffering"] = true; try writeFrame()
        check(read() == nil, "Buffering has no advancing clock")
        frame["buffering"] = false; frame["connected"] = false; try writeFrame()
        check(read() == nil, "Disconnected input hidden")
        frame["connected"] = true; frame["playbackRate"] = 8.0; try writeFrame()
        check(read() == nil, "Unsupported rate is rejected, never silently clamped")
        frame["playbackRate"] = 1.0; frame["pageURL"] = "https://music.youtube.com.evil/watch"; try writeFrame()
        check(read() == nil, "Untrusted web origin rejected")
        frame["pageURL"] = "https://music.youtube.com/watch"; try writeFrame()
        check(MacBridgePreviewAdapter(directory: directory).read(now: now.addingTimeInterval(5), uptime: uptime + 5) == nil, "Stale playing clock hidden")
        frame["paused"] = true; try writeFrame()
        check(MacBridgePreviewAdapter(directory: directory).read(now: now.addingTimeInterval(5), uptime: uptime + 5) == nil, "Pause requires a fresh matching native lease")
        let leases = directory.appendingPathComponent("BridgeSessions")
        try FileManager.default.createDirectory(at: leases, withIntermediateDirectories: true)
        let lease: [String: Any] = ["sessionID": nativeSession, "tabId": 23, "documentID": "test-document", "sequence": 7,
            "connected": true, "publishedAt": now.timeIntervalSince1970 + 5, "receivedAt": now.timeIntervalSince1970 + 5,
            "receivedUptime": uptime + 5]
        try JSONSerialization.data(withJSONObject: lease).write(to: leases.appendingPathComponent(nativeSession + ".json"))
        let paused = MacBridgePreviewAdapter(directory: directory).read(now: now.addingTimeInterval(5), uptime: uptime + 5)
        check(paused != nil && paused!.position == 8 && !paused!.isPlaying, "Fresh lease preserves a frozen paused clock")

        let model = MobileAppModel(automaticallyConnect: false, cacheDirectory: directory.appendingPathComponent("cache"))
        check(model.state.track == nil, "No implicit player permission/connection")
        model.actions.useDemo()
        check(model.state.isDemo && model.state.track == MobileDemo.track, "Original demo is explicit")
        check(model.state.timeline?.source.contains("authored") == true, "Demo timing is honestly identified")
        model.actions.seek(9)
        check(abs(model.state.position - 9) < 0.05, "Demo seek works")
        model.actions.playPause()
        check(!model.state.isPlaying, "Demo pauses")
        model.actions.seek(21)
        check(abs(model.state.position - 21) < 0.001 && !model.state.isPlaying, "Paused seek stays frozen")
        model.actions.setStyle(.constellation)
        check(model.state.style == .constellation, "Style switches immediately")
        model.actions.openLyricMode()
        check(model.state.fullScreenLyrics, "Optional full app canvas opens")
        model.actions.closeLyricMode()
        check(!model.state.fullScreenLyrics, "Optional full app canvas returns")
        model.actions.seek(.nan)
        check(model.state.position.isFinite, "Invalid seek rejected")
        model.actions.seek(999)
        check(model.state.position == 48, "Seek bounded to recording")
        check(!model.state.canStartLiveActivity, "Mac preview cannot start actual Live Activity")
        model.actions.seek(21)
        var pausedPublications = 0
        let pausedSubscription = model.objectWillChange.sink { pausedPublications += 1 }
        model.setForeground(true)
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        model.setForeground(false)
        check(model.state.position == 21, "Paused foreground clock remains frozen")
        check(pausedPublications == 0, "Paused scene does not republish every animation frame")
        pausedSubscription.cancel()
        let empty = MobileAppModel(automaticallyConnect: false, cacheDirectory: directory.appendingPathComponent("empty-cache"))
        var emptyPublications = 0
        let emptySubscription = empty.objectWillChange.sink { emptyPublications += 1 }
        empty.setForeground(true)
        RunLoop.main.run(until: Date().addingTimeInterval(1.1))
        empty.setForeground(false)
        check(empty.state.track == nil && !empty.state.isPlaying, "Idle source remains disconnected")
        check(emptyPublications == 0, "Empty scene does not republish every animation frame")
        emptySubscription.cancel()
        model.setForeground(false)
        print("Mobile integration: \(checks) route/recording/bridge/lifecycle/demo checks passed")
    }
}
