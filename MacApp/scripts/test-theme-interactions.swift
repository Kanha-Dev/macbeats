import AppKit
import SwiftUI
import CryptoKit
import Combine

@MainActor private final class InteractionApplication: NSApplication {
    var fixtureActive=true
    override var isActive: Bool { fixtureActive }
}
@MainActor private final class InteractionWindow: NSWindow {
    var fixtureVisible=true, fixtureOccluded=false
    override var isVisible: Bool { fixtureVisible }
    override var occlusionState: NSWindow.OcclusionState { fixtureOccluded ? []:.visible }
}
@MainActor private final class InteractionRoot:NSView { override var isFlipped:Bool {true} }
@MainActor private final class WeakInteractionBox { weak var view:BeatsThemeActivationView? }
@MainActor private final class ActivationRecorder:NSObject {
    var rows:[Notification]=[]
    override init() {super.init();NotificationCenter.default.addObserver(self,selector:#selector(record),name:BeatsThemeActivation.notification,object:nil)}
    @objc private func record(_ note:Notification) {rows.append(note)}
    deinit {NotificationCenter.default.removeObserver(self)}
}
@MainActor private final class NavigationState:ObservableObject {
    var route:String?="initial", target:String?="next", eligible=true
    var callbacks=0, reads=0, eligibilityReads=0
    func fingerprint()->String? {reads+=1;return route}
    func eligibility()->Bool {eligibilityReads+=1;return eligible}
    func action() {callbacks+=1;route=target}
}
private struct InteractionActions:View {
    let state:NavigationState
    let action:(String)->Void
    var body:some View {
        VStack(spacing:8) {
            Button {action("sidebar")} label:{BeatsSidebarTitle("Sidebar").frame(width:180,height:36)}
                .buttonStyle(BeatsActionButtonStyle(theme:.spiderman,plain:true)).beatsNavigationFeedback(.sidebar,eligible:{state.eligibility()})
            Button {action("footer")} label:{Text("Footer").frame(width:180,height:42)}
                .buttonStyle(BeatsActionButtonStyle(theme:.blueLock,plain:true)).beatsNavigationFeedback(.sidebarFooter,eligible:{state.eligibility()})
            Button {action("quiet")} label:{Text("Quiet").frame(minWidth:80,minHeight:28)}
                .buttonStyle(BeatsActionButtonStyle(theme:.spiderman))
            Button {action("original")} label:{Text("Original").frame(width:180,height:36)}
                .buttonStyle(BeatsActionButtonStyle(theme:.original,plain:true)).beatsNavigationFeedback(.sidebar)
            Button {action("disabled")} label:{Text("Disabled").frame(width:180,height:36)}
                .buttonStyle(BeatsActionButtonStyle(theme:.superman,plain:true)).beatsNavigationFeedback(.sidebar).disabled(true)
        }.padding(24).environment(\.beatsNavigationState,{state.route}).environment(\.macBeatsTheme,.spiderman)
    }
}
private final class InteractionBoundsView:NSView {
    override func hitTest(_ point:NSPoint)->NSView? {nil}
}
private struct InteractionBounds:NSViewRepresentable {
    let name:String
    func makeNSView(context:Context)->NSView {InteractionBoundsView()}
    func updateNSView(_ view:NSView,context:Context) {view.identifier = .init(name);view.setAccessibilityElement(false)}
}
private struct InteractionProtectionMask:ViewModifier {
    let enabled:Bool
    @ViewBuilder func body(content:Content)->some View {
        if enabled {content.opacity(0).overlay(Color.white)} else {content}
    }
}
/// Production sidebar labels, spacing, panel modifier and fonts, with inert
/// native markers on the actual laid-out content rather than guessed rectangles.
private struct SidebarControlProof:View {
    let theme:MacBeatsAppTheme
    var depth:CGFloat=0
    var protectionMask=false
    var reactionControl:Int?=nil
    private let labels=["Now Playing","Styles","Desktop","Lock Screen","Lights","Settings"]
    private let icons=["waveform","textformat.size","display","lock.rectangle","sparkles.rectangle.stack","slider.horizontal.3"]
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            VStack(spacing:4) {
                ForEach(0..<6,id:\.self) {i in
                    Button {} label: {
                        HStack(spacing:10) {
                            Image(systemName:icons[i]).frame(width:18).background(InteractionBounds(name:"protected-\(i)-icon")).modifier(InteractionProtectionMask(enabled:protectionMask))
                            BeatsSidebarTitle(labels[i]).lineLimit(1).layoutPriority(1).background(InteractionBounds(name:"protected-\(i)-label")).modifier(InteractionProtectionMask(enabled:protectionMask))
                            Spacer(minLength:2)
                            Circle().fill(Color(nsColor:theme.palette.accent)).frame(width:4,height:4).background(InteractionBounds(name:"protected-\(i)-dot")).modifier(InteractionProtectionMask(enabled:protectionMask))
                        }.beatsFont(13,weight:.semibold).padding(.horizontal,11).padding(.vertical,10)
                            .foregroundStyle(Color(nsColor:theme.palette.text))
                            .modifier(BeatsThemeNavigationModifier(theme:theme,selected:!protectionMask))
                    }.buttonStyle(.plain).background(InteractionBounds(name:"target-\(i)"))
                        .modifier(BeatsSidebarReactionModifier(theme:theme,depth:sampleDepth(i)))
                }
            }
            Button {} label: {
                HStack(spacing:9) {
                    BeatsBrandMark(theme:theme).frame(width:17,height:17).background(InteractionBounds(name:"protected-6-icon")).modifier(InteractionProtectionMask(enabled:protectionMask))
                    VStack(alignment:.leading,spacing:2) {
                        BeatsSidebarTitle("App theme").beatsFont(10,weight:.medium).background(InteractionBounds(name:"protected-6-label")).modifier(InteractionProtectionMask(enabled:protectionMask))
                        BeatsSidebarTitle(theme.rawValue).beatsFont(11,weight:.semibold).background(InteractionBounds(name:"protected-6-theme")).modifier(InteractionProtectionMask(enabled:protectionMask))
                    }
                    Spacer()
                    Image(systemName:"chevron.right").beatsFont(9).background(InteractionBounds(name:"protected-6-chevron")).modifier(InteractionProtectionMask(enabled:protectionMask))
                }.padding(12).frame(maxWidth:.infinity)
                    .background(protectionMask ? Color.clear:Color(nsColor:theme.palette.selected),in:RoundedRectangle(cornerRadius:12))
            }.buttonStyle(.plain).background(InteractionBounds(name:"target-6")).modifier(BeatsSidebarReactionModifier(theme:theme,depth:sampleDepth(6)))
            Button {} label: {
                HStack(spacing:6) {
                    Image(systemName:"checkmark.circle").background(InteractionBounds(name:"protected-7-icon")).modifier(InteractionProtectionMask(enabled:protectionMask))
                    BeatsSidebarTitle("Setup").background(InteractionBounds(name:"protected-7-label")).modifier(InteractionProtectionMask(enabled:protectionMask))
                }.beatsFont(12).padding(.leading,11).frame(maxWidth:.infinity,minHeight:32,alignment:.leading)
            }.buttonStyle(.plain).background(InteractionBounds(name:"target-7")).modifier(BeatsSidebarReactionModifier(theme:theme,depth:sampleDepth(7)))
        }.frame(width:204).padding(.horizontal,16).padding(.top,24)
            .frame(width:360,height:520,alignment:.topLeading)
            .background(protectionMask ? Color.clear:Color(nsColor:theme.palette.sidebar))
            .foregroundStyle(Color(nsColor:theme.palette.text)).environment(\.macBeatsTheme,theme)
    }
    private func sampleDepth(_ index:Int)->CGFloat {reactionControl == nil || reactionControl == index ? depth:0}
}
@MainActor private final class PixelCalibration:NSView {
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override func draw(_ rect:NSRect) {let c=NSGraphicsContext.current!.cgContext;c.setFillColor(NSColor.white.cgColor);c.fill(CGRect(x:8,y:10,width:4,height:4))}
}
@MainActor private final class ArtworkClipMask:NSView {
    let path:CGPath
    init(frame:NSRect,path:CGPath) {self.path=path;super.init(frame:frame)}
    required init?(coder:NSCoder) {nil}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override func draw(_ rect:NSRect) {
        let c=NSGraphicsContext.current!.cgContext
        c.setFillColor(NSColor.white.cgColor);c.addPath(path);c.fillPath()
    }
}
/// Reference branch copied from the verified 1.26 archive. The line collector
/// executes that branch unchanged; native drawing only relocates and weights it.
@MainActor private final class Reference126WebView:NSView {
    let progress:Double,reference:Bool,radius:CGFloat
    init(size:CGSize,progress:Double,reference:Bool,radius:CGFloat) {self.progress=progress;self.reference=reference;self.radius=radius;super.init(frame:.init(origin:.zero,size:size))}
    required init?(coder:NSCoder) {nil}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    static func archivedSample(_ progress:Double,_ r:CGFloat)->BeatsSpiderWebArtwork.Sample {
        let t=CGFloat(progress),p=MacBeatsAppTheme.spiderman.palette
        func ease(_ x:CGFloat)->CGFloat {let u=min(1,max(0,x));return u*u*(3-2*u)}
        let fade=ease(t/0.09)*ease((1-t)/0.28)
        var cast:[CGPoint]=[],spokes:[[CGPoint]]=[],rings:[[CGPoint]]=[]
        func line(_ points:[CGPoint],_ color:NSColor,_ width:CGFloat=1.6) {
            if width==1.5 {cast=points} else if width==1 {rings.append(points)} else {spokes.append(points)}
        }
        func rays(_ count:Int,_ radius:CGFloat,_ length:CGFloat,_ color:NSColor,_ phase:CGFloat=0) {
            for i in 0..<count {
                let a=CGFloat(i)*2 * .pi/CGFloat(count)+phase
                line([.init(x:cos(a)*radius,y:sin(a)*radius),.init(x:cos(a)*(radius+length),y:sin(a)*(radius+length))],color)
            }
        }
            let reach=min(1,t/0.38), end=CGPoint(x:-r*1.15*(1-reach),y:-r*(1-reach))
            line([.init(x:-r*1.15,y:-r),end],p.secondary,1.5)
            if t>0.22 {
                let rr=r*min(1,(t-0.22)/0.30)
                rays(8,2,rr,p.secondary.withAlphaComponent(0.8),-.pi/8)
                for scale:CGFloat in [0.32,0.65,1] {
                    line((0...8).map{ let a=CGFloat($0) * .pi/4 - .pi/8; let radius=rr*scale*(1+0.05*sin(CGFloat($0) * 2+t*6)); return .init(x:cos(a)*radius,y:sin(a)*radius) },p.accent.withAlphaComponent(0.75),1)
                }
            }
        let rr=spokes.first.map{hypot($0[1].x-$0[0].x,$0[1].y-$0[0].y)} ?? 0
        return .init(castOrigin:cast[0],castEnd:cast[1],spokes:spokes,rings:rings,webRadius:rr,opacity:fade*0.88)
    }
    override func draw(_ dirtyRect:NSRect) {
        let c=NSGraphicsContext.current!.cgContext
        if !reference {BeatsSpiderWebArtwork.draw(context:c,size:bounds.size,progress:progress,referenceRadius:radius);return}
        guard progress>0 && progress<1 else {return}
        let shape=Self.archivedSample(progress,radius),p=MacBeatsAppTheme.spiderman.palette
        let scale=max(0,min(bounds.width,bounds.height)-1.5)/(2.3*radius)
        c.saveGState();defer{c.restoreGState()};c.setAlpha(shape.opacity);c.translateBy(x:bounds.midX,y:bounds.midY);c.scaleBy(x:scale,y:scale)
        func line(_ points:[CGPoint],_ color:NSColor,_ width:CGFloat) {
            c.beginPath();c.move(to:points[0]);for p in points.dropFirst(){c.addLine(to:p)}
            c.setStrokeColor(color.cgColor);c.setLineWidth(max(width,0.45/scale));c.setLineCap(.round);c.setLineJoin(.round);c.strokePath()
        }
        line([shape.castOrigin,shape.castEnd],p.secondary,1.5)
        for spoke in shape.spokes {line(spoke,p.secondary.withAlphaComponent(0.8),1.6)}
        for ring in shape.rings {line(ring,p.accent.withAlphaComponent(0.75),1)}
    }
}
private struct InteractionRaster {
    let file:String, hash:String
    let alphaSamples:Int
    let bitmap:NSBitmapImageRep
    var report:[String:Any] {["file":file,"rawPixelSHA256":hash,"nonemptyAlphaSamples":alphaSamples,"scale":2]}
}
@main @MainActor enum ThemeInteractionTests {
    static var checks=0, rowsInverted=false
    static func main()throws {
        guard let app=InteractionApplication.shared as? InteractionApplication else {throw failure("Fixture needs its application singleton")}
        app.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/theme-interactions-1.35")
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        var report:[String:Any] = ["passed":false,"productionPreferencesChanged":false,
            "scope":"Actual native selection controls, shared navigation activation via real native callbacks, window-scoped notification receipt and production overlay rasters. Fixture-local active/visible overrides avoid focusing the installed app. Offscreen SwiftUI AX activation, if unavailable, stays explicitly unverified. No display-FPS claim."]
        do {
            try expect(NSApp === app,"Fixture owns its application singleton")
            for bits in 0..<32 {
                let f=(0..<5).map {bits & (1 << $0) != 0}
                let actual=BeatsThemeActivationView.permitsMotion(enabled:f[0],attached:f[1],visible:f[2],active:f[3],reduceMotion:f[4])
                try expect(actual == (f[0] && f[1] && f[2] && f[3] && !f[4]),"Motion gate mismatch \(bits)")
            }
            report["pureGateCombinations"]=32
            report["retiredHinataPreferenceIgnored"]=try hinataPreferenceEvidence()
            report["sourceInventory"]=try sourceInventory()
            let lifetime=WeakInteractionBox()
            var native=try autoreleasepool {try nativeActions(app:app,lifetime:lifetime,out:out)}
            try expect(lifetime.view == nil,"Overlay deallocates after native drawing autoreleases drain")
            native["releasedAfterTeardown"]=true;report["nativeActions"]=native
            report["pixelCoordinateCalibration"]=try calibrate(out:out)
            report["restoration126"]=try restorationEvidence(out:out)
            report["phaseEvidence"]=try phaseEvidence(out:out)
            report["fullArtworkMatrixExecuted"]=ProcessInfo.processInfo.environment["MACBEATS_INTERACTION_FULL_MATRIX"] == "1"
            report["checks"]=checks;report["passed"]=true
            try write(report,to:out.appendingPathComponent("verification.json"))
            let count=(report["phaseEvidence"] as! [String:Any])["captures"] as! Int
            print("PASS sidebar character interactions: \(checks) checks; native input, route/eligibility semantics, finite reaction phases and \(count) native 2x phase rasters. \(out.path)")
        } catch {
            report["checks"]=checks;report["error"]=String(describing:error)
            try? write(report,to:out.appendingPathComponent("verification.json"));throw error
        }
    }

    private static func nativeActions(app:InteractionApplication,lifetime:WeakInteractionBox,out:URL)throws->[String:Any] {
        let window=InteractionWindow(contentRect:.init(x:-12000,y:-12000,width:860,height:620),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let root=InteractionRoot(frame:.init(x:0,y:0,width:860,height:620)),inset=NSView(frame:.init(x:63,y:81,width:500,height:340)),inner=InteractionRoot(frame:.init(x:27,y:39,width:420,height:220))
        root.addSubview(inset);inset.addSubview(inner);window.contentView=root
        defer {window.contentView=nil;window.close()}
        let source=BeatsSelectionButton(frame:.init(x:31,y:47,width:188,height:54));inner.addSubview(source)
        let recorder=ActivationRecorder(),state=NavigationState()
        var galleryCallbacks=0
        source.onPress={galleryCallbacks+=1}
        var overlay:BeatsThemeActivationView?=BeatsThemeActivationView(frame:root.bounds)
        lifetime.view=overlay;root.addSubview(overlay!);overlay!.configure(enabled:true)
        let live = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        try expect(source.acceptsFirstResponder && source.acceptsFirstMouse(for:nil),"Native galleries retain focus and first-click semantics")
        try expect(overlay!.hitTest(.init(x:120,y:160)) == nil,"Presentation overlay cannot intercept input")
        let galleryNotes=recorder.rows.count
        source.mouseDown(with:mouse(source,window:window));source.keyDown(with:key(window:window,code:49,characters:" "));source.keyDown(with:key(window:window,code:36,characters:"\r"))
        try expect(source.accessibilityPerformPress(),"Gallery accessibility press is handled")
        try expect(galleryCallbacks==4 && recorder.rows.count==galleryNotes && overlay!.activationCount==0,"Actual gallery mouse/Space/Return/AX callbacks are exactly once and always silent")
        source.keyDown(with:key(window:window,code:49,characters:" ",repeatKey:true));source.isEnabled=false
        source.mouseDown(with:mouse(source,window:window));source.keyDown(with:key(window:window,code:36,characters:"\r"))
        try expect(!source.accessibilityPerformPress() && galleryCallbacks==4 && recorder.rows.count==galleryNotes,"Disabled/repeating native gallery controls cannot act or emit")
        source.isEnabled=true
        var role=BeatsNavigationRole.sidebar,theme=MacBeatsAppTheme.blueLock
        source.onPress={
            BeatsThemeActivation.perform(from:source,theme:theme,feedback:.init(role:role,eligible:{state.eligibility()}),state:{state.fingerprint()}) {state.action()}
        }
        var routes:[[String:Any]]=[]
        func exercise(_ label:String,_ invoke:()->Void)throws {
            overlay!.clear();state.target="route-"+label
            let callbacks=state.callbacks,notes=recorder.rows.count,pulses=overlay!.activationCount
            let expectedWindow=source.convert(source.bounds,to:nil),expectedOverlay=overlay!.convert(source.bounds,from:source)
            invoke()
            try expect(state.callbacks==callbacks+1 && state.route==state.target,"\(label) navigation invokes its real action once")
            try expect(recorder.rows.count==notes+1,"\(label) route change emits once")
            let note=recorder.rows.last!
            try expect((note.object as? NSWindow) === window && note.userInfo?["role"] as? BeatsNavigationRole == role,"\(label) retains source window/navigation role")
            try expect((note.userInfo?["rect"] as? CGRect).map{same($0,expectedWindow)} == true,"\(label) nested/flipped bounds convert to window coordinates")
            try expect(overlay!.activationCount==pulses+(live ? 1:0),"\(label) actual receipt respects system Reduce Motion")
            if live {try expect(same(overlay!.targetRect,expectedOverlay) && overlay!.role==role && overlay!.animationRunning,"\(label) native overlay converts rect and starts one pulse")}
            routes.append(["input":label,"callbackDelta":state.callbacks-callbacks,"signalDelta":recorder.rows.count-notes,"windowRect":NSStringFromRect(expectedWindow),"overlayRect":NSStringFromRect(expectedOverlay),"role":role.rawValue])
        }
        try exercise("mouse") {source.mouseDown(with:mouse(source,window:window))}
        role = .sidebar;try exercise("Space") {source.keyDown(with:key(window:window,code:49,characters:" "))}
        role = .sidebarFooter;try exercise("Return") {source.keyDown(with:key(window:window,code:36,characters:"\r"))}
        role = .sidebar;try exercise("AX") {_=source.accessibilityPerformPress()}
        overlay!.clear();state.target="rapid-same-target"
        let rapidCalls=state.callbacks,rapidNotes=recorder.rows.count
        _=source.accessibilityPerformPress();_=source.accessibilityPerformPress()
        try expect(state.callbacks==rapidCalls+2 && recorder.rows.count==rapidNotes+1,"Two presses before redraw execute twice but only the first changed route emits")
        let repeatedNotes=recorder.rows.count;source.keyDown(with:key(window:window,code:49,characters:" ",repeatKey:true))
        source.isEnabled=false;source.mouseDown(with:mouse(source,window:window));source.keyDown(with:key(window:window,code:36,characters:"\r"))
        try expect(!source.accessibilityPerformPress() && state.callbacks==rapidCalls+2 && recorder.rows.count==repeatedNotes,"Disabled/repeating navigation input cannot enter the helper")
        source.isEnabled=true
        state.eligible=false;state.target="ineligible-change"
        let deniedCalls=state.callbacks,deniedNotes=recorder.rows.count
        _=source.accessibilityPerformPress()
        try expect(state.callbacks==deniedCalls+1 && state.route==state.target && recorder.rows.count==deniedNotes,"Live eligibility=false preserves the action and suppresses feedback")
        state.eligible=true;state.target="eligible-again";_=source.accessibilityPerformPress()
        try expect(recorder.rows.count==deniedNotes+1,"Eligibility reopens before any view redraw")
        role = .none;state.target="quiet-control-change"
        let quietReads=state.reads,quietEligibilityReads=state.eligibilityReads,quietCalls=state.callbacks,quietNotes=recorder.rows.count
        _=source.accessibilityPerformPress()
        try expect(state.callbacks==quietCalls+1 && state.route==state.target && recorder.rows.count==quietNotes,"Opt-out setting/playback controls execute without decoration")
        try expect(state.reads==quietReads && state.eligibilityReads==quietEligibilityReads,"Quiet controls avoid route/eligibility work")
        role = .sidebar;theme = .original;state.target="native-original";_=source.accessibilityPerformPress()
        try expect(recorder.rows.count==quietNotes,"Original action remains undecorated")
        theme = .blueLock;state.target=state.route;_=source.accessibilityPerformPress()
        try expect(recorder.rows.count==quietNotes,"Unchanged route fingerprint is silent")
        state.route=nil;state.target=nil;_=source.accessibilityPerformPress()
        try expect(recorder.rows.count==quietNotes,"Untracked navigation state is silent")
        let normalFrame=source.frame
        for shortFrame in [CGRect(x:31,y:47,width:149,height:54),CGRect(x:31,y:47,width:188,height:29)] {
            source.frame=shortFrame;state.target=UUID().uuidString;let calls=state.callbacks,notes=recorder.rows.count;_=source.accessibilityPerformPress()
            try expect(state.callbacks==calls+1 && recorder.rows.count==notes,"Too-small controls act normally without an unusable cue")
        }
        source.frame=normalFrame;source.removeFromSuperview();state.target="detached"
        let detachedNotes=recorder.rows.count;_=source.accessibilityPerformPress()
        try expect(state.route==state.target && recorder.rows.count==detachedNotes,"Detached action still runs without a window effect")
        inner.addSubview(source)
        overlay!.configure(enabled:false);state.target="motion-disabled"
        let disabledPulses=overlay!.activationCount,disabledNotes=recorder.rows.count;_=source.accessibilityPerformPress()
        try expect(recorder.rows.count==disabledNotes+1 && overlay!.activationCount==disabledPulses && !overlay!.animationRunning,"Disabling presentation leaves navigation functional")
        overlay!.configure(enabled:true);app.fixtureActive=false;state.target="inactive";_=source.accessibilityPerformPress()
        try expect(overlay!.activationCount==disabledPulses && !overlay!.animationRunning,"Inactive application cannot start a presentation")
        app.fixtureActive=true;window.fixtureOccluded=true;state.target="occluded";_=source.accessibilityPerformPress()
        try expect(overlay!.activationCount==disabledPulses && !overlay!.animationRunning,"Occluded window cannot start a presentation")
        window.fixtureOccluded=false
        let foreignWindow=InteractionWindow(contentRect:.init(x:-15000,y:-15000,width:300,height:200),styleMask:[.borderless],backing:.buffered,defer:false)
        foreignWindow.isReleasedWhenClosed=false;foreignWindow.contentView=NSView(frame:.init(x:0,y:0,width:300,height:200))
        let foreign=NSView(frame:.init(x:10,y:20,width:180,height:40));foreignWindow.contentView!.addSubview(foreign)
        let beforeForeign=overlay!.activationCount;var foreignState="before"
        BeatsThemeActivation.perform(from:foreign,theme:.spiderman,feedback:.init(role:.sidebar),state:{foreignState}) {foreignState="after"}
        try expect(overlay!.activationCount==beforeForeign,"Foreign-window navigation cannot animate this overlay")
        foreignWindow.contentView=nil;foreignWindow.close()
        source.onPress={BeatsThemeActivation.perform(from:source,theme:.blueLock,feedback:.init(role:.sidebar),state:{state.route}) {state.target="replaced";state.action();source.removeFromSuperview()}}
        let replacementRect=source.convert(source.bounds,to:nil),replacementNotes=recorder.rows.count;_=source.accessibilityPerformPress()
        try expect(source.window==nil && recorder.rows.count==replacementNotes+1 && (recorder.rows.last?.userInfo?["rect"] as? CGRect).map{same($0,replacementRect)} == true,"Navigation captures geometry before replacing its source")
        inner.addSubview(source)
        let reactions=try reactionEvidence(overlay:overlay!,source:source,window:window,live:live)
        let hinataLifecycle=try hinataLifecycleEvidence(overlay:overlay!,source:source,window:window,recorder:recorder,live:live)
        let wrapper=try wrapperActions(window:window,root:root,recorder:recorder,out:out)
        overlay!.clear();overlay!.render(theme:.spiderman,rect:.init(x:200,y:180,width:180,height:42),progress:0.4,role:.sidebar)
        try expect(!overlay!.animationRunning,"Deterministic render cannot start a clock")
        overlay!.isHidden=true;try expect(overlay!.progress==1 && !overlay!.animationRunning,"Hiding clears presentation");overlay!.isHidden=false
        if live {
            source.onPress={BeatsThemeActivation.perform(from:source,theme:.blueLock,feedback:.init(role:.sidebar),state:{state.route}) {state.target=UUID().uuidString;state.action()}}
            let burst=overlay!.activationCount
            for _ in 0..<12 {_=source.accessibilityPerformPress()}
            try expect(overlay!.activationCount==burst+12 && overlay!.animationRunning,"Rapid changed-route presses replace a single native overlay clock")
            RunLoop.main.run(until:Date().addingTimeInterval(BeatsThemeActivationView.duration+0.10))
            try expect(overlay!.progress==1 && !overlay!.animationRunning,"The bounded live pulse stops and clears")
            let resizeBox=BeatsActionAnchorBox();resizeBox.view=source;var resizeRoute="before-resize"
            BeatsThemeActivation.perform(from:source,theme:.spiderman,feedback:.init(role:.sidebar),state:{resizeRoute},reaction:resizeBox) {resizeRoute="after-resize"}
            overlay!.updateReaction(at:BeatsThemeSelectionArtwork.contactProgress(for:.spiderman))
            let oldSize=overlay!.frame.size
            overlay!.setFrameSize(oldSize)
            try expect(overlay!.animationRunning && resizeBox.pressDepth==1,"Repeating the same overlay size preserves a live local cue")
            overlay!.setFrameSize(.init(width:oldSize.width+17,height:oldSize.height+23))
            try expect(!overlay!.animationRunning && overlay!.progress==1 && resizeBox.pressDepth==0,
                "An actual mid-story size change clears stale target geometry, clock and row deformation")
            overlay!.setFrameSize(oldSize)
        }
        let cleared=try capture(overlay!,file:"native-cleared-2x.png",folder:out);try expect(cleared.alphaSamples==0,"Clearing leaves no residual native pixels")
        overlay!.render(theme:.superman,rect:.init(x:200,y:180,width:180,height:42),progress:0.4);overlay!.removeFromSuperview()
        try expect(!overlay!.animationRunning && overlay!.progress==1,"Detaching clears both sampled and live state")
        overlay!.configure(enabled:false);overlay=nil
        return ["routes":routes,"galleryCallbacks":galleryCallbacks,"gallerySignals":0,"navigationCallbacks":state.callbacks,"liveReceiptVerified":live,"systemReduceMotion":!live,"rapidSameTargetSignals":1,"quietOptOutAvoidsRouteReads":true,"reaction":reactions,"whipSpikeLifecycle":hinataLifecycle,"wrapper":wrapper]
    }

    private static func hinataLifecycleEvidence(overlay:BeatsThemeActivationView,source:BeatsSelectionButton,window:NSWindow,recorder:ActivationRecorder,live:Bool)throws->[String:Any] {
        var rows:[[String:Any]]=[],callbacks=0,route="initial"
        do {
            let profile=BeatsSportsClickArtwork.hinataProfile
            try expect(BeatsThemeActivationView.duration(for:.spiderman)==0.82
                && BeatsThemeSelectionArtwork.contactProgress(for:.spiderman)==0.30
                && BeatsThemeActivationView.duration(for:.blueLock)==0.86
                && BeatsThemeSelectionArtwork.contactProgress(for:.blueLock)==0.52,
                "Whip cannot alter the accepted Snap or football timing")
            let contact=BeatsThemeSelectionArtwork.contactProgress(for:.haikyuu)
            let recovery=BeatsSidebarReaction.recoveryProgress(theme:.haikyuu,contact:contact)
            try expect(profile.duration.isFinite && profile.duration>0 && contact==profile.contact && recovery>contact && recovery<1,
                "The shared engine derives each Hinata clock/contact/recovery from its actual painter profile")
            let pose=BeatsSidebarReaction.pose(theme:.haikyuu)
            try expect(pose.scale==profile.scale && pose.offset==profile.offset && pose.stiffness==profile.stiffness
                && pose.damping==profile.damping && pose.pitch==profile.pitch && pose.yaw==profile.yaw,
                "The selected Hinata impact uses its painter-owned chrome response")
            try expect(reactionEnvelopeDepths.allSatisfy{1+$0*pose.scale.width>0 && 1+$0*pose.scale.height>0},
                "The Whip impact keeps a positive scale throughout the conservative stress envelope")
            guard live else {return ["style":"Whip spike","liveVerified":false,"scope":"System ReduceMotion disables live input proof"]}
            let box=BeatsActionAnchorBox();box.view=source;var values:[CGFloat]=[]
            let observation=box.$pressDepth.dropFirst().sink{values.append($0)}
            overlay.configure(enabled:true,theme:.haikyuu)
            source.onPress={BeatsThemeActivation.perform(from:source,theme:.haikyuu,feedback:.init(role:.sidebar),state:{route},reaction:box) {callbacks+=1;route="route-\(callbacks)"}}
            let before=callbacks,notes=recorder.rows.count
            source.mouseDown(with:mouse(source,window:window))
            try expect(callbacks==before+1 && recorder.rows.count==notes+1 && overlay.animationRunning,
                "Whip preserves exactly-once navigation and starts one demand clock")
            try expect(recorder.rows.last?.userInfo?["hinataVariant"] == nil,
                "Whip receipts no longer carry a retired choice payload")
            overlay.updateReaction(at:contact-0.0001)
            try expect(box.pressDepth==0,"No Hinata response arrives before its own physical contact")
            overlay.updateReaction(at:contact);overlay.updateReaction(at:contact)
            try expect(values==[1],"Repeated contact samples publish only one local compression")
            overlay.configure(enabled:true,theme:.haikyuu)
            try expect(overlay.animationRunning && box.pressDepth==1,"A same-value view refresh preserves the live animation")
            overlay.updateReaction(at:recovery);overlay.updateReaction(at:0.99)
            try expect(box.pressDepth==0 && values==[1,0],"Whip recovers exactly once")
            let count=overlay.activationCount,quietNotes=recorder.rows.count
            source.onPress={BeatsThemeActivation.perform(from:source,theme:.haikyuu,feedback:.init(role:.sidebar),state:{route},reaction:box) {callbacks+=1}}
            source.keyDown(with:key(window:window,code:36,characters:"\r"))
            try expect(callbacks==before+2 && overlay.activationCount==count && recorder.rows.count==quietNotes,
                "Repeated/unchanged navigation still acts once without restarting a Hinata animation")
            overlay.configure(enabled:true,theme:.naruto)
            try expect(!overlay.animationRunning && overlay.progress==1 && box.pressDepth==0,
                "Changing theme clears the old Whip timer and local deformation")
            overlay.configure(enabled:true,theme:.haikyuu)
            BeatsThemeActivation.perform(from:source,theme:.haikyuu,feedback:.init(role:.sidebar),state:{route},reaction:box) {route=UUID().uuidString}
            RunLoop.main.run(until:Date().addingTimeInterval(BeatsThemeActivationView.duration(for:.haikyuu)+0.10))
            try expect(!overlay.animationRunning && overlay.progress==1 && box.pressDepth==0,
                "Whip's real clock expires and releases its local row")
            try expect(overlay.hitTest(.init(x:source.frame.maxX+5,y:source.frame.midY))==nil,
                "Overflow never intercepts adjacent input")
            rows.append(["style":"Whip spike","liveVerified":true,"duration":profile.duration,"contact":contact,"recovery":recovery,
                "reactionValues":[1,0],"sameChoiceQuiet":true,"themeChangeClears":true,"actualExpiryVerified":true])
            observation.cancel();overlay.clear()
        }
        let snap=BeatsSpiderWebArtwork.profile,pose=BeatsSidebarReaction.pose(theme:.spiderman)
        try expect(snap.duration==0.82 && snap.contact==0.30 && snap.recoveryDelay==0.08
            && pose.scale==CGSize(width:-0.03,height:-0.065) && pose.stiffness==1100 && pose.damping==18,
            "Spiderman retains only the accepted1.34Snap timing and impact")
        if live {
            overlay.configure(enabled:true,theme:.spiderman)
            BeatsThemeActivation.perform(from:source,theme:.spiderman,feedback:.init(role:.sidebar),state:{route}) {route=UUID().uuidString}
            RunLoop.main.run(until:Date().addingTimeInterval(0.92))
            try expect(!overlay.animationRunning && overlay.progress==1,"The retained Snap clock expires after its unchanged0.82second duration")
            try expect(recorder.rows.last?.userInfo?["variant"]==nil && recorder.rows.last?.userInfo?["hinataVariant"]==nil,
                "Spiderman has no retired or unrelated choice notification payload")
        }
        return ["variants":rows,"nativeNavigationCallbacks":callbacks,"liveVerified":live,"snapOnlyDuration":0.82,
            "scope":"Native mouse/Return helper callbacks exercise production receipt/configure/clock/reaction paths with fixture-local visibility/activation overrides. No compositorFPS or spring-trace claim."]
    }

    private static func wrapperActions(window:NSWindow,root:NSView,recorder:ActivationRecorder,out:URL)throws->[String:Any] {
        let state=NavigationState();var calls:[String:Int]=[:]
        let host=NSHostingView(rootView:InteractionActions(state:state) {key in calls[key,default:0]+=1;state.route=key}.transaction{$0.disablesAnimations=true})
        host.frame = .init(x:580,y:20,width:260,height:400);root.addSubview(host);defer{host.removeFromSuperview()};settle(host)
        let anchors=descendants(host).filter{String(describing:type(of:$0)) == "BeatsActionAnchorView"}
        try expect(anchors.count==4,"Only four opt-in controls mount anchors; quiet default adds none")
        try JSONSerialization.data(withJSONObject:accessibleTree(host),options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("action-wrapper-accessibility.json"))
        var rows:[[String:Any]]=[],unverified:[String]=[]
        for (label,key,expectedSignals) in [("Sidebar","sidebar",1),("Footer","footer",1),("Quiet","quiet",0),("Original","original",0),("Disabled","disabled",0)] {
            guard let node=findAccessibleButton(host,label:label) else {unverified.append(label);rows.append(["label":label,"activationVerified":false,"reason":"Offscreen prohibited SwiftUI AX tree omits Button; installed Cua verification required."]);continue}
            let before=calls[key,default:0],notes=recorder.rows.count;_=node.accessibilityPerformPress();settle(host)
            try expect(calls[key,default:0]==before+(key=="disabled" ? 0:1),"Actual wrapper \(label) callback is exactly once")
            try expect(recorder.rows.count==notes+expectedSignals,"Actual wrapper \(label) uses navigation-only feedback")
            rows.append(["label":label,"activationVerified":true,"callbackDelta":calls[key,default:0]-before,"signalDelta":recorder.rows.count-notes])
        }
        let raster=try capture(host,file:"action-wrappers-2x.png",folder:out)
        try expect(anchors.allSatisfy{$0.identifier?.rawValue == "beats-action-anchor"},
            "Actual opt-in controls retain inert native anchors while quiet controls add none")
        return ["actions":rows,"unverifiedActivations":unverified,"allActivationsVerified":unverified.isEmpty,"anchorCount":anchors.count,"raster":raster.report,
            "inertOptInAnchorsVerified":true]
    }

    static let illustratedThemes:[MacBeatsAppTheme] = [.constellation,.visual,.spiderman,.superman,.blueLock,.haikyuu,.naruto,.fullmetalAlchemist]
    static func hinataPreferenceEvidence()throws->[String:Any] {
        let suite="MacBeats.RetiredHinataFixture.\(UUID().uuidString)",defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        let settings=AppSettings(defaults:defaults);var notifications=0;settings.changed={notifications+=1}
        var rows:[[String:Any]]=[],hashes=Set<String>()
        for old in ["reference","whip","hangTime","power","cinematic","unknown"] {
            defaults.set(old,forKey:"macBeatsHinataSpikeVariant")
            let profile=BeatsSportsClickArtwork.hinataProfile
            try expect(profile.duration==1.05 && profile.contact==0.46 && notifications==0,
                "A retired stored choice cannot change Whip timing or trigger a refresh")
            let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:172,pixelsHigh:96,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            let c=NSGraphicsContext(bitmapImageRep:b)!.cgContext;c.clear(.init(x:0,y:0,width:172,height:96));c.translateBy(x:0,y:96);c.scaleBy(x:2,y:-2)
            BeatsSportsClickArtwork.draw(context:c,theme:.haikyuu,size:.init(width:86,height:48),progress:0.46,revision:5)
            let hash=SHA256.hash(data:b.representation(using:.png,properties:[:])!).map{String(format:"%02x",$0)}.joined();hashes.insert(hash)
            rows.append(["retiredValue":old,"pixelSHA256":hash])
        }
        try expect(hashes.count==1,"Every retired value produces identical native Whip pixels")
        return ["soleStyle":"Whip spike","legacyValues":rows,"nativeRasterHashes":hashes.count,"notifications":notifications,"productionPreferencesChanged":false]
    }
    static func sourceInventory()throws->[String:Any] {
        let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Sources/VerciClone")
        let window=try String(contentsOf:base.appendingPathComponent("MacBeatsWindow.swift"),encoding:.utf8)
        let engine=try String(contentsOf:base.appendingPathComponent("MacBeatsThemeArtworkInteraction.swift"),encoding:.utf8)
        let sites=window.components(separatedBy:"\n").enumerated().filter{$0.element.contains(".beatsNavigationFeedback(")}
        try expect(sites.count==3,"Exactly three production declarations opt in: six sidebar rows, App theme and Setup")
        try expect(sites.filter{$0.element.contains(".sidebar,")}.count==2 && sites.filter{$0.element.contains(".sidebarFooter,")}.count==1,
            "All production feedback declarations are the two sidebar roles")
        for declaration in ["sidebarGroup(\"LISTEN\", pages: [.listen, .styles])","sidebarGroup(\"CUSTOMIZE\", pages: [.desktop, .lock, .lighting])","sidebarGroup(\"APP\", pages: [.settings])"] {
            try expect(window.contains(declaration),"The production sidebar inventory retains its six real destinations")
        }
        try expect(window.components(separatedBy:"BeatsSidebarTitle(").count-1==4,
            "The six-route builder, Setup and two footer texts retain natural accessible titles")
        try expect(!engine.contains("TextRenderer") && !engine.contains("BeatsWebGlyph") && !engine.contains("titleAnchor") && !engine.contains("BeatsWebAttachment"),
            "Retired letter deformation and ink-anchor machinery is absent")
        try expect(!engine.contains("spiderEffect") && !engine.contains("MacBeatsSpiderSidebarEffect") && !engine.contains("BeatsSpiderWebVariant") && !engine.contains("beatsSpiderWebVariant"),
            "The retired Spider-character/Web-shot selector and its notification API stay removed")
        for name in ["AppSettings.swift","MacBeatsAppTheme.swift","MacBeatsWindow.swift","MacBeatsThemeArtworkHinata.swift","MacBeatsThemeArtworkSportsClicks.swift","MacBeatsThemeArtworkInteraction.swift"] {
            let text=try String(contentsOf:base.appendingPathComponent(name),encoding:.utf8)
            try expect(!text.contains("BeatsHinataSpikeVariant") && !text.contains("beatsHinataSpikeVariant") && !text.contains("hinataVariant:"),
                "The retired Hinata selector type, environment and dispatch parameters stay absent: \(name)")
        }
        for name in ["MacBeatsAppTheme.swift","MacBeatsSettingsInspector.swift"] {
            let text=try String(contentsOf:base.appendingPathComponent(name),encoding:.utf8)
            try expect(!text.contains("BeatsThemeActivation."),"Native galleries and settings toggles stay silent: \(name)")
        }
        let advance=engine.components(separatedBy:"private func advance()").last!.components(separatedBy:"/// Native fixtures").first!
        try expect(!advance.contains("revision") && !advance.contains("objectWillChange") && !advance.contains("model.") && !advance.contains("Task"),
            "The presentation clock does not publish model/root revisions or create tasks per frame")
        return ["optInDeclarations":sites.map{["line":$0.offset+1,"source":String($0.element)]},"sidebarButtons":8,
            "outsideSidebarOptIns":0,"sourceClockHasNoRootPublication":true,"rootPerFrameRuntimeVerified":false]
    }
    static func reactionEvidence(overlay:BeatsThemeActivationView,source:NSView,window:NSWindow,live:Bool)throws->[String:Any] {
        var rows:[[String:Any]]=[],signatures=Set<String>()
        let cases=illustratedThemes
        for theme in cases {
            let pose=BeatsSidebarReaction.pose(theme:theme)
            try expect([pose.offset.width,pose.offset.height,pose.scale.width,pose.scale.height,pose.anchor.x,pose.anchor.y].allSatisfy{$0.isFinite}
                && pose.rotation.isFinite && pose.pitch.isFinite && pose.yaw.isFinite && pose.stiffness>0 && pose.damping>0,
                "Every reaction profile remains finite with a positive spring")
            try expect(reactionEnvelopeDepths.allSatisfy{1+$0*pose.scale.width>0 && 1+$0*pose.scale.height>0},"Stress depth cannot flip actual content")
            signatures.insert("\(pose.scale)-\(pose.offset)-\(pose.rotation)-\(pose.pitch)-\(pose.yaw)-\(pose.stiffness)-\(pose.damping)")
            let contact=BeatsThemeSelectionArtwork.contactProgress(for:theme)
            let recovery=BeatsSidebarReaction.recoveryProgress(theme:theme,contact:contact)
            try expect(contact>0 && recovery>contact && recovery<1,"Each effect has a distinct bounded recovery phase")
            guard live else {continue}
            let box=BeatsActionAnchorBox();box.view=source;var route="before",values:[CGFloat]=[]
            let observation=box.$pressDepth.dropFirst().sink{values.append($0)}
            overlay.configure(enabled:true,theme:theme)
            BeatsThemeActivation.perform(from:source,theme:theme,feedback:.init(role:.sidebar),state:{route},reaction:box){route="after"}
            try expect(overlay.animationRunning && box.pressDepth==0,"The changed-route notification starts one live clock")
            overlay.updateReaction(at:contact-0.001)
            try expect(box.pressDepth==0 && !overlay.contactDelivered,"Anticipation does not press the button early")
            overlay.updateReaction(at:contact);overlay.updateReaction(at:contact)
            try expect(box.pressDepth==1 && overlay.contactDelivered && !overlay.recoveryDelivered,"Actual contact presses only its own box")
            overlay.updateReaction(at:recovery);overlay.updateReaction(at:0.99)
            try expect(box.pressDepth==0 && overlay.recoveryDelivered && values==[1,0],"Repeated frames publish exactly contact and recovery")
            overlay.clear();overlay.clear()
            try expect(values==[1,0] && !overlay.animationRunning,"Clear is idempotent after recovery")
            rows.append(["theme":theme.rawValue,"contactProgress":contact,"recoveryProgress":recovery,
                "reactionValues":values.map(Double.init),"duration":BeatsThemeActivationView.duration(for:theme),
                "translation":[pose.offset.width,pose.offset.height],"scaleDelta":[pose.scale.width,pose.scale.height],
                "pitchDegrees":pose.pitch,"yawDegrees":pose.yaw])
            observation.cancel()
        }
        try expect(signatures.count==8,"The restored web and seven other themes have distinct row responses")
        if live {
            let old=BeatsActionAnchorBox(),next=BeatsActionAnchorBox();old.view=source;next.view=source;var route="first"
            overlay.configure(enabled:true,theme:.spiderman)
            BeatsThemeActivation.perform(from:source,theme:.spiderman,feedback:.init(role:.sidebar),state:{route},reaction:old){route="second"}
            overlay.updateReaction(at:BeatsThemeSelectionArtwork.contactProgress(for:.spiderman))
            try expect(old.pressDepth==1,"Replacement reaches the old row contact")
            BeatsThemeActivation.perform(from:source,theme:.blueLock,feedback:.init(role:.sidebar),state:{route},reaction:next){route="third"}
            try expect(old.pressDepth==0 && next.pressDepth==0 && overlay.animationRunning,"Replacing a cue releases the previous row")
            overlay.updateReaction(at:BeatsThemeSelectionArtwork.contactProgress(for:.blueLock))
            overlay.configure(enabled:true,theme:.naruto)
            try expect(next.pressDepth==0 && !overlay.animationRunning,"Theme change clears clock and deformation")
            overlay.configure(enabled:true,theme:.spiderman)
            BeatsThemeActivation.perform(from:source,theme:.spiderman,feedback:.init(role:.sidebar),state:{route},reaction:next){route=UUID().uuidString}
            RunLoop.main.run(until:Date().addingTimeInterval(BeatsThemeActivationView.duration(for:.spiderman)+0.10))
            try expect(!overlay.animationRunning && overlay.progress==1 && next.pressDepth==0,"The restored web's real demand clock expires and releases its impact")
            BeatsThemeActivation.perform(from:source,theme:.naruto,feedback:.init(role:.sidebar),state:{route},reaction:next){route="last"}
            overlay.updateReaction(at:BeatsThemeSelectionArtwork.contactProgress(for:.naruto));overlay.configure(enabled:false)
            try expect(next.pressDepth==0 && !overlay.animationRunning,"Disabling motion releases a pressed row")
            overlay.configure(enabled:true)
        }
        return ["liveReactionVerified":live,"themes":rows,"distinctPoses":signatures.count,"replacementThemeAndDisableClearVerified":live,
            "scope":"Actual native notification receipt, Published input pairs and real bounded expiry for the restored web. No root/model per-frame state or compositor FPS claim."]
    }
    static func physicalReaction(_ theme:MacBeatsAppTheme)->String {
        switch theme {
        case .spiderman:"Straight-cast arrival catches the button and releases into a spring rebound"
        case .superman:"Continuous upward/rightward flyby wake lifts and twists the row"
        case .blueLock:"Direct rising kick transfers upward/rightward force"
        case .haikyuu:"Reference-led spike launches the ball away and recoils the row"
        case .naruto:"Kunai contact nudges the row left and downward"
        case .fullmetalAlchemist:"Radial charge compresses the row in place"
        case .constellation:"Falling starlight gives a small downward contact"
        case .visual:"Needle and platter contact gives a small torsional recoil"
        default:"No custom row reaction"
        }
    }
    static let reactionEnvelopeDepths:[CGFloat] = [-1,0,1,1.75]
    static func flatReactionBounds(_ rect:CGRect,target:CGRect,theme:MacBeatsAppTheme,depth:CGFloat)->CGRect {
        let pose=BeatsSidebarReaction.pose(theme:theme),anchor=CGPoint(x:target.minX+target.width*pose.anchor.x,y:target.minY+target.height*pose.anchor.y)
        let angle=depth*CGFloat(pose.rotation)*CGFloat.pi/180
        let points=[CGPoint(x:rect.minX,y:rect.minY),.init(x:rect.maxX,y:rect.minY),.init(x:rect.maxX,y:rect.maxY),.init(x:rect.minX,y:rect.maxY)].map {point in
            let x=(point.x-anchor.x)*(1+depth*pose.scale.width)+depth*pose.offset.width
            let y=(point.y-anchor.y)*(1+depth*pose.scale.height)+depth*pose.offset.height
            return CGPoint(x:anchor.x+x*cos(angle)-y*sin(angle),y:anchor.y+x*sin(angle)+y*cos(angle))
        }
        let xs=points.map(\.x),ys=points.map(\.y)
        return CGRect(x:xs.min()!,y:ys.min()!,width:xs.max()!-xs.min()!,height:ys.max()!-ys.min()!)
    }

    static func calibrate(out:URL)throws->[String:Any] {
        let view=PixelCalibration(frame:.init(x:0,y:0,width:360,height:230)),raster=try capture(view,file:"pixel-calibration-2x.png",folder:out)
        let b=raster.bitmap,p=b.bitmapData!,a=b.bitmapFormat.contains(.alphaFirst) ? 0:3
        var sum=0.0,count=0
        for y in 0..<b.pixelsHigh {for x in 0..<b.pixelsWide where p[y*b.bytesPerRow+x*4+a]>0 {sum+=Double(y)+0.5;count+=1}}
        try expect(count>0,"Native pixel calibration paints a real marker")
        let mean=sum/Double(count)/2;rowsInverted=mean>115
        try expect(abs(mean-(rowsInverted ? 218:12))<1,"Native cacheDisplay coordinate calibration must resolve the known 4pt marker")
        return ["markerCenterInViewY":12,"meanRawBitmapYPoints":mean,"bitmapRowsInvertedAgainstView":rowsInverted]
    }
    struct MeasuredControl {
        let index:Int, role:BeatsNavigationRole, target:CGRect
        let protected:[(name:String,rect:CGRect)]
        var report:[String:Any] {["index":index,"role":role.rawValue,"target":NSStringFromRect(target),
            "protected":protected.map{["name":$0.name,"rect":NSStringFromRect($0.rect)]}]}
    }
    static func measuredControls(host:NSView,root:NSView)throws->[MeasuredControl] {
        let markers=descendants(host).filter{$0 is InteractionBoundsView}
        var rows:[MeasuredControl]=[]
        for index in 0..<8 {
            let targets=markers.filter{$0.identifier?.rawValue=="target-\(index)"}
            try expect(targets.count==1,"One actual native marker measures sidebar control \(index)")
            let target=targets[0].convert(targets[0].bounds,to:root)
            let protected=markers.filter{$0.identifier?.rawValue.hasPrefix("protected-\(index)-")==true}.map{
                (name:$0.identifier!.rawValue,rect:$0.convert($0.bounds,to:root))
            }
            try expect(protected.count==(index<6 ? 3:index==6 ? 4:2) && protected.allSatisfy{!$0.rect.isEmpty},
                "Control \(index) exposes actual label, icon and dot/chevron bounds")
            try expect(target.width>=150 && target.height>=30,"Every sidebar control has real useful artwork bounds")
            rows.append(.init(index:index,role:index==6 ? .sidebarFooter:.sidebar,target:target,protected:protected))
        }
        return rows
    }
    private static func clipReference(theme:MacBeatsAppTheme,control:MeasuredControl,size:CGSize,folder:URL)throws->InteractionRaster {
        let path=BeatsThemeSelectionArtwork.artworkClipPath(target:control.target,role:control.role,theme:theme)
        let view=ArtworkClipMask(frame:.init(origin:.zero,size:size),path:path)
        let raster=try capture(view,file:"legal-artwork-clip-\(control.index)-2x.png",folder:folder)
        try expect(raster.alphaSamples>0,"\(theme) control \(control.index) exposes a real legal artwork clip")
        return raster
    }
    private static func projectionEvidence(theme:MacBeatsAppTheme,controls:[MeasuredControl],root:NSView,folder:URL,clipMasks:[Int:InteractionRaster])throws->[String:Any] {
        let originalBounds=controls.flatMap{$0.protected.map{$0.rect}}
        let pose=BeatsSidebarReaction.pose(theme:theme)
        if pose.pitch != 0 || pose.yaw != 0 {
            return ["native3DClearanceVerified":false,"phaseAppropriate2DStressCheckedInArtworkMatrix":true,
                "status":"unavailable_cacheDisplay_3D_sampling_limit",
                "diagnostic":"/Users/kanhgupt/Documents/Personal/Mac Beats Archives/2026-11-07-direct-impact-1.29/validation/projection-diagnostic/diagnostic.json",
                "scope":"A preserved minimal eight-row control and full sidebar both collapse to the origin in offscreen cacheDisplay at nonzero perspective depth, while depth0 is correct. Those images cannot establish actual projected content clearance. Only measured static bounds and independently calculated 2D recoil are verified here; no camera-distance assumption is made. Onscreen compositor validation is separate."]
        }
        var rows:[[String:Any]]=[],hashes=Set<String>()
        for (index,depth) in reactionEnvelopeDepths.enumerated() {
            let host=NSHostingView(rootView:SidebarControlProof(theme:theme,depth:depth,protectionMask:true)
                .transaction{$0.disablesAnimations=true})
            host.frame=root.bounds;root.addSubview(host);settle(host)
            let raster=try capture(host,file:"native-protected-projection-\(index)-2x.png",folder:folder)
            host.removeFromSuperview();hashes.insert(raster.hash)
            try expect(raster.alphaSamples>100 && raster.alphaSamples<raster.bitmap.pixelsWide*raster.bitmap.pixelsHigh/3,
                "\(theme) native projection mask contains only actual label/icon/indicator rectangles")
            let bitmap=raster.bitmap,p=bitmap.bitmapData!,a=bitmap.bitmapFormat.contains(.alphaFirst) ? 0:3
            var collisions=0,unexpected=0,covered=Set<Int>()
            for y in 0..<bitmap.pixelsHigh {for x in 0..<bitmap.pixelsWide where p[y*bitmap.bytesPerRow+x*4+a]>0 {
                let cell=pixelCell(x:x,y:y,bitmap:bitmap)
                if clipMasks.values.contains(where:{maskHasCoverage($0.bitmap,x:x,y:y)}) {collisions+=1}
                if depth==0 {
                    var found=false
                    for (i,bounds) in originalBounds.enumerated() where !bounds.intersection(cell).isEmpty {covered.insert(i);found=true}
                    if !found {unexpected+=1}
                }
            }}
            try expect(collisions==0,"\(theme) actual native 3D transform at depth \(depth) keeps protected content outside every artwork cue")
            if depth==0 {
                try expect(unexpected==0 && covered.count==originalBounds.count,
                    "\(theme) zero-depth rendered protection mask calibrates against all measured native rectangles")
            }
            rows.append(["depth":Double(depth),"raster":raster.report,"cueIntersectionPixels":collisions,
                "zeroDepthUnexpectedPixels":unexpected,"zeroDepthCoveredRectangles":covered.count])
        }
        try expect(hashes.count>=3,"\(theme) actual shared reaction modifier produces distinct native sampled projections")
        return ["samples":rows,"uniqueNativeProjections":hashes.count,"native3DClearanceVerified":false,
            "flat2DAffineClearanceVerified":true,"nativeFlatMaskClearanceVerified":true,
            "scope":"This theme has zero pitch/yaw. Native rendering uses the actual production modifier for its flat transforms at injected depths with animations disabled. White masks fill measured protected content bounds; all rows are swept together. This establishes flat native clearance, not 3D projection or a compositor spring trace."]
    }
    static func stressedContent(_ control:MeasuredControl,theme:MacBeatsAppTheme,depth:CGFloat,padding:CGFloat=0.25)->[CGRect] {
        control.protected.map {flatReactionBounds($0.rect,target:control.target,theme:theme,depth:depth).insetBy(dx:-padding,dy:-padding)}
    }
    static func contactCrop(_ bitmap:NSBitmapImageRep,region:CGRect,folder:URL)throws->[String:Any] {
        let x0=floor(region.minX*2),x1=ceil(region.maxX*2)
        let y0=floor((rowsInverted ? bitmap.size.height-region.maxY:region.minY)*2)
        let y1=ceil((rowsInverted ? bitmap.size.height-region.minY:region.maxY)*2)
        let crop=bitmap.cgImage!.cropping(to:CGRect(x:x0,y:y0,width:x1-x0,height:y1-y0))!
        let native=NSBitmapImageRep(cgImage:crop)
        try native.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("actual-row-contact-2x.png"))
        let c=CGContext(data:nil,width:crop.width*3,height:crop.height*3,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .none;c.draw(crop,in:CGRect(x:0,y:0,width:CGFloat(crop.width*3),height:CGFloat(crop.height*3)))
        let enlarged=NSBitmapImageRep(cgImage:c.makeImage()!)
        try enlarged.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("actual-row-contact-enlarged-6x.png"))
        return ["native2x":"actual-row-contact-2x.png","enlarged6x":"actual-row-contact-enlarged-6x.png",
            "scope":"Exact crop from the native 2x sampled row and a nearest-neighbor 3x enlargement of that crop; the 6x file is not an independent display-resolution measurement."]
    }
    static func materialStatistics(_ bitmap:NSBitmapImageRep)->[String:Any] {
        let p=bitmap.bitmapData!,a=bitmap.bitmapFormat.contains(.alphaFirst) ? 0:3
        var colors=Set<Int>(),count=0,lo=Double.infinity,hi=0.0
        for y in 0..<bitmap.pixelsHigh {for x in 0..<bitmap.pixelsWide where p[y*bitmap.bytesPerRow+x*4+a]>=128 {
            guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB) else {continue}
            let r=Double(c.redComponent),g=Double(c.greenComponent),b=Double(c.blueComponent)
            colors.insert(min(31,Int(r*31))*1024+min(31,Int(g*31))*32+min(31,Int(b*31)))
            let brightness=0.2126*r+0.7152*g+0.0722*b;lo=min(lo,brightness);hi=max(hi,brightness);count+=1
        }}
        return ["highCoveragePixelCount":count,"quantizedRGBBins":colors.count,"weightedSRGBBrightnessRange":[count==0 ? 0:lo,hi],
            "scope":"Observed color/brightness variation in alpha>=128 artwork pixels, retained for material review; color counts alone do not establish perceived 3D depth."]
    }
    static func leafContactPoint(theme:MacBeatsAppTheme,size:CGSize)->CGPoint? {
        if theme == .spiderman {return BeatsSpiderWebArtwork.contactPoint(size:size)}
        if [.superman,.naruto].contains(theme) {return BeatsHeroClickArtwork.impactPoint(for:theme,size:size)}
        if theme == .blueLock {return BeatsSportsClickArtwork.contactPoint(size:size)}
        return nil
    }
    static func leafGeometryEvidence(theme:MacBeatsAppTheme,control:MeasuredControl)throws->[String:Any] {
        let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:theme),size=zone.size
        guard let hit=leafContactPoint(theme:theme,size:size) else {return ["scope":"No changed physical leaf for this theme"]}
        let phase=BeatsThemeSelectionArtwork.contactProgress(for:theme)
        let global=CGPoint(x:zone.minX+hit.x,y:zone.minY+hit.y)
        try expect(CGRect(origin:.zero,size:size).contains(hit) && control.target.contains(global),
            "\(theme) public painter contact maps onto the actual pressed button's measured surface")
        let pose=BeatsSidebarReaction.pose(theme:theme)
        var rows:[[String:Any]]=[]
        for revision in 1...5 {
            if [.superman,.naruto].contains(theme) {
                let contact=BeatsHeroClickArtwork.impactProgress(for:theme)
                try expect(abs(contact-phase)<0.000001,"\(theme) engine reaction and actual hero painter share the same contact phase")
                let before=BeatsHeroClickArtwork.gestureSample(for:theme,progress:contact-0.08,revision:revision,size:size)
                let at=BeatsHeroClickArtwork.gestureSample(for:theme,progress:contact,revision:revision,size:size)
                let after=BeatsHeroClickArtwork.gestureSample(for:theme,progress:contact+0.04,revision:revision,size:size)
                let direction=BeatsHeroClickArtwork.impulseDirection(for:theme)
                try expect(abs(hypot(direction.dx,direction.dy)-1)<0.02 && direction.dx*pose.offset.width+direction.dy*pose.offset.height>0,
                    "\(theme) actual button recoil agrees with the painter's physical impulse")
                for sample in [before,at,after] {
                    try expect(sample.position.x.isFinite && sample.position.y.isFinite && sample.scale.isFinite && sample.scale>0
                        && sample.rotation.isFinite && sample.foreshortening.isFinite && sample.foreshortening>0,
                        "\(theme) actual drawn trajectory/material sample is finite and has positive scale")
                }
                if theme == .superman {
                    let entry=BeatsHeroClickArtwork.gestureSample(for:theme,progress:0.12,revision:revision,size:size)
                    let exit=BeatsHeroClickArtwork.gestureSample(for:theme,progress:0.88,revision:revision,size:size)
                    try expect(before.position.x<at.position.x && at.position.x<after.position.x && entry.position.x<exit.position.x,
                        "Superman continues through the wake phase instead of stopping to press a substitute target")
                    if revision>=2 {try expect(exit.position.y<entry.position.y,"Banked flight exits above its entry; local banking may briefly dip")}
                } else {
                    try expect(hypot(at.position.x-hit.x,at.position.y-hit.y)<0.01
                        && hypot(before.position.x-hit.x,before.position.y-hit.y)>0.2,
                        "\(theme) the actual silk head or blade tip reaches the button only at contact")
                    if theme == .naruto {
                        try expect(hypot(after.position.x-hit.x,after.position.y-hit.y)<0.01,"Embedded kunai tip remains planted while its handle settles")
                        if revision>=2 {try expect(before.scale<at.scale && before.foreshortening<at.foreshortening,
                            "Kunai approaches through visible scale and foreshortening rather than a flat stationary mark")}
                        if revision>=4 {try expect(abs(after.rotation-at.rotation)>0.001,"Kunai handle retains post-contact wobble around the planted tip")}
                    }

                }
                rows.append(["revision":revision,"phase":contact,"pointMeaning":theme == .superman ? "Continuous body center; wake point is separate":"Actual silk head or blade tip",
                    "before":NSStringFromPoint(before.position),"at":NSStringFromPoint(at.position),"after":NSStringFromPoint(after.position),
                    "scales":[before.scale,at.scale,after.scale],"foreshortening":[before.foreshortening,at.foreshortening,after.foreshortening]])
            } else {
                let contact=BeatsSportsClickArtwork.contactPhase(theme:theme,revision:revision)
                guard let before=BeatsSportsClickArtwork.contactSample(theme:theme,size:size,progress:contact-0.08,revision:revision),
                      let at=BeatsSportsClickArtwork.contactSample(theme:theme,size:size,progress:contact,revision:revision),
                      let after=BeatsSportsClickArtwork.contactSample(theme:theme,size:size,progress:contact+0.08,revision:revision) else {
                    throw failure("Sports painter must expose its actual contact samples")
                }
                try expect(abs(contact-phase)<0.000001 && abs(at.phase-phase)<0.000001,"\(theme) reaction phase is the actual sports contact phase")
                try expect(abs(hypot(at.direction.dx,at.direction.dy)-1)<0.0001
                    && at.direction.dx*pose.offset.width+at.direction.dy*pose.offset.height>0,
                    "\(theme) actual button recoil aligns with incoming football force")
                for sample in [before,at,after] {
                    try expect(sample.actorPoint.x.isFinite && sample.actorPoint.y.isFinite && sample.compression.isFinite
                        && sample.compression>=0 && sample.compression<=1.0001,"\(theme) actual contact/material geometry remains finite and bounded")
                }
                try expect(hypot(at.actorPoint.x-hit.x,at.actorPoint.y-hit.y)<0.05
                    && hypot(before.actorPoint.x-hit.x,before.actorPoint.y-hit.y)>0.2,
                    "\(theme) the actual leading football edge reaches the real row surface")
                let release=(after.actorPoint.x-hit.x)*at.direction.dx+(after.actorPoint.y-hit.y)*at.direction.dy
                try expect(release < -0.05,"Football separates opposite its incoming direction after direct chrome impact")
                try expect(at.compression>before.compression+0.5 && at.compression>after.compression+0.5,
                    "Football material compresses at contact and recovers afterward")
                guard let near=BeatsSportsClickArtwork.contactSample(theme:theme,size:size,progress:0.415,revision:revision) else {
                    throw failure("Sports painter must expose its actual near-camera material sample")
                }
                let incoming=at.incomingVector,length=sqrt(incoming.x*incoming.x+incoming.y*incoming.y+incoming.z*incoming.z)
                try expect(incoming.x.isFinite && incoming.y.isFinite && incoming.z.isFinite && abs(length-1)<0.0001,
                    "Sports actual incoming XYZ trajectory is finite and normalized")
                try expect([near,before,at,after].allSatisfy{$0.depthZ.isFinite && $0.perspectiveScale.isFinite && $0.perspectiveScale>0},
                    "Sports material depth and perspective remain finite and visible")
                try expect([near,before,at,after].allSatisfy{$0.depthZ==0} && abs(near.perspectiveScale-at.perspectiveScale)>0.01,
                    "Football retains its accepted lateral kick with changing ball perspective")
                rows.append(["revision":revision,"phase":contact,"pointMeaning":"Actual leading football edge",
                    "before":NSStringFromPoint(before.actorPoint),"at":NSStringFromPoint(at.actorPoint),"after":NSStringFromPoint(after.actorPoint),
                    "compression":[before.compression,at.compression,after.compression],
                    "depthZ":[near.depthZ,before.depthZ,at.depthZ,after.depthZ],
                    "perspectiveScale":[near.perspectiveScale,before.perspectiveScale,at.perspectiveScale,after.perspectiveScale],
                    "incomingXYZ":[incoming.x,incoming.y,incoming.z]])
            }
        }
        return ["buttonContact":NSStringFromPoint(global),"localPainterContact":NSStringFromPoint(hit),"versions":rows,
            "scope":"Public samples are consumed by actual production painters; assertions check approach/contact/recovery semantics and alignment with real button recoil, not a duplicated path equation. Superman's wake point is separate from its moving body center."]
    }
    static func contactCoverage(_ bitmap:NSBitmapImageRep,point:CGPoint,radius:CGFloat=2)->Int {
        let p=bitmap.bitmapData!,a=bitmap.bitmapFormat.contains(.alphaFirst) ? 0:3
        var count=0
        for y in 0..<bitmap.pixelsHigh {for x in 0..<bitmap.pixelsWide where p[y*bitmap.bytesPerRow+x*4+a]>0 {
            let cell=pixelCell(x:x,y:y,bitmap:bitmap),center=CGPoint(x:cell.midX,y:cell.midY)
            if hypot(center.x-point.x,center.y-point.y)<=radius {count+=1}
        }}
        return count
    }
    static func inkBounds(_ cells:[InkCell])->CGRect {
        cells.reduce(CGRect.null){$0.union($1.rect)}
    }
    static func webAnnularCoverage(_ cells:[InkCell],center:CGPoint,target:CGRect)->Int {
        cells.filter {cell in
            let d=hypot(cell.rect.midX-center.x,cell.rect.midY-center.y)
            return d>=4 && d<=12 && !target.intersection(cell.rect).isEmpty
        }.count
    }
    static func snapEvidence(out:URL)throws->[String:Any] {
        let size=CGSize(width:360,height:520),view=BeatsThemeActivationView(frame:.init(origin:.zero,size:size))
        view.configure(enabled:true);defer{view.configure(enabled:false)}
        let window=NSWindow(contentRect:.init(x:-14000,y:-14000,width:size.width,height:size.height),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;let root=InteractionRoot(frame:view.bounds);window.contentView=root
        defer {view.removeFromSuperview();window.contentView=nil;window.close()}
        let host=NSHostingView(rootView:SidebarControlProof(theme:.spiderman));host.frame=root.bounds
        root.addSubview(host);root.addSubview(view);settle(host)
        let controls=try measuredControls(host:host,root:root),protected=controls.flatMap{$0.protected.map{$0.rect}}
        let folder=out.appendingPathComponent("spiderman-snap");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try write(["controls":controls.map{$0.report}],to:folder.appendingPathComponent("measured-control-bounds.json"))
        var masks:[Int:InteractionRaster]=[:]
        for control in controls {
            let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:.spiderman)
            try expect(root.bounds.contains(zone) && zone.maxX<=control.target.maxX+8.001 && zone.minY>=control.target.minY-3.001 && zone.maxY<=control.target.maxY+3.001,
                "Snap retains its controlled right8pt/vertical3pt artwork boundary")
            let clip=BeatsThemeSelectionArtwork.artworkClipPath(target:control.target,role:control.role,theme:.spiderman)
            for point in [CGPoint(x:zone.minX+0.5,y:zone.minY+0.5),.init(x:zone.maxX-0.5,y:zone.minY+0.5),.init(x:zone.minX+0.5,y:zone.maxY-0.5),.init(x:zone.maxX-0.5,y:zone.maxY-0.5)] {
                try expect(clip.contains(point),"The legal overflow rectangle retains all four corners")
            }
            let mask=try capture(ArtworkClipMask(frame:view.bounds,path:clip),file:"legal-clip-\(control.index)-2x.png",folder:folder)
            try expect(maskIntersections(mask.bitmap,rectangles:protected)==0,"Snap's real clip protects all8native titles/icons/dots/chevrons")
            masks[control.index]=mask
        }
        let projection=try projectionEvidence(theme:.spiderman,controls:controls,root:root,folder:folder,clipMasks:masks)
        // Immutable actual native2x overlay hashes from the accepted1.34Snap,
        // before this cleanup. This proves appearance independently of new helpers.
        let accepted134:[Int:[String]] = [
            0:["266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1", "132a4c0f6e727e57aeef4f5544d843ff5854ac594242474c01bd3767a374df9c", "474fcb70514a6da57aa53e0487d425480e5a40ca0aa5941de0062fe859b954aa", "57d51762392b85b28a2e902d6a9e2f5d33fd2d3e30e9bd05bbc015a3ea819fcf", "50cc58bfc43c4078703e887dc7977d3401684d2ad4fe8d93375241645dae00c4", "dfa8b7a231182794f7541185ce986ece1ed8bb95e865a78b1364a3ec04403f28", "3b24e6444a75e53c26f738b94515d4c71fcc5cfd8cdd6d4ae418f6a6ba3fdc64", "bbdb5c2703618bc19808b66a045850cd21b921777aff128ff2981b133dbd1a78", "c8a61b5cdadd91f421fb5d67e32e769e41cf1ec2b30e069932973a7c9e0e74b8", "0aec87ebbd4c8739399445248c1fb235d2f55ef410e0c985a3c4cc21dab93909", "9c43aa4fab7e1455e018b9e30dc07dbdf04d6326ee43d5694f093473763c6284", "8d3226fb577ed5633364c68ee591dbf50979629771176b518c1597579e107889", "266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1"],
            6:["266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1", "582351eac8cb5ad4e92bb25aa2bd8cb9875e23f6d49a48ae88ad2ef77f8c080c", "d7aebcff49b86731a423ac77f5f9bc40c463fcb76d37abb4f7945af2ca83746a", "0fcda43278efb54f5899204ff9dc9253fcb3939325878ce487952444211504f4", "0fcda43278efb54f5899204ff9dc9253fcb3939325878ce487952444211504f4", "c819b8d1a02b165e6252708021f6ab498856e8bf67f05ba483f2cd23872515f9", "0310f1a152c34dcfdff0b3dab688daa432aa9e76444d514272141a2ce55342fd", "b3d8c231e7b6acf756055cd0d80bab988d915693153c1a2a337bb7d8b162ddec", "bad7573a26ceb7d3c0e7a806154a68678cf8039dc3e89abf514c95670e111bac", "76c5836e1cc3568b7eda777f086c22660c64d8d46477ec1c1f8d3b5e281feac4", "e1cbd732fde479a41184ba56d874dabfd47aec5b8e58f1085fb742d5e4fddf6a", "50611ecee3d6e1a0e91fe360df8a8934021f24ebc861f60915ce500bdfa2cad9", "266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1"],
            7:["266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1", "459e16f0bd7a630540fc1e72dda666db5cf327b192b274ed1b7b60815f25f884", "b3823e73526ef2fedf1c47b288a37b5436c5fa55e9948d43a3ad0323179d0f4b", "ae4ad5978c5180e5a8d255e424b3d272c630bed4f9bb72b0fe7174dc35c5d0cb", "eb7d43dca74eba0855f76f3c988a2ee07a01b5fa98028cf8f3fa0c039f126f69", "bfdc1d4db7ce66fb67acece4c45ab124d7b62dfd3e6eca4760b73b0723798444", "12971798ee7c4e1a1c8d09d795d943248f1f9cc0f681ec126797fca9ddcbab87", "143ba8ecc3dcf1483bb6c069f72bf09a567d701a23cfb845912731fe065046bb", "c0b6e1fb08d1261fc91fd512fc0fe5fedf8ae26258cffe18c2846ab0a31e7482", "64937bcc09a5d9820831eba1a68a28467ec3b4abca7b7f34adafd3cbb2f5b20a", "f1e82396808b8c93529d31c802146c11d2bc3c34209b0caafe9360b87754c2d9", "3f29fdef7762276df65768bc74f838741888190d0ae114b73b6a91f5a8a1e9ba", "266d5e9b20319fab43c8bf326b06a932c733ceebf978e7ae787acf251dc7b6f1"],
        ]
        let phases:[Double]=[0,0.08,0.18,0.22,0.23,0.30,0.45,0.52,0.56,0.72,0.86,0.98,1]
        let contact=BeatsThemeSelectionArtwork.contactProgress(for:.spiderman),recovery=BeatsSidebarReaction.recoveryProgress(theme:.spiderman,contact:contact)
        var count=0,partial=0,rows:[[String:Any]]=[],story:[(NSBitmapImageRep,String)]=[],actualMaxOverflow:CGFloat=0
        for control in [controls[0],controls[6],controls[7]] {
            let dir=folder.appendingPathComponent("control-\(control.index)");try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:.spiderman)
            let clip=BeatsThemeSelectionArtwork.artworkClipPath(target:control.target,role:control.role,theme:.spiderman)
            var frames:[[String:Any]]=[]
            for (index,t) in phases.enumerated() {
                view.render(theme:.spiderman,rect:control.target,progress:t,role:control.role)
                let raster=try capture(view,file:"phase-\(index)-2x.png",folder:dir),ink=inkCells(raster.bitmap)
                count+=1
                try expect(raster.hash==accepted134[control.index]![index],"Snap is pixel-exact to the accepted1.34native overlay for control\(control.index) phase\(t)")
                let scan=inspect(ink,allowed:masks[control.index]!.bitmap,path:clip,protected:protected)
                partial+=scan.partialEdges
                try expect(scan.outside==0 && scan.protected==0,"The retained Snap paints outside neither its real clip nor protected content")
                if t==0 || t==1 {try expect(ink.isEmpty,"Snap endpoints are pixel-empty")}
                let box=inkBounds(ink),overflow=box.isNull ? 0:max(0,box.maxX-control.target.maxX)
                actualMaxOverflow=max(actualMaxOverflow,overflow)
                if t>=contact {for depth in reactionEnvelopeDepths {
                    let moved=controls.filter{$0.index != control.index}.flatMap{$0.protected.map{$0.rect}}+stressedContent(control,theme:.spiderman,depth:depth)
                    try expect(artworkContentOverlap(ink,rectangles:moved)==0,"Snap's accepted catch/rebound keeps the conservative0.25pt content guard clear")
                }}
                var row=raster.report;row["progress"]=t;row["outsideCuePixels"]=scan.outside;row["protectedContentPixels"]=scan.protected;row["accepted134NativePixelsEqual"]=true;frames.append(row)
                if control.index==0 {
                    let body=NSHostingView(rootView:SidebarControlProof(theme:.spiderman,depth:t>=contact && t<recovery ? 1:0,reactionControl:control.index).transaction{$0.disablesAnimations=true})
                    body.frame=root.bounds;root.addSubview(body,positioned:.below,relativeTo:view);settle(body)
                    let composite=try capture(root,file:"row-\(index)-2x.png",folder:dir),cropDir=dir.appendingPathComponent("crop-\(index)")
                    try FileManager.default.createDirectory(at:cropDir,withIntermediateDirectories:true)
                    _=try contactCrop(composite.bitmap,region:control.target.union(zone).insetBy(dx:-5,dy:-5).intersection(root.bounds),folder:cropDir)
                    let crop=NSBitmapImageRep(data:try Data(contentsOf:cropDir.appendingPathComponent("actual-row-contact-2x.png")))!;crop.size = .init(width:CGFloat(crop.pixelsWide)/2,height:CGFloat(crop.pixelsHigh)/2)
                    story.append((crop,"Snap · \(String(format:"%.2f",t))"));body.removeFromSuperview()
                }
            }
            rows.append(["control":control.index,"role":control.role.rawValue,"frames":frames])
        }
        try expect(actualMaxOverflow>0,"The retained Snap still visibly pops beyond the right button frame")
        try contactSheet(story,to:folder.appendingPathComponent("native-snap-story-2x.png"))
        return ["theme":"Spiderman","effect":"Snap","captures":count,"accepted134NativePixelPairs":count,"roles":rows,
            "maximumRightOverflowPoints":Double(actualMaxOverflow),"nativeReactionSampling":projection,"nativeFlatMaskCaptures":reactionEnvelopeDepths.count,
            "outsideCuePixels":0,"protectedContentPixels":0,"partiallyCoveredEdgePixels":partial,"measuredSidebarControls":controls.map{$0.report},
            "scope":"Only the accepted1.34Snap remains.39actual native2x overlay hashes match its archived main/footer/Setup rasters exactly; strict native flat masks and conservative content stress retain their guards."]
    }

    static func hinataDispatchEvidence(out:URL)throws->[String:Any] {
        let size=CGSize(width:360,height:520),view=BeatsThemeActivationView(frame:.init(origin:.zero,size:size))
        view.configure(enabled:true);defer{view.configure(enabled:false)}
        let window=NSWindow(contentRect:.init(x:-14000,y:-14000,width:size.width,height:size.height),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;let root=InteractionRoot(frame:view.bounds);window.contentView=root
        defer {view.removeFromSuperview();window.contentView=nil;window.close()}
        let host=NSHostingView(rootView:SidebarControlProof(theme:.haikyuu));host.frame=root.bounds
        root.addSubview(host);root.addSubview(view);settle(host)
        let controls=try measuredControls(host:host,root:root),protected=controls.flatMap{$0.protected.map{$0.rect}}
        let folder=out.appendingPathComponent("hinata-shared-dispatch");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        guard let asset=BeatsHinataSpriteArtwork.assetInfo else {throw failure("Production Hinata atlas must load before dispatcher proof")}
        let assetHash=SHA256.hash(data:try Data(contentsOf:asset.url)).map{String(format:"%02x",$0)}.joined()
        try write(["controls":controls.map{$0.report}],to:folder.appendingPathComponent("measured-control-bounds.json"))
        var count=0,partial=0,nativeFlatMasks=0,variants:[[String:Any]]=[],timelines=Set<String>(),contacts:[(NSBitmapImageRep,String)]=[]
        do {
            let dir=folder.appendingPathComponent("whip");try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            var masks:[Int:InteractionRaster]=[:]
            for control in controls {
                let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:.haikyuu)
                try expect(root.bounds.contains(zone) && zone.maxX<=control.target.maxX+8.001,
                    "The complete Hinata actor scene stays bounded in the empty right rail")
                let clip=BeatsThemeSelectionArtwork.artworkClipPath(target:control.target,role:control.role,theme:.haikyuu)
                let mask=try capture(ArtworkClipMask(frame:view.bounds,path:clip),file:"legal-clip-\(control.index)-2x.png",folder:dir)
                try expect(maskIntersections(mask.bitmap,rectangles:protected)==0,
                    "The enlarged Hinata scene excludes all8actual labels/icons/dots/chevrons, including adjacent rows")
                masks[control.index]=mask
            }
            let projection=try projectionEvidence(theme:.haikyuu,controls:controls,root:root,folder:dir,clipMasks:masks)
            nativeFlatMasks+=(projection["samples"] as? [[String:Any]])?.count ?? 0
            let contact=BeatsThemeSelectionArtwork.contactProgress(for:.haikyuu)
            let phases=[0.0,0.12,contact-0.08,contact,contact+0.08,0.92,1.0]
            var rows:[[String:Any]]=[],signature:[String]=[]
            for control in [controls[0],controls[6],controls[7]] {
                let sub=dir.appendingPathComponent("control-\(control.index)");try FileManager.default.createDirectory(at:sub,withIntermediateDirectories:true)
                let clip=BeatsThemeSelectionArtwork.artworkClipPath(target:control.target,role:control.role,theme:.haikyuu)
                var frames:[[String:Any]]=[],active=Set<String>()
                for (index,t) in phases.enumerated() {
                    view.render(theme:.haikyuu,rect:control.target,progress:t,role:control.role)
                    let raster=try capture(view,file:"phase-\(index)-2x.png",folder:sub),ink=inkCells(raster.bitmap)
                    count+=1;signature.append(raster.hash)
                    try expect(!view.animationRunning,"Deterministic Hinata sampling never starts a timer")
                    let scan=inspect(ink,allowed:masks[control.index]!.bitmap,path:clip,protected:protected)
                    partial+=scan.partialEdges
                    try expect(scan.outside==0 && scan.protected==0,"Whip control\(control.index) phase\(t) keeps real artwork clear of all protected native content")
                    if t==0 || t==1 {try expect(ink.isEmpty,"Whip ends pixel-empty")} else if !ink.isEmpty {active.insert(raster.hash)}
                    if t>=contact {for depth in reactionEnvelopeDepths {
                        let moved=controls.filter{$0.index != control.index}.flatMap{$0.protected.map{$0.rect}}+stressedContent(control,theme:.haikyuu,depth:depth)
                        try expect(artworkContentOverlap(ink,rectangles:moved)==0,"Actual Hinata artwork clears its own and adjacent native content in the2Dreaction stress envelope")
                    }}
                    var row=raster.report;row["progress"]=t;row["outsideCuePixels"]=scan.outside;row["protectedContentPixels"]=scan.protected;frames.append(row)
                    if abs(t-contact)<0.00001 {
                        let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:.haikyuu)
                        let local=BeatsSportsClickArtwork.contactPoint(for:.haikyuu,size:zone.size)
                        let point=CGPoint(x:zone.minX+local.x,y:zone.minY+local.y)
                        let pixels=contactCoverage(raster.bitmap,point:point)
                        try expect(pixels>0,"Actual actor/ball contact material survives the shared clip at the painter-declared ball-hit point")
                        guard let before=BeatsSportsClickArtwork.hinataSample(size:zone.size,progress:contact-0.08),
                              let at=BeatsSportsClickArtwork.hinataSample(size:zone.size,progress:contact),
                              let after=BeatsSportsClickArtwork.hinataSample(size:zone.size,progress:contact+0.08),
                              let late=BeatsSportsClickArtwork.hinataSample(size:zone.size,progress:contact+0.25) else {
                            throw failure("The actual Hinata painter exposes its actor and ball samples")
                        }
                        try expect(before.assetLoaded && at.assetLoaded && after.assetLoaded,"The real atlas resource is loaded through the production renderer")
                        try expect([before,at,after].allSatisfy{$0.ballAxes.width.isFinite && $0.ballAxes.height.isFinite
                            && $0.ballAxes.width>0 && $0.ballAxes.height>0 && $0.ballRotation.isFinite},
                            "The actual painted ellipse axes and orientation stay finite and positive")
                        let dx=at.hand.x-at.ballCenter.x,dy=at.hand.y-at.ballCenter.y
                        let cosine=cos(at.ballRotation),sine=sin(at.ballRotation)
                        let localX=cosine*dx+sine*dy,localY = -sine*dx+cosine*dy
                        let ellipseNorm=hypot(localX/at.ballAxes.width,localY/at.ballAxes.height)
                        try expect(ellipseNorm.isFinite && ellipseNorm>0,"The hand resolves against a real transformed ellipse")
                        let surface=CGPoint(x:at.ballCenter.x+dx/ellipseNorm,y:at.ballCenter.y+dy/ellipseNorm)
                        let surfaceError=hypot(at.hand.x-surface.x,at.hand.y-surface.y)
                        try expect(surfaceError<0.15,"The actual hand contacts the rotated/squashed painted ellipse, rather than an undeformed radius circle")
                        try expect(hypot(at.handSurfacePoint.x-surface.x,at.handSurfacePoint.y-surface.y)<0.01,
                            "The painter's consumed surface point agrees with an independent inverse-transform ellipse check")
                        try expect(hypot(before.hand.x-before.ballCenter.x,before.hand.y-before.ballCenter.y)>max(before.ballAxes.width,before.ballAxes.height)+0.2
                            && hypot(after.hand.x-after.ballCenter.x,after.hand.y-after.ballCenter.y)>max(after.ballAxes.width,after.ballAxes.height)+0.2,
                            "Windup and outgoing ball are separate from the hand outside the actual hit")
                        let flight=CGVector(dx:after.ballCenter.x-at.ballCenter.x,dy:after.ballCenter.y-at.ballCenter.y)
                        try expect(flight.dx*at.outgoingDirection.dx+flight.dy*at.outgoingDirection.dy>1
                            && max(late.ballAxes.width,late.ballAxes.height)<max(at.ballAxes.width,at.ballAxes.height),
                            "The struck ball departs and its actual painted extent is smaller later in flight")
                        let core=at.actorCoreBounds.offsetBy(dx:zone.minX,dy:zone.minY)
                        let actorPixels=ink.filter{core.contains(CGPoint(x:$0.rect.midX,y:$0.rect.midY))}.count
                        try expect(actorPixels>8,"Actual overlay contains figure material in the jersey core, not merely an independently moving ball")
                        frames[frames.count-1]["nativeBallContactNeighborhoodPixels"]=pixels
                        frames[frames.count-1]["nativeActorCorePixels"]=actorPixels
                        frames[frames.count-1]["ballHitPoint"]=NSStringFromPoint(point)
                        frames[frames.count-1]["handToPaintedEllipseErrorPoints"]=Double(surfaceError)
                        frames[frames.count-1]["paintedEllipseNormAtHand"]=Double(ellipseNorm)
                        frames[frames.count-1]["paintedBallAxes"]=[Double(at.ballAxes.width),Double(at.ballAxes.height)]
                        frames[frames.count-1]["paintedBallRotationRadians"]=Double(at.ballRotation)
                    }
                    if control.index==0 && abs(t-contact)<0.00001 {
                        let composite=try capture(root,file:"contact-native-row-2x.png",folder:sub),cropDir=sub.appendingPathComponent("contact-crop")
                        try FileManager.default.createDirectory(at:cropDir,withIntermediateDirectories:true)
                        let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:.haikyuu)
                        _=try contactCrop(composite.bitmap,region:control.target.union(zone).insetBy(dx:-5,dy:-5).intersection(root.bounds),folder:cropDir)
                        let crop=NSBitmapImageRep(data:try Data(contentsOf:cropDir.appendingPathComponent("actual-row-contact-2x.png")))!;crop.size = .init(width:CGFloat(crop.pixelsWide)/2,height:CGFloat(crop.pixelsHigh)/2)
                        contacts.append((crop,"whip"))
                    }
                }
                try expect(active.count>=3,"Whip has real native anticipation/contact/recovery changes")
                rows.append(["control":control.index,"role":control.role.rawValue,"phases":frames])
            }
            let hash=SHA256.hash(data:Data(signature.joined(separator:"|").utf8)).map{String(format:"%02x",$0)}.joined();timelines.insert(hash)
            variants.append(["style":"Whip spike","roles":rows,"nativeReactionSampling":projection,"timelineSHA256":hash,
                "duration":BeatsThemeActivationView.duration(for:.haikyuu),"contact":contact])
        }
        try expect(timelines.count==1,"The sole Whip scene has one bounded native dispatcher timeline")
        try contactSheet(contacts,to:folder.appendingPathComponent("whip-dispatch-contact-2x.png"))
        try expect(SHA256.hash(data:try Data(contentsOf:asset.url)).map{String(format:"%02x",$0)}.joined()==assetHash,
            "The exact atlas resource remains unchanged throughout native dispatcher captures")
        return ["theme":"Haikyuu","variants":variants,"captures":count,"outsideCuePixels":0,"protectedContentPixels":0,
            "atlas":["path":asset.url.path,"sha256":assetHash,"width":asset.width,"height":asset.height,"frameCount":asset.frameCount,
                "estimatedDecodedBytes":asset.estimatedDecodedBytes,"scope":"Actual production lookup used by this fixture; installed bundle lookup is a separate packaging/runtime check."],
            "actualNativeDistinctTimelines":timelines.count,"native3DClearanceVerified":false,"nativeFlatMaskCaptures":nativeFlatMasks,
            "partiallyCoveredEdgePixels":partial,"measuredSidebarControls":controls.map{$0.report},
            "scope":"Actual production overlay dispatch on measured main/footer/Setup, plus all8control native clip masks. Actual static ink and independently calculated2Drecoil clearance are verified; nonzero-perspective offscreencacheDisplay cannot prove live3Dclearance. Dedicated sprite/ball/contact artwork proof is separate."]
    }
    static func restorationEvidence(out:URL)throws->[String:Any] {
        let folder=out.appendingPathComponent("reference-1.26");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var sampled=0
        for radius:CGFloat in [32,65.28,66] {for step in 0...1000 {
            let t=Double(step)/1000,old=Reference126WebView.archivedSample(t,radius),now=BeatsSpiderWebArtwork.canonicalSample(progress:t,referenceRadius:radius)
            let lhs=[old.castOrigin,old.castEnd]+old.spokes.flatMap{$0}+old.rings.flatMap{$0}
            let rhs=[now.castOrigin,now.castEnd]+now.spokes.flatMap{$0}+now.rings.flatMap{$0}
            try expect(lhs.count==rhs.count && zip(lhs,rhs).allSatisfy{hypot($0.x-$1.x,$0.y-$1.y)<1e-9},"Every normalized cast/ray/ring vertex matches the archived branch")
            try expect(abs(old.opacity-now.opacity)<1e-12 && abs(old.webRadius-now.webRadius)<1e-9,"Original fade, growth and timing are unchanged")
            sampled+=1
        }}
        return ["normalizedSamples":sampled,"nativeComparisonPairs":0,"nativeRasters":0,
            "archiveSourceSHA256":"bbb270f6b4c00a10c20e082286e7deebc560096fe0fc5b86f6609108791f05dc",
            "archiveSpidermanCaseSHA256":"f3cb5187b153f1f3258b785f155a4ad71ee829a9deb86066c96fafd20b71bc08",
            "scope":"The reference collector executes the archived1.26 cast/rays/rings unchanged.3003canonical samples preserve all vertices/radii/opacity. The retained1.34Snap deliberately uses its larger layout and impact profile, so no obsolete tiny-gutter native pixel-equality claim is made."]
    }
    static func phaseEvidence(out:URL)throws->[String:Any] {
        let size=CGSize(width:360,height:520),view=BeatsThemeActivationView(frame:.init(origin:.zero,size:size))
        view.configure(enabled:true);defer{view.configure(enabled:false)}
        let window=NSWindow(contentRect:.init(x:-14000,y:-14000,width:size.width,height:size.height),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        let root=InteractionRoot(frame:view.bounds);window.contentView=root
        defer{view.removeFromSuperview();window.contentView=nil;window.close()}
        let web=try snapEvidence(out:out),hinata=try hinataDispatchEvidence(out:out)
        let focused:[String:Any] = ["themes":[web,hinata],"captures":(web["captures"] as! Int)+(hinata["captures"] as! Int),
            "outsideCuePixels":0,"protectedContentPixels":0,"native3DClearanceVerified":false,"snapProof":web,"hinataDispatchProof":hinata,
            "partiallyCoveredEdgePixels":(web["partiallyCoveredEdgePixels"] as! Int)+(hinata["partiallyCoveredEdgePixels"] as! Int),
            "nativeFlatMaskCaptures":(web["nativeFlatMaskCaptures"] as! Int)+(hinata["nativeFlatMaskCaptures"] as! Int),"quietNativeDrawingCases":4,
            "scope":"Focused1.37shared cleanup: exact accepted Snap pixels plus the sole Whip dispatcher/receipt/reaction profile. Six unchanged artwork matrices are reused from1.34unless explicitly requested."]
        root.addSubview(view)
        for (name,theme,role,target) in [("original",MacBeatsAppTheme.original,BeatsNavigationRole.sidebar,CGRect(x:42,y:72,width:204,height:40)),
            ("none",.spiderman,.none,CGRect(x:42,y:72,width:204,height:40)),("narrow",.spiderman,.sidebar,CGRect(x:42,y:72,width:149,height:44)),("short",.spiderman,.sidebar,CGRect(x:42,y:72,width:200,height:29))] {
            view.render(theme:theme,rect:target,progress:0.54,role:role)
            let raster=try capture(view,file:"\(name)-quiet-2x.png",folder:out);try expect(raster.alphaSamples==0,"Excluded/invalid controls remain visually quiet")
        }
        view.removeFromSuperview()
        if ProcessInfo.processInfo.environment["MACBEATS_INTERACTION_FULL_MATRIX"] != "1" {return focused}
        let cases=illustratedThemes.filter{$0 != .spiderman && $0 != .haikyuu}
        var themes:[[String:Any]]=[],total=0,totalOutside=0,totalProtected=0,totalPartialEdges=0
        for theme in cases {
            let slug=theme.rawValue.lowercased().replacingOccurrences(of:" ",with:"-")
            let folder=out.appendingPathComponent(slug);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let host=NSHostingView(rootView:SidebarControlProof(theme:theme));host.frame=root.bounds
            root.addSubview(host);root.addSubview(view);settle(host)
            let controls=try measuredControls(host:host,root:root),protected=controls.flatMap{$0.protected.map{$0.rect}}
            try write(["theme":theme.rawValue,"controls":controls.map{$0.report}],to:folder.appendingPathComponent("measured-control-bounds.json"))
            var clipMasks:[Int:InteractionRaster]=[:]
            for control in controls {
                let zone=BeatsThemeSelectionArtwork.cueBounds(target:control.target,role:control.role,theme:theme)
                try expect(!zone.isEmpty && control.target.contains(zone) && root.bounds.contains(zone),"Every actual sidebar control keeps the entire cue in its empty local gutter")
                let mask=try clipReference(theme:theme,control:control,size:size,folder:folder);clipMasks[control.index]=mask
                try expect(maskIntersections(mask.bitmap,rectangles:protected)==0,"The exact cue clip excludes every actual title/icon/dot/chevron without an exception")
            }
            let projection=try projectionEvidence(theme:theme,controls:controls,root:root,folder:folder,clipMasks:clipMasks)
            let ordinary=controls.filter{$0.role == .sidebar}.max{a,b in
                (a.protected.filter{$0.name.contains("label")}.map{$0.rect.maxX}.max() ?? 0)<(b.protected.filter{$0.name.contains("label")}.map{$0.rect.maxX}.max() ?? 0)
            }!,footer=controls.first{$0.role == .sidebarFooter}!
            var roleRows:[[String:Any]]=[],contacts:[(NSBitmapImageRep,String)]=[]
            for control in [ordinary,footer] {
                let role=control.role,target=control.target,zone=BeatsThemeSelectionArtwork.cueBounds(target:target,role:role,theme:theme)
                let legal=clipMasks[control.index]!.bitmap,path=BeatsThemeSelectionArtwork.artworkClipPath(target:target,role:role,theme:theme)
                let contact=BeatsThemeSelectionArtwork.contactProgress(for:theme)
                let phasesToRun=[0.0,0.12,contact-0.08,contact,contact+0.08,contact+0.18,0.9,1.0]
                let reviewPhase=contact
                let revisions=Array(1...5)
                let geometry=try leafGeometryEvidence(theme:theme,control:control)
                var iterations:[[String:Any]]=[],trajectoryHashes=Set<String>(),contactHashes=Set<String>()
                for revision in revisions {
                    let sub=folder.appendingPathComponent("\(role.rawValue)/revision-\(revision)");try FileManager.default.createDirectory(at:sub,withIntermediateDirectories:true)
                    var phases:[[String:Any]]=[],hashes=Set<String>(),trajectory:[String]=[]
                    for (phaseIndex,progress) in phasesToRun.enumerated() {
                        view.render(theme:theme,rect:target,progress:progress,role:role,revision:revision)
                        let raster=try capture(view,file:"phase-\(phaseIndex)-2x.png",folder:sub);total+=1;trajectory.append(raster.hash)
                        try expect(!view.animationRunning,"Deterministic native sampling never starts a clock")
                        let exited=theme == .superman && progress>contact && BeatsHeroClickArtwork.gestureSample(for:theme,progress:progress,revision:revision,size:zone.size).position.x>zone.width
                        if progress==0 || progress==1 {try expect(raster.alphaSamples==0,"Every endpoint is pixel-empty")}
                        else if !exited {try expect(raster.alphaSamples>0,"Each visible gesture phase actually paints")}
                        if raster.alphaSamples>0 {hashes.insert(raster.hash)}
                        let ink=inkCells(raster.bitmap),scan=inspect(ink,allowed:legal,path:path,protected:protected)
                        totalOutside+=scan.outside;totalProtected+=scan.protected;totalPartialEdges+=scan.partialEdges
                        try expect(scan.outside==0 && scan.protected==0,"\(theme) \(role) R\(revision) phase\(progress) violates clip/content: \(scan.outside)/\(scan.protected)")
                        var phase=raster.report;phase["progress"]=progress;phase["outsideCuePixels"]=scan.outside;phase["protectedContentPixels"]=scan.protected
                        let runtime=revision==BeatsThemeSelectionArtwork.selectedRevision(for:theme),depths=runtime && progress>=contact && progress<1 ? reactionEnvelopeDepths:[0]
                        var stress:[[String:Any]]=[]
                        for depth in depths {
                            let moved=controls.filter{$0.index != control.index}.flatMap{$0.protected.map{$0.rect}}+stressedContent(control,theme:theme,depth:depth)
                            let overlap=artworkContentOverlap(ink,rectangles:moved)
                            try expect(overlap==0,"Actual artwork remains clear under the runtime 2D reaction envelope")
                            stress.append(["depth":Double(depth),"overlapPixels":overlap])
                        }
                        phase["phaseAppropriate2DStress"]=stress;phase["runtimeBodyProfileApplied"]=runtime
                        if abs(progress-contact)<0.00001 {
                            contactHashes.insert(raster.hash);phase["materialStatistics"]=materialStatistics(raster.bitmap)
                            if revision==BeatsThemeSelectionArtwork.selectedRevision(for:theme),let hit=leafContactPoint(theme:theme,size:zone.size) {
                                let coverage=contactCoverage(raster.bitmap,point:.init(x:zone.minX+hit.x,y:zone.minY+hit.y))
                                try expect(coverage>0,"Actual selected painter places native material at its real contact point")
                                phase["nativeContactNeighborhoodPixels"]=coverage
                            }
                        }
                        let isReview=abs(progress-reviewPhase)<0.00001
                        if isReview {
                            let frameFolder=sub.appendingPathComponent("row-phase-\(phaseIndex)");try FileManager.default.createDirectory(at:frameFolder,withIntermediateDirectories:true)
                            let depth:CGFloat=0
                            let row=NSHostingView(rootView:SidebarControlProof(theme:theme,depth:depth,reactionControl:control.index).transaction{$0.disablesAnimations=true})
                            row.frame=root.bounds;root.addSubview(row,positioned:.below,relativeTo:view);settle(row)
                            let composite=try capture(root,file:"actual-sidebar-2x.png",folder:frameFolder)
                            _=try contactCrop(composite.bitmap,region:target.insetBy(dx:-5,dy:-5).intersection(root.bounds),folder:frameFolder)
                            let crop=NSBitmapImageRep(data:try Data(contentsOf:frameFolder.appendingPathComponent("actual-row-contact-2x.png")))!
                            crop.size = .init(width:CGFloat(crop.pixelsWide)/2,height:CGFloat(crop.pixelsHigh)/2)
                            contacts.append((crop,"\(role.rawValue) · R\(revision)"))
                            row.removeFromSuperview();phase["sampledNativeRowDepth"]=Double(depth)
                        }
                        phases.append(phase)
                    }
                    try expect(hashes.count>=3,"Each candidate has real anticipation/contact/recovery pixel changes")
                    let signature=SHA256.hash(data:Data(trajectory.joined(separator:"|").utf8)).map{String(format:"%02x",$0)}.joined();trajectoryHashes.insert(signature)
                    iterations.append(["revision":revision,"phases":phases,"uniqueActivePixelRasters":hashes.count,"trajectorySHA256":signature])
                }
                try expect(trajectoryHashes.count==revisions.count,"All seven unchanged themes retain five distinct native candidate timelines")
                roleRows.append(["role":role.rawValue,"sampledControlIndex":control.index,"cueZone":NSStringFromRect(zone),"actualContactProgress":contact,
                    "actualPainterContactGeometry":geometry,"uniqueContactPixelRasters":contactHashes.count,"uniqueSampledTrajectories":trajectoryHashes.count,"iterations":iterations])
            }
            try contactSheet(contacts,to:folder.appendingPathComponent("five-iterations-sidebar-controls-2x.png"))
            themes.append(["theme":theme.rawValue,"roles":roleRows,"measuredSidebarControls":controls.map{$0.report},"nativeReactionSampling":projection])
            view.removeFromSuperview();host.removeFromSuperview()
        }
        view.configure(enabled:false)
        try expect(total==480,"The six untouched theme matrices retain480native captures")
        themes += [web,hinata]
        total += (web["captures"] as! Int)+(hinata["captures"] as! Int)
        totalOutside += web["outsideCuePixels"] as! Int;totalProtected += web["protectedContentPixels"] as! Int;totalPartialEdges += web["partiallyCoveredEdgePixels"] as! Int
        return ["themes":themes,"captures":total,"outsideCuePixels":totalOutside,"protectedContentPixels":totalProtected,
            "partiallyCoveredEdgePixels":totalPartialEdges,"sampledReactionDepths":reactionEnvelopeDepths.map(Double.init),
            "nativeFlatMaskCaptures":(web["nativeFlatMaskCaptures"] as! Int)+(hinata["nativeFlatMaskCaptures"] as! Int)+themes.filter{($0["theme"] as? String) != "Spiderman" && ($0["theme"] as? String) != "Haikyuu"}.reduce(0){sum,theme in sum+((theme["nativeReactionSampling"] as? [String:Any])?["samples"] as? [[String:Any]] ?? []).count},
            "native3DClearanceVerified":false,"completeArtworkRegression":true,"snapProof":web,"hinataDispatchProof":hinata,
            "scope":"Actual productionNSView2xrasters: retainedSnap, fiveHinatachoices, sixuntouchedtheme matrices. Everytheme protects actual native titles/icons/indicators. Nonzero-perspectivecacheDisplaylimits remain explicit; sampledrowinputs are not compositor spring/FPS measurements."]
    }
    static func pixelCell(x:Int,y:Int,bitmap:NSBitmapImageRep)->CGRect {
        CGRect(x:CGFloat(x)/2,y:rowsInverted ? bitmap.size.height-CGFloat(y+1)/2:CGFloat(y)/2,width:0.5,height:0.5)
    }
    static func maskIntersections(_ mask:NSBitmapImageRep,rectangles:[CGRect])->Int {
        let p=mask.bitmapData!,a=mask.bitmapFormat.contains(.alphaFirst) ? 0:3
        var count=0
        for y in 0..<mask.pixelsHigh {for x in 0..<mask.pixelsWide where p[y*mask.bytesPerRow+x*4+a]>0 {
            let cell=pixelCell(x:x,y:y,bitmap:mask)
            if rectangles.contains(where:{!$0.intersection(cell).isEmpty}) {count+=1}
        }}
        return count
    }
    struct InkCell {let x:Int,y:Int;let rect:CGRect}
    static func inkCells(_ b:NSBitmapImageRep)->[InkCell] {
        let p=b.bitmapData!,a=b.bitmapFormat.contains(.alphaFirst) ? 0:3
        var result:[InkCell]=[]
        for y in 0..<b.pixelsHigh {for x in 0..<b.pixelsWide where p[y*b.bytesPerRow+x*4+a]>0 {
            result.append(.init(x:x,y:y,rect:pixelCell(x:x,y:y,bitmap:b)))
        }}
        return result
    }
    static func maskHasCoverage(_ mask:NSBitmapImageRep,x:Int,y:Int)->Bool {
        let a=mask.bitmapFormat.contains(.alphaFirst) ? 0:3
        return mask.bitmapData![y*mask.bytesPerRow+x*4+a]>0
    }
    static func artworkContentOverlap(_ ink:[InkCell],rectangles:[CGRect])->Int {
        ink.reduce(0){sum,pixel in sum+(rectangles.contains(where:{!$0.intersection(pixel.rect).isEmpty}) ? 1:0)}
    }
    static func inspect(_ ink:[InkCell],allowed:NSBitmapImageRep,path:CGPath,protected:[CGRect])->(outside:Int,protected:Int,partialEdges:Int) {
        var outside=0,covered=0,partial=0
        for pixel in ink {
            let center=CGPoint(x:pixel.rect.midX,y:pixel.rect.midY)
            if !maskHasCoverage(allowed,x:pixel.x,y:pixel.y) {outside+=1}
            else if !path.contains(center) {partial+=1}
            if protected.contains(where:{!$0.intersection(pixel.rect).isEmpty}) {covered+=1}
        }
        return (outside,covered,partial)
    }
    static func settle(_ view:NSView) {view.layoutSubtreeIfNeeded();RunLoop.main.run(until:Date().addingTimeInterval(0.04));view.layoutSubtreeIfNeeded()}
    static func same(_ a:CGRect,_ b:CGRect)->Bool {abs(a.minX-b.minX)<0.01 && abs(a.minY-b.minY)<0.01 && abs(a.width-b.width)<0.01 && abs(a.height-b.height)<0.01}
    static func mouse(_ view:NSView,window:NSWindow)->NSEvent {NSEvent.mouseEvent(with:.leftMouseDown,location:view.convert(.init(x:view.bounds.midX,y:view.bounds.midY),to:nil),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!}
    static func key(window:NSWindow,code:UInt16,characters:String,repeatKey:Bool=false)->NSEvent {NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:characters,charactersIgnoringModifiers:characters,isARepeat:repeatKey,keyCode:code)!}
    static func descendants(_ root:NSView)->[NSView] {[root]+root.subviews.flatMap{descendants($0)}}
    static func findAccessibleButton(_ root:Any,label:String)->(any NSAccessibilityProtocol)? {
        var visited=Set<ObjectIdentifier>()
        func visit(_ value:Any,depth:Int)->(any NSAccessibilityProtocol)? {
            guard depth<24,let node=value as? any NSAccessibilityProtocol else{return nil}
            guard visited.insert(ObjectIdentifier(node as AnyObject)).inserted else{return nil}
            if node.accessibilityRole() == .button && (node.accessibilityLabel()==label || node.accessibilityTitle()==label) {return node}
            for child in node.accessibilityChildren() ?? [] {if let found=visit(child,depth:depth+1){return found}}
            if let view=value as? NSView {for child in view.subviews {if let found=visit(child,depth:depth+1){return found}}};return nil
        }
        return visit(root,depth:0)
    }
    static func accessibleTree(_ root:Any)->[[String:Any]] {
        var visited=Set<ObjectIdentifier>(),rows:[[String:Any]]=[]
        func visit(_ value:Any,depth:Int) {
            guard depth<24,visited.insert(ObjectIdentifier(value as AnyObject)).inserted else{return}
            var row:[String:Any] = ["depth":depth,"type":String(describing:type(of:value))]
            if let node=value as? any NSAccessibilityProtocol {row["role"]=node.accessibilityRole()?.rawValue ?? "nil";row["label"]=node.accessibilityLabel() ?? "nil";row["title"]=node.accessibilityTitle() ?? "nil";rows.append(row);for child in node.accessibilityChildren() ?? [] {visit(child,depth:depth+1)}}
            else {row["accessibilityProtocol"]=false;rows.append(row)}
            if let view=value as? NSView {for child in view.subviews {visit(child,depth:depth+1)}}
        };visit(root,depth:0);return rows
    }
    private static func capture(_ view:NSView,file:String,folder:URL)throws->InteractionRaster {
        let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width)*2,pixelsHigh:Int(view.bounds.height)*2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        b.size=view.bounds.size;let count=b.bytesPerRow*b.pixelsHigh;b.bitmapData!.initialize(repeating:0,count:count);view.cacheDisplay(in:view.bounds,to:b)
        let a=b.bitmapFormat.contains(.alphaFirst) ? 0:3,p=b.bitmapData!;var alpha=0
        for y in 0..<b.pixelsHigh {for x in 0..<b.pixelsWide {if p[y*b.bytesPerRow+x*4+a]>0 {alpha+=1}}}
        let hash=SHA256.hash(data:Data(bytes:p,count:count)).map{String(format:"%02x",$0)}.joined()
        try b.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(file));return InteractionRaster(file:file,hash:hash,alphaSamples:alpha,bitmap:b)
    }
    static func contactSheet(_ images:[(NSBitmapImageRep,String)],to url:URL,columns:Int=5)throws {
        let rows=(images.count+columns-1)/columns
        let imageSize=CGSize(width:images.map{$0.0.size.width}.max() ?? 360,height:images.map{$0.0.size.height}.max() ?? 520)
        let cell=CGSize(width:imageSize.width,height:imageSize.height+24)
        let size=CGSize(width:CGFloat(columns)*cell.width,height:CGFloat(rows)*cell.height)
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width)*2,pixelsHigh:Int(size.height)*2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        bitmap.size=size;NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSColor(srgbRed:0.025,green:0.035,blue:0.06,alpha:1).setFill();NSRect(origin:.zero,size:size).fill()
        for (i,item) in images.enumerated() {let x=CGFloat(i%columns)*cell.width,y=size.height-CGFloat(i/columns+1)*cell.height,image=NSImage(size:item.0.size);image.addRepresentation(item.0);image.draw(in:.init(x:x,y:y+24+(imageSize.height-item.0.size.height)/2,width:item.0.size.width,height:item.0.size.height));(item.1 as NSString).draw(in:.init(x:x+12,y:y+4,width:cell.width-24,height:18),withAttributes:[.font:NSFont.systemFont(ofSize:12,weight:.semibold),.foregroundColor:NSColor.white])}
        NSGraphicsContext.restoreGraphicsState();try bitmap.representation(using:.png,properties:[:])!.write(to:url)
    }
    static func expect(_ condition:Bool,_ message:String)throws {checks+=1;if !condition {throw failure(message)}}
    static func failure(_ message:String)->NSError {NSError(domain:"MacBeatsThemeInteractions",code:1,userInfo:[NSLocalizedDescriptionKey:message])}
    static func write(_ value:[String:Any],to url:URL)throws {try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.sortedKeys]).write(to:url)}
}
