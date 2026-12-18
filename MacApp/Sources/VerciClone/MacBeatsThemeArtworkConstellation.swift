import AppKit
import SwiftUI

/// A quiet astronomical atlas extending through the window, inspired by 1.21.
/// Major stars, moon and brass chart are one chart, not separate desktop ornaments.
enum BeatsConstellationArtwork {
    private typealias V=BeatsArtworkVector
    private static let gold=V.rgb(0xEDD36A), pale=V.rgb(0xFFF2AF), white=V.rgb(0xD9E8EF)
    private static let blue=V.rgb(0x5E7FAD), navy=V.rgb(0x253D68)
    static func motionAnchor(size:CGSize)->CGPoint {.init(x:size.width*0.76,y:size.height*0.90)}
    static func motionScale(size:CGSize)->CGFloat {min(size.width,size.height)*0.25}
    /// Orbit coordinates are shared with the native animation layer.
    static func orbitPoint(_ angle:CGFloat)->CGPoint {.init(x:cos(angle)*1.18,y:sin(angle)*0.31)}
    static func motifBounds(size:CGSize,direction:BeatsThemeArtDirection)->[CGRect] {
        let u=min(size.width,size.height),w=size.width,h=size.height
        func bound(_ rect:CGRect,_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ angle:CGFloat)->CGRect {
            let q=rect.applying(.init(rotationAngle:angle * .pi/180))
            return .init(x:w*x+q.minX*r,y:h*y+q.minY*r,width:q.width*r,height:q.height*r)
        }
        var result=[bound(.init(x:-1.11,y:-0.93,width:2.18,height:1.85),0.80,0.30,u*0.31,-14),
                    bound(.init(x:-0.97,y:-1.02,width:1.94,height:2.04),0.13,0.66,u*0.15,12),
                    bound(.init(x:-1.19,y:-1.07,width:2.38,height:2.14),0.76,0.90,u*0.25,0)]
        if direction.revision>=3 {
            result.append(.init(x:-w*0.03,y:h*0.17,width:w*1.07,height:h))
            result.append(bound(.init(x:-0.88,y:-0.88,width:1.76,height:1.76),0.31,0.15,u*0.075,-12))
        }
        if direction.revision>=4 {result.append(bound(.init(x:-1.01,y:-0.47,width:2.02,height:0.94),0.30,0.96,u*0.13,0))}
        return result
    }
    static func drawShowcase(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {draw(context:&context,size:size,direction:direction)}
    static func draw(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {
        guard size.width>0,size.height>0 else{return}
        let revision=direction.revision,w=size.width,h=size.height,u=min(w,h)
        if revision>=4 {
            // A bounded nebula tint supplies depth while preserving true black.
            let glow=V.ellipse(w*0.43,h*0.07,u*0.85,u*0.75)
            context.fill(glow,with:.radialGradient(.init(colors:[navy.opacity(0.14),navy.opacity(0)]),center:.init(x:w*0.80,y:h*0.35),startRadius:0,endRadius:u*0.48))
        }
        var atlas=V.place(context,size:size,center:.init(x:0.80,y:0.30),radius:u*0.31,rotation:-14)
        constellation(&atlas,revision:revision)
        var moon=V.place(context,size:size,center:.init(x:0.13,y:0.66),radius:u*0.15,rotation:12)
        crescent(&moon,revision:revision)
        var chart=V.place(context,size:size,center:.init(x:0.76,y:0.90),radius:u*0.25,rotation:0)
        astrolabe(&chart,revision:revision)
        // The first revision already includes a complete restrained star field.
        let count=revision>=4 ? 110:58
        for i in 0..<count {
            let x=CGFloat((i*179+37)%997)/997*w,y=CGFloat((i*263+91)%991)/991*h
            let r:CGFloat=i%11==0 ? 1.05:0.5
            V.fill(V.circle(x,y,r),&context,i%4==0 ? gold:white,opacity:i%11==0 ? 0.52:0.21)
        }
        if revision>=3 {
            // A large ecliptic links the moon, star map and lower chart.
            var ecliptic=Path();ecliptic.move(to:.init(x:-w*0.03,y:h*0.89))
            ecliptic.addCurve(to:.init(x:w*1.04,y:h*0.34),control1:.init(x:w*0.39,y:h*1.17),control2:.init(x:w*0.62,y:h*0.17))
            V.stroke(ecliptic,&context,gold,width:0.9,opacity:0.20)
            var secondary=Path();secondary.move(to:.init(x:w*0.08,y:h*0.44))
            secondary.addCurve(to:.init(x:w*0.96,y:h*0.96),control1:.init(x:w*0.48,y:h*0.33),control2:.init(x:w*0.86,y:h*0.62))
            V.stroke(secondary,&context,blue,width:0.6,opacity:0.14,dash:[3,8])
            var compass=V.place(context,size:size,center:.init(x:0.31,y:0.15),radius:u*0.075,rotation:-12)
            V.stroke(V.circle(0,0,0.86),&compass,gold,width:0.012,opacity:0.29)
            for i in 0..<24 {let a=CGFloat(i) * .pi/12;V.stroke(V.line([.init(x:cos(a)*0.76,y:sin(a)*0.76),.init(x:cos(a)*0.86,y:sin(a)*0.86)]),&compass,gold,width:0.009,opacity:0.3)}
            V.stroke(V.polygon([.init(x:0,y:-0.6),.init(x:0.14,y:0.1),.init(x:0,y:0.6),.init(x:-0.14,y:-0.1)]),&compass,white,width:0.012,opacity:0.34)
        }
        if revision>=4 {
            var coordinates=V.place(context,size:size,center:.init(x:0.30,y:0.96),radius:u*0.13,rotation:0)
            V.stroke(V.rect(-1,-0.46,2,0.92),&coordinates,white,width:0.009,opacity:0.24)
            for i in 0..<15 {let x=CGFloat(i)*0.13-0.91;V.stroke(V.line([.init(x:x,y:-0.46),.init(x:x,y:i%3==0 ? -0.21:-0.33)]),&coordinates,gold,width:0.007,opacity:0.32)}
            V.stroke(V.line([.init(x:-0.8,y:0.20),.init(x:0.47,y:0.20)]),&coordinates,white,width:0.009,opacity:0.26)
            star(&coordinates,point:.init(x:0.73,y:0.19),radius:0.09,color:gold,opacity:0.5)
        }
        if revision>=5 {
            // A few bright landmarks carry the eye; most chart ink stays deliberately quiet.
            for (x,y,r):(CGFloat,CGFloat,CGFloat) in [(0.95,0.55,4.5),(0.46,0.89,2.5),(0.16,0.28,2),(0.62,0.12,2.3)] {
                var point=context;point.translateBy(x:w*x,y:h*y)
                star(&point,point:.zero,radius:r,color:white,opacity:0.6)
                V.stroke(V.circle(0,0,r*2.2),&point,gold,width:0.55,opacity:0.15)
            }
        }
    }
    private static func constellation(_ c:inout GraphicsContext,revision:Int) {
        let points:[CGPoint]=[.init(x:-1.02,y:0.30),.init(x:-0.59,y:-0.35),.init(x:-0.13,y:-0.12),.init(x:0.18,y:-0.85),.init(x:0.51,y:0.15),.init(x:0.97,y:0.43),.init(x:0.18,y:0.81)]
        V.stroke(V.line(points),&c,gold,width:0.012,opacity:0.39)
        V.stroke(V.line([points[6],points[2]]),&c,white,width:0.006,opacity:0.26)
        for (i,point) in points.enumerated() {
            let r:CGFloat=i%2==0 ? 0.038:0.022
            star(&c,point:point,radius:r*1.8,color:i%2==0 ? gold:white,opacity:0.65)
            if revision>=2 {
                V.stroke(V.circle(point.x,point.y,r*2.5),&c,gold,width:0.0035,opacity:0.26)
                V.fill(V.circle(point.x,point.y,r*0.45),&c,white,opacity:0.8)
                let label=V.line([.init(x:point.x+r*3,y:point.y-r*1.8),.init(x:point.x+r*5.5,y:point.y-r*1.8)])
                V.stroke(label,&c,white,width:0.004,opacity:0.27)
            }
            if revision>=5 && i%2==0 {V.stroke(V.circle(point.x,point.y,r*4),&c,blue,width:0.0025,opacity:0.22)}
        }
        if revision>=2 {
            let satellites:[CGPoint]=[.init(x:-0.82,y:-0.60),.init(x:0.80,y:-0.44),.init(x:-0.38,y:0.87),.init(x:0.74,y:0.88)]
            for point in satellites {star(&c,point:point,radius:0.024,color:white,opacity:0.37)}
        }
        if revision>=4 {
            var contours=Path();contours.move(to:.init(x:-0.85,y:0.65))
            contours.addCurve(to:.init(x:0.78,y:-0.77),control1:.init(x:-0.70,y:-0.75),control2:.init(x:0.25,y:0.72))
            V.stroke(contours,&c,blue,width:0.004,opacity:0.22,dash:[0.015,0.035])
        }
    }
    private static func crescent(_ c:inout GraphicsContext,revision:Int) {
        var p=Path();p.move(to:.init(x:0.49,y:-0.88))
        p.addCurve(to:.init(x:0.49,y:0.88),control1:.init(x:-1.28,y:-1.04),control2:.init(x:-1.28,y:1.04))
        p.addCurve(to:.init(x:0.49,y:-0.88),control1:.init(x:-0.22,y:0.51),control2:.init(x:-0.22,y:-0.51));p.closeSubpath()
        if revision>=4 {c.fill(p,with:.linearGradient(.init(colors:[white.opacity(0.14),blue.opacity(0.05),white.opacity(0.08)]),startPoint:.init(x:-1,y:-0.7),endPoint:.init(x:0.6,y:1)))}
        V.stroke(p,&c,white,width:0.013,opacity:0.40)
        if revision>=2 {
            var surface=c;surface.clip(to:p)
            for (x,y,r):(CGFloat,CGFloat,CGFloat) in [(-0.41,-0.38,0.14),(-0.67,0.03,0.10),(-0.35,0.46,0.18),(-0.71,-0.16,0.05),(-0.39,-0.02,0.07)] {
                V.stroke(V.circle(x,y,r),&surface,white,width:0.005,opacity:0.21)
                if revision>=4 {V.stroke(V.circle(x+0.02,y+0.02,r*0.74),&surface,blue,width:0.004,opacity:0.23)}
            }
        }
        star(&c,point:.init(x:0.83,y:-0.35),radius:0.08,color:gold,opacity:0.53)
        if revision>=5 {V.stroke(V.ellipse(-0.96,-1.0,1.91,2.0),&c,blue,width:0.003,opacity:0.18,dash:[0.02,0.035])}
    }
    private static func astrolabe(_ c:inout GraphicsContext,revision:Int) {
        for r:CGFloat in [0.76,0.89,1] {V.stroke(V.circle(0,0,r),&c,r==1 ? gold:white,width:r==1 ? 0.010:0.005,opacity:r==1 ? 0.36:0.23)}
        V.stroke(V.ellipse(-1.18,-0.31,2.36,0.62),&c,gold,width:0.008,opacity:0.31)
        for i in 0..<24 {
            let a=CGFloat(i) * .pi/12,start:CGFloat=i%3==0 ? 0.88:0.94
            V.stroke(V.line([.init(x:cos(a)*start,y:sin(a)*start),.init(x:cos(a),y:sin(a))]),&c,gold,width:0.007,opacity:0.32)
        }
        V.stroke(V.polygon([.init(x:0,y:-0.65),.init(x:0.12,y:0.10),.init(x:0,y:0.65),.init(x:-0.12,y:-0.10)]),&c,white,width:0.008,opacity:0.35)
        if revision>=2 {
            for i in 0..<72 {let a=CGFloat(i) * .pi/36;V.stroke(V.line([.init(x:cos(a)*1.045,y:sin(a)*1.045),.init(x:cos(a)*1.065,y:sin(a)*1.065)]),&c,white,width:0.003,opacity:0.24)}
            V.stroke(V.line([.init(x:-0.70,y:0),.init(x:0.70,y:0)]),&c,blue,width:0.004,opacity:0.31)
            V.stroke(V.line([.init(x:0,y:-0.70),.init(x:0,y:0.70)]),&c,blue,width:0.004,opacity:0.31)
        }
        if revision>=4 {
            V.fill(V.circle(0,0,0.041),&c,gold,opacity:0.52)
            for a:CGFloat in [0.3,2.1,4.1] {
                let x=cos(a)*0.87,y=sin(a)*0.87
                V.stroke(V.circle(x,y,0.036),&c,white,width:0.004,opacity:0.40)
                V.fill(V.circle(x,y,0.012),&c,gold,opacity:0.56)
            }
        }
    }
    private static func star(_ c:inout GraphicsContext,point:CGPoint,radius:CGFloat,color:Color,opacity:Double) {
        let r=radius
        V.stroke(V.line([.init(x:point.x-r,y:point.y),.init(x:point.x+r,y:point.y)]),&c,color,width:r*0.15,opacity:opacity)
        V.stroke(V.line([.init(x:point.x,y:point.y-r),.init(x:point.x,y:point.y+r)]),&c,color,width:r*0.15,opacity:opacity)
        V.fill(V.circle(point.x,point.y,r*0.20),&c,color,opacity:opacity)
    }


    /// Four channels share the authored atlas, moon and ecliptic geometry.
    /// The caller owns lifecycle and cadence; rendering never creates a clock.
    static let motionElements = ["astrolabe-orbit", "star-twinkle", "lunar-light", "ecliptic-comet"]
    static let motionRevisionNames = [
        "Registered orbit and quiet sky",
        "Longer orbital trails and lunar depth",
        "Connected atlas landmarks and paired light",
        "Engraved lunar sweep and comet wake",
        "Balanced observatory cadence and luminous hierarchy"
    ]
    static func drawMotion(context c: CGContext, size: CGSize, time: Double,
                           revision: Int = 5, element: String? = nil) {
        guard size.width > 0, size.height > 0, time.isFinite else { return }
        let rev = min(5, max(1, revision)), t = CGFloat(max(0, time))
        let w = size.width, h = size.height, u = min(w, h)
        let stage = CGFloat(rev - 1) / 4
        func color(_ hex: UInt32, _ alpha: CGFloat) -> CGColor {
            CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                    green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: min(1, max(0, alpha)))
        }
        func stroke(_ path: CGPath, _ ink: UInt32, _ alpha: CGFloat, _ width: CGFloat) {
            c.addPath(path); c.setStrokeColor(color(ink, alpha)); c.setLineWidth(width); c.strokePath()
        }
        func circle(_ p: CGPoint, _ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: .init(x: p.x-radius, y: p.y-radius, width: radius*2, height: radius*2), transform: nil)
        }
        func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
            let p = CGMutablePath(); p.move(to: a); p.addLine(to: b); return p
        }
        func fill(_ path: CGPath, _ ink: UInt32, _ alpha: CGFloat) {
            c.addPath(path); c.setFillColor(color(ink, alpha)); c.fillPath()
        }
        func layer(_ body: () -> Void) { c.saveGState(); body(); c.restoreGState() }
        c.saveGState(); defer { c.restoreGState() }
        c.setLineCap(.round); c.setLineJoin(.round)

        if element == nil || element == "astrolabe-orbit" {
            let anchor = motionAnchor(size: size), radius = motionScale(size: size)
            let speed: CGFloat = [0.17, 0.155, 0.145, 0.136, 0.13][rev-1]
            let angle = t*speed + 0.24
            func point(_ a: CGFloat) -> CGPoint {
                let q = orbitPoint(a)
                return .init(x: anchor.x+q.x*radius, y: anchor.y+q.y*radius)
            }
            let count = 10 + rev*4, span: CGFloat = 0.11 + stage*0.18
            for i in 0..<count {
                let a = angle-span+CGFloat(i)/CGFloat(count)*span
                stroke(line(point(a), point(a+span/CGFloat(count))), 0xEDD36A,
                       (0.04+0.29*CGFloat(i)/CGFloat(count))*(0.75+stage*0.25), 0.7+stage*0.3)
            }
            let head = point(angle)
            if rev >= 3 {
                stroke(circle(head, 4.3+stage*1.5), 0xEDD36A, 0.12+0.04*sin(t*0.7), 0.65)
            }
            fill(circle(head, 1.6+stage*0.65), 0xFFF2AF, 0.72+0.14*stage)
            fill(circle(head, 0.7), 0xD9E8EF, 0.86)
        }

        if element == nil || element == "star-twinkle" {
            // These are the exact deterministic field indices used by draw().
            let indices = [0,11,22,33,44,55,66,77,88,99]
            let count = [4,6,8,10,10][rev-1]
            func twinkle(_ point: CGPoint, _ seed: CGFloat, _ radius: CGFloat) {
                let pulse = pow((sin(t*(0.62+stage*0.10)+seed)+1)/2, 2)
                let alpha = 0.10+pulse*(0.29+stage*0.12), r = radius*(0.70+pulse*0.40)
                stroke(line(.init(x: point.x-r, y: point.y), .init(x: point.x+r, y: point.y)),
                       0xD9E8EF, alpha, 0.65)
                stroke(line(.init(x: point.x, y: point.y-r), .init(x: point.x, y: point.y+r)),
                       0xFFF2AF, alpha*0.9, 0.65)
                fill(circle(point, 0.65+pulse*0.35), 0xFFF2AF, alpha+0.16)
                if rev >= 4 { stroke(circle(point, r*1.6), 0x5E7FAD, pulse*0.10, 0.45) }
            }
            for i in indices.prefix(count) {
                let q = CGPoint(x: CGFloat((i*179+37)%997)/997*w,
                                y: CGFloat((i*263+91)%991)/991*h)
                twinkle(q, CGFloat(i)*0.37, 2.0+stage*0.8)
            }
            if rev >= 3 {
                // Bright landmarks are transformed exactly like the upper atlas.
                let points: [CGPoint] = [.init(x:-1.02,y:0.30), .init(x:-0.13,y:-0.12),
                                         .init(x:0.51,y:0.15), .init(x:0.18,y:0.81)]
                let a: CGFloat = -14 * .pi/180, r = u*0.31
                for (i, p) in points.enumerated() {
                    let q = CGPoint(x: w*0.80+(p.x*cos(a)-p.y*sin(a))*r,
                                    y: h*0.30+(p.x*sin(a)+p.y*cos(a))*r)
                    twinkle(q, CGFloat(i)*1.3+0.8, 2.4+stage*1.2)
                }
            }
        }

        if element == nil || element == "lunar-light" {
            layer {
                c.translateBy(x: w*0.13, y: h*0.66)
                c.rotate(by: 12 * .pi/180); c.scaleBy(x: u*0.15, y: u*0.15)
                let moon = CGMutablePath(); moon.move(to: .init(x:0.49,y:-0.88))
                moon.addCurve(to:.init(x:0.49,y:0.88),control1:.init(x:-1.28,y:-1.04),control2:.init(x:-1.28,y:1.04))
                moon.addCurve(to:.init(x:0.49,y:-0.88),control1:.init(x:-0.22,y:0.51),control2:.init(x:-0.22,y:-0.51))
                moon.closeSubpath()
                layer {
                    c.addPath(moon); c.clip()
                    let phase = t*(0.33-stage*0.09)
                    let center = CGPoint(x:-0.48+sin(phase)*0.45, y:-0.31+cos(phase*0.71)*0.40)
                    if let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                        colors: [color(0xFFF2AF,0.12+stage*0.08),color(0xD9E8EF,0)] as CFArray,
                        locations: [0,1]) {
                        c.drawRadialGradient(glow,startCenter:center,startRadius:0,endCenter:center,
                                             endRadius:0.45+stage*0.18,options:[])
                    }
                }
                if rev >= 2 {
                    // The sweep follows the ellipse already engraved around the moon.
                    let sweep = t*(0.18-stage*0.04)-1.3, span: CGFloat = 0.22+stage*0.30
                    let path = CGMutablePath()
                    for i in 0...20 {
                        let a = sweep+CGFloat(i)/20*span
                        let q = CGPoint(x:-0.005+cos(a)*0.955,y:sin(a))
                        if i == 0 { path.move(to:q) } else { path.addLine(to:q) }
                    }
                    stroke(path,0x5E7FAD,0.13+stage*0.15,0.0045)
                    if rev >= 4 {
                        let a = sweep+span
                        fill(circle(.init(x:-0.005+cos(a)*0.955,y:sin(a)),0.012),0xFFF2AF,0.46)
                    }
                }
            }
        }

        if element == nil || element == "ecliptic-comet" {
            // Exactly the shared ecliptic's cubic; both ends lie off canvas so
            // the repeating passage never teleports through a reading region.
            func point(_ p: CGFloat) -> CGPoint {
                let a = 1-p
                return .init(x: a*a*a*(-w*0.03)+3*a*a*p*(w*0.39)+3*a*p*p*(w*0.62)+p*p*p*(w*1.04),
                             y: a*a*a*(h*0.89)+3*a*a*p*(h*1.17)+3*a*p*p*(h*0.17)+p*p*p*(h*0.34))
            }
            let speed: CGFloat = [0.073,0.064,0.057,0.052,0.048][rev-1]
            let progress = (t*speed+0.24).truncatingRemainder(dividingBy:1)
            let visibility = pow(max(0,sin(progress * .pi)),0.6)
            let tail: CGFloat = 0.018+stage*0.035, count = 8+rev*3
            for i in 0..<count {
                let p = max(0,progress-tail+CGFloat(i)/CGFloat(count)*tail)
                let q = min(progress,p+tail/CGFloat(count))
                stroke(line(point(p),point(q)),i%3 == 0 ? 0xD9E8EF:0xEDD36A,
                       visibility*(0.02+CGFloat(i)/CGFloat(count)*(0.30+stage*0.18)),0.65+stage*0.5)
            }
            let head = point(progress)
            fill(circle(head,1.2+stage*0.55),0xFFF2AF,visibility*0.82)
            if rev >= 3 { stroke(circle(head,3.3),0xD9E8EF,visibility*0.15,0.55) }
        }
    }
}
