import AppKit
import Foundation

private final class FakeSafariBackend: SafariMusicPlayerBackend {
    var running: NativePlayerProcess? = .init(pid: 707, launchStamp: 1)
    var permission: NativeMusicAccess = .allowed
    var requests: [Bool] = []
    var listed: [SafariMusicTab] = [.init(windowID: 10, index: 2, url: "https://music.youtube.com/watch?v=video1")]
    var pages: [Int: [String: Any]] = [:]
    var errors: Error?
    var evals: [String] = []
    var result = "{\"id\":\"unused\",\"ok\":true}"
    var lastCommandID = ""
    var quitDuringEvaluation = false
    let wall: Double = Date().timeIntervalSince1970
    let uptime: Double = ProcessInfo.processInfo.systemUptime
    var evaluationsOnMain: [Bool] = []
    var pendingResults = 0
    var resultTimeouts: [Double] = []
    func isInstalled() -> Bool { true }
    func process() -> NativePlayerProcess? { running }
    func access(process: NativePlayerProcess, request: Bool) -> NativeMusicAccess { requests.append(request); return permission }
    func tabs(process: NativePlayerProcess) throws -> [SafariMusicTab] { if let errors { throw errors }; return listed }
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess) throws -> String {
        evals.append(script); evaluationsOnMain.append(Thread.isMainThread); if let errors { throw errors }; if quitDuringEvaluation { running = nil }
        if script.contains("return 'queued'") {
            if let start = script.range(of: "c="), let end = script.range(of: ";if(location.origin", range: start.upperBound..<script.endIndex),
               let data = String(script[start.upperBound..<end.lowerBound]).data(using: .utf8),
               let command = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { lastCommandID = command["id"] as? String ?? "" }
            return "queued"
        }
        if script.contains("results.get(") { if pendingResults > 0 { pendingResults -= 1; return "pending" }; return "{\"id\":\"\(lastCommandID)\",\"ok\":true}" }
        return String(data: try JSONSerialization.data(withJSONObject: pages[tab.id] ?? [:]), encoding: .utf8)!
    }
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess, timeout: TimeInterval) throws -> String {
        resultTimeouts.append(timeout); return try evaluate(script, tab: tab, process: process)
    }
    func page(tab: SafariMusicTab? = nil, sequence: Int = 1, position: Double = 24, paused: Bool = false, document: String = "document-a", mediaID: String = "video1", sampled: Double? = nil) -> [String: Any] {
        let tab = tab ?? listed[0]
        return ["snapshot": ["source": "page-cannot-pick-source", "mediaId": mediaID, "title": "Song 日本語", "artist": "Artist", "album": "Album", "pageURL": tab.url,
            "position": position, "duration": 200, "playbackRate": 1.25, "paused": paused, "buffering": false, "isAdvertisement": false,
            "observedAt": sampled ?? wall, "sampledAt": sampled ?? wall, "sampleMonotonic": uptime, "documentID": document, "clockRevision": 1,
            "sequence": sequence, "event": "heartbeat", "connected": true]]
    }
}

@main struct SafariPlayerFixture {
    @MainActor static func main() async throws {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) { count += 1; if !condition() { fatalError("Safari check failed: \(name)") } }
        func fails(_ action: () throws -> Void, _ name: String) { do { try action(); fatalError("Safari unexpectedly accepted: \(name)") } catch { count += 1 } }
        let backend = FakeSafariBackend()
        let engine = SafariMusicPlayerEngine(backend: backend, scripts: [:], clock: { (backend.wall, backend.uptime) })
        let tab = backend.listed[0]
        backend.pages[tab.id] = backend.page()
        var polled = engine.poll()
        check(polled.0.count == 1 && polled.1.isConnected, "Known background tab connects")
        let first = polled.0[0]
        check(first.source == "youtube-music-safari", "Page cannot impersonate another source")
        check(first.tabId == tab.id && first.title.contains("日本語"), "Scoped window/index endpoint and Unicode")
        check(first.playbackRate == 1.25 && first.position == 24, "Actual media clock/rate retained")
        check(abs(first.estimatedPosition(at: Date(timeIntervalSince1970: backend.wall + 1), uptime: backend.uptime + 1) - 25.25) < 0.001, "Clock interpolates from real sample")
        check(backend.requests.allSatisfy { !$0 }, "Polling never asks for Automation")
        polled = engine.poll()
        check(polled.0.count == 1 && polled.0[0].sequence == first.sequence, "Same heartbeat stays admitted without blanking")
        check(polled.0[0].receivedAt == first.receivedAt, "Same heartbeat never renews source clock")
        for action in ["playPause", "next", "previous", "seekTo", "seekOffset"] { try engine.send(action: action, snapshot: first, position: action.hasPrefix("seek") ? 12 : nil); count += 1 }
        backend.pendingResults = 14; backend.resultTimeouts = []; let postsBefore = backend.evals.filter { $0.contains("return 'queued'") }.count
        let delayedAt = ProcessInfo.processInfo.systemUptime
        try engine.send(action: "next", snapshot: first, position: nil)
        let delayedElapsed = ProcessInfo.processInfo.systemUptime - delayedAt
        check(delayedElapsed >= 0.3 && delayedElapsed < 1.4, "A confirmation after300ms succeeds")
        check(backend.evals.filter { $0.contains("return 'queued'") }.count == postsBefore + 1, "Delayed confirmation never repeats command or UUID")
        check(zip(backend.resultTimeouts, backend.resultTimeouts.dropFirst()).allSatisfy { $0.0 > $0.1 }, "Every result request inherits decreasing absolute deadline")
        backend.pendingResults = 1_000; let timeoutAt = ProcessInfo.processInfo.systemUptime
        fails({ try engine.send(action: "next", snapshot: first, position: nil) }, "Unconfirmed action has finite retirement")
        check(ProcessInfo.processInfo.systemUptime - timeoutAt >= 1.35 && ProcessInfo.processInfo.systemUptime - timeoutAt < 1.65, "Command timeout is absolute1.4seconds")
        backend.pendingResults = 0
        fails({ try engine.send(action: "eval", snapshot: first, position: nil) }, "No arbitrary command")
        fails({ try engine.send(action: "seekTo", snapshot: first, position: .nan) }, "NaN seek")
        fails({ try engine.send(action: "seekTo", snapshot: first, position: -1) }, "Negative absolute seek")
        fails({ try engine.send(action: "seekOffset", snapshot: first, position: 3_601) }, "Offset bounded to probe contract")
        check(backend.evals.contains { $0.contains("document-a") && $0.contains("location.origin") }, "Control checks actual page document and origin")
        backend.pages[tab.id] = backend.page(sequence: 2, mediaID: "video2")
        let queueAdvance = engine.poll().0.first
        check(queueAdvance?.playbackStartedAt == first.playbackStartedAt, "Natural queue advance does not fabricate a new playback run")
        fails({ try engine.send(action: "next", snapshot: first, position: nil) }, "Old track fails closed")
        backend.pages[tab.id] = backend.page(sequence: 1, document: "document-b")
        let replacement = engine.poll().0[0]
        fails({ try engine.send(action: "next", snapshot: first, position: nil) }, "Reused tab index cannot control old document")
        check(replacement.documentID == "document-b", "Page replacement admitted")
        backend.permission = .needsPermission; polled = engine.poll()
        check(polled.0.isEmpty && polled.1.needsAccess, "Permission closes old snapshots")
        _ = engine.requestAccess(); check(backend.requests.last == true, "Explicit setup can request")
        backend.permission = .denied; check(engine.poll().1.message.contains("denied"), "Denied diagnostics")
        backend.permission = .allowed
        backend.errors = SafariMusicError.javascriptDisabled; polled = engine.poll()
        check(polled.0.isEmpty && polled.1.needsJavaScript && polled.1.message.contains("Apple Events"), "JS developer setting diagnosed")
        backend.errors = nil; backend.running = nil; check(engine.poll().0.isEmpty && !engine.poll().1.isRunning, "Stopped Safari never launched")
        backend.running = .init(pid: 707, launchStamp: 2); backend.pages[tab.id] = backend.page()
        let restarted = engine.poll().0[0]
        check(restarted.nativeSessionID != first.nativeSessionID, "PID reuse has new host session")
        backend.pages[tab.id] = backend.page(sampled: backend.wall - 4)
        check(engine.poll().0.isEmpty, "Stale source sample cannot be refreshed by receipt")
        backend.pages[tab.id] = backend.page(position: .nan)
        // JSON cannot represent NaN; boundary rejects corrupted numbers before decoding.
        backend.pages[tab.id] = backend.page(position: -1)
        check(engine.poll().0.isEmpty, "Negative clock rejected")
        backend.pages[tab.id] = backend.page(sequence: 3)
        var page = backend.pages[tab.id]!, snapshot = page["snapshot"] as! [String: Any]
        snapshot["pageURL"] = "https://evil.example/"; page["snapshot"] = snapshot; backend.pages[tab.id] = page
        check(engine.poll().0.isEmpty, "Redirected page origin fails closed")
        for url in ["http://music.youtube.com/", "https://music.youtube.com.evil.test/", "https://user@music.youtube.com/", "https://music.youtube.com:444/", "file:///music.youtube.com"] { check(SafariMusicTab.source(for: url) == nil, "Reject \(url)") }
        for (url, source) in [("https://music.youtube.com/watch?v=x", "youtube-music-safari"), ("https://open.spotify.com/track/x", "spotify-safari"), ("https://music.apple.com/us/song/x/1", "apple-music-safari")] { check(SafariMusicTab.source(for: url) == source, "Supported \(source)") }
        let spotify = SafariMusicTab(windowID: 11, index: 3, url: "https://open.spotify.com/track/x")
        backend.listed = [tab, spotify, SafariMusicTab(windowID: 12, index: 1, url: "https://example.com/")]
        backend.pages[tab.id] = backend.page(sequence: 4, paused: true)
        backend.pages[spotify.id] = backend.page(tab: spotify, mediaID: "spotify:track:x")
        polled = engine.poll(); check(polled.0.count == 2, "All known music tabs available to service arbitration")
        check(polled.0.contains { $0.source == "spotify-safari" && !$0.paused }, "Separate Safari service identities")
        let playing = polled.0.first { $0.source == "spotify-safari" }!
        check(playing.playbackStartedAt != nil, "Host supplies playback start epoch")
        backend.pages[spotify.id] = backend.page(tab: spotify, sequence: 2, mediaID: "spotify:track:x")
        check(engine.poll().0.first { $0.source == "spotify-safari" }!.playbackStartedAt == playing.playbackStartedAt, "Heartbeat does not steal recency")
        backend.listed = [tab]; backend.pages[tab.id] = backend.page(sequence: 5)
        var nativePage = backend.pages[tab.id]!
        nativePage["nativeLyrics"] = ["protocolVersion":1,"mediaId":"video1","documentID":"document-a","sourceSequence":5,"capturedAt":backend.wall,"revision":"valid_revision","status":"untimed","source":"YouTube Music","lines":[],"plainLines":["歌詞 Hindi lyrics"]] as [String:Any]
        nativePage["preferences"] = [["mode":"macBeats","style":"Blue Lock","textMode":"romanized","createdAt":backend.wall],["mode":"macBeats","style":"not-a-style","createdAt":backend.wall],["mode":"bad","createdAt":backend.wall],["mode":"macBeats","createdAt":backend.wall-5]]
        backend.pages[tab.id] = nativePage; let native = engine.poll().0[0]
        check(engine.nativeLyrics.count == 1, "Bound native YouTube text collected")
        let record = try JSONSerialization.jsonObject(with: engine.nativeLyrics["document-a"]!) as! [String:Any]
        check(record["nativeSessionID"] as? String == native.nativeSessionID && record["tabId"] as? Int == native.tabId, "Native host stamps session and tab")
        let requests = engine.takePreferences(); check(requests.count == 1 && engine.takePreferences().isEmpty, "Only approved styles/modes drained once")
        let request = try JSONSerialization.jsonObject(with: requests[0]) as! [String:Any]
        check(request["mediaId"] as? String == "video1" && request["tabId"] as? Int == tab.id && request["id"] is String, "Preference belongs to observed track/endpoint")
        check(request["createdAt"] as? Double == backend.wall, "Original preference time is preserved; stale offline choices are not re-dated")
        let stableRecord = engine.nativeLyrics["document-a"]!; _ = engine.poll()
        check(engine.nativeLyrics["document-a"] == stableRecord, "Same native revision retains original host receipt")
        var invalidNative = nativePage["nativeLyrics"] as! [String:Any]; invalidNative["revision"] = "bad/new"; nativePage["nativeLyrics"] = invalidNative
        backend.pages[tab.id] = nativePage; _ = engine.poll(); check(engine.nativeLyrics["document-a"] == stableRecord, "Malformed native payload never replaces verified record")
        var noClock = backend.page(sequence: 6); var noClockValue = noClock["snapshot"] as! [String:Any]; noClockValue["duration"] = NSNull(); noClock["snapshot"] = noClockValue; backend.pages[tab.id] = noClock
        check(engine.poll().0.isEmpty, "Title without an actual media duration/clock is unavailable")
        backend.pages[tab.id] = backend.page(sequence: 7); _ = engine.poll()
        let beforeMove = engine.poll().0[0]
        let movedTab = SafariMusicTab(windowID: 10, index: 4, url: tab.url); backend.listed = [movedTab]; backend.pages[movedTab.id] = backend.page(tab: movedTab, sequence: 8)
        let moved = engine.poll().0[0]
        check(moved.tabId != beforeMove.tabId && moved.playbackStartedAt == beforeMove.playbackStartedAt, "Moving a tab preserves its original playback-start epoch")
        fails({ try engine.send(action: "next", snapshot: beforeMove, position: nil) }, "Old tab index cannot control a relocated page")
        backend.quitDuringEvaluation = true; check(engine.poll().0.isEmpty, "Quit during IPC cannot publish ghosts"); backend.quitDuringEvaluation = false
        let orderBackend = FakeSafariBackend()
        let ordered = SafariMusicPlayerEngine(backend: orderBackend, scripts: [:], clock: { (orderBackend.wall, orderBackend.uptime) })
        let orderTab = orderBackend.listed[0]
        orderBackend.pages[orderTab.id] = orderBackend.page(sequence: 8); check(ordered.poll().0.count == 1, "Ordered source admitted")
        orderBackend.pages[orderTab.id] = orderBackend.page(sequence: 7, mediaID: "changed-video")
        check(ordered.poll().0.isEmpty, "Lower sequence cannot bypass ordering by changing trackID")
        var artistUnavailable = orderBackend.page(sequence: 9), unavailableMetadata = orderBackend.page(sequence: 9)["snapshot"] as! [String:Any]
        unavailableMetadata["artist"] = ""; artistUnavailable["snapshot"] = unavailableMetadata; orderBackend.pages[orderTab.id] = artistUnavailable
        check(ordered.poll().0.first?.artist == "", "An unavailable artist does not hide a real titled media clock")

        // Actual public Safari dictionary and object descriptors, without sending events.
        let descriptor = SafariAppleEventBackend.object("bTab", selector: NSAppleEventDescriptor(int32: 2), container: SafariAppleEventBackend.object("cwin", selector: NSAppleEventDescriptor(int32: 10), form: "ID  "))
        check(descriptor.descriptorType == SafariAppleEventBackend.code("obj "), "Typed Safari tab specifier")
        check(descriptor.forKeyword(SafariAppleEventBackend.code("want"))?.typeCodeValue == SafariAppleEventBackend.code("bTab"), "Safari tab dictionary class")
        let absolute = try SafariAppleEventBackend.allOrdinal()
        check(absolute.descriptorType == typeAbsoluteOrdinal && absolute.data == NSAppleEventDescriptor(enumCode: SafariAppleEventBackend.code("all ")).data, "Typed all-tabs absolute ordinal is available")
        let dictionary = URL(fileURLWithPath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Resources/Safari.sdef")
        if FileManager.default.fileExists(atPath: dictionary.path) {
            let xml = try XMLDocument(contentsOf: dictionary)
            let commands = try xml.nodes(forXPath: "//command[@name='do JavaScript'][@code='sfridojs']/parameter[@name='in'][@code='dcnm']")
            let properties = try xml.nodes(forXPath: "//class[@name='tab'][@code='bTab']/property[@name='URL'][@code='pURL']")
            check(commands.count == 1, "Safari doJS exact dictionary event")
            check(properties.count == 1, "Safari URL property")
        }
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        // The production actor/queue boundary with actual files; no app is launched.
        let asyncBackend = FakeSafariBackend(); let asyncTab = asyncBackend.listed[0]
        var asyncPage = asyncBackend.page()
        asyncPage["nativeLyrics"] = ["protocolVersion":1,"mediaId":"video1","documentID":"document-a","sourceSequence":1,"capturedAt":asyncBackend.wall,"revision":"async_revision","status":"untimed","source":"YouTube Music","lines":[],"plainLines":["Test lyrics"]] as [String:Any]
        asyncPage["preferences"] = [["mode":"macBeats","textMode":"romanized","createdAt":asyncBackend.wall]]
        asyncBackend.pages[asyncTab.id] = asyncPage
        let support = output.appendingPathComponent("Support", isDirectory: true); try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let chromeNative = support.appendingPathComponent("native-youtube-lyrics.json"); try Data("chrome-do-not-touch".utf8).write(to: chromeNative)
        try JSONSerialization.data(withJSONObject: ["mediaId":"video1","expiresAt":Date().timeIntervalSince1970+10,"mode":"macBeats"]).write(to: support.appendingPathComponent("browser-lyrics.json"))
        let adapter = SafariMusicPlayers(backend: asyncBackend, scripts: [:], supportDirectory: support)
        adapter.start()
        for _ in 0..<40 where adapter.snapshots.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        check(adapter.snapshots.count == 1 && adapter.status.isConnected, "Actor receives worker snapshots")
        check(asyncBackend.evaluationsOnMain.allSatisfy { !$0 }, "AppleEvents and JSON evaluation stay off main thread")
        check(asyncBackend.requests.allSatisfy { !$0 }, "Actor background start never asks consent")
        adapter.select(adapter.snapshots[0])
        for _ in 0..<40 where !FileManager.default.fileExists(atPath: adapter.nativeLyricsURL.path) { try await Task.sleep(for: .milliseconds(25)) }
        check(FileManager.default.fileExists(atPath: adapter.nativeLyricsURL.path), "Selected Safari native lyrics use dedicated file")
        check(FileManager.default.fileExists(atPath: adapter.preferenceURL.path), "Safari preference has independent file")
        let chromeNativeAfter = try Data(contentsOf: chromeNative)
        check(chromeNativeAfter == Data("chrome-do-not-touch".utf8), "Safari never overwrites Chrome native lyrics")
        check(asyncBackend.evals.contains { $0.contains("expiresAt") && $0.contains("video1") }, "Existing approved publication read on worker")
        adapter.stop(); check(adapter.snapshots.isEmpty, "Stop clears published state immediately")
        try await Task.sleep(for: .milliseconds(120))
        check(adapter.snapshots.isEmpty && !FileManager.default.fileExists(atPath: adapter.nativeLyricsURL.path), "Stop retires work and Safari native file")
        let stoppedEvaluations = asyncBackend.evals.count; adapter.requestAccess(); try await Task.sleep(for: .milliseconds(120))
        check(asyncBackend.evals.count == stoppedEvaluations && adapter.snapshots.isEmpty, "Late explicit-permission callback cannot restart a stopped poller")
        let installed = SafariPageBridge.install(for: tab.url, scripts: ["probe.js": "globalThis.testProbeLoaded=true;", "native-lyrics.js": "globalThis.testNativeLoaded=true;", "lyrics-protocol.js": "globalThis.testProtocolLoaded=true;", "lyrics-panel.js": "globalThis.testPanelLoaded=true;"])!
        try Data(installed.utf8).write(to: output.appendingPathComponent("bridge.js"))
        let read = SafariPageBridge.read(publication: try JSONSerialization.data(withJSONObject: ["mediaId":"v1","expiresAt":9_999_999_999.0,"mode":"macBeats"]))
        let command = SafariPageBridge.command(["id":"cmd", "action":"next", "mediaId":"v1"], document: "doc", source: "youtube-music-safari")
        let node = """
        import fs from 'node:fs';import vm from 'node:vm';import strictAssert from 'node:assert/strict';let nodeChecks=0;const assert=Object.assign((...args)=>{nodeChecks++;return strictAssert(...args);},{equal:(...args)=>{nodeChecks++;return strictAssert.equal(...args);}});
        const callbacks=[];const events=[];const published=[];const played=[];
        const context={location:{origin:'https://music.youtube.com'},Date,Map,Set,JSON,globalThis:null,window:null};context.window=context;context.globalThis=context;
        context.addEventListener=(n,f)=>callbacks.push(f);context.postMessage=(m,o)=>events.push([m,o]);
        context.macBeatsLyricsPanel={updatePublication:p=>published.push(p),updatePlayback:p=>played.push(p)};
        vm.createContext(context);const script=fs.readFileSync(new URL('./bridge.js',import.meta.url),'utf8');vm.runInContext(script,context);
        assert.equal(context.chrome,undefined);assert(context.testProbeLoaded&&context.testNativeLoaded&&context.testProtocolLoaded&&context.testPanelLoaded);
        const b=context.__macBeatsSafariBridgeV1;assert(b);assert.equal(context.macBeatsSafariTransport,b.transport);
        const snapshot={documentID:'doc',mediaId:'v1',sequence:1};context.snapshot=snapshot;context.callbacks=callbacks;vm.runInContext("callbacks[0]({source:window,origin:'https://music.youtube.com',data:{channel:'verciclone-playback-v1',snapshot}})",context);
        assert.equal(b.snapshot,snapshot);assert.equal(played.length,1);
        vm.runInContext("callbacks[0]({source:window,origin:'https://evil.example',data:{channel:'verciclone-playback-v1',snapshot:{mediaId:'bad'}}})",context);assert.equal(b.snapshot.mediaId,'v1');
        vm.runInContext(\(String(data: try JSONSerialization.data(withJSONObject: read, options: .fragmentsAllowed), encoding: .utf8)!),context);assert.equal(published.length,1);
        b.publish({mediaId:'wrong',expiresAt:9999999999});assert.equal(published.length,1);
        assert.equal(vm.runInContext(\(String(data: try JSONSerialization.data(withJSONObject: command, options: .fragmentsAllowed), encoding: .utf8)!),context),'queued');assert.equal(events.length,1);
        snapshot.documentID='replaced';assert.equal(vm.runInContext(\(String(data: try JSONSerialization.data(withJSONObject: command, options: .fragmentsAllowed), encoding: .utf8)!),context),'stale');assert.equal(events.length,1);
        const response=await b.transport.sendMessage({type:'lyricsStatus'});assert.equal(response.publication.mediaId,'v1');
        await b.transport.sendMessage({type:'lyricsPreference',mode:'macBeats',textMode:'romanized'});assert.equal(b.preferences.length,1);
        assert(Number.isFinite(b.preferences[0].createdAt));b.hostBeat=Date.now()/1000-5;
        assert.equal((await b.transport.sendMessage({type:'lyricsPreference',mode:'default'})).ok,false);assert.equal(b.preferences.length,1);
        assert.equal((await b.transport.sendMessage({type:'lyricsStatus'})).publication,null);
        vm.runInContext(\(String(data: try JSONSerialization.data(withJSONObject: read, options: .fragmentsAllowed), encoding: .utf8)!),context);
        assert.equal(b.preferences.length,0);assert.equal((await b.transport.sendMessage({type:'lyricsPreference',mode:'macBeats'})).ok,true);assert.equal(b.preferences.length,1);
        assert.equal(callbacks.length,1);vm.runInContext(script,context);assert.equal(callbacks.length,1);
        const foreign={location:{origin:'https://evil.example'},window:null};foreign.window=foreign;vm.createContext(foreign);assert.equal(vm.runInContext(script,foreign),'invalid');assert.equal(foreign.testProbeLoaded,undefined);assert.equal(foreign.testNativeLoaded,undefined);assert.equal(foreign.macBeatsSafariTransport,undefined);
        fs.writeFileSync(new URL('./page-bridge-verification.json',import.meta.url),JSON.stringify({passed:true,checks:nodeChecks}));console.log('Safari page transport:'+nodeChecks+' checks passed');
        """
        try Data(node.utf8).write(to: output.appendingPathComponent("bridge-test.mjs"))
        try JSONSerialization.data(withJSONObject: ["passed":true,"checks":count,"scope":"Injected transport; typed Safari dictionary/descriptors; real worker/actor and dedicated file lifecycle. No live Safari permission or playback."] , options: [.prettyPrinted,.sortedKeys]).write(to: output.appendingPathComponent("verification.json"))
        print("Safari player adapter: \(count) checks passed")
    }
}
