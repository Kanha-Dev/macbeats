import AppKit
import ImageIO
import SwiftUI

// Use the property-wrapper type explicitly. New SDKs also export a State macro;
// this alias keeps the Command Line Tools build independent of that plug-in.
typealias BeatsUIState<Value> = SwiftUI.State<Value>

struct BeatsAppPalette {
    let top: NSColor, bottom: NSColor, sidebar: NSColor
    let accent: NSColor, secondary: NSColor, text: NSColor, muted: NSColor
    let onAccent: NSColor
    let card: NSColor, border: NSColor, selected: NSColor
    let heading: Font.Design

    /// Resolve in the drawing appearance, not the appearance active while a
    /// SwiftUI body is built. The same retained color survives light/dark flips.
    private static func foreground(on accent: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            var result = NSColor.white
            appearance.performAsCurrentDrawingAppearance {
                guard let rgb = accent.usingColorSpace(.sRGB) else { return }
                func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
                let luminance = linear(rgb.redComponent) * 0.2126 + linear(rgb.greenComponent) * 0.7152 + linear(rgb.blueComponent) * 0.0722
                let blackContrast = (luminance + 0.05) / 0.05
                let whiteContrast = 1.05 / (luminance + 0.05)
                result = blackContrast >= whiteContrast ? .black : .white
            }
            return result
        }
    }

    /// Keep semantic colors dynamic: resolving them once into RGB would freeze
    /// Original in the appearance that happened to be active on first launch.
    static var system: BeatsAppPalette {
        let secondaryText = NSColor(name: "MacBeatsSecondaryText") { appearance in
            var result = NSColor.secondaryLabelColor
            appearance.performAsCurrentDrawingAppearance {
                // withAlphaComponent on a semantic color can resolve it now;
                // resolve inside the provider, never while caching the palette.
                result = (NSColor.labelColor.usingColorSpace(.sRGB) ?? .textColor).withAlphaComponent(0.64)
            }
            return result
        }
        return .init(top: .windowBackgroundColor, bottom: .underPageBackgroundColor,
              sidebar: .windowBackgroundColor, accent: .linkColor,
              secondary: .secondaryLabelColor, card: .controlBackgroundColor,
              text: .labelColor, muted: secondaryText,
              border: .separatorColor, selected: .quaternaryLabelColor,
              heading: .default)
    }

    private init(top: NSColor, bottom: NSColor, sidebar: NSColor, accent: NSColor,
                 secondary: NSColor, card: NSColor, text: NSColor, muted: NSColor,
                 border: NSColor, selected: NSColor, heading: Font.Design) {
        self.top = top; self.bottom = bottom; self.sidebar = sidebar
        self.accent = accent; self.secondary = secondary; self.card = card
        self.onAccent = Self.foreground(on: accent)
        self.text = text; self.muted = muted; self.border = border
        self.selected = selected; self.heading = heading
    }

    init(top: UInt32, bottom: UInt32, sidebar: UInt32, accent: UInt32, secondary: UInt32,
         card: UInt32, text: UInt32 = 0xFAF8F5, muted: UInt32 = 0xADB0BC,
         heading: Font.Design = .rounded) {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        self.top = color(top); self.bottom = color(bottom); self.sidebar = color(sidebar)
        self.accent = color(accent); self.secondary = color(secondary); self.card = color(card)
        self.onAccent = Self.foreground(on: self.accent)
        self.text = color(text); self.muted = color(muted)
        border = color(secondary).withAlphaComponent(0.28)
        selected = color(secondary).withAlphaComponent(0.16)
        self.heading = heading
    }
}

/// Original, persistent design systems. The same vocabulary is shared by
/// navigation, surfaces, buttons and the small theme selector; no animation
/// clock or image processing is involved in opening Settings.
struct BeatsThemeDesign {
    let name: String, corner: CGFloat, cut: CGFloat, line: CGFloat
    let headingWeight: Font.Weight, headingTracking: CGFloat
    let navigationMark: String, features: [String]
}

extension MacBeatsAppTheme {
    var prefersLightInterface: Bool { self == .visual }
    var design: BeatsThemeDesign {
        switch self {
        case .original: .init(name: "Made for Mac", corner: 16, cut: 0, line: 0.6, headingWeight: .semibold, headingTracking: -0.5, navigationMark: "waveform", features: ["Adaptive light and dark", "Native San Francisco type", "Liquid Glass controls", "Quiet material cards", "System accent and focus", "Transparency accessibility"])
        case .constellation: .init(name: "Celestial atlas", corner: 22, cut: 0, line: 0.8, headingWeight: .regular, headingTracking: 0.6, navigationMark: "sparkles", features: ["Black, starlight and gold", "Open serif atlas headings", "Connected star navigation", "Observatory calibration edges", "Orbital capsule buttons", "Icy-white stellar accents"])
        case .visual: .init(name: "Electric editorial", corner: 24, cut: 0, line: 1.2, headingWeight: .heavy, headingTracking: -0.8, navigationMark: "scribble.variable", features: ["Ochre yellow and deep cobalt", "Condensed editorial headlines", "Ink-stamped navigation", "Layered paper surfaces", "Cut-paper action labels", "Connected vinyl, sound and print"])
        case .spiderman: .init(name: "Midnight panels", corner: 8, cut: 11, line: 1.3, headingWeight: .black, headingTracking: -0.7, navigationMark: "burst", features: ["True black/crimson/cobalt palette", "Dense comic headings", "Angled panel navigation", "Clipped double panel borders", "Angled contrast action tabs", "Web corners and halftone dots"])
        case .superman: .init(name: "Tomorrow in print", corner: 8, cut: 16, line: 1.1, headingWeight: .black, headingTracking: -0.1, navigationMark: "shield.lefthalf.filled", features: ["Heroic blue, cape red and sunlight", "Condensed poster headlines", "Diamond navigation marker", "Layered editorial panels", "Perforated action tickets", "Folded cloth and printed city scenes"])
        case .blueLock: .init(name: "Ego arena", corner: 3, cut: 12, line: 1, headingWeight: .black, headingTracking: -0.4, navigationMark: "scope", features: ["Deep cobalt and striker green", "Technical condensed headings", "Target navigation crosshair", "Pitch-cut tactical panels", "Notched action buttons", "Puzzle fragments and charged football"])
        case .haikyuu: .init(name: "Charcoal courtside", corner: 9, cut: 0, line: 1.2, headingWeight: .black, headingTracking: -0.6, navigationMark: "volleyball", features: ["Painted black and charcoal", "Athletic block headings", "Court-stripe navigation", "Orange double-rule sidelines", "Score-tab action buttons", "Tensioned nets and stitched equipment"])
        case .naruto: .init(name: "Nine-tail manga", corner: 20, cut: 0, line: 1, headingWeight: .bold, headingTracking: 0.1, navigationMark: "hurricane", features: ["Warm orange and black ink", "Brush-marker headings", "Spiral navigation seal", "Ink-washed manga surfaces", "Seal-rimmed capsule actions", "Fox tails and spectral violet"])
        case .fullmetalAlchemist: .init(name: "Crimson workshop", corner: 5, cut: 7, line: 0.9, headingWeight: .bold, headingTracking: 0.5, navigationMark: "gearshape.2", features: ["Bright crimson and alchemy yellow", "Engraved headings and workshop labels", "Machined navigation medallion", "Beveled metal panel edges", "Precision plate actions", "Detailed watchwork and articulated steel"])
        case .jjk: MacBeatsAppTheme.visual.design
        }
    }
}

/// A contrasting studio reading panel belongs to the illustrated scene itself,
/// not to the user's desktop/lock lyric palette. All positions stay readable.
struct BeatsSceneInk {
    let top: NSColor, bottom: NSColor, text: NSColor, muted: NSColor, accent: NSColor
    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    static let visual = Self(top: color(0x0B347D), bottom: color(0x061C49), text: color(0xFFF5DF), muted: color(0xCCDEFA), accent: color(0xFFE08A))
}
extension MacBeatsAppTheme {
    var sceneInk: BeatsSceneInk? { self == .visual ? .visual : nil }
}

struct BeatsThemeSceneCardModifier: ViewModifier {
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.beatsThemeArtPass) private var pass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if let ink = theme.sceneInk {
            let shape = BeatsThemePanelShape(corner: theme.design.corner, cut: theme.design.cut)
            let revision = (min(20,max(1,pass))-1)/4
            content.background(LinearGradient(colors: [Color(nsColor: ink.top).opacity(reduceTransparency ? 1 : [0.96,0.94,0.92,0.90,0.88][revision]),
                Color(nsColor: ink.bottom).opacity(reduceTransparency ? 1 : 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
                .overlay(shape.stroke(Color(nsColor: ink.accent).opacity(0.40), lineWidth: theme.design.line))
        } else {
            content.modifier(BeatsThemeCardModifier())
        }
    }
}

private struct BeatsDesignRefinementKey: EnvironmentKey { static let defaultValue = 3 }
extension EnvironmentValues {
    /// Native visual fixtures render three cumulative refinements. Production
    /// always uses the final default; there is no preference or ambient timer.
    var beatsDesignRefinement: Int {
        get { self[BeatsDesignRefinementKey.self] }
        set { self[BeatsDesignRefinementKey.self] = min(3, max(1, newValue)) }
    }
}

struct BeatsThemePanelShape: Shape {
    var corner: CGFloat, cut: CGFloat
    func path(in rect: CGRect) -> Path {
        guard cut > 0 else { return Path(roundedRect: rect, cornerRadius: corner) }
        let c = min(cut, min(rect.width, rect.height) * 0.2)
        var path = Path()
        path.addLines([CGPoint(x: rect.minX+c,y: rect.minY), CGPoint(x: rect.maxX-c,y: rect.minY),
            CGPoint(x: rect.maxX,y: rect.minY+c), CGPoint(x: rect.maxX,y: rect.maxY-c),
            CGPoint(x: rect.maxX-c,y: rect.maxY), CGPoint(x: rect.minX+c,y: rect.maxY),
            CGPoint(x: rect.minX,y: rect.maxY-c), CGPoint(x: rect.minX,y: rect.minY+c)])
        path.closeSubpath(); return path
    }
}

private struct BeatsThemeEdgeMarks: View {
    let theme: MacBeatsAppTheme
    var strong = false
    var body: some View {
        Canvas { context, size in
            let accent = Color(nsColor: theme.palette.accent), secondary = Color(nsColor: theme.palette.secondary)
            let w = size.width, h = size.height
            func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat = 1, _ opacity: Double = 0.35) {
                var p = Path(); p.move(to:a); p.addLine(to:b); context.stroke(p,with:.color(accent.opacity(opacity)),lineWidth:width)
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 1.5) { context.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(accent.opacity(0.7))) }
            switch theme {
            case .original:
                break
            case .constellation:
                let p = [CGPoint(x:w-66,y:11),CGPoint(x:w-43,y:19),CGPoint(x:w-20,y:10)]
                line(p[0],p[1],0.6);line(p[1],p[2],0.6);for q in p { dot(q.x,q.y,1.4) }
                for x in stride(from:CGFloat(24),to:w-30,by:18) { line(CGPoint(x:x,y:h-3),CGPoint(x:x,y:h-5),0.5,0.16) }
            case .visual:
                context.stroke(Path(ellipseIn:CGRect(x:w-47,y:h-16,width:34,height:9)),with:.color(secondary.opacity(0.5)),lineWidth:1.4)
                dot(w-54,h-15,2);dot(w-17,14,2.5)
            case .spiderman:
                for i in 0..<5 { let x = w-11-CGFloat(i)*8;line(CGPoint(x:w-10,y:10),CGPoint(x:x,y:39),0.7,0.28) }
                for x in 0..<5 { for y in 0..<2 { dot(18+CGFloat(x)*5,h-10-CGFloat(y)*5,0.65) } }
                line(CGPoint(x:14,y:h-3),CGPoint(x:w*0.36,y:h-3),2,0.55)
            case .superman:
                let p = [CGPoint(x:w-50,y:9),CGPoint(x:w-18,y:9),CGPoint(x:w-13,y:17),CGPoint(x:w-34,y:32),CGPoint(x:w-55,y:17)]
                var shield=Path();shield.addLines(p);shield.closeSubpath();context.stroke(shield,with:.color(accent.opacity(0.4)),lineWidth:0.8)
                line(CGPoint(x:18,y:h-4),CGPoint(x:w-18,y:h-4),1,0.32)
            case .blueLock:
                for (x,y,sx,sy) in [(CGFloat(5),CGFloat(5),CGFloat(1),CGFloat(1)),(w-5,h-5,CGFloat(-1),CGFloat(-1))] { line(CGPoint(x:x,y:y+sy*15),CGPoint(x:x,y:y),1.5,0.65);line(CGPoint(x:x,y:y),CGPoint(x:x+sx*15,y:y),1.5,0.65) }
                line(CGPoint(x:w-64,y:13),CGPoint(x:w-21,y:13),0.6);for i in 0..<5 { line(CGPoint(x:w-61+CGFloat(i)*8,y:10),CGPoint(x:w-61+CGFloat(i)*8,y:16),0.5,0.35) }
            case .haikyuu:
                for y in [h-4,h-8] { line(CGPoint(x:12,y:y),CGPoint(x:w-12,y:y),0.7,0.35) }
                line(CGPoint(x:11,y:12),CGPoint(x:31,y:12),3,0.6);line(CGPoint(x:11,y:17),CGPoint(x:23,y:17),1.4,0.3)
            case .naruto:
                var p=Path();p.move(to:CGPoint(x:15,y:h-7));p.addCurve(to:CGPoint(x:w*0.58,y:h-8),control1:CGPoint(x:w*0.22,y:h-17),control2:CGPoint(x:w*0.34,y:h+1));context.stroke(p,with:.color(accent.opacity(0.32)),style:StrokeStyle(lineWidth:2.3,lineCap:.round))
                for i in 0..<3 {line(CGPoint(x:w-40+CGFloat(i)*7,y:12),CGPoint(x:w-35+CGFloat(i)*7,y:19),1.2,0.4)}
            case .fullmetalAlchemist:
                let rect=CGRect(x:w-39,y:8,width:26,height:26);context.stroke(Path(ellipseIn:rect),with:.color(accent.opacity(0.4)),lineWidth:0.6)
                for i in 0..<8 {let a=CGFloat(i) * .pi / 4;let c=CGPoint(x:rect.midX,y:rect.midY);line(CGPoint(x:c.x+cos(a)*14,y:c.y+sin(a)*14),CGPoint(x:c.x+cos(a)*16,y:c.y+sin(a)*16),0.6,0.3)}
                line(CGPoint(x:12,y:h-4),CGPoint(x:w-12,y:h-4),0.5,0.3)
            case .jjk: break
            }
        }.opacity(strong ? 1 : 0.8).allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct BeatsThemeNavigationModifier: ViewModifier {
    let theme: MacBeatsAppTheme, selected: Bool
    func body(content: Content) -> some View {
        let design=theme.design, shape=BeatsThemePanelShape(corner:design.corner*0.55,cut:design.cut*0.55)
        if theme == .original {
            content.background(selected ? Color(nsColor: .controlAccentColor).opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 8))
        } else {
            content.background(selected ? Color(nsColor:theme.palette.selected).opacity(1.3) : .clear,in:shape)
                .overlay { if selected {shape.stroke(Color(nsColor:theme.palette.accent).opacity(0.38),lineWidth:0.7).allowsHitTesting(false)} }
                .overlay(alignment:.leading) { if selected { Image(systemName:design.navigationMark).font(.system(size:8,weight:.bold)).foregroundStyle(Color(nsColor:theme.palette.accent)).frame(width:10).offset(x:-3).allowsHitTesting(false) } }
        }
    }
}

struct BeatsThemedButtonStyle: ButtonStyle {
    let theme: MacBeatsAppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        let design=theme.design, shape=BeatsThemePanelShape(corner:min(16,design.corner*0.7),cut:design.cut*0.45)
        if theme == .original {
            configuration.label.font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 13).padding(.vertical, 8).frame(minHeight: 32)
                .foregroundStyle(Color(nsColor: .labelColor))
                .modifier(BeatsOriginalControlSurface())
                .opacity(configuration.isPressed ? 0.85 : 1)
        } else {
            configuration.label.beatsFont(12,weight:.semibold)
                .padding(.horizontal,12).padding(.vertical,8)
                .frame(minHeight:32)
                .foregroundStyle(Color(nsColor:theme.palette.text))
                .background { BeatsPaintedControlSurface(theme: theme, pressed: configuration.isPressed).clipShape(shape) }
                .overlay(shape.stroke(Color(nsColor:configuration.isPressed ? theme.palette.accent : theme.palette.secondary).opacity(configuration.isPressed ? 0.9 : 0.48),lineWidth:design.line))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
                .animation(reduceMotion ? nil : .spring(response:0.24, dampingFraction:0.78),value:configuration.isPressed)
        }
    }
}

extension MacBeatsAppTheme {
    @MainActor private static var paletteCache: [MacBeatsAppTheme: BeatsAppPalette] = [:]
    @MainActor var palette: BeatsAppPalette {
        if let cached = Self.paletteCache[self] { return cached }
        let result: BeatsAppPalette
        switch self {
        // Each app palette owns its surfaces as well as its accents. In
        // particular, blue/red/black panels must not inherit rose-tinted glass.
        // These are shell colors only; lyric and artwork palettes are separate.
        case .original: result = .system
        case .constellation: result = .init(top: 0x08090F, bottom: 0x010205, sidebar: 0x040509, accent: 0xFFF269, secondary: 0xDCEFFF, card: 0x11131B, muted: 0xBBC0CC, heading: .serif)
        case .visual: result = .init(top: 0xE0B731, bottom: 0xCDA12D, sidebar: 0xDCB337, accent: 0x092B68, secondary: 0x13386F, card: 0xF0D474, text: 0x0A1830, muted: 0x233352)
        case .spiderman: result = .init(top: 0x080B14, bottom: 0x010205, sidebar: 0x020307, accent: 0xFF4059, secondary: 0x538CFF, card: 0x0B101C, muted: 0xB8C3DA, heading: .default)
        case .superman: result = .init(top: 0x123E85, bottom: 0x071B43, sidebar: 0x091C42, accent: 0xFFE493, secondary: 0xFF8E96, card: 0x102A5A, text: 0xFFF5E5, muted: 0xCEDAF1)
        case .blueLock: result = .init(top: 0x123E88, bottom: 0x08224E, sidebar: 0x061938, accent: 0xB1E7FF, secondary: 0x9AFF5F, card: 0x0D2A59, muted: 0xBECEE2, heading: .monospaced)
        case .haikyuu: result = .init(top: 0x181A1F, bottom: 0x08090B, sidebar: 0x101215, accent: 0xFFA24A, secondary: 0xF7E8CB, card: 0x22252B, muted: 0xC9CFCD, heading: .default)
        case .naruto: result = .init(top: 0x853511, bottom: 0x2A130C, sidebar: 0x21140E, accent: 0xFFB364, secondary: 0xD2B9EF, card: 0x291A12, text: 0xFFF2DE, muted: 0xE0C8B0, heading: .default)
        case .fullmetalAlchemist: result = .init(top: 0xAD1B2B, bottom: 0x760F20, sidebar: 0x630E1A, accent: 0xFFE36A, secondary: 0xFAE9B5, card: 0x64111D, text: 0xFFF9E8, muted: 0xFCE3CE, heading: .serif)
        case .jjk: result = .init(top: 0x14272A, bottom: 0x080F15, sidebar: 0x0B171D, accent: 0xB3DDCE, secondary: 0xCAB7EF, card: 0x1B2B31, heading: .serif)
        }
        Self.paletteCache[self] = result
        return result
    }
    var symbol: String {
        switch self {
        case .original: return "waveform"
        case .constellation: return "sparkles"
        case .visual: return "scribble.variable"
        case .spiderman: return "burst"
        case .superman: return "shield.lefthalf.filled"
        case .blueLock: return "soccerball"
        case .haikyuu: return "volleyball"
        case .naruto: return "hurricane"
        case .fullmetalAlchemist: return "gearshape.2"
        case .jjk: return "bolt.shield"
        }
    }
    var detail: String {
        switch self {
        case .original: return "Native light, dark and Liquid Glass"
        case .constellation: return "Black sky, golden stars and icy-white starlight"
        case .visual: return "Ochre yellow, deep cobalt and music-poster art"
        case .spiderman: return "True black, vivid crimson and cobalt webs"
        case .superman: return "Royal blue, crimson cape and warm sunlight"
        case .blueLock: return "Striker blue, ink portrait and football"
        case .haikyuu: return "Painted charcoal, court orange and warm cream"
        case .naruto: return "Orange and black manga ink with chakra wind"
        case .fullmetalAlchemist: return "Bright crimson, alchemy yellow and machined steel"
        case .jjk: return "Jade mist, violet ink and charged seals"
        }
    }
}

private struct BeatsThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = MacBeatsAppTheme.original
}
extension EnvironmentValues {
    var macBeatsTheme: MacBeatsAppTheme {
        get { self[BeatsThemeEnvironmentKey.self] }
        set { self[BeatsThemeEnvironmentKey.self] = newValue }
    }

}

/// Decode the existing bundled texture once, at a bounded background size.
/// Command-line fixtures resolve the identical resource from their source tree;
/// an installed .app never searches the user's working directory for assets.
@MainActor enum BeatsThemeSurfaceAssets {
    static let charcoalURL: URL? = {
        if let bundled = Bundle.main.url(forResource: "CharcoalPaint", withExtension: "png") { return bundled }
        guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
        let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/CharcoalPaint.png")
        return FileManager.default.fileExists(atPath: fixture.path) ? fixture : nil
    }()
    static let charcoalImage: CGImage? = {
        guard let url = charcoalURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }()
}

struct BeatsCharcoalThemeTexture: View {
    var body: some View {
        GeometryReader { geometry in
            if let image = BeatsThemeSurfaceAssets.charcoalImage {
                Image(decorative: image, scale: 1, orientation: .up)
                    .resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// One static backdrop per gallery tile. Motion is supplied separately only
/// by the visible main window, never by a collection of theme thumbnails.
struct BeatsThemeBackdrop: View {
    let theme: MacBeatsAppTheme
    var separatesBlueLockForeground = false
    @Environment(\.beatsThemeArtPass) private var artPass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var upperArtworkOpacity: Double {
        switch theme {
        case .visual, .superman: 0.88
        case .blueLock: 0.76
        case .haikyuu: 0.70
        case .naruto: 0.74
        default: BeatsDetailedThemeArtwork.supports(theme) || artPass >= 19 ? 0.36 : 0.60
        }
    }
    var body: some View {
        let p = theme.palette
        ZStack {
            if theme == .original {
                // Tiny tonal steps let the native refinement sheet compare
                // material balance without turning Original into illustrated art.
                let progress = Double(artPass) / 20
                Color(nsColor: p.top)
                LinearGradient(colors: [Color(nsColor: p.card).opacity(0.03 + progress * 0.07),
                                        Color(nsColor: p.bottom).opacity(0.28 + progress * 0.12)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [Color(nsColor: p.top), Color(nsColor: p.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if theme == .haikyuu { BeatsCharcoalThemeTexture().opacity(0.42) }
                if (BeatsDetailedThemeArtwork.supports(theme) || artPass >= 2) && !(theme == .blueLock && separatesBlueLockForeground) {
                    BeatsThemeIllustration(theme: theme)
                    .mask(LinearGradient(colors: [.white.opacity(upperArtworkOpacity), .white, .white], startPoint: .top, endPoint: .bottom))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Native content uses standard material; Liquid Glass is reserved for controls
/// and navigation, following Apple's functional/content layer distinction.
struct BeatsSidebarSurface: View {
    let theme: MacBeatsAppTheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        if theme == .original && !reduceTransparency {
            Rectangle().fill(.regularMaterial)
        } else {
            ZStack {
                Color(nsColor: theme.palette.sidebar)
                if theme == .haikyuu {
                    BeatsCharcoalThemeTexture().opacity(reduceTransparency ? 0.20 : 0.42)
                    LinearGradient(colors: [.black.opacity(0.12), .clear, .black.opacity(0.22)], startPoint: .top, endPoint: .bottom)
                }
            }
        }
    }
}

private struct BeatsOriginalControlSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay(Capsule().stroke(Color(nsColor: .separatorColor), lineWidth: 0.6))
        } else if #available(macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.6))
        }
    }
}

struct BeatsThemeCardModifier: ViewModifier {
    var matte = false
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.beatsDesignRefinement) private var refinement
    @Environment(\.beatsThemeArtPass) private var artPass
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        let design=theme.design
        let surfacePass = artPass
        let sceneRevision = (min(20, max(1, artPass)) - 1) / 4
        // Spider-Man keeps its reviewed 1.21 printed-panel treatment exactly.
        let nearOpacity = theme == .spiderman ? 0.86 : [0.86, 0.84, 0.80, 0.76, 0.74][sceneRevision]
        let farOpacity = theme == .spiderman ? 0.90 : [0.90, 0.88, 0.86, 0.84, 0.82][sceneRevision]
        let shape=BeatsThemePanelShape(corner:refinement == 1 ? 18 : design.corner,cut:refinement == 1 ? 0 : design.cut)
        if theme == .original {
            content.background {
                if reduceTransparency || artPass < 14 {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape.fill(.regularMaterial)
                }
            }
            .overlay(shape.stroke(Color(nsColor: .separatorColor).opacity(0.35 + Double(artPass) * 0.012), lineWidth: 0.5 + Double(artPass) * 0.005))
            .shadow(color: .black.opacity(Double(artPass) * 0.0015), radius: CGFloat(artPass) * 0.25, y: 1)
        } else {
            content.background {
                if matte { BeatsPaintedControlSurface(theme: theme).clipShape(shape) }
                else {
                    LinearGradient(colors:[Color(nsColor:theme.palette.card.blended(withFraction:refinement >= 2 ? 0.035 : 0,of:theme.palette.accent) ?? theme.palette.card).opacity(reduceTransparency ? 1 : nearOpacity),Color(nsColor:theme.palette.card).opacity(reduceTransparency ? 1 : farOpacity)],startPoint:.topLeading,endPoint:.bottomTrailing).clipShape(shape)
                }
            }
                .overlay(shape.stroke(Color(nsColor:theme.palette.border),style:StrokeStyle(lineWidth:design.line,dash:theme == .constellation && refinement >= 2 ? [2,4] : [])))
                .overlay { if refinement >= 2 && [.spiderman,.fullmetalAlchemist,.haikyuu].contains(theme) { shape.stroke(Color(nsColor:theme.palette.accent).opacity(0.13),lineWidth:0.5).padding(4).allowsHitTesting(false) } }
                .overlay { if refinement >= 3 { BeatsThemeEdgeMarks(theme:theme) } }
                .overlay { if surfacePass >= 11 { BeatsThemeSurfaceEtching(theme: theme, pass: surfacePass).clipShape(shape) } }
        }
    }
}

/// Small panel details carry the theme into content cards without reducing the
/// reading area. They are static, vector backed and never receive pointer input.
private struct BeatsThemeSurfaceEtching: View {
    let theme: MacBeatsAppTheme
    let pass: Int
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let accent = Color(nsColor: theme.palette.accent)
            let secondary = Color(nsColor: theme.palette.secondary)
            func stroke(_ path: Path, _ ink: Color = .clear, _ opacity: Double = 0.18, _ width: CGFloat = 0.7) {
                context.stroke(path, with: .color((ink == .clear ? accent : ink).opacity(opacity)), lineWidth: width)
            }
            func line(_ a: CGPoint, _ b: CGPoint, _ ink: Color = .clear, _ opacity: Double = 0.18, _ width: CGFloat = 0.7) {
                var p = Path(); p.move(to: a); p.addLine(to: b); stroke(p, ink, opacity, width)
            }
            switch theme {
            case .constellation:
                for i in 0..<min(pass - 9, 10) {
                    let x = w - 18 - CGFloat(i) * 8
                    line(.init(x: x, y: 5), .init(x: x, y: i.isMultiple(of: 3) ? 10 : 7), secondary, 0.22)
                }
                if pass >= 16 { context.fill(Path(ellipseIn: CGRect(x: 9, y: h * 0.5, width: 2, height: 2)), with: .color(accent.opacity(0.65))) }
            case .visual:
                if pass >= 12 {
                    var p = Path(); p.move(to: .init(x: w - 79, y: h - 10))
                    p.addQuadCurve(to: .init(x: w - 14, y: h - 10), control: .init(x: w - 44, y: h - 28))
                    stroke(p, secondary, 0.32, 1.3)
                }
                if pass >= 15 { context.fill(Path(ellipseIn: CGRect(x: w - 8, y: h - 17, width: 3, height: 3)), with: .color(accent.opacity(0.55))) }
            case .spiderman:
                for i in 0..<min(pass - 9, 9) {
                    let x = w - 19 - CGFloat(i) * 5
                    line(.init(x: x, y: 5), .init(x: x - 9, y: 17), secondary, 0.16)
                }
                if pass >= 16 { line(.init(x: 6, y: h * 0.4), .init(x: 6, y: h * 0.68), accent, 0.6, 2) }
            case .superman:
                if pass >= 12 {
                    var p = Path(); p.addLines([.init(x: 9, y: h - 5), .init(x: 54, y: h - 5), .init(x: 62, y: h - 10), .init(x: 18, y: h - 10)]); p.closeSubpath()
                    context.fill(p, with: .color(accent.opacity(0.34)))
                }
                if pass >= 17 { for i in 0..<5 { line(.init(x: w - 10 - CGFloat(i) * 6, y: 7), .init(x: w - 17 - CGFloat(i) * 6, y: 13), secondary, 0.27) } }
            case .blueLock:
                if pass >= 12 { line(.init(x: 5, y: 26), .init(x: 5, y: 52), secondary, 0.65, 2) }
                if pass >= 15 { for i in 0..<5 { line(.init(x: w - 32 + CGFloat(i) * 4, y: h - 8), .init(x: w - 32 + CGFloat(i) * 4, y: h - 13), secondary, 0.42) } }
            case .haikyuu:
                if pass >= 12 { for i in 0..<min(8, pass - 8) { let x = CGFloat(i) * 7 + 12; line(.init(x: x, y: h - 13), .init(x: x, y: h - 8), secondary, 0.23) } }
                if pass >= 17 { line(.init(x: w - 9, y: 26), .init(x: w - 9, y: 47), accent, 0.64, 3) }
            case .naruto:
                if pass >= 12 { for i in 0..<3 { let x = w - CGFloat(i) * 8 - 14; line(.init(x: x, y: h - 16), .init(x: x - 4, y: h - 10), secondary, 0.3, 1.4) } }
                if pass >= 16 { context.fill(Path(ellipseIn: CGRect(x: 7, y: 20, width: 3, height: 3)), with: .color(accent.opacity(0.7))) }
            case .fullmetalAlchemist:
                if pass >= 12 {
                    for x in [CGFloat(8), w - 8] { for y in [CGFloat(8), h - 8] {
                        context.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(secondary.opacity(0.47)))
                    } }
                }
                if pass >= 16 { line(.init(x: w * 0.42, y: h - 3), .init(x: w * 0.58, y: h - 3), accent, 0.5, 1) }
            case .original, .jjk: break
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct BeatsAppThemePicker: View {
    @Binding var selection: MacBeatsAppTheme
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
            ForEach(MacBeatsAppTheme.allCases, id: \.self) { theme in
                BeatsThemeChoiceTile(theme: theme, selected: selection == theme) {
                    guard selection != theme else { return }
                    selection = theme
                }
            }
        }
    }
}

private struct BeatsThemeChoiceTile: View {
    let theme: MacBeatsAppTheme
    let selected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @BeatsUIState(wrappedValue: false) private var hovered: Bool
    var body: some View {
        let design = theme.design
        let shape = BeatsThemePanelShape(corner: design.corner, cut: design.cut)
        VStack(alignment: .leading, spacing: 11) {
            ZStack(alignment: .topLeading) {
                if BeatsDetailedThemeArtwork.supports(theme) {
                    Color(nsColor: theme.palette.bottom)
                    if theme == .haikyuu { BeatsCharcoalThemeTexture().opacity(0.42) }
                    Canvas { context, size in
                        BeatsDetailedThemeArtwork.drawShowcase(theme: theme,
                            pass: BeatsDetailedThemeArtwork.selectedPass(for: theme), context: &context, size: size)
                    }.allowsHitTesting(false)
                } else {
                    BeatsThemeBackdrop(theme: theme)
                }
                if theme == .original { BeatsNativeThemeMiniature() }
                HStack {
                    BeatsBrandMark(theme: theme).frame(width: 34, height: 34)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color(nsColor: selected ? theme.palette.accent : theme.palette.muted).opacity(selected ? 1 : 0.55))
                }.padding(10)
            }.frame(height: 84).clipShape(RoundedRectangle(cornerRadius: max(4, design.corner * 0.55)))
            Text(theme.rawValue).beatsFont(17, weight: design.headingWeight, heading: true)
                .tracking(design.headingTracking * 0.4).foregroundStyle(Color(nsColor: theme.palette.text))
            Text(theme.detail).beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted))
                .lineLimit(2).frame(minHeight: 28, alignment: .top)
            HStack(spacing: 5) {
                ForEach(0..<3) { index in
                    Capsule().fill(Color(nsColor: [theme.palette.accent, theme.palette.secondary, theme.palette.sidebar][index]))
                        .frame(width: 26, height: 5)
                }
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background { BeatsPaintedControlSurface(theme: theme).clipShape(shape) }
            .overlay(shape.stroke(Color(nsColor: selected || hovered ? theme.palette.accent : theme.palette.border).opacity(selected ? 0.95 : hovered ? 0.65 : 0.75), lineWidth: selected ? 1.6 : 0.8))
            .overlay(BeatsSelectionControl(identifier: "app-theme-hit-\(theme.rawValue)", label: theme.rawValue + " app theme",
                selected: selected, help: theme.detail, action: action).allowsWindowActivationEvents())
            .offset(y: hovered && !reduceMotion ? -1 : 0)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
            .environment(\.macBeatsTheme, theme)
    }
}

private struct BeatsNativeThemeMiniature: View {
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .controlAccentColor).opacity(0.13)).frame(width: 28)
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .controlBackgroundColor))
            }
        }.padding(.leading, 51).padding(.trailing, 36).padding(.vertical, 14)
    }
}


/// AppKit accepts the first click when this window was inactive. Its full card
/// bounds also include padding; the SwiftUI card remains an inexpensive visual.
struct BeatsSelectionControl: NSViewRepresentable {
    let identifier: String
    let label: String
    let selected: Bool
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    func makeNSView(context: Context) -> BeatsSelectionButton { BeatsSelectionButton() }
    func updateNSView(_ view: BeatsSelectionButton, context: Context) {
        view.onPress = action
        view.isEnabled = enabled
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        view.setAccessibilityLabel(label)
        view.setAccessibilityValue(selected ? "Selected" : "Not selected")
        view.toolTip = help
    }
}

/// One visible-choice vocabulary for preferences: the full tile is the native
/// target, selection has a check mark, and disabled settings stay disabled.
struct BeatsPreferenceChoice<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let detail: String
    let symbol: String
    let identifier: String
    var fontName: String? = nil
    var isEnabled = true
    var lightMode: AmbientAnimationMode? = nil
    var id: Value { value }
}

struct BeatsPreferenceGallery<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let choices: [BeatsPreferenceChoice<Value>]
    var columnCount: Int? = nil
    private var columns: [GridItem] {
        if let columnCount { return Array(repeating: GridItem(.flexible(), spacing: 12), count: min(4, max(1, columnCount))) }
        return [GridItem(.adaptive(minimum: 148), spacing: 12)]
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(choices) { choice in
                BeatsPreferenceTile(label: label, choice: choice, selected: selection == choice.value) {
                    guard choice.isEnabled, selection != choice.value else { return }
                    selection = choice.value
                }.disabled(!choice.isEnabled)
            }
        }
    }
}

private struct BeatsPreferenceTile<Value: Hashable>: View {
    let label: String
    let choice: BeatsPreferenceChoice<Value>
    let selected: Bool
    let action: () -> Void
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @BeatsUIState(wrappedValue: false) private var hovered: Bool
    private var accent: Color { Color(nsColor: theme.palette.accent) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let mode = choice.lightMode {
                BeatsLightChoiceArtwork(mode: mode, accent: accent, secondary: Color(nsColor: theme.palette.secondary))
                    .frame(height: 64)
            } else if let font = choice.fontName {
                Text("Aa あ").font(Font(previewFont(font))).foregroundStyle(Color(nsColor: theme.palette.text))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(accent.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack(alignment: .center, spacing: 8) {
                if choice.fontName == nil && choice.lightMode == nil {
                    Image(systemName: choice.symbol).font(.system(size: 17, weight: .medium))
                        .foregroundStyle(accent).frame(width: 24, height: 24)
                }
                Text(choice.title).beatsFont(12, weight: .semibold).lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? accent : Color(nsColor: theme.palette.muted).opacity(0.45))
            }
            Text(choice.detail).beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted))
                .lineLimit(2).frame(maxWidth: .infinity, minHeight: 27, alignment: .topLeading)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .background(selected ? accent.opacity(0.10) : Color(nsColor: theme.palette.text).opacity(hovered ? 0.055 : 0.025), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? accent.opacity(0.65) : Color(nsColor: theme.palette.text).opacity(hovered ? 0.22 : 0.12), lineWidth: selected ? 1.4 : 1))
            .overlay(BeatsSelectionControl(identifier: choice.identifier, label: label + ": " + choice.title,
                selected: selected, help: choice.detail, action: action).allowsWindowActivationEvents())
            .opacity(enabled ? 1 : 0.42)
            .onHover { hovered = enabled && $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
    }

    private func previewFont(_ name: String) -> NSFont {
        let base = NSFont.systemFont(ofSize: 30, weight: .medium)
        if name == "SF Pro" { return base }
        if name == "SF Rounded" || name == "New York" {
            let design: NSFontDescriptor.SystemDesign = name == "SF Rounded" ? .rounded : .serif
            return base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: 30) } ?? base
        }
        return NSFont(name: name, size: 30) ?? base
    }
}

/// Static vector miniatures describe each lighting choice without starting
/// separate audio/GPU renderers just to browse a preference.
private struct BeatsLightChoiceArtwork: View {
    let mode: AmbientAnimationMode
    let accent: Color
    let secondary: Color
    var body: some View {
        Canvas { context, size in
            let selectedVersion = mode.fixedVersion ?? .four
            let screen = CGRect(x: 8, y: 5, width: max(1, size.width - 16), height: max(1, size.height - 10))
            let outline = Path(roundedRect: screen, cornerRadius: 8)
            context.fill(outline, with: .color(.black.opacity(0.16)))
            context.stroke(outline, with: .color(accent.opacity(mode == .still ? 0.75 : 0.22)), lineWidth: 2)
            switch mode {
            case .perimeter:
                context.stroke(outline.trimmedPath(from: 0.08, to: 0.55), with: .linearGradient(Gradient(colors: [secondary.opacity(0.2), accent]), startPoint: CGPoint(x: screen.minX, y: screen.maxY), endPoint: CGPoint(x: screen.maxX, y: screen.minY)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: screen.maxX - 5, y: screen.minY + 13, width: 5, height: 5)), with: .color(accent))
            case .wavePerimeter:
                let strength = CGFloat(selectedVersion.rawValue - 1)
                let tint = GraphicsContext.Shading.linearGradient(Gradient(colors: [secondary, accent, secondary]), startPoint: CGPoint(x: screen.minX, y: screen.minY), endPoint: CGPoint(x: screen.maxX, y: screen.maxY))
                let depth = 8 + strength * 2.5
                var water = Path()
                water.move(to: CGPoint(x: screen.minX, y: screen.minY))
                water.addLine(to: CGPoint(x: screen.maxX, y: screen.minY))
                water.addCurve(to: CGPoint(x: screen.midX + screen.width * 0.18, y: screen.minY + depth * 0.65), control1: CGPoint(x: screen.maxX - 8, y: screen.minY + depth * 0.1), control2: CGPoint(x: screen.midX + screen.width * 0.28, y: screen.minY + depth * 1.5))
                water.addCurve(to: CGPoint(x: screen.midX - screen.width * 0.15, y: screen.minY + depth), control1: CGPoint(x: screen.midX + 8, y: screen.minY + depth * 0.1), control2: CGPoint(x: screen.midX - 9, y: screen.minY + depth * 1.65))
                water.addCurve(to: CGPoint(x: screen.minX, y: screen.minY + depth * 0.45), control1: CGPoint(x: screen.minX + screen.width * 0.18, y: screen.minY + depth * 0.25), control2: CGPoint(x: screen.minX + 5, y: screen.minY + depth))
                water.closeSubpath()
                context.clip(to: outline)
                context.fill(water, with: tint)
                var reflection = Path()
                reflection.move(to: CGPoint(x: screen.minX + 8, y: screen.minY + 3))
                reflection.addCurve(to: CGPoint(x: screen.midX + screen.width * 0.22, y: screen.minY + 4), control1: CGPoint(x: screen.minX + screen.width * 0.28, y: screen.minY + depth * 0.7), control2: CGPoint(x: screen.midX, y: screen.minY + 1))
                context.stroke(reflection, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            case .plasmaStorm:
                let count = selectedVersion.rawValue + 1
                for index in 0..<count {
                    let start = screen.minX + CGFloat(index) * screen.width / CGFloat(count)
                    var arc = Path(); arc.move(to: CGPoint(x: start, y: screen.minY + 2))
                    arc.addLines([CGPoint(x: start + 6, y: screen.minY + 8), CGPoint(x: start + 13, y: screen.minY + 3), CGPoint(x: start + 18, y: screen.minY + 14), CGPoint(x: start + 25, y: screen.minY + 6)])
                    context.stroke(arc, with: .color(index.isMultiple(of: 2) ? accent : secondary), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                }
            case .cometTrail:
                let reach = CGFloat(0.14 + Double(selectedVersion.rawValue) * 0.03)
                for start in [CGFloat(0.02), 0.51] {
                    context.stroke(outline.trimmedPath(from: start, to: start + reach), with: .linearGradient(Gradient(colors: [secondary.opacity(0), accent]), startPoint: CGPoint(x: screen.minX, y: screen.maxY), endPoint: CGPoint(x: screen.maxX, y: screen.minY)), style: StrokeStyle(lineWidth: 2 + CGFloat(selectedVersion.rawValue) * 0.45, lineCap: .round))
                }
                context.fill(Path(ellipseIn: CGRect(x: screen.maxX - 5, y: screen.minY + 12, width: 5, height: 5)), with: .color(accent))
                context.fill(Path(ellipseIn: CGRect(x: screen.minX, y: screen.maxY - 17, width: 5, height: 5)), with: .color(secondary))
            case .emberWake:
                for index in 0..<(2 + selectedVersion.rawValue) {
                    let x = screen.minX + 7 + CGFloat(index) * max(4, (screen.width - 14) / CGFloat(2 + selectedVersion.rawValue))
                    var flame = Path(); flame.move(to: CGPoint(x: x - 4, y: screen.maxY - 2))
                    flame.addCurve(to: CGPoint(x: x + 1, y: screen.maxY - 17 - CGFloat(index % 3) * 4), control1: CGPoint(x: x - 8, y: screen.maxY - 13), control2: CGPoint(x: x + 7, y: screen.maxY - 9))
                    flame.addCurve(to: CGPoint(x: x + 4, y: screen.maxY - 2), control1: CGPoint(x: x - 1, y: screen.maxY - 9), control2: CGPoint(x: x + 9, y: screen.maxY - 7))
                    context.stroke(flame, with: .color(index.isMultiple(of: 2) ? accent : secondary), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            case .musicSync:
                for index in 0..<9 {
                    let height = CGFloat([12, 22, 16, 32, 40, 26, 34, 18, 10][index])
                    let x = screen.midX + CGFloat(index - 4) * 8
                    context.stroke(Path(roundedRect: CGRect(x: x - 1.5, y: screen.midY - height / 2, width: 3, height: height), cornerRadius: 1.5), with: .color(index.isMultiple(of: 2) ? accent : secondary), lineWidth: 1)
                }
            case .standard:
                for inset: CGFloat in [3, 7, 11] {
                    context.stroke(Path(roundedRect: screen.insetBy(dx: inset, dy: inset / 2), cornerRadius: 7), with: .color(accent.opacity(0.55 - inset * 0.025)), lineWidth: 2)
                }
            case .idle:
                for offset: CGFloat in [-5, 4, 13] {
                    var line = Path(); line.move(to: CGPoint(x: screen.minX + 8, y: screen.midY + offset))
                    line.addCurve(to: CGPoint(x: screen.maxX - 8, y: screen.midY - offset / 2), control1: CGPoint(x: screen.midX - 20, y: screen.minY + 5), control2: CGPoint(x: screen.midX + 20, y: screen.maxY - 3))
                    context.stroke(line, with: .color(offset == 4 ? accent : secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                }
            case .still:
                context.stroke(Path(roundedRect: screen.insetBy(dx: 4, dy: 4), cornerRadius: 6), with: .color(secondary.opacity(0.4)), lineWidth: 1)
            }
        }.accessibilityHidden(true)
    }
}
final class BeatsSelectionButton: NSButton {
    var onPress: (() -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""; isBordered = false; bezelStyle = .regularSquare
        target = self; action = #selector(pressed)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {}
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 13, yRadius: 13).fill() }
    override var focusRingMaskBounds: NSRect { bounds }
    override func mouseDown(with event: NSEvent) {
        // Selection grids commit on press, before a lookup/theme update can
        // replace a tracking button. Keyboard and accessibility use NSButton's
        // ordinary target/action path below.
        guard isEnabled else { return }
        if let action { sendAction(action, to: target) }
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, let action else { return false }
        return sendAction(action, to: target)
    }
    override func keyDown(with event: NSEvent) {
        guard isEnabled else { return }
        if event.keyCode == 49 || event.keyCode == 36 {
            if !event.isARepeat, let action { sendAction(action, to: target) }
        } else { super.keyDown(with: event) }
    }
    @objc private func pressed() {
        guard isEnabled else { return }
        onPress?()
    }
}

/// Embedded SwiftUI scroll containers can claim a click before a representable
/// control sees it. Resolve only our native selection buttons in clipped card
/// rectangles; every other control retains normal SwiftUI event routing.
final class BeatsThemeHostingView<Content: View>: NSHostingView<Content> {
    var themeInputEnabled: () -> Bool = { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard themeInputEnabled(), bounds.contains(local), visibleRect.contains(local) else { return super.hitTest(point) }
        if let button = themeButton(in: self, at: local) { return button }
        return super.hitTest(point)
    }
    private func themeButton(in view: NSView, at point: NSPoint) -> BeatsSelectionButton? {
        for child in view.subviews.reversed() {
            guard !child.isHiddenOrHasHiddenAncestor else { continue }
            if let button = child as? BeatsSelectionButton, button.isEnabled,
               button.bounds.contains(button.convert(point, from: self)), button.visibleRect.contains(button.convert(point, from: self)) {
                if let clip = button.enclosingScrollView?.contentView,
                   !clip.bounds.contains(clip.convert(point, from: self)) { continue }
                return button
            }
            if let button = themeButton(in: child, at: point) { return button }
        }
        return nil
    }
}
