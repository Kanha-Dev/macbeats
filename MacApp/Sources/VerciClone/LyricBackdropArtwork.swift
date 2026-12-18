import AppKit
import QuartzCore

/// Final native illustrations alter art only, never text or timing.
/// One retained bank is sampled by the existing lyric clock.
@MainActor enum LyricBackdropArtwork {
    struct Mark {
        let kind: String
        let path: CGPath
        let center: CGPoint
        let radius: CGFloat
        let angle: CGFloat
        let role: Int
        let alpha: CGFloat
        let filled: Bool
        let moving: Bool
        let trim: Bool
        let seed: CGFloat
    }
    struct Pose: Equatable {
        let position: CGPoint
        let rotation: CGFloat
        let scale: CGFloat
        let scaleX: CGFloat
        let scaleY: CGFloat
        let shear: CGFloat
        let opacity: Float
        let strokeEnd: CGFloat
    }
    private static var paths: [String: CGPath] = [:]
    private static var layouts: [String: [Mark]] = [:]
    private static var pitches: [String: CGPath] = [:]
    static var cacheDiagnostics: [String: Int] { ["layouts": layouts.count, "paths": paths.count, "pitches":pitches.count] }
    static let styles: [LyricVisualStyle] = [.blueLock, .punkRocker]
    static func supports(_ style: LyricVisualStyle) -> Bool { styles.contains(style) }
    // Original Hope retains its original editorial cape/crest. Fracture extends
    // the existing Blue Lock pitch and ball. Both preserve the legacy artwork.
    static func replacesLegacy(for style: LyricVisualStyle) -> Bool { false }
    static func identity(for style: LyricVisualStyle) -> String { style == .blueLock ? "Fracture" : style == .punkRocker ? "Original Hope" : "None" }
    static func draw(context: CGContext, style: LyricVisualStyle,
                     size: CGSize, time: Double, primary: NSColor, accent: NSColor, secondary: NSColor,
                     intensity: Double = 1) {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite, time.isFinite else { return }
        let colors = palette(style: style, primary: primary, accent: accent, secondary: secondary)
        context.saveGState(); defer { context.restoreGState() }
        context.clip(to: CGRect(origin: .zero, size: size)); context.setLineCap(.round); context.setLineJoin(.round)
        for mark in geometry(style: style, size: size) {
            let p = pose(mark, time: time, intensity: intensity)
            context.saveGState(); context.translateBy(x: p.position.x, y: p.position.y); context.rotate(by: p.rotation)
            context.scaleBy(x: mark.radius*p.scale, y: mark.radius*p.scale)
            context.concatenate(.init(a:p.scaleX,b:0,c:p.shear,d:p.scaleY,tx:0,ty:0))
            let color = colors[mark.role % colors.count]
            if mark.filled { context.addPath(mark.path); context.setFillColor(color.withAlphaComponent(CGFloat(p.opacity)*(mark.kind.hasPrefix("puzzle") ? 0.16:0.10)).cgColor); context.fillPath() }
            context.addPath(mark.path); context.setStrokeColor(color.withAlphaComponent(CGFloat(p.opacity)).cgColor)
            context.setLineWidth(max(0.006, 0.9/max(1, mark.radius))); context.strokePath(); context.restoreGState()
        }
    }
    static func palette(style: LyricVisualStyle, primary: NSColor, accent: NSColor, secondary: NSColor) -> [NSColor] {
        let values: [UInt32] = style == .blueLock ? [0x63C9FF,0xB7F76E,0xD4F5F3] : [0x438EF3,0xE84C4F,0xF4C95E]
        return values.enumerated().map { index, value in
            let fixed = rgb(value), supplied = [primary, accent, secondary][index]
            return fixed.blended(withFraction: 0.08, of: supplied) ?? fixed
        }
    }
    static func pose(_ mark: Mark, time: Double, intensity: Double) -> Pose {
        let amount = CGFloat(intensity.isFinite ? min(1.6, max(0, intensity)) : 0)
        let t = amount > 0 && time.isFinite ? CGFloat(time.truncatingRemainder(dividingBy:48))/48 * 2 * .pi : 0
        var position=mark.center,rotation=mark.angle,scale:CGFloat=1,sx:CGFloat=1,sy:CGFloat=1,shear:CGFloat=0,alpha=mark.alpha,end:CGFloat=1
        let seed=mark.seed
        switch mark.kind {
        case "puzzleFracture":
            let a=t*3+seed,travel:CGFloat=0.38
            position.x += (sin(a)*travel+sin(t*3+seed*1.7)*0.16)*mark.radius*amount
            position.y += (cos(t*4+seed)*travel*0.62+sin(a*2)*0.10)*mark.radius*amount
            rotation += sin(a)*CGFloat(0.30)*amount
            sx=1-(0.12+0.12*sin(a))*amount;sy=1-(0.025+0.025*cos(a))*amount
            shear=sin(a+0.4)*CGFloat(0.15)*amount
            scale += sin(t*4+seed)*CGFloat(0.07)*amount
            alpha *= 1-0.10*(0.5+0.5*cos(a))*amount
        case "shard":
            position.x += sin(t*7+seed)*mark.radius*0.36*amount
            position.y += cos(t*5+seed)*mark.radius*0.24*amount
            rotation += sin(t*4+seed)*0.22*amount
            alpha *= 1-0.25*(0.5+0.5*sin(t*7+seed))*amount
        case "cloud":
            position.x += sin(t*2+seed)*mark.radius*0.10*amount
            position.y += cos(t*2+seed)*mark.radius*0.014*amount
        case "lift":
            let a=t*6+seed
            position.x += sin(a)*mark.radius*0.035*amount
            rotation += sin(a)*0.028*amount
            shear=sin(a+0.6)*0.06*amount
            sx=1+cos(a)*0.035*amount;sy=1+sin(a+0.4)*0.018*amount
            end=1-0.32*(0.5+0.5*sin(a))*amount
        case "hopeBird":
            position.x += sin(t*3+seed)*mark.radius*0.46*amount
            position.y += cos(t*2+seed)*mark.radius*0.18*amount
            sy=1-(0.08+0.08*sin(t*9+seed))*amount
            rotation += sin(t*3+seed)*0.08*amount
        case "sunbeam":
            rotation += sin(t*2+seed)*0.025*amount
            alpha *= 1-0.18*(0.5+0.5*cos(t*4+seed))*amount
        case "spark":
            scale += sin(t*6+seed)*0.12*amount
            alpha *= 1-0.24*(0.5+0.5*sin(t*6+seed))*amount
        default: break
        }
        return .init(position:position,rotation:rotation,scale:scale,scaleX:sx,scaleY:sy,shear:shear,opacity:Float(alpha),strokeEnd:max(0.05,end))
    }
    static func geometry(style: LyricVisualStyle, size: CGSize) -> [Mark] {
        guard supports(style), size.width>0,size.height>0,size.width.isFinite,size.height.isFinite else{return []}
        let key="\(style.rawValue)|\(size.width)|\(size.height)"
        if let cached=layouts[key]{return cached}
        let w=size.width,h=size.height,u=min(w,h)
        var result:[Mark]=[]
        func add(_ kind:String,_ x:CGFloat,_ y:CGFloat,_ rawRadius:CGFloat,_ role:Int=0,_ alpha:CGFloat=0.5,_ angle:CGFloat=0,
                 filled:Bool=false,moving:Bool=true,trim:Bool=false,seed:CGFloat?=nil,envelope:CGSize=CGSize(width:2.7,height:2.7)) {
            let center=CGPoint(x:w*x,y:h*y),padding:CGFloat=14
            let rx=max(0,min(center.x,w-center.x)-padding)/max(0.1,envelope.width)
            let ry=max(0,min(center.y,h-center.y)-padding)/max(0.1,envelope.height)
            let radius=min(u*rawRadius,rx,ry)
            guard radius>=0.5 else{return}
            let pathKind=kind.hasPrefix("puzzle") ? "puzzle":kind
            result.append(.init(kind:kind,path:path(pathKind),center:center,radius:radius,angle:angle,role:role,alpha:alpha,filled:filled,moving:moving,trim:trim,seed:seed ?? CGFloat(result.count)*0.83))
        }
        if style == .blueLock {
            // Authored irregular anchors: no repeated columns, rows, rings or
            // evenly-spaced rail. Size/depth and motion have independent seeds.
            let anchors:[CGPoint]=[.init(x:0.07,y:0.18),.init(x:0.17,y:0.82),.init(x:0.285,y:0.12),.init(x:0.41,y:0.88),
                .init(x:0.73,y:0.71),.init(x:0.88,y:0.23),.init(x:0.61,y:0.08),.init(x:0.69,y:0.91),
                .init(x:0.92,y:0.64),.init(x:0.12,y:0.45),.init(x:0.25,y:0.65),.init(x:0.80,y:0.43),
                .init(x:0.485,y:0.17),.init(x:0.63,y:0.58),.init(x:0.36,y:0.32),.init(x:0.90,y:0.87),
                .init(x:0.21,y:0.27),.init(x:0.74,y:0.16)]
            for i in 0..<18 {
                let a=anchors[i%anchors.count],seed=CGFloat(i)*1.719+19
                let small=i%3==1,r:CGFloat=small ? 0.013+CGFloat(i%4)*0.002:0.027+CGFloat((i*7)%5)*0.0035
                add("puzzleFracture",a.x,a.y,r*1.12,i%4==0 ? 1:i%7==0 ? 2:0,small ? 0.30:0.55+CGFloat(i%3)*0.065,
                    CGFloat(i)*0.71+sin(CGFloat(i)*1.89)*0.5,filled:i%3 != 0,seed:seed,envelope:CGSize(width:3.6,height:3.6))
            }
            let points:[CGPoint]=[.init(x:0.09,y:0.59),.init(x:0.87,y:0.52),.init(x:0.32,y:0.085),.init(x:0.76,y:0.86),.init(x:0.51,y:0.80),.init(x:0.70,y:0.29)]
            for(i,a)in points.enumerated(){add("shard",a.x,a.y,0.022,i%3==0 ? 1:0,0.28+CGFloat(i%3)*0.06,CGFloat(i)*0.9,filled:true,seed:CGFloat(i)*2.41)}
        } else {
            // The original center crest, left cape and lyric-aware doodles
            // remain in the legacy editorial layer. Added art uses free air.
            add("cloud",0.89,0.79,0.115,0,0.39,envelope:.init(width:1.5,height:1.4))
            add("cloud",0.79,0.18,0.085,0,0.21,envelope:.init(width:1.5,height:1.4))
            add("sunbeam",0.91,0.58,0.18,2,0.22,0.13,envelope:.init(width:0.65,height:1.5))
            add("hopeBird",0.86,0.61,0.034,2,0.56,0.19)
            add("hopeBird",0.075,0.52,0.022,0,0.35,-0.12)
            add("lift",0.935,0.40,0.15,1,0.28,envelope:.init(width:0.65,height:1.5))
            for(i,a)in [(0.09,0.18),(0.17,0.62),(0.91,0.28),(0.77,0.90),(0.31,0.12),(0.83,0.48)].enumerated(){add("spark",a.0,a.1,0.006,i%2==0 ? 2:0,0.26,seed:CGFloat(i)*1.91)}
        }
        if layouts.count>=48{layouts.removeAll(keepingCapacity:true)}
        layouts[key]=result;return result
    }
    private static func rgb(_ v: UInt32) -> NSColor { .init(srgbRed:CGFloat(v>>16&255)/255,green:CGFloat(v>>8&255)/255,blue:CGFloat(v&255)/255,alpha:1) }
    /// Replaces the former rectangular Blue Lock field in its existing slot.
    /// All lines share one ground-plane projection, including penalty geometry.
    static func soccerPitchPath(in bounds:CGRect)->CGPath {
        guard bounds.width>0,bounds.height>0 else{return CGMutablePath()}
        let key="\(bounds)";if let value=pitches[key]{return value}
        let p=CGMutablePath()
        func point(_ x:CGFloat,_ d:CGFloat)->CGPoint {
            let q=1.12*d/(1+0.12*d),width=bounds.width*(0.78+q*0.22)
            return .init(x:bounds.midX+(x-0.5)*width,y:bounds.maxY-q*bounds.height)
        }
        func line(_ pairs:[(CGFloat,CGFloat)]) {guard let a=pairs.first else{return};p.move(to:point(a.0,a.1));for a in pairs.dropFirst(){p.addLine(to:point(a.0,a.1))}}
        func ellipse(_ x:CGFloat,_ d:CGFloat,_ rx:CGFloat,_ rd:CGFloat,_ start:CGFloat=0,_ end:CGFloat=2 * .pi) {
            for i in 0...64 {let a=start+(end-start)*CGFloat(i)/64,q=point(x+cos(a)*rx,d+sin(a)*rd);if i==0{p.move(to:q)}else{p.addLine(to:q)}}
        }
        line([(0,0),(1,0),(1,1),(0,1),(0,0)]);line([(0.5,0),(0.5,1)])
        ellipse(0.5,0.5,0.088,0.136);ellipse(0.5,0.5,0.003,0.005)
        for side:CGFloat in [0,1] {
            func x(_ d:CGFloat)->CGFloat{side==0 ? d:1-d}
            line([(x(0),0.20),(x(0.157),0.20),(x(0.157),0.80),(x(0),0.80)])
            line([(x(0),0.35),(x(0.052),0.35),(x(0.052),0.65),(x(0),0.65)])
            line([(x(0),0.44),(x(-0.019),0.44),(x(-0.019),0.56),(x(0),0.56)])
            ellipse(x(0.105),0.5,0.003,0.005)
            let a:CGFloat=side==0 ? 0:.pi
            ellipse(x(0.105),0.5,0.088,0.136,a-0.83,a+0.83)
        }
        let value=p.copy()!;if pitches.count>=24{pitches.removeAll(keepingCapacity:true)};pitches[key]=value;return value
    }
    private static func path(_ kind:String)->CGPath {
        if let cached=paths[kind]{return cached}
        let p=CGMutablePath()
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint{.init(x:x,y:y)}
        func line(_ points:[(CGFloat,CGFloat)]){guard let first=points.first else{return};p.move(to:q(first.0,first.1));for a in points.dropFirst(){p.addLine(to:q(a.0,a.1))}}
        switch kind {
        case "puzzle":
            func piece(_ scale:CGFloat) {
                func point(_ x:CGFloat,_ y:CGFloat)->CGPoint{q(x*scale,y*scale)}
                p.move(to:point(-0.44,-0.5))
                for side in 0..<4 {
                    let a=CGFloat(side) * .pi/2,sign:CGFloat=side<2 ? -1:1
                    func v(_ x:CGFloat,_ y:CGFloat)->CGPoint{point(x*cos(a)-y*sin(a),x*sin(a)+y*cos(a))}
                    p.addLine(to:v(-0.15,-0.5));p.addCurve(to:v(-0.18,-0.5+sign*0.12),control1:v(-0.10,-0.5),control2:v(-0.18,-0.5+sign*0.04))
                    p.addCurve(to:v(0,-0.5+sign*0.30),control1:v(-0.23,-0.5+sign*0.22),control2:v(-0.12,-0.5+sign*0.30))
                    p.addCurve(to:v(0.18,-0.5+sign*0.12),control1:v(0.12,-0.5+sign*0.30),control2:v(0.23,-0.5+sign*0.22))
                    p.addCurve(to:v(0.15,-0.5),control1:v(0.18,-0.5+sign*0.04),control2:v(0.10,-0.5))
                    p.addLine(to:v(0.44,-0.5));p.addQuadCurve(to:v(0.5,-0.44),control:v(0.5,-0.5))
                };p.closeSubpath()
            }
            piece(1);piece(0.88)
            line([(-0.37,-0.43),(-0.22,-0.43)]);line([(0.43,0.20),(0.43,0.40),(0.23,0.40)])
        case "shard":
            line([(-0.42,-0.70),(0.42,-0.12),(0.14,0.72),(-0.19,0.24),(-0.42,-0.70)])
            line([(-0.19,0.24),(0.42,-0.12)])
        case "cloud":
            p.move(to:q(-1,-0.12));p.addCurve(to:q(-0.44,0.28),control1:q(-1.04,0.25),control2:q(-0.72,0.46));p.addCurve(to:q(0.25,0.35),control1:q(-0.49,0.91),control2:q(0.22,0.82));p.addCurve(to:q(0.91,-0.12),control1:q(0.69,0.68),control2:q(1.18,0.17));p.addLine(to:q(-1,-0.12));line([(-0.74,-0.29),(0.50,-0.29)])
        case "lift":
            for i in 0..<3 {let x=CGFloat(i)*0.08;p.move(to:q(-0.17+x,-1));p.addCurve(to:q(0.04+x,1.02),control1:q(0.28+x,-0.35),control2:q(-0.34+x,0.39))}
        case "hopeBird":
            p.move(to:q(-0.94,0.06));p.addCurve(to:q(0,0.05),control1:q(-0.55,0.57),control2:q(-0.20,0.46));p.addCurve(to:q(0.94,0.20),control1:q(0.28,0.46),control2:q(0.61,0.51));p.addQuadCurve(to:q(0, -0.15),control:q(0.43,-0.03));p.addQuadCurve(to:q(-0.94,0.06),control:q(-0.53,-0.08))
            line([(-0.06,0.04),(0.06,-0.21),(0.17,-0.14)])
        case "sunbeam":
            for i in 0..<5 {let x=CGFloat(i)*0.13-0.26;p.move(to:q(x,-1));p.addLine(to:q(x*0.55,1.03))}
        default:
            line([(-1,0),(1,0)]);line([(0,-1),(0,1)])
        }
        let immutable=p.copy()!;paths[kind]=immutable;return immutable
    }
}
