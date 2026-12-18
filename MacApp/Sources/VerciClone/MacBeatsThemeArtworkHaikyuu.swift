import AppKit
import ImageIO
import SwiftUI

/// Charcoal court atlas, built on the connected 1.21 ball/net/rally composition.
/// Equipment and a crow feather replace every human figure. All ink stays open
/// so the shared painterly surface remains visible through the illustration.
enum BeatsHaikyuuArtwork {
    private typealias V = BeatsArtworkVector
    private static let orange = V.rgb(0xF3943E), bright = V.rgb(0xFFD095)
    private static let cream = V.rgb(0xEEE2C9), gray = V.rgb(0x929590)
    static let motionElements = ["ball-panels", "serve-trace", "feather-drift", "net-ripple"]
    static let flagCandidateNames = ["Wall banner", "Courtside banner", "Charcoal wall hanging"]
    static let selectedFlagTreatment = 3
    /// The user's supplied bitmap is decoded once. Installed apps only use
    /// bundled resources; command-line artwork fixtures may use MacApp/Resources.
    static let flagResourceURL: URL? = {
        if let bundled = Bundle.main.url(forResource: "KarasunoFlag", withExtension: "png") { return bundled }
        guard Bundle.main.bundleURL.pathExtension != "app" else { return nil }
        let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/KarasunoFlag.png")
        return FileManager.default.fileExists(atPath: fixture.path) ? fixture : nil
    }()
    private static let flagImage: CGImage? = {
        guard let url = flagResourceURL,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }()
    static var flagPixelSize: CGSize? {
        flagImage.map { .init(width: $0.width, height: $0.height) }
    }
    static let revisionNames = ["Restored charcoal court", "Equipment and feather contours", "Connected rally perspective", "Pigment and tension detail", "Resolved court motion"]

    static func motionAnchor(size: CGSize) -> CGPoint { .init(x: size.width * 0.84, y: size.height * 0.27) }
    static func motionScale(size: CGSize) -> CGFloat { min(size.width, size.height) * 0.20 }
    private static func featherAnchor(_ s: CGSize) -> CGPoint { .init(x: s.width * 0.17, y: s.height * 0.65) }
    private static func netAnchor(_ s: CGSize) -> CGPoint { .init(x: s.width * 0.70, y: s.height * 0.94) }
    static func motifBounds(size: CGSize, direction: BeatsThemeArtDirection) -> [CGRect] {
        let u = min(size.width, size.height)
        return [(0.84, 0.27, 0.24), (0.17, 0.65, 0.28), (0.70, 0.94, 0.33), (0.91, 0.62, 0.22), (0.31, 0.14, 0.15), (0.30, 0.94, 0.23)].map { x, y, r in
            CGRect(x: size.width * x - u * r, y: size.height * y - u * r, width: u * r * 2, height: u * r * 2)
        }
    }
    static func drawShowcase(context: inout GraphicsContext, size: CGSize, direction: BeatsThemeArtDirection, flagTreatment: Int = selectedFlagTreatment) {
        draw(context: &context, size: size, direction: direction, flagTreatment: flagTreatment)
    }
    static func draw(context: inout GraphicsContext, size: CGSize, direction d: BeatsThemeArtDirection, flagTreatment: Int = selectedFlagTreatment) {
        guard size.width > 0, size.height > 0 else { return }
        let u = min(size.width, size.height), r = min(5, max(1, d.revision)), w = size.width, h = size.height
        // These six placements are the actual 1.21 composition, with the left
        // character replaced by a long, authored crow feather.
        var ball = V.place(context, size: size, center: .init(x: 0.84, y: 0.27), radius: u * 0.20, rotation: 11)
        volleyball(&ball, revision: r)
        var feather = V.place(context, size: size, center: .init(x: 0.17, y: 0.65), radius: u * 0.20, rotation: -6)
        crowFeather(&feather, revision: r)
        var mesh = V.place(context, size: size, center: .init(x: 0.70, y: 0.94), radius: u * 0.26)
        net(&mesh, revision: r)
        var flight = V.place(context, size: size, center: .init(x: 0.91, y: 0.62), radius: u * 0.15, rotation: 14)
        rally(&flight, revision: r)
        var equipment = V.place(context, size: size, center: .init(x: 0.31, y: 0.14), radius: u * 0.10, rotation: -17)
        sneaker(&equipment, revision: r)
        var plan = V.place(context, size: size, center: .init(x: 0.30, y: 0.94), radius: u * 0.17, rotation: 3)
        court(&plan, revision: r)
        // A gym floor has playable zones and service markings, not a generic
        // grid. Its long perspective shares the direction of the rally/net.
        rallyCourt(&context, size: size, revision: r)
        var serve = Path()
        for i in 0...64 {
            let p = rallyPoint(progress: CGFloat(i) / 64, size: size)
            if i == 0 { serve.move(to: p) } else { serve.addLine(to: p) }
        }
        V.stroke(serve, &context, orange, width: r >= 3 ? 1.0 : 0.7, opacity: r >= 3 ? 0.26 : 0.13, dash: r >= 3 ? [5, 9] : [])
        if r >= 4 {
            // Short dry-pigment cuts sit on the court perspective rather than
            // filling it with an unrelated opaque shape.
            for i in 0..<42 {
                let t = CGFloat(i) / 42, x = w * (0.04 + t * 0.94), y = h * (0.86 + CGFloat((i * 17) % 11) * 0.010)
                V.stroke(V.line([.init(x: x, y: y), .init(x: x + 7 + t * 12, y: y - 2)]), &context, gray, width: 0.5, opacity: 0.15)
            }
        }
        if r >= 5 {
            for (x, y): (CGFloat, CGFloat) in [(0.065, 0.57), (0.47, 0.57), (0.96, 0.94)] {
                V.stroke(V.circle(w * x, h * y, 3.3), &context, orange, width: 0.65, opacity: 0.49)
                V.fill(V.circle(w * x, h * y, 0.8), &context, cream, opacity: 0.67)
            }
        }
        drawFlagTreatment(context: &context, size: size, candidate: flagTreatment)
    }
    /// Three deliberately different placements can be compared by the native
    /// fixture without changing the source bitmap or the accepted court art.
    static func flagBounds(size: CGSize, candidate: Int = selectedFlagTreatment) -> CGRect {
        let width: CGFloat, origin: CGPoint
        switch min(3, max(1, candidate)) {
        case 1:
            width = size.width * 0.44
            origin = .init(x: size.width * 0.52, y: size.height * 0.018)
        case 2:
            width = size.width * 0.36
            origin = .init(x: size.width * 0.46, y: size.height * 0.67)
        default:
            width = size.width * 0.46
            origin = .init(x: size.width * 0.51, y: size.height * 0.018)
        }
        let aspect = flagImage.map { CGFloat($0.height) / CGFloat($0.width) } ?? (1.0 / 3.0)
        return .init(origin: origin, size: .init(width: width, height: width * aspect))
    }
    static func drawFlagTreatment(context: inout GraphicsContext, size: CGSize, candidate: Int = selectedFlagTreatment) {
        guard size.width > 0, size.height > 0, let image = flagImage else { return }
        let treatment = min(3, max(1, candidate)), bounds = flagBounds(size: size, candidate: treatment)
        var banner = context
        if treatment == 3 {
            // Feather only the bitmap's margins. The supplied brush lettering
            // lies inside the flat, full-alpha part of both masks.
            let horizontal = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.16), .init(color: .white, location: 0.84), .init(color: .clear, location: 1)])
            let vertical = Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.15), .init(color: .white, location: 0.83), .init(color: .clear, location: 1)])
            banner.clipToLayer { mask in
                mask.fill(Path(bounds), with: .linearGradient(horizontal, startPoint: .init(x: bounds.minX, y: bounds.midY), endPoint: .init(x: bounds.maxX, y: bounds.midY)))
            }
            banner.clipToLayer { mask in
                mask.fill(Path(bounds), with: .linearGradient(vertical, startPoint: .init(x: bounds.midX, y: bounds.minY), endPoint: .init(x: bounds.midX, y: bounds.maxY)))
            }
        }
        banner.opacity = treatment == 1 ? 0.45 : treatment == 2 ? 0.29 : 0.54
        banner.draw(Image(decorative: image, scale: 1, orientation: .up), in: bounds)
        if treatment == 3 {
            let y = bounds.minY + bounds.height * 0.13
            let left = bounds.minX + bounds.width * 0.17, right = bounds.maxX - bounds.width * 0.17
            var cord = Path(); cord.move(to: .init(x: left, y: y)); cord.addQuadCurve(to: .init(x: right, y: y), control: .init(x: bounds.midX, y: y + 3))
            V.stroke(cord, &context, orange, width: 0.65, opacity: 0.20)
            for x in [left, right] { V.stroke(V.circle(x, y, 1.3), &context, cream, width: 0.65, opacity: 0.30) }
        }
    }
    private static func courtPoint(_ across: CGFloat, _ depth: CGFloat, size: CGSize) -> CGPoint {
        let q = 1.16 * depth / (1 + 0.16 * depth)
        return .init(x: size.width * (0.27 - q * 0.23 + across * (0.43 + q * 0.51)), y: size.height * (0.59 + q * 0.39))
    }
    private static func rallyCourt(_ c: inout GraphicsContext, size: CGSize, revision: Int) {
        if revision < 3 {
            for i in 0..<7 {
                let y = size.height * (0.57 + CGFloat(i) * 0.06)
                V.stroke(V.line([.init(x: size.width * 0.05, y: y), .init(x: size.width * 0.98, y: y)]), &c, cream, width: i == 0 ? 0.9 : 0.55, opacity: 0.10)
            }
            return
        }
        func line(_ pairs: [(CGFloat, CGFloat)], color: Color = orange, width: CGFloat = 0.85, opacity: Double = 0.27, dash: [CGFloat] = []) {
            V.stroke(V.line(pairs.map { courtPoint($0.0, $0.1, size: size) }), &c, color, width: width, opacity: opacity, dash: dash)
        }
        line([(0,0),(1,0),(1,1),(0,1),(0,0)], width: 1.1, opacity: 0.31)
        line([(0,0.5),(1,0.5)], color: cream, width: 1.0, opacity: 0.28)
        for depth: CGFloat in [1.0/3,2.0/3] { line([(0,depth),(1,depth)], width: 0.85, opacity: 0.24) }
        // A fine offset line makes the painted sideline feel physical over
        // charcoal. Short service marks continue outside the near baseline.
        for side: CGFloat in [0,1] {
            line([(side == 0 ? 0.012 : 0.988,0.02),(side == 0 ? 0.012 : 0.988,0.98)], color: cream, width: 0.5, opacity: 0.14)
            line([(side,0.95),(side,1.0)], color: cream, width: 1.3, opacity: 0.39)
        }
        if revision >= 4 {
            let route: [(CGFloat,CGFloat)] = [(0.30,0.77),(0.72,0.55),(0.57,0.19)]
            line(route, color: cream, width: 0.7, opacity: 0.17, dash: [3,8])
            for (x,y) in route {
                let p = courtPoint(x,y,size:size)
                V.stroke(V.circle(p.x,p.y,3.2), &c, orange, width: 0.7, opacity: 0.35)
            }
        }
        if revision >= 5 {
            for i in 0..<8 {
                let p = courtPoint(0.37 + CGFloat(i) * 0.038, 0.06, size: size)
                V.stroke(V.line([.init(x:p.x,y:p.y-1.8),.init(x:p.x,y:p.y+1.8)]), &c, cream, width: 0.8, opacity: i == 3 ? 0.51 : 0.23)
            }
        }
    }
    private static func volleyball(_ c: inout GraphicsContext, revision: Int) {
        // Exact 1.21 three-panel quadratic construction is the primary contour.
        V.stroke(V.circle(0, 0, 0.9), &c, orange, width: 0.012, opacity: 0.48)
        for i in 0..<3 {
            let a = CGFloat(i) * CGFloat.pi * 2 / 3
            var seam = Path(); seam.move(to: .zero)
            seam.addQuadCurve(to: .init(x: cos(a) * 0.9, y: sin(a) * 0.9), control: .init(x: cos(a + 0.9) * 0.65, y: sin(a + 0.9) * 0.65))
            V.stroke(seam, &c, orange, width: 0.009, opacity: 0.42)
            V.stroke(V.line([.init(x: cos(a) * 0.35, y: sin(a) * 0.35), .init(x: cos(a + 0.5) * 0.88, y: sin(a + 0.5) * 0.88)]), &c, orange, width: 0.008, opacity: 0.39)
            if revision >= 2 {
                var paired = Path(); paired.move(to: .init(x: cos(a + 0.3) * 0.12, y: sin(a + 0.3) * 0.12))
                paired.addQuadCurve(to: .init(x: cos(a + 0.1) * 0.84, y: sin(a + 0.1) * 0.84), control: .init(x: cos(a + 1.0) * 0.68, y: sin(a + 1.0) * 0.68))
                V.stroke(paired, &c, cream, width: 0.0035, opacity: 0.21)
            }
        }
        if revision >= 2 { V.stroke(V.circle(0, 0, 0.85), &c, cream, width: 0.003, opacity: 0.20) }
        if revision >= 4 {
            for i in 0..<30 {
                let a = CGFloat(i) * CGFloat.pi / 15
                V.stroke(V.line([.init(x: cos(a) * 0.925, y: sin(a) * 0.925), .init(x: cos(a) * 0.95, y: sin(a) * 0.95)]), &c, gray, width: 0.003, opacity: 0.31)
            }
        }
        if revision >= 5 {
            var light = Path(); light.addArc(center: .zero, radius: 0.896, startAngle: .degrees(207), endAngle: .degrees(268), clockwise: false)
            V.stroke(light, &c, bright, width: 0.006, opacity: 0.68)
        }
    }
    /// A feather is a tapered bundle of asymmetric barbs, not a pictogram bird.
    private static func crowFeather(_ c: inout GraphicsContext, revision: Int) {
        var contour = Path(); contour.move(to: .init(x: -0.66, y: 0.98))
        contour.addCurve(to: .init(x: 0.20, y: -1.02), control1: .init(x: -0.94, y: 0.10), control2: .init(x: -0.20, y: -0.98))
        contour.addCurve(to: .init(x: 0.53, y: -0.31), control1: .init(x: 0.47, y: -0.87), control2: .init(x: 0.60, y: -0.65))
        contour.addCurve(to: .init(x: -0.66, y: 0.98), control1: .init(x: 0.69, y: 0.29), control2: .init(x: -0.12, y: 0.92))
        V.stroke(contour, &c, cream, width: 0.010, opacity: 0.40)
        var quill = Path(); quill.move(to: .init(x: -0.86, y: 1.20))
        quill.addCurve(to: .init(x: 0.20, y: -1.02), control1: .init(x: -0.24, y: 0.49), control2: .init(x: -0.01, y: -0.49))
        V.stroke(quill, &c, orange, width: 0.012, opacity: 0.48)
        for i in 0..<15 {
            let t = CGFloat(i) / 14, y = 0.78 - t * 1.55, x = -0.52 + t * 0.56
            let reach = sin(t * CGFloat.pi) * 0.34 + 0.10
            for side: CGFloat in [-1, 1] {
                var barb = Path(); barb.move(to: .init(x: x, y: y))
                barb.addQuadCurve(to: .init(x: x + side * reach, y: y - 0.23), control: .init(x: x + side * reach * 0.77, y: y - 0.10))
                V.stroke(barb, &c, side < 0 ? cream : orange, width: revision >= 2 ? 0.006 : 0.004, opacity: revision >= 2 ? 0.32 : 0.18)
                if revision >= 4 && i % 2 == 0 {
                    var split = Path(); split.move(to: .init(x: x + side * reach * 0.42, y: y - 0.10))
                    split.addQuadCurve(to: .init(x: x + side * reach * 0.90, y: y - 0.29), control: .init(x: x + side * reach * 0.68, y: y - 0.20))
                    V.stroke(split, &c, gray, width: 0.003, opacity: 0.29)
                }
            }
        }
        if revision >= 2 {
            // Detached cuts create the unmistakable notched crow-feather edge.
            for (x, y, side): (CGFloat, CGFloat, CGFloat) in [(-0.69, 0.37, -1), (-0.45, -0.39, -1), (0.48, -0.34, 1), (0.37, 0.15, 1)] {
                V.stroke(V.line([.init(x: x, y: y), .init(x: x - side * 0.14, y: y + 0.13)]), &c, cream, width: 0.006, opacity: 0.37)
            }
        }
        if revision >= 5 {
            var quillLight = Path(); quillLight.move(to: .init(x: -0.65, y: 0.90)); quillLight.addQuadCurve(to: .init(x: -0.02, y: -0.49), control: .init(x: -0.22, y: 0.19))
            V.stroke(quillLight, &c, bright, width: 0.004, opacity: 0.58)
        }
    }
    private static func netPoint(_ t: CGFloat, _ v: CGFloat, revision: Int) -> CGPoint {
        if revision < 3 { return .init(x: -1 + t * 2, y: -0.7 + v * 1.4) }
        let q = 1.16 * t / (1 + 0.16 * t)
        let top = CGPoint(x: -1.12 + q * 2.28, y: -0.80 + q * 0.24 + sin(q * CGFloat.pi) * 0.035)
        let bottom = CGPoint(x: -1.12 + q * 2.28, y: 0.72 - q * 0.06)
        return .init(x: top.x * (1 - v) + bottom.x * v, y: top.y * (1 - v) + bottom.y * v)
    }
    private static func net(_ c: inout GraphicsContext, revision: Int) {
        var perimeter = Path(); perimeter.move(to: netPoint(0, 0, revision: revision))
        for i in 1...32 { perimeter.addLine(to: netPoint(CGFloat(i) / 32, 0, revision: revision)) }
        perimeter.addLines([netPoint(1, 1, revision: revision), netPoint(0, 1, revision: revision)]); perimeter.closeSubpath()
        V.stroke(perimeter, &c, cream, width: 0.011, opacity: 0.42)
        if revision >= 3 {
            var tape = Path()
            for i in 0...32 {
                let p = netPoint(CGFloat(i)/32,0,revision:revision), q = CGPoint(x:p.x,y:p.y+0.035)
                if i == 0 { tape.move(to:q) } else { tape.addLine(to:q) }
            }
            V.stroke(tape, &c, bright, width: 0.008, opacity: 0.34)
        }
        for i in 0...8 { V.stroke(V.line([netPoint(CGFloat(i) / 8, 0, revision: revision), netPoint(CGFloat(i) / 8, 1, revision: revision)]), &c, orange, width: 0.006, opacity: 0.31) }
        for row in 0...5 {
            var cord = Path()
            for i in 0...32 { let p = netPoint(CGFloat(i) / 32, CGFloat(row) / 5, revision: revision); if i == 0 { cord.move(to: p) } else { cord.addLine(to: p) } }
            V.stroke(cord, &c, cream, width: 0.005, opacity: 0.27)
        }
        if revision >= 2 {
            for side: CGFloat in [0, 1] {
                let p = netPoint(side, 0, revision: revision), q = netPoint(side, 1, revision: revision)
                V.stroke(V.line([.init(x: p.x - 0.04, y: p.y - 0.12), .init(x: q.x - 0.04, y: q.y + 0.08)]), &c, orange, width: 0.018, opacity: 0.36)
                if revision >= 4 {
                    for i in 0..<5 {
                        let y = p.y + CGFloat(i) * 0.16
                        V.stroke(V.line([.init(x:p.x-0.068,y:y),.init(x:p.x-0.015,y:y+0.035)]), &c, cream, width: 0.005, opacity: 0.33)
                    }
                    V.stroke(V.ellipse(q.x-0.13,q.y+0.045,0.18,0.045), &c, gray, width: 0.004, opacity: 0.32)
                }
            }
        }
        if revision >= 4 {
            for i in 0...8 {
                let p = netPoint(CGFloat(i) / 8, 0, revision: revision)
                V.stroke(V.line([.init(x: p.x, y: p.y - 0.018), .init(x: p.x, y: p.y + 0.040)]), &c, bright, width: 0.004, opacity: 0.43)
            }
        }
    }
    private static func rally(_ c: inout GraphicsContext, revision: Int) {
        var arc = Path(); arc.move(to: .init(x: -1.2, y: 0.8)); arc.addQuadCurve(to: .init(x: 0.9, y: -0.55), control: .init(x: -0.4, y: -1.4))
        V.stroke(arc, &c, orange, width: 0.010, opacity: 0.37)
        V.stroke(V.circle(0.9, -0.55, 0.2), &c, cream, width: 0.008, opacity: 0.38)
        for i in 0..<3 {
            let y = CGFloat(i) * 0.13
            V.stroke(V.line([.init(x: -1.1, y: 0.4 + y), .init(x: -0.7, y: 0.05 + y)]), &c, orange, width: 0.006, opacity: 0.31)
        }
        if revision >= 4 { V.stroke(V.circle(0.9, -0.55, 0.25), &c, bright, width: 0.003, opacity: 0.27) }
    }
    private static func sneaker(_ c: inout GraphicsContext, revision: Int) {
        var upper = Path(); upper.move(to: .init(x: -1, y: 0.6)); upper.addLines([.init(x: -0.8, y: -0.6), .init(x: -0.25, y: -0.3), .init(x: 0.3, y: 0.15), .init(x: 0.9, y: 0.35)])
        upper.addQuadCurve(to: .init(x: 1, y: 0.68), control: .init(x: 1.2, y: 0.4)); upper.addLine(to: .init(x: -1, y: 0.68)); upper.closeSubpath()
        V.stroke(upper, &c, orange, width: 0.012, opacity: 0.37)
        V.stroke(V.line([.init(x: -0.9, y: 0.83), .init(x: 0.95, y: 0.83)]), &c, cream, width: 0.010, opacity: 0.36)
        for i in 0..<4 { let x = CGFloat(i) * 0.18 - 0.35; V.stroke(V.line([.init(x: x, y: -0.2 + CGFloat(i) * 0.11), .init(x: x - 0.1, y: 0.05 + CGFloat(i) * 0.11)]), &c, cream, width: 0.008, opacity: 0.36) }
        if revision >= 2 {
            var heel = Path(); heel.move(to: .init(x: -0.76, y: -0.45)); heel.addQuadCurve(to: .init(x: -0.49, y: 0.51), control: .init(x: -0.42, y: 0.05))
            V.stroke(heel, &c, orange, width: 0.005, opacity: 0.33)
            V.stroke(V.line([.init(x: -0.90, y: 0.70), .init(x: 0.91, y: 0.73)]), &c, cream, width: 0.004, opacity: 0.29)
        }
        if revision >= 4 {
            for i in 0..<8 { let x = CGFloat(i) * 0.20 - 0.80; V.stroke(V.line([.init(x: x, y: 0.82), .init(x: x + 0.06, y: 0.91)]), &c, orange, width: 0.005, opacity: 0.38) }
        }
    }
    private static func court(_ c: inout GraphicsContext, revision: Int) {
        V.stroke(V.rect(-0.8, -1, 1.6, 2), &c, orange, width: 0.009, opacity: 0.32)
        for y: CGFloat in [-0.44, 0, 0.44] { V.stroke(V.line([.init(x: -0.8, y: y), .init(x: 0.8, y: y)]), &c, cream, width: y == 0 ? 0.010 : 0.006, opacity: 0.27) }
        if revision >= 2 {
            for side: CGFloat in [-1, 1] { V.stroke(V.line([.init(x: side * 0.91, y: -0.89), .init(x: side * 0.91, y: 0.89)]), &c, gray, width: 0.004, opacity: 0.28) }
        }
    }
    static func rallyPoint(progress: CGFloat, size: CGSize) -> CGPoint {
        let t = min(1, max(0, progress)), q = 1 - t, u = min(size.width, size.height), b = motionAnchor(size: size)
        let p0 = CGPoint(x: size.width * 0.17 + u * 0.08, y: size.height * 0.65 - u * 0.10)
        let p1 = CGPoint(x: size.width * 0.37, y: size.height * 0.18), p2 = CGPoint(x: size.width * 0.67, y: size.height * 0.14)
        let p3 = CGPoint(x: b.x - u * 0.14, y: b.y - u * 0.11)
        return .init(x: q*q*q*p0.x + 3*q*q*t*p1.x + 3*q*t*t*p2.x + t*t*t*p3.x, y: q*q*q*p0.y + 3*q*q*t*p1.y + 3*q*t*t*p2.y + t*t*t*p3.y)
    }
    static func netTopPoint(progress: CGFloat, size: CGSize, revision: Int = 5) -> CGPoint {
        let a = netAnchor(size), r = min(size.width, size.height) * 0.26, p = netPoint(min(1, max(0, progress)), 0, revision: revision)
        return .init(x: a.x + p.x * r, y: a.y + p.y * r)
    }
    static func drawMotion(context c: CGContext, size: CGSize, time: Double, revision: Int = 5, element: String? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let v = min(5, max(1, revision)), t = CGFloat(time), u = min(size.width, size.height)
        c.saveGState(); defer { c.restoreGState() }; c.setLineCap(.round); c.setLineJoin(.round)
        func stroke(_ p: CGPath, _ rgba: [CGFloat], _ width: CGFloat) {
            c.addPath(p); c.setStrokeColor(CGColor(red: rgba[0], green: rgba[1], blue: rgba[2], alpha: rgba[3])); c.setLineWidth(width); c.strokePath()
        }
        if element == nil || element == "ball-panels" {
            c.saveGState(); let b = motionAnchor(size: size), r = motionScale(size: size); c.translateBy(x: b.x, y: b.y); c.rotate(by: 11 * CGFloat.pi / 180)
            let progress = (sin(t * (0.32 + CGFloat(v) * 0.008)) + 1) / 2
            for panel in 0..<(v >= 3 ? 3 : 2) {
                let a = CGFloat(panel) * CGFloat.pi * 2 / 3, p = CGMutablePath()
                for i in 0...16 {
                    let q = min(1, max(0, progress + (CGFloat(i) / 16 - 0.5) * (v >= 4 ? 0.30 : 0.19))), z = 1 - q
                    let x = (2*z*q*cos(a+0.9)*0.65 + q*q*cos(a)*0.9) * r, y = (2*z*q*sin(a+0.9)*0.65 + q*q*sin(a)*0.9) * r
                    if i == 0 { p.move(to: .init(x: x, y: y)) } else { p.addLine(to: .init(x: x, y: y)) }
                }
                stroke(p, panel == 0 ? [1, 0.84, 0.64, 0.66] : [1, 0.63, 0.28, 0.43], max(0.6, r * 0.006))
            }
            c.restoreGState()
        }
        if element == nil || element == "serve-trace" {
            let progress = (sin(t * 0.31) + 1) / 2, p = CGMutablePath(), span: CGFloat = v >= 3 ? 0.13 : 0.08
            for i in 0...18 { let q = min(1, max(0, progress + (CGFloat(i) / 18 - 0.5) * span)), point = rallyPoint(progress: q, size: size); if i == 0 { p.move(to: point) } else { p.addLine(to: point) } }
            stroke(p, [1, 0.65, 0.30, 0.42 + CGFloat(v) * 0.035], v >= 4 ? 1.8 : 1.1)
        }
        if element == nil || element == "feather-drift" {
            c.saveGState(); let a = featherAnchor(size), r = u * 0.20; c.translateBy(x: a.x, y: a.y); c.rotate(by: -6 * CGFloat.pi / 180)
            let sway = sin(t * 0.67) * (v >= 4 ? 0.020 : 0.012)
            for side: CGFloat in [-1, 1] {
                let p = CGMutablePath(); p.move(to: .init(x: -0.54 * r, y: 0.78 * r))
                p.addQuadCurve(to: .init(x: (0.02 + side * 0.25 + sway) * r, y: -0.78 * r), control: .init(x: (-0.12 + side * 0.26 + sway) * r, y: -0.10 * r))
                stroke(p, side < 0 ? [0.94, 0.89, 0.79, 0.32] : [1, 0.61, 0.25, 0.35], v >= 4 ? 0.95 : 0.65)
            }
            if v >= 3 {
                let phase = (sin(t * 0.41) + 1) / 2, p = CGMutablePath()
                for i in 0...14 {
                    let q = min(1, max(0, phase + (CGFloat(i) / 14 - 0.5) * 0.16)), z = 1-q
                    let x = (z*z*z*(-0.86)+3*z*z*q*(-0.24)+3*z*q*q*(-0.01)+q*q*q*0.20)*r
                    let y = (z*z*z*1.20+3*z*z*q*0.49+3*z*q*q*(-0.49)+q*q*q*(-1.02))*r
                    if i == 0 { p.move(to: .init(x: x, y: y)) } else { p.addLine(to: .init(x: x, y: y)) }
                }
                stroke(p, [1, 0.84, 0.62, 0.54], 1.0)
            }
            if v >= 3 {
                for i in 0..<3 {
                    let phase = t * 0.57 + CGFloat(i) * 1.3
                    let x = (-0.22 + CGFloat(i) * 0.19 + sin(phase) * 0.025) * r
                    let y = (-0.82 - CGFloat(i) * 0.14 + cos(phase * 0.9) * 0.025) * r
                    let cut = CGMutablePath(); cut.move(to: .init(x:x-r*0.06,y:y+r*0.025))
                    cut.addQuadCurve(to:.init(x:x+r*0.07,y:y-r*0.04),control:.init(x:x,y:y-r*0.07))
                    stroke(cut, [0.96,0.88,0.73,0.34], 0.75)
                }
            }
            c.restoreGState()
        }
        if element == nil || element == "net-ripple" {
            let a = netAnchor(size), r = u * 0.26
            for row in 1...(v >= 3 ? 3 : 2) {
                let p = CGMutablePath(), height = CGFloat(row) * 0.20
                for i in 0...32 {
                    let q = CGFloat(i) / 32, base = netPoint(q, height, revision: v), wave = sin(q * CGFloat.pi) * sin(t * 0.87 - q * CGFloat.pi * 1.4 + CGFloat(row) * 0.65) * r * (v >= 4 ? 0.018 : 0.010)
                    let point = CGPoint(x: a.x + base.x * r, y: a.y + base.y * r + wave)
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
                stroke(p, [1, 0.73, 0.46, 0.24 + CGFloat(row) * 0.035], 0.75)
            }
            if v >= 3 {
                let tape = CGMutablePath()
                for i in 0...32 {
                    let q = CGFloat(i)/32, base = netPoint(q,0,revision:v)
                    let wave = sin(q*CGFloat.pi)*sin(t*0.87-q*CGFloat.pi*1.4)*r*0.008
                    let point = CGPoint(x:a.x+base.x*r,y:a.y+base.y*r+wave)
                    if i == 0 { tape.move(to:point) } else { tape.addLine(to:point) }
                }
                stroke(tape,[1,0.83,0.62,0.36],1.0)
                if flagImage != nil {
                    let bounds = flagBounds(size: size), y = bounds.minY + bounds.height * 0.13
                    let left = bounds.minX + bounds.width * 0.17, right = bounds.maxX - bounds.width * 0.17
                    let cord = CGMutablePath(); cord.move(to: .init(x: left, y: y))
                    cord.addQuadCurve(to: .init(x: right, y: y), control: .init(x: bounds.midX, y: y + 3 + sin(t * 0.87) * 0.7))
                    stroke(cord, [1,0.65,0.31,0.14 + 0.035*sin(t*0.87)], 0.65)
                }
            }
        }
    }
    static func motionSample(time: Double, size: CGSize) -> BeatsThemeMotionSample {
        .init(center: motionAnchor(size: size), rotation: CGFloat(time) * 0.24, pulse: 0.72 + 0.18 * sin(CGFloat(time) * 0.8))
    }
}
