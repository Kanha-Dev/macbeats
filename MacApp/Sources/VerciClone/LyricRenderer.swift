import AppKit
import CoreText

/// Keep Retina canvases native-sized without allocating unbounded textures on
/// unusually large virtual displays. Geometry stays in the same proportions.
enum LyricRenderQuality {
    static let installedFontNames = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
    static func installedFont(_ name: String, size: CGFloat) -> NSFont? {
        let aliases = ["Helvetica Neue": "HelveticaNeue-Bold", "Avenir Next": "AvenirNext-DemiBold", "Futura": "Futura-Medium", "Didot": "Didot", "Georgia": "Georgia-Bold"]
        let resolved = installedFontNames.contains(name) ? name : (aliases[name] ?? name)
        guard installedFontNames.contains(resolved) else { return nil }
        return NSFont(name: resolved, size: size)
    }
    static func scale(_ value: CGFloat) -> CGFloat { value.isFinite ? min(4, max(1, value)) : 1 }
    static func pixelSize(bounds: CGSize, scale: CGFloat) -> CGSize {
        let width = max(1, bounds.width * Self.scale(scale))
        let height = max(1, bounds.height * Self.scale(scale))
        let limit = min(1, min(8192 / max(width, height), sqrt(24_000_000 / (width * height))))
        return CGSize(width: max(1, (width * limit).rounded(.down)), height: max(1, (height * limit).rounded(.down)))
    }
}

/// Presentation-only lyric focus. Font metrics, scene artwork and ordinary
/// placement remain owned by their existing recipes.
struct LyricFocusReference: Equatable {
    var canvas: CGRect
    var ordinary: CGRect
    var preferred: CGRect
    var safe: CGRect
    var progress: Double
    func localY(_ fraction: CGFloat, in viewport: CGRect, clearance: CGFloat) -> CGFloat {
        let legacy = viewport.height * fraction
        guard progress.isFinite, progress > 0,
            [canvas.minY, canvas.height, ordinary.minY, ordinary.height, preferred.minY, preferred.height, safe.minY, safe.height,
             viewport.minY, viewport.height, fraction, clearance].allSatisfy(\.isFinite),
            canvas.height > 1, safe.height > 1 else { return legacy }
        let padding = min(max(0, clearance), safe.height * 0.45)
        let desired = min(safe.maxY - padding, max(safe.minY + padding, preferred.minY + preferred.height * fraction))
        let start = ordinary.minY + ordinary.height * fraction
        let p = CGFloat(min(1, max(0, progress)))
        return start + (desired - start) * p - viewport.minY
    }
}

enum LyricVisualStyle: String, CaseIterable, Codable, Sendable {
    case ship = "Ship"
    case fisheye = "Fisheye"
    case fisheyeVisual = "Fisheye Visual"
    case visual = "Visual"
    case constellation = "Constellation"
    case orbit = "Orbit"
    case cascade = "Cascade"
    case ripple = "Ripple"
    case spotlight = "Spotlight"
    case ribbon = "Ribbon"
    case divideInk = "Divide Ink"
    case sunflower = "Sunflower"
    case spiderVerse = "Spider-Verse"
    case sharks = "Sharks"
    case stackedType = "Stacked Type"
    case waveform = "Waveform"
    case simple = "Simple"
    case afterHours = "After Hours"
    case punkRocker = "Punk Rocker"
    case moonwalk = "Michael Jackson"
    case blueLock = "Blue Lock"
    case alchemy = "Fullmetal Alchemist"
    case shinobi = "Naruto"
    case haikyuu = "Haikyuu"
    case jjk = "JJK"

    /// Retired cases remain addressable for saved reference fixtures and stable
    /// renderer slots, but do not appear in any user-facing style picker.
    static var allCases: [Self] {
        [.simple, .ship, .fisheyeVisual, .visual, .constellation, .spotlight, .ribbon,
         .divideInk, .sharks, .moonwalk, .sunflower, .spiderVerse, .punkRocker,
         .haikyuu, .blueLock, .shinobi, .alchemy]
    }

    /// Retire old treatments without losing the user's chosen style slot.
    init?(rawValue: String) {
        switch rawValue {
        case "Ship": self = .ship
        case "Fisheye": self = .visual
        case "Fisheye Visual": self = .fisheyeVisual
        case "Visual": self = .visual
        case "Constellation": self = .constellation
        case "Orbit": self = .constellation
        case "Cascade": self = .ribbon
        case "Ripple": self = .ribbon
        case "Spotlight": self = .spotlight
        case "Ribbon": self = .ribbon
        case "Divide Ink": self = .divideInk
        case "Sunflower", "Cutout": self = .sunflower
        case "Spider-Verse", "Neon Sign": self = .spiderVerse
        case "Sharks", "Cinema": self = .sharks
        case "Stacked Type": self = .punkRocker
        case "Waveform": self = .moonwalk
        case "Simple": self = .simple
        case "After Hours": self = .shinobi
        case "Punk Rocker": self = .punkRocker
        case "Michael Jackson": self = .moonwalk
        case "Blue Lock": self = .blueLock
        case "Fullmetal Alchemist": self = .alchemy
        case "Naruto": self = .shinobi
        case "Haikyuu": self = .haikyuu
        case "JJK": self = .visual
        default: return nil
        }
    }

    var rendererIndex: Int {
        switch self {
        case .ship: return 0
        case .fisheye: return 1
        case .fisheyeVisual: return 2
        case .visual: return 3
        case .constellation: return 4
        case .orbit: return 5
        case .cascade: return 6
        case .ripple: return 7
        case .spotlight: return 8
        case .ribbon: return 9
        case .divideInk: return 10
        case .sunflower: return 11
        case .spiderVerse: return 12
        case .sharks: return 13
        case .stackedType: return 14
        case .waveform: return 15
        case .simple: return 16
        case .afterHours: return 17
        case .punkRocker: return 18
        case .moonwalk: return 19
        case .blueLock: return 20
        case .alchemy: return 21
        case .shinobi: return 22
        case .haikyuu: return 23
        case .jjk: return 24
        }
    }

    var hasExpressiveRefinement: Bool { [.spiderVerse,.punkRocker,.blueLock,.alchemy,.moonwalk].contains(self) }

    var includesSymbols: Bool { self == .fisheyeVisual || self == .visual }
    var usesNativeScene: Bool { rendererIndex >= 4 }
    var usesEditorialScene: Bool { rendererIndex >= 10 }
}

struct RenderedWord: Equatable, Sendable {
    var text: String
    var symbol: String?
    var lineID: Int

    init(text: String, symbol: String? = nil, lineID: Int = 0) {
        self.text = text
        self.symbol = symbol
        self.lineID = lineID
    }
}

/// The retained Blue Lock treatment. Older saved alternatives decode to this
/// final design without changing the user's style, cue clock or preferences.
enum BlueLockDesign: String, CaseIterable, Codable, Sendable {
    case egoStrike = "Ego Strike"

    var detail: String { "The full treatment: bold type, energy and impact" }
    var symbol: String { "soccerball" }
    var typefaceName: String { "HelveticaNeue-CondensedBlack" }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .egoStrike
    }
}

struct LyricRenderState {
    var words: [RenderedWord]
    var activeIndex: Int
    var progress: Double
    var style: LyricVisualStyle
    var primary: NSColor
    var highlight: NSColor
    var secondary: NSColor
    var opacity: Double
    var fontScale: Double
    var fontName: String
    /// Full display in logical points when a smaller region should reflow text
    /// without changing its base size. Zero preserves the original canvas sizing.
    var typographyReferenceSize: CGSize
    var energy: Double
    var bass: Double
    var beat: Double
    var playbackTime: Double
    var animationIntensity: Double
    var playing: Bool
    /// Internal reproducible design review stages. Production always defaults to5.
    var designIteration: Int
    /// Cumulative art-direction passes for the four expressive scenes. Kept
    /// separate from the original five-stage reference suite and wire contract.
    var styleRefinement: Int
    /// Three cumulative layout/motion review passes, independent of art detail.
    var compositionIteration: Int
    /// Version1.12 scene/actor refinements; legacy art/layout stages stay intact.
    var sceneRefinement: Int
    /// Version1.13 word-aware brush and character art. Kept independent from
    /// previous scene captures so their reviewed baselines remain reproducible.
    var wordArtRefinement: Int
    var expandedContext: Bool
    var isUntimed: Bool
    /// Music symbols never claim an active cue. A short presentation-only hold
    /// keeps the completed word's scene without extending its source timestamp.
    var isLyricRest = false
    var isCueEndHold = false
    var hasPresentedCue: Bool { !isLyricRest && words.indices.contains(activeIndex) }
    var hasActiveCue: Bool { !isCueEndHold && hasPresentedCue }
    /// Opaque light paper requires dark canvas ink; local paint/paper materials
    /// still choose their own contrasting letter colors.
    var lightBackground: Bool
    var blueLockDesign: BlueLockDesign = .egoStrike
    /// A monotonic visual anchor lets display-linked sampling interpolate cues
    /// independently of the lower-frequency player/source polling cadence.
    var visualStarts: [Double] = []
    var visualEnds: [Double] = []
    var visualPosition: Double = 0
    var visualSampledUptime: TimeInterval = 0
    var visualPlaybackRate: Double = 1

    init(words: [RenderedWord], activeIndex: Int, progress: Double = 0,
         style: LyricVisualStyle = .fisheyeVisual,
         primary: NSColor = NSColor(srgbRed: 0.78, green: 0.50, blue: 0.59, alpha: 1),
         highlight: NSColor = NSColor(srgbRed: 0.71, green: 0.28, blue: 0.42, alpha: 1),
         secondary: NSColor = NSColor(srgbRed: 0.77, green: 0.50, blue: 0.59, alpha: 1),
         opacity: Double = 1, fontScale: Double = 1, fontName: String = "SF Pro",
         energy: Double = 0, bass: Double = 0, beat: Double = 0, playbackTime: Double = 0,
         animationIntensity: Double = 1, playing: Bool = true,
         typographyReferenceSize: CGSize = .zero, designIteration: Int = 5, styleRefinement: Int = 10, compositionIteration: Int = 3, sceneRefinement: Int = 10, wordArtRefinement: Int = 10, expandedContext: Bool = false, isUntimed: Bool = false, lightBackground: Bool = false) {
        self.words = words
        self.activeIndex = activeIndex
        self.progress = progress
        self.style = style
        self.primary = primary
        self.highlight = highlight
        self.secondary = secondary
        self.opacity = opacity
        self.fontScale = fontScale
        self.fontName = fontName
        self.typographyReferenceSize = typographyReferenceSize
        self.energy = energy; self.bass = bass; self.beat = beat
        self.playbackTime = playbackTime; self.animationIntensity = animationIntensity
        self.playing = playing
        self.designIteration = min(5, max(1, designIteration))
        self.styleRefinement = min(10, max(1, styleRefinement))
        self.compositionIteration = min(3, max(1, compositionIteration))
        self.sceneRefinement = min(10,max(1,sceneRefinement))
        self.wordArtRefinement = min(10,max(1,wordArtRefinement))
        self.expandedContext = expandedContext
        self.isUntimed = isUntimed
        self.lightBackground = lightBackground
    }

    func typographySize(fallback: CGSize) -> CGSize {
        let size = typographyReferenceSize
        return size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0 ? size : fallback
    }
    var hasTypographyReference: Bool {
        typographyReferenceSize.width.isFinite && typographyReferenceSize.height.isFinite &&
            typographyReferenceSize.width > 0 && typographyReferenceSize.height > 0
    }

    static let musicRestWords = [RenderedWord(text: "♫", lineID: -1), RenderedWord(text: "♪", lineID: -1)]
    static let lyricRestHoldDuration: TimeInterval = 2

    /// Apply presentation policy after sampling the immutable source timeline.
    /// The end pose can remain visible, but it never becomes a source-active cue.
    func presentingTimedLyrics(at position: Double, anchor: Int?, start: Double = 0, end: Double = 0) -> Self {
        var result = self
        result.isCueEndHold = false
        if isUntimed { result.isLyricRest = false; return result }
        guard position.isFinite else { return result }
        result.playbackTime = position
        guard let anchor, words.indices.contains(anchor), start.isFinite, end.isFinite,
              end > start, position >= start,
              position - end < Self.lyricRestHoldDuration else {
            result.words = Self.musicRestWords; result.activeIndex = 0
            result.progress = 0; result.isLyricRest = true
            result.visualStarts = []; result.visualEnds = []
            return result
        }
        result.activeIndex = anchor
        result.isLyricRest = false
        result.isCueEndHold = position >= end
        result.progress = result.isCueEndHold ? 1 : min(1, max(0, (position - start) / max(0.01, end - start)))
        return result
    }
}

/// One finite outgoing typography bank, plus lightweight authored vector marks.
/// The owner samples this on its existing display link; no timer or glyph
/// raster is created here. Ordinary word/style transitions do not use this path.
@MainActor private final class LyricRestHandoff {
    let root = CALayer()
    private let bank = CALayer(), ink = CALayer(), backdrop = CALayer(), moving = CALayer(), clip = CAShapeLayer(), viewportClip = CAShapeLayer()
    private var marks: [CAShapeLayer] = []
    private(set) var style: LyricVisualStyle = .simple
    private(set) var toMusic = true
    private(set) var start = 0.0, duration = 0.0, progress = 1.0, incomingAlpha = 1.0, outgoingAlpha = 0.0
    private(set) var reduced = false
    private var viewport = CGRect.zero, focus = CGPoint.zero, unit: CGFloat = 1
    private var density: CGFloat = 2
    var active: Bool { !root.isHidden }
    var focusPoint: CGPoint {focus}
    static func recipe(_ style: LyricVisualStyle) -> (String, Double) {
        switch style {
        case .simple: return ("QuietUnderline",0.42)
        case .ship: return ("WakeRoll",0.52)
        case .fisheyeVisual,.fisheye: return ("LensPinch",0.46)
        case .visual: return ("PrismBurst",0.48)
        case .constellation: return ("StarScatter",0.58)
        case .spotlight: return ("BeamLift",0.46)
        case .ribbon: return ("SilkFold",0.54)
        case .divideInk: return ("BrushSweep",0.56)
        case .sharks: return ("FinWake",0.52)
        case .moonwalk: return ("MarqueeStep",0.50)
        case .sunflower: return ("PetalTurn",0.50)
        case .spiderVerse: return ("WebRelease",0.56)
        case .punkRocker: return ("HopeTear",0.52)
        case .haikyuu: return ("SpikeArc",0.50)
        case .blueLock: return ("EgoKick",0.46)
        case .shinobi: return ("SmokeSeal",0.60)
        case .alchemy: return ("AlchemyGate",0.60)
        default: return ("QuietUnderline",0.42)
        }
    }
    init() { root.isHidden=true;root.zPosition=9999;root.addSublayer(backdrop);root.addSublayer(moving);moving.addSublayer(bank);moving.addSublayer(ink) }
    func begin(_ outgoing: CALayer, staticBackdrop: CALayer?, style: LyricVisualStyle, toMusic: Bool, canvas: CGRect, viewport: CGRect, focus: CGPoint, primary: NSColor, secondary: NSColor, reduced: Bool, density: CGFloat, now: Double) {
        finish();self.style=style;self.toMusic=toMusic;self.viewport=viewport;self.focus=focus;self.reduced=reduced
        self.unit=max(0.5,min(viewport.width,viewport.height)/700)
        self.density=max(1,density)
        root.frame=canvas;bank.anchorPoint = .zero;bank.position = .zero;bank.bounds=canvas
        ink.anchorPoint = .zero;ink.position = .zero;ink.bounds=canvas
        backdrop.frame=canvas;moving.frame=canvas
        if let staticBackdrop {backdrop.addSublayer(staticBackdrop)}
        clip.frame=canvas;clip.fillColor=NSColor.white.cgColor;viewportClip.frame=canvas;viewportClip.path=CGPath(rect:viewport,transform:nil);viewportClip.fillColor=NSColor.white.cgColor;moving.mask=viewportClip
        bank.addSublayer(outgoing);root.isHidden=false;root.zPosition=toMusic ? 9999:-1
        start=now;duration=reduced ? 0.14:(toMusic ? Self.recipe(style).1:0.30)
        if !reduced { buildMarks(primary:primary,secondary:secondary) }
        _ = sample(at:now)
    }
    func finish() {
        root.isHidden=true;root.mask=nil;moving.mask=nil;backdrop.sublayers?.forEach{$0.removeFromSuperlayer()};bank.sublayers?.forEach{$0.removeFromSuperlayer()};bank.mask=nil;bank.transform=CATransform3DIdentity
        marks.forEach{$0.removeFromSuperlayer()};marks.removeAll(keepingCapacity:true);ink.opacity=0
        ink.transform=CATransform3DIdentity;ink.sublayerTransform=CATransform3DIdentity;clip.path=nil
        incomingAlpha=1;outgoingAlpha=0;progress=1
    }
    private func line(_ path: CGPath, color: NSColor, width: CGFloat=1.7, fill: Bool=false) {
        let layer=CAShapeLayer();layer.path=path;layer.strokeColor=color.cgColor;layer.fillColor=fill ? color.withAlphaComponent(0.16).cgColor:nil
        layer.lineWidth=width*unit;layer.lineCap = .round;layer.lineJoin = .round;layer.contentsScale=density;ink.addSublayer(layer);marks.append(layer)
    }
    private func path(_ points: [CGPoint], closed: Bool=false) -> CGPath {
        let p=CGMutablePath();if let first=points.first {p.move(to:first);for v in points.dropFirst(){p.addLine(to:v)};if closed{p.closeSubpath()}};return p
    }
    private func buildMarks(primary: NSColor, secondary: NSColor) {
        let c=focus,u=unit,r=54*u
        func p(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:c.x+x*u,y:c.y+y*u)}
        switch style {
        case .simple:
            line(path([p(-34,-24),p(34,-24)]),color:primary,width:1)
        case .ship:
            for row in 0..<3 {let q=CGMutablePath();q.move(to:p(-85,CGFloat(row)*9-28));q.addCurve(to:p(85,CGFloat(row)*9-28),control1:p(-30,CGFloat(row)*9-11),control2:p(28,CGFloat(row)*9-44));line(q,color:row==1 ? primary:secondary)}
        case .fisheyeVisual,.fisheye:
            line(CGPath(ellipseIn:CGRect(x:c.x-r*1.4,y:c.y-r*0.55,width:r*2.8,height:r*1.1),transform:nil),color:primary)
            line(CGPath(ellipseIn:CGRect(x:c.x-r*0.6,y:c.y-r,width:r*1.2,height:r*2),transform:nil),color:secondary,width:1)
        case .visual:
            for i in 0..<5 {let a=CGFloat(i)*(.pi*2/5);let center=CGPoint(x:c.x+cos(a)*r,y:c.y+sin(a)*r);line(path([CGPoint(x:center.x-8*u,y:center.y-8*u),CGPoint(x:center.x+8*u,y:center.y-8*u),CGPoint(x:center.x+8*u,y:center.y+8*u),CGPoint(x:center.x-8*u,y:center.y+8*u)],closed:true),color:i%2==0 ? primary:secondary,fill:true)}
        case .constellation:
            let points=[p(-85,26),p(-44,-25),p(4,17),p(48,-13),p(88,28)]
            line(path(points),color:secondary,width:0.8)
            for point in points {line(path([CGPoint(x:point.x-5*u,y:point.y),CGPoint(x:point.x,y:point.y+8*u),CGPoint(x:point.x+5*u,y:point.y),CGPoint(x:point.x,y:point.y-8*u)],closed:true),color:primary,fill:true)}
        case .spotlight:
            line(path([p(-50,58),p(-88,-42),p(88,-42),p(50,58)],closed:true),color:primary,fill:true)
            line(path([p(-66,-34),p(66,-34)]),color:secondary,width:3)
        case .ribbon:
            let q=CGMutablePath();q.move(to:p(-90,-22));q.addCurve(to:p(90,20),control1:p(-28,60),control2:p(20,-60));line(q,color:primary,width:7)
            let fold=CGMutablePath();fold.move(to:p(-60,-36));fold.addCurve(to:p(62,34),control1:p(-10,20),control2:p(8,-20));line(fold,color:secondary,width:1)
        case .divideInk:
            let q=CGMutablePath();q.move(to:p(-102,-20));q.addCurve(to:p(102,20),control1:p(-45,-7),control2:p(42,7));line(q,color:primary,width:17)
            for i in 0..<4{line(path([p(CGFloat(i)*19-27,-27),p(CGFloat(i)*19-20,27)]),color:secondary,width:1)}
        case .sharks:
            line(path([p(-28,-12),p(0,42),p(22,-12),p(62,-22),p(-68,-22)],closed:true),color:primary,fill:true)
            let q=CGMutablePath();q.move(to:p(-96,-29));q.addCurve(to:p(96,-29),control1:p(-30,-10),control2:p(30,-44));line(q,color:secondary)
        case .moonwalk:
            line(CGPath(roundedRect:CGRect(x:c.x-92*u,y:c.y-36*u,width:184*u,height:72*u),cornerWidth:8*u,cornerHeight:8*u,transform:nil),color:primary,width:1.2)
            for i in 0..<7 {let x=CGFloat(i)*26-78;line(CGPath(ellipseIn:CGRect(x:c.x+x*u-2*u,y:c.y-39*u,width:4*u,height:4*u),transform:nil),color:i%2==0 ? primary:secondary,fill:true)}
        case .sunflower:
            for i in 0..<6 {let a=CGFloat(i)*(.pi/3),x=c.x+cos(a)*r*0.7,y=c.y+sin(a)*r*0.7;line(CGPath(ellipseIn:CGRect(x:x-10*u,y:y-22*u,width:20*u,height:44*u),transform:nil),color:i%2==0 ? primary:secondary,fill:true)}
        case .spiderVerse:
            for i in 0..<7 {let a=CGFloat(i)*(.pi*2/7);line(path([c,CGPoint(x:c.x+cos(a)*r*1.3,y:c.y+sin(a)*r*0.8)]),color:primary,width:0.9)}
            for k in 1...2 {let q=CGMutablePath();for i in 0...7{let a=CGFloat(i)*(.pi*2/7),point=CGPoint(x:c.x+cos(a)*r*CGFloat(k)*0.55,y:c.y+sin(a)*r*CGFloat(k)*0.34);if i==0{q.move(to:point)}else{q.addLine(to:point)}};line(q,color:secondary,width:0.7)}
        case .punkRocker:
            line(path([p(-80,34),p(-36,17),p(-22,30),p(-5,6),p(12,23),p(29,0),p(77,-28)]),color:primary,width:4)
            let cape=CGMutablePath();cape.move(to:p(-76,40));cape.addCurve(to:p(-56,-36),control1:p(-112,21),control2:p(-22,-4));cape.addCurve(to:p(-96,-27),control1:p(-70,-14),control2:p(-106,-11));cape.closeSubpath();line(cape,color:secondary,fill:true)
        case .haikyuu:
            let q=CGMutablePath();q.move(to:p(-70,70));q.addQuadCurve(to:p(76,-38),control:p(32,92));line(q,color:primary,width:2)
            line(CGPath(ellipseIn:CGRect(x:c.x-11*u,y:c.y-11*u,width:22*u,height:22*u),transform:nil),color:secondary,width:2)
            line(path([p(55,-20),p(77,-38),p(54,-48),p(76,-38),p(91,-23)]),color:primary,width:2)
        case .blueLock:
            let q=CGMutablePath();q.move(to:p(-88,-20));q.addQuadCurve(to:p(92,28),control:p(-2,-68));line(q,color:secondary,width:2)
            line(CGPath(ellipseIn:CGRect(x:c.x-14*u,y:c.y-14*u,width:28*u,height:28*u),transform:nil),color:primary,width:2)
            var points:[CGPoint]=[];for i in 0..<5{let a=CGFloat(i)*(.pi*2/5) + .pi/2;points.append(CGPoint(x:c.x+cos(a)*6*u,y:c.y+sin(a)*6*u))};line(path(points,closed:true),color:secondary,fill:true)
        case .shinobi:
            let q=CGMutablePath();for i in 0...80{let a=CGFloat(i)/80 * .pi*4,radius=CGFloat(i)/80*r;if i==0{q.move(to:c)}else{q.addLine(to:CGPoint(x:c.x+cos(a)*radius,y:c.y+sin(a)*radius))}};line(q,color:primary,width:2)
            line(path([p(-70,-16),p(-54,16),p(-70,48),p(-86,16)],closed:true),color:secondary,width:1)
        case .alchemy:
            for k in 0..<2 {let radius=r*(k==0 ? 1:0.76);line(CGPath(ellipseIn:CGRect(x:c.x-radius,y:c.y-radius,width:radius*2,height:radius*2),transform:nil),color:k==0 ? primary:secondary,width:1.5)}
            let a=(0..<3).map{i -> CGPoint in let angle=CGFloat(i)*(.pi*2/3) + .pi/2;return CGPoint(x:c.x+cos(angle)*r*0.94,y:c.y+sin(angle)*r*0.94)};line(path(a,closed:true),color:primary,width:1)
        default: break
        }
    }
    @discardableResult func sample(at now: Double) -> Double {
        guard active else {return 1}
        let p=max(0,min(1,(now-start)/max(0.001,duration))),e=p*p*(3-2*p),pulse=sin(.pi*p),w=viewport.width,h=viewport.height
        progress=p;incomingAlpha=toMusic ? e:1;outgoingAlpha=toMusic ? 1-e:(1-e)*0.86
        var x:CGFloat=0,y:CGFloat=0,sx:CGFloat=1,sy:CGFloat=1,a:CGFloat=0
        if !reduced {
            let t=CGFloat(e),b=CGFloat(pulse),sign:CGFloat=toMusic ? 1:-1
            switch style {
            case .simple: y = -4*unit*t
            case .ship: x=w*0.07*t;y=h*(0.02*b-0.04*t);a = -0.045*t;sx=1-0.1*t;sy=1-0.04*t
            case .fisheyeVisual,.fisheye: sx=1-0.36*t;sy=1+0.2*t;a=0.015*b
            case .visual: sx=1+0.1*b-0.1*t;sy=sx;y=24*unit*b-8*unit*t;a=0.08*b
            case .constellation: sx=1-0.45*t;sy=sx;a=0.1*t
            case .spotlight: sy=1-0.55*t;y=h*0.04*t
            case .ribbon: sy=1-0.35*t;a = -0.12*b;x=w*0.03*t;y=h*0.015*sin(CGFloat(p)*2 * .pi)
            case .divideInk: x=w*0.04*t;sy=1-0.08*t
            case .sharks: x = -w*0.10*t;y = -h*0.04*b;a=0.035*b
            case .moonwalk: x=sin(CGFloat(p)*2 * .pi)*14*unit;y=sin(CGFloat(p)*4 * .pi)*5*unit;sy=1-0.1*t;a = -0.025*b
            case .sunflower: a=0.18*t;sx=1-0.22*t;sy=sx;x = -w*0.03*t;y=h*0.04*t
            case .spiderVerse: x=w*0.055*b;y=h*0.03*b;a=0.12*t
            case .punkRocker: a = -0.10*b;sx=1+0.05*b;sy=1-0.16*t;x=w*0.035*t
            case .haikyuu: y=h*(0.04*b-0.08*t);x=w*0.025*b;sy=1-0.15*b;a=0.10*t
            case .blueLock: x=w*(-0.018*b+0.09*t*t*t);y = -h*0.018*b;a = -0.08*t;sx=1-0.12*t;sy=1-0.08*t
            case .shinobi: a=0.25*t;sx=1-0.32*t;sy=sx;y=h*0.03*t
            case .alchemy: a = -0.16*t;sx=1-0.28*t;sy=sx
            default: break
            }
            x*=sign;y*=sign;a*=sign
        }
        CATransaction.begin();CATransaction.setDisableActions(true)
        var transform=CATransform3DMakeTranslation(focus.x+x,focus.y+y,0)
        transform=CATransform3DRotate(transform,a,0,0,1);transform=CATransform3DScale(transform,sx,sy,1);transform=CATransform3DTranslate(transform,-focus.x,-focus.y,0)
        bank.transform=transform;bank.opacity=Float(outgoingAlpha);backdrop.opacity=Float(outgoingAlpha);ink.opacity=Float(reduced ? 0:pulse*0.68)
        for (i,mark) in marks.enumerated(){mark.strokeEnd=CGFloat(min(1,p*1.8));mark.opacity=Float(0.55+0.45*sin(.pi*min(1,p+Double(i)*0.025)))}
        if !reduced && [.divideInk,.punkRocker].contains(style) {
            let r=viewport.insetBy(dx:-viewport.width*0.15,dy:-viewport.height*0.3),edge=r.minX+r.width*CGFloat(e)
            let cut=CGMutablePath();cut.move(to:CGPoint(x:edge,y:r.minY));for i in 1...12{cut.addLine(to:CGPoint(x:edge+CGFloat(i%2==0 ? 5:-5)*unit,y:r.minY+r.height*CGFloat(i)/12))};cut.addLine(to:CGPoint(x:r.maxX,y:r.maxY));cut.addLine(to:CGPoint(x:r.maxX,y:r.minY));cut.closeSubpath();clip.path=cut;bank.mask=clip
        }
        if !reduced && style == .alchemy {let radius=max(root.bounds.width,root.bounds.height)*(1-CGFloat(e)*0.82);clip.path=CGPath(ellipseIn:CGRect(x:focus.x-radius,y:focus.y-radius,width:radius*2,height:radius*2),transform:nil);bank.mask=clip}
        if !reduced && [.haikyuu,.blueLock].contains(style),marks.count>1 {
            let v=CGFloat(e),dx=(style == .blueLock ? -70+150*v:-56+124*v)*unit,dy=(style == .blueLock ? -16+36*v:50-84*v+24*CGFloat(pulse))*unit
            marks[1].setAffineTransform(CGAffineTransform(translationX:dx,y:dy));if style == .blueLock,marks.count>2{marks[2].setAffineTransform(CGAffineTransform(translationX:dx,y:dy))}
        }
        if !reduced && style == .constellation {var gather=CATransform3DMakeTranslation(focus.x,focus.y,0);gather=CATransform3DScale(gather,1-CGFloat(e)*0.35,1-CGFloat(e)*0.35,1);ink.transform=CATransform3DTranslate(gather,-focus.x,-focus.y,0)}
        CATransaction.commit()
        if p>=1 {finish();return 1};return incomingAlpha
    }
    #if MAC_BEATS_RENDER_FIXTURE
    var inkPoseFixture: CATransform3D {ink.transform}
    var inkSublayerPoseFixture: CATransform3D {ink.sublayerTransform}
    func typographySnapshotFixture(width: Int,height: Int)->CGImage? {
        guard width>0,height>0,let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{return nil}
        c.scaleBy(x:CGFloat(width)/max(1,root.bounds.width),y:CGFloat(height)/max(1,root.bounds.height));root.render(in:c);return c.makeImage()
    }
    #endif
}

/// Transparent, mouse-through lyric canvas. The native menu and music bridge
/// supply state; this view owns text layout, word transitions, and the lens.
@MainActor
final class LyricRendererView: NSView {
    private let metalView: RuntimeMetalView
    private let constellationView: ConstellationRendererView
    private let expressiveMotifs = LyricMotifScene()
    private var motifPhase = 0.0, motifReceipt = 0.0
    private var state = LyricRenderState(words: [], activeIndex: -1)
    private var sourceState = LyricRenderState(words: [], activeIndex: -1)
    private var hasPaintedCue = false
    private var presentationViewport: NSRect?
    private var focusReference: LyricFocusReference?
    private var presentationExpandedContext: Bool?
    private var priorState: LyricRenderState?
    private var lastRasterSize = NSSize.zero
    private var lastRasterPixels = CGSize.zero
    private var lastRasterWasReference = false
    private var displayScaleOverride: CGFloat?
    private(set) weak var renderingScreen: NSScreen?
    private var displayBitmap: CGContext?
    private var bitmapAllocations = 0
    private var lastComposedLayouts: [WordLayout] = []
    private var lastComposedCanvas = CGSize.zero
    private var transitionSourceLayouts: [WordLayout]?
    private var transitionSourceCanvas = CGSize.zero
    private var currentLensCenter = 0.445
    private var transitionSourceLensCenter: Double?
    private var lastRasterMs = 0.0, recentMaxRasterMs = 0.0
    private var lastTransitionGapMs = 0.0, recentMaxTransitionGapMs = 0.0
    private var lastRasterCompleted = 0.0, measurementWindow = 0.0
    private var recentRasterCount = 0
    private var dirty = true
    private var transitionStart = 0.0
    private let transitionDuration = 0.24
    nonisolated(unsafe) private var timer: BeatsDisplayFrameClock?
    private var rasterClockRunning = false
    private var externalFrameDriving = false
    private var visualCueAdvances = 0, visualProgressSamples = 0, expiredVisualAnchorFreezes = 0
    private var symbolCache: [String: NSImage] = [:]
    private struct FontKey: Hashable { var name: String; var size: CGFloat }
    private struct ShapedLineKey: Hashable {
        var text: String; var font: String; var size: CGFloat; var kern: CGFloat
    }
    private struct SymbolImageKey: Hashable { var name: String; var width: CGFloat; var height: CGFloat; var reference: Bool; var canonical: Bool }
    private var exactFonts: [FontKey: NSFont] = [:]
    private var shapedLines: [ShapedLineKey: (line: CTLine, bounds: CGRect)] = [:]
    private var symbolImages: [SymbolImageKey: CGImage] = [:]
    private var symbolImageBytes = 0
    private var shapedLineBuilds = 0, shapedLineHits = 0, symbolImageBuilds = 0, symbolImageHits = 0
    private var renderingEnabled = true
    private var renderingActive = false
    private let styleTransition = CALayer()
    private let restHandoff = LyricRestHandoff()
    private var restIncomingAlpha = 1.0, restCaptures = 0, restNativeCaptures = 0, restBitmapCaptures = 0, restCaptureMs = 0.0, restMaxCaptureMs = 0.0, restRetirements = 0
    private var restOutgoingIsMusic = false
    private let motifPresentation = CALayer()
    private var styleTransitionGeneration=0,styleHandoffCaptures=0,styleHandoffReuses=0,styleBitmapCaptures=0,styleVectorRebases=0,styleChainRebases=0
    private var styleHandoffDeadline=0.0,styleHandoffLastMs=0.0,styleHandoffStart=0.0,styleHandoffDuration=0.38,styleIncomingAlpha=1.0

    override init(frame frameRect: NSRect) {
        metalView = RuntimeMetalView(frame: NSRect(origin: .zero, size: frameRect.size))
        constellationView = ConstellationRendererView(frame: NSRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        metalView = RuntimeMetalView(frame: .zero)
        constellationView = ConstellationRendererView(frame: .zero)
        super.init(coder: coder)
        setup()
    }
    deinit { timer?.invalidate(); NotificationCenter.default.removeObserver(self) }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
        layer?.insertSublayer(motifPresentation, at: 0)
        motifPresentation.addSublayer(expressiveMotifs.root)
        metalView.autoresizingMask = [.width, .height]
        addSubview(metalView)
        constellationView.autoresizingMask = [.width, .height]
        constellationView.isHidden = true
        // One parent display callback samples the cue, native typography and
        // artwork together. Standalone native scenes retain their own clock.
        constellationView.setExternalFrameDriving(true)
        addSubview(constellationView)
        styleTransition.frame = bounds
        styleTransition.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        styleTransition.zPosition = 10000
        styleTransition.isHidden = true
        layer?.addSublayer(styleTransition)
        layer?.addSublayer(restHandoff.root)
        let ticker = BeatsDisplayFrameClock(view: self, paused: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.renderFrame()
        }
        timer = ticker
        metalView.setAnimationEnabled(false)
        ticker.fireDate = .distantFuture
        synchronizeDisplayScale()
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        synchronizeDisplayScale()
        updateVisibility()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        synchronizeDisplayScale()
    }

    /// Lock-space windows can report the wrong backing scale. Their controller
    /// can supply the owning NSScreen's scale explicitly, independently of size.
    /// The secure-space window can report a different public screen. Its
    /// canonical physical surface supplies refresh and scale independently.
    func setRenderingScreen(_ screen: NSScreen) {
        renderingScreen = screen; timer?.setScreenOverride(screen)
        metalView.setRenderingScreen(screen); constellationView.setRenderingScreen(screen)
    }
    func setDisplayScale(_ scale: CGFloat) {
        let next = LyricRenderQuality.scale(scale)
        guard displayScaleOverride != next else { return }
        finishRestHandoff()
        displayScaleOverride = next
        synchronizeDisplayScale()
    }

    private var displayScale: CGFloat {
        displayScaleOverride ?? LyricRenderQuality.scale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
    }
    private var displayPixelSize: CGSize { LyricRenderQuality.pixelSize(bounds: bounds.size, scale: displayScale) }
    private var contentViewport: NSRect { presentationViewport ?? bounds }
    private var sourceOversampling: CGFloat { state.style == .fisheye || state.style == .fisheyeVisual ? 1.35 : state.style == .ship ? 1.12 : 1 }
    private var sourcePixelSize: CGSize { LyricRenderQuality.pixelSize(bounds: bounds.size, scale: displayScale * sourceOversampling) }
    /// The view and its drawable remain one full-display canvas. A logical
    /// viewport moves/reflows the retained scene without magnifying its pixels.
    func setPresentationViewport(_ rect: NSRect?, expandedContext: Bool? = nil, focusReference: LyricFocusReference? = nil) {
        let next = rect.map { $0.standardized.intersection(bounds) }
        guard next == nil || (next!.width.isFinite && next!.height.isFinite && next!.width > 1 && next!.height > 1) else { return }
        let geometryChanged = next != presentationViewport
        let contextChanged = expandedContext != presentationExpandedContext
        let nextFocus = focusReference.flatMap { $0.progress > 0 ? $0 : nil }
        let focusChanged = nextFocus != self.focusReference
        guard geometryChanged || contextChanged || focusChanged else { return }
        if restHandoff.active { finishRestHandoff() }
        presentationViewport = next; presentationExpandedContext = expandedContext; self.focusReference = nextFocus
        constellationView.setPresentationViewport(next, focusReference: nextFocus, updateScene: state.style.usesNativeScene && !contextChanged)
        if contextChanged { dirty = true; update(sourceState) }
        else if state.style.usesNativeScene {
            // setPresentationViewport already updated the retained native
            // scene. Do not immediately run the same layout/configuration a
            // second time through renderFrame(). The regular visible clock
            // updates decorative paths; this tick only moves their container.
            dirty = false
            CATransaction.begin(); CATransaction.setDisableActions(true)
            expressiveMotifs.root.frame = contentViewport
            CATransaction.commit()
        } else {
            dirty = true
            let pixels = sourcePixelSize
            let hasCurrentRaster = displayBitmap.map { $0.width == Int(pixels.width) && $0.height == Int(pixels.height) } ?? false
            // A running display clock owns live raster painting. Geometry
            // bursts replace its next target; first/stopped/external frames
            // and reference-to-display restoration still paint synchronously.
            let clockOwnsPaint = rasterClockRunning && !externalFrameDriving && timer?.isRunning == true
            if !clockOwnsPaint || !hasCurrentRaster || lastRasterSize != bounds.size ||
                lastRasterPixels != pixels || lastRasterWasReference { renderFrame() }
        }
    }
    private func retainedLayerCount(_ node:CALayer)->Int{1+(node.sublayers ?? []).reduce(0){$0+retainedLayerCount($1)}+(node.mask.map{retainedLayerCount($0)} ?? 0)}
    var qualityDiagnostics: [String: Any] {
        ["style": state.style.rawValue, "presentedCueIndex":state.hasActiveCue ? state.activeIndex : -1,"presentedLayoutAnchorIndex":state.activeIndex,"lyricRest":state.isLyricRest,"cueEndHold":state.isCueEndHold,"hasPresentedCue":state.hasPresentedCue,"presentedWordProgress":state.progress,"presentedPlaybackTime":state.playbackTime,"presentedPlaying":state.playing && state.words.indices.contains(state.activeIndex), "frameClock": timer?.diagnostics ?? [:], "expiredVisualAnchorFreezes":expiredVisualAnchorFreezes,"visualCueCount":sourceState.visualStarts.count,"visualAnchorPosition":sourceState.visualPosition,"visualAnchorRate":sourceState.visualPlaybackRate,"visualCueAdvances":visualCueAdvances,"visualProgressSamples":visualProgressSamples,"externalFrameDriving":externalFrameDriving, "backingScale": Double(displayScale),
         "boundsWidth": Double(bounds.width), "boundsHeight": Double(bounds.height),
         "rasterWidth": Int(metalView.sourcePixelSize.width), "rasterHeight": Int(metalView.sourcePixelSize.height),
         "textureUpload": metalView.textureUploadPath,
         "textureAllocations": metalView.textureAllocations, "skippedBusyUploads": metalView.skippedBusyUploads,
         "lastUploadPixels": metalView.lastUploadPixels, "uploadedPixels": metalView.uploadedPixels,
         "uploadTexturePoolSize": metalView.uploadTexturePoolSize,
         "lastRasterMs": lastRasterMs, "recentMaxRasterMs": recentMaxRasterMs,
         "shapedLineBuilds": shapedLineBuilds, "shapedLineHits": shapedLineHits,
         "symbolImageBuilds": symbolImageBuilds, "symbolImageHits": symbolImageHits,
         "retainedShapedLines": shapedLines.count, "retainedSymbolBytes": symbolImageBytes,
         "lastTransitionGapMs": lastTransitionGapMs, "recentMaxTransitionGapMs": recentMaxTransitionGapMs,
         "recentRasterCount": recentRasterCount,
         "composedWords": lastComposedLayouts.count,
         "drawableWidth": Int(metalView.drawableSize.width), "drawableHeight": Int(metalView.drawableSize.height),
         "targetRasterWidth": Int(displayPixelSize.width), "targetRasterHeight": Int(displayPixelSize.height),
         "targetSourceWidth": Int(sourcePixelSize.width), "targetSourceHeight": Int(sourcePixelSize.height),
         "sourceOversampling": Double(sourceOversampling),
         "bitmapAllocations": bitmapAllocations,
         "viewport": [Double(contentViewport.minX), Double(contentViewport.minY), Double(contentViewport.width), Double(contentViewport.height)],
         "maximumTextContentsScale": Double(constellationView.maximumTextContentsScale),
         "designIteration": state.designIteration, "styleRefinement": state.styleRefinement, "compositionIteration": state.compositionIteration,"sceneRefinement":state.sceneRefinement,"wordArtRefinement":state.wordArtRefinement,"blueLockDesign":state.blueLockDesign.rawValue,"doodle":expressiveMotifs.doodleDiagnostics, "expressiveMotifLayers": expressiveMotifs.visibleCount,"artBackdrop":expressiveMotifs.backdropDiagnostics,
         "decorativeClockRunning": rasterClockRunning,
         "renderingEnabled":renderingEnabled,"metalClockRunning":!metalView.isPaused,"nativeClockRunning":constellationView.animationClockRunning,"styleHandoffCaptures":styleHandoffCaptures,"styleHandoffReuses":styleHandoffReuses,"styleVectorRebases":styleVectorRebases,"styleChainRebases":styleChainRebases,"styleBitmapCaptures":styleBitmapCaptures,"styleHandoffLastMs":styleHandoffLastMs,"styleHandoffActive":!styleTransition.isHidden,"styleHandoffLayerCount":retainedLayerCount(styleTransition),"styleIncomingAlpha":styleIncomingAlpha,"styleOutgoingAlpha":Double(styleTransition.opacity),
         "restHandoffActive":restHandoff.active,"restRecipe":LyricRestHandoff.recipe(state.style).0,"restProgress":restHandoff.progress,"restToMusic":restHandoff.toMusic,"restIncomingAlpha":restIncomingAlpha,"restOutgoingAlpha":restHandoff.outgoingAlpha,"restDuration":restHandoff.duration,"restReducedMotion":restHandoff.reduced,"restCaptures":restCaptures,"restNativeCaptures":restNativeCaptures,"restBitmapCaptures":restBitmapCaptures,"restCaptureMs":restCaptureMs,"restMaxCaptureMs":restMaxCaptureMs,"restRetirements":restRetirements,"restOutgoingIsMusic":restOutgoingIsMusic,"restRetainedLayers":restHandoff.active ? retainedLayerCount(restHandoff.root):0]
    }
    private func synchronizeDisplayScale() {
        layer?.contentsScale = displayScale
        styleTransition.contentsScale = displayScale
        styleTransition.rasterizationScale = displayScale
        metalView.setDisplayScale(displayScale)
        constellationView.setDisplayScale(displayScale)
        if lastRasterPixels != sourcePixelSize { dirty = true }
        if renderingActive && (state.words.indices.contains(state.activeIndex) || hasPaintedCue) { renderFrame() }
    }

    override func viewDidHide() { super.viewDidHide(); updateVisibility() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateVisibility() }

    /// The overlay controller can explicitly suspend a renderer while ordered out.
    func setRenderingEnabled(_ enabled: Bool) {
        if !enabled { finishRestHandoff() }
        renderingEnabled = enabled
        // Explicit show/hide is authoritative. A controller may enable immediately
        // before orderFront, when NSWindow.isVisible has not changed yet.
        setRenderingActive(enabled && !isHiddenOrHasHiddenAncestor)
    }

    @objc private func windowVisibilityChanged(_ notification: Notification) { updateVisibility() }

    private func updateVisibility() {
        let visible = renderingEnabled && !isHiddenOrHasHiddenAncestor && window?.isVisible == true
        setRenderingActive(visible)
    }

    private func setRenderingActive(_ active: Bool) {
        guard renderingActive != active else { return }
        renderingActive = active
        if !active { finishRestHandoff() }
        synchronizeRenderers()
        // Activation precedes the first playback packet in an overlay. There
        // is no outgoing content to paint until a real cue has been supplied.
        // Previously painted content still needs clearing if an empty update
        // arrived while rendering was disabled.
        if active && (state.words.indices.contains(state.activeIndex) || hasPaintedCue) { dirty = true; renderFrame() }
    }

    private func synchronizeRenderers() {
        let constellation = state.style.usesNativeScene, available = state.words.indices.contains(state.activeIndex)
        metalView.isHidden = constellation || !available
        constellationView.isHidden = !constellation || !available
        metalView.setAnimationEnabled(renderingActive && available && !constellation && state.playing && motionAmount > 0)
        constellationView.setRenderingEnabled(renderingActive && available && constellation)
        if constellation && styleTransition.isHidden {
            // Paused raster scenes retain their final pixels for the parent
            // composition fade. Only a fully retired native-style handoff can
            // discard these unused full-display source buffers.
            displayBitmap = nil
            metalView.retireSourceResourcesWhenIdle()
        } else {
            metalView.cancelSourceResourceRetirement()
        }
        let hasAnchoredPlayback = sourceState.visualStarts.count == sourceState.words.count && sourceState.visualEnds.count == sourceState.words.count && !sourceState.visualStarts.isEmpty && sourceState.playing
        let needsClock = !externalFrameDriving && renderingActive && available &&
            (hasAnchoredPlayback || (!constellation && priorState != nil) || !styleTransition.isHidden || restHandoff.active || (state.playing && motionAmount > 0))
        if rasterClockRunning != needsClock {
            rasterClockRunning = needsClock
            timer?.refreshDisplay()
            timer?.fireDate = needsClock ? Date() : .distantFuture
            motifReceipt = ProcessInfo.processInfo.systemUptime
        }
    }

    override func layout() {
        super.layout()
        if restHandoff.active && bounds.size != restHandoff.root.bounds.size { finishRestHandoff() }
        motifPresentation.frame = bounds
        metalView.frame = bounds
        constellationView.frame = bounds
        metalView.setDisplayScale(displayScale)
        constellationView.setDisplayScale(displayScale)
        if bounds.size != lastRasterSize { dirty = true }
    }

    /// Retire what the display clock actually presented, rather than the older
    /// source packet. Empty/gap states stay empty. Clearing the anchor prevents
    /// a later viewport/layout update from rewinding or resampling this endpoint.
    var frozenPresentedState: LyricRenderState {
        var frozen = state
        frozen.playing = false; frozen.visualStarts = []; frozen.visualEnds = []
        frozen.visualPosition = frozen.playbackTime; frozen.visualSampledUptime = 0
        return frozen
    }

    /// Preview containers already sample at the display rate; they drive the
    /// raster once per frame rather than adding a second expensive raster clock.
    func setExternalFrameDriving(_ enabled: Bool) { externalFrameDriving = enabled; synchronizeRenderers() }

    private func expiredVisualAnchor(_ input: LyricRenderState, at uptime: Double) -> Bool {
        !input.visualStarts.isEmpty && input.visualStarts.count == input.words.count && input.visualEnds.count == input.words.count &&
            input.visualSampledUptime > 0 && uptime - input.visualSampledUptime >= 4
    }

    private func sampledVisualState(_ input: LyricRenderState, at uptime: Double) -> LyricRenderState {
        guard !input.isUntimed, let sample = BeatsWordFrameSampling.sample(starts: input.visualStarts, ends: input.visualEnds,
            wordCount: input.words.count, position: input.visualPosition, sampledUptime: input.visualSampledUptime,
            rate: input.visualPlaybackRate, playing: input.playing, at: uptime) else { return input }
        let anchor = input.visualStarts.lastIndex { $0 <= sample.position }
        return input.presentingTimedLyrics(at: sample.position, anchor: anchor,
            start: anchor.map { input.visualStarts[$0] } ?? 0,
            end: anchor.map { input.visualEnds[$0] } ?? 0)
    }

    func update(_ input: LyricRenderState) {
        let now = ProcessInfo.processInfo.systemUptime
        let expired = expiredVisualAnchor(input, at: now)
        if expired { expiredVisualAnchorFreezes += 1 }
        let incoming = expired ? frozenPresentedState : input
        sourceState = incoming
        var newState = sampledVisualState(incoming, at: now)
        if let presentationExpandedContext { newState.expandedContext = presentationExpandedContext }
        if newState.isUntimed {
            newState.isCueEndHold = false; newState.isLyricRest = false
            newState.style = .simple; newState.playing = false; newState.progress = 0; newState.animationIntensity = 0
            newState.activeIndex = newState.words.isEmpty ? -1 : 0
        }
        let changedStyle = newState.style != state.style ||
            (newState.style == .blueLock && newState.blueLockDesign != state.blueLockDesign)
        let appearanceChanged = newState.fontName != state.fontName || newState.fontScale != state.fontScale || newState.lightBackground != state.lightBackground || newState.opacity != state.opacity ||
            !newState.primary.isEqual(state.primary) || !newState.highlight.isEqual(state.highlight) || !newState.secondary.isEqual(state.secondary)
        let available = newState.words.indices.contains(newState.activeIndex)
        let wasMusic = state.isLyricRest && state.words == LyricRenderState.musicRestWords
        let becomesMusic = newState.isLyricRest && newState.words == LyricRenderState.musicRestWords
        let clockDelta = newState.playbackTime-state.playbackTime
        let continuousClock = clockDelta.isFinite && clockDelta >= -0.10 && clockDelta <= 0.8
        let restBoundary = available && state.words.indices.contains(state.activeIndex) && wasMusic != becomesMusic && !changedStyle && !appearanceChanged && !newState.isUntimed && !state.isUntimed && state.playing && newState.playing && continuousClock
        if !available {
            finishRestHandoff()
            styleTransitionGeneration+=1;styleTransition.isHidden=true;styleTransition.contents=nil;styleTransition.sublayers?.forEach{$0.removeFromSuperlayer()};styleHandoffDeadline=0
            styleTransition.removeAllAnimations();setStyleIncomingAlpha(1)
            priorState = nil; transitionSourceLayouts = nil; transitionSourceLensCenter = nil
            lastComposedLayouts.removeAll(keepingCapacity: true); dirty = true
        }
        if changedStyle && renderingActive && available { beginStyleTransition();finishRestHandoff() }
        else if restBoundary && renderingActive { beginRestHandoff(toMusic:becomesMusic,now:now) }
        else if restHandoff.active && (!continuousClock || appearanceChanged || (!newState.playing && externalFrameDriving)) { finishRestHandoff() }
        if newState.words != state.words && !restBoundary { motifPhase = newState.playbackTime; motifReceipt = ProcessInfo.processInfo.systemUptime }
        let changedWord = newState.activeIndex != state.activeIndex || newState.words != state.words
        if changedWord {
            // Seeks and track changes should settle immediately; adjacent words
            // carry their positions into the next frame of the stack.
            let adjacent = available && state.words.indices.contains(state.activeIndex) && abs(newState.activeIndex - state.activeIndex) == 1 && newState.words == state.words && !changedStyle
            transitionSourceLayouts = adjacent && !lastComposedLayouts.isEmpty ? lastComposedLayouts : nil
            transitionSourceCanvas = lastComposedCanvas
            transitionSourceLensCenter = adjacent ? currentLensCenter : nil
            priorState = adjacent ? state : nil
            transitionStart = ProcessInfo.processInfo.systemUptime
            dirty = true
        }
        if newState.isLyricRest != state.isLyricRest && newState.words == state.words && available && !changedStyle {
            priorState = state; transitionSourceLayouts = lastComposedLayouts
            transitionSourceCanvas = lastComposedCanvas; transitionSourceLensCenter = currentLensCenter
            transitionStart = now; dirty = true
        }
        if changedStyle { priorState = nil; transitionSourceLayouts = nil; transitionSourceLensCenter = nil }
        if newState.style != state.style || newState.fontName != state.fontName ||
           newState.fontScale != state.fontScale || newState.blueLockDesign != state.blueLockDesign || newState.designIteration != state.designIteration || newState.styleRefinement != state.styleRefinement || newState.compositionIteration != state.compositionIteration || newState.sceneRefinement != state.sceneRefinement || newState.wordArtRefinement != state.wordArtRefinement ||
           newState.expandedContext != state.expandedContext || newState.isUntimed != state.isUntimed || newState.isLyricRest != state.isLyricRest || newState.isCueEndHold != state.isCueEndHold || newState.lightBackground != state.lightBackground ||
           newState.typographyReferenceSize != state.typographyReferenceSize ||
           newState.playing != state.playing || newState.animationIntensity != state.animationIntensity || newState.opacity != state.opacity ||
           !newState.primary.isEqual(state.primary) ||
           !newState.highlight.isEqual(state.highlight) || !newState.secondary.isEqual(state.secondary) {
            dirty = true
        }
        state = newState
        synchronizeRenderers()
        renderFrame(sourceUpdate: true)
        if (changedStyle && !styleTransition.isHidden || restBoundary && restHandoff.active) && state.style.usesNativeScene {
            // The outgoing composition already supplies the dissolve. Start
            // the incoming design in its actual layout instead of making every
            // new word spring from its creation position during that dissolve.
            constellationView.prepareStylePresentation()
        }
    }

    private var motionAmount: Double {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : max(0, min(1, state.animationIntensity))
    }

    private func beginStyleTransition(){
        // A first scene, or a scene following an empty gap, has no visible
        // outgoing layer. Capturing it would create a full-size blank raster.
        guard state.words.indices.contains(state.activeIndex) else { return }
        let began=ProcessInfo.processInfo.systemUptime
        updateStyleHandoff(now:began)
        if !styleTransition.isHidden && began<styleHandoffDeadline {
            styleHandoffReuses+=1
            // Preserve the exact visible mixture on a new target. Existing
            // immutable vectors are reparented, not copied again. Only the
            // current live native tree is cloned, and the absolute retirement
            // deadline cannot be extended by repeated input.
            if styleIncomingAlpha>0.003 && styleChainRebases<64 {
                let mixture=CALayer();mixture.frame=bounds
                let old=CALayer();old.frame=bounds;old.opacity=styleTransition.opacity;old.contents=styleTransition.contents;old.contentsGravity=styleTransition.contentsGravity
                for child in styleTransition.sublayers ?? []{old.addSublayer(child)}
                mixture.addSublayer(old);styleTransition.contents=nil
                let current=CALayer();current.frame=bounds;current.opacity=Float(styleIncomingAlpha)
                if let live=captureStyleTree(){current.addSublayer(live);if state.style.usesNativeScene{styleVectorRebases+=1}}
                mixture.addSublayer(current);styleTransition.addSublayer(mixture)
                styleChainRebases+=1;styleHandoffStart=began;styleHandoffDuration=max(0.001,styleHandoffDeadline-began);setStyleIncomingAlpha(0);styleTransition.opacity=1
            }
            return
        }
        styleChainRebases=0
        styleTransition.sublayers?.forEach{$0.removeFromSuperlayer()};styleTransition.contents=nil
        guard let composite=captureStyleTree() else{return}
        styleTransition.addSublayer(composite)
        styleHandoffCaptures+=1;styleHandoffLastMs=(ProcessInfo.processInfo.systemUptime-began)*1000
        styleTransitionGeneration+=1
        styleTransition.isHidden=false;styleTransition.removeAllAnimations()
        styleHandoffStart=ProcessInfo.processInfo.systemUptime;styleHandoffDuration=motionAmount>0 ? 0.38:0.16;styleHandoffDeadline=styleHandoffStart+styleHandoffDuration
        updateStyleHandoff(now:styleHandoffStart)
    }
    private func captureStyleTree()->CALayer?{
        let composite=CALayer();composite.frame=bounds
        composite.addSublayer(ConstellationRendererView.copyPresentation(expressiveMotifs.root))
        if state.style.usesNativeScene{composite.addSublayer(constellationView.presentationLayerSnapshot())}
        else{
            let pixels=displayPixelSize
            guard let image=metalView.renderSnapshot(width:Int(pixels.width),height:Int(pixels.height),background:.clear) else{return nil}
            let artwork=CALayer();artwork.frame=bounds;artwork.contents=image;artwork.contentsGravity = .resize;artwork.contentsScale=displayScale;artwork.opacity=Float(restIncomingAlpha);composite.addSublayer(artwork);styleBitmapCaptures+=1
        }
        if restHandoff.active {let held=ConstellationRendererView.copyPresentation(restHandoff.root);held.opacity=1;composite.addSublayer(held)}
        return composite
    }
    private struct RestTypographyCapture {let glyphs: CALayer;var backdrop: CALayer? = nil}
    private func captureRestTypography() -> RestTypographyCapture? {
        let composite=CALayer();composite.frame=bounds
        if state.style.usesNativeScene {
            let region=CALayer();region.frame=contentViewport;region.masksToBounds=true
            region.addSublayer(constellationView.restTypographyLayerSnapshot());composite.addSublayer(region);restNativeCaptures+=1
        } else {
            let pixels=displayPixelSize
            guard let image=metalView.renderSnapshot(width:Int(pixels.width),height:Int(pixels.height),background:.clear) else{return nil}
            composite.contents=image;composite.contentsGravity = .resize;composite.contentsScale=displayScale;composite.opacity=Float(restIncomingAlpha)
            // Complementary masks share one captured image. Only the glyph
            // envelopes move; peripheral baked accents crossfade in place.
            if lastComposedCanvas.width>0 {
                let path=CGMutablePath(),sx=bounds.width/lastComposedCanvas.width,sy=bounds.height/lastComposedCanvas.height
                var boxes:[CGRect]=[]
                for layout in lastComposedLayouts {
                    let size=layout.fontSize,text=state.words.indices.contains(layout.index) ? state.words[layout.index].text:""
                    let width=(text as NSString).size(withAttributes:[.font:font(name:state.fontName,size:size)]).width*layout.glyphScale.width+size*1.6
                    var box=CGRect(x:(layout.center.x-width/2)*sx,y:(layout.center.y-size*1.1)*sy,width:width*sx,height:size*2.2*sy).intersection(contentViewport)
                    if box.isEmpty {continue}
                    while let index=boxes.firstIndex(where:{$0.intersects(box)}){box=box.union(boxes.remove(at:index))};boxes.append(box)
                }
                for box in boxes{path.addRoundedRect(in:box,cornerWidth:12,cornerHeight:12)}
                let mask=CAShapeLayer();mask.path=path;composite.mask=mask
                if !state.isLyricRest {
                    let still=CALayer();still.frame=bounds;still.contents=image;still.contentsGravity = .resize;still.contentsScale=displayScale
                    let inverse=CGMutablePath();inverse.addRect(bounds);inverse.addPath(path)
                    let outside=CAShapeLayer();outside.path=inverse;outside.fillRule = .evenOdd;still.mask=outside
                    restBitmapCaptures+=1;return .init(glyphs:composite,backdrop:still)
                }
            }
            restBitmapCaptures+=1
        }
        return .init(glyphs:composite)
    }
    private func beginRestHandoff(toMusic: Bool, now: Double) {
        let began=ProcessInfo.processInfo.systemUptime
        // An early real cue discards the old lyric bank. Only the currently
        // visible incoming notes are captured; old words cannot be rebased back.
        guard let text=captureRestTypography() else {finishRestHandoff();return}
        finishRestHandoff()
        restOutgoingIsMusic=state.isLyricRest && state.words==LyricRenderState.musicRestWords
        let local=constellationView.nodePresentation[state.activeIndex]?.position
        let focus=state.style.usesNativeScene ? local.map{CGPoint(x:contentViewport.minX+$0.x,y:contentViewport.minY+$0.y)} ?? CGPoint(x:contentViewport.midX,y:contentViewport.midY)
            : (lastComposedLayouts.first{$0.index==state.activeIndex} ?? lastComposedLayouts.last).map{CGPoint(x:$0.center.x*bounds.width/max(1,lastComposedCanvas.width),y:$0.center.y*bounds.height/max(1,lastComposedCanvas.height))} ?? CGPoint(x:contentViewport.midX,y:contentViewport.midY)
        restHandoff.begin(text.glyphs,staticBackdrop:text.backdrop,style:state.style,toMusic:toMusic,canvas:bounds,viewport:contentViewport,focus:focus,primary:state.highlight,secondary:state.secondary,reduced:motionAmount==0,density:displayScale,now:now)
        restCaptures+=1;restCaptureMs=(ProcessInfo.processInfo.systemUptime-began)*1000;restMaxCaptureMs=max(restMaxCaptureMs,restCaptureMs)
        applyRestAlpha(restHandoff.incomingAlpha)
    }
    private func finishRestHandoff() {
        if restHandoff.active {restRetirements+=1}
        restHandoff.finish();applyRestAlpha(1)
    }
    #if MAC_BEATS_RENDER_FIXTURE
    /// Step the existing finite transition without waiting for physical display
    /// delivery. Captures still use the actual retained native/Metal subtree.
    func sampleRestHandoffFixture(elapsed: Double) {
        guard restHandoff.active else {return}
        let active=restHandoff.active;applyRestAlpha(restHandoff.sample(at:restHandoff.start+max(0,elapsed)))
        if active && !restHandoff.active {restRetirements+=1;synchronizeRenderers()}
    }
    var restHandoffInkTransformFixture: CATransform3D { restHandoff.inkPoseFixture }
    var restHandoffInkSublayerTransformFixture: CATransform3D { restHandoff.inkSublayerPoseFixture }
    func restOutgoingTypographySnapshotFixture()->CGImage? {restHandoff.typographySnapshotFixture(width:Int(displayPixelSize.width),height:Int(displayPixelSize.height))}
    func currentTypographySnapshotFixture()->CGImage? {
        let pixels=displayPixelSize,w=Int(pixels.width),h=Int(pixels.height)
        guard w>0,h>0,let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{return nil}
        c.scaleBy(x:CGFloat(w)/max(1,bounds.width),y:CGFloat(h)/max(1,bounds.height))
        if state.style.usesNativeScene {
            c.clip(to:contentViewport);c.translateBy(x:contentViewport.minX,y:contentViewport.minY)
            constellationView.restTypographyLayerSnapshot().render(in:c)
        } else {
            guard let image=metalView.renderSnapshot(width:w,height:h,background:.clear)else{return nil}
            let display=CALayer();display.frame=bounds;display.contents=image;display.contentsScale=displayScale;display.contentsGravity = .resize;display.render(in:c)
        }
        return c.makeImage()
    }
    var restHandoffFocusFixture: CGPoint {restHandoff.focusPoint}
    var nativeMotionPhaseFixture: Double {constellationView.motionPhaseFixture}
    func sampleNativeMotionFixture(at uptime: Double) {constellationView.sampleExternalFrame(at:uptime)}
    var composedActiveCenterFixture: CGPoint? {lastComposedLayouts.first{$0.index==state.activeIndex}.map{CGPoint(x:$0.center.x*bounds.width/max(1,lastComposedCanvas.width),y:$0.center.y*bounds.height/max(1,lastComposedCanvas.height))}}
    #endif
    private func applyRestAlpha(_ value: Double) {
        restIncomingAlpha=value
        CATransaction.begin();CATransaction.setDisableActions(true)
        metalView.layer?.opacity=Float(styleIncomingAlpha*value);constellationView.setTypographyHandoffOpacity(value)
        restHandoff.root.opacity=Float(styleIncomingAlpha)
        CATransaction.commit()
    }
    private func setStyleIncomingAlpha(_ value:Double){
        styleIncomingAlpha=value
        CATransaction.begin();CATransaction.setDisableActions(true)
        metalView.layer?.opacity=Float(value*restIncomingAlpha);constellationView.layer?.opacity=Float(value);motifPresentation.opacity=Float(value);restHandoff.root.opacity=Float(value)
        CATransaction.commit()
    }
    private func updateStyleHandoff(now:Double=ProcessInfo.processInfo.systemUptime){
        guard !styleTransition.isHidden else{return}
        let p=max(0,min(1,(now-styleHandoffStart)/styleHandoffDuration)),e=p*p*(3-2*p)
        setStyleIncomingAlpha(e)
        CATransaction.begin();CATransaction.setDisableActions(true);styleTransition.opacity=Float(1-e);CATransaction.commit()
        if p>=1{
            styleTransition.isHidden=true;styleTransition.contents=nil;styleTransition.sublayers?.forEach{$0.removeFromSuperlayer()};styleHandoffDeadline=0
            synchronizeRenderers()
        }
    }

    /// Deliberately retain the original 1600-wide reference raster. Display
    /// rendering uses native device pixels through renderDisplaySnapshot.
    func renderSnapshot(background: NSColor = .clear) -> CGImage? {
        let width = 1600
        let height = max(400, Int(CGFloat(width) * bounds.height / max(1, bounds.width)))
        return snapshot(width: width, height: height, background: background, reference: true)
    }

    func renderDisplaySnapshot(background: NSColor = .clear) -> CGImage? {
        let pixels = displayPixelSize
        return snapshot(width: Int(pixels.width), height: Int(pixels.height), background: background, reference: false)
    }

    /// Measures the currently retained illustration without changing words,
    /// glyph state or animation phase. Call after a normal snapshot/update.
    func renderArtworkSnapshot(background:NSColor = .clear)->CGImage? {
        let pixels=displayPixelSize,width=Int(pixels.width),height=Int(pixels.height)
        guard width>0,height>0,let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        context.setFillColor(background.cgColor);context.fill(CGRect(x:0,y:0,width:width,height:height))
        context.scaleBy(x:CGFloat(width)/max(1,bounds.width),y:CGFloat(height)/max(1,bounds.height))
        context.saveGState();context.translateBy(x:expressiveMotifs.root.frame.minX,y:expressiveMotifs.root.frame.minY)
        ConstellationRendererView.copyPresentation(expressiveMotifs.root).render(in:context);context.restoreGState()
        if state.style.usesNativeScene {constellationView.artworkLayerSnapshot().render(in:context)}
        return context.makeImage()
    }

    /// Current composed pixels for a lock-mode handoff. Unlike deterministic
    /// reference snapshots this never settles, rebuilds, or advances a native
    /// lyric scene, so an in-flight cue/map keeps its exact presentation.
    func renderTransitionSnapshot(includeHandoff:Bool = true) -> CGImage? {
        let pixels = displayPixelSize
        let width = Int(pixels.width), height = Int(pixels.height)
        let lyrics = state.style.usesNativeScene
            ? constellationView.renderPresentationSnapshot(width: width, height: height)
            : metalView.renderSnapshot(width: width, height: height, background: .clear)
        guard let lyrics, let context = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // CALayer.render(in:) controls its own alpha; blending a captured
        // layer image is required for a truthful composed transition sample.
        func drawLayer(_ source:CALayer,alpha:Double){
            guard alpha>0,let temporary=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
            let sample=ConstellationRendererView.copyPresentation(source);sample.opacity=1;sample.isHidden=false
            temporary.scaleBy(x:CGFloat(width)/max(1,bounds.width),y:CGFloat(height)/max(1,bounds.height));temporary.translateBy(x:source.frame.minX,y:source.frame.minY);sample.render(in:temporary)
            if let image=temporary.makeImage(){context.saveGState();context.setAlpha(alpha);context.draw(image,in:CGRect(x:0,y:0,width:width,height:height));context.restoreGState()}
        }
        let incoming=includeHandoff ? styleIncomingAlpha:1
        drawLayer(expressiveMotifs.root,alpha:incoming*Double(expressiveMotifs.root.opacity))
        if includeHandoff && restHandoff.active && !restHandoff.toMusic {drawLayer(restHandoff.root,alpha:incoming)}
        context.saveGState();context.setAlpha(incoming*(state.style.usesNativeScene ? 1:restIncomingAlpha));context.draw(lyrics,in:CGRect(x:0,y:0,width:width,height:height));context.restoreGState()
        if includeHandoff && restHandoff.active && restHandoff.toMusic {drawLayer(restHandoff.root,alpha:incoming)}
        if includeHandoff && !styleTransition.isHidden{drawLayer(styleTransition,alpha:Double(styleTransition.opacity))}
        return context.makeImage()
    }

    private func snapshot(width: Int, height: Int, background: NSColor, reference: Bool) -> CGImage? {
        dirty = true
        renderFrame(pixelSize: reference ? CGSize(width: width, height: height) : nil, reference: reference)
        if !LyricBackdropArtwork.supports(state.style) {
            expressiveMotifs.update(state, bounds: contentViewport, time: reference ? state.playbackTime : motifPhase, displayScale: displayScale, sample: true)
        }
        let lyrics = state.style.usesNativeScene
            ? constellationView.renderSnapshot(width: width, height: height, background: .clear)
            : metalView.renderSnapshot(width: width, height: height, background: .clear)
        guard let lyrics else { return nil }
        if LyricBackdropArtwork.supports(state.style) {
            expressiveMotifs.update(state, bounds: contentViewport, time: reference ? state.playbackTime : motifPhase,
                displayScale: displayScale, sample: true, protectedRects: constellationView.artTextExclusionRects)
        }
        if reference && !state.style.usesNativeScene { return metalView.renderSnapshot(width: width, height: height, background: background) }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(background.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.saveGState(); context.scaleBy(x: CGFloat(width) / max(1, bounds.width), y: CGFloat(height) / max(1, bounds.height))
        context.translateBy(x:expressiveMotifs.root.frame.minX,y:expressiveMotifs.root.frame.minY)
        expressiveMotifs.root.render(in: context); context.restoreGState()
        context.draw(lyrics, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func renderFrame(pixelSize: CGSize? = nil, reference: Bool = false, sourceUpdate: Bool = false) {
        guard renderingEnabled, bounds.width > 1, bounds.height > 1 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if !sourceUpdate && pixelSize == nil && !reference && expiredVisualAnchor(sourceState, at: now) {
            expiredVisualAnchorFreezes += 1; update(frozenPresentedState)
        }
        if !sourceUpdate && pixelSize == nil && !reference && !sourceState.visualStarts.isEmpty {
            let sampled = sampledVisualState(sourceState, at: now)
            if sampled.activeIndex != state.activeIndex || sampled.words != state.words || sampled.isLyricRest != state.isLyricRest || sampled.isCueEndHold != state.isCueEndHold {
                // Keep the original timeline anchor, including through an intro
                // whose displayed words are temporary music symbols.
                visualCueAdvances += 1; update(sourceState)
            } else if sampled.progress != state.progress || sampled.playbackTime != state.playbackTime {
                state.progress = sampled.progress; state.playbackTime = sampled.playbackTime; visualProgressSamples += 1
            }
        }
        updateStyleHandoff(now:now)
        if restHandoff.active && motionAmount==0 && !restHandoff.reduced {finishRestHandoff();synchronizeRenderers()}
        if restHandoff.active {let active=restHandoff.active;applyRestAlpha(restHandoff.sample(at:now));if active && !restHandoff.active{restRetirements+=1;synchronizeRenderers()}}
        let delta = motifReceipt > 0 ? min(0.05, max(0, now - motifReceipt)) : 0
        motifReceipt = now
        if renderingActive && state.playing && motionAmount > 0 { motifPhase += delta }
        if !LyricBackdropArtwork.supports(state.style) {
            expressiveMotifs.update(state, bounds: contentViewport, time: motifPhase, displayScale: displayScale)
        }
        if state.style.usesNativeScene {
            if pixelSize != nil || dirty { constellationView.update(state); dirty = false }
            else { constellationView.updatePlaybackSample(state) }
            if state.playing && motionAmount > 0 && (!sourceUpdate || externalFrameDriving || !rasterClockRunning) {
                constellationView.sampleExternalFrame(at:now)
            }
            if LyricBackdropArtwork.supports(state.style) {
                expressiveMotifs.update(state, bounds: contentViewport, time: motifPhase,
                    displayScale: displayScale, protectedRects: constellationView.artTextExclusionRects)
            }
            hasPaintedCue = hasPaintedCue || state.words.indices.contains(state.activeIndex)
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - transitionStart
        let fraction = min(1, max(0, elapsed / transitionDuration))
        let transition = priorState == nil ? 1 : fraction
        let count = visibleIndexes(for: state).count
        let targetCenter = Double((contentViewport.minY + contentViewport.height * centerY(for: count)) / max(1, bounds.height))
        let eased = transition * transition * (3 - 2 * transition)
        currentLensCenter = priorState != nil ? (transitionSourceLensCenter ?? targetCenter) + (targetCenter - (transitionSourceLensCenter ?? targetCenter)) * eased : targetCenter
        metalView.setLens(style: state.style, progress: state.progress, opacity: state.opacity,
                          transition: transition, centerY: currentLensCenter, centerX: Double((contentViewport.minX + contentViewport.width * 0.484375) / max(1, bounds.width)), motion: motionAmount, continuousTextMotion: !reference)
        // Source samples update targets and uniforms. One display-linked
        // clock paints transitions, avoiding two expensive rasters in a burst.
        if sourceUpdate && renderingActive && priorState != nil && !externalFrameDriving { return }
        let pixels = pixelSize ?? sourcePixelSize
        if bounds.size != lastRasterSize || pixels != lastRasterPixels || reference != lastRasterWasReference { dirty = true }
        guard dirty || priorState != nil else { return }
        let rasterBegan = ProcessInfo.processInfo.systemUptime
        autoreleasepool {
            if let bitmap = makeBitmap(transition: transition, pixelSize: pixels, reference: reference) {
                if reference || !metalView.setBitmap(bitmap, contentBounds: CGRect(
                    x: contentViewport.minX * CGFloat(bitmap.width) / max(1, bounds.width),
                    y: contentViewport.minY * CGFloat(bitmap.height) / max(1, bounds.height),
                    width: contentViewport.width * CGFloat(bitmap.width) / max(1, bounds.width),
                    height: contentViewport.height * CGFloat(bitmap.height) / max(1, bounds.height))),
                    let image = bitmap.makeImage() { metalView.setImage(image) }
                hasPaintedCue = hasPaintedCue || state.words.indices.contains(state.activeIndex)
            }
        }
        let completed = ProcessInfo.processInfo.systemUptime
        lastRasterMs = (completed - rasterBegan) * 1000
        if completed - measurementWindow > 2 {
            measurementWindow = completed; recentMaxRasterMs = 0; recentMaxTransitionGapMs = 0; recentRasterCount = 0
        }
        recentRasterCount += 1; recentMaxRasterMs = max(recentMaxRasterMs, lastRasterMs)
        if priorState != nil, lastRasterCompleted > 0, completed - lastRasterCompleted < 0.1 {
            lastTransitionGapMs = (completed - lastRasterCompleted) * 1000
            recentMaxTransitionGapMs = max(recentMaxTransitionGapMs, lastTransitionGapMs)
        }
        lastRasterCompleted = completed
        dirty = false
        lastRasterSize = bounds.size
        lastRasterPixels = pixels
        lastRasterWasReference = reference
        if fraction >= 1 {
            priorState = nil
            transitionSourceLayouts = nil
            transitionSourceLensCenter = nil
            synchronizeRenderers()
        }
    }

    private struct WordLayout {
        var index: Int
        var center: CGPoint
        var fontSize: CGFloat
        var alpha: CGFloat
        var active: CGFloat
        var glyphScale: CGSize
        var expiresAt: Double? = nil
    }

    private func visibleIndexes(for state: LyricRenderState) -> [Int] {
        guard state.words.indices.contains(state.activeIndex) else { return [] }
        let active = state.words[state.activeIndex]
        if state.isLyricRest { return state.words.indices.filter { state.words[$0].lineID == active.lineID } }
        var indexes = [state.activeIndex]
        var i = state.activeIndex - 1
        while i >= 0 && indexes.count < 3 && state.words[i].lineID == active.lineID {
            indexes.insert(i, at: 0)
            i -= 1
        }
        return indexes
    }

    private func centerY(for count: Int) -> CGFloat {
        let fraction: CGFloat = count >= 3 ? 0.4028 : (count == 2 ? 0.43 : 0.445)
        guard state.hasTypographyReference, let focusReference else { return fraction }
        let clearance = min(state.typographyReferenceSize.width * 0.112, state.typographyReferenceSize.height * 0.184) * CGFloat(state.fontScale) * 0.75
        return focusReference.localY(fraction, in: contentViewport, clearance: clearance) / max(1, contentViewport.height)
    }

    private func layouts(for state: LyricRenderState, canvas: CGSize) -> [WordLayout] {
        let indexes = visibleIndexes(for: state)
        guard !indexes.isEmpty else { return [] }
        let logicalReference = state.typographySize(fallback: contentViewport.size)
        let pixelsPerPoint = canvas.width / max(1, bounds.width)
        let viewport = CGRect(x: contentViewport.minX * pixelsPerPoint, y: contentViewport.minY * pixelsPerPoint,
            width: contentViewport.width * pixelsPerPoint, height: contentViewport.height * canvas.height / max(1, bounds.height))
        let reference = state.hasTypographyReference
            ? CGSize(width: logicalReference.width * pixelsPerPoint, height: logicalReference.height * pixelsPerPoint) : viewport.size
        let baseSize = min(reference.width * 0.112, reference.height * 0.184) * CGFloat(min(1.65, max(0.45, state.fontScale)))
        if state.isLyricRest { return restingSentenceLayouts(state:state,indexes:indexes,viewport:viewport,baseSize:baseSize) }
        let spacing = baseSize * 1.14
        let centerY = viewport.minY + viewport.height * centerY(for: indexes.count)
        let centerX = viewport.minX + viewport.width * 0.484375
        return indexes.enumerated().map { position, index in
            let offset: CGFloat
            let relativeSize: CGFloat
            var glyphScale = CGSize(width: 1, height: 1)
            if indexes.count == 3 {
                offset = [0.9, 0.0, -0.75][position]
                relativeSize = position == 1 ? 1 : 0.8
                if state.style == .fisheye || state.style == .fisheyeVisual {
                    if position == 0 { glyphScale.height = 1.2 }
                    if position == 1 { glyphScale = CGSize(width: 1.06, height: 1.05) }
                    if position == 2 { glyphScale = CGSize(width: 0.842, height: 0.83) }
                }
            } else if indexes.count == 2 {
                offset = [0.55, -0.45][position]
                relativeSize = position == 0 ? 1 : 0.85
            } else { offset = 0; relativeSize = 1 }
            let activeShift = indexes.count == 3 && position == 2 ? viewport.width * 0.028125 : 0
            return WordLayout(index: index, center: CGPoint(x: centerX + activeShift, y: centerY + offset * spacing),
                              fontSize: baseSize * relativeSize, alpha: 1, active: state.hasPresentedCue && index == state.activeIndex ? 1 : 0,
                              glyphScale: glyphScale)
        }
    }

    /// A complete quiet sentence replaces the active three-word stack during
    /// a rest. Pack within the same viewport instead of dropping early words.
    private func restingSentenceLayouts(state: LyricRenderState, indexes: [Int], viewport: CGRect, baseSize: CGFloat) -> [WordLayout] {
        let maximumWidth = viewport.width * 0.82
        var size = min(baseSize * 0.62, viewport.height * 0.16)
        var rows: [[(Int, CGFloat)]] = []
        for _ in 0..<12 {
            rows = [[]]; var width: CGFloat = 0
            let face = font(name:state.fontName,size:max(1,size))
            for index in indexes {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string:state.words[index].text,attributes:[.font:face]))
                let measured = CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil))
                if !rows[rows.count-1].isEmpty && width + size * 0.24 + measured > maximumWidth { rows.append([]); width = 0 }
                rows[rows.count-1].append((index,measured)); width += (width > 0 ? size * 0.24:0) + measured
            }
            var widest: CGFloat = 0
            for row in rows {
                let glyphWidth = row.reduce(CGFloat(0)) { sum, item in sum + item.1 }
                let gaps = CGFloat(max(0,row.count-1))*size*0.24
                widest = max(widest,glyphWidth+gaps)
            }
            if CGFloat(rows.count)*size*1.30 <= viewport.height*0.68 && widest <= maximumWidth { break }
            size *= 0.78
        }
        let focus = viewport.minY + viewport.height * centerY(for:3)
        let half = CGFloat(max(0,rows.count-1))*size*1.30/2 + size*0.70
        let center = min(viewport.maxY-half,max(viewport.minY+half,focus))
        return rows.enumerated().flatMap { row, words -> [WordLayout] in
            let glyphWidth = words.reduce(CGFloat(0)) { sum, item in sum + item.1 }
            let width = glyphWidth + CGFloat(max(0,words.count-1))*size*0.24
            var x = viewport.midX-width/2
            let y = center + (CGFloat(rows.count-1)/2-CGFloat(row))*size*1.30
            return words.map { index,width in
                defer { x += width+size*0.24 }
                return WordLayout(index:index,center:.init(x:x+width/2,y:y),fontSize:size,alpha:0.62,active:0,glyphScale:.init(width:1,height:1))
            }
        }
    }

    private func makeBitmap(transition: Double, pixelSize: CGSize, reference: Bool) -> CGContext? {
        let width = Int(pixelSize.width), height = Int(pixelSize.height)
        let context: CGContext
        if !reference, let cached = displayBitmap, cached.width == width, cached.height == height {
            context = cached
        } else {
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let created = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context = created
            if !reference { displayBitmap = created; bitmapAllocations += 1 }
        }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.saveGState()
        context.clip(to: CGRect(x: contentViewport.minX * CGFloat(width) / max(1, bounds.width),
            y: contentViewport.minY * CGFloat(height) / max(1, bounds.height),
            width: contentViewport.width * CGFloat(width) / max(1, bounds.width), height: contentViewport.height * CGFloat(height) / max(1, bounds.height)))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(true)
        if !reference {
            context.interpolationQuality = .high
            context.setAllowsFontSubpixelPositioning(true)
            context.setShouldSubpixelPositionFonts(true)
            context.setAllowsFontSubpixelQuantization(true)
            context.setShouldSubpixelQuantizeFonts(false)
        }
        let canvas = CGSize(width: width, height: height)
        let fresh = layouts(for: state, canvas: canvas)
        let old: [WordLayout]
        if priorState != nil, let source = transitionSourceLayouts, transitionSourceCanvas.width > 0, transitionSourceCanvas.height > 0 {
            let x = canvas.width / transitionSourceCanvas.width, y = canvas.height / transitionSourceCanvas.height
            let font = min(canvas.width * 0.112, canvas.height * 0.184) / min(transitionSourceCanvas.width * 0.112, transitionSourceCanvas.height * 0.184)
            old = source.map { item in
                var item = item; item.center.x *= x; item.center.y *= y; item.fontSize *= font; return item
            }
        } else { old = priorState.map { layouts(for: $0, canvas: canvas) } ?? [] }
        let t = CGFloat(transition * transition * (3 - 2 * transition))
        var combined: [WordLayout] = []

        if motionAmount == 0 && !old.isEmpty {
            // Accessibility keeps the change readable with a dissolve, without
            // scaling or sliding words through the user's field of view.
            combined = fresh.map { item in var word = item; word.alpha = t; return word }
            combined += old.map { item in var word = item; word.alpha = 1 - t; return word }
        } else {
        for var target in fresh {
            if let source = old.first(where: { $0.index == target.index }) {
                target.fontSize = source.fontSize + (target.fontSize - source.fontSize) * t
                target.alpha = source.alpha + (target.alpha - source.alpha) * t
                target.center.x = source.center.x + (target.center.x - source.center.x) * t
                target.center.y = source.center.y + (target.center.y - source.center.y) * t
                target.active = source.active + (target.active - source.active) * t
                target.glyphScale.width = source.glyphScale.width + (target.glyphScale.width - source.glyphScale.width) * t
                target.glyphScale.height = source.glyphScale.height + (target.glyphScale.height - source.glyphScale.height) * t
            } else if !old.isEmpty {
                target.center.y -= target.fontSize * 0.38 * (1 - t)
                target.alpha = t
            }
            combined.append(target)
        }
        for var outgoing in old where !fresh.contains(where: { $0.index == outgoing.index }) {
            // Interrupted transitions retain their current pose, but an old word
            // still expires at its original deadline. Restarting its fade on
            // every fast syllable would accumulate a costly trail of glyphs.
            let deadline = outgoing.expiresAt ?? (transitionStart + transitionDuration)
            outgoing.expiresAt = deadline
            let remaining = max(0.001, deadline - transitionStart)
            let exit = CGFloat(min(1, max(0, (ProcessInfo.processInfo.systemUptime - transitionStart) / remaining)))
            outgoing.center.y += outgoing.fontSize * 0.30 * exit
            outgoing.alpha *= 1 - exit
            outgoing.active *= 1 - exit
            combined.append(outgoing)
        }
        }

        combined.sort { $0.index < $1.index }
        let activeInk = Self.contrastingInk(on: state.highlight)
        if !reference && state.words.indices.contains(state.activeIndex) {
            context.saveGState()
            context.translateBy(x: contentViewport.minX * canvas.width / max(1, bounds.width), y: contentViewport.minY * canvas.height / max(1, bounds.height))
            drawClassicMotif(canvas: CGSize(width: contentViewport.width * canvas.width / max(1, bounds.width), height: contentViewport.height * canvas.height / max(1, bounds.height)), context: context)
            context.restoreGState()
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for layout in combined where layout.alpha > 0.001 {
            guard state.words.indices.contains(layout.index) else { continue }
            drawWord(state.words[layout.index], layout: layout, canvas: canvas, context: context, reference: reference, activeInk: activeInk)
        }
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
        if !reference {
            lastComposedLayouts = combined.filter { $0.alpha > 0.001 }
            lastComposedCanvas = canvas
        }
        return context
    }

    /// Quiet, original line-work sits around the composition; the fixed public
    /// reference path intentionally retains the original four text treatments.
    private func drawClassicMotif(canvas: CGSize, context: CGContext) {
        let w = canvas.width, h = canvas.height, u = w / 1600
        let path = CGMutablePath(), detail = CGMutablePath()
        switch state.style {
        case .ship:
            let x = w * 0.76, y = h * 0.46
            path.move(to: CGPoint(x: x, y: y - 42 * u)); path.addLine(to: CGPoint(x: x, y: y + 56 * u))
            path.addLine(to: CGPoint(x: x - 52 * u, y: y - 18 * u)); path.addLine(to: CGPoint(x: x + 34 * u, y: y - 18 * u))
            detail.move(to: CGPoint(x: x - 65 * u, y: y - 43 * u))
            detail.addCurve(to: CGPoint(x: x + 61 * u, y: y - 43 * u), control1: CGPoint(x: x - 25 * u, y: y - 62 * u), control2: CGPoint(x: x + 26 * u, y: y - 24 * u))
        case .fisheye, .fisheyeVisual:
            let c = CGPoint(x: w * 0.48, y: h * 0.44), r = min(w * 0.30, h * 0.25)
            path.addArc(center: c, radius: r, startAngle: 2.55, endAngle: 3.72, clockwise: false)
            path.addArc(center: c, radius: r, startAngle: -0.56, endAngle: 0.56, clockwise: false)
            if state.style == .fisheyeVisual {
                let x = c.x + r + 17 * u, y = c.y + 29 * u
                detail.move(to: CGPoint(x: x - 8 * u, y: y)); detail.addLine(to: CGPoint(x: x + 8 * u, y: y))
                detail.move(to: CGPoint(x: x, y: y - 8 * u)); detail.addLine(to: CGPoint(x: x, y: y + 8 * u))
            } else {
                detail.addEllipse(in: CGRect(x: c.x + r - 5 * u, y: c.y - 5 * u, width: 10 * u, height: 10 * u))
            }
        case .visual:
            let c = CGPoint(x: w * 0.77, y: h * 0.48), radius = 23 * u
            for i in 0..<4 {
                let a = Double(i) * .pi / 2
                path.move(to: c)
                path.addCurve(to: c, control1: CGPoint(x: c.x + cos(a - 0.6) * radius * 1.7, y: c.y + sin(a - 0.6) * radius * 1.7),
                    control2: CGPoint(x: c.x + cos(a + 0.6) * radius * 1.7, y: c.y + sin(a + 0.6) * radius * 1.7))
            }
            detail.move(to: CGPoint(x: c.x - radius, y: c.y - radius * 1.7)); detail.addLine(to: CGPoint(x: c.x + radius, y: c.y - radius * 1.55))
        default: return
        }
        context.saveGState()
        context.setLineCap(.round); context.setLineJoin(.round); context.setLineWidth(max(1, 1.5 * u))
        let tint = state.lightBackground ? state.primary : mixedColor(state.primary, .white, fraction: 0.25)
        context.setStrokeColor(tint.withAlphaComponent(0.18).cgColor); context.addPath(path); context.strokePath()
        context.setStrokeColor(state.highlight.withAlphaComponent(0.28).cgColor); context.addPath(detail); context.strokePath()
        context.restoreGState()
    }
    private func font(name: String, size: CGFloat) -> NSFont {
        let key = FontKey(name: name, size: size)
        if let cached = exactFonts[key] { return cached }
        let result = uncachedFont(name: name, size: size)
        if exactFonts.count >= 128 { exactFonts.removeAll(keepingCapacity: true) }
        exactFonts[key] = result
        return result
    }

    private func uncachedFont(name: String, size: CGFloat) -> NSFont {
        let named: String
        switch name {
        case "Helvetica Neue", "HelveticaNeue": named = "HelveticaNeue-Bold"
        case "Arial": named = "Arial-BoldMT"
        case "Avenir Next": named = "AvenirNext-Bold"
        case "Futura": named = "Futura-Bold"
        case "Georgia": named = "Georgia-Bold"
        case "Times New Roman": named = "TimesNewRomanPS-BoldMT"
        case "SF Rounded", "New York":
            let base = NSFont.systemFont(ofSize: size, weight: .bold)
            let design: NSFontDescriptor.SystemDesign = name == "SF Rounded" ? .rounded : .serif
            if let descriptor = base.fontDescriptor.withDesign(design),
               let designed = NSFont(descriptor: descriptor, size: size) { return designed }
            return base
        case "Didot": named = "Didot-Bold"
        case "System", "SF Pro", "SF Pro Display": return .systemFont(ofSize: size, weight: .bold)
        default: named = name
        }
        guard let selected = LyricRenderQuality.installedFont(named, size: size) else { return .systemFont(ofSize: size, weight: .bold) }
        return NSFontManager.shared.convert(selected, toHaveTrait: .boldFontMask)
    }

    private func drawWord(_ word: RenderedWord, layout: WordLayout, canvas: CGSize, context: CGContext, reference: Bool, activeInk: NSColor) {
        let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let symbol = state.style.includesSymbols ? (word.symbol ?? Self.symbol(for: text)) : nil
        var size = layout.fontSize
        var selectedFont = font(name: state.fontName, size: size)
        let inactive = mixedColor(state.primary, state.secondary, fraction: (1 - layout.alpha) * 0.35)
        let textColor = mixedColor(inactive, activeInk, fraction: layout.active).withAlphaComponent(layout.alpha)
        func makeLine() -> (line: CTLine, bounds: CGRect) {
            let key = ShapedLineKey(text: text, font: selectedFont.fontName, size: selectedFont.pointSize, kern: -size * 0.026)
            if let cached = shapedLines[key] { shapedLineHits += 1; return cached }
            let string = NSAttributedString(string: text, attributes: [
                .font: selectedFont, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true, .kern: -size * 0.026
            ])
            let line = CTLineCreateWithAttributedString(string)
            let result = (line: line, bounds: CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds]))
            if shapedLines.count >= 192 { shapedLines.removeAll(keepingCapacity: true) }
            shapedLines[key] = result; shapedLineBuilds += 1
            return result
        }
        var shaped = makeLine()
        var line = shaped.line, glyphs = shaped.bounds
        var symbolSize = symbol == nil ? 0 : size * 0.64
        var symbolGap = symbol == nil ? 0 : size * 0.22
        if visibleIndexes(for: state).count == 3 && layout.index == state.activeIndex { symbolGap *= 0.7 }
        let maximumWidth = canvas.width * contentViewport.width / max(1, bounds.width) * 0.73
        let naturalWidth = glyphs.width * layout.glyphScale.width + symbolSize + symbolGap
        if naturalWidth > maximumWidth {
            let ratio = maximumWidth / naturalWidth
            size *= ratio
            symbolSize *= ratio
            symbolGap *= ratio
            selectedFont = font(name: state.fontName, size: size)
            shaped = makeLine(); line = shaped.line; glyphs = shaped.bounds
        }
        let symbolOnLeft = Self.leftSymbols.contains(symbol ?? "")
        let textWidth = glyphs.width * layout.glyphScale.width
        let totalWidth = textWidth + symbolSize + symbolGap
        let left = layout.center.x - totalWidth * 0.5
        let textLeft = left + (symbolOnLeft ? symbolSize + symbolGap : 0)
        let baseline = layout.center.y - glyphs.midY * layout.glyphScale.height
        let textBounds = CGRect(x: textLeft, y: baseline + glyphs.minY * layout.glyphScale.height,
                                width: textWidth, height: glyphs.height * layout.glyphScale.height)

        context.saveGState()
        if layout.active > 0.001 {
            let pad = size * 0.025
            let highlightRect = textBounds.insetBy(dx: -pad, dy: -size * 0.025)
            context.setFillColor(state.highlight.withAlphaComponent(layout.alpha * layout.active).cgColor)
            context.fill(highlightRect)
        }
        context.saveGState()
        context.translateBy(x: textLeft - glyphs.minX * layout.glyphScale.width, y: baseline)
        context.scaleBy(x: layout.glyphScale.width, y: layout.glyphScale.height)
        context.textMatrix = .identity
        context.textPosition = .zero
        context.setFillColor(textColor.cgColor)
        CTLineDraw(line, context)
        context.restoreGState()
        if let symbol {
            let symbolX = symbolOnLeft ? left : textBounds.maxX + symbolGap
            let rect = CGRect(x: symbolX, y: layout.center.y - symbolSize * 0.5,
                              width: symbolSize, height: symbolSize)
            drawSymbol(symbol, in: rect, color: state.highlight.withAlphaComponent(layout.alpha), context: context, reference: reference)
        }
        context.restoreGState()
    }

    private func drawSymbol(_ name: String, in rect: CGRect, color: NSColor, context: CGContext, reference: Bool) {
        let symbolPixels: CGFloat = reference ? 160 : max(160, min(1024, ceil(rect.height / 32) * 32))
        let key = symbolPixels == 160 ? name : "\(name)@\(Int(symbolPixels))"
        let image: NSImage?
        if let cached = symbolCache[key] {
            image = cached
        } else {
            image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: symbolPixels, weight: .bold))
            if symbolCache.count > 128 { symbolCache.removeAll(keepingCapacity: true) }
            if let image { symbolCache[key] = image }
        }
        guard let image else {
            guard name.unicodeScalars.contains(where: { !$0.isASCII }) else { return }
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: rect.height * 0.78)]
            (name as NSString).draw(in: rect, withAttributes: attributes)
            return
        }
        // Runtime masks use the configured source-pixel bucket, whose density
        // meets or exceeds the requested fractional size. AppKit otherwise
        // rasterizes a different mask at every interpolated word size. The
        // public reference retains its exact proposed rectangle and namespace.
        let canonical = !reference && rect.width <= symbolPixels && rect.height <= symbolPixels
        let imageKey = SymbolImageKey(name: key, width: canonical ? symbolPixels : rect.width,
            height: canonical ? symbolPixels : rect.height, reference: reference, canonical: canonical)
        let cgImage: CGImage
        if let cached = symbolImages[imageKey] { cgImage = cached; symbolImageHits += 1 }
        else {
            var proposed = canonical ? CGRect(x: 0, y: 0, width: symbolPixels, height: symbolPixels) : rect
            guard let representation = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return }
            let created = canonical ? Self.alphaOnlySymbolMask(representation) : representation
            cgImage = created; symbolImageBuilds += 1
            let bytes = created.bytesPerRow * created.height
            let limit = 24 * 1_024 * 1_024
            if bytes <= limit {
                if symbolImages.count >= 48 || symbolImageBytes + bytes > limit {
                    symbolImages.removeAll(keepingCapacity: true); symbolImageBytes = 0
                }
                symbolImages[imageKey] = created; symbolImageBytes += bytes
            }
        }
        let ratio = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        var destination = rect
        if ratio > 1 { destination.size.height = rect.width / ratio; destination.origin.y += (rect.height - destination.height) * 0.5 }
        else { destination.size.width = rect.height * ratio; destination.origin.x += (rect.width - destination.width) * 0.5 }
        context.saveGState()
        context.clip(to: destination, mask: cgImage)
        context.setFillColor(color.cgColor)
        context.fill(destination)
        context.restoreGState()
    }

    /// The observed AppKit template is RGBA16F, but only its alpha contributes
    /// to this clip. Extract with Core Graphics so universal builds need no
    /// architecture-specific half-float conversion. Unknown layouts stay exact.
    static func alphaOnlySymbolMask(_ image: CGImage) -> CGImage {
        guard !image.isMask, image.width > 0, image.height > 0,
              image.bitsPerComponent == 16, image.bitsPerPixel == 64,
              image.alphaInfo == .premultipliedLast,
              image.bitmapInfo.contains(.floatComponents),
              image.bitmapInfo.intersection(.byteOrderMask) == .byteOrder16Little,
              image.bytesPerRow >= image.width * 8,
              let alpha = CGContext(data: nil, width: image.width, height: image.height,
                  bitsPerComponent: 8, bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue), let bytes = alpha.data else { return image }
        alpha.setBlendMode(.copy)
        alpha.interpolationQuality = .none
        alpha.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        // The provider owns a copy; neither the temporary context nor its data
        // pointer is retained. A mask's inverse decode preserves ordinary alpha.
        guard let provider = CGDataProvider(data: Data(bytes: bytes, count: alpha.bytesPerRow * image.height) as CFData) else { return image }
        let decode: [CGFloat] = [1, 0]
        return decode.withUnsafeBufferPointer { values in
            CGImage(maskWidth: image.width, height: image.height, bitsPerComponent: 8,
                bitsPerPixel: 8, bytesPerRow: alpha.bytesPerRow, provider: provider,
                decode: values.baseAddress, shouldInterpolate: image.shouldInterpolate)
        } ?? image
    }

    /// Pick the higher-contrast endpoint in linear sRGB. Pale artwork colors
    /// need dark glyphs; the original deep pink continues to use white.
    private static func contrastingInk(on highlight: NSColor) -> NSColor {
        guard let rgb = highlight.usingColorSpace(.sRGB) else { return .white }
        func linear(_ value: CGFloat) -> Double {
            let value = Double(max(0, min(1, value)))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
        let whiteContrast = 1.05 / (luminance + 0.05)
        let blackContrast = (luminance + 0.05) / 0.05
        return blackContrast > whiteContrast ? .black : .white
    }

    private func mixedColor(_ from: NSColor, _ to: NSColor, fraction: CGFloat) -> NSColor {
        let a = from.usingColorSpace(.sRGB) ?? from
        let b = to.usingColorSpace(.sRGB) ?? to
        let t = min(1, max(0, fraction))
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                       alpha: a.alphaComponent + (b.alphaComponent - a.alphaComponent) * t)
    }

    private static let leftSymbols: Set<String> = ["text.bubble.fill", "quote.bubble.fill", "mouth.fill", "hand.wave.fill"]

    private static func symbol(for word: String) -> String? {
        WordVisualMap.lookup(word)
    }
}
