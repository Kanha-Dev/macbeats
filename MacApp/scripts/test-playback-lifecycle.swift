import AppKit
import QuartzCore
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Runs the actual coordinator/timer/reader/override/overlay call path in a
/// temporary home, with nonpresented panels and private lock integration off.
@main enum PlaybackLifecycleTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let fixtureHome = ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!
        let support = URL(fileURLWithPath: fixtureHome).appendingPathComponent("Support")
        precondition(support.path != ChromePlaybackReader.fileURL.deletingLastPathComponent().path, "Refuse to touch production support files")
        try FileManager.default.createDirectory(at: support.appendingPathComponent("Overrides"), withIntermediateDirectories: true)
        let id = "OwnFixture1"
        let timed = LyricsParser.lrc("[00:05.00]<00:05.00>Carry <00:06.00>on<00:08.00>\n[00:10.00]<00:10.00>Keep <00:11.00>moving<00:13.00>", duration: 60, source: "Imported LRC")!
        let key = SHA256.hash(data: Data(("youtube:" + id).utf8)).map { String(format: "%02x", $0) }.joined()
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(timed))
        try JSONSerialization.data(withJSONObject: ["version": 1, "lyrics": body]).write(to: support.appendingPathComponent("Overrides/\(key).json"))
        let suite = "MacBeatsLockPlaybackFixture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.keepLyricsVisible = true; settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        settings.audioReactive = false; settings.ambientEnabled = true; settings.ambientMode = .perimeter; settings.lockLightsEnabled = true; settings.keepAwake = false
        settings.lockStyle = .simple; settings.style = .simple
        guard let screen = NSScreen.screens.first else { fatalError("An AppKit screen is required") }
        let descriptor = DisplayDescriptor(id: "uuid:fixture", legacyID: "1", name: "Own fixture", frame: NSRect(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true)
        var topology = DisplayTopology(displays:[descriptor])
        let overlays = OverlayController(topologyProvider: { topology }, screenProvider: { _ in screen }, observeDisplays: false, presentsWindows: false, usesLockIntegration: false, allowsUnpresentedAnimations: true)
        let coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support)
        var sequence = 0
        func write(paused: Bool = false, buffering: Bool = false, ad: Bool = false, connected: Bool = true, age: Double = 0, position: Double = 5.2) throws {
            sequence += 1
            let now = Date().timeIntervalSince1970 - age, uptime = ProcessInfo.processInfo.systemUptime - age
            let value: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 42,
                "mediaId": id, "title": "Own fixture", "artist": "Mac Beats", "pageURL": "https://music.youtube.com/watch?v=" + id,
                "duration": 60, "position": position, "playbackRate": 1, "paused": paused, "buffering": buffering, "isAdvertisement": ad,
                "observedAt": now, "receivedAt": now, "sampledAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
                "sequence": sequence, "event": "fixture", "connected": connected, "documentID": "own-fixture"]
            try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        }
        func pump(_ seconds: Double = 0.16) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func renderers(in view: NSView) -> [LyricRendererView] {
            (view as? LyricRendererView).map { [$0] } ?? view.subviews.flatMap { renderers(in: $0) }
        }
        func renderer() -> LyricRendererView {
            let number = overlays.qualityDiagnostics[0]["windowNumber"] as! Int
            return NSApp.windows.first { $0.windowNumber == number }!.contentView.map { renderers(in: $0).first! }!
        }
        func findMode(in view: NSView) -> MacBeatsLyricModeView? {
            if let mode = view as? MacBeatsLyricModeView { return mode }
            return view.subviews.compactMap { findMode(in: $0) }.first
        }
        let evidence = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/playback-lifecycle-1.12")
        try FileManager.default.createDirectory(at:evidence,withIntermediateDirectories:true)
        func report()->[String:Any] { overlays.qualityDiagnostics[0] }
        func opacity()->Double { report()["lyricVisibilityOpacity"] as! Double }
        func lightOpacity()->Double { report()["lightVisibilityOpacity"] as! Double }
        func capture(_ name:String) throws {
            let r = renderer(), panel = r.window!, size = descriptor.frame.size
            let width = Int(size.width*2),height = Int(size.height*2)
            let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.scaleBy(x:2,y:2)
            context.setFillColor(NSColor(srgbRed:0.12,green:0.17,blue:0.22,alpha:1).cgColor);context.fill(NSRect(origin:.zero,size:size))
            let mode = findMode(in:panel.contentView!)!
            mode.layoutSubtreeIfNeeded();mode.displayIfNeeded()
            if !mode.isHidden,let bitmap = mode.bitmapImageRepForCachingDisplay(in:mode.bounds) {
                mode.cacheDisplay(in:mode.bounds,to:bitmap)
                if let image = bitmap.cgImage { context.draw(image,in:mode.frame) }
            }
            if !r.isHidden,let image = r.renderTransitionSnapshot() {
                context.saveGState();context.setAlpha(opacity());context.draw(image,in:NSRect(origin:.zero,size:size));context.restoreGState()
            }
            let destination = CGImageDestinationCreateWithURL(evidence.appendingPathComponent(name+".png") as CFURL,UTType.png.identifier as CFString,1,nil)!
            CGImageDestinationAddImage(destination,context.makeImage()!,nil);precondition(CGImageDestinationFinalize(destination))
        }
        func assertRetired(_ label:String) {
            let value = report(), mode = value["lyricModeTransition"] as! [String:Any], ambient = value["ambient"] as! [String:Any]
            precondition(renderer().isHidden && opacity() == 0 && lightOpacity() == 0,label+" ends fully hidden")
            precondition(mode["clockRunning"] as? Bool == false && value["nativeClockRunning"] as? Bool == false && value["decorativeClockRunning"] as? Bool == false,label+" retires lyric clocks")
            precondition(value["metalClockRunning"] as? Bool == false && value["renderingEnabled"] as? Bool == false,label+" disables the lyric Metal clock and renderer")
            precondition(value["lyricModeClockRunning"] as? Bool == false && value["lyricModeMotionRunning"] as? Bool == false,label+" retires composition clocks")
            precondition(ambient["renderingEnabled"] as? Bool == false && ambient["animationClockRunning"] as? Bool == false,label+" retires GPU light clock")
            precondition(value["retainedLyricStates"] as? Int == 0,label+" releases retained cue")
            precondition(value["lockProgressAnimating"] as? Bool == false,label+" stops the player playback clock")
        }
        try write();coordinator.start();defer { coordinator.stop() };pump(0.8)
        overlays.transition(toLocked:true);pump(0.2)
        precondition(opacity() == 1 && lightOpacity() == 1)
        let window = report()["windowNumber"] as! Int, controlsWindow = report()["controlsWindowNumber"] as! Int
        let creations = overlays.createdSurfaceCount, lookups = coordinator.sourceLookupCount
        let rendererID = ObjectIdentifier(renderer()), textureBaseline = report()["textureAllocations"] as! Int
        var switchMeasurements:[[String:Any]] = []
        for style in LyricVisualStyle.allCases {
            try write()
            let started = ProcessInfo.processInfo.systemUptime
            settings.lockStyle = style
            let deadline = Date().addingTimeInterval(2)
            while report()["style"] as? String != style.rawValue && Date() < deadline { pump(0.002) }
            let row = report()
            precondition(row["style"] as? String == style.rawValue,"settings must reach live renderer")
            precondition(coordinator.sourceLookupCount == lookups,"style-only changes must not start lyrics lookup")
            precondition(overlays.createdSurfaceCount == creations && row["windowNumber"] as? Int == window && row["controlsWindowNumber"] as? Int == controlsWindow && ObjectIdentifier(renderer()) == rendererID,"style switches must reuse surfaces/native windows/renderer")
            precondition((row["uploadTexturePoolSize"] as! Int) <= 3 && row["retainedLyricStates"] as? Int == 1,"style switch resources stay bounded")
            switchMeasurements.append(["style":style.rawValue,"observedWithinMs":(ProcessInfo.processInfo.systemUptime-started)*1000,
                "textureAllocations":row["textureAllocations"]!,"bitmapAllocations":row["bitmapAllocations"]!,"styleHandoffMs":row["styleHandoffLastMs"]!])
        }
        let styleSurfaceDelta = overlays.createdSurfaceCount-creations
        settings.lockStyle = .visual;try write();pump(0.7)
        var phases:[[String:Any]] = []
        for immersive in [false,true] {
            if immersive { coordinator.sendControl("toggleLockLyricMode");try write();pump(1.0) }
            let label = immersive ? "lyric-mode" : "ordinary-lock"
            precondition(opacity() == 1 && lightOpacity() == 1)
            try capture(label+"-playing")
            try write(paused:true);pump(0.12)
            precondition(opacity() > 0 && opacity() < 1 && lightOpacity() > 0 && lightOpacity() < 1,"pause produces intermediate opacity")
            precondition(!renderer().isHidden,"last cue remains until fade completion")
            let frozenCue = report()["presentedCueIndex"] as! Int, frozenProgress = report()["presentedWordProgress"] as! Double
            let atFirst = opacity(), lightFirst = lightOpacity()
            phases.append(["mode":label,"sample":"early","lyrics":atFirst,"light":lightFirst,"cue":frozenCue])
            try capture(label+"-pause-early")
            try write(paused:true,position:40);pump(0.12)
            precondition(report()["presentedCueIndex"] as! Int == frozenCue && report()["presentedWordProgress"] as! Double == frozenProgress && report()["presentedPlaying"] as? Bool == false,"paused/stale packets cannot move retiring word or clock")
            precondition(opacity() < atFirst && lightOpacity() < lightFirst,"fade cannot restart on repeated packets")
            try capture(label+"-pause-later")
            let beforeResume = opacity(), modeBeforeResume = (report()["lyricModeTransition"] as! [String:Any])["progress"] as! Double
            try write();pump(0.04)
            precondition(opacity() < 0.95 && opacity() >= 0,"rapid resume must not snap fully visible")
            phases.append(["mode":label,"sample":"reversal","before":beforeResume,"after":opacity(),"modeBefore":modeBeforeResume])
            pump(1.0);try write();pump(0.08)
            precondition(opacity() == 1 && lightOpacity() == 1)
            try write(paused:true);pump(1.15)
            assertRetired(label)
            let mode = report()["lyricModeTransition"] as! [String:Any]
            precondition(mode["backgroundOpacity"] as? Double == 0 && mode["clockOpacity"] as? Double == 0,"pause restores wallpaper")
            precondition(coordinator.lockLyricMode == immersive,"pause preserves selected mode")
            if immersive {
                let number = report()["controlsWindowNumber"] as! Int
                let controlsPanel = NSApp.windows.first { $0.windowNumber == number }!
                func all(_ view:NSView)->[NSView] { view.subviews.flatMap { [$0]+all($0) } }
                let controls = all(controlsPanel.contentView!).compactMap { $0 as? MacBeatsLockControlsView }.first!
                controls.layoutSubtreeIfNeeded()
                let buttons = all(controls).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled }
                precondition(buttons.contains { $0.accessibilityLabel() == "Play" },"paused compact controls retain Resume")
                precondition(buttons.contains { $0.accessibilityLabel() == "Return to wallpaper" },"paused selected mode retains Return")
            }
            try capture(label+"-retired")
            try write();pump(1.15)
        }
        // Every loss-of-playback condition uses the actual reader/coordinator
        // guards and must still retain an intermediate frame before retirement.
        for condition in ["buffering","advertisement","disconnect","stale"] {
            switch condition {
            case "buffering": try write(buffering:true)
            case "advertisement": try write(ad:true)
            case "disconnect": try write(connected:false)
            default: try write(age:5)
            }
            pump(0.12)
            precondition(opacity() > 0 && opacity() < 1,condition+" fades instead of snapping")
            pump(1.1);assertRetired(condition)
            try write();pump(1.15)
            precondition(opacity() == 1,condition+" resumes after fresh valid playback")
        }
        // The explicit user desktop keep-visible preference remains independent.
        try write(paused:true);pump(0.2);overlays.transition(toLocked:false);pump(0.15)
        precondition(!renderer().isHidden,"paused desktop context remains available")
        coordinator.stop()
        let stopped = report()["lyricModeTransition"] as! [String:Any]
        precondition(stopped["clockRunning"] as? Bool == false,"explicit shutdown must stop transition clock: \(stopped)")
        let lookupsBeforeRestart = coordinator.sourceLookupCount
        settings.lockStyle = .visual; pump(0.1)
        precondition(!coordinator.livePresentation.hasLyrics && coordinator.sourceLookupCount == lookupsBeforeRestart,
                     "settings callbacks after stop must not revive presentation or lookups")
        try write(); coordinator.start(); pump(0.8)
        precondition(coordinator.sourceLookupCount == lookupsBeforeRestart + 1 && coordinator.livePresentation.hasLyrics,
                     "same-recording restart must load its timeline again after cancellation")
        coordinator.stop()
        topology = DisplayTopology(displays:[]);overlays.refreshDisplays()
        precondition(overlays.qualityDiagnostics.isEmpty && overlays.retainedLyricStateCount == 0,"display removal releases retained display keys")
        try albumArtworkRetirement(screen:screen)
        let summary:[String:Any] = ["productionCoordinatorPath":true,"nativeWindowsPresented":false,"audioOpened":false,"actualAuthenticationTested":false,
            "styles":switchMeasurements,"fades":phases,"surfaceCreationsDuringStyleSwitches":styleSurfaceDelta,
            "sourceLookupsDuringStyleSwitches":0,"albumArtworkRetirement":true,"lossConditions":["paused","buffering","advertisement","disconnect","stale"],"retiredSchedulingFlags":["transition","native","decorative","lyricMetal","ambientMetal","lyricModeClock","lyricModeMotion","playerProgress"],"initialTextureAllocations":textureBaseline,"finalOverlayMaximumUpdateMs":overlays.maximumUpdateMilliseconds,
            "retirement":"lyrics, motifs, rim, temporary wallpaper and clock all retire; selected preferences persist","limitations":"unordered native fixtures establish lifecycle and CPU timings, not display FPS or sung-audio accuracy"]
        try JSONSerialization.data(withJSONObject:summary,options:[.prettyPrinted,.sortedKeys]).write(to:evidence.appendingPathComponent("verification.json"))
        print("PASS actual coordinator settings→overlay path: all\(LyricVisualStyle.allCases.count) style switches reuse windows/renderer and never refetch lyrics; ordinary/Lyric Mode pauses have intermediate/reversible fades with frozen cues, wallpaper return, reachable Resume/Return, zero retired clocks/GPU and independent paused desktop retention. No native windows, authentication or audio access.")
    }
    @MainActor static func albumArtworkRetirement(screen:NSScreen) throws {
        let display = DisplayDescriptor(id:"fixture:album-fade",legacyID:"5",name:"Album fade",frame:NSRect(x:0,y:0,width:960,height:620),scale:2,isPrimary:true)
        var topology = DisplayTopology(displays:[display]), time = 100.0
        let overlays = OverlayController(topologyProvider:{topology},screenProvider:{_ in screen},observeDisplays:false,
            presentsWindows:false,usesLockIntegration:false,animationClock:{time},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
        overlays.transition(toLocked:true)
        let artwork = NSImage(size:NSSize(width:100,height:100))
        artwork.lockFocus();NSColor.systemRed.setFill();NSRect(x:0,y:0,width:100,height:100).fill();artwork.unlockFocus()
        let theme = LockControlsTheme(style:.simple,primary:.white,accent:.systemOrange,secondary:.systemPink)
        let state = LyricRenderState(words:[RenderedWord(text:"Album",lineID:0),RenderedWord(text:"fade",lineID:0)],activeIndex:0,style:.simple,playing:true)
        func update(_ playing:Bool) {
            let model = LumnDashboardModel(title:"Album fixture",artist:"Mac Beats",artwork:playing ? artwork:nil,position:5,duration:60,paused:!playing,isConnected:playing)
            overlays.update(playing ? state:nil,visible:playing,preview:false,disabled:[],
                lockControls:.init(model:model,theme:theme,collapsed:false,lyricMode:true,lyricModePresentation:.init(wallpaper:.albumArt)),
                lyricMode:true,playbackActive:playing)
        }
        func descendants(_ view:NSView)->[NSView] { view.subviews.flatMap { [$0]+descendants($0) } }
        update(true);time += 2;overlays.sampleTransitions(at:time)
        let report = overlays.qualityDiagnostics[0], number = report["windowNumber"] as! Int
        let panel = NSApp.windows.first { $0.windowNumber == number }!
        let mode = descendants(panel.contentView!).compactMap { $0 as? MacBeatsLyricModeView }.first!
        let loads = mode.wallpaperLoadCount
        let retirements = mode.contentRetirementCount
        let artworkLayer = Mirror(reflecting:mode).children.first{$0.label == "artworkLayer"}!.value as! CALayer
        precondition(overlays.retainedModeArtworkCount == 1)
        update(false)
        precondition(mode.wallpaperLoadCount == loads,"missing browser artwork must not clear the canvas before the fade")
        time += 0.18;overlays.sampleTransitions(at:time);update(false)
        precondition(mode.wallpaperLoadCount == loads && mode.transitionBackgroundOpacity > 0 && mode.transitionBackgroundOpacity < 1,"the same album canvas fades at intermediate opacity")
        time += 2;overlays.sampleTransitions(at:time)
        precondition(mode.wallpaperLoadCount == loads && mode.contentRetirementCount == retirements+1 && artworkLayer.contents == nil && mode.transitionBackgroundOpacity == 0 && overlays.retainedModeArtworkCount == 0,"artwork releases only at the final endpoint without loading a new hidden canvas")
        update(true);time += 0.12;overlays.sampleTransitions(at:time)
        precondition(overlays.retainedModeArtworkCount == 1 && mode.wallpaperLoadCount == loads+1 && artworkLayer.contents != nil,"resume loads current artwork")
        topology = DisplayTopology(displays:[]);overlays.refreshDisplays()
        precondition(overlays.retainedModeArtworkCount == 0 && overlays.retainedLyricStateCount == 0,"mid-animation display removal clears artwork and cue keys")
        print("PASS album-art disconnect retirement: retained original image through the fade, cleared at endpoint, fresh image on resume, no retained display keys after removal")
    }

}
