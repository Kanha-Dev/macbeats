import AppKit
import CryptoKit

private final class InactiveControlsNoNetwork:URLProtocol {
    static var requests=0
    override class func canInit(with request:URLRequest)->Bool{true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func startLoading(){Self.requests+=1;client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet))}
    override func stopLoading(){}
}
@MainActor private final class InactiveControlsClock {var now=100.0}
@main @MainActor enum InactivePlayerExpansionProof {
    static var checks=0
    static func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw NSError(domain:"InactivePlayerExpansionProof",code:1,userInfo:[NSLocalizedDescriptionKey:message])}}
    static func descendants(_ v:NSView)->[NSView]{v.subviews.flatMap{[$0]+descendants($0)}}
    static func digest(_ s:String)->String{SHA256.hash(data:Data(s.utf8)).map{String(format:"%02x",$0)}.joined()}
    static func main()throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let home=URL(fileURLWithPath:ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!),support=home.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at:support.appendingPathComponent("Overrides"),withIntermediateDirectories:true)
        let suite="MacBeatsInactiveControls."+UUID().uuidString,defaults=UserDefaults(suiteName:suite)!,settings=AppSettings(defaults:defaults)
        defer{defaults.removePersistentDomain(forName:suite)}
        settings.audioReactive=false;settings.ambientEnabled=false;settings.keepAwake=false;settings.keepLyricsVisible=true;settings.alwaysVisible=false
        let descriptor=DisplayDescriptor(id:"uuid:inactive-player",legacyID:"1",name:"Isolated inactive controls",frame:.init(x:-960,y:-100,width:960,height:620),scale:2,isPrimary:true)
        var topology=DisplayTopology(displays:[descriptor]);let clock=InactiveControlsClock()
        let screen=NSScreen.screens.first!
        let overlays=OverlayController(topologyProvider:{topology},screenProvider:{_ in screen},observeDisplays:false,presentsWindows:false,usesLockIntegration:false,animationClock:{clock.now},automaticallyAnimates:false,allowsUnpresentedAnimations:true)
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[InactiveControlsNoNetwork.self]
        let session=URLSession(configuration:config);defer{session.invalidateAndCancel()}
        let provider=LyricsProvider(cacheDirectory:support.appendingPathComponent("Lyrics"),session:session)
        let coordinator=PlaybackCoordinator(settings:settings,overlays:overlays,supportDirectory:support,lyricsProvider:provider,enablesNativePlayers:false)
        defer{coordinator.stop();topology = .init(displays:[]);overlays.refreshDisplays()}
        let mediaID="Inactive001",lyrics=LyricsParser.lrc("[00:05.00]<00:05.00>Every <00:07.00>moment<00:09.00>\n[00:10.00]<00:10.00>Feels <00:12.00>alive<00:15.00>",duration:60,source:"Imported LRC")!
        let body=try JSONSerialization.jsonObject(with:JSONEncoder().encode(lyrics))
        try JSONSerialization.data(withJSONObject:["version":1,"lyrics":body]).write(to:support.appendingPathComponent("Overrides/"+digest("youtube:"+mediaID)+".json"))
        var sequence=0
        func write(_ reason:String)throws{
            sequence+=1;let old=reason=="stale",now=Date().timeIntervalSince1970,uptime=ProcessInfo.processInfo.systemUptime
            let value:[String:Any]=["protocolVersion":1,"source":"youtube-music-chrome","tabId":888,"mediaId":mediaID,"title":"Isolated controls","artist":"Mac Beats","pageURL":"https://music.youtube.com/watch?v="+mediaID,"duration":60,"position":6.0,"playbackRate":1,"paused":reason=="paused","buffering":reason=="buffering","isAdvertisement":reason=="advertisement","observedAt":now-(old ? 8:0),"receivedAt":now-(old ? 8:0),"sampledAt":now-(old ? 8:0),"receivedUptime":uptime-(old ? 8:0),"sampleAgeAtReceipt":old ? 8.0:0,"sequence":sequence,"event":"fixture","connected":true,"documentID":"inactive-controls-fixture"]
            try JSONSerialization.data(withJSONObject:value).write(to:support.appendingPathComponent("playback.json"),options:.atomic)
        }
        func pump(_ seconds:Double=0.2){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
        func settle(){clock.now+=2;overlays.sampleTransitions(at:clock.now)}
        func row()->[String:Any]{overlays.qualityDiagnostics.first{$0["displayID"] as? String==descriptor.id}!}
        func controlView()->NSView{let number=row()["controlsWindowNumber"] as! Int;return NSApp.windows.first{$0.windowNumber==number}!.contentView!}
        func expansion()->NSButton{descendants(controlView()).compactMap{$0 as? NSButton}.first{["Collapse player","Expand player","Resume playback to expand player"].contains($0.accessibilityLabel() ?? "")}!}
        func height()->CGFloat{(row()["lockControlsFrame"] as! [String:CGFloat])["height"]!}
        var callbacks=0;let callback=overlays.displayControl
        overlays.displayControl={id,action in callbacks+=1;callback?(id,action)}
        try write("playing");coordinator.start();pump(0.7);coordinator.startDisplayLyricMode(on:descriptor.id);pump();settle()
        try check(coordinator.livePresentation.hasLyrics && InactiveControlsNoNetwork.requests==0,"Local imported fixture loads (lyrics:\(coordinator.livePresentation.hasLyrics), network:\(InactiveControlsNoNetwork.requests), status:\(coordinator.status))")
        var observations=[[String:Any]]()
        for saved in [false,true] {for reason in ["paused","buffering","advertisement","stale"] {
            var profile=settings.displayLyricModeProfile(for:descriptor);profile.controlsCollapsed=saved;profile.controlsHidden=false;settings.setDisplayLyricModeProfile(profile,for:descriptor.id)
            try write(reason);pump(0.35);settle()
            let disabled=expansion(),before=settings.displayLyricModeProfile(for:descriptor),revision=settings.presentationRevision,prior=callbacks
            try check(row()["playbackActive"] as? Bool==false,"Actual coordinator inactive predicate: "+reason)
            try check(!disabled.isEnabled && disabled.accessibilityLabel()=="Resume playback to expand player","Forced compact explains disabled expansion")
            try check(disabled.toolTip?.contains("saved player size") == true,"Disabled help explains preserved preference")
            try check(abs(height()-LockControlsGeometry.lyricModeCollapsedSize.height)<0.01,"Inactive playback retains compact policy")
            try check(abs(disabled.alphaValue-0.3)<0.001,"Disabled icon remains muted through external motion")
            disabled.performClick(nil);_ = disabled.accessibilityPerformPress()
            // Even a direct native action dispatch must respect the disabled
            // control; it must not silently invert the stored player choice.
            if let action=disabled.action {_ = disabled.sendAction(action,to:disabled.target)}
            pump(0.06);settle()
            try check(settings.displayLyricModeProfile(for:descriptor)==before && settings.presentationRevision==revision && callbacks==prior,"Disabled native actions preserve actual profile and callbacks")
            try write("playing");pump(0.35);settle()
            let enabled=expansion(),label=saved ? "Expand player":"Collapse player",expected=saved ? LockControlsGeometry.lyricModeCollapsedSize.height:LockControlsGeometry.lyricModeExpandedSize.height
            try check(row()["playbackActive"] as? Bool==true && enabled.isEnabled && enabled.accessibilityLabel()==label,"Resume restores normal enabled state even if collapse geometry stays unchanged")
            try check(abs(height()-expected)<0.01 && settings.displayLyricModeProfile(for:descriptor).controlsCollapsed==saved,"Resume retains saved player size")
            enabled.performClick(nil);pump();settle()
            try check(settings.displayLyricModeProfile(for:descriptor).controlsCollapsed != saved && callbacks==prior+1,"Enabled native action toggles exactly one saved choice")
            let toggled=saved ? LockControlsGeometry.lyricModeExpandedSize.height:LockControlsGeometry.lyricModeCollapsedSize.height
            try check(abs(height()-toggled)<0.01,"Enabled native action reaches its actual expanded/compact frame")
            observations.append(["inactiveReason":reason,"savedCollapsed":saved,"disabledActionsChangedPreferences":false,"resumeEnabled":true,"nativeToggledHeight":height()])
        }}
        try check(InactiveControlsNoNetwork.requests==0,"All8inactive/resume cases stay local")
        let report:[String:Any]=["passed":true,"checks":checks,"cases":observations,"nativeDisplayCallbacks":callbacks,"windowsPresented":false,"productionPreferencesChanged":false,"musicAppsPolled":false,"audioOpened":false,"networkRequests":InactiveControlsNoNetwork.requests,"scope":"Actual coordinator→isolatedprofile→OverlayController inactive flag→native disabled/AX/directaction→existingcontrols spring. Pause/buffering/ad/stale for savedexpanded andsavedcompact, plusresume andactualnative toggle. No nonactivating-panel compositor/AXcache claim."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS inactive player expansion: \(checks) checks")
    }
}
