import AppKit
import QuartzCore

/// A synthetic destination screen forwards its link to the real display, so
/// retargeting exercises production invalidate/range/reset code, not a mock timer.
@MainActor private final class RefreshFixtureScreen: NSScreen {
    nonisolated(unsafe) let physical: NSScreen
    let maximum: Int
    let number: Int
    init(physical: NSScreen, maximum: Int, number: Int) { self.physical=physical; self.maximum=maximum; self.number=number; super.init() }
    override var maximumFramesPerSecond: Int { maximum }
    override var deviceDescription: [NSDeviceDescriptionKey:Any] { [NSDeviceDescriptionKey("NSScreenNumber"): NSNumber(value:number)] }
    override func displayLink(target: Any, selector: Selector) -> CADisplayLink { physical.displayLink(target:target,selector:selector) }
}

@main @MainActor struct DisplayRefreshTests {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/display-refresh")
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        var checks=0
        func expect(_ condition:@autoclosure()->Bool,_ message:String) { precondition(condition(),message);checks += 1 }
        for (maximum,expected) in [(30,30),(60,60),(75,75),(120,120),(144,144),(165,165),(240,120),(360,120),(241,121),(301,151),(0,60),(-1,60),(2000,60)] {
            expect(BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum:maximum)==expected,"Display policy clamps safely")
            let range=BeatsRefreshRatePolicy.range(hardwareMaximum:maximum)
            expect(range.maximum==Float(expected) && range.preferred==Float(expected) && range.minimum==Float(min(120,expected)),"Requested range matches hardware policy")
        }
        for maximum in 120...1000 {
            let divisor=max(1,maximum/120),native=Double(maximum)/Double(divisor)
            let range=BeatsRefreshRatePolicy.range(hardwareMaximum:maximum)
            expect(Double(range.minimum)<=native && native<=Double(range.maximum),"Range contains a real hardware factor at or above120")
        }
        let starts=[0.0,0.2,0.45,0.9],ends=[0.2,0.45,0.9,1.4]
        var sixty:[BeatsWordFrameSampling.Sample]=[],oneTwenty:[BeatsWordFrameSampling.Sample]=[]
        for hz in [60,120] {
            var previousPosition = -1.0
            for frame in 0..<hz {
                let sample=BeatsWordFrameSampling.sample(starts:starts,ends:ends,wordCount:4,position:0,sampledUptime:10,rate:1,playing:true,at:10+Double(frame)/Double(hz))!
                expect(sample.position>=previousPosition,"Monotonic playback sampling")
                previousPosition=sample.position
                if hz==60 {sixty.append(sample)} else {oneTwenty.append(sample)}
            }
        }
        for index in sixty.indices {
            expect(sixty[index]==oneTwenty[index*2],"60Hz and120Hz yield the same exact cue at the same monotonic instant")
        }
        expect(Set(oneTwenty.filter{$0.index==0}.map{Int(($0.progress*1e6).rounded())}).count>20,"120Hz advances real word progress, not30Hz duplicate states")
        let paused=BeatsWordFrameSampling.sample(starts:starts,ends:ends,wordCount:4,position:0.1,sampledUptime:10,rate:1,playing:false,at:11)!
        expect(paused.index==0 && abs(paused.position-0.1)<1e-9,"Paused anchor freezes")
        let fast=BeatsWordFrameSampling.sample(starts:starts,ends:ends,wordCount:4,position:0,sampledUptime:10,rate:2,playing:true,at:10.25)!
        expect(fast.index==2 && fast.position==0.5,"Playback rate retained")
        expect(BeatsWordFrameSampling.sample(starts:starts,ends:ends,wordCount:4,position:0,sampledUptime:10,rate:1,playing:true,at:14)==nil,"Stale anchor rejected")
        expect(BeatsWordFrameSampling.sample(starts:starts,ends:[],wordCount:4,position:0,sampledUptime:10,rate:1,playing:true,at:11)==nil,"Mismatched arrays rejected")
        let orderCases:[(starts:[Double],ends:[Double],position:Double)]=[
            ([0,1,2,3,1.5,2.5],[1,2,3,4,2.4,3.4],1.8),
            ([0,0,0.5],[0.3,0.5,1],0.2),
            ([0,1,0.75],[3,1.3,2],1.1),
            ([0,2,0.5],[0.2,2.5,0.6],1.5),
            ([0,1,0.7],[0.5,1.4,1],0.8)]
        for item in orderCases {
            let sample=BeatsWordFrameSampling.sample(starts:item.starts,ends:item.ends,wordCount:item.starts.count,position:item.position,sampledUptime:10,rate:1,playing:false,at:10)!
            let legacy=item.starts.lastIndex{$0<=item.position} ?? -1
            let active=legacy>=0 && item.position<item.ends[legacy]+0.75
            expect(sample.index==(active ? legacy:-1),"Unsorted/equal/overlapping/multilingual provider order and end-gap match legacy lastIndex semantics")
        }
        let mixed=LyricRendererView(frame:.init(x:0,y:0,width:640,height:400));mixed.setRenderingEnabled(true)
        var duet=LyricRenderState(words:["intro","君","है","مرحبا","混合","güneş"].map{.init(text:$0,lineID:0)},activeIndex:4,progress:0.5,style:.simple,playing:false)
        duet.visualStarts=[0,1,2,3,1.5,2.5];duet.visualEnds=[1,2,3,4,2.4,3.4]
        duet.visualPosition=1.8;duet.visualSampledUptime=ProcessInfo.processInfo.systemUptime
        mixed.update(duet)
        expect(mixed.qualityDiagnostics["presentedCueIndex"] as? Int == 4 && mixed.frozenPresentedState.words[4].text=="混合","Actual renderer preserves interleaved multilingual word-index mapping")
        mixed.setRenderingEnabled(false)
        let view=NSView(frame:.init(x:0,y:0,width:400,height:200))
        var calls=0
        let clock=BeatsDisplayFrameClock(view:view){_ in calls += 1}
        RunLoop.main.run(until:Date().addingTimeInterval(2.2))
        let nativeClock=clock.diagnostics
        if !NSScreen.screens.isEmpty {expect(calls>0,"The real NSScreen display link delivered frames with no presented window")}
        var retargetRows:[[String:Any]]=[]
        if let physical=NSScreen.main {
            let sixty=RefreshFixtureScreen(physical:physical,maximum:60,number:600)
            let fast=RefreshFixtureScreen(physical:physical,maximum:120,number:1200)
            clock.setScreenOverride(sixty);RunLoop.main.run(until:Date().addingTimeInterval(0.18))
            expect(clock.requestedFramesPerSecond==60 && clock.hardwareMaximumFramesPerSecond==60,"Retarget to60Hz changes native range")
            retargetRows.append(clock.diagnostics)
            clock.setScreenOverride(fast)
            expect((clock.diagnostics["observedMedianIntervalMs"] as? Double)==0,"Retarget resets oldscreen interval history")
            RunLoop.main.run(until:Date().addingTimeInterval(0.18))
            expect(clock.requestedFramesPerSecond==120 && clock.hardwareMaximumFramesPerSecond==120,"Retarget back to120 changes native range")
            retargetRows.append(clock.diagnostics)
            clock.setScreenOverride(nil)
        }
        clock.fireDate = .distantFuture
        let stopped=calls;RunLoop.main.run(until:Date().addingTimeInterval(0.06))
        expect(calls==stopped,"Paused native clock delivers no callbacks")
        clock.fireDate = Date();RunLoop.main.run(until:Date().addingTimeInterval(0.06))
        if !NSScreen.screens.isEmpty {expect(calls>stopped,"Resume reuses the native link")}
        clock.invalidate();let retired=calls;RunLoop.main.run(until:Date().addingTimeInterval(0.06))
        expect(calls==retired && !clock.isValid,"Invalidated link retires")
        weak var released:BeatsDisplayFrameClock?
        autoreleasepool { let orphan=BeatsDisplayFrameClock(view:view){_ in};released=orphan }
        expect(released==nil,"Weak relay breaks native target retention")
        let words="let every little word move with the music across this screen tonight".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
        var rows:[[String:Any]]=[]
        for style in [LyricVisualStyle.simple,.blueLock,.punkRocker,.visual] {
            let renderer=LyricRendererView(frame:.init(x:0,y:0,width:1728,height:1117))
            renderer.setDisplayScale(2);renderer.setRenderingEnabled(true)
            let began=ProcessInfo.processInfo.systemUptime
            var state=LyricRenderState(words:words,activeIndex:0,style:style,playing:true)
            state.visualStarts=words.indices.map{Double($0)*0.36};state.visualEnds=words.indices.map{Double($0+1)*0.36}
            state.visualSampledUptime=began;state.visualPosition=0;state.visualPlaybackRate=1
            renderer.update(state)
            RunLoop.main.run(until:Date().addingTimeInterval(1.75))
            let quality=renderer.qualityDiagnostics
            expect((quality["visualCueAdvances"] as? Int ?? 0)>=3,"Word index crosses real source timestamps without a second source update")
            expect((quality["visualProgressSamples"] as? Int ?? 0)>30,"Progress is sampled between source updates")
            expect((quality["visualCueCount"] as? Int)==words.count,"Actual anchor enters renderer")
            if style.usesNativeScene {
                let native=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!
                let scene=native.sceneDiagnostics
                let frames=(quality["frameClock"] as! [String:Any])["deliveredFrames"] as! Int
                expect(scene["externalFrameDriving"] as? Bool == true && scene["ownedClockRunning"] as? Bool == false,"Embedded typography uses its parent's display clock")
                expect(scene["externalFrames"] as? Int == frames,"Each actual parent display callback advances native typography exactly once, including cue changes")
                let before=scene["externalFrames"] as! Int
                // Thirty-Hz packets may change cue targets. They cannot add
                // extra physics steps between actual display callbacks.
                for packet in 0..<30 {
                    state.visualSampledUptime=ProcessInfo.processInfo.systemUptime
                    state.visualPosition=Double(packet)*0.036
                    renderer.update(state)
                }
                expect(native.sceneDiagnostics["externalFrames"] as? Int == before,"Source packets do not independently advance native movement")
                state.playing=false;renderer.update(state)
                RunLoop.main.run(until:Date().addingTimeInterval(0.08))
                expect(native.sceneDiagnostics["externalFrames"] as? Int == before,"Paused typography stops rather than receiving display-clock movement")
            }
            renderer.setRenderingEnabled(false)
            expect((renderer.qualityDiagnostics["frameClock"] as? [String:Any])?["running"] as? Bool == false,"Hidden renderer stops display-linked clock")
            rows.append(["style":style.rawValue,"fullResolutionPoints":[1728,1117],"scale":2,"quality":quality])
        }
        let exact=LyricRendererView(frame:.init(x:0,y:0,width:640,height:400));exact.setDisplayScale(2);exact.setRenderingEnabled(true)
        var midword=LyricRenderState(words:[.init(text:"precise",lineID:0)],activeIndex:0,progress:0,style:.simple,playing:true)
        midword.visualStarts=[0];midword.visualEnds=[1];midword.visualSampledUptime=ProcessInfo.processInfo.systemUptime
        exact.update(midword);RunLoop.main.run(until:Date().addingTimeInterval(0.05))
        midword.visualPosition=0.2;midword.visualSampledUptime=ProcessInfo.processInfo.systemUptime;midword.playbackTime=0.2;midword.progress=0.2;midword.primary = .systemRed
        exact.update(midword);RunLoop.main.run(until:Date().addingTimeInterval(0.12))
        let native=exact.subviews.compactMap{$0 as? ConstellationRendererView}.first!.sceneDiagnostics
        let sourceProgress=native["sourceProgress"] as! Double,fill=native["presentedWordFill"] as! Double
        expect(native["progressRate"] as? Double == 0,"Exact120Hz samples do not retain a second slope predictor")
        expect(abs(fill-sourceProgress)<0.03,"Midword color/style reconfiguration keeps native word fill aligned to timestamp")
        let beforeExpired=exact.qualityDiagnostics
        midword.visualSampledUptime=ProcessInfo.processInfo.systemUptime-5;midword.visualPosition=0;midword.progress=0
        exact.update(midword)
        let expired=exact.qualityDiagnostics
        expect(expired["presentedCueIndex"] as? Int == beforeExpired["presentedCueIndex"] as? Int && expired["presentedWordProgress"] as? Double == beforeExpired["presentedWordProgress"] as? Double,"Expired anchor freezes current display instead of rewinding its source position")
        expect(expired["visualCueCount"] as? Int == 0 && expired["presentedPlaying"] as? Bool == false,"Expired anchor clears sampling and stops continuous playback")
        exact.setRenderingEnabled(false)
        let nativeOnly=ConstellationRendererView(frame:.init(x:0,y:0,width:640,height:400))
        nativeOnly.setRenderingEnabled(true)
        var nativeState=LyricRenderState(words:[.init(text:"keep",lineID:0),.init(text:"moving",lineID:0)],activeIndex:0,progress:0.5,style:.shinobi,playing:true)
        nativeOnly.update(nativeState)
        RunLoop.main.run(until:Date().addingTimeInterval(0.06))
        expect(nativeOnly.sceneDiagnostics["ownedClockRunning"] as? Bool == true,"Standalone native views retain their own live clock")
        nativeOnly.setExternalFrameDriving(true)
        let base=ProcessInfo.processInfo.systemUptime
        nativeOnly.sampleExternalFrame(at:base)
        nativeOnly.sampleExternalFrame(at:base+1/120.0)
        nativeState.activeIndex=1;nativeState.progress=0;nativeOnly.update(nativeState)
        nativeOnly.sampleExternalFrame(at:base+2/120.0)
        expect(abs((nativeOnly.sceneDiagnostics["lastFrameDelta"] as! Double)-1/120.0)<1e-6,"A new word preserves the elapsed120Hz frame step instead of resetting its clock")
        nativeOnly.setRenderingEnabled(false)
        // Synthetic dual-screen CPU work shares the physical link and is
        // deliberately reported separately from physical multi-monitor FPS.
        var dualRows:[[String:Any]]=[]
        let dual = [LyricRendererView(frame:.init(x:0,y:0,width:1728,height:1117)),LyricRendererView(frame:.init(x:0,y:0,width:1920,height:1080))]
        for renderer in dual {
            renderer.setDisplayScale(2);renderer.setRenderingEnabled(true)
            var state=LyricRenderState(words:words,activeIndex:0,style:.visual,playing:true)
            state.visualStarts=words.indices.map{Double($0)*0.36};state.visualEnds=words.indices.map{Double($0+1)*0.36}
            state.visualSampledUptime=ProcessInfo.processInfo.systemUptime
            renderer.update(state)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(1.75))
        for renderer in dual {dualRows.append(renderer.qualityDiagnostics);renderer.setRenderingEnabled(false)}
        expect(NSApp.orderedWindows.isEmpty,"Probe presents no windows")
        let report:[String:Any]=["passed":true,"checks":checks,"screens":NSScreen.screens.map{["name":$0.localizedName,"maximumFPS":$0.maximumFramesPerSecond]},"nativeClock":nativeClock,"retargetedClock":retargetRows,"renderers":rows,"syntheticDualVisual":dualRows,"sourceUpdatesPerRenderer":1,"sourcePollingChanged":false,"resolutionReduced":false,"scope":"Real NSScreen callbacks and full-resolution offscreen CPU/native-layer work. Preferred120Hz does not certify physical GPU/compositor120FPS or override power/OS policy."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS \(checks) display refresh, anchored progress and lifecycle checks; actual native display-link diagnostics recorded")
    }
}
