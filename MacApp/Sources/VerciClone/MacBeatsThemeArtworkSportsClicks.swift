import AppKit

/// Tiny, local sidebar gestures. The caller owns clipping, lifetime and its
/// single animation clock. No background artwork, view or timer lives here.
@MainActor enum BeatsSportsClickArtwork {
    private static let cyan = CGColor(red: 0.43, green: 0.82, blue: 1, alpha: 1)
    private static let lime = CGColor(red: 0.71, green: 0.97, blue: 0.39, alpha: 1)
    private static let orange = CGColor(red: 1, green: 0.56, blue: 0.16, alpha: 1)
    private static let paleOrange = CGColor(red: 1, green: 0.77, blue: 0.45, alpha: 1)
    private static let paper = CGColor(red: 0.96, green: 0.94, blue: 0.87, alpha: 1)
    private static let skin = CGColor(red: 1, green: 0.83, blue: 0.66, alpha: 1)
    private static let jersey = CGColor(red: 0.06, green: 0.075, blue: 0.085, alpha: 1)

    static func selectedRevision(for theme: MacBeatsAppTheme) -> Int { 5 }
    static func contactPhase(theme: MacBeatsAppTheme, revision: Int) -> Double {
        theme == .haikyuu ? hinataProfile.contact : 0.52
    }
    struct HinataProfile {
        let duration: Double, contact: Double, recoveryDelay: Double
        let scale: CGSize, offset: CGSize
        let rotation: Double, pitch: Double, yaw: Double, stiffness: Double, damping: Double
        let anchor: CGPoint
    }
    static let hinataProfile = HinataProfile(duration:1.05,contact:0.46,recoveryDelay:0.10,scale:.init(width:-0.055,height:-0.10),offset:.init(width:0.3,height:0.7),rotation:-0.55,pitch:2.5,yaw:0.5,stiffness:1250,damping:18,anchor:.init(x:0.88,y:0.45))
    static func contactPoint(for theme:MacBeatsAppTheme,size:CGSize)->CGPoint {
        theme == .haikyuu ? BeatsHinataSpriteArtwork.contactPoint(size:size):contactPoint(size:size)
    }
    static func hinataSample(size:CGSize,progress:Double)->BeatsHinataSpriteArtwork.Sample? {
        BeatsHinataSpriteArtwork.sample(size:size,progress:progress)
    }
    static func contactPoint(size: CGSize) -> CGPoint {
        let scale = min(size.width / 54, size.height / 30)
        return .init(x: (size.width - 54 * scale) / 2 + 46 * scale,
                     y: (size.height - 30 * scale) / 2 + 14 * scale)
    }
    /// Direction is the incoming physical gesture in the painter's y-down
    /// design coordinates. The reaction engine applies it to real button chrome.
    static func contactDirection(for theme: MacBeatsAppTheme) -> CGVector {
        theme == .blueLock ? unit(0.928,-0.372) : unit(2,10.8)
    }
    struct ContactSample: Sendable {
        let actorCenter: CGPoint
        let actorPoint: CGPoint
        let contactPoint: CGPoint
        let direction: CGVector
        let phase: Double
        let compression: CGFloat
        /// Positive Z is toward the camera, outside the button's screen plane.
        let depthZ: CGFloat
        let perspectiveScale: CGFloat
        let incomingVector: SIMD3<Double>
    }
    /// Geometry comes from the exact path/pose used below by the painter.
    /// Actor point is the ball's leading material edge or the open hand's tip.
    static func contactSample(theme: MacBeatsAppTheme, size: CGSize, progress: Double, revision: Int) -> ContactSample? {
        guard theme == .blueLock || theme == .haikyuu, size.width > 0, size.height > 0,
              size.width.isFinite, size.height.isFinite, progress.isFinite else { return nil }
        if theme == .haikyuu {
            guard let p=hinataSample(size:size,progress:progress) else{return nil}
            return .init(actorCenter:p.hand,actorPoint:p.hand,contactPoint:contactPoint(for:.haikyuu,size:size),direction:p.outgoingDirection,phase:hinataProfile.contact,compression:p.impact,depthZ:p.depthZ,perspectiveScale:p.perspectiveScale,incomingVector:p.incomingVector)
        }
        let t=CGFloat(min(1,max(0,progress))),v=min(5,max(1,revision)),scale=min(size.width/54,size.height/30)
        func fitted(_ p:CGPoint)->CGPoint {.init(x:(size.width-54*scale)/2+p.x*scale,y:(size.height-30*scale)/2+p.y*scale)}
        let direction=contactDirection(for:theme),center=ballPosition(time:t,revision:v),compression=ballCompression(t)
        let radius=ballRadius(v)*ballDepth(t,revision:v)*(1-compression*ballSquash(v))
        let edge=CGPoint(x:center.x+direction.dx*radius,y:center.y+direction.dy*radius)
        return .init(actorCenter:fitted(center),actorPoint:fitted(edge),contactPoint:contactPoint(size:size),direction:direction,phase:0.52,compression:compression,depthZ:0,perspectiveScale:ballDepth(t,revision:v),incomingVector:incomingVector(theme:theme,revision:v))
    }
    static func contactVector(for theme:MacBeatsAppTheme,revision:Int=5)->SIMD3<Double> {
        incomingVector(theme:theme,revision:min(5,max(1,revision)))
    }
    private static func incomingVector(theme:MacBeatsAppTheme,revision v:Int)->SIMD3<Double> {
        func sample(_ t:CGFloat)->SIMD3<Double> {
            let c=ballPosition(time:t,revision:v),d=contactDirection(for:theme),r=ballRadius(v)*ballDepth(t,revision:v)*(1-ballCompression(t)*ballSquash(v))
            return .init(Double((c.x+d.dx*r)/54),Double((c.y+d.dy*r)/30),0)
        }
        let vector=sample(0.52)-sample(0.49),length=sqrt(vector.x*vector.x+vector.y*vector.y+vector.z*vector.z)
        return length>0 ? vector/length:.init(0,0,-1)
    }
    static func reviewNames(for theme: MacBeatsAppTheme) -> [String] {
        if theme == .blueLock {
            return ["Direct button kick", "Loaded instep", "Driven contact", "Sculpted impact", "Heavy lateral drive"]
        }
        return ["Whip spike"]
    }
    static func draw(context: CGContext, theme: MacBeatsAppTheme, size: CGSize, progress: Double, revision: Int) {
        guard (theme == .blueLock || theme == .haikyuu), size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
              progress.isFinite, progress > 0, progress < 1 else { return }
        if theme == .haikyuu {BeatsHinataSpriteArtwork.draw(context:context,size:size,progress:progress);return}
        let t = CGFloat(progress), v = min(5, max(1, revision)), scale = min(size.width / 54, size.height / 30)
        context.saveGState(); defer { context.restoreGState() }
        context.translateBy(x: (size.width - 54 * scale) / 2, y: (size.height - 30 * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        context.setLineCap(.round); context.setLineJoin(.round)
        // Preserve the dispatcher’s global fade/protection alpha.
        football(context, time: t, revision: v)
    }

    private static func unit(_ x:CGFloat,_ y:CGFloat)->CGVector {let length=max(0.001,hypot(x,y));return .init(dx:x/length,dy:y/length)}
    private static func ease(_ t: CGFloat) -> CGFloat { let q = min(1, max(0, t)); return q*q*(3-2*q) }
    private static func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b-a)*t }
    private static func point(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { .init(x: mix(a.x,b.x,t), y: mix(a.y,b.y,t)) }
    private static func path(_ points: [CGPoint], close: Bool = false) -> CGMutablePath {
        let p = CGMutablePath(); guard let first = points.first else { return p }; p.move(to:first)
        for q in points.dropFirst() { p.addLine(to:q) }; if close { p.closeSubpath() }; return p
    }
    private static func stroke(_ c: CGContext, _ path: CGPath, _ color: CGColor, width: CGFloat = 0.7, alpha: CGFloat = 1) {
        c.saveGState(); c.setStrokeColor(color.copy(alpha: color.alpha*alpha)!); c.setLineWidth(width); c.addPath(path); c.strokePath(); c.restoreGState()
    }
    private static func fill(_ c: CGContext, _ path: CGPath, _ color: CGColor, alpha: CGFloat = 1) {
        c.saveGState(); c.setFillColor(color.copy(alpha: color.alpha*alpha)!); c.addPath(path); c.fillPath(); c.restoreGState()
    }
    private static func circle(_ center: CGPoint, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn:.init(x:center.x-r,y:center.y-r,width:r*2,height:r*2),transform:nil)
    }
    private static func flash(_ c: CGContext, at center: CGPoint, phase: CGFloat, color: CGColor, revision: Int) {
        let k = max(0, phase), alpha = max(0, 1-k*6)
        guard phase >= 0, alpha > 0 else { return }
        let radius = 1.8 + k*12
        for i in 0..<(revision >= 4 ? 6 : 4) {
            let a = CGFloat(i) * CGFloat.pi * 2 / CGFloat(revision >= 4 ? 6 : 4)
            let p = path([.init(x:center.x+cos(a)*radius,y:center.y+sin(a)*radius),
                          .init(x:center.x+cos(a)*(radius+1.7),y:center.y+sin(a)*(radius+1.7))])
            stroke(c,p,color,width:0.65,alpha:alpha*0.85)
        }
    }

    // MARK: Football — the original button chrome is the impact surface.
    private static func ballRadius(_ revision:Int)->CGFloat {revision>=3 ? 3.7:3.3}
    private static func ballSquash(_ revision:Int)->CGFloat {revision>=5 ? 0.38:revision>=4 ? 0.26:revision>=2 ? 0.20:0.13}
    private static func ballDepth(_ t:CGFloat,revision v:Int)->CGFloat {
        if t<=0.52 {return mix(v>=4 ? 0.78:0.90,1,ease(t/0.52))}
        return 1-0.13*ease((t-0.52)/0.48)
    }
    private static func ballCompression(_ t:CGFloat)->CGFloat {exp(-pow((t-0.52)/0.038,2))}
    private static func ballPosition(time t:CGFloat,revision v:Int)->CGPoint {
        let d=contactDirection(for:.blueLock),r=ballRadius(v)*(1-ballSquash(v))
        let hit=CGPoint(x:46-d.dx*r,y:14-d.dy*r)
        if t<0.20 {return .init(x:17,y:23-(v>=4 ? sin(t/0.20*CGFloat.pi)*1.1:0))}
        if t<=0.52 {
            let q=(t-0.20)/0.32,z=1-q
            let p0=CGPoint(x:17,y:23),p1=CGPoint(x:v==2 ? 24:23,y:v==2 ? 15:22),p2=CGPoint(x:hit.x-d.dx*9,y:hit.y-d.dy*9)
            return .init(x:z*z*z*p0.x+3*z*z*q*p1.x+3*z*q*q*p2.x+q*q*q*hit.x,y:z*z*z*p0.y+3*z*z*q*p1.y+3*z*q*q*p2.y+q*q*q*hit.y)
        }
        let q=(t-0.52)/0.48,separation=(1-exp(-q*4))*(v>=5 ? 12.0:v>=4 ? 8.5:6.5)
        let bounce=sin(q*CGFloat.pi*(v>=5 ? 3:2))*exp(-q*(v>=5 ? 4:3))*(v>=5 ? 2.8:v>=3 ? 1.6:0.7),tangent=sin(q*CGFloat.pi)*2.1+q*2
        return .init(x:hit.x-d.dx*(separation+bounce)-d.dy*tangent,y:hit.y-d.dy*(separation+bounce)+d.dx*tangent)
    }
    private static func football(_ c:CGContext,time t:CGFloat,revision v:Int) {
        let load=ease(t/0.13),release=ease((t-0.13)/0.13),angle:CGFloat=v==1 ? -0.13+release*0.25:-0.72*load+release*0.97
        let bootOpacity:CGFloat=v>=5 ? 1-ease((t-0.22)/0.23):1
        c.saveGState();c.translateBy(x:4,y:23.5);c.rotate(by:angle)
        let boot=path([.init(x:-1,y:-2.2),.init(x:2,y:-2.5),.init(x:4,y:-0.7),.init(x:8.4,y:-0.2),.init(x:9.3,y:1.3),.init(x:-1,y:1.3)],close:true)
        fill(c,boot,jersey,alpha:bootOpacity);stroke(c,boot,v>=3 ? lime:cyan,width:0.65,alpha:bootOpacity)
        stroke(c,path([.init(x:0,y:1.7),.init(x:8.8,y:1.7)]),paper,width:0.5,alpha:0.8*bootOpacity)
        if v>=2 {
            stroke(c,path([.init(x:0,y:-1.4),.init(x:2.1,y:-1.7),.init(x:4.3,y:0.2)]),cyan,width:0.4,alpha:0.65*bootOpacity)
            for x:CGFloat in [1,4,7] {stroke(c,path([.init(x:x,y:1.7),.init(x:x,y:2.8)]),lime,width:0.65,alpha:bootOpacity)}
        }
        if v>=4 {for x:CGFloat in [2.4,3.6] {stroke(c,path([.init(x:x,y:-1.1),.init(x:x-0.8,y:-0.3)]),paper,width:0.35,alpha:0.7*bootOpacity)}}
        c.restoreGState()
        let b=ballPosition(time:t,revision:v),compression=ballCompression(t),radius=ballRadius(v)*ballDepth(t,revision:v),d=contactDirection(for:.blueLock)
        if v>=2 && t>0.23 && t<0.52 {
            for i in 1...(v>=5 ? 3:2) {
                let old=ballPosition(time:max(0.20,t-CGFloat(i)*0.027),revision:v)
                stroke(c,path([.init(x:old.x-d.dx*2,y:old.y-d.dy*2),.init(x:old.x-d.dx*3.9,y:old.y-d.dy*3.9)]),i==1 ? lime:cyan,width:i==1 ? 0.7:0.45,alpha:0.38/CGFloat(i))
            }
        }
        if v>=5 {
            // A soft contact patch is anchored to original chrome, not a floor
            // or a separately drawn button/pad. It vanishes with material release.
            c.saveGState();c.translateBy(x:46,y:14);c.rotate(by:atan2(d.dy,d.dx))
            fill(c,CGPath(ellipseIn:.init(x:-0.35,y:-2.5,width:1.2,height:5),transform:nil),jersey,alpha:compression*0.17)
            fill(c,CGPath(ellipseIn:.init(x:-0.15,y:-1.8,width:0.65,height:3.6),transform:nil),jersey,alpha:compression*0.20)
            c.restoreGState()
        }
        c.saveGState();c.translateBy(x:b.x,y:b.y);c.rotate(by:atan2(d.dy,d.dx))
        c.scaleBy(x:1-compression*ballSquash(v),y:(1+compression*(v>=5 ? 0.28:v>=4 ? 0.17:0.08))*(0.92+0.08*ballDepth(t,revision:v)))
        let sphere=circle(.zero,radius)
        if v>=4 {
            c.saveGState();c.addPath(sphere);c.clip()
            let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[CGColor(red:1,green:1,blue:0.96,alpha:1),CGColor(red:0.70,green:0.85,blue:0.93,alpha:1),CGColor(red:0.20,green:0.39,blue:0.54,alpha:1)] as CFArray,locations:[0,0.58,1])!
            c.drawRadialGradient(gradient,startCenter:.init(x:-radius*0.3,y:-radius*0.4),startRadius:0,endCenter:.init(x:radius*0.2,y:radius*0.2),endRadius:radius*1.2,options:[.drawsAfterEndLocation]);c.restoreGState()
        } else {fill(c,sphere,paper,alpha:v>=2 ? 0.7:0.18)}
        stroke(c,sphere,paper,width:0.65)
        if v>=5 {
            let light=CGMutablePath();light.addArc(center:.zero,radius:radius*0.90,startAngle:3.45,endAngle:4.95,clockwise:false)
            stroke(c,light,paper,width:0.48,alpha:0.90)
            let shade=CGMutablePath();shade.addArc(center:.zero,radius:radius*0.90,startAngle:0.20,endAngle:1.35,clockwise:false)
            stroke(c,shade,jersey,width:0.50,alpha:0.37)
        }
        c.rotate(by:t*(v>=5 ? 29:v==2 ? -12:v>=4 ? 16:7))
        var pent:[CGPoint]=[]
        for i in 0..<5 {let a=CGFloat(i)*CGFloat.pi*2/5-CGFloat.pi/2;pent.append(.init(x:cos(a)*radius*0.39,y:sin(a)*radius*0.39))}
        if v>=5 {fill(c,path(pent,close:true),jersey,alpha:0.16)}
        stroke(c,path(pent,close:true),v>=4 ? jersey:cyan,width:0.47,alpha:0.82)
        for i in 0..<5 {let a=CGFloat(i)*CGFloat.pi*2/5-CGFloat.pi/2;stroke(c,path([pent[i],.init(x:cos(a)*radius,y:sin(a)*radius)]),v>=4 ? jersey:cyan,width:0.43,alpha:0.78)}
        if v>=5 {let arc=CGMutablePath();arc.addArc(center:.zero,radius:radius*0.81,startAngle:3.6,endAngle:4.5,clockwise:false);stroke(c,arc,paper,width:0.4,alpha:0.8)}
        c.restoreGState()
        // Contact glints are local material light, never a fake goal or pad.
        if v<5 {flash(c,at:.init(x:46,y:14),phase:t-0.52,color:lime,revision:v)}
        else if t>=0.52 {
            let after=t-0.52,alpha=max(0,1-after/0.15)
            c.saveGState();c.translateBy(x:46,y:14);c.rotate(by:atan2(d.dy,d.dx))
            let glint=CGMutablePath();glint.addArc(center:.zero,radius:1.6+after*4.8,startAngle:-0.95,endAngle:0.95,clockwise:false)
            stroke(c,glint,paper,width:0.65,alpha:alpha*0.80)
            let echo=CGMutablePath();echo.addArc(center:.zero,radius:2.3+after*5,startAngle:-0.55,endAngle:0.55,clockwise:false)
            stroke(c,echo,lime,width:0.42,alpha:alpha*0.46);c.restoreGState()
            let chipPhase=min(1,after/0.23),chipAlpha=max(0,1-chipPhase)*0.60
            for (i,velocity) in [CGVector(dx:-8,dy:-7),CGVector(dx:3,dy:-10),CGVector(dx:6,dy:3)].enumerated() {
                let x=46+velocity.dx*chipPhase,y=14+velocity.dy*chipPhase+3*chipPhase*chipPhase
                c.saveGState();c.translateBy(x:x,y:y);c.rotate(by:chipPhase*(i==1 ? -2.5:2))
                fill(c,path([.init(x:-0.65,y:-0.3),.init(x:0.55,y:-0.4),.init(x:0.35,y:0.4),.init(x:-0.4,y:0.3)],close:true),i==1 ? cyan:lime,alpha:chipAlpha);c.restoreGState()
            }
        }
    }

}
