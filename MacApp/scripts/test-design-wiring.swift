import AppKit
import CryptoKit

private final class DesignWiringNoNetwork: URLProtocol {
    static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.requests += 1; client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
private final class DesignPreviewWindow: NSWindow {
    var reportedVisible = true
    override var isVisible: Bool { reportedVisible }
    override var occlusionState: NSWindow.OcclusionState { [] }
}
@MainActor private final class DesignWiringClock { var now = 100.0 }

/// Real settings → coordinator → native surfaces and native preview bridges.
/// Local original lyrics; all music, audio, network and lock integration off.
@main @MainActor enum DesignWiringTests {
    static var checks = 0
    static var samples: [[String:Any]] = []
    static let families:[AmbientAnimationMode] = [.wavePerimeter,.cometTrail,.plasmaStorm,.emberWake]
    static func check(_ value: @autoclosure () -> Bool, _ message: String) { checks += 1; precondition(value(), message) }
    static func descendants(_ view:NSView) -> [NSView] { view.subviews.flatMap{[$0]+descendants($0)} }
    static func pump(_ seconds:Double = 0.10) { RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds)) }
    static func hash(_ text:String) -> String { SHA256.hash(data:Data(text.utf8)).map{String(format:"%02x",$0)}.joined() }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/design-wiring")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let home = URL(fileURLWithPath:ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!)
        let support = home.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at:support.appendingPathComponent("Overrides"),withIntermediateDirectories:true)
        let suite = "MacBeatsDesignWiring.\(UUID().uuidString)", defaults = UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        defaults.set([AmbientAnimationMode.wavePerimeter.rawValue:4,AmbientAnimationMode.cometTrail.rawValue:4,AmbientAnimationMode.plasmaStorm.rawValue:4,AmbientAnimationMode.emberWake.rawValue:4,"Future light":17],forKey:"lightMotionVersions")
        let settings = AppSettings(defaults:defaults)
        check(families.allSatisfy{defaults.dictionary(forKey:"lightMotionVersions")?[$0.rawValue] == nil},"Coordinator receives settings after all retired version keys are removed")
        check(defaults.dictionary(forKey:"lightMotionVersions")?["Future light"] as? Int == 17,"Scoped preference retirement preserves unknown data")
        check(LyricRenderState(words:[],activeIndex:-1).blueLockDesign == .egoStrike,"Fresh render state selects final Blue design")
        check(AmbientRenderState(primary:.white,secondary:.black,intensity:0,bass:0,treble:0,beat:0,time:0).version == .four,"Fresh ambient state selects Version4")
        settings.keepLyricsVisible = true; settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        settings.keepAwake = false; settings.audioReactive = false; settings.ambientEnabled = true; settings.lockLightsEnabled = true
        settings.style = .blueLock; settings.lockStyle = .blueLock; settings.autoSync = false; settings.lockAutoSync = false
        settings.ambientMode = .wavePerimeter; settings.ambientAlwaysVisible = true
        settings.desktopDisplaySelection = .init(mode:.all); settings.lockDisplaySelection = .init(mode:.all); settings.lightsDisplaySelection = .init(mode:.all)
        let a = DisplayDescriptor(id:"uuid:design-a",legacyID:"1",name:"Retina test",frame:.init(x:0,y:0,width:640,height:440),scale:2,isPrimary:true)
        let b = DisplayDescriptor(id:"uuid:design-b",legacyID:"2",name:"Left test",frame:.init(x:-700,y:0,width:700,height:480),scale:1)
        var topology = DisplayTopology(displays:[a,b])
        guard let screen = NSScreen.screens.first else{preconditionFailure("Native design fixture needs a display")}
        let clock = DesignWiringClock()
        let overlays = OverlayController(topologyProvider:{topology},screenProvider:{_ in screen},observeDisplays:false,
            presentsWindows:false,usesLockIntegration:false,animationClock:{clock.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [DesignWiringNoNetwork.self]
        let session = URLSession(configuration:config); defer{session.invalidateAndCancel()}
        let provider = LyricsProvider(cacheDirectory:support.appendingPathComponent("Lyrics"),session:session)
        let coordinator = PlaybackCoordinator(settings:settings,overlays:overlays,supportDirectory:support,lyricsProvider:provider,enablesNativePlayers:false)
        defer{coordinator.stop();topology = .init(displays:[]);overlays.refreshDisplays()}
        let media = "OwnDesign01"
        let lyrics = LyricsParser.lrc("[00:05.00]<00:05.00>Share <00:06.00>the <00:07.00>same <00:08.00>clock<00:09.00>\n[00:10.00]<00:10.00>Change <00:11.00>only <00:12.00>the <00:13.00>design<00:14.00>",duration:60,source:"Imported LRC")!
        let body = try JSONSerialization.jsonObject(with:JSONEncoder().encode(lyrics))
        try JSONSerialization.data(withJSONObject:["version":1,"lyrics":body]).write(to:support.appendingPathComponent("Overrides/"+hash("youtube:"+media)+".json"))
        let now=Date().timeIntervalSince1970,uptime=ProcessInfo.processInfo.systemUptime
        let playback:[String:Any] = ["protocolVersion":1,"source":"youtube-music-chrome","tabId":777,"mediaId":media,
            "title":"Own design fixture","artist":"Mac Beats","pageURL":"https://music.youtube.com/watch?v="+media,"duration":60,"position":5.2,
            "playbackRate":1,"paused":false,"buffering":false,"isAdvertisement":false,"observedAt":now,"receivedAt":now,"sampledAt":now,
            "receivedUptime":uptime,"sampleAgeAtReceipt":0,"sequence":1,"event":"fixture","connected":true,"documentID":"own-design-fixture"]
        try JSONSerialization.data(withJSONObject:playback).write(to:support.appendingPathComponent("playback.json"),options:.atomic)
        var sequence=1
        func settle(){
            // Keep fixture packets fresh as all four canonical profiles are
            // exercised, without seeking or changing the original song clock.
            var value=playback;let wall=Date().timeIntervalSince1970,current=ProcessInfo.processInfo.systemUptime
            sequence += 1;value["sequence"]=sequence;value["position"]=5.2+current-uptime
            for key in ["observedAt","receivedAt","sampledAt"]{value[key]=wall}
            value["receivedUptime"]=current
            try! JSONSerialization.data(withJSONObject:value).write(to:support.appendingPathComponent("playback.json"),options:.atomic)
            pump();clock.now += 1;overlays.sampleTransitions(at:clock.now)
        }
        func reports()->[String:[String:Any]]{Dictionary(uniqueKeysWithValues:overlays.qualityDiagnostics.map{($0["displayID"] as! String,$0)})}
        func verify(_ id:String,mode:AmbientAnimationMode,version:LightMotionVersion,scenario:String){
            let row=reports()[id]!
            check(row["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"\(scenario): Ego Strike reaches actual display \(id)")
            let panel=NSApp.windows.first{$0.windowNumber == (row["windowNumber"] as? Int)}!
            let native=descendants(panel.contentView!).compactMap{$0 as? ConstellationRendererView}.first!
            check(native.sceneDiagnostics["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"\(scenario): retained Blue native scene is Ego Strike")
            let ambient=row["ambient"] as! [String:Any]
            check(ambient["version"] as? Int == version.rawValue,"\(scenario): \(mode.rawValue) Version\(version.rawValue) reaches display \(id)")
            check(ambient["mode"] as? String == mode.rawValue,"\(scenario): selected light family reaches display \(id)")
            samples.append(["scenario":scenario,"display":id,"blue":row["blueLockDesign"]!,"version":ambient["version"]!,"mode":ambient["mode"]!])
        }
        coordinator.start();pump(0.6);settle()
        check(coordinator.livePresentation.hasLyrics && DesignWiringNoNetwork.requests == 0,"Imported source loads without network")
        let lookups=coordinator.sourceLookupCount
        for family in families {for version in family.availableVersions{
            settings.ambientMode=family;settle()
            verify(a.id,mode:family,version:version,scenario:"desktop");verify(b.id,mode:family,version:version,scenario:"desktop")
            check(coordinator.livePresentation.ambient?.version == version && coordinator.livePresentation.ambient?.mode == family,"Family/version updates the shared live source")
        }}
        check(coordinator.sourceLookupCount == lookups,"Four canonical mode choices do not repeat source lookup")
        overlays.transition(toLocked:true);settings.ambientMode = .wavePerimeter;settle()
        verify(a.id,mode:.wavePerimeter,version:.one,scenario:"lock wallpaper")
        settings.ambientMode = .cometTrail;settle()
        verify(b.id,mode:.cometTrail,version:.two,scenario:"lock family/version change")
        overlays.transition(toLocked:false);settle()
        var first=settings.displayLyricModeProfile(for:a),second=settings.displayLyricModeProfile(for:b)
        first.style = .blueLock;first.blueLockDesign = nil;first.fontScale=0.9
        second.style = .blueLock;second.blueLockDesign = .egoStrike;second.fontScale=1.2
        settings.setDisplayLyricModeProfile(first,for:a.id);settings.setDisplayLyricModeProfile(second,for:b.id)
        coordinator.startDisplayLyricMode(on:a.id);coordinator.startDisplayLyricMode(on:b.id);settle()
        check(coordinator.activeLyricModeDisplayIDs == [a.id,b.id],"Two independent manual fullscreen sessions run")
        for family in families {for version in family.availableVersions{
            settings.ambientMode=family;settle()
            verify(a.id,mode:family,version:version,scenario:"manual nil-inherit");verify(b.id,mode:family,version:version,scenario:"manual explicit Ego")
        }}
        let anchors=reports();check(anchors[a.id]?["visualAnchorPosition"] as? Double == anchors[b.id]?["visualAnchorPosition"] as? Double,"Independent scenes preserve one exact playback anchor")
        settings.setDisplaySettingsLinked(true,from:b);settle()
        verify(a.id,mode:.emberWake,version:.two,scenario:"shared");verify(b.id,mode:.emberWake,version:.two,scenario:"shared")
        var shared=settings.displayLyricModeProfile(for:a);shared.fontScale=1.4
        settings.setDisplayLyricModeProfile(shared,for:a.id);settle()
        check(settings.displayLyricModeProfile(for:b).fontScale == 1.4,"Shared appearance edits still propagate with Ego Strike only")
        settings.setDisplaySettingsLinked(false);settings.ambientMode = .plasmaStorm;settle()
        verify(a.id,mode:.plasmaStorm,version:.one,scenario:"unlinked inherited");verify(b.id,mode:.plasmaStorm,version:.one,scenario:"unlinked explicit")
        check(settings.displayLyricModeProfile(for:a).fontScale == 0.9 && settings.displayLyricModeProfile(for:b).fontScale == 1.2,"Unlink restores independent appearance fields")
        for mode in AmbientAnimationMode.allCases{
            settings.ambientMode=mode;settle()
            let expected:AmbientAnimationMode = mode == .musicSync ? .idle:mode
            check((reports()[a.id]!["ambient"] as? [String:Any])?["mode"] as? String == expected.rawValue,"Every selectable mode reaches manual scenes; Music Sync retains its no-audio fallback")
        }
        check(coordinator.sourceLookupCount == lookups,"Manual/global light switches never requery lyrics")
        coordinator.stopDisplayLyricMode(on:a.id);coordinator.stopDisplayLyricMode(on:b.id);settle();coordinator.stop()
        try testPreviews(settings:settings);try testFixedCanvasNormalization();try testWindowPreviews(settings:settings);try testHandoff()
        check(DesignWiringNoNetwork.requests == 0,"Complete integration check made no network request")
        check(NSApp.windows.allSatisfy{!$0.isVisible},"No fixture window was presented")
        try JSONSerialization.data(withJSONObject:["passed":true,"checks":checks,"displaySamples":samples,"scope":"Real coordinator/native nonpresenting surfaces and hosted Live/Demo controls. Four canonical light profiles, retained Ego Strike, synthetic topology; no authenticated lock or presented GPU-FPS claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS \(checks) native design wiring checks: four canonical effects on desktop/lock/manual/shared displays, Ego Strike only, Live/Demo previews, quiet selections, handoff and teardown")
    }
    static func testPreviews(settings:AppSettings) throws {
        let source=LiveLyricsPresentation()
        let words="Design stays on the supplied clock".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/3)}
        let timing=words.enumerated().map{LyricWord(text:$0.element.text,start:Double($0.offset),end:Double($0.offset+1))}
        func sample(){source.update(.init(trackID:"preview-design",words:words,timing:timing,position:1.3,sampledAt:ProcessInfo.processInfo.systemUptime,playing:false,energy:0,bass:0,beat:0),ambient:AmbientRenderState(primary:.systemBlue,secondary:.systemGreen,intensity:0.5,bass:0.4,treble:0.3,beat:0.2,time:1,mode:.wavePerimeter,playing:false))}
        sample()
        let preview=BeatsLyricsPreviewView(source:source)
        let window=DesignPreviewWindow(contentRect:.init(x:-10000,y:-10000,width:520,height:325),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=preview;defer{preview.stop();window.reportedVisible=false;window.close()}
        preview.layoutSubtreeIfNeeded();let renderer=descendants(preview).compactMap{$0 as? LyricRendererView}.first!
        for live in [true,false]{
            preview.configure(live:live,style:.blueLock,primary:.white,highlight:.systemGreen,secondary:.systemBlue,fontName:"System",fontScale:1,intensity:1,opacity:1,blueLockDesign:.egoStrike)
            preview.layoutSubtreeIfNeeded();preview.tick()
            check(renderer.qualityDiagnostics["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"Paused Live/Demo lyric preview retains Ego Strike")
            check(descendants(renderer).compactMap{$0 as? ConstellationRendererView}.first!.sceneDiagnostics["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"Actual native preview receives Ego Strike")
        }
        preview.stop();let mode=BeatsModePreviewView(source:source);window.contentView=mode;mode.frame = .init(x:0,y:0,width:520,height:325);defer{mode.stop()}
        for live in [true,false]{
            let appearance=LyricPresentationSettings(style:.blueLock,primary:.white,highlight:.systemGreen,secondary:.systemBlue,fontName:"System",fontScale:1,autoSync:false,darkBackdrop:false,opacity:1,animationIntensity:1,blueLockDesign:.egoStrike)
            mode.configure(presentation:.init(),theme:.init(style:.blueLock,primary:.white,accent:.systemGreen,secondary:.systemBlue),artwork:nil,source:source,appearance:appearance,clockPositionChanged:{_ in},live:live)
            mode.layoutSubtreeIfNeeded();mode.tick();let native=descendants(mode).compactMap{$0 as? ConstellationRendererView}.first!
            check(native.sceneDiagnostics["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"Paused Live/Demo immersive preview receives Ego Strike")
        }
        mode.stop();let lightPreview=BeatsLightPreviewView(source:source,settings:settings)
        window.contentView=lightPreview;lightPreview.frame = .init(x:0,y:0,width:520,height:325);defer{lightPreview.stop()}
        let light=descendants(lightPreview).compactMap{$0 as? AmbientLightView}.first!;settings.ambientEnabled=true;source.update(nil,ambient:nil)
        for family in families {for version in family.availableVersions{
            settings.ambientMode=family
            lightPreview.configure(primary:.systemBlue,secondary:.systemGreen,live:false);lightPreview.layoutSubtreeIfNeeded();lightPreview.tick()
            let geometry=light.qualityDiagnostics
            check(geometry["version"] as? Int == version.rawValue && geometry["mode"] as? String == family.rawValue,"Explicit Demo preview immediately receives each family/version")
            check(!light.isHidden && geometry["renderingEnabled"] as? Bool == true && lightPreview.samplingClockRunning,"Explicit Demo samples without any real song")
            let expectedHeight=1600*Double(light.bounds.height)/max(1,Double(light.bounds.width))
            check(abs((geometry["effectiveRenderWidth"] as? Double ?? 0)-1600)<0.01 && abs((geometry["effectiveRenderHeight"] as? Double ?? 0)-expectedHeight)<0.01,"Every light version retains an aspect-correct 1600-point virtual preview")
            check(abs((geometry["logicalWidth"] as? Double ?? 0)-Double(light.bounds.width))<0.01 && abs((geometry["logicalHeight"] as? Double ?? 0)-Double(light.bounds.height))<0.01,"Virtual preview leaves actual view geometry unchanged")
            let scale=geometry["backingScale"] as? Double ?? 0,width=geometry["drawableWidth"] as? Int ?? 0,height=geometry["drawableHeight"] as? Int ?? 0
            check(scale>=1 && width>0 && height>0 && Double(width)<=ceil(Double(light.bounds.width)*scale)+1 && Double(height)<=ceil(Double(light.bounds.height)*scale)+1,"Every version retains preview-sized Retina buffers")
        }}
        lightPreview.configure(primary:.systemBlue,secondary:.systemGreen,live:true);lightPreview.tick()
        check(light.isHidden && light.qualityDiagnostics["renderingEnabled"] as? Bool == false && !lightPreview.samplingClockRunning && light.qualityDiagnostics["animationClockRunning"] as? Bool == false,"Demo→empty Live hides retained pixels and retires both clocks")
        sample();lightPreview.configure(primary:.systemBlue,secondary:.systemGreen,live:false);lightPreview.tick()
        check(!light.isHidden && lightPreview.samplingClockRunning,"Explicit Demo works while the actual song is paused")
        lightPreview.configure(primary:.systemBlue,secondary:.systemGreen,live:true);lightPreview.tick()
        check(light.isHidden && light.qualityDiagnostics["renderingEnabled"] as? Bool == false && !lightPreview.samplingClockRunning && light.qualityDiagnostics["animationClockRunning"] as? Bool == false,"Demo→paused Live hides and stops the light")
        lightPreview.stop();check(!lightPreview.rendering && light.qualityDiagnostics["renderingEnabled"] as? Bool == false,"Owner teardown retires light rendering")
    }
    static func testFixedCanvasNormalization() throws {
        let light=AmbientLightView(frame:.init(x:0,y:0,width:128,height:80));light.setRenderingEnabled(false)
        defer{light.setRenderingEnabled(false)}
        for mode in families{
            let expected=mode.fixedVersion!;var speed:Double?
            for incoming in LightMotionVersion.allCases{
                var state=AmbientRenderState(primary:.systemBlue,secondary:.systemOrange,mode:mode,playing:true,version:incoming)
                state.version=incoming // Exercise the canvas even if the value initializer also normalizes.
                light.update(state);let diagnostic=light.qualityDiagnostics
                check(diagnostic["version"] as? Int == expected.rawValue,"\(mode.rawValue) normalizes every incoming canvas version")
                check(diagnostic["versionUniform"] as? Double == Double(expected.rawValue-1),"\(mode.rawValue) sends only its retained profile to the shader")
                let current=diagnostic["basePhaseSpeed"] as! Double
                if let speed{check(abs(current-speed)<0.000001,"Wrong incoming fixed version cannot change effect speed")}else{speed=current}
            }
            light.update(AmbientRenderState(primary:.systemBlue,secondary:.systemOrange,mode:mode,playing:false,version:.four));light.setRenderingEnabled(true)
            check(light.qualityDiagnostics["animationClockRunning"] as? Bool == false,"Paused fixed effect respects the music-playing gate")
            light.setRenderingEnabled(false)
        }
    }
    static func testWindowPreviews(settings:AppSettings) throws {
        let source=LiveLyricsPresentation()
        settings.style = .blueLock;settings.lockStyle = .blueLock;settings.blueLockDesign = .egoStrike
        settings.ambientMode = .wavePerimeter;settings.ambientEnabled=true
        let controller=MacBeatsWindowController(settings:settings,livePresentation:source,control:{_ in},audioAccess:{},setup:{},connect:{},retry:{},importLyrics:{})
        let original=controller.window!
        let window=DesignPreviewWindow(contentRect:.init(x:-10000,y:-10000,width:1120,height:790),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=original.contentView
        defer{window.reportedVisible=false;window.close();original.close()}
        let host=window.contentView!
        controller.model.previewContent = .demo;controller.model.previewLocked=false
        controller.model.music = LumnDashboardModel(title:"Design window fixture",artist:"Original demo",paused:false,isConnected:true)
        controller.model.page = .styles;controller.model.revision += 1
        func settle(){host.layoutSubtreeIfNeeded();pump(0.15);host.layoutSubtreeIfNeeded()}
        func button(_ id:String)->NSButton {
            func find()->NSButton?{descendants(host).compactMap{$0 as? NSButton}.first{$0.identifier?.rawValue == id}}
            if let value=find(){value.scrollToVisible(value.bounds);settle();return value}
            // Gallery grids are lazy. Reveal a bounded part of the actual scroll
            // document instead of mistaking an offscreen card for missing UI.
            for scroll in descendants(host).compactMap({$0 as? NSScrollView}) {
                let maximum=max(0,(scroll.documentView?.bounds.height ?? 0)-scroll.contentView.bounds.height)
                for step in 0...12 {
                    scroll.contentView.scroll(to:.init(x:0,y:maximum*Double(step)/12));scroll.reflectScrolledClipView(scroll.contentView);settle()
                    if let value=find(){value.scrollToVisible(value.bounds);settle();return value}
                }
            }
            preconditionFailure("Missing native gallery control: "+id)
        }
        settle()
        func identifiers()->[String]{descendants(host).compactMap{($0 as? NSButton)?.identifier?.rawValue}}
        check(!identifiers().contains{$0.hasPrefix("blue-lock-design-choice-")},"Styles page has no retired Blue alternative picker")
        let lyricPreviews=descendants(host).compactMap{$0 as? BeatsLyricsPreviewView}
        check(!lyricPreviews.isEmpty,"Styles window hosts its real native preview")
        for preview in lyricPreviews{preview.tick();check(descendants(preview).compactMap{$0 as? ConstellationRendererView}.first!.sceneDiagnostics["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"Hosted Styles inspector shows Ego Strike only")}
        controller.model.page = .lighting;controller.model.revision += 1;settle()
        check(!identifiers().contains{$0.contains("Aurora Ribbon") || $0.contains("Pulse Contour")},"Removed light families have no native picker controls")
        for family in families{
            let identifier="light-style-choice-"+family.rawValue
            button(identifier).performClick(nil);settle()
            check(settings.ambientMode == family,"Actual mode button selects \(family.rawValue)")
            check(settings.motionVersion(for:family) == family.fixedVersion!,"Mode selection resolves its one canonical pattern")
            check(!identifiers().contains{$0.hasPrefix("light-version-choice-")},"\(family.rawValue) has no version controls")
            let noOp=settings.presentationRevision,modelRevision=controller.model.revision
            button(identifier).performClick(nil);settle()
            check(settings.presentationRevision == noOp && controller.model.revision == modelRevision,"Selecting current \(family.rawValue) mode is quiet")
            let previews=descendants(host).compactMap{$0 as? BeatsLightPreviewView}
            check(!previews.isEmpty,"Canonical effect has its native Demo preview")
            for preview in previews{preview.tick();let light=descendants(preview).compactMap{$0 as? AmbientLightView}.first!;check(light.qualityDiagnostics["version"] as? Int == family.fixedVersion!.rawValue && light.qualityDiagnostics["mode"] as? String == family.rawValue && !light.isHidden,"Hosted inspector receives the canonical pattern without real playback")}
        }
        settings.ambientMode = .perimeter;controller.model.revision += 1;settle()
        check(!identifiers().contains{$0.hasPrefix("light-version-choice-")},"Non-versioned Orbit does not show an unused version picker")
        descendants(host).compactMap{$0 as? BeatsLightPreviewView}.forEach{$0.stop()};lyricPreviews.forEach{$0.stop()}
    }
    static func testHandoff() throws {
        let renderer=LyricRendererView(frame:.init(x:0,y:0,width:640,height:400));renderer.setDisplayScale(2)
        let window=DesignPreviewWindow(contentRect:renderer.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=renderer;window.setFrameOrigin(.init(x:-10000,y:-10000));defer{renderer.setRenderingEnabled(false);window.reportedVisible=false;window.close()}
        var state=LyricRenderState(words:"Every design keeps exact timing".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/3)},activeIndex:1,progress:0.5,style:.haikyuu,playing:false)
        renderer.update(state);renderer.setRenderingEnabled(true);_ = renderer.renderDisplaySnapshot();pump(0.45)
        let before=renderer.qualityDiagnostics["styleHandoffCaptures"] as! Int
        state.style = .blueLock;renderer.update(state);let changed=renderer.qualityDiagnostics
        check(changed["blueLockDesign"] as? String == BlueLockDesign.egoStrike.rawValue,"Entering Blue Lock uses retained Ego Strike")
        check(changed["styleHandoffCaptures"] as? Int == before+1 && changed["styleHandoffActive"] as? Bool == true,"Entering Blue Lock uses the finite existing transition")
        renderer.update(state);check(renderer.qualityDiagnostics["styleHandoffCaptures"] as? Int == before+1,"Repeated current style does not recapture or restart transition")
        pump(0.45);check(renderer.qualityDiagnostics["styleHandoffActive"] as? Bool == false && renderer.qualityDiagnostics["nativeClockRunning"] as? Bool == false,"Paused native style handoff retires its clock")
        state.words=[];state.activeIndex = -1;renderer.update(state);renderer.setRenderingEnabled(false)
        check(renderer.qualityDiagnostics["nativeClockRunning"] as? Bool == false && renderer.qualityDiagnostics["metalClockRunning"] as? Bool == false,"Empty teardown leaves no renderer clock")
    }
}
