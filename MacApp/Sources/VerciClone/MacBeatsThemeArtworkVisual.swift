import AppKit
import SwiftUI

/// An editorial listening room built on 1.21's expansive line-art composition.
/// Five cumulative revisions add structure, identity, environment, print and focus.
enum BeatsVisualArtwork {
    private typealias V = BeatsArtworkVector
    private static let cobalt = V.rgb(0x1546B8), deep = V.rgb(0x092B7A)
    private static let blue = V.rgb(0x3678DE), paper = V.rgb(0xEBC254), pale = V.rgb(0xF8DB80)
    static func motionAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.84,y:size.height*0.31) }
    static func motionScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.275 }
    /// Shared static/motion geometry keeps the reel turns and equalizer rooted
    /// in the printed room, rather than floating decorative particles.
    static func tapeAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.10,y:size.height*0.66) }
    static func tapeScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.15 }
    static func signalBaseline(size: CGSize) -> CGPoint { .init(x:size.width*0.22,y:size.height*0.965) }
    static func motifBounds(size:CGSize,direction:BeatsThemeArtDirection)->[CGRect] {
        let u=min(size.width,size.height),w=size.width,h=size.height
        func bound(_ rect:CGRect,_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ angle:CGFloat)->CGRect {
            let q=rect.applying(.init(rotationAngle:angle * .pi/180))
            return .init(x:w*x+q.minX*r,y:h*y+q.minY*r,width:q.width*r,height:q.height*r)
        }
        var result=[bound(.init(x:-1.14,y:-1.05,width:2.34,height:2.20),0.84,0.31,u*0.275,-16),
                    bound(.init(x:-1.01,y:-0.65,width:2.02,height:1.30),0.10,0.66,u*0.15,-13),
                    bound(.init(x:-1.10,y:-1.02,width:1.73,height:1.99),0.78,0.98,u*0.29,0)]
        if direction.revision>=3 {
            result.append(.init(x:-w*0.10,y:h*0.22,width:w*1.16,height:h*0.98))
        }
        if direction.revision>=5 {
            result.append(bound(.init(x:-0.96,y:-0.96,width:1.92,height:1.92),0.31,0.15,u*0.074,18))
            result.append(bound(.init(x:-0.76,y:-0.53,width:1.35,height:1.06),0.55,0.11,u*0.057,-12))
        }
        return result
    }
    static func drawShowcase(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) { draw(context:&context,size:size,direction:direction) }
    static func draw(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {
        guard size.width>0,size.height>0 else{return}
        let revision=direction.revision,u=min(size.width,size.height),w=size.width,h=size.height
        // The record, sleeve, tape and signal share one cobalt ink vocabulary.
        // Broad offset-print shapes provide pop; the small grain stays secondary.
        if revision>=3 {
            var sleeve=V.place(context,size:size,center:.init(x:0.84,y:0.31),radius:u*0.275,rotation:-16)
            let cover=V.rect(-1.10,-1.04,2.18,2.18,corner:0.015)
            V.fill(cover,&sleeve,deep,opacity:0.095)
            V.stroke(cover,&sleeve,deep,width:0.016,opacity:0.35)
            V.stroke(V.line([.init(x:-1.13,y:-0.92),.init(x:-1.13,y:1.13),.init(x:0.94,y:1.13)]),&sleeve,pale,width:0.016,opacity:0.5)
        }
        // A cropped record gives the window a single clear visual center of gravity.
        var hero=V.place(context,size:size,center:.init(x:0.84,y:0.31),radius:u*0.275,rotation:-16)
        vinyl(&hero,revision:revision)
        var tape=V.place(context,size:size,center:.init(x:0.10,y:0.66),radius:u*0.15,rotation:-13)
        cassette(&tape,revision:revision)
        do {
            var cabinet=V.place(context,size:size,center:.init(x:0.78,y:0.98),radius:u*0.29,rotation:0)
            speakers(&cabinet,revision:revision)
        }
        if revision>=3 {
            // Cable, signal ribbons and cabinet feet join the drawings into one room.
            for i in 0..<3 {
                let k=CGFloat(i)*0.023
                var ribbon=Path();ribbon.move(to:.init(x:-w*0.1,y:h*(0.75+k)))
                ribbon.addCurve(to:.init(x:w*1.06,y:h*(0.52+k)),control1:.init(x:w*0.35,y:h*(0.22+k)),control2:.init(x:w*0.57,y:h*(1.17+k)))
                V.stroke(ribbon,&context,i==1 ? blue:cobalt,width:i==1 ? 3.5:1.2,opacity:i==1 ? 0.42:0.23)
            }
            var cable=Path();cable.move(to:.init(x:w*0.14,y:h*0.78))
            cable.addCurve(to:.init(x:w*0.65,y:h*0.95),control1:.init(x:w*0.05,y:h*1.12),control2:.init(x:w*0.61,y:h*0.72))
            V.stroke(cable,&context,deep,width:1.3,opacity:0.24)
            let bars:[CGFloat]=[0.32,0.47,0.69,0.56,0.87,0.73,1,0.62,0.82,0.48,0.66,0.35]
            for (i,value) in bars.enumerated() {
                let x=w*0.22+CGFloat(i)*u*0.018,bar=u*0.092*value
                V.stroke(V.line([.init(x:x,y:h*0.965),.init(x:x,y:h*0.965-bar)]),&context,cobalt,width:4.1,opacity:0.52)
            }
        }
        if revision>=4 {
            // Offset-print registration and fine grain, rather than toy-like faces.
            var ghost=hero;ghost.translateBy(x:0.023,y:0.014)
            V.stroke(V.circle(0,0,1),&ghost,blue,width:0.013,opacity:0.33)
            for i in 0..<96 {
                let x=CGFloat((i*179+37)%997)/997*w,y=CGFloat((i*263+91)%991)/991*h
                V.fill(V.circle(x,y,i%5==0 ? 0.9:0.55),&context,cobalt,opacity:0.16)
            }
            for i in 0..<19 {
                let x=w*0.79+CGFloat(i)*u*0.009
                V.stroke(V.line([.init(x:x,y:h*0.79),.init(x:x-u*0.035,y:h*0.86)]),&context,cobalt,width:0.65,opacity:0.16)
            }
        }
        if revision>=5 {
            // A joined offset-print chevron gives the top margin a graphic beat,
            // without adding a mascot or competing with the interface typography.
            var stamp=V.place(context,size:size,center:.init(x:0.55,y:0.11),radius:u*0.057,rotation:-12)
            for i in 0..<3 {
                let x=CGFloat(i)*0.42-0.48
                V.stroke(V.line([.init(x:x-0.23,y:-0.48),.init(x:x+0.18,y:0),.init(x:x-0.23,y:0.48)]),&stamp,cobalt,width:0.085,opacity:0.30+Double(i)*0.10)
            }
            // A small editorial dial repeats the record grammar near the header.
            var dial=V.place(context,size:size,center:.init(x:0.31,y:0.15),radius:u*0.074,rotation:18)
            V.stroke(V.circle(0,0,0.8),&dial,cobalt,width:0.015,opacity:0.24)
            for i in 0..<12 {let a=CGFloat(i) * .pi/6;V.stroke(V.line([.init(x:cos(a)*0.8,y:sin(a)*0.8),.init(x:cos(a)*0.95,y:sin(a)*0.95)]),&dial,cobalt,width:0.013,opacity:0.25)}
            V.stroke(V.line([.init(x:0,y:0),.init(x:0.43,y:-0.43)]),&dial,deep,width:0.026,opacity:0.35)
            V.fill(V.circle(0,0,0.045),&dial,deep,opacity:0.5)
            for (x,y):(CGFloat,CGFloat) in [(0.43,0.89),(0.95,0.54),(0.22,0.25)] {
                V.stroke(V.line([.init(x:w*x-4,y:h*y),.init(x:w*x+4,y:h*y)]),&context,cobalt,width:0.8,opacity:0.3)
                V.stroke(V.line([.init(x:w*x,y:h*y-4),.init(x:w*x,y:h*y+4)]),&context,cobalt,width:0.8,opacity:0.3)
            }
        }
    }
    private static func vinyl(_ c:inout GraphicsContext,revision:Int) {
        if revision>=4 {
            c.fill(V.circle(0,0,1),with:.linearGradient(.init(colors:[deep.opacity(1),blue.opacity(0.96),cobalt.opacity(1),deep.opacity(1)]),startPoint:.init(x:-1,y:-1),endPoint:.init(x:1,y:1)))
        } else { V.fill(V.circle(0,0,1),&c,cobalt,opacity:0.88) }
        V.stroke(V.circle(0,0,1),&c,cobalt,width:0.016,opacity:0.46)
        V.stroke(V.circle(0,0,0.94),&c,deep,width:0.006,opacity:0.22)
        V.stroke(V.circle(0,0,0.28),&c,pale,width:0.014,opacity:0.62)
        V.fill(V.circle(0,0,0.235),&c,paper,opacity:0.98)
        if revision>=2 {
            // Eccentric print segments make the label read as an authored sleeve.
            var label=Path();label.move(to:.init(x:0.025,y:-0.23));label.addArc(center:.zero,radius:0.23,startAngle:.degrees(-84),endAngle:.degrees(62),clockwise:false);label.closeSubpath()
            V.fill(label,&c,pale,opacity:0.92)
            V.stroke(V.circle(0,0,0.215),&c,deep,width:0.006,opacity:0.40)
            V.stroke(V.line([.init(x:-0.155,y:-0.095),.init(x:0.06,y:-0.095)]),&c,deep,width:0.018,opacity:0.86)
            V.stroke(V.line([.init(x:-0.155,y:-0.056),.init(x:-0.02,y:-0.056)]),&c,deep,width:0.009,opacity:0.68)
        }
        V.fill(V.circle(0,0,0.032),&c,deep,opacity:0.95)
        if revision>=2 {
            for r:CGFloat in [0.35,0.40,0.47,0.54,0.59,0.66,0.73,0.79,0.84,0.89] {V.stroke(V.circle(0,0,r),&c,pale,width:0.0035,opacity:0.27)}
            var sleeve=Path();sleeve.move(to:.init(x:-1.06,y:-0.96));sleeve.addLines([.init(x:-1.06,y:1.08),.init(x:0.93,y:1.08)])
            V.stroke(sleeve,&c,deep,width:0.013,opacity:0.40)
            let arm=V.line([.init(x:1.11,y:-0.78),.init(x:1.11,y:-0.25),.init(x:0.67,y:0.43)])
            V.stroke(arm,&c,cobalt,width:0.043,opacity:0.22);V.stroke(arm,&c,deep,width:0.010,opacity:0.43)
            V.stroke(V.polygon([.init(x:0.63,y:0.38),.init(x:0.76,y:0.48),.init(x:0.64,y:0.64),.init(x:0.52,y:0.55)]),&c,deep,width:0.018,opacity:0.48)
            V.stroke(V.circle(1.11,-0.78,0.065),&c,cobalt,width:0.012,opacity:0.46)
        }
        if revision>=4 {
            // The thick inner rim and two opposed reflections have record depth,
            // while the groove loops remain genuine vector lines at every scale.
            V.stroke(V.circle(0,0,0.98),&c,pale,width:0.011,opacity:0.45)
            V.stroke(V.circle(0,0,0.32),&c,deep,width:0.035,opacity:0.80)
            var arcs=Path()
            for r:CGFloat in [0.45,0.58,0.71,0.84] {arcs.addArc(center:.zero,radius:r,startAngle:.degrees(197),endAngle:.degrees(243),clockwise:false)}
            V.stroke(arcs,&c,pale,width:0.016,opacity:0.63)
            var opposed=Path()
            for r:CGFloat in [0.48,0.61,0.74,0.87] {opposed.addArc(center:.zero,radius:r,startAngle:.degrees(25),endAngle:.degrees(64),clockwise:false)}
            V.stroke(opposed,&c,blue,width:0.025,opacity:0.78)
        }
        if revision>=5 {
            // A quiet label seam and two index marks give the record a crafted finish.
            V.stroke(V.line([.init(x:-0.16,y:0.06),.init(x:0.16,y:0.06)]),&c,paper,width:0.010,opacity:0.8)
            V.stroke(V.line([.init(x:-0.12,y:0.10),.init(x:0.08,y:0.10)]),&c,paper,width:0.006,opacity:0.7)
        }
    }
    private static func cassette(_ c:inout GraphicsContext,revision:Int) {
        let shell=V.rect(-1,-0.64,2,1.28,corner:0.08)
        if revision>=4 {
            c.fill(shell,with:.linearGradient(.init(colors:[deep.opacity(0.32),cobalt.opacity(0.16),blue.opacity(0.27)]),startPoint:.init(x:-1,y:-0.64),endPoint:.init(x:1,y:0.64)))
            V.fill(V.rect(-0.82,-0.40,1.64,0.57,corner:0.03),&c,paper,opacity:0.64)
        }
        V.stroke(shell,&c,cobalt,width:0.024,opacity:0.76)
        V.stroke(V.rect(-0.82,-0.40,1.64,0.57,corner:0.03),&c,cobalt,width:0.012,opacity:0.35)
        for x:CGFloat in [-0.43,0.43] {
            V.fill(V.circle(x,-0.11,0.19),&c,deep,opacity:0.16)
            V.stroke(V.circle(x,-0.11,0.19),&c,deep,width:0.018,opacity:0.66)
            if revision>=2 {for i in 0..<8 {let a=CGFloat(i) * .pi/4;V.stroke(V.line([.init(x:x+cos(a)*0.11,y:-0.11+sin(a)*0.11),.init(x:x+cos(a)*0.17,y:-0.11+sin(a)*0.17)]),&c,cobalt,width:0.012,opacity:0.34)}}
        }
        V.stroke(V.polygon([.init(x:-0.60,y:0.58),.init(x:-0.39,y:0.26),.init(x:0.39,y:0.26),.init(x:0.60,y:0.58)]),&c,deep,width:0.012,opacity:0.4)
        if revision>=2 {
            for x:CGFloat in [-0.87,0.87] {for y:CGFloat in [-0.50,0.50] {V.stroke(V.circle(x,y,0.026),&c,cobalt,width:0.012,opacity:0.42)}}
            for i in 0..<3 {let y=CGFloat(i)*0.065-0.48;V.stroke(V.line([.init(x:-0.67,y:y),.init(x:0.15,y:y)]),&c,cobalt,width:0.009,opacity:0.3)}
        }
        if revision>=4 {V.fill(V.rect(0.39,0.36,0.24,0.10),&c,cobalt,opacity:0.4)}
    }
    private static func speakers(_ c:inout GraphicsContext,revision:Int) {
        for (x,y,s):(CGFloat,CGFloat,CGFloat) in [(-0.75,0.16,0.75),(0.17,-0.10,1)] {
            var local=c;local.translateBy(x:x,y:y);local.scaleBy(x:s,y:s)
            let box=V.rect(-0.45,-0.91,0.90,1.82,corner:0.025)
            if revision>=4 {
                local.fill(box,with:.linearGradient(.init(colors:[deep.opacity(0.24),cobalt.opacity(0.08),blue.opacity(0.18)]),startPoint:.init(x:-0.45,y:-0.91),endPoint:.init(x:0.45,y:0.91)))
                V.fill(V.rect(-0.45,-0.91,0.09,1.82),&local,cobalt,opacity:0.22)
            }
            V.stroke(box,&local,cobalt,width:0.014,opacity:0.46)
            for (cy,r):(CGFloat,CGFloat) in [(0.24,0.32),(-0.52,0.15)] {
                if revision>=4 {V.fill(V.circle(0,cy,r),&local,deep,opacity:0.16)}
                V.stroke(V.circle(0,cy,r),&local,deep,width:0.014,opacity:0.52)
                V.stroke(V.circle(0,cy,r*0.43),&local,blue,width:0.008,opacity:0.31)
            }
            if revision>=4 {for i in 0..<8 {let y=CGFloat(i)*0.16-0.72;V.stroke(V.line([.init(x:-0.38,y:y),.init(x:0.38,y:y)]),&local,cobalt,width:0.0025,opacity:0.14)}}
            V.stroke(V.line([.init(x:-0.45,y:0.96),.init(x:0.45,y:0.96)]),&local,deep,width:0.015,opacity:0.3)
        }
    }
}
