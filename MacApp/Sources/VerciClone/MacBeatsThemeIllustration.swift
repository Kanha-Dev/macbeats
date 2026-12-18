import AppKit
import CoreText
import SwiftUI

/// App-local, openly licensed display faces. Registration never installs fonts
/// into macOS and is performed once, before SwiftUI resolves a themed heading.
enum BeatsBundledThemeFonts {
    static let files = ["DelaGothicOne-Regular.ttf", "Teko-Variable.ttf", "ReggaeOne-Regular.ttf"]
    static func resourceURL(_ file: String) -> URL? {
        if let url = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "ThemeFonts") { return url }
        guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/ThemeFonts/" + file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    private static let registered: Set<String> = {
        var available = Set<String>()
        for file in files {
            guard let url = resourceURL(file) else { continue }
            var error: Unmanaged<CFError>?
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                available.insert(file)
            } else {
                // A fixture may have registered the same local font already.
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
                if code == CTFontManagerError.alreadyRegistered.rawValue { available.insert(file) }
            }
        }
        return available
    }()
    static func face(_ name: String, file: String, fallback: String) -> String {
        registered.contains(file) ? name : fallback
    }
}

private struct BeatsThemeArtPassKey: EnvironmentKey { static let defaultValue = 0 }
extension EnvironmentValues {
    /// Zero uses the reviewed production choice; explicit 1...20 values render
    /// candidates without automatically making the last candidate the winner.
    var beatsThemeArtPass: Int {
        get {
            let pass = self[BeatsThemeArtPassKey.self]
            return pass == 0 ? BeatsDetailedThemeArtwork.selectedPass(for: macBeatsTheme) : pass
        }
        set { self[BeatsThemeArtPassKey.self] = min(20, max(0, newValue)) }
    }
}

extension MacBeatsAppTheme {
    var headingTypeface: String {
        switch self {
        case .original: ".AppleSystemUIFont"
        case .constellation: "Baskerville-SemiBold"
        case .visual: "HelveticaNeue-CondensedBlack"
        case .spiderman: "Impact"
        case .superman: "Futura-CondensedExtraBold"
        case .blueLock: BeatsBundledThemeFonts.face("DelaGothicOne-Regular", file: "DelaGothicOne-Regular.ttf", fallback: "DINCondensed-Bold")
        case .haikyuu: BeatsBundledThemeFonts.face("Teko-Bold", file: "Teko-Variable.ttf", fallback: "AvenirNextCondensed-Heavy")
        case .naruto: BeatsBundledThemeFonts.face("ReggaeOne-Regular", file: "ReggaeOne-Regular.ttf", fallback: "MarkerFelt-Wide")
        case .fullmetalAlchemist: "Copperplate-Bold"
        case .jjk: "ArialRoundedMTBold"
        }
    }
    var bodyTypeface: String {
        switch self {
        case .original: ".AppleSystemUIFont"
        case .constellation: "Palatino-Roman"
        case .visual: "AvenirNext-Medium"
        case .spiderman: "TrebuchetMS"
        case .superman: "Futura-Medium"
        case .blueLock: "Menlo-Regular"
        case .haikyuu: "AvenirNextCondensed-Regular"
        case .naruto: "HiraginoSans-W3"
        case .fullmetalAlchemist: "GillSans"
        case .jjk: "ArialRoundedMTBold"
        }
    }
    /// Five cumulative revisions are captured at the legacy review passes.
    var refinementNames: [String] {
        if self == .original {
            return ["Semantic system foundation", "Quiet inset hierarchy", "Native material grouping", "Glass and focus balance", "Resolved light and dark surfaces"]
        }
        return BeatsDetailedThemeArtwork.candidateNames(for: self == .jjk ? .visual : self)
    }
    var illustrationFeatures: [String] {
        switch self {
        case .original: ["System typography", "Semantic colors", "Native glass", "Quiet inset surfaces", "System selection", "Light and dark appearance"]
        case .constellation: ["Connected star atlas", "Lunar crescent", "Observatory rings", "Orbital trajectories", "Chart coordinates", "Starlit engraving"]
        case .visual: ["Cobalt vinyl soundfield", "Tape mechanisms", "Poster halftone", "Equalizer architecture", "Connected sound ribbons", "Editorial print contours"]
        case .spiderman: ["Radial silk web", "Comic mask eyes", "Suspended spider", "Night city skyline", "Swing trajectories", "Layered halftone"]
        case .superman: ["Crimson cloth contours", "Diamond crest", "Hopeful city dawn", "Rising flight ribbons", "Sunlight engraving", "Newsprint globe"]
        case .blueLock: ["Rolling football", "Engineered cleat", "Receding goal net", "Floating puzzle fragments", "Photo-derived ink portrait", "Stadium calibration"]
        case .haikyuu: ["Perspective tensioned net", "Stitched volleyball", "Crow feather", "Charcoal court wash", "Serve trajectories", "Court equipment"]
        case .naruto: ["Nine-tail ink silhouette", "Spectral guardian", "Spiral seal", "Kunai contours", "Turning shuriken", "Manga wind ribbons"]
        case .fullmetalAlchemist: ["Engineered transmutation circle", "Articulated automail", "Pocket watchwork", "Linked chain", "Machined gear", "Laboratory etchings"]
        case .jjk: MacBeatsAppTheme.visual.illustrationFeatures
        }
    }
}

private struct BeatsTypefaceModifier: ViewModifier {
    let size: CGFloat, weight: Font.Weight, heading: Bool
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.beatsThemeArtPass) private var pass
    func body(content: Content) -> some View {
        content.font(theme == .original ? .system(size: size, weight: weight)
            : BeatsDetailedThemeArtwork.supports(theme) || pass >= (heading ? 4 : 5)
                ? .custom(heading ? theme.headingTypeface : theme.bodyTypeface, fixedSize: size).weight(weight)
                : .system(size: size, weight: weight, design: theme.palette.heading))
    }
}
extension View {
    func beatsFont(_ size: CGFloat, weight: Font.Weight = .regular, heading: Bool = false) -> some View {
        modifier(BeatsTypefaceModifier(size: size, weight: weight, heading: heading))
    }
}

/// Large atmospheric scenes build on the connected 1.21 illustration.
/// Original keeps the native material surface without decorative illustrations.
struct BeatsThemeIllustration: View {
    let theme: MacBeatsAppTheme
    @Environment(\.beatsThemeArtPass) private var pass
    var body: some View {
        Canvas { context, size in
            // Keep the retired raw value compatible if a legacy caller passes
            // it directly; normal preference decoding already migrates to Visual.
            let resolved: MacBeatsAppTheme = theme == .jjk ? .visual : theme
            BeatsDetailedThemeArtwork.draw(theme: resolved, pass: pass, in: &context, size: size)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Blue Lock keeps its cached portrait and stadium above the moving fragments.
/// These static layers add no clock and never repaint the portrait twice.
struct BeatsBlueLockForegroundLayer: View {
    @Environment(\.beatsThemeArtPass) private var pass
    var body: some View {
        Canvas { context, size in
            BeatsBlueLockArtwork.drawForeground(context: &context, size: size, direction: .candidate(theme: .blueLock, pass: pass))
        }.mask(LinearGradient(colors: [.white.opacity(0.76), .white, .white], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct BeatsBlueLockPuzzleStillLayer: View {
    @Environment(\.beatsThemeArtPass) private var pass
    var body: some View {
        Canvas { context, size in
            BeatsBlueLockArtwork.drawPuzzleBackdrop(context: &context, size: size,
                direction: .candidate(theme: .blueLock, pass: pass))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// One inexpensive, native vector motion layer belongs to the studio canvas.
/// Theme thumbnails and gallery cards instantiate only the static artwork.
struct BeatsThemeMotionLayer: NSViewRepresentable {
    let theme: MacBeatsAppTheme
    var enabled = true
    @Environment(\.beatsThemeArtPass) private var pass
    func makeNSView(context:Context)->BeatsThemeMotionView {BeatsThemeMotionView(frame:.zero)}
    func updateNSView(_ view:BeatsThemeMotionView,context:Context){view.configure(theme:theme,enabled:enabled,revision:BeatsThemeArtDirection.candidate(theme:theme,pass:pass).revision)}
    static func dismantleNSView(_ view:BeatsThemeMotionView,coordinator:()){view.configure(theme:view.theme,enabled:false)}
}

struct BeatsThemeMotionSample: Equatable {
    let center: CGPoint
    let rotation: CGFloat
    let pulse: CGFloat
}

@MainActor final class BeatsThemeMotionView:NSView {
    private(set) var theme:MacBeatsAppTheme = .original
    private(set) var enabled=false
    private(set) var revision=5
    private var sampledRevision:Int?
    private var sampledElement:String?
    private(set) var tickCount=0
    private(set) var sampleTime:Double?
    private var phase:Double=0
    private var lastTick:TimeInterval=0
    // Timer's target closure is weak. This storage is only mutated on main;
    // nonisolated permits invalidation from NSObject's nonisolated deinit.
    nonisolated(unsafe) private var timer:BeatsDisplayFrameClock?
    var animationRunning:Bool {timer != nil}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override init(frame:NSRect){
        super.init(frame:frame)
        setAccessibilityElement(false)
        for name in [NSWindow.didChangeOcclusionStateNotification,NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification,NSApplication.didBecomeActiveNotification,
                     NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(activityChanged),name:name,object:nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(activityChanged),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
    }
    required init?(coder:NSCoder){nil}
    deinit {
        timer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    func configure(theme:MacBeatsAppTheme,enabled:Bool,revision:Int=5){
        let nextRevision=min(5,max(1,revision))
        if self.revision != nextRevision {self.revision=nextRevision;needsDisplay=true}
        if self.theme != theme {self.theme=theme;phase=0;lastTick=0;needsDisplay=true}
        if self.enabled != enabled {self.enabled=enabled;needsDisplay=true}
        refreshAnimationState()
    }
    /// Fixtures sample real draw paths without a clock or application activation.
    func render(at time:Double,revision:Int?=nil,element:String?=nil){
        sampleTime=max(0,time);sampledRevision=revision.map{min(5,max(1,$0))};sampledElement=element
        refreshAnimationState();needsDisplay=true
    }
    func resumeLiveMotion(){sampleTime=nil;sampledRevision=nil;sampledElement=nil;refreshAnimationState()}
    static func shouldAnimate(enabled:Bool,theme:MacBeatsAppTheme,attached:Bool,visible:Bool,windowVisible:Bool,occluded:Bool,appActive:Bool,reduceMotion:Bool,reduceTransparency:Bool)->Bool {
        enabled && theme != .original && attached && visible && windowVisible && !occluded && appActive && !reduceMotion && !reduceTransparency
    }
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();refreshAnimationState()}
    override func viewDidMoveToSuperview(){super.viewDidMoveToSuperview();refreshAnimationState()}
    override func viewDidHide(){super.viewDidHide();refreshAnimationState()}
    override func viewDidUnhide(){super.viewDidUnhide();refreshAnimationState()}
    override func layout(){super.layout();refreshAnimationState()}
    @objc private func activityChanged(){refreshAnimationState()}
    func refreshAnimationState(){
        let should = sampleTime == nil && Self.shouldAnimate(enabled:enabled,theme:theme,attached:window != nil,
            visible: !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty && bounds.width>1 && bounds.height>1,
            windowVisible:window?.isVisible == true,occluded:window?.occlusionState.contains(.visible) != true,
            appActive:NSApp.isActive,reduceMotion:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            reduceTransparency:NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
        guard should != animationRunning else{return}
        if should {
            lastTick=ProcessInfo.processInfo.systemUptime
            timer=BeatsDisplayFrameClock(view:self){[weak self] clock in
                guard let self else {clock.invalidate();return}
                self.advance()
            }
        } else {
            timer?.invalidate();timer=nil;lastTick=0
        }
    }
    private func advance(){
        // Hidden ancestors do not deliver every AppKit notification. Reconcile
        // on the next bounded tick and stop immediately rather than spinning.
        refreshAnimationState();guard animationRunning else{return}
        let now=ProcessInfo.processInfo.systemUptime
        phase += min(0.1,max(0,now-lastTick));lastTick=now;tickCount += 1;needsDisplay=true
    }
    private static func geometry(theme:MacBeatsAppTheme,size:CGSize)->(CGPoint,CGFloat) {
        switch theme {
        case .constellation: (BeatsConstellationArtwork.motionAnchor(size:size),BeatsConstellationArtwork.motionScale(size:size))
        case .visual: (BeatsVisualArtwork.motionAnchor(size:size),BeatsVisualArtwork.motionScale(size:size))
        case .spiderman: (BeatsSpidermanArtwork.motionAnchor(size:size),BeatsSpidermanArtwork.motionScale(size:size))
        case .superman: (BeatsSupermanArtwork.motionAnchor(size:size),BeatsSupermanArtwork.motionScale(size:size))
        case .blueLock: (BeatsBlueLockArtwork.motionAnchor(size:size),BeatsBlueLockArtwork.motionScale(size:size))
        case .haikyuu: (BeatsHaikyuuArtwork.motionAnchor(size:size),BeatsHaikyuuArtwork.motionScale(size:size))
        case .naruto: (BeatsNarutoArtwork.motionAnchor(size:size),BeatsNarutoArtwork.motionScale(size:size))
        case .fullmetalAlchemist: (BeatsFullmetalArtwork.motionAnchor(size:size),BeatsFullmetalArtwork.motionScale(size:size))
        default: (.init(x:size.width*0.85,y:size.height*0.32),0)
        }
    }
    /// Legacy single-anchor geometry diagnostic retained for old fixtures.
    /// Production draws four independent channels; this is not their position
    /// model. Native per-element rasters verify the actual drawing paths.
    static func sample(theme:MacBeatsAppTheme,time:Double,size:CGSize)->BeatsThemeMotionSample {
        let t=CGFloat(time), (anchor,r)=geometry(theme:theme,size:size)
        switch theme {
        case .constellation:
            let angle=t*0.13, orbit=BeatsConstellationArtwork.orbitPoint(angle)
            return .init(center:.init(x:anchor.x+orbit.x*r,y:anchor.y+orbit.y*r),rotation:angle,pulse:0.7+0.2*sin(t*0.7))
        case .spiderman:
            let u=min(size.width,size.height)
            return .init(center:.init(x:anchor.x+sin(t*0.76)*u*0.023,y:anchor.y+cos(t*0.76)*u*0.008),rotation:sin(t*0.76)*0.13,pulse:1)
        case .blueLock: return BeatsBlueLockArtwork.motionSample(time:time,size:size)
        case .haikyuu: return BeatsHaikyuuArtwork.motionSample(time:time,size:size)
        case .visual: return .init(center:anchor,rotation:t*0.23,pulse:0.7+0.2*sin(t*1.2))
        case .superman: return .init(center:anchor,rotation:0,pulse:0.7+0.2*sin(t*0.8))
        case .naruto: return .init(center:anchor,rotation:t*0.45,pulse:0.7+0.2*sin(t*0.9))
        case .fullmetalAlchemist: return .init(center:anchor,rotation:t*0.09,pulse:0.7+0.2*sin(t*0.8))
        default: return .init(center:anchor,rotation:0,pulse:0)
        }
    }
    override func draw(_ dirtyRect:NSRect){
        guard enabled,theme != .original,let context=NSGraphicsContext.current?.cgContext else{return}
        // Recent AppKit versions permit drawing beyond an NSView's frame.
        // Atmospheric paths may crop at an edge, but must never paint sidebar
        // controls or other content outside the studio's own canvas.
        context.saveGState();defer{context.restoreGState()}
        context.clip(to:bounds)
        let time = sampleTime ?? phase, revision = sampledRevision ?? revision
        BeatsThemeMotionArtwork.draw(context:context,theme:theme,size:bounds.size,
            time:time,revision:revision,element:sampledElement)
    }
}
