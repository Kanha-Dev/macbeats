import AppKit
import CryptoKit
import ImageIO

private final class RestNoNetwork: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

@main @MainActor enum LyricRestTests {
    static var checks = 0
    static func check(_ value: @autoclosure () -> Bool,_ message:String) { checks += 1; precondition(value(),message) }
    static func descendants(_ view:NSView)->[NSView] { view.subviews.flatMap { [$0]+descendants($0) } }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        let timing = [LyricWord(text:"Stay",start:5,end:6),LyricWord(text:"here",start:6,end:7),LyricWord(text:"again",start:20,end:21)]
        let words = timing.enumerated().map { RenderedWord(text:$0.element.text,lineID:$0.offset<2 ? 0:1) }
        func frame(_ position:Double,playing:Bool=true)->LiveLyricsPresentation.Frame {
            .init(trackID:"rest-fixture",words:words,timing:timing,position:position,sampledAt:100,playing:playing,energy:0.3,bass:0.2,beat:0.1)
        }
        for position in [0.0,1,4.99] {
            let state=frame(position).sample(at:100)!
            check(state.isLyricRest && !state.hasActiveCue && state.words == LyricRenderState.musicRestWords,"Intro has music symbols, never future lyrics")
        }
        for position in [5.0,5.5,6,6.999,20,20.5] {
            let state=frame(position).sample(at:100)!
            check(state.hasActiveCue && !state.isLyricRest,"Actual source cue remains active")
        }
        for position in [7.0,7.1,8,8.999,21,22.999] {
            let state=frame(position).sample(at:100)!
            check(state.isCueEndHold && !state.isLyricRest && !state.hasActiveCue && state.hasPresentedCue && state.playing && state.progress==1,"Exact word end holds the completed word pose without extending its source cue")
            check(state.words == words && state.activeIndex == (position<20 ? 1:2),"Hold keeps the current recording and exact last word")
        }
        for position in [9.0,15,19.999,23,50] {
            let state=frame(position).sample(at:100)!
            check(state.words == LyricRenderState.musicRestWords && state.isLyricRest && !state.isCueEndHold && !state.hasActiveCue && !state.hasPresentedCue && state.progress == 0,"At two seconds, expired words become inactive music symbols")
        }
        check(frame(8,playing:false).sample(at:103.9)!.words == words,"Paused song time does not consume the hold")
        check(frame(20.1).sample(at:100)!.activeIndex == 2 && frame(20.1).sample(at:100)!.hasActiveCue,"Next timed cue returns immediately after symbols")
        check(frame(8).sample(at:100)!.words == words,"Backward seek restores a sentence within its hold")
        var accelerated=frame(8.5);accelerated.playbackRate=2
        check(accelerated.sample(at:100.25)!.words == LyricRenderState.musicRestWords,"The threshold follows playback rate")
        check(frame(15,playing:false).sample(at:102)!.isLyricRest,"Paused seek retains rest semantics")
        check(frame(15).sample(at:104)==nil,"Four-second stale data must still expire")
        let note = LiveLyricsPresentation.Frame(trackID:"instrumental",words:LyricRenderState.musicRestWords,timing:[],position:50,sampledAt:100,playing:true,energy:0,bass:0,beat:0,isMusicOnly:true).sample(at:100)!
        check(note.isLyricRest && !note.hasActiveCue && note.playing,"Unavailable lyric timeline has only music symbols")
        let unsorted = LiveLyricsPresentation.Frame(trackID:"duet",words:words,timing:[.init(text:"a",start:0,end:5),.init(text:"b",start:3,end:4),.init(text:"c",start:2,end:6)],position:3.5,sampledAt:100,playing:true,energy:0,bass:0,beat:0).sample(at:100)!
        check(unsorted.activeIndex==2 && unsorted.hasActiveCue,"Provider order is preserved for overlapping duet cues")

        // The existing display callback must cross the cutoff and recover the
        // next real cue without replacing its original source timeline.
        let liveView=LyricRendererView(frame:.init(x:0,y:0,width:640,height:420))
        liveView.setDisplayScale(2);liveView.setRenderingEnabled(true)
        var liveState=LyricRenderState(words:words,activeIndex:1,style:.simple,playing:true)
        liveState.visualStarts=[5,6,14];liveState.visualEnds=[6,7,16]
        liveState.visualPosition=8.5;liveState.visualPlaybackRate=2
        liveState.visualSampledUptime=ProcessInfo.processInfo.systemUptime
        liveView.update(liveState)
        RunLoop.main.run(until:Date().addingTimeInterval(0.6))
        check(liveView.qualityDiagnostics["presentedLayoutAnchorIndex"] as? Int == 0 && liveView.qualityDiagnostics["presentedCueIndex"] as? Int == -1,"Display callback changes expired native lyrics to symbols")
        check(liveView.qualityDiagnostics["visualCueCount"] as? Int == 3,"Symbol presentation retains the original source timeline")
        RunLoop.main.run(until:Date().addingTimeInterval(2.3))
        check(liveView.qualityDiagnostics["presentedCueIndex"] as? Int == 2,"Display callback restores the next native cue without a new packet")
        liveView.setRenderingEnabled(false)

        // All17 styles share the same source boundary and hold endpoint. The
        // companion native fixture compares selected glyph geometry on both
        // ordinary and Lyric Mode viewports; raster styles compare actual pixels.
        for style in LyricVisualStyle.allCases {
            var template=LyricRenderState(words:words,activeIndex:1,style:style,animationIntensity:0)
            let active=template.presentingTimedLyrics(at:6.999999,anchor:1,start:6,end:7)
            let held=template.presentingTimedLyrics(at:8.999,anchor:1,start:6,end:7)
            let ended=template.presentingTimedLyrics(at:9,anchor:1,start:6,end:7)
            check(active.hasActiveCue && !active.isCueEndHold,"\(style): true source cue remains active before its end")
            check(held.words==active.words && held.activeIndex==active.activeIndex && held.hasPresentedCue && !held.hasActiveCue && held.progress==1,"\(style): exact last word and highlight pose hold without claiming source timing")
            check(ended.words==LyricRenderState.musicRestWords && !ended.isCueEndHold,"\(style): two-second endpoint expires to symbols")
            let first=template.presentingTimedLyrics(at:5.75,anchor:0,start:5,end:5.5)
            check(first.isCueEndHold && first.activeIndex==0 && first.progress==1,"\(style): a gap after the first word holds that word without revealing the next")
            let next=template.presentingTimedLyrics(at:6,anchor:1,start:6,end:7)
            check(next.hasActiveCue && !next.isCueEndHold && next.progress==0,"\(style): a next real word wins before the hold expires")
            let intro=template.presentingTimedLyrics(at:0,anchor:nil)
            check(intro.words==LyricRenderState.musicRestWords && !intro.isCueEndHold,"\(style): intro never exposes a future lyric")
            template.isUntimed=true;template.isCueEndHold=true
            let untimed=template.presentingTimedLyrics(at:80,anchor:1,start:6,end:7)
            check(untimed.words==words && !untimed.isCueEndHold,"\(style): text-only lyrics bypass the timed hold and clear its flag")
            if !style.usesNativeScene {
                let view=LyricRendererView(frame:.init(x:0,y:0,width:960,height:620))
                view.setDisplayScale(2);view.setRenderingEnabled(true)
                view.update(active);let endpoint=view.renderDisplaySnapshot()!,count=view.qualityDiagnostics["composedWords"] as! Int
                view.update(held);let image=view.renderDisplaySnapshot()!
                check(image.width==1920 && image.height==1240,"Raster hold keeps full Retina resolution")
                check(view.qualityDiagnostics["composedWords"] as? Int==count,"Raster hold preserves active composition instead of repacking the sentence")
                check(view.qualityDiagnostics["cueEndHold"] as? Bool==true && view.qualityDiagnostics["presentedCueIndex"] as? Int == -1,"Raster diagnostics distinguish presentation hold from a source-active cue")
                let a=endpoint.dataProvider!.data! as Data,b=image.dataProvider!.data! as Data
                check(a.count==b.count && zip(a,b).filter{abs(Int($0.0)-Int($0.1))>1}.count<400,"Raster end hold preserves the endpoint scene at native resolution")
                let destination=CGImageDestinationCreateWithURL(out.appendingPathComponent("hold-\(style.rendererIndex).png") as CFURL,"public.png" as CFString,1,nil)!
                CGImageDestinationAddImage(destination,image,nil);check(CGImageDestinationFinalize(destination),"Save actual raster endpoint hold")
                view.setRenderingEnabled(false)
            }
        }

        // Real reader/provider/coordinator/overlay route in isolated data.
        let home=URL(fileURLWithPath:ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!),support=home.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at:support.appendingPathComponent("Overrides"),withIntermediateDirectories:true)
        let media="RestOwn0001",suite="MacBeatsRest.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let settings=AppSettings(defaults:defaults)
        settings.audioReactive=false;settings.ambientEnabled=false;settings.keepAwake=false
        settings.alwaysVisible=true;settings.keepLyricsVisible=false;settings.lockStyle = .simple;settings.lockAnimationIntensity=0;settings.animationIntensity=0
        let lyrics=TimedLyrics(lines:[.init(words:Array(timing[0..<2]),start:5,end:7),.init(words:[timing[2]],start:20,end:21)],source:"Imported",isWordSynced:true)
        let key=SHA256.hash(data:Data(("youtube:"+media).utf8)).map { String(format:"%02x",$0) }.joined()
        let body=try JSONSerialization.jsonObject(with:JSONEncoder().encode(lyrics))
        try JSONSerialization.data(withJSONObject:["version":1,"lyrics":body]).write(to:support.appendingPathComponent("Overrides/\(key).json"))
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[RestNoNetwork.self]
        let session=URLSession(configuration:config);defer { session.invalidateAndCancel() }
        let provider=LyricsProvider(cacheDirectory:support.appendingPathComponent("Lyrics"),session:session)
        let screen=NSScreen.screens.first!,display=DisplayDescriptor(id:"fixture:rest",legacyID:"145",name:"Rest fixture",frame:.init(x:-960,y:-620,width:960,height:620),scale:2,isPrimary:true)
        let overlay=OverlayController(topologyProvider:{.init(displays:[display])},screenProvider:{_ in screen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false)
        let coordinator=PlaybackCoordinator(settings:settings,overlays:overlay,supportDirectory:support,lyricsProvider:provider,enablesNativePlayers:false)
        defer {coordinator.stop()}
        var sequence=0
        func write(_ position:Double,paused:Bool=false,ad:Bool=false,age:Double=0) throws {
            sequence+=1;let now=Date().timeIntervalSince1970-age,up=ProcessInfo.processInfo.systemUptime-age
            let snapshot:[String:Any]=["protocolVersion":1,"source":"youtube-music-chrome","tabId":145,"mediaId":media,"title":"Own rest fixture","artist":"Mac Beats","pageURL":"https://music.youtube.com/watch?v="+media,"duration":60,"position":position,"playbackRate":1,"paused":paused,"buffering":false,"isAdvertisement":ad,"observedAt":now,"receivedAt":now,"sampledAt":now,"receivedUptime":up,"sampleAgeAtReceipt":0,"sequence":sequence,"event":"fixture","connected":true,"documentID":"rest-fixture"]
            try JSONSerialization.data(withJSONObject:snapshot).write(to:support.appendingPathComponent("playback.json"),options:.atomic)
        }
        func pump(_ seconds:Double=0.30){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
        func report()->[String:Any]{overlay.qualityDiagnostics.first!}
        try write(7.1);coordinator.start();pump(0.45)
        overlay.transition(toLocked:true);pump()
        check(report()["cueEndHold"] as? Bool == true && report()["presentedCueIndex"] as? Int == -1 && report()["presentedWordProgress"] as? Double == 1,"Normal lock screen holds the completed word during a real source gap")
        coordinator.sendControl("toggleLockLyricMode");pump(0.25)
        check(report()["lyricMode"] as? Bool == true && report()["cueEndHold"] as? Bool == true,"Lock Lyric Mode preserves the same endpoint hold")
        try write(15);pump()
        check(report()["lyricRest"] as? Bool == true && report()["presentedLayoutAnchorIndex"] as? Int == 0 && report()["presentedCueIndex"] as? Int == -1,"Expired Lyric Mode sentence becomes music symbols through the real coordinator")
        try write(20.1);pump()
        check(report()["presentedCueIndex"] as? Int == 2 && report()["lyricRest"] as? Bool == false,"Next source cue resumes active highlighting")
        try write(0);pump()
        check(report()["lyricRest"] as? Bool == true && report()["presentedCueIndex"] as? Int == -1,"Backward seek into intro does not retain later lyrics")
        try write(10,paused:true);pump(0.8)
        check(report()["renderingEnabled"] as? Bool == false,"Pause still retires lock-screen lyrics despite sentence retention")
        try write(10,ad:true);pump(0.8)
        check(report()["renderingEnabled"] as? Bool == false,"Advertisement never inherits the last sentence")
        try write(10,age:5);pump(0.8)
        check(report()["renderingEnabled"] as? Bool == false,"Lost/stale music still retires content")
        try JSONSerialization.data(withJSONObject:["passed":true,"checks":checks,"scope":"Actual isolated coordinator, two-second endpoint presentation hold, truthful source activity, exact boundaries, all17styles, intro/untimed/seek/rate, full Retina raster endpoints and lock pause/ad/stale retirement; native geometry companion is separate."],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS \(checks) lyric-rest policy, raster and integrated playback checks")
    }
}
