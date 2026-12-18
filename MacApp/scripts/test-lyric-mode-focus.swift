import AppKit
import CryptoKit

private final class FocusNoNetwork: URLProtocol {
    static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}
@MainActor private final class FocusClock { var now = 100.0 }

/// Uses production geometry, rendering, settings and coordinator code. The
/// synthetic display stays unordered; no music app, audio or lock API is used.
@main @MainActor enum LyricModeFocusTests {
    private static var checks = 0
    private static func check(_ value: @autoclosure () -> Bool, _ message: String) {
        checks += 1; precondition(value(), message)
    }
    private static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0]+descendants($0) } }
    private static func hash(_ value: String) -> String { SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined() }
    private static func policyChecks() {
        let canvas = CGRect(x: 50, y: 80, width: 1728, height: 1117)
        let ordinary = CGRect(x: 222.8, y: 234.957, width: 1382.4, height: 944.464)
        for preferred in [ordinary,canvas] {
            for safe in [CGRect(x:74,y:104,width:1680,height:703),CGRect(x:74,y:104,width:1348,height:883),CGRect(x:74,y:500,width:1200,height:320)] {
                for fraction: CGFloat in [0.33,0.4028,0.43,0.445,0.47,0.48,0.5,0.55,0.7,0.76] {
                    let padding = min(CGFloat(90),safe.height*0.45)
                    let expected = min(safe.maxY-padding,max(safe.minY+padding,preferred.minY+preferred.height*fraction))
                    let start = ordinary.minY+ordinary.height*fraction
                    var last: CGFloat?
                    for step in 0...100 {
                        let p = Double(step)/100, progress = CGFloat(p)
                        let viewport = CGRect(x:ordinary.minX+(safe.minX-ordinary.minX)*progress,y:ordinary.minY+(safe.minY-ordinary.minY)*progress,width:ordinary.width+(safe.width-ordinary.width)*progress,height:ordinary.height+(safe.height-ordinary.height)*progress)
                        let reference = LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:preferred,safe:safe,progress:p)
                        let local = reference.localY(fraction,in:viewport,clearance:90), global = viewport.minY+local
                        if step == 0 { check(local == viewport.height*fraction,"Zero mode progress must be exact ordinary geometry") }
                        check(abs(global-(start+(expected-start)*progress))<0.000_001,"Focus must interpolate actual ordinary position continuously")
                        if let last { check(abs(global-last)<=abs(expected-start)/100+0.000_001,"Focus must not re-center or jump") }
                        if step == 100 { check(global>=safe.minY+padding && global<=safe.maxY-padding,"Final focus must retain glyph clearance") }
                        last = global
                    }
                }
            }
        }
    }
    private static func emptyCueColdEntry() {
        let size = CGSize(width:1728,height:1117),full = CGRect(origin:.zero,size:size)
        let viewport = CGRect(x:24,y:24,width:1680,height:703)
        let preferred = CGRect(x:172.8,y:1117*0.13872516556,width:1382.4,height:1117*0.84553600993)
        let words = ["We","find","a","place"].map { RenderedWord(text:$0,lineID:0) }
        let renderer = LyricRendererView(frame:full)
        renderer.setDisplayScale(2);renderer.setRenderingEnabled(true)
        // Manual/Reduce Motion entry may configure geometry before source state.
        renderer.setPresentationViewport(viewport,expandedContext:true,focusReference:.init(canvas:full,ordinary:full,preferred:preferred,safe:viewport,progress:1))
        renderer.update(.init(words:words,activeIndex:1,progress:0.4,style:.shinobi,animationIntensity:0,playing:true,typographyReferenceSize:size))
        let scene = renderer.subviews.compactMap { $0 as? ConstellationRendererView }.first!
        check(abs(scene.nodePresentation[1]!.position.y+viewport.minY-(preferred.minY+preferred.height*0.48))<0.01,"Cold first cue must retain the saved normal lock focus")
        renderer.setRenderingEnabled(false)
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        policyChecks(); emptyCueColdEntry()
        let pureChecks = checks
        let output = URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/lyric-mode-focus-tests")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let home = URL(fileURLWithPath:ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!)
        let support = home.appendingPathComponent("Support")
        check(support.standardizedFileURL != ChromePlaybackReader.fileURL.deletingLastPathComponent().standardizedFileURL,"Fixture support must be isolated")
        try FileManager.default.createDirectory(at:support.appendingPathComponent("Overrides"),withIntermediateDirectories:true)
        let suite = "MacBeatsLyricModeFocus.\(UUID().uuidString)",defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let settings = AppSettings(defaults:defaults)
        settings.keepLyricsVisible = true; settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.lockStyle = .shinobi;settings.lockFontName = "System";settings.lockFontScale = 1
        settings.lockAutoSync = false;settings.lockAnimationIntensity = 0;settings.animationIntensity = 0
        settings.lockCustomRegionEnabled = true
        settings.lockLyricsRegion = .init(x:0.1,y:0.13872516556,width:0.8,height:0.84553600993)
        settings.lyricModeClockPosition = .init(x:0.18,y:0.94)
        settings.lyricModeClockStyle = .digital;settings.lyricModeWallpaper = .blackPaint
        let display = DisplayDescriptor(id:"fixture:lyric-focus",legacyID:"844",name:"Negative-origin lyric focus",frame:.init(x:-1828,y:-1217,width:1728,height:1117),scale:2,isPrimary:true)
        var topology = DisplayTopology(displays:[display])
        guard let screen = NSScreen.screens.first else { preconditionFailure("Native focus fixture needs one screen") }
        let clock = FocusClock()
        let overlay = OverlayController(topologyProvider:{topology},screenProvider:{_ in screen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{clock.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [FocusNoNetwork.self]
        let session = URLSession(configuration:configuration);defer { session.invalidateAndCancel() }
        let provider = LyricsProvider(cacheDirectory:support.appendingPathComponent("Lyrics"),session:session)
        let coordinator = PlaybackCoordinator(settings:settings,overlays:overlay,supportDirectory:support,lyricsProvider:provider,enablesNativePlayers:false)
        defer { coordinator.stop();topology = .init(displays:[]);overlay.refreshDisplays() }
        let mediaID = "OwnFocus001"
        let lyrics = LyricsParser.lrc("[00:00.00]<00:00.00>We <00:20.00>find <00:40.00>a <01:00.00>place<01:20.00>\n[01:30.00]<01:30.00>Stay <01:50.00>here<02:10.00>",duration:180,source:"Imported LRC")!
        let body = try JSONSerialization.jsonObject(with:JSONEncoder().encode(lyrics))
        try JSONSerialization.data(withJSONObject:["version":1,"lyrics":body]).write(to:support.appendingPathComponent("Overrides/"+hash("youtube:"+mediaID)+".json"))
        let now = Date().timeIntervalSince1970,uptime = ProcessInfo.processInfo.systemUptime
        let playback: [String:Any] = ["protocolVersion":1,"source":"youtube-music-chrome","tabId":844,"mediaId":mediaID,"title":"Own focus fixture","artist":"Mac Beats","pageURL":"https://music.youtube.com/watch?v="+mediaID,"duration":180,"position":25,"playbackRate":1,"paused":false,"buffering":false,"isAdvertisement":false,"observedAt":now,"receivedAt":now,"sampledAt":now,"receivedUptime":uptime,"sampleAgeAtReceipt":0,"sequence":1,"event":"fixture","connected":true,"documentID":"own-focus-fixture"]
        try JSONSerialization.data(withJSONObject:playback).write(to:support.appendingPathComponent("playback.json"),options:.atomic)
        func pump(_ seconds:Double = 0.15) { RunLoop.main.run(until:Date().addingTimeInterval(seconds)) }
        func settle() { clock.now += 2;overlay.sampleTransitions(at:clock.now) }
        func report() -> [String:Any] { overlay.qualityDiagnostics.first! }
        func renderer() -> LyricRendererView {
            let number = report()["windowNumber"] as! Int
            return descendants(NSApp.windows.first{$0.windowNumber==number}!.contentView!).compactMap{$0 as? LyricRendererView}.first!
        }
        func activeY() -> CGFloat {
            let view = renderer(),scene = view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
            let viewport = view.qualityDiagnostics["viewport"] as! [Double]
            let index = report()["presentedCueIndex"] as! Int
            return scene.nodePresentation[index]!.position.y+viewport[1]
        }
        coordinator.start();pump(0.65);settle()
        check(coordinator.livePresentation.hasLyrics && coordinator.sourceLookupCount==1 && FocusNoNetwork.requests==0,"Local imported lyrics must load without network (lyrics:\(coordinator.livePresentation.hasLyrics), lookups:\(coordinator.sourceLookupCount), network:\(FocusNoNetwork.requests), status:\(coordinator.status))")
        overlay.transition(toLocked:true);pump();settle()
        let customNormalY = activeY(),expectedCustomY = display.frame.height*(0.13872516556+0.84553600993*0.48)
        check(abs(customNormalY-expectedCustomY)<0.01,"Ordinary lock placement must use saved custom region")
        overlay.transition(toLocked:false);pump();settle()
        coordinator.startDisplayLyricMode(on:display.id);pump();settle()
        check(report()["unlockedLyricMode"] as? Bool == true && report()["lyricMode"] as? Bool == true,"Actual coordinator must start manual display Lyric Mode")
        check(report()["style"] as? String == LyricVisualStyle.shinobi.rawValue,"Manual profile must use the lock lyric style")
        let customManualY = activeY()
        check(abs(customManualY-customNormalY)<0.01,"Coordinator preferredLyricRegion → Overlay preferredFocusFrame must preserve custom normal focus")
        check(abs(customManualY-display.frame.height*0.48)>50,"Manual custom mode must not silently use the full-canvas fallback")
        coordinator.stopDisplayLyricMode(on:display.id);pump();settle()
        settings.lockCustomRegionEnabled = false;pump();settle()
        overlay.transition(toLocked:true);pump();settle()
        let defaultNormalY = activeY()
        check(abs(defaultNormalY-display.frame.height*0.48)<0.01,"Disabling custom placement must restore ordinary full-canvas focus")
        overlay.transition(toLocked:false);pump();settle()
        coordinator.startDisplayLyricMode(on:display.id);pump();settle()
        let defaultManualY = activeY()
        check(abs(defaultManualY-defaultNormalY)<0.01,"Manual mode must use normal full-canvas focus when custom placement is disabled")
        check(FocusNoNetwork.requests==0 && coordinator.sourceLookupCount==1,"Mode appearance must reuse the same imported lyrics")
        check(NSApp.windows.allSatisfy{!$0.isVisible},"Fixture must never present a window")
        let result: [String:Any] = ["passed":true,"checks":checks,"policyAndColdChecks":pureChecks,"customNormalY":customNormalY,"customManualY":customManualY,"expectedCustomY":expectedCustomY,"defaultNormalY":defaultNormalY,"defaultManualY":defaultManualY,"productionCallPath":"AppSettings → PlaybackCoordinator.makeDisplayLyricModes → DisplayLyricModeSurface.preferredLyricRegion → OverlayController → LockModeTransition → native Naruto focus","networkRequests":FocusNoNetwork.requests,"windowsPresented":false,"audioOpened":false,"privateLockAPIUsed":false,"scope":"Actual production settings, coordinator, local imported lyrics and nonpresenting native overlay; one synthetic negative-origin display. Covers vertical focus and cold entry, not compositor FPS, authentication or physical monitor behavior."]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS \(checks) lyric-focus checks; production manual/default/custom placement, continuous geometry and empty-cue cold entry; no network, audio or presented windows")
    }
}
