import AppKit

/// Reference-led rear-view vector art. Eight traced PDF poses share one cached
/// document; native curves supply the jump, timing, ball flight and finite impact.
/// This renderer owns no view, timer, playback state or preference storage.
@MainActor enum BeatsHinataSpriteArtwork {
    static let designSize = CGSize(width: 72, height: 48)
    private static let cellSize: CGFloat = 40
    private static let strike = CGPoint(x: 43, y: 12)
    private static let hitNormal = CGVector(dx: 1.28 / hypot(1.28, 1.19), dy: -1.19 / hypot(1.28, 1.19))
    private static let ballAtStrike = CGPoint(x: strike.x + hitNormal.dx * 1.75, y: strike.y + hitNormal.dy * 1.75)
    // Pixel coordinates were calibrated against the immutable atlas crops.
    // Waist/neck registration aligns the jersey plane during short dissolves.
    private static let sourceHips: [CGPoint] = [
        .init(x:231,y:270), .init(x:235,y:263), .init(x:245,y:250), .init(x:245,y:246),
        .init(x:248,y:225), .init(x:245,y:214), .init(x:222,y:222), .init(x:215,y:235)
    ]
    private static let sourceNecks: [CGPoint] = [
        .init(x:216,y:193), .init(x:214,y:185), .init(x:215,y:176), .init(x:201,y:168),
        .init(x:207,y:140), .init(x:208,y:132), .init(x:207,y:139), .init(x:208,y:152)
    ]
    private static let sourceHands: [CGPoint] = [
        .init(x:278,y:166), .init(x:286,y:154), .init(x:250,y:137), .init(x:272,y:88),
        .init(x:306,y:52), .init(x:323,y:147), .init(x:318,y:249), .init(x:320,y:288)
    ]
    private static let sourceGuideHands: [CGPoint] = [
        .init(x:205,y:43), .init(x:198,y:46), .init(x:167,y:80), .init(x:126,y:246),
        .init(x:114,y:224), .init(x:124,y:245), .init(x:129,y:291), .init(x:129,y:309)
    ]
    struct AssetInfo {
        let url: URL
        /// Original atlas dimensions are retained solely as calibrated source metadata.
        let width, height, frameCount, estimatedDecodedBytes: Int
        let isVector: Bool
        let pageSize: CGSize
        let pathStorageBytes: Int
    }
    private struct Atlas {
        let info: AssetInfo
        let document: CGPDFDocument
        let frames: [CGPDFPage]
    }
    private static let atlas: Atlas? = {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let suffix = "ThemeMotion/HinataSpikeVector-v1.pdf"
        var candidates = [Bundle.main.resourceURL?.appendingPathComponent(suffix)].compactMap { $0 }
        // Installed applications only consume their bundled resource. Isolated
        // CLI/native fixtures may resolve the same checked-in asset from cwd.
        if Bundle.main.bundleURL.pathExtension != "app" {
            candidates += [cwd.appendingPathComponent("Resources/" + suffix),
                cwd.appendingPathComponent("MacApp/Resources/" + suffix)]
        }
        for url in candidates {
            guard let document = CGPDFDocument(url as CFURL), document.numberOfPages == 8 else { continue }
            var pages: [CGPDFPage] = []
            for index in 1...8 {
                guard let page = document.page(at: index),
                    abs(page.getBoxRect(.mediaBox).width - 443.5) < 0.01,
                    abs(page.getBoxRect(.mediaBox).height - 443.5) < 0.01 else { break }
                pages.append(page)
            }
            guard pages.count == 8 else { continue }
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return .init(info: .init(url: url, width: 1774, height: 887,
                frameCount: pages.count, estimatedDecodedBytes: 0, isVector: true,
                pageSize: .init(width: 443.5, height: 443.5), pathStorageBytes: bytes),
                document: document, frames: pages)
        }
        return nil
    }()
    static var assetInfo: AssetInfo? { atlas?.info }
    static var assetsAvailable: Bool { atlas != nil }

    struct Sample {
        let hand, guideHand, handSurfacePoint, ballCenter, actorHip: CGPoint
        let actorBounds, actorCoreBounds: CGRect
        let ballRadius, ballRotation, ballTextureRotation, ballCompression, impact: CGFloat
        let ballAxes: CGSize
        let outgoingDirection: CGVector
        let depthZ, perspectiveScale: CGFloat
        let incomingVector: SIMD3<Double>
        let canonicalProgress: CGFloat
        let firstPose, secondPose: Int
        let poseBlend: CGFloat
        let assetLoaded: Bool
    }
    private struct PoseBlend {
        let first, second: Int
        let amount: CGFloat
    }
    private struct Scene {
        let hand, guideHand, hip, ball: CGPoint
        let frame: PoseBlend
        let rotation, radius, spin, compression, impact, depth, perspective: CGFloat
        let ballAxes: CGSize
    }
    private static func ease(_ value: CGFloat) -> CGFloat {
        let t = min(1, max(0, value)); return t * t * (3 - 2 * t)
    }
    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
    private static func point(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        .init(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t))
    }
    private static func fit(_ size: CGSize) -> (scale: CGFloat, origin: CGPoint) {
        let scale = min(size.width / designSize.width, size.height / designSize.height)
        return (scale, .init(x: (size.width - designSize.width * scale) / 2,
            y: (size.height - designSize.height * scale) / 2))
    }
    static func contactPoint(size: CGSize) -> CGPoint {
        let f = fit(size)
        return .init(x: f.origin.x + strike.x * f.scale, y: f.origin.y + strike.y * f.scale)
    }
    private static func canonical(_ progress: CGFloat) -> CGFloat {
        let contact = CGFloat(BeatsSportsClickArtwork.hinataProfile.contact)
        if progress <= contact { return 0.52 * pow(progress / contact, 0.82) }
        let u = (progress - contact) / (1 - contact)
        return 0.52 + 0.48 * u
    }
    /// Pose changes are brief aligned dissolves, with continuous native jump
    /// motion throughout. Large terminal arm changes stay a rapid anime whip.
    private static func pose(_ phase: CGFloat) -> PoseBlend {
        let boundaries: [CGFloat] = [0.15, 0.255, 0.365, 0.46, 0.585, 0.72, 0.855]
        let halfWidth: CGFloat = 0.018
        for (index, boundary) in boundaries.enumerated() {
            if phase < boundary - halfWidth { return .init(first: index, second: index, amount: 0) }
            if phase <= boundary + halfWidth {
                return .init(first: index, second: index + 1,
                    amount: ease((phase - boundary + halfWidth) / (2 * halfWidth)))
            }
        }
        return .init(first: 7, second: 7, amount: 0)
    }
    private static func rotated(_ p: CGPoint, _ angle: CGFloat) -> CGPoint {
        .init(x: p.x * cos(angle) - p.y * sin(angle), y: p.x * sin(angle) + p.y * cos(angle))
    }
    private static func sourceOffset(_ source:CGPoint,index:Int)->CGPoint {
        .init(x:(source.x-sourceHips[index].x)/443.5*cellSize,
            y:(source.y-sourceHips[index].y)/443.5*cellSize)
    }
    private static func spine(_ index:Int)->CGPoint {
        sourceOffset(sourceNecks[index],index:index)
    }
    private static func alignment(_ index:Int,blend:PoseBlend)->CGAffineTransform {
        if blend.first==blend.second || (blend.amount==0 && index==blend.first) || (blend.amount==1 && index==blend.second) {return .identity}
        let a=spine(index),b=point(spine(blend.first),spine(blend.second),blend.amount)
        let al=max(0.001,hypot(a.x,a.y)),bl=max(0.001,hypot(b.x,b.y))
        let ax=a.x/al,ay=a.y/al,bx=b.x/bl,by=b.y/bl,ratio=bl/al
        return .init(a:bx*ax*ratio+by*ay,b:by*ax*ratio-bx*ay,
            c:bx*ay*ratio-by*ax,d:by*ay*ratio+bx*ax,tx:0,ty:0)
    }
    private static func mappedOffset(_ source:CGPoint,index:Int,blend:PoseBlend)->CGPoint {
        sourceOffset(source,index:index).applying(alignment(index,blend:blend))
    }
    private static func scene(_ progress: CGFloat) -> Scene {
        let phase = canonical(progress), blend = pose(phase)
        let offset = sourceOffset(sourceHands[4],index:4)
        let contactHip = CGPoint(x: strike.x - offset.x, y: strike.y - offset.y)
        let contact = CGFloat(BeatsSportsClickArtwork.hinataProfile.contact)
        let after = max(0, (progress - contact) / (1 - contact))
        let depth = progress < contact ? sin(progress / contact * .pi) * 0.22 : sin(after * .pi) * 0.06
        let perspective = 1 + depth * 0.12
        let jump: CGFloat = 4.3
        let firstHip = CGPoint(x:35.97,y:33.84)
        let apex = CGPoint(x:contactHip.x-1.8,y:contactHip.y-max(0,jump-2.8)*0.5)
        let hip: CGPoint
        if phase < 0.30 { hip = point(firstHip, apex, ease(phase / 0.30)) }
        else if phase <= 0.52 { hip = point(apex, contactHip, ease((phase - 0.30) / 0.22)) }
        else { hip = point(contactHip, .init(x:36.8,y:31.0), ease((phase - 0.52) / 0.48)) }
        let rotation = phase <= 0.52 ? sin(phase / 0.52 * .pi) * (-0.035)
            : sin((phase - 0.52) / 0.48 * .pi) * 0.025
        func placed(_ points:[CGPoint])->CGPoint {
            let a=mappedOffset(points[blend.first],index:blend.first,blend:blend)
            let b=mappedOffset(points[blend.second],index:blend.second,blend:blend)
            let mixed=point(a,b,blend.amount),rotated=rotated(.init(x:mixed.x*perspective,y:mixed.y*perspective),rotation)
            return .init(x:hip.x+rotated.x,y:hip.y+rotated.y)
        }
        let hand=placed(sourceHands),guide=placed(sourceGuideHands)
        let impact = exp(-pow((progress - contact) / 0.025, 2))
        let nominalBall: CGPoint
        if progress <= contact {
            let u = progress / contact
            nominalBall = .init(x: lerp(35.6, ballAtStrike.x, ease(u)),
                y: lerp(12.1, ballAtStrike.y, u) - sin(u * .pi) * 4.5)
        } else {
            nominalBall = .init(x: ballAtStrike.x + sin(after * .pi / 2) * 24,
                y: ballAtStrike.y + pow(after, 4) * 24)
        }
        let radius: CGFloat = 1.75 * (1 - 0.42 * ease(after))
        let spinSpeed: CGFloat = 25
        let axes=CGSize(width:radius*(1-impact*0.24),height:radius*(1+impact*0.18))
        let ball=CGPoint(x:nominalBall.x-hitNormal.dx*radius*impact*0.24,
            y:nominalBall.y-hitNormal.dy*radius*impact*0.24)
        return .init(hand:hand,guideHand:guide,hip:hip,ball:ball,frame:blend,rotation:rotation,
            radius:radius,spin:progress*spinSpeed,compression:impact,impact:impact,depth:depth,
            perspective:perspective,ballAxes:axes)
    }
    static func sample(size: CGSize, progress: Double) -> Sample? {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite, progress.isFinite else { return nil }
        let t = CGFloat(min(1, max(0, progress))), s = scene(t), f = fit(size)
        func fitted(_ p: CGPoint) -> CGPoint { .init(x: f.origin.x + p.x * f.scale, y: f.origin.y + p.y * f.scale) }
        let bodySpine=point(spine(s.frame.first),spine(s.frame.second),s.frame.amount)
        let coreOffset=rotated(.init(x:bodySpine.x*s.perspective*0.48,y:bodySpine.y*s.perspective*0.48),s.rotation)
        let core=CGRect(x:s.hip.x+coreOffset.x-2.75,y:s.hip.y+coreOffset.y-2.4,width:5.5,height:4.8)
        let ballAngle=atan2(hitNormal.dy,hitNormal.dx)
        let delta=rotated(.init(x:s.hand.x-s.ball.x,y:s.hand.y-s.ball.y),-ballAngle)
        let q=sqrt(pow(delta.x/s.ballAxes.width,2)+pow(delta.y/s.ballAxes.height,2))
        let surfaceDelta=rotated(.init(x:delta.x/max(0.0001,q),y:delta.y/max(0.0001,q)),ballAngle)
        let surface=CGPoint(x:s.ball.x+surfaceDelta.x,y:s.ball.y+surfaceDelta.y)
        let contact = CGFloat(BeatsSportsClickArtwork.hinataProfile.contact)
        let previous = scene(max(0, contact - 0.015)), at = scene(contact)
        var incoming = SIMD3<Double>(Double(at.hand.x - previous.hand.x) / 72,
            Double(at.hand.y - previous.hand.y) / 48, Double(at.depth - previous.depth))
        let length = sqrt(incoming.x * incoming.x + incoming.y * incoming.y + incoming.z * incoming.z)
        incoming = length > 0 ? incoming / length : .init(0, 0, -1)
        let actorRect=CGRect(x:f.origin.x+(s.hip.x-20)*f.scale,y:f.origin.y+(s.hip.y-28)*f.scale,width:40*f.scale,height:40*f.scale)
        let coreRect=CGRect(x:f.origin.x+core.minX*f.scale,y:f.origin.y+core.minY*f.scale,width:core.width*f.scale,height:core.height*f.scale)
        let axes=CGSize(width:s.ballAxes.width*f.scale,height:s.ballAxes.height*f.scale)
        return Sample(hand:fitted(s.hand),guideHand:fitted(s.guideHand),handSurfacePoint:fitted(surface),ballCenter:fitted(s.ball),actorHip:fitted(s.hip),
            actorBounds:actorRect,actorCoreBounds:coreRect,ballRadius:s.radius*f.scale,ballRotation:ballAngle,ballTextureRotation:s.spin,
            ballCompression:s.compression,impact:s.impact,ballAxes:axes,outgoingDirection:.init(dx:0.74,dy:0.6726068688),
            depthZ:s.depth,perspectiveScale:s.perspective,incomingVector:incoming,canonicalProgress:canonical(t),
            firstPose:s.frame.first,secondPose:s.frame.second,poseBlend:s.frame.amount,assetLoaded:atlas != nil)
    }

    private static func sprite(_ index:Int,hip:CGPoint,rotation:CGFloat,perspective:CGFloat,blend:PoseBlend,alpha:CGFloat,context c:CGContext) {
        guard alpha > 0.001, let atlas else { return }
        let page = atlas.frames[index], scale = cellSize / 443.5
        // Retain each original integer crop's dimensions, rather than stretching
        // a vector page to a new box and shifting the calibrated hand anchors.
        let sourceWidth: CGFloat = index % 4 % 2 == 0 ? 443 : 444
        let sourceHeight: CGFloat = index < 4 ? 443 : 444
        let rect = CGRect(x: -sourceHips[index].x * scale, y: -sourceHips[index].y * scale,
            width: sourceWidth * scale, height: sourceHeight * scale)
        c.saveGState(); defer { c.restoreGState() }
        c.setAlpha(alpha);c.translateBy(x:hip.x,y:hip.y);c.rotate(by:rotation)
        c.scaleBy(x:perspective,y:perspective);c.concatenate(alignment(index,blend:blend))
        c.translateBy(x: rect.minX, y: rect.maxY)
        c.scaleBy(x: rect.width / 443.5, y: -rect.height / 443.5)
        c.drawPDFPage(page)
    }
    private static func line(_ points: [CGPoint]) -> CGPath {
        let p = CGMutablePath(); if let first = points.first { p.move(to: first); for q in points.dropFirst() { p.addLine(to: q) } }; return p
    }
    private static func stroke(_ c: CGContext, _ p: CGPath, color: NSColor, width: CGFloat, alpha: CGFloat) {
        c.setStrokeColor(color.withAlphaComponent(alpha).cgColor); c.setLineWidth(width); c.addPath(p); c.strokePath()
    }
    struct BallTreatment {
        let name: String
        let blue, yellow: NSColor
        let seamWidth, highlight, panelSweep: CGFloat
        let trailCount: Int
    }
    static let ballTreatment = BallTreatment(name: "Electric whip", blue: .init(srgbRed: 0.015, green: 0.31, blue: 0.94, alpha: 1), yellow: .init(srgbRed: 1, green: 0.88, blue: 0.12, alpha: 1), seamWidth: 0.07, highlight: 0.50, panelSweep: 0.92, trailCount: 3)
    private static func ball(_ s: Scene, context c: CGContext) {
        let r = s.radius, treatment = ballTreatment
        let seam = NSColor(srgbRed: 0.015, green: 0.035, blue: 0.12, alpha: 1)
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x:s.ball.x,y:s.ball.y);c.rotate(by:atan2(hitNormal.dy,hitNormal.dx))
        c.scaleBy(x:s.ballAxes.width/r,y:s.ballAxes.height/r)
        let sphere = CGPath(ellipseIn: .init(x: -r, y: -r, width: 2*r, height: 2*r), transform: nil)
        c.addPath(sphere); c.clip(); c.setFillColor(treatment.yellow.cgColor)
        c.fill(.init(x: -r, y: -r, width: 2*r, height: 2*r))
        c.saveGState();c.rotate(by:s.spin)
        // Three curved blue panel groups alternate with the yellow groups.
        // Paired seams follow the spherical wrap, rather than flat pie wedges.
        for i in 0..<3 {
            c.saveGState();c.rotate(by:CGFloat(i)*2 * .pi/3)
            let panel=CGMutablePath();panel.move(to:.init(x:-r*0.30,y:-r*1.18))
            panel.addCurve(to:.init(x:r*1.13,y:r*0.49),control1:.init(x:r*treatment.panelSweep,y:-r*0.85),control2:.init(x:r*0.05,y:r*0.20))
            panel.addCurve(to:.init(x:r*0.55,y:r*1.03),control1:.init(x:r*1.15,y:r*0.78),control2:.init(x:r*0.80,y:r*1.02))
            panel.addCurve(to:.init(x:-r*0.73,y:-r*1.18),control1:.init(x:-r*0.13,y:r*0.55),control2:.init(x:r*0.18,y:-r*0.53));panel.closeSubpath()
            c.setFillColor(treatment.blue.cgColor);c.addPath(panel);c.fillPath()
            stroke(c,panel,color:seam,width:treatment.seamWidth*r,alpha:0.72)
            for offset:CGFloat in [-0.06,0.16] {
                let groove=CGMutablePath();groove.move(to:.init(x:r*(-0.48+offset),y:-r*1.06))
                groove.addCurve(to:.init(x:r*(0.82+offset),y:r*0.79),control1:.init(x:r*(0.48+offset),y:-r*0.62),control2:.init(x:r*(-0.12+offset),y:r*0.26))
                stroke(c,groove,color:seam,width:r*treatment.seamWidth*0.48,alpha:0.52)
            }
            c.restoreGState()
        }
        c.restoreGState()
        let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            CGColor(gray: 1, alpha: treatment.highlight), CGColor(gray: 1, alpha: 0), CGColor(gray: 0, alpha: 0.53)] as CFArray, locations: [0, 0.40, 1])!
        c.drawRadialGradient(shade, startCenter: .init(x: -r*0.38, y: -r*0.45), startRadius: 0,
            endCenter: .init(x: r*0.12, y: r*0.16), endRadius: r*1.20, options: [.drawsAfterEndLocation])
        let rim=CGMutablePath();rim.addArc(center:.zero,radius:r*0.94,startAngle:-2.72,endAngle:-1.20,clockwise:false)
        stroke(c,rim,color:.white,width:r*0.065,alpha:treatment.highlight*0.80)
    }
    static func draw(context c: CGContext, size: CGSize, progress: Double) {
        guard progress.isFinite, progress > 0, progress < 1, size.width > 0, size.height > 0,
              size.width.isFinite, size.height.isFinite, atlas != nil else { return }
        let t = CGFloat(progress), s = scene(t), f = fit(size)
        let orange = NSColor(srgbRed: 1, green: 0.52, blue: 0.12, alpha: 1)
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: f.origin.x, y: f.origin.y); c.scaleBy(x: f.scale, y: f.scale)
        c.setLineCap(.round); c.setLineJoin(.round)
        // This layer preserves the caller's presentation fade when per-sprite
        // blending changes its internal alpha.
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        let contact = CGFloat(BeatsSportsClickArtwork.hinataProfile.contact)
        if t > contact {
            let count = ballTreatment.trailCount
            for i in 1...count {
                let old = scene(max(contact, t - CGFloat(i)*0.012))
                let treatment = ballTreatment
                let color = treatment.blue
                stroke(c, line([old.ball, s.ball]), color: color, width: max(0.20, s.radius*0.36), alpha: 0.34/CGFloat(i))
            }
        }
        ball(s, context: c)
        // Weighted additive interpolation is isolated from the ball/background.
        // Shared opaque jersey pixels therefore remain opaque at blend0.5.
        c.saveGState();c.beginTransparencyLayer(auxiliaryInfo:nil)
        sprite(s.frame.first,hip:s.hip,rotation:s.rotation,perspective:s.perspective,blend:s.frame,alpha:1-s.frame.amount,context:c)
        if s.frame.second != s.frame.first {
            c.setBlendMode(.plusLighter)
            sprite(s.frame.second,hip:s.hip,rotation:s.rotation,perspective:s.perspective,blend:s.frame,alpha:s.frame.amount,context:c)
        }
        c.endTransparencyLayer();c.restoreGState()
        if t >= contact {
            let after = t - contact, alpha = max(0, 1 - after/0.13)
            if alpha > 0 {
                let count = 6
                for i in 0..<count {
                    let a = CGFloat(i)*2 * .pi/CGFloat(count), radius = 2.2 + after*12
                    stroke(c, line([.init(x: ballAtStrike.x+cos(a)*radius, y: ballAtStrike.y+sin(a)*radius),
                        .init(x: ballAtStrike.x+cos(a)*(radius+1.0), y: ballAtStrike.y+sin(a)*(radius+1.0))]), color: orange, width: 0.35, alpha: alpha*0.8)
                }
            }
        }
        c.endTransparencyLayer()
    }
}
