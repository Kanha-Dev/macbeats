import AppKit
import SwiftUI

/// The six rounded bars are the app icon's invariant signature. Theme artwork
/// lives around that signature; a franchise emblem never replaces Mac Beats.
@MainActor enum BeatsBrandArtwork {
    static let coreHeights: [CGFloat] = [18, 34, 53, 64, 43, 24]
    static let revisionNames = ["Shared signature", "Palette balance", "Authored edge artwork", "Paint and engraving", "Resolved small-size identity"]
    static func corePaths() -> [CGPath] {
        coreHeights.enumerated().map { index, height in
            CGPath(roundedRect: .init(x: 17 + CGFloat(index) * 11, y: 50 - height / 2, width: 7, height: height),
                   cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
        }
    }
    static func draw(context c: CGContext, theme: MacBeatsAppTheme, size: CGSize, revision: Int = 5) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        let r = min(5, max(1, revision)), p = theme.palette
        c.saveGState(); defer { c.restoreGState() }
        c.scaleBy(x: size.width / 100, y: size.height / 100)
        let tile = CGPath(roundedRect: .init(x: 2, y: 2, width: 96, height: 96), cornerWidth: 21, cornerHeight: 21, transform: nil)
        c.addPath(tile); c.clip(); c.setFillColor((theme == .original ? rgb(0x090B14) : p.sidebar).cgColor); c.fill(.init(x: 0, y: 0, width: 100, height: 100))
        c.setLineCap(.round); c.setLineJoin(.round)
        if r >= 3, theme != .original, size.width >= 22 { edgeArtwork(c, theme: theme, accent: p.accent, secondary: p.secondary, revision: r) }
        if theme == .original, r >= 3 {
            c.addPath(CGPath(roundedRect: .init(x: 5, y: 5, width: 90, height: 90), cornerWidth: 18, cornerHeight: 18, transform: nil))
            c.setStrokeColor(NSColor.white.withAlphaComponent(0.045).cgColor); c.setLineWidth(0.65); c.strokePath()
        }
        if r >= 4 {
            for i in 0..<48 {
                let x = CGFloat((i * 37 + 13) % 97), y = CGFloat((i * 53 + 29) % 97)
                stroke(c, [.init(x: x, y: y), .init(x: x + 2 + CGFloat(i % 7), y: y - 0.7)], theme == .original ? .white : p.text, width: 0.5, alpha: theme == .original ? 0.018 : 0.035)
            }
        }
        let colors = coreColors(theme, revision: r)
        for (index, path) in corePaths().enumerated() {
            c.setFillColor(colors[index].cgColor); c.addPath(path); c.fillPath()
            if theme == .original, r >= 2 {
                c.saveGState(); c.addPath(path); c.clip()
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                    rgb(0xFA528F).cgColor, rgb(0xAD87FF).cgColor, rgb(0x40D4F2).cgColor
                ] as CFArray, locations: [0, 0.52, 1])!
                c.drawLinearGradient(gradient, start: .init(x: 20, y: 78), end: .init(x: 76, y: 21), options: [])
                c.restoreGState()
            } else if r >= 4, size.width >= 22 {
                c.saveGState(); c.addPath(path); c.clip()
                for j in 0..<4 {
                    let y = CGFloat(21 + j * 17 + index % 3)
                    stroke(c, [.init(x: 15, y: y), .init(x: 84, y: y - 3)], p.sidebar, width: 0.48, alpha: 0.10)
                }
                c.restoreGState()
            }
        }
        c.addPath(tile); c.setStrokeColor((theme == .original ? NSColor.white : p.text).withAlphaComponent(theme == .original ? 0.10 : r >= 5 ? 0.17 : 0.10).cgColor)
        c.setLineWidth(r >= 5 ? 0.9 : 0.65); c.strokePath()
    }
    static func image(theme: MacBeatsAppTheme, size: CGFloat, scale: CGFloat = 2) -> NSImage {
        let pixels = max(1, Int(size * scale))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let graphics = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = graphics
        // Match Canvas's top-left coordinates in this unflipped AppKit bitmap.
        graphics.cgContext.translateBy(x: 0, y: CGFloat(pixels))
        graphics.cgContext.scaleBy(x: 1, y: -1)
        draw(context: graphics.cgContext, theme: theme, size: .init(width: CGFloat(pixels), height: CGFloat(pixels)))
        NSGraphicsContext.restoreGraphicsState()
        rep.size = .init(width: size, height: size)
        let image = NSImage(size: .init(width: size, height: size)); image.addRepresentation(rep)
        image.accessibilityDescription = "Mac Beats"; return image
    }
    static func templateImage() -> NSImage {
        let paths = corePaths()
        let image = NSImage(size: .init(width: 20, height: 20), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState(); defer { c.restoreGState() }
            c.translateBy(x: 1, y: 1); c.scaleBy(x: 18 / 64, y: 18 / 64); c.translateBy(x: -16, y: -18)
            c.setFillColor(NSColor.white.cgColor)
            for path in paths { c.addPath(path); c.fillPath() }
            return true
        }
        image.isTemplate = true; image.accessibilityDescription = "Mac Beats"; return image
    }
    private static func rgb(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    private static func coreColors(_ theme: MacBeatsAppTheme, revision: Int) -> [NSColor] {
        let p = theme.palette
        guard revision >= 2 else { return Array(repeating: p.accent, count: 6) }
        switch theme {
        case .spiderman: return [p.secondary, p.accent, p.accent, p.text, p.accent, p.secondary]
        case .superman: return [rgb(0xF04451), p.accent, rgb(0xED354A), p.accent, rgb(0xF04451), p.text]
        case .constellation, .blueLock: return [p.secondary, p.accent, p.accent, p.text, p.accent, p.secondary]
        case .visual: return [p.accent, p.secondary, p.accent, p.accent, p.secondary, p.accent]
        case .haikyuu, .naruto, .fullmetalAlchemist: return [p.accent, p.secondary, p.accent, p.accent, p.secondary, p.accent]
        case .original, .jjk: return Array(repeating: p.accent, count: 6)
        }
    }
    private static func stroke(_ c: CGContext, _ points: [CGPoint], _ color: NSColor, width: CGFloat = 1, alpha: CGFloat = 0.5) {
        guard let first = points.first else { return }; c.beginPath(); c.move(to: first)
        for point in points.dropFirst() { c.addLine(to: point) }
        c.setLineWidth(width); c.setStrokeColor(color.withAlphaComponent(alpha).cgColor); c.strokePath()
    }
    private static func edgeArtwork(_ c: CGContext, theme: MacBeatsAppTheme, accent: NSColor, secondary: NSColor, revision: Int) {
        switch theme {
        case .spiderman:
            for i in 0...4 { stroke(c, [.init(x: 96, y: 3), .init(x: 72 + CGFloat(i) * 6, y: 31 - CGFloat(i) * 4)], secondary, width: 0.8, alpha: 0.55) }
            for j in 1...3 {
                let a = CGFloat(j) * 7
                let p = CGMutablePath(); p.move(to: .init(x: 96 - a, y: 3)); p.addQuadCurve(to: .init(x: 96, y: 3 + a), control: .init(x: 94 - a, y: 3 + a))
                c.addPath(p); c.setStrokeColor(accent.withAlphaComponent(0.42).cgColor); c.setLineWidth(0.65); c.strokePath()
            }
        case .constellation:
            let points = [CGPoint(x: 10, y: 17), .init(x: 18, y: 8), .init(x: 32, y: 13)]
            stroke(c, points, secondary, width: 0.7, alpha: 0.45)
            for p in points { c.setFillColor(accent.cgColor); c.fillEllipse(in: .init(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2)) }
            stroke(c, [.init(x: 77, y: 89), .init(x: 83, y: 83), .init(x: 90, y: 87)], rgb(0xB29BEB), width: 0.7, alpha: 0.65)
        case .visual:
            c.setStrokeColor(secondary.withAlphaComponent(0.6).cgColor); c.setLineWidth(1.1)
            c.strokeEllipse(in: .init(x: 72, y: 6, width: 17, height: 17)); c.strokeEllipse(in: .init(x: 77, y: 11, width: 7, height: 7))
            stroke(c, [.init(x: 9, y: 83), .init(x: 14, y: 77), .init(x: 18, y: 86), .init(x: 24, y: 81)], accent, width: 1.8, alpha: 0.65)
        case .superman:
            let p = CGMutablePath(); p.move(to: .init(x: 6, y: 76)); p.addCurve(to: .init(x: 91, y: 89), control1: .init(x: 33, y: 90), control2: .init(x: 63, y: 72))
            c.addPath(p); c.setStrokeColor(rgb(0xF2414F).withAlphaComponent(0.6).cgColor); c.setLineWidth(5); c.strokePath()
            stroke(c, [.init(x: 81, y: 7), .init(x: 81, y: 17)], accent, width: 1, alpha: 0.7)
            stroke(c, [.init(x: 76, y: 12), .init(x: 86, y: 12)], accent, width: 1, alpha: 0.7)
        case .blueLock:
            stroke(c, [.init(x: 6, y: 27), .init(x: 6, y: 9), .init(x: 24, y: 9)], secondary, width: 1.6, alpha: 0.7)
            stroke(c, [.init(x: 77, y: 92), .init(x: 92, y: 92), .init(x: 92, y: 77)], accent, width: 1.4, alpha: 0.65)
            c.setStrokeColor(secondary.withAlphaComponent(0.55).cgColor); c.setLineWidth(0.8); c.strokeEllipse(in: .init(x: 76, y: 8, width: 10, height: 10))
        case .haikyuu:
            for x in stride(from: CGFloat(7), through: 34, by: 7) { stroke(c, [.init(x: x, y: 7), .init(x: x + 1, y: 16)], secondary, width: 0.65, alpha: 0.45) }
            stroke(c, [.init(x: 7, y: 9), .init(x: 34, y: 9)], accent, width: 1.3, alpha: 0.65)
            stroke(c, [.init(x: 76, y: 91), .init(x: 88, y: 84), .init(x: 91, y: 76)], accent, width: 2.3, alpha: 0.65)
        case .naruto:
            let p = CGMutablePath(); p.move(to: .init(x: 77, y: 8)); p.addCurve(to: .init(x: 88, y: 18), control1: .init(x: 94, y: 3), control2: .init(x: 94, y: 24)); p.addQuadCurve(to: .init(x: 83, y: 13), control: .init(x: 79, y: 18))
            c.addPath(p); c.setStrokeColor(accent.withAlphaComponent(0.7).cgColor); c.setLineWidth(1.8); c.strokePath()
            stroke(c, [.init(x: 6, y: 88), .init(x: 25, y: 81)], secondary, width: 1, alpha: 0.45)
        case .fullmetalAlchemist:
            c.setStrokeColor(accent.withAlphaComponent(0.6).cgColor); c.setLineWidth(0.75)
            c.strokeEllipse(in: .init(x: 75, y: 6, width: 17, height: 17)); c.strokeEllipse(in: .init(x: 78, y: 9, width: 11, height: 11))
            stroke(c, [.init(x: 7, y: 84), .init(x: 26, y: 84)], secondary, width: 1, alpha: 0.55)
        case .original, .jjk: break
        }
    }
}

struct BeatsBrandMark: View {
    let theme: MacBeatsAppTheme
    var revision: Int = 5
    var body: some View {
        Canvas { context, size in
            context.withCGContext { BeatsBrandArtwork.draw(context: $0, theme: theme, size: size, revision: revision) }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Static, low-contrast pigment and bristle strokes, without a specular ramp.
struct BeatsPaintedControlSurface: View {
    let theme: MacBeatsAppTheme
    var pressed = false
    var revision: Int = 5
    var body: some View {
        Canvas { context, size in
            let p = theme.palette
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(nsColor: p.card)))
            guard theme != .original else { return }
            for i in 0..<(revision >= 4 ? 36 : revision >= 2 ? 20 : 8) {
                let x = CGFloat((i * 37 + 11) % 101) / 101 * size.width
                let y = CGFloat((i * 23 + 7) % 97) / 97 * size.height
                var path = Path(); path.move(to: .init(x: x, y: y))
                path.addQuadCurve(to: .init(x: x + 7 + CGFloat(i % 9), y: y - 1.1), control: .init(x: x + 4, y: y - 2))
                context.stroke(path, with: .color(Color(nsColor: i % 4 == 0 ? p.accent : p.text).opacity(pressed ? 0.095 : 0.045)),
                               style: .init(lineWidth: i % 5 == 0 ? 1.3 : 0.45, lineCap: .round))
            }
            if revision >= 3 {
                var scumble = Path(); scumble.move(to: .init(x: -8, y: size.height * 0.78))
                scumble.addCurve(to: .init(x: size.width + 8, y: size.height * 0.57), control1: .init(x: size.width * 0.25, y: size.height * 0.48), control2: .init(x: size.width * 0.68, y: size.height * 0.91))
                context.stroke(scumble, with: .color(Color(nsColor: p.accent).opacity(pressed ? 0.09 : 0.035)), style: .init(lineWidth: 5, lineCap: .round))
            }
            if revision >= 5 {
                for i in 0..<14 {
                    let x = CGFloat((i * 47 + 3) % 103) / 103 * size.width
                    let y = CGFloat((i * 31 + 13) % 101) / 101 * size.height
                    context.fill(Path(ellipseIn: .init(x: x, y: y, width: 0.6, height: 0.45)),
                                 with: .color(Color(nsColor: p.sidebar).opacity(0.20)))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
