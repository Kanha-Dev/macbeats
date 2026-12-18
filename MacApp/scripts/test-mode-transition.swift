import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor private final class TransitionTime { var now = 100.0 }

/// Exercises OverlayController.update/apply itself. Windows remain unordered;
/// the same production path is sampled with a deterministic clock, including
/// repeated source/model packets between frame samples.
@main enum ModeTransitionTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        guard let nativeScreen = NSScreen.screens.first else { fatalError("a native AppKit screen is required") }
        // One source packet, then real display-linked advancement across a cue.
        // Pausing/loss/staleness must retire that displayed cue, not packet0.
        var retirementChecks=0
        for mode in [false,true] {
            for reason in ["pause","loss","stale"] {
                let time=TransitionTime()
                let display=DisplayDescriptor(id:"fixture:retirement",legacyID:"999",name:"Display-clock retirement",frame:NSRect(x:-960,y:-620,width:960,height:620),scale:2,isPrimary:true,isBuiltIn:true)
                var topology=DisplayTopology(displays:[display])
                let overlay=OverlayController(topologyProvider:{topology},screenProvider:{_ in nativeScreen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{time.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
                overlay.transition(toLocked:true)
                let words=["hold","this","cue","softly"].map{RenderedWord(text:$0,lineID:0)}
                var packet=LyricRenderState(words:words,activeIndex:0,progress:0,style:.simple,playing:true)
                packet.visualStarts=[0,0.12,0.24,0.36];packet.visualEnds=[0.12,0.24,0.36,1.5]
                packet.visualSampledUptime=ProcessInfo.processInfo.systemUptime
                let theme=LockControlsTheme(style:.simple,primary:.white,accent:.systemOrange,secondary:.systemBlue)
                let model=LumnDashboardModel(title:"Retirement",artist:"Fixture",position:0,duration:2,paused:false,isConnected:true)
                overlay.update(packet,visible:true,preview:false,disabled:[],lockControls:.init(model:model,theme:theme,collapsed:false,lyricMode:mode),lyricMode:mode)
                let deadline=Date().addingTimeInterval(0.5)
                while Date()<deadline && (overlay.qualityDiagnostics.first!["presentedCueIndex"] as! Int)<1 {RunLoop.main.run(until:Date().addingTimeInterval(0.01))}
                let before=overlay.qualityDiagnostics.first!
                precondition((before["presentedCueIndex"] as! Int)>=1 && (before["visualCueAdvances"] as! Int)>0,"The real display clock must advance beyond source packet0")
                packet.playing=false
                overlay.update(reason=="pause" ? packet:nil,visible:false,preview:false,disabled:[],lockControls:nil,lyricMode:mode,playbackActive:false)
                let frozen=overlay.qualityDiagnostics.first!
                precondition(frozen["presentedCueIndex"] as! Int == before["presentedCueIndex"] as! Int && frozen["presentedWordProgress"] as! Double == before["presentedWordProgress"] as! Double,"Retirement must freeze actual displayed cue/progress")
                precondition(frozen["visualCueCount"] as! Int == 0 && frozen["presentedPlaying"] as! Bool == false,"Retiring state must disable its interpolation anchor")
                time.now += 0.08;overlay.sampleTransitions(at:time.now)
                let fading=overlay.qualityDiagnostics.first!
                precondition((fading["lyricVisibilityOpacity"] as! Double)>0 && (fading["lyricVisibilityOpacity"] as! Double)<1,"Retirement opacity must pass through an intermediate smooth frame")
                precondition(fading["presentedCueIndex"] as! Int == before["presentedCueIndex"] as! Int && fading["presentedWordProgress"] as! Double == before["presentedWordProgress"] as! Double,"Fading must not advance or rewind the cue")
                time.now += 2;overlay.sampleTransitions(at:time.now);topology=DisplayTopology(displays:[]);overlay.refreshDisplays();retirementChecks += 1
            }
        }
        // The cached packet still contains word0, but the display has cleared
        // its end gap. A subsequent pause must not resurrect that old word.
        do {
            let time=TransitionTime();let display=DisplayDescriptor(id:"fixture:empty-retirement",legacyID:"998",name:"Empty retirement",frame:NSRect(x:-640,y:-400,width:640,height:400),scale:2,isPrimary:true,isBuiltIn:true)
            var topology=DisplayTopology(displays:[display])
            let overlay=OverlayController(topologyProvider:{topology},screenProvider:{_ in nativeScreen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{time.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
            overlay.transition(toLocked:true)
            var packet=LyricRenderState(words:[.init(text:"ended",lineID:0)],activeIndex:0,style:.simple,playing:true)
            packet.visualStarts=[0];packet.visualEnds=[0.02];packet.visualSampledUptime=ProcessInfo.processInfo.systemUptime
            overlay.update(packet,visible:true,preview:false,disabled:[])
            RunLoop.main.run(until:Date().addingTimeInterval(0.86))
            precondition(overlay.qualityDiagnostics.first!["presentedCueIndex"] as! Int == -1,"The actual display must clear the expired cue")
            overlay.update(nil,visible:false,preview:false,disabled:[],playbackActive:false)
            precondition(overlay.qualityDiagnostics.first!["presentedCueIndex"] as! Int == -1,"Pausing an empty display must stay empty")
            time.now += 2;overlay.sampleTransitions(at:time.now);topology=DisplayTopology(displays:[]);overlay.refreshDisplays();retirementChecks += 1
        }
        print("PASS \(retirementChecks) display-clock retirement cases: actual anchored cue/progress freeze for pause/loss/stale in normal+Lyric Mode; empty stays empty")
        let focusedName = ProcessInfo.processInfo.environment["MAC_BEATS_TRANSITION_STYLE"]
        let styles = LyricVisualStyle.allCases.filter { focusedName == nil || $0.rawValue == focusedName }
        precondition(!styles.isEmpty,"focused style must name a visible lyric style")
        var output = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/mode-transition-production")
        if let focusedName { output.appendPathComponent("focused-"+focusedName.lowercased().replacingOccurrences(of:" ",with:"-")) }
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        var styleReports: [[String:Any]] = []
        for style in styles {
            let time = TransitionTime()
            let display = DisplayDescriptor(id:"fixture:transition",legacyID:"601",name:"Native transition fixture",frame:NSRect(x:-1280,y:-800,width:1280,height:800),scale:2,isPrimary:true,isBuiltIn:true,safeAreaTop:24,notchWidth:100)
            var topology = DisplayTopology(displays:[display])
            let overlays = OverlayController(topologyProvider:{topology},screenProvider:{_ in nativeScreen},observeDisplays:false,
                presentsWindows:false,usesLockIntegration:false,animationClock:{time.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
            overlays.transition(toLocked:true)
            let realClock = [LyricVisualStyle.simple,.constellation,.visual].contains(style)
            let words = ["Keep","the","current","words","moving","through","the","painted","room","with","every","new","beat","and","let","the","scene","open","gently"].enumerated().map { RenderedWord(text:$0.element,lineID:$0.offset/5) }
            var state = LyricRenderState(words:words,activeIndex:7,progress:0.2,style:style,primary:.white,highlight:.systemOrange,secondary:.systemPink,playing:true)
            let theme = LockControlsTheme(style:style,primary:.white,accent:.systemOrange,secondary:.systemPink)
            var mode = false, collapsed = false, hidden = false, lyricsVisible = true
            let ordinary = NSRect(x:0.12,y:0.25,width:0.76,height:0.35)
            let model = LumnDashboardModel(title:"Native production-path fixture",artist:"Mac Beats",position:40,duration:200,paused:false,isConnected:true)
            func update() {
                overlays.update(lyricsVisible ? state : nil,visible:lyricsVisible,preview:false,disabled:[],
                    lockControls:.init(model:model,theme:theme,collapsed:collapsed,hidden:hidden,lyricMode:mode),
                    darkBackdrop:true,lyricMode:mode,lyricRegion:ordinary)
            }
            func report()->[String:Any] { overlays.qualityDiagnostics.first! }
            func details()->[String:Any] { report()["lyricModeTransition"] as! [String:Any] }
            update()
            let panel = NSApp.windows.first { $0.windowNumber == report()["windowNumber"] as? Int }!
            let controlsPanel = NSApp.windows.first { $0.windowNumber == report()["controlsWindowNumber"] as? Int } as! MacBeatsControlsPanel
            let host = controlsPanel.contentView as! MacBeatsControlsHostingView
            let renderer = descendants(panel.contentView!).compactMap { $0 as? LyricRendererView }.first!
            let modeView = descendants(panel.contentView!).compactMap { $0 as? MacBeatsLyricModeView }.first!
            let initialFrameWrites = controlsPanel.frameWriteCount, fixedEnvelope = controlsPanel.frame
            let full = NSRect(origin:.zero,size:display.frame.size)
            let ordinaryFrame = LockLyricLayout.region(in:full,normalized:ordinary,lyricMode:false)
            let identity = ObjectIdentifier(renderer)
            let sourceViewport = report()["viewport"] as! [Double]
            precondition(zip(sourceViewport,[ordinaryFrame.minX,ordinaryFrame.minY,ordinaryFrame.width,ordinaryFrame.height]).allSatisfy { abs($0-$1)<0.000001 }, "viewport \(sourceViewport), expected \(ordinaryFrame)")
            var maxViewportStep = 0.0, maxCardStep = 0.0
            var previousViewport = ordinaryFrame, previousCard = host.globalCardFrame
            var rows: [[String:Any]] = []
            mode = true; update()
            precondition(rect(report()["lyricRegion"] as! [String:CGFloat]) == ordinaryFrame,
                "production apply must not write the target lyric frame before the first animation sample")
            precondition(host.globalCardFrame == previousCard && controlsPanel.frameWriteCount == initialFrameWrites,
                "production apply must not write the target native player window frame before compositing")
            let immersivePlayer=LockControlsGeometry.frame(in:display.frame,safeAreaTop:display.safeAreaTop,collapsed:false,lyricMode:true).offsetBy(dx:-display.frame.minX,dy:-display.frame.minY)
            let safeFull=ImmersiveSceneLayout.lyricViewport(in:full,clockFrame:modeView.targetClockFrame,playerFrame:immersivePlayer,horizontalGutter:style == .ribbon ? 56:12)
            let start = time.now
            for frame in 0...84 {
                time.now = start+Double(frame)/60
                // The app sends model packets at roughly67ms. These must not
                // reset a phase, restore an endpoint frame, or restart a fade.
                if frame % 4 == 0 {
                    state.playbackTime = 40+Double(frame)/60; state.progress = Double(frame%9)/9
                    if frame == 20 { state.activeIndex = 8 }
                    update()
                }
                overlays.sampleTransitions(at:time.now)
                RunLoop.main.run(until:Date().addingTimeInterval(realClock ? 1.0/60 : 0.0001))
                let current = rect(report()["lyricRegion"] as! [String:CGFloat])
                let phase = details()["progress"] as! Double
                let expected = LockModeTransitionMath.frame(from:ordinaryFrame,to:safeFull,progress:phase)
                precondition(distance(current,expected) < 0.000001)
                precondition(renderer.frame == full && renderer.bounds == full && renderer.layer?.affineTransform() == .identity,
                    "the actual production renderer must keep a full-resolution canvas without affine text scaling")
                precondition(controlsPanel.frame == fixedEnvelope && controlsPanel.frameWriteCount == initialFrameWrites,
                    "a mode frame must never resize the native player envelope")
                precondition(ObjectIdentifier(renderer) == identity && (details()["liveCueIndex"] as! Int) == state.activeIndex)
                precondition((details()["captures"] as! Int) == 0 && (details()["liveOpacity"] as! Double) == 1)
                if frame > 0 {
                    maxViewportStep = max(maxViewportStep,distance(current,previousViewport))
                    maxCardStep = max(maxCardStep,distance(host.globalCardFrame,previousCard))
                }
                previousViewport = current; previousCard = host.globalCardFrame
                if [0,4,9,18,36,72].contains(frame) {
                    try capture(renderer:renderer,mode:modeView,controlsHost:host,display:display,
                        url:output.appendingPathComponent("style-\(style.rendererIndex)-enter-\(frame).png"))
                    rows.append(["frame":frame,"phase":phase,"viewport":[current.minX,current.minY,current.width,current.height],
                        "card":[host.globalCardFrame.minX,host.globalCardFrame.minY,host.globalCardFrame.width,host.globalCardFrame.height]])
                }
            }
            precondition((details()["progress"] as! Double) == 1 && !(details()["running"] as! Bool))
            // Exit and rapid re-entry use the current production geometry and
            // current cue, not a helper-only setup or a retained bitmap.
            mode = false
            let beforeReverse = rect(report()["lyricRegion"] as! [String:CGFloat]), cardBeforeReverse = host.globalCardFrame
            update()
            precondition(distance(beforeReverse,rect(report()["lyricRegion"] as! [String:CGFloat])) < 0.000001 && distance(cardBeforeReverse,host.globalCardFrame) < 0.000001)
            let reverseStart = time.now
            for frame in 1...10 { time.now = reverseStart+Double(frame)/60; overlays.sampleTransitions(at:time.now); RunLoop.main.run(until:Date().addingTimeInterval(realClock ? 1.0/60 : 0.0001)) }
            let beforeReentry = rect(report()["lyricRegion"] as! [String:CGFloat]), cardBeforeReentry = host.globalCardFrame
            mode = true; update()
            precondition(distance(beforeReentry,rect(report()["lyricRegion"] as! [String:CGFloat])) < 0.000001 && distance(cardBeforeReentry,host.globalCardFrame) < 0.000001)
            time.now += 0.05; overlays.sampleTransitions(at:time.now)
            try capture(renderer:renderer,mode:modeView,controlsHost:host,display:display,
                url:output.appendingPathComponent("style-\(style.rendererIndex)-reverse.png"))
            time.now += 2; overlays.sampleTransitions(at:time.now)
            // Native card collapse/expand/hide/restore share the same production
            // driver and cannot trigger any WindowServer envelope resize.
            for (nextCollapsed,nextHidden) in [(true,false),(false,false),(false,true),(true,false)] {
                let before = host.globalCardFrame
                collapsed = nextCollapsed; hidden = nextHidden; update()
                precondition(distance(before,host.globalCardFrame) < 0.000001)
                let changeStart = time.now
                for frame in 1...84 {
                    time.now = changeStart+Double(frame)/60
                    if frame%4 == 0 { update() }
                    overlays.sampleTransitions(at:time.now)
                    RunLoop.main.run(until:Date().addingTimeInterval(realClock ? 1.0/60 : 0.0001))
                    precondition(controlsPanel.frame == fixedEnvelope && controlsPanel.frameWriteCount == initialFrameWrites)
                    precondition(host.controls.frame.width > 0 && host.controls.frame.height > 0)
                    if style == .simple && [4,10,18,36,72].contains(frame) {
                        try capture(renderer:renderer,mode:modeView,controlsHost:host,display:display,
                            url:output.appendingPathComponent("card-c\(collapsed)-h\(hidden)-frame-\(frame).png"))
                    }
                }
                let expected = LockControlsGeometry.frame(in:display.frame,safeAreaTop:display.safeAreaTop,collapsed:collapsed,hidden:hidden,lyricMode:true)
                precondition(distance(host.globalCardFrame,expected) < 0.05)
                let outside = NSPoint(x:fixedEnvelope.minX+3,y:fixedEnvelope.minY+3)
                controlsPanel.updatePointerDisposition(at:outside)
                precondition(controlsPanel.ignoresMouseEvents,"empty fixed-envelope padding must pass clicks through")
                controlsPanel.updatePointerDisposition(at:NSPoint(x:expected.midX,y:expected.midY))
                precondition(!controlsPanel.ignoresMouseEvents,"the moving card must retain native interaction")
                let emptyLocal = NSPoint(x:3,y:3)
                if !host.controls.frame.contains(emptyLocal) { precondition(host.hitTest(emptyLocal) == nil) }
            }
            // Pausing during an unfinished mode exit freezes the one live cue,
            // fades it continuously, then retires the canvas and every clock.
            mode = false; update(); time.now += 0.10; overlays.sampleTransitions(at:time.now)
            lyricsVisible = false; update()
            precondition(!renderer.isHidden && (details()["liveOpacity"] as! Double) == 1 && (details()["captures"] as! Int) == 0)
            time.now += 0.12; overlays.sampleTransitions(at:time.now)
            precondition((details()["liveOpacity"] as! Double) > 0 && (details()["liveOpacity"] as! Double) < 1)
            time.now += 2; overlays.sampleTransitions(at:time.now)
            precondition(renderer.isHidden && (details()["liveOpacity"] as! Double) == 0 && !(details()["clockRunning"] as! Bool))
            precondition(!panel.isVisible && !controlsPanel.isVisible && !controlsPanel.pointerMonitorsRunning,
                "this fixture must never present a window, attach lock-space, or install a global pointer monitor")
            styleReports.append(["style":style.rawValue,"frames":rows,"maximumViewportComponentStep":maxViewportStep,
                "maximumCardComponentStep":maxCardStep,"nativePlayerEnvelopeFrameWritesDuringAnimation":controlsPanel.frameWriteCount-initialFrameWrites,
                "retainedLyricBitmapCount":0,"rendererInstances":1,"rasterWidth":report()["targetRasterWidth"]!,
                "maximumSampleMs":details()["maxSampleMs"]!,"costs":details()["costs"]!])
            topology = DisplayTopology(displays:[]); overlays.refreshDisplays()
            precondition(!modeView.animationRunning && !host.controls.progressAnimationRunning)
        }
        try automaticClockFixture(nativeScreen:nativeScreen)
        let evidence: [String:Any] = ["productionOverlayCallPath":true,"focused":focusedName != nil,"sourceUpdateIntervalSeconds":1.0/15,
            "styles":styleReports,"realRunLoopStyles":["Simple","Constellation","Visual"],"nativeWindowsPresented":false,"realLockAuthenticationTested":false,
            "lyricAffineScaling":false,"nativePlayerWindowResizingDuringAnimation":false,"outgoingLyricSnapshots":false,"automaticProductionClockTested":true]
        try JSONSerialization.data(withJSONObject:evidence,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS production Overlay.update/apply across\(styles.count) styles: fixed full-resolution live viewport,67ms source updates, mode entry/exit/rapid reversal continuity, card collapse/expand/hide/restore in a stable native window, transparent-padding hit policy, pause clearing and teardown. No real windows or authentication shown.")
    }

    @MainActor static func automaticClockFixture(nativeScreen:NSScreen) throws {
        let display = DisplayDescriptor(id:"fixture:auto",legacyID:"602",name:"Automatic native clock",frame:NSRect(x:-800,y:-600,width:800,height:600),scale:2,isPrimary:true)
        var topology = DisplayTopology(displays:[display])
        let overlays = OverlayController(topologyProvider:{topology},screenProvider:{_ in nativeScreen},observeDisplays:false,
            presentsWindows:false,usesLockIntegration:false,allowsUnpresentedAnimations:true)
        overlays.transition(toLocked:true)
        let state = LyricRenderState(words:["One","live","native","clock"].enumerated().map { RenderedWord(text:$0.element,lineID:0) },activeIndex:2,style:.simple,playing:true)
        let theme = LockControlsTheme(style:.simple,primary:.white,accent:.systemOrange,secondary:.gray)
        var mode = false
        func update() { overlays.update(state,visible:true,preview:false,disabled:[],lockControls:.init(model:nil,theme:theme,collapsed:false),lyricMode:mode,
            lyricRegion:NSRect(x:0.1,y:0.25,width:0.8,height:0.3)) }
        update(); mode = true; update()
        RunLoop.main.run(until:Date().addingTimeInterval(0.10))
        let report = overlays.qualityDiagnostics.first!, details = report["lyricModeTransition"] as! [String:Any]
        let phase = details["progress"] as! Double
        precondition(phase > 0.02 && phase < 0.95 && details["clockRunning"] as? Bool == true && (details["sampleFrames"] as! Int) >= 3,
            "the real production timer must produce intermediate frames rather than snapping to the endpoint")
        let panel = NSApp.windows.first { $0.windowNumber == report["controlsWindowNumber"] as? Int } as! MacBeatsControlsPanel
        let writes = panel.frameWriteCount
        for _ in 0..<36 { update(); RunLoop.main.run(until:Date().addingTimeInterval(1.0/30)) }
        let final = overlays.qualityDiagnostics.first!["lyricModeTransition"] as! [String:Any]
        precondition(final["progress"] as! Double == 1 && final["clockRunning"] as? Bool == false && panel.frameWriteCount == writes)
        topology = DisplayTopology(displays:[]); overlays.refreshDisplays()
        precondition(!panel.pointerMonitorsRunning && !panel.isVisible)
    }

    static func rect(_ value:[String:CGFloat])->NSRect { NSRect(x:value["x"]!,y:value["y"]!,width:value["width"]!,height:value["height"]!) }
    static func distance(_ a:NSRect,_ b:NSRect)->Double { Double(max(abs(a.minX-b.minX),abs(a.minY-b.minY),abs(a.width-b.width),abs(a.height-b.height))) }
    @MainActor static func descendants(_ view:NSView)->[NSView] { view.subviews.flatMap { [$0]+descendants($0) } }
    @MainActor static func capture(renderer:LyricRendererView,mode:MacBeatsLyricModeView,controlsHost:MacBeatsControlsHostingView,
                                  display:DisplayDescriptor,url:URL) throws {
        let scale = display.scale, size = display.frame.size
        let width = Int(size.width*scale), height = Int(size.height*scale)
        let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x:scale,y:scale)
        context.setFillColor(NSColor(srgbRed:0.12,green:0.17,blue:0.22,alpha:1).cgColor); context.fill(NSRect(origin:.zero,size:size))
        mode.needsLayout = true; mode.layoutSubtreeIfNeeded(); mode.displayIfNeeded()
        if let bitmap = mode.bitmapImageRepForCachingDisplay(in:mode.bounds) {
            mode.cacheDisplay(in:mode.bounds,to:bitmap)
            if let image = bitmap.cgImage { context.draw(image,in:mode.frame) }
        }
        if !renderer.isHidden,let image = renderer.renderTransitionSnapshot() { context.draw(image,in:NSRect(origin:.zero,size:size)) }
        // Live surfaces host the native clock above the whole renderer. Capture
        // that foreground after lyric/art pixels, matching the actual hierarchy.
        let clockForeground = mode.clockForegroundView
        if !clockForeground.isHidden, let bitmap = clockForeground.bitmapImageRepForCachingDisplay(in:clockForeground.bounds) {
            clockForeground.cacheDisplay(in:clockForeground.bounds,to:bitmap)
            if let image = bitmap.cgImage { context.draw(image,in:clockForeground.frame) }
        }
        controlsHost.displayIfNeeded()
        if let bitmap = controlsHost.bitmapImageRepForCachingDisplay(in:controlsHost.bounds) {
            controlsHost.cacheDisplay(in:controlsHost.bounds,to:bitmap)
            if let image = bitmap.cgImage,let frame = controlsHost.window?.frame {
                context.draw(image,in:frame.offsetBy(dx:-display.frame.minX,dy:-display.frame.minY))
            }
        }
        let destination = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(destination,context.makeImage()!,nil); precondition(CGImageDestinationFinalize(destination))
    }
}
