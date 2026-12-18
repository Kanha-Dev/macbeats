import AppKit

/// The accepted Snap treatment of the classic radial web. Canonical 1.26
/// geometry remains independently sampleable; the live cue keeps its crisp catch.
@MainActor enum BeatsSpiderWebArtwork {
    struct Profile {
        let radius: CGFloat; let duration: Double; let contact: Double; let recoveryDelay: Double
        let stroke: CGFloat; let tension: CGFloat
    }
    static let profile = Profile(radius:16.5,duration:0.82,contact:0.30,recoveryDelay:0.08,stroke:0.62,tension:0.025)
    static let duration = profile.duration
    static let contactPhase = profile.contact
    static let minimumStroke: CGFloat = 0.45
    struct Layout { let center: CGPoint; let scale: CGFloat }
    struct Sample {
        let center: CGPoint
        let impactSpokes: [[CGPoint]]
        let castOrigin: CGPoint
        let castEnd: CGPoint
        let spokes: [[CGPoint]]
        let rings: [[CGPoint]]
        let webRadius: CGFloat
        let opacity: CGFloat
        init(castOrigin:CGPoint,castEnd:CGPoint,spokes:[[CGPoint]],rings:[[CGPoint]],webRadius:CGFloat,opacity:CGFloat,
             center:CGPoint = .zero,impactSpokes:[[CGPoint]] = []) {
            self.castOrigin=castOrigin;self.castEnd=castEnd;self.spokes=spokes;self.rings=rings;self.webRadius=webRadius;self.opacity=opacity
            self.center=center;self.impactSpokes=impactSpokes
        }
    }
    static func referenceRadius(targetWidth: CGFloat) -> CGFloat { min(66, max(32, targetWidth * 0.32)) }
    static func layout(size: CGSize, referenceRadius r: CGFloat, role: BeatsNavigationRole = .sidebar) -> Layout {
        .init(center:.init(x:size.width-21,y:size.height/2),scale:profile.radius/r)
    }
    static func canonicalSample(progress: Double, referenceRadius r: CGFloat = 66) -> Sample {
        let t = CGFloat(progress.isFinite ? min(1, max(0, progress)) : 0)
        func ease(_ x: CGFloat) -> CGFloat { let u = min(1, max(0, x)); return u*u*(3-2*u) }
        let fade = ease(t / 0.09) * ease((1 - t) / 0.28)
        let reach = min(1, t / 0.38), end = CGPoint(x: -r*1.15*(1-reach), y: -r*(1-reach))
        var spokes: [[CGPoint]] = [], rings: [[CGPoint]] = []
        let rr = t > 0.22 ? r * min(1, (t-0.22)/0.30) : 0
        if t > 0.22 {
            for i in 0..<8 {
                let a = CGFloat(i) * 2 * .pi / 8 - .pi/8
                spokes.append([.init(x: cos(a)*2, y: sin(a)*2), .init(x: cos(a)*(2+rr), y: sin(a)*(2+rr))])
            }
            for scale: CGFloat in [0.32, 0.65, 1] {
                rings.append((0...8).map { let a = CGFloat($0) * .pi/4 - .pi/8; let radius = rr*scale*(1+0.05*sin(CGFloat($0)*2+t*6)); return .init(x: cos(a)*radius, y: sin(a)*radius) })
            }
        }
        return .init(castOrigin: .init(x: -r*1.15, y: -r), castEnd: end, spokes: spokes, rings: rings, webRadius: rr, opacity: fade*0.88)
    }
    private static func snapSample(progress:Double,referenceRadius r:CGFloat) -> Sample {
        let t=CGFloat(min(1,max(0,progress.isFinite ? progress:0))),p=profile
        let q=Double(min(1,t*CGFloat(0.38/p.contact))),base=canonicalSample(progress:q,referenceRadius:r)
        let dt=max(0,t-CGFloat(p.contact)),stretch=1+p.tension*sin(dt*58)*exp(-dt*8)
        func stretched(_ points:[CGPoint])->[CGPoint] {points.map{.init(x:$0.x*stretch,y:$0.y*stretch)}}
        let rr=base.webRadius*stretch
        var impact:[[CGPoint]]=[]
        if t>=CGFloat(p.contact) && dt<0.14 {
            impact=(0..<8).map{let a=CGFloat($0) * .pi/4 - .pi/16;return [.init(x:cos(a)*rr*0.70,y:sin(a)*rr*0.70),.init(x:cos(a)*rr*0.98,y:sin(a)*rr*0.98)]}
        }
        let opacity=canonicalSample(progress:Double(t),referenceRadius:r).opacity*1.08
        return .init(castOrigin:base.castOrigin,castEnd:base.castEnd,spokes:base.spokes.map(stretched),rings:base.rings.map(stretched),webRadius:rr,opacity:min(0.98,opacity),impactSpokes:impact)
    }
    static func sample(progress: Double, size: CGSize, referenceRadius r: CGFloat = 66, role: BeatsNavigationRole = .sidebar) -> Sample {
        let source=snapSample(progress:progress,referenceRadius:r),fit=layout(size:size,referenceRadius:r,role:role)
        func point(_ p:CGPoint)->CGPoint {.init(x:fit.center.x+p.x*fit.scale,y:fit.center.y+p.y*fit.scale)}
        func paths(_ p:[[CGPoint]])->[[CGPoint]] {p.map{$0.map(point)}}
        return .init(castOrigin:point(source.castOrigin),castEnd:point(source.castEnd),spokes:paths(source.spokes),rings:paths(source.rings),webRadius:source.webRadius*fit.scale,
                     opacity:source.opacity,center:fit.center,impactSpokes:paths(source.impactSpokes))
    }
    static func contactPoint(size: CGSize, role: BeatsNavigationRole = .sidebar) -> CGPoint { layout(size:size,referenceRadius:66,role:role).center }
    static func draw(context c: CGContext, size: CGSize, progress: Double, referenceRadius r: CGFloat = 66, role: BeatsNavigationRole = .sidebar) {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
              r.isFinite, r > 0, progress.isFinite, progress > 0, progress < 1 else { return }
        let shape=snapSample(progress:progress,referenceRadius:r),fit=layout(size:size,referenceRadius:r,role:role)
        let stroke=profile.stroke
        guard fit.scale > 0 else { return }
        let p = MacBeatsAppTheme.spiderman.palette
        c.saveGState(); defer { c.restoreGState() }
        c.setAlpha(shape.opacity); c.translateBy(x: fit.center.x, y: fit.center.y); c.scaleBy(x: fit.scale, y: fit.scale)
        func line(_ points: [CGPoint], _ color: NSColor, _ width: CGFloat) {
            guard let first = points.first else { return }; c.beginPath(); c.move(to: first)
            for point in points.dropFirst() { c.addLine(to: point) }
            c.setStrokeColor(color.cgColor)
            // Preserve original widths proportionally, but never lose a wire
            // below a crisp subpoint Retina stroke after the uniform shrink.
            c.setLineWidth(max(width, stroke/fit.scale)); c.setLineCap(.round); c.setLineJoin(.round); c.strokePath()
        }
        line([shape.castOrigin, shape.castEnd], p.secondary, 1.5)
        for spoke in shape.spokes { line(spoke, p.secondary.withAlphaComponent(0.8), 1.6) }
        for ring in shape.rings { line(ring, p.accent.withAlphaComponent(0.75), 1) }
        for ray in shape.impactSpokes {line(ray,p.accent.withAlphaComponent(0.7),1.1)}
    }
}
