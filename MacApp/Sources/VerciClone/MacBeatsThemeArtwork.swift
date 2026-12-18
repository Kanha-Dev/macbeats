import AppKit
import SwiftUI

/// Five cumulative scene revisions retain the large, connected 1.21 artwork.
/// Legacy 1...20 fixture values map onto five explicit construction stages;
/// the reviewed stage is used by production without a user-facing switch.
struct BeatsThemeArtDirection: Equatable {
    let theme: MacBeatsAppTheme
    let revision: Int
    static let reviewPasses = [4, 8, 12, 16, 20]
    static func candidate(theme: MacBeatsAppTheme, pass: Int) -> Self {
        .init(theme: theme, revision: (min(20, max(1, pass)) + 3) / 4)
    }
    static func candidateNames(for theme: MacBeatsAppTheme) -> [String] {
        switch theme {
        case .superman: BeatsSupermanArtwork.revisionNames
        case .blueLock: BeatsBlueLockArtwork.revisionNames
        case .haikyuu: BeatsHaikyuuArtwork.revisionNames
        case .constellation: BeatsConstellationArtwork.motionRevisionNames
        case .fullmetalAlchemist: BeatsFullmetalArtwork.motionRevisionNames
        case .visual, .jjk: ["Cobalt listening-room foundation", "Reel and groove mechanisms", "Connected print and signal", "Reflected light and peak detail", "Balanced mechanical rhythm"]
        case .spiderman: ["Restored comic linework", "Thread and leg articulation", "Inhabited city and silk paths", "Tapered light and web detail", "Balanced nocturnal choreography"]
        case .naruto: ["Restored chakra mural", "Steel and seal currents", "Connected nine-tail energy", "Forged light and rim detail", "Balanced ink and chakra rhythm"]
        case .original: ["Semantic system foundation", "Quiet inset hierarchy", "Native material grouping", "Glass and focus balance", "Resolved native surfaces"]
        }
    }
    var layoutName: String { Self.candidateNames(for: theme)[revision - 1] }

}

enum BeatsDetailedThemeArtwork {
    static func supports(_ theme: MacBeatsAppTheme) -> Bool { theme == .fullmetalAlchemist || theme == .visual || theme == .superman || theme == .naruto || theme == .haikyuu || theme == .blueLock || theme == .constellation || theme == .spiderman }
    static func selectedPass(for theme: MacBeatsAppTheme) -> Int {
        return 20
    }
    static func candidateNames(for theme: MacBeatsAppTheme) -> [String] {
        BeatsThemeArtDirection.candidateNames(for: theme)
    }
    static func motifBounds(theme: MacBeatsAppTheme, size: CGSize, pass: Int) -> [CGRect] {
        switch theme {
        case .fullmetalAlchemist:return BeatsFullmetalArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .visual:return BeatsVisualArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .superman:return BeatsSupermanArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .naruto:return BeatsNarutoArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .haikyuu:return BeatsHaikyuuArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .blueLock:return BeatsBlueLockArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .constellation:return BeatsConstellationArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        case .spiderman:return BeatsSpidermanArtwork.motifBounds(size:size,direction:.candidate(theme:theme,pass:pass))
        default:return []
        }
    }
    @discardableResult static func drawShowcase(theme: MacBeatsAppTheme, pass: Int,
                                                context: inout GraphicsContext, size: CGSize) -> Bool {
        switch theme {
        case .fullmetalAlchemist:BeatsFullmetalArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .visual:BeatsVisualArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .superman:BeatsSupermanArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .naruto:BeatsNarutoArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .haikyuu:BeatsHaikyuuArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .blueLock:BeatsBlueLockArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .constellation:BeatsConstellationArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .spiderman:BeatsSpidermanArtwork.drawShowcase(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        default:return false
        }
    }
    /// Original has no illustration. The eight illustrated themes each use
    /// their own reviewed renderer; retired raw values resolve at the caller.
    @discardableResult static func draw(theme: MacBeatsAppTheme, pass: Int,
                                        in context: inout GraphicsContext, size: CGSize) -> Bool {
        switch theme {
        case .fullmetalAlchemist:BeatsFullmetalArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .visual:BeatsVisualArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .superman:BeatsSupermanArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .naruto:BeatsNarutoArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .haikyuu:BeatsHaikyuuArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .blueLock:BeatsBlueLockArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .constellation:BeatsConstellationArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        case .spiderman:BeatsSpidermanArtwork.draw(context:&context,size:size,direction:.candidate(theme:theme,pass:pass));return true
        default:return false
        }
    }
}

/// Normalized vector tools shared by individually authored theme leaves. No
/// drawing timer, image cache, system preference or input handler lives here.
enum BeatsArtworkVector {
    static func rgb(_ value: UInt32) -> Color {
        .init(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    static func polygon(_ points: [CGPoint]) -> Path {
        var p = Path(); p.addLines(points); p.closeSubpath(); return p
    }
    static func line(_ points: [CGPoint]) -> Path { var p = Path(); p.addLines(points); return p }
    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, corner: CGFloat = 0) -> Path {
        Path(roundedRect: .init(x: x, y: y, width: w, height: h), cornerRadius: corner)
    }
    static func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
        Path(ellipseIn: .init(x: x, y: y, width: w, height: h))
    }
    static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        ellipse(x-r, y-r, r*2, r*2)
    }
    static func stroke(_ path: Path, _ c: inout GraphicsContext, _ color: Color,
                       width: CGFloat = 0.012, opacity: Double = 1, dash: [CGFloat] = []) {
        c.stroke(path, with: .color(color.opacity(opacity)),
                 style: .init(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }
    static func fill(_ path: Path, _ c: inout GraphicsContext, _ color: Color, opacity: Double = 1) {
        c.fill(path, with: .color(color.opacity(opacity)))
    }
    static func place(_ source: GraphicsContext, size: CGSize, center: CGPoint,
                      radius: CGFloat, rotation: Double = 0) -> GraphicsContext {
        var c = source
        c.translateBy(x: center.x * size.width, y: center.y * size.height)
        c.rotate(by: .degrees(rotation)); c.scaleBy(x: radius, y: radius)
        return c
    }
}
