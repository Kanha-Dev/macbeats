import AppKit

/// Superman and Naruto use the measured local gutter. Legacy Spider entry
/// points delegate to the single restored 1.26 web painter.
@MainActor enum BeatsHeroClickArtwork {
    struct GestureSample {
        let position: CGPoint
        let scale: CGFloat
        let rotation: CGFloat
        let foreshortening: CGFloat
    }
    static func impactProgress(for theme: MacBeatsAppTheme) -> Double {
        switch theme { case .spiderman: BeatsSpiderWebArtwork.contactPhase; case .superman: 0.52; case .naruto: 0.46; default: 0.5 }
    }
    static func impactPoint(for theme: MacBeatsAppTheme, size: CGSize) -> CGPoint {
        let point: CGPoint
        switch theme { case .spiderman: return BeatsSpiderWebArtwork.contactPoint(size:size)
        case .superman: point = .init(x: 32, y: 17)
        case .naruto: point = .init(x: 35, y: 19)
        default: point = .zero }
        return .init(x: point.x * size.width / 54, y: point.y * size.height / 30)
    }
    static func impulseDirection(for theme: MacBeatsAppTheme) -> CGVector {
        switch theme { case .spiderman: .init(dx: 0, dy: 1)
        case .superman: .init(dx: 0.95, dy: -0.31)
        case .naruto: .init(dx: -0.6, dy: 0.8)
        default: .zero }
    }
    static func revisionNames(for theme: MacBeatsAppTheme) -> [String] {
        switch theme {
        case .spiderman: ["Restored 1.26 web"]
        case .superman: ["Unbroken flyby", "Banked flight and wake", "Sculpted crimson cloth", "Passing pressure wave", "Layered slipstream and lift"]
        case .naruto: ["Projected chrome strike", "Blade-edge flash", "Fractured ink contact", "Kinetic shards and wobble", "Hard impact and settling steel"]
        default: []
        }
    }
    /// The actual painter consumes this sample; native fixtures can check its
    /// trajectory without reconstructing a different approximation of the art.
    static func gestureSample(for theme: MacBeatsAppTheme, progress: Double, revision: Int, size: CGSize) -> GestureSample {
        let t = CGFloat(progress.isFinite ? min(1, max(0, progress)) : 0), r = min(5, max(1, revision))
        let contact = CGFloat(impactProgress(for: theme))
        var point = CGPoint.zero, scale: CGFloat = 1, rotation: CGFloat = 0, depth: CGFloat = 1
        switch theme {
        case .spiderman:
            let sample = BeatsSpiderWebArtwork.sample(progress:progress,size:size)
            return .init(position: sample.castEnd, scale: 1, rotation: 0, foreshortening: 1)
        case .superman:
            point = flightPoint(t, r)
            let before = flightPoint(max(0, t - 0.001), r), after = flightPoint(min(1, t + 0.001), r)
            rotation = atan2(after.y - before.y, after.x - before.x)
            if r >= 2 { rotation += sin(t * .pi * 2) * 0.06; scale = 0.80 + sin(t * .pi) * 0.17 }
        case .naruto:
            let u = clamp(t / contact), power: CGFloat = r >= 5 ? 3.55 : r >= 4 ? 2.90 : r >= 3 ? 2.40 : r >= 2 ? 1.90 : 1
            let travel = pow(u, power)
            point = mix(.init(x: 50, y: 4), .init(x: 35, y: 19), travel)
            rotation = 0.72 + (r >= 2 ? (1 - u) * 0.85 : 0)
            if r >= 2 { scale = 0.28 + pow(u, 1.45) * 0.72; depth = 0.58 + 0.42 * u }
            if t >= contact {
                point = .init(x: 35, y: 19); scale = 1; depth = 1
                if r >= 4 { let dt = t - contact; rotation += exp(-dt * (r >= 5 ? 19 : 16)) * sin(dt * (r >= 5 ? 82 : 62)) * (r >= 5 ? 0.22 : 0.17) }
            }
        default: break
        }
        return .init(position: .init(x: point.x * size.width / 54, y: point.y * size.height / 30),
                     scale: scale, rotation: rotation, foreshortening: depth)
    }
    static func draw(context c: CGContext, theme: MacBeatsAppTheme, size: CGSize, progress: Double, revision: Int) {
        if theme == .spiderman {
            BeatsSpiderWebArtwork.draw(context:c,size:size,progress:progress); return
        }
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
              progress.isFinite, progress > 0, progress < 1,
              theme == .superman || theme == .naruto else { return }
        c.saveGState(); defer { c.restoreGState() }
        c.scaleBy(x: size.width / 54, y: size.height / 30)
        c.setLineCap(.round); c.setLineJoin(.round); c.setLineDash(phase: 0, lengths: [])
        let t = CGFloat(progress), r = min(5, max(1, revision)), p = theme.palette
        let sample = gestureSample(for: theme, progress: progress, revision: r, size: .init(width: 54, height: 30))
        switch theme {
        case .superman: superman(c, t, r, sample, p.accent, p.text)
        case .naruto: kunai(c, t, r, sample, p.accent, p.secondary, p.text, p.sidebar)
        default: break
        }
    }

    private static func clamp(_ t: CGFloat) -> CGFloat { min(1, max(0, t)) }
    private static func ease(_ t: CGFloat) -> CGFloat { let u = clamp(t); return u * u * (3 - 2 * u) }
    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { .init(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    private static func quadratic(_ t: CGFloat, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGPoint {
        let q = 1 - t; return .init(x: q*q*a.x + 2*q*t*b.x + t*t*c.x, y: q*q*a.y + 2*q*t*b.y + t*t*c.y)
    }
    private static func line(_ c: CGContext, _ points: [CGPoint], _ color: NSColor, _ width: CGFloat = 0.85, _ alpha: CGFloat = 1) {
        guard let first = points.first else { return }; c.beginPath(); c.move(to: first)
        for point in points.dropFirst() { c.addLine(to: point) }
        c.setStrokeColor(color.withAlphaComponent(clamp(alpha)).cgColor); c.setLineWidth(width); c.strokePath()
    }
    private static func stroke(_ c: CGContext, _ path: CGPath, _ color: NSColor, _ width: CGFloat = 0.85, _ alpha: CGFloat = 1) {
        c.addPath(path); c.setStrokeColor(color.withAlphaComponent(clamp(alpha)).cgColor); c.setLineWidth(width); c.strokePath()
    }
    private static func fill(_ c: CGContext, _ path: CGPath, _ color: NSColor, _ alpha: CGFloat = 1) {
        c.addPath(path); c.setFillColor(color.withAlphaComponent(clamp(alpha)).cgColor); c.fillPath()
    }
    private static func ellipse(_ rect: CGRect) -> CGPath { CGPath(ellipseIn: rect, transform: nil) }
    private static func polygon(_ points: [CGPoint]) -> CGPath { let p = CGMutablePath(); p.addLines(between: points); p.closeSubpath(); return p }
    private static func recoil(_ t: CGFloat, _ contact: CGFloat, _ frequency: CGFloat = 42) -> CGFloat {
        let dt = t - contact; return dt > 0 ? exp(-dt * 14) * sin(dt * frequency) : 0
    }
    private static func silk(_ c: CGContext, _ a: CGPoint, _ bend: CGPoint, _ b: CGPoint, _ color: NSColor, _ width: CGFloat, _ alpha: CGFloat) {
        let path = CGMutablePath(); path.move(to: a); path.addQuadCurve(to: b, control: bend); stroke(c, path, color, width, alpha)
    }

    private static func flightPoint(_ t: CGFloat, _ r: Int) -> CGPoint {
        .init(x: -12 + 86 * t, y: r >= 2 ? 15 - 3 * sin(t * .pi) - 5 * ease((t - 0.55) / 0.45) : 12)
    }
    private static func superman(_ c: CGContext, _ t: CGFloat, _ r: Int, _ sample: GestureSample, _ gold: NSColor, _ light: NSColor) {
        let contact: CGFloat = 0.52
        let scarlet = NSColor(srgbRed: 0.98, green: 0.15, blue: 0.22, alpha: 1), ruby = NSColor(srgbRed: 0.52, green: 0.025, blue: 0.12, alpha: 1)
        let blue = NSColor(srgbRed: 0.20, green: 0.51, blue: 0.98, alpha: 1), navy = NSColor(srgbRed: 0.035, green: 0.15, blue: 0.40, alpha: 1)
        let skin = NSColor(srgbRed: 1, green: 0.81, blue: 0.65, alpha: 1), hair = NSColor(srgbRed: 0.025, green: 0.05, blue: 0.10, alpha: 1)
        if r >= 2 {
            for i in 0..<(r >= 5 ? 3 : 2) {
                let lag = CGFloat(i + 1) * 0.065, end = flightPoint(max(0, t - lag), r), start = flightPoint(max(0, t - lag - 0.13), r)
                silk(c, .init(x: start.x - 2, y: start.y + 2 + CGFloat(i)), .init(x: (start.x + end.x) / 2, y: start.y + 5), .init(x: end.x - 3, y: end.y + 2 + CGFloat(i)), i == 0 ? scarlet : gold, i == 0 ? 0.85 : 0.50, r >= 5 ? 0.52 - CGFloat(i) * 0.11 : 0.40)
            }
        }
        if r >= 4 {
            let wake = exp(-pow((t - contact) / 0.115, 2))
            fill(c, ellipse(.init(x: 25, y: 16, width: 14, height: 2.5)), navy, wake * 0.43)
            silk(c, .init(x: 27, y: 18.5), .init(x: 32, y: 15.5 - wake), .init(x: 39, y: 16.5), gold, 0.70, wake * 0.76)
            if r >= 5 { silk(c, .init(x: 29, y: 19.5), .init(x: 34, y: 17.5), .init(x: 41, y: 17), light, 0.40, wake * 0.60) }
        }
        c.saveGState(); c.translateBy(x: sample.position.x, y: sample.position.y); c.rotate(by: sample.rotation); c.scaleBy(x: sample.scale, y: sample.scale)
        let wave = sin(t * 22) * (r >= 5 ? 1.1 : 0.65)
        let cape = CGMutablePath(); cape.move(to: .init(x: 0, y: -2.1))
        cape.addCurve(to: .init(x: -10, y: 5.2 + wave), control1: .init(x: -4, y: -0.8), control2: .init(x: -6.8, y: 6.2 + wave))
        cape.addCurve(to: .init(x: -5, y: 1.3), control1: .init(x: -6.1, y: 7.2 + wave), control2: .init(x: -6.8, y: 1.1))
        cape.addQuadCurve(to: .init(x: 0, y: -2.1), control: .init(x: -1, y: 2)); cape.closeSubpath(); fill(c, cape, scarlet)
        if r >= 5 {
            fill(c, polygon([.init(x: -0.6, y: -1.6), .init(x: -4.0, y: 1.1), .init(x: -8.8, y: 5.2 + wave), .init(x: -4.3, y: 3.1)]), ruby, 0.70)
        }
        if r >= 3 {
            let fold = CGMutablePath(); fold.move(to: .init(x: -0.6, y: -1.4)); fold.addQuadCurve(to: .init(x: -8.5, y: 5.3 + wave), control: .init(x: -3.4, y: 0.3)); stroke(c, fold, ruby, 1.35, 0.88)
            stroke(c, cape, light, 0.38, 0.65)
            if r >= 5 { silk(c, .init(x: -1.3, y: -0.7), .init(x: -5, y: 1.2), .init(x: -7.6, y: 4.9 + wave), gold, 0.36, 0.80) }
        }
        let torso = polygon([.init(x: -3.5, y: -2.6), .init(x: 1.1, y: -2.3), .init(x: 2.1, y: -0.7), .init(x: -0.2, y: 1.5), .init(x: -4, y: 0.7)])
        fill(c, torso, blue)
        if r >= 3 { fill(c, polygon([.init(x: -3.5, y: 0), .init(x: 1.1, y: -1.4), .init(x: -0.2, y: 1.5), .init(x: -4, y: 0.7)]), navy, 0.8); line(c, [.init(x: -3, y: -2.5), .init(x: 0.8, y: -2.2)], light, 0.42, 0.72) }
        if r >= 5 {
            let sky = NSColor(srgbRed: 0.52, green: 0.75, blue: 1, alpha: 1)
            fill(c, polygon([.init(x: -3.2, y: -2.5), .init(x: 0.8, y: -2.2), .init(x: 1.5, y: -1.5), .init(x: -1.9, y: -1.5)]), sky, 0.72)
            fill(c, polygon([.init(x: -3.8, y: 0.4), .init(x: -0.7, y: 0.1), .init(x: 0.7, y: -0.5), .init(x: -0.2, y: 1.5)]), navy, 0.92)
            line(c, [.init(x: 0.2, y: -2.1), .init(x: 3.9, y: -2.9), .init(x: 7.4, y: -2.45)], sky, 0.45, 0.85)
        }
        // Forward arms remain outstretched throughout the pass. There is no
        // grounded pose, hand press or pause at the closest-pass phase.
        line(c, [.init(x: 0, y: -2), .init(x: 4, y: -3), .init(x: 8.3, y: -2.5)], blue, 1.5)
        line(c, [.init(x: 7.7, y: -2.5), .init(x: 9.2, y: -2.4)], skin, 1.0)
        line(c, [.init(x: 0.5, y: 0.2), .init(x: 4.3, y: -0.8), .init(x: 7.7, y: -1.3)], blue, 1.25)
        line(c, [.init(x: -3, y: 0), .init(x: -6.1, y: 0.2), .init(x: -8.1, y: -0.8)], blue, 1.6)
        line(c, [.init(x: -3.2, y: -1.5), .init(x: -6.3, y: -2.5), .init(x: -8.5, y: -2)], blue, 1.45)
        line(c, [.init(x: -7.8, y: -0.75), .init(x: -9.4, y: -1.2)], scarlet, 1.75)
        line(c, [.init(x: -8.1, y: -2.1), .init(x: -9.4, y: -2.3)], scarlet, 1.65)
        fill(c, ellipse(.init(x: 1.4, y: -3.0, width: 3.0, height: 2.8)), skin)
        fill(c, polygon([.init(x: 1.4, y: -1.1), .init(x: 1.5, y: -3), .init(x: 3.1, y: -3.4), .init(x: 4.2, y: -2.7), .init(x: 2.8, y: -2.3), .init(x: 2.3, y: -1.2)]), hair)
        if r >= 3 { fill(c, polygon([.init(x: -1.2, y: -1.9), .init(x: 0, y: -1.7), .init(x: 0.4, y: -1.1), .init(x: -0.9, y: -0.3), .init(x: -1.7, y: -1.1)]), gold); line(c, [.init(x: -3.5, y: 0.35), .init(x: -2.8, y: -1.9)], gold, 0.55) }
        c.restoreGState()
    }

    private static func kunaiImpact(_ c: CGContext, _ dt: CGFloat, _ r: Int, _ orange: NSColor, _ light: NSColor, _ dark: NSColor) {
        let strike = exp(-dt * 24), settle = exp(-dt * 6), reveal = ease(dt / 0.012)
        fill(c, ellipse(.init(x: 32.3, y: 17.7, width: 5.4, height: 2.6)), dark, 0.72)
        if r >= 2 {
            let edge = polygon([.init(x: 33.8, y: 20.2), .init(x: 34.7, y: 17.5), .init(x: 38.0, y: 14.5), .init(x: 36.5, y: 18.9)])
            fill(c, edge, light, strike * (r >= 5 ? 0.88 : 0.57))
        }
        if r >= 3 {
            // Jagged ink fractures grow on the existing chrome surface, not
            // a circular halo or a separate pad. The cuts heal as dust settles.
            let branches: [[CGPoint]] = [
                [.init(x: 34.5, y: 19.4), .init(x: 31.4, y: 20.4), .init(x: 30.0, y: 19.8), .init(x: 27.8, y: 22.1)],
                [.init(x: 35.2, y: 19.6), .init(x: 36.7, y: 21.1), .init(x: 36.0, y: 22.0), .init(x: 39.2, y: 23.3)],
                [.init(x: 34.5, y: 18.4), .init(x: 32.1, y: 16.9), .init(x: 31.1, y: 17.4), .init(x: 29.8, y: 14.7)],
                [.init(x: 36.0, y: 18.8), .init(x: 39.4, y: 18.0), .init(x: 40.1, y: 18.9), .init(x: 42.0, y: 17.4)]
            ]
            for (i, branch) in branches.enumerated() where r >= 5 || i < 3 {
                let reach = ease(dt / (r >= 5 ? 0.025 : 0.045))
                let points = branch.map { mix(.init(x: 35, y: 19), $0, reach) }
                line(c, points, dark, r >= 5 ? 1.05 : 0.82, reveal * settle * 0.92)
                line(c, points, orange, r >= 5 ? 0.48 : 0.40, reveal * settle * 0.73)
            }
        }
        if r >= 4 {
            let outward = 1 - exp(-dt * 18), alpha = exp(-dt * 15) * ease(dt / 0.008)
            // Asymmetric chisel shards and soot have a short ballistic drift.
            // Their angular silhouette reads as a hard thrown-metal strike.
            for i in 0..<(r >= 5 ? 6 : 3) {
                let angle = CGFloat(i) * 1.01 + 0.52, radius = 2.8 + outward * (r >= 5 ? 5.4 : 3.8)
                let p = CGPoint(x: 35 + cos(angle) * radius, y: 19 + sin(angle) * radius * 0.59 + dt * dt * 8)
                let shard = polygon([p, .init(x: p.x + cos(angle) * 1.6, y: p.y + sin(angle) * 1.2), .init(x: p.x - sin(angle) * 0.50, y: p.y + cos(angle) * 0.45)])
                fill(c, shard, i % 2 == 0 ? light : orange, alpha * (i % 2 == 0 ? 0.95 : 0.76))
                if r >= 5 {
                    let soot = CGPoint(x: p.x - cos(angle) * 1.4, y: p.y - sin(angle) * 0.8)
                    fill(c, ellipse(.init(x: soot.x - 0.75, y: soot.y - 0.45, width: 1.5, height: 0.9)), dark, alpha * 0.42)
                }
            }
        }
    }

    private static func kunai(_ c: CGContext, _ t: CGFloat, _ r: Int, _ sample: GestureSample, _ orange: NSColor, _ violet: NSColor, _ light: NSColor, _ dark: NSColor) {
        let contact: CGFloat = 0.46, tip = sample.position, dt = max(0, t - contact)
        let silver = NSColor(srgbRed: 0.75, green: 0.83, blue: 0.92, alpha: 1), steel = NSColor(srgbRed: 0.20, green: 0.29, blue: 0.42, alpha: 1)
        if r >= 5 && t < contact {
            // A diffuse shadow converges on the same chrome point while the
            // projectile enlarges toward the camera-facing button surface.
            let proximity = pow(clamp(t / contact), 3)
            for layer in 0..<3 {
                let spread = CGFloat(layer) * 1.1
                fill(c, ellipse(.init(x: 31 - spread, y: 17.7 - spread * 0.3, width: 8 + spread * 2, height: 2.6 + spread * 0.6)), dark, proximity * (0.13 - CGFloat(layer) * 0.035))
            }
        }
        if r >= 2 && t < contact {
            let travel = ease(t / contact)
            for i in 0..<(r >= 5 ? 3 : 2) {
                let shift = CGFloat(i) * 1.5, length = (r >= 5 ? 8 : 5) * travel
                line(c, [.init(x: tip.x + 3 + shift, y: tip.y - 2 + shift * 0.2), .init(x: tip.x + 3 + shift + length, y: tip.y - 2 + shift * 0.2 - length * 0.66)], i == 0 ? light : orange, i == 0 ? 0.58 : 0.40, (0.22 + travel * 0.35) * (1 - CGFloat(i) * 0.20))
            }
        }
        if t >= contact { kunaiImpact(c, t - contact, r, orange, light, dark) }
        c.saveGState(); c.translateBy(x: tip.x, y: tip.y); c.rotate(by: sample.rotation); c.scaleBy(x: sample.scale, y: sample.scale * sample.foreshortening)
        let blade = polygon([.zero, .init(x: -2.8, y: -7.2), .init(x: 0, y: -10.0), .init(x: 2.8, y: -7.2)])
        if r >= 5 {
            c.saveGState(); c.translateBy(x: 0.38, y: 0.24); fill(c, blade, steel); c.restoreGState()
        }
        fill(c, blade, r >= 3 ? silver : steel); stroke(c, blade, light, 0.55, 0.90)
        if r >= 3 {
            fill(c, polygon([.zero, .init(x: 0, y: -10), .init(x: 2.8, y: -7.2)]), steel)
            fill(c, polygon([.init(x: 0, y: -0.7), .init(x: -2.1, y: -7.1), .init(x: 0, y: -9.1), .init(x: -0.45, y: -6.8)]), light, 0.73)
            line(c, [.init(x: 0, y: -9.1), .init(x: 0, y: -0.55)], light, r >= 5 ? 0.62 : 0.45, 0.94)
        }
        line(c, [.init(x: -1.6, y: -10.1), .init(x: 1.6, y: -10.1)], steel, 1.1)
        line(c, [.init(x: -1.4, y: -10.2), .init(x: 1.4, y: -10.2)], orange, 0.50)
        line(c, [.init(x: 0, y: -10.6), .init(x: 0, y: -15.5)], dark, 2.6)
        line(c, [.init(x: 0.25, y: -10.6), .init(x: 0.25, y: -15.4)], violet, 1.15, 0.68)
        if r >= 3 { for i in 0..<4 { let y = -11.0 - CGFloat(i) * 1.05; line(c, [.init(x: -0.9, y: y), .init(x: 0.9, y: y - 0.45)], orange, 0.43, 0.85) } }
        stroke(c, ellipse(.init(x: -1.7, y: -19.1, width: 3.4, height: 3.4)), steel, 1.1)
        stroke(c, ellipse(.init(x: -1.7, y: -19.1, width: 3.4, height: 3.4)), light, 0.42, 0.78)
        if r >= 5 { silk(c, .init(x: 0.15, y: -18.5), .init(x: 1.5, y: -18.3), .init(x: 1.1, y: -17.2), orange, 0.48, 0.86) }
        c.restoreGState()
        if r >= 2 && t >= contact {
            let flash = exp(-dt * 42)
            // A sharp metallic edge flash at the blade penetration, distinct
            // from the round contact glints of the football and open palm.
            line(c, [.init(x: 33.9, y: 19.9), .init(x: 35.4, y: 18.7), .init(x: 36.6, y: 17.0)], light, r >= 5 ? 1.0 : 0.70, flash)
        }
    }
}
