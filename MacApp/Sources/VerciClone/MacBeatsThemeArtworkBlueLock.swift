import AppKit
import SwiftUI

/// Accepted photo-derived portrait sketch with the restored stadium/equipment
/// atlas. Ego drift uses one background channel behind that foreground.
enum BeatsBlueLockArtwork {
    private typealias V = BeatsArtworkVector
    private static let cyan=V.rgb(0x74C9FF), blue=V.rgb(0x267ED6), lime=V.rgb(0xB7F76E)
    private static let paper=V.rgb(0xD4EAEE)
    static let motionElements=["ball-orbit","shot-trace","puzzle-sweep","net-ripple"]
    static let revisionNames=["Restored stadium atlas","Equipment construction","Connected tactical space","Engraved light and depth","Resolved charged linework"]
    static func motionAnchor(size:CGSize)->CGPoint {.init(x:size.width*0.86,y:size.height*0.27)}
    static func motionScale(size:CGSize)->CGFloat {min(size.width,size.height)*0.20}
    private static func bootAnchor(_ s:CGSize)->CGPoint {.init(x:s.width*0.18,y:s.height*0.65)}
    private static func netAnchor(_ s:CGSize)->CGPoint {.init(x:s.width*0.73,y:s.height*0.92)}
    private static func puzzleAnchor(_ s:CGSize)->CGPoint {.init(x:s.width*0.91,y:s.height*0.66)}
    static func motifBounds(size:CGSize,direction:BeatsThemeArtDirection)->[CGRect] {
        let u=min(size.width,size.height)
        let legacy = [(0.86,0.27,0.24),(0.18,0.65,0.25),(0.73,0.92,0.28),(0.91,0.66,0.18),(0.31,0.14,0.17),(0.30,0.93,0.19)].map{x,y,r in CGRect(x:size.width*x-u*r,y:size.height*y-u*r,width:u*r*2,height:u*r*2)}
        return legacy + BeatsBlueLockPuzzleArtwork.bounds(size:size) + [BeatsBlueLockSketchArtwork.bounds(size:size)]
    }
    static func drawShowcase(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {draw(context:&context,size:size,direction:direction)}
    static func draw(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {
        drawPuzzleBackdrop(context:&context,size:size,direction:direction)
        drawForeground(context:&context,size:size,direction:direction)
    }
    static func drawPuzzleBackdrop(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection) {
        BeatsBlueLockPuzzleArtwork.draw(context:&context,size:size)
    }
    static func puzzleSamples(time:Double,size:CGSize)->[BeatsBlueLockPuzzleArtwork.PieceSample] {
        BeatsBlueLockPuzzleArtwork.samples(time:time,size:size)
    }
    /// Shared unchanged foreground for full static art and the main split stack.
    static func drawForeground(context:inout GraphicsContext,size:CGSize,direction d:BeatsThemeArtDirection) {
        guard size.width>0,size.height>0,size.width.isFinite,size.height.isFinite else{return}
        let u=min(size.width,size.height),r=d.revision,w=size.width,h=size.height
        BeatsBlueLockSketchArtwork.draw(context:&context,size:size,revision:r)
        var ball=V.place(context,size:size,center:.init(x:0.86,y:0.27),radius:u*0.20,rotation:-13);football(&ball,revision:r)
        var boot=V.place(context,size:size,center:.init(x:0.18,y:0.65),radius:u*0.20,rotation:-4);cleat(&boot,revision:r)
        var goal=V.place(context,size:size,center:.init(x:0.73,y:0.92),radius:u*0.21);net(&goal,revision:r)
        var puzzle=V.place(context,size:size,center:.init(x:0.91,y:0.66),radius:u*0.12,rotation:19);puzzlePiece(&puzzle,revision:r)
        var plan=V.place(context,size:size,center:.init(x:0.31,y:0.14),radius:u*0.12);tactics(&plan,revision:r)
        var score=V.place(context,size:size,center:.init(x:0.30,y:0.93),radius:u*0.15);scoreboard(&score,revision:r)
        // The restored 1.21 field now has an authored tactical plane: goal
        // mouths, six-yard boxes, penalty arcs and a physical centre circle.
        stadiumPitch(&context, size: size, revision: r)
        var shot=Path();for i in 0...64 {let p=shotPoint(progress:CGFloat(i)/64,size:size);if i==0{shot.move(to:p)}else{shot.addLine(to:p)}}
        V.stroke(shot,&context,cyan,width:r>=3 ? 1.0:0.65,opacity:r>=3 ? 0.24:0.12,dash:r>=3 ? [4,9]:[])
        if r>=3 {
            // Perspective rays deepen the field without an opaque rectangular fill.
            let v=CGPoint(x:w*0.54,y:h*0.56)
            for x:CGFloat in [-0.20,0.12,0.86,1.18] {V.stroke(V.line([v,.init(x:w*x,y:h*1.05)]),&context,blue,width:0.55,opacity:0.13)}
            V.stroke(V.ellipse(w*0.55,h*0.63,w*0.37,h*0.22),&context,cyan,width:0.7,opacity:0.14,dash:[4,8])
        }
        if r>=4 {
            for i in 0..<55 {let x=CGFloat((i*179+37)%997)/997*w,y=CGFloat((i*263+91)%991)/991*h;V.fill(V.circle(x,y,i%5==0 ? 0.8:0.45),&context,cyan,opacity:0.12)}
        }
        if r>=5 {
            for (x,y):(CGFloat,CGFloat) in [(0.96,0.92),(0.51,0.56),(0.08,0.76)] {
                V.stroke(V.circle(w*x,h*y,4),&context,lime,width:0.7,opacity:0.48)
                V.fill(V.circle(w*x,h*y,1.1),&context,paper,opacity:0.63)
            }
        }
    }
    private static func fieldPoint(_ x: CGFloat, _ depth: CGFloat, size: CGSize) -> CGPoint {
        let q = 1.12 * depth / (1 + 0.12 * depth)
        return .init(x: size.width * (0.08 - q * 0.065 + x * (0.84 + q * 0.12)), y: size.height * (0.57 + q * 0.39))
    }
    private static func stadiumPitch(_ c: inout GraphicsContext, size: CGSize, revision: Int) {
        let w = size.width, h = size.height
        if revision < 3 {
            var pitch = V.rect(w * 0.04, h * 0.56, w * 0.91, h * 0.39)
            pitch.addPath(V.line([.init(x: w * 0.50, y: h * 0.56), .init(x: w * 0.50, y: h * 0.95)]))
            pitch.addEllipse(in: .init(x: w * 0.45, y: h * 0.69, width: w * 0.10, height: w * 0.10))
            V.stroke(pitch, &c, lime, width: 0.8, opacity: 0.11)
            return
        }
        func line(_ pairs: [(CGFloat, CGFloat)], color: Color = lime, width: CGFloat = 0.85, opacity: Double = 0.24) {
            V.stroke(V.line(pairs.map { fieldPoint($0.0, $0.1, size: size) }), &c, color, width: width, opacity: opacity)
        }
        line([(0,0),(1,0),(1,1),(0,1),(0,0)], width: 1.05, opacity: 0.30)
        line([(0.5,0),(0.5,1)], color: cyan, opacity: 0.25)
        var centre = Path()
        for i in 0...64 {
            let a = CGFloat(i) * CGFloat.pi / 32
            let p = fieldPoint(0.5 + cos(a) * 0.067, 0.5 + sin(a) * 0.16, size: size)
            if i == 0 { centre.move(to: p) } else { centre.addLine(to: p) }
        }
        V.stroke(centre, &c, cyan, width: 0.9, opacity: 0.28)
        for side: CGFloat in [0,1] {
            func x(_ distance: CGFloat) -> CGFloat { side == 0 ? distance : 1 - distance }
            line([(x(0),0.20),(x(0.14),0.20),(x(0.14),0.80),(x(0),0.80)], opacity: 0.31)
            line([(x(0),0.34),(x(0.052),0.34),(x(0.052),0.66),(x(0),0.66)], color: cyan, opacity: 0.26)
            line([(x(-0.022),0.41),(x(-0.022),0.59),(x(0),0.59)], color: paper, width: 1.0, opacity: 0.32)
            line([(x(-0.022),0.41),(x(0),0.41)], color: paper, width: 1.0, opacity: 0.32)
            let spot = fieldPoint(x(0.10), 0.5, size: size)
            V.fill(V.circle(spot.x, spot.y, 1.3), &c, lime, opacity: 0.52)
            var arc = Path()
            for i in 0...30 {
                let a = -CGFloat.pi / 3 + CGFloat(i) / 30 * CGFloat.pi * 2 / 3
                let point = fieldPoint(x(0.10 + cos(a) * 0.08), 0.5 + sin(a) * 0.18, size: size)
                if i == 0 { arc.move(to: point) } else { arc.addLine(to: point) }
            }
            V.stroke(arc, &c, lime, width: 0.8, opacity: 0.27)
        }
        let centreSpot = fieldPoint(0.5, 0.5, size: size)
        V.fill(V.circle(centreSpot.x, centreSpot.y, 1.5), &c, paper, opacity: 0.47)
        if revision >= 4 {
            for depth: CGFloat in [0.08,0.92] {
                for x: CGFloat in [0.02,0.98] {
                    let p = fieldPoint(x, depth, size: size)
                    V.stroke(V.line([.init(x: p.x-3, y: p.y),.init(x: p.x+3, y: p.y)]), &c, cyan, width: 0.7, opacity: 0.36)
                }
            }
        }
        if revision >= 5 {
            // A small shooting-lane bracket belongs to the pitch, and echoes
            // the lyric renderer's segmented EGO scoring rail.
            for i in 0..<8 {
                let p = fieldPoint(0.36 + CGFloat(i) * 0.035, 0.92, size: size)
                V.stroke(V.line([.init(x:p.x,y:p.y-2),.init(x:p.x,y:p.y+2)]), &c, cyan, width: 1.1, opacity: i == 4 ? 0.65 : 0.29)
            }
        }
    }
    private static func football(_ c:inout GraphicsContext,revision:Int) {
        // Exact 1.21 circle/pentagon/ray skeleton, with restrained later engravings.
        V.stroke(V.circle(0,0,0.88),&c,cyan,width:0.012,opacity:0.47)
        let pent=(0..<5).map{i->CGPoint in let a=CGFloat(i)*CGFloat.pi*2/5-CGFloat.pi/2;return .init(x:cos(a)*0.33,y:sin(a)*0.33)}
        V.stroke(V.polygon(pent),&c,cyan,width:0.009,opacity:0.39)
        for i in 0..<5 {let a=CGFloat(i)*CGFloat.pi*2/5-CGFloat.pi/2;V.stroke(V.line([pent[i],.init(x:cos(a)*0.88,y:sin(a)*0.88)]),&c,cyan,width:0.009,opacity:0.35)}
        if revision>=2 {
            var clipped=c;clipped.clip(to:V.circle(0,0,0.88))
            for i in 0..<5 {let a=CGFloat(i)*CGFloat.pi*2/5-CGFloat.pi/2;var panel=clipped;panel.translateBy(x:cos(a)*0.81,y:sin(a)*0.81);panel.rotate(by:.radians(a+CGFloat.pi/2))
                V.stroke(V.polygon([.init(x:-0.24,y:-0.16),.init(x:0.24,y:-0.16),.init(x:0.28,y:0.13),.init(x:0,y:0.30),.init(x:-0.28,y:0.13)]),&panel,cyan,width:0.006,opacity:0.31)
            }
            V.stroke(V.circle(0,0,0.83),&c,paper,width:0.003,opacity:0.17)
        }
        if revision>=4 {
            V.stroke(V.polygon(pent),&c,lime,width:0.0035,opacity:0.33)
            for i in 0..<24 {let a=CGFloat(i)*CGFloat.pi/12;V.stroke(V.line([.init(x:cos(a)*0.91,y:sin(a)*0.91),.init(x:cos(a)*0.94,y:sin(a)*0.94)]),&c,blue,width:0.004,opacity:0.29)}
        }
        if revision>=3 {
            // Broken pressure contours are kept outside the material seam;
            // they read as a charged strike rather than another opaque ball.
            for (start,end,radius):(Double,Double,CGFloat) in [(114,163,1.035),(188,241,1.075),(281,320,1.035)] {
                var charge=Path();charge.addArc(center:.zero,radius:radius,startAngle:.degrees(start),endAngle:.degrees(end),clockwise:false)
                V.stroke(charge,&c,blue,width:0.007,opacity:0.35)
            }
        }
        if revision>=5 {var arc=Path();arc.addArc(center:.zero,radius:0.875,startAngle:.degrees(214),endAngle:.degrees(269),clockwise:false);V.stroke(arc,&c,paper,width:0.006,opacity:0.62)}
    }
    private static func cleat(_ c:inout GraphicsContext,revision:Int) {
        // 1.21 sneaker silhouette adapted into a lower, stitched football boot.
        var upper=Path();upper.move(to:.init(x:-1,y:0.56));upper.addLines([.init(x:-0.86,y:-0.55),.init(x:-0.28,y:-0.31),.init(x:0.28,y:0.10),.init(x:0.88,y:0.30)])
        upper.addQuadCurve(to:.init(x:1.04,y:0.62),control:.init(x:1.20,y:0.39));upper.addLine(to:.init(x:-1,y:0.62));upper.closeSubpath()
        V.stroke(upper,&c,lime,width:0.012,opacity:0.40)
        V.stroke(V.line([.init(x:-0.94,y:0.75),.init(x:0.98,y:0.75)]),&c,cyan,width:0.010,opacity:0.43)
        for i in 0..<4 {let x=CGFloat(i)*0.18-0.35;V.stroke(V.line([.init(x:x,y:-0.20+CGFloat(i)*0.11),.init(x:x-0.10,y:0.05+CGFloat(i)*0.11)]),&c,cyan,width:0.008,opacity:0.38)}
        if revision>=2 {
            var heel=Path();heel.move(to:.init(x:-0.88,y:-0.42));heel.addQuadCurve(to:.init(x:-0.59,y:0.47),control:.init(x:-0.49,y:-0.08));V.stroke(heel,&c,lime,width:0.006,opacity:0.34)
            var toe=Path();toe.move(to:.init(x:0.12,y:0.22));toe.addQuadCurve(to:.init(x:0.86,y:0.51),control:.init(x:0.51,y:0.30));V.stroke(toe,&c,cyan,width:0.006,opacity:0.34)
            for x:CGFloat in [-0.76,-0.42,0.22,0.70] {V.stroke(V.line([.init(x:x,y:0.74),.init(x:x+0.035,y:0.88),.init(x:x+0.13,y:0.88),.init(x:x+0.15,y:0.74)]),&c,lime,width:0.008,opacity:0.44)}
            for i in 0..<4 {let x=CGFloat(i)*0.18-0.35,y=CGFloat(i)*0.11;V.stroke(V.circle(x,y-0.20,0.025),&c,paper,width:0.005,opacity:0.44)}
        }
        if revision>=4 {
            var stitch=Path();stitch.move(to:.init(x:-0.91,y:0.49));stitch.addQuadCurve(to:.init(x:0.95,y:0.54),control:.init(x:0,y:0.34));V.stroke(stitch,&c,paper,width:0.003,opacity:0.26,dash:[0.015,0.025])
            for i in 0..<5 {let x=CGFloat(i)*0.12-0.27;V.stroke(V.line([.init(x:x,y:0.35),.init(x:x+0.17,y:0.20)]),&c,blue,width:0.005,opacity:0.26)}
        }
        if revision>=5 {V.stroke(V.line([.init(x:-0.92,y:0.72),.init(x:0.42,y:0.72)]),&c,lime,width:0.005,opacity:0.64)}
    }
    private static func netPoint(_ t:CGFloat,_ v:CGFloat,revision:Int)->CGPoint {
        if revision<3{return .init(x:-1+t*2,y:-0.7+v*1.4)}
        let q=1.18*t/(1+0.18*t),top=CGPoint(x:-1.12+q*2.26,y:-0.77+q*0.19),bottom=CGPoint(x:-1.12+q*2.26,y:0.74-q*0.045)
        return .init(x:top.x*(1-v)+bottom.x*v,y:top.y*(1-v)+bottom.y*v)
    }
    private static func net(_ c:inout GraphicsContext,revision:Int) {
        let corners=[netPoint(0,0,revision:revision),netPoint(1,0,revision:revision),netPoint(1,1,revision:revision),netPoint(0,1,revision:revision)]
        V.stroke(V.polygon(corners),&c,cyan,width:0.012,opacity:0.40)
        for i in 0...8 {V.stroke(V.line([netPoint(CGFloat(i)/8,0,revision:revision),netPoint(CGFloat(i)/8,1,revision:revision)]),&c,cyan,width:0.006,opacity:0.27)}
        for i in 0...5 {V.stroke(V.line([netPoint(0,CGFloat(i)/5,revision:revision),netPoint(1,CGFloat(i)/5,revision:revision)]),&c,cyan,width:0.006,opacity:0.27)}
        if revision>=2 {for side:CGFloat in [0,1] {let p=netPoint(side,0,revision:revision),q=netPoint(side,1,revision:revision);V.stroke(V.line([.init(x:p.x+0.035,y:p.y),.init(x:q.x+0.035,y:q.y)]),&c,paper,width:0.003,opacity:0.23)}}
        if revision>=4 {for i in 0...8 {let p=netPoint(CGFloat(i)/8,0,revision:revision);V.stroke(V.line([.init(x:p.x,y:p.y-0.025),.init(x:p.x,y:p.y+0.035)]),&c,lime,width:0.005,opacity:0.41)}}
    }
    private static func puzzlePiece(_ c:inout GraphicsContext,revision:Int) {
        var p=Path();p.move(to:.init(x:-0.9,y:-0.9));p.addLine(to:.init(x:-0.2,y:-0.9));p.addCurve(to:.init(x:0.2,y:-0.9),control1:.init(x:-0.6,y:-0.2),control2:.init(x:0.6,y:-0.2));p.addLines([.init(x:0.9,y:-0.9),.init(x:0.9,y:0.9),.init(x:-0.9,y:0.9)]);p.closeSubpath()
        V.stroke(p,&c,lime,width:0.013,opacity:0.42)
        if revision>=2 {V.stroke(V.line([.init(x:-0.68,y:0.67),.init(x:0.65,y:0.67),.init(x:0.65,y:-0.62)]),&c,cyan,width:0.006,opacity:0.27)}
        if revision>=3 {
            // Authored stencil lettering, not an extra system-font label.
            let letters:[[(CGFloat,CGFloat)]]=[
                [(-0.39,-0.12),(-0.66,-0.12),(-0.66,0.30),(-0.39,0.30)],
                [(-0.66,0.09),(-0.45,0.09)],
                [(0.05,-0.12),(-0.18,-0.12),(-0.24,-0.06),(-0.24,0.24),(-0.18,0.30),(0.05,0.30),(0.05,0.11),(-0.04,0.11)],
                [(0.34,-0.12),(0.57,-0.12),(0.63,-0.06),(0.63,0.24),(0.57,0.30),(0.34,0.30),(0.28,0.24),(0.28,-0.06),(0.34,-0.12)]]
            for points in letters {V.stroke(V.line(points.map{.init(x:$0.0,y:$0.1)}),&c,cyan,width:0.016,opacity:0.47)}
        }
        if revision>=4 {for i in 0..<5 {let x=CGFloat(i)*0.12-0.45;V.stroke(V.line([.init(x:x,y:0.53),.init(x:x+0.14,y:0.44)]),&c,paper,width:0.004,opacity:0.22)}}
    }
    private static func tactics(_ c:inout GraphicsContext,revision:Int) {
        for (x,y):(CGFloat,CGFloat) in [(-0.8,0.6),(-0.3,-0.4),(0.65,0.4)] {V.stroke(V.circle(x,y,0.12),&c,lime,width:0.014,opacity:0.31)}
        var p=Path();p.move(to:.init(x:-0.7,y:0.5));p.addCurve(to:.init(x:0.5,y:0.3),control1:.init(x:-0.3,y:-1),control2:.init(x:0.3,y:-0.8));p.addLines([.init(x:0.35,y:0),.init(x:0.5,y:0.3),.init(x:0.2,y:0.4)])
        V.stroke(p,&c,lime,width:0.009,opacity:revision>=3 ? 0.36:0.24)
    }
    private static func scoreboard(_ c:inout GraphicsContext,revision:Int) {
        V.stroke(V.rect(-1,-0.62,2,1.24,corner:0.05),&c,cyan,width:0.009,opacity:0.30)
        V.stroke(V.line([.init(x:0,y:-0.62),.init(x:0,y:0.62)]),&c,cyan,width:0.007,opacity:0.26)
        for x:CGFloat in [-0.53,0.5] {V.stroke(V.rect(x-0.22,-0.35,0.44,0.70,corner:0.05),&c,cyan,width:0.007,opacity:0.28);V.stroke(V.line([.init(x:x-0.22,y:0),.init(x:x+0.22,y:0)]),&c,lime,width:0.006,opacity:0.35)}
        if revision>=2 {for x:CGFloat in [-0.82,-0.60,-0.38,0.23,0.45,0.67] {V.stroke(V.line([.init(x:x,y:-0.73),.init(x:x,y:-0.55)]),&c,paper,width:0.004,opacity:0.30)}}
    }
    static func shotPoint(progress:CGFloat,size:CGSize)->CGPoint {
        let t=min(1,max(0,progress)),q=1-t,u=min(size.width,size.height),b=motionAnchor(size:size),a=bootAnchor(size)
        let p0=CGPoint(x:a.x+u*0.18,y:a.y+u*0.08),p1=CGPoint(x:size.width*0.47,y:size.height*0.87),p2=CGPoint(x:size.width*0.76,y:size.height*0.56),p3=CGPoint(x:b.x-u*0.144,y:b.y+u*0.104)
        return .init(x:q*q*q*p0.x+3*q*q*t*p1.x+3*q*t*t*p2.x+t*t*t*p3.x,y:q*q*q*p0.y+3*q*q*t*p1.y+3*q*t*t*p2.y+t*t*t*p3.y)
    }
    static func netTopPoint(progress:CGFloat,size:CGSize,revision:Int=5)->CGPoint {
        let a=netAnchor(size),r=min(size.width,size.height)*0.21,p=netPoint(min(1,max(0,progress)),0,revision:revision)
        return .init(x:a.x+p.x*r,y:a.y+p.y*r)
    }
    static func drawMotion(context c:CGContext,size:CGSize,time:Double,revision:Int=5,element:String?=nil) {
        guard size.width>0,size.height>0,size.width.isFinite,size.height.isFinite,time.isFinite else{return};let v=min(5,max(1,revision)),t=CGFloat(time),u=min(size.width,size.height)
        c.saveGState();defer{c.restoreGState()};c.setLineCap(.round);c.setLineJoin(.round)
        func stroke(_ p:CGPath,_ rgba:[CGFloat],_ width:CGFloat){c.addPath(p);c.setStrokeColor(CGColor(red:rgba[0],green:rgba[1],blue:rgba[2],alpha:rgba[3]));c.setLineWidth(width);c.strokePath()}
        if element==nil || element=="ball-orbit" {
            c.saveGState();let b=motionAnchor(size:size),r=motionScale(size:size);c.translateBy(x:b.x,y:b.y);c.rotate(by:-13*CGFloat.pi/180)
            for i in 0..<2 {let a=t*(0.28+CGFloat(v)*0.015)+CGFloat(i)*CGFloat.pi,p=CGMutablePath();p.addArc(center:.zero,radius:r*(i==0 ? 0.88:0.83),startAngle:a,endAngle:a+(v>=3 ? 0.48:0.30),clockwise:false);stroke(p,i==0 ? [0.83,0.96,1,0.63]:[0.68,0.95,0.40,0.35],max(0.6,r*0.006))}
            if v>=3 {
                for i in 0..<3 {
                    let a=t*0.20+CGFloat(i)*2.1,p=CGMutablePath(),rad=r*1.035
                    p.addArc(center:.zero,radius:rad,startAngle:a,endAngle:a+0.13,clockwise:false)
                    stroke(p,[0.34,0.73,1,0.31],max(0.65,r*0.004))
                }
            }
            c.restoreGState()
        }
        if element==nil || element=="shot-trace" {
            let progress=(sin(t*0.34)+1)/2,p=CGMutablePath(),span:CGFloat=v>=3 ? 0.12:0.075
            for i in 0...18 {let q=max(0,min(1,progress+(CGFloat(i)/18-0.5)*span)),point=shotPoint(progress:q,size:size);if i==0{p.move(to:point)}else{p.addLine(to:point)}}
            stroke(p,[0.70,0.97,0.43,0.40+CGFloat(v)*0.035],v>=4 ? 1.8:1.1)
        }
        if element==nil || element=="puzzle-sweep" {
            let a=puzzleAnchor(size),r=u*0.12,phase=(sin(t*0.47)+1)/2,p=CGMutablePath();c.saveGState();c.translateBy(x:a.x,y:a.y);c.rotate(by:19*CGFloat.pi/180)
            for i in 0...14 {let q=min(1,max(0,phase+(CGFloat(i)/14-0.5)*(v>=3 ? 0.26:0.17))),z=1-q;let point=CGPoint(x:(z*z*z*(-0.2)+3*z*z*q*(-0.6)+3*z*q*q*0.6+q*q*q*0.2)*r,y:(z*z*z*(-0.9)+3*z*z*q*(-0.2)+3*z*q*q*(-0.2)+q*q*q*(-0.9))*r);if i==0{p.move(to:point)}else{p.addLine(to:point)}}
            stroke(p,[0.78,1,0.55,0.55],v>=4 ? 1.6:1.0);c.restoreGState()
            BeatsBlueLockPuzzleArtwork.draw(context:c,size:size,time:time)
            BeatsBlueLockSketchArtwork.drawMotion(context:c,size:size,time:time,revision:v)
        }
        if element==nil || element=="net-ripple" {
            let a=netAnchor(size),r=u*0.21
            for row in 1...(v>=3 ? 3:2) {let p=CGMutablePath(),height=CGFloat(row)*0.20
                for i in 0...28 {let q=CGFloat(i)/28,base=netPoint(q,height,revision:v),wave=sin(q*CGFloat.pi)*sin(t*0.9-q*CGFloat.pi*1.4+CGFloat(row)*0.65)*r*(v>=4 ? 0.018:0.010);let point=CGPoint(x:a.x+base.x*r,y:a.y+base.y*r+wave);if i==0{p.move(to:point)}else{p.addLine(to:point)}}
                stroke(p,[0.40,0.76,1,0.24+CGFloat(row)*0.035],0.75)
            }
        }
    }
    static func motionSample(time:Double,size:CGSize)->BeatsThemeMotionSample {.init(center:motionAnchor(size:size),rotation:CGFloat(time)*0.28,pulse:0.72+0.18*sin(CGFloat(time)*0.8))}
}
