import AppKit
import SwiftUI

/// Hope, expressed through a blue-hour city, rising sunlight and empty red cloth.
/// Authored comic contours stay continuous behind the app's reading surfaces.
/// No character portrait or figure is part of this scene.
enum BeatsSupermanArtwork {
    private typealias V = BeatsArtworkVector
    static let red = V.rgb(0xF02C3F), redDark = V.rgb(0xA81027), redLight = V.rgb(0xFF7667)
    private static let blue = V.rgb(0x4C8BE7), ice = V.rgb(0xCCE5FF)
    private static let yellow = V.rgb(0xF6D15C), ink = V.rgb(0x07162F)
    static let revisionNames = ["Blue-hour city and open sky", "Crimson cloth and promise", "An inhabited Metropolis", "Sunlight breaking through", "Engraved hopeful horizon"]
    static let motionElements = ["cape-breeze", "dawn-light", "newsroom-orbit", "rising-flight"]

    static func motionAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.84,y:size.height*0.30) }
    static func motionScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.365 }
    static func dawnAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.59,y:size.height*0.97) }
    static func dawnRadius(size: CGSize) -> CGFloat { min(size.width,size.height)*0.34 }
    static func globeAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.31,y:size.height*0.955) }
    static func globeScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.11 }
    static func flightScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.10 }
    static func sunriseAnchor(size: CGSize) -> CGPoint {
        let horizon=dawnAnchor(size:size),r=dawnRadius(size:size)
        return .init(x:horizon.x-r*0.08,y:horizon.y-r*0.39)
    }
    static func sunriseScale(size: CGSize) -> CGFloat { dawnRadius(size:size)*0.32 }

    /// The same rising cubic is shared by the printed ribbon and its light trace.
    static func flightPoint(progress: CGFloat, size: CGSize) -> CGPoint {
        let t=min(1,max(0,progress)),q=1-t,w=size.width,h=size.height
        return .init(x:w*(q*q*q*0.34+3*q*q*t*0.45+3*q*t*t*0.77+t*t*t*0.90),
                     y:h*(q*q*q*1.02+3*q*q*t*0.74+3*q*t*t*0.74+t*t*t*0.64))
    }
    static func capePath() -> Path {
        var p=Path();p.move(to:.init(x:-0.18,y:-0.91))
        p.addCurve(to:.init(x:0.61,y:-0.19),control1:.init(x:0.44,y:-0.89),control2:.init(x:0.70,y:-0.66))
        p.addCurve(to:.init(x:1.08,y:0.92),control1:.init(x:0.48,y:0.33),control2:.init(x:0.78,y:0.58))
        p.addCurve(to:.init(x:0.27,y:0.87),control1:.init(x:0.73,y:0.71),control2:.init(x:0.43,y:0.77))
        p.addCurve(to:.init(x:-1.00,y:0.57),control1:.init(x:-0.24,y:1.15),control2:.init(x:-0.64,y:0.97))
        p.addCurve(to:.init(x:-0.18,y:-0.91),control1:.init(x:-0.80,y:0.07),control2:.init(x:-0.61,y:-0.84))
        p.closeSubpath();return p
    }
    static func capeFoldPath(index: Int, phase: CGFloat = 0) -> Path {
        let x=CGFloat(index)*0.265-0.50,breeze=sin(phase*0.82+CGFloat(index)*0.75)*0.105
        var fold=Path();fold.move(to:.init(x:-0.16+x*0.16,y:-0.88))
        fold.addCurve(to:.init(x:x+0.38+breeze,y:1.03),control1:.init(x:x-0.34+breeze,y:-0.07),control2:.init(x:x+0.13-breeze,y:0.53))
        return fold
    }
    static func motifBounds(size: CGSize, direction: BeatsThemeArtDirection) -> [CGRect] {
        let u=min(size.width,size.height),w=size.width,h=size.height
        func bound(_ rect:CGRect,_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ angle:CGFloat)->CGRect {
            let q=rect.applying(.init(rotationAngle:angle * .pi/180))
            return .init(x:w*x+q.minX*r,y:h*y+q.minY*r,width:q.width*r,height:q.height*r)
        }
        var result=[bound(capePath().boundingRect.insetBy(dx:-0.02,dy:-0.02),0.84,0.30,u*0.365,-17),
                    CGRect(x:w*0.21,y:h*1.04-u*0.36,width:w*0.84,height:u*0.36),
                    bound(.init(x:-1.1,y:-1.1,width:2.2,height:2.2),0.31,0.955,u*0.11,-11)]
        if direction.revision>=2 { result.append(bound(.init(x:-1.07,y:-0.60,width:2.14,height:1.60),0.16,0.67,u*0.185,8)) }
        if direction.revision>=4 { let a=dawnAnchor(size:size),r=dawnRadius(size:size)*2.4;result.append(.init(x:a.x-r,y:a.y-r,width:r*2,height:r*2)) }
        return result
    }
    static func drawShowcase(context: inout GraphicsContext, size: CGSize, direction: BeatsThemeArtDirection) { draw(context:&context,size:size,direction:direction) }
    static func draw(context: inout GraphicsContext, size: CGSize, direction: BeatsThemeArtDirection) {
        guard size.width>0,size.height>0 else { return }
        let revision=min(5,max(1,direction.revision)),u=min(size.width,size.height),w=size.width,h=size.height
        let dawn=dawnAnchor(size:size),radius=dawnRadius(size:size)
        // The horizon and faint flight ribbon already connect the complete first scene.
        for i in 0..<3 {
            let r=radius*(1+CGFloat(i)*0.18)
            var horizon=Path();horizon.addArc(center:dawn,radius:r,startAngle:.degrees(184),endAngle:.degrees(356),clockwise:false)
            V.stroke(horizon,&context,i==0 ? yellow:blue,width:i==0 ? 1.15:0.65,opacity:i==0 ? 0.30:0.19)
        }
        if revision>=4 {
            context.fill(V.circle(dawn.x,dawn.y,radius*1.75),with:.radialGradient(.init(colors:[yellow.opacity(0.19),redLight.opacity(0.065),.clear]),center:dawn,startRadius:0,endRadius:radius*1.75))
            // A tangible rising sun gives the long rays a source. Its engraved
            // rim and quiet lower strata make it a dawn, not a technical diagram.
            let sun=sunriseAnchor(size:size),sr=sunriseScale(size:size)
            context.fill(V.circle(sun.x,sun.y,sr),with:.linearGradient(.init(colors:[yellow.opacity(0.23),redLight.opacity(0.045)]),startPoint:.init(x:sun.x,y:sun.y-sr),endPoint:.init(x:sun.x,y:sun.y+sr)))
            var solarRim=Path();solarRim.addArc(center:sun,radius:sr,startAngle:.degrees(194),endAngle:.degrees(346),clockwise:false)
            V.stroke(solarRim,&context,yellow,width:1.2,opacity:0.50)
            for i in 0..<4 {
                let y=sun.y+sr*(0.15+CGFloat(i)*0.16),half=sr*(0.87-CGFloat(i)*0.12)
                V.stroke(V.line([.init(x:sun.x-half,y:y),.init(x:sun.x+half,y:y)]),&context,i%2==0 ? redLight:yellow,width:0.7,opacity:0.21)
            }
            // One broad dawn fan joins the skyline to the open upper sky.
            for i in 0..<15 {
                let a = -CGFloat.pi + 0.13 + CGFloat(i)*CGFloat.pi/16
                let start=CGPoint(x:dawn.x+cos(a)*radius*0.75,y:dawn.y+sin(a)*radius*0.75)
                let end=CGPoint(x:dawn.x+cos(a)*radius*2.5,y:dawn.y+sin(a)*radius*2.5)
                V.stroke(V.line([start,end]),&context,i%3==0 ? yellow:ice,width:i%3==0 ? 1.0:0.45,opacity:i%3==0 ? 0.21:0.09)
            }
            for i in 0..<3 {
                let y=h*(0.20+CGFloat(i)*0.17)
                var cloud=Path();cloud.move(to:.init(x:w*(0.35+CGFloat(i)*0.07),y:y))
                cloud.addCurve(to:.init(x:w*1.07,y:y-h*0.09),control1:.init(x:w*0.61,y:y-h*0.10),control2:.init(x:w*0.85,y:y+h*0.04))
                V.stroke(cloud,&context,ice,width:i==1 ? 1.2:0.7,opacity:0.15)
            }
        }
        var cape=V.place(context,size:size,center:.init(x:0.84,y:0.30),radius:motionScale(size:size),rotation:-17)
        drawCape(&cape,revision:revision)
        if revision>=2 {
            var crest=V.place(context,size:size,center:.init(x:0.16,y:0.67),radius:u*0.185,rotation:8)
            drawCrest(&crest,revision:revision)
        }
        city(&context,size:size,revision:revision)
        var globe=V.place(context,size:size,center:.init(x:0.31,y:0.955),radius:globeScale(size:size),rotation:-11)
        drawGlobe(&globe,revision:revision)
        var trail=Path();trail.move(to:flightPoint(progress:0,size:size))
        trail.addCurve(to:flightPoint(progress:1,size:size),control1:.init(x:w*0.45,y:h*0.74),control2:.init(x:w*0.77,y:h*0.74))
        V.stroke(trail,&context,red,width:revision>=4 ? 2.0:0.8,opacity:revision>=4 ? 0.43:0.18)
        if revision>=4 {
            var offset=context;offset.translateBy(x:0,y:u*0.009)
            V.stroke(trail,&offset,yellow,width:0.7,opacity:0.35)
        }
        if revision>=5 {
            // A broad double flight wake curls around the city rather than
            // terminating as a detached icon. It resolves the whole-window flow.
            for i in 0..<2 {
                let offset=CGFloat(i)*u*0.012
                var wake=Path();wake.move(to:.init(x:w*1.04,y:h*0.34+offset))
                wake.addCurve(to:.init(x:w*0.36,y:h*0.88+offset),control1:.init(x:w*0.71,y:h*0.34+offset),control2:.init(x:w*0.50,y:h*0.78+offset))
                wake.addCurve(to:.init(x:w*0.04,y:h*1.04+offset),control1:.init(x:w*0.21,y:h*1.03+offset),control2:.init(x:w*0.13,y:h*0.88+offset))
                V.stroke(wake,&context,i==0 ? redLight:yellow,width:i==0 ? 1.6:0.65,opacity:i==0 ? 0.28:0.23)
            }
            // Cropped newsprint dots and narrow value etchings belong to the sky,
            // never to an isolated collection of foreground props.
            for i in 0..<98 {
                let x=w*(0.30+CGFloat((i*137+19)%701)/1000),y=h*CGFloat((i*271+41)%991)/991
                V.fill(V.circle(x,y,i%7==0 ? 0.85:0.45),&context,ice,opacity:0.12)
            }
            for i in 0..<18 {
                let x=w*0.94+CGFloat(i)*u*0.007
                V.stroke(V.line([.init(x:x,y:h*0.11),.init(x:x-u*0.06,y:h*0.25)]),&context,redLight,width:0.65,opacity:0.21)
            }
            V.stroke(V.line([.init(x:w*0.21,y:h*0.99),.init(x:w*1.04,y:h*0.99)]),&context,yellow,width:0.65,opacity:0.26)
        }
    }
    private static func drawCape(_ c: inout GraphicsContext, revision: Int) {
        let path=capePath()
        if revision>=2 {
            c.fill(path,with:.linearGradient(.init(colors:[redDark.opacity(0.23),red.opacity(0.44),redLight.opacity(0.24),redDark.opacity(0.20)]),startPoint:.init(x:-1,y:-1),endPoint:.init(x:1,y:1)))
        } else { V.fill(path,&c,red,opacity:0.075) }
        V.stroke(path,&c,redLight,width:0.013,opacity:0.70)
        if revision>=2 {
            var folds=c;folds.clip(to:path)
            for i in 0..<5 {
                let p=capeFoldPath(index:i)
                V.stroke(p,&folds,i%2==0 ? redLight:redDark,width:0.027,opacity:0.34)
                V.stroke(p,&folds,redLight,width:0.004,opacity:0.50)
            }
        }
        if revision>=3 {
            var cloth=c;cloth.clip(to:path)
            var hem=Path();hem.move(to:.init(x:-0.94,y:0.57))
            hem.addCurve(to:.init(x:0.99,y:0.84),control1:.init(x:-0.28,y:1.04),control2:.init(x:0.49,y:0.76))
            V.stroke(hem,&cloth,redDark,width:0.021,opacity:0.58)
            V.stroke(hem,&cloth,redLight,width:0.005,opacity:0.64)
        }
        if revision>=5 {
            var cloth=c;cloth.clip(to:path)
            for i in 0..<24 {
                let x=CGFloat(i)*0.077-0.91
                var thread=Path();thread.move(to:.init(x:x*0.27,y:-0.91))
                thread.addCurve(to:.init(x:x+0.28,y:1.02),control1:.init(x:x-0.14,y:-0.07),control2:.init(x:x+0.21,y:0.59))
                V.stroke(thread,&cloth,redLight,width:0.0025,opacity:0.21)
            }
        }
    }
    private static func drawCrest(_ c: inout GraphicsContext, revision: Int) {
        let path=V.polygon([.init(x:-0.88,y:-0.58),.init(x:0.88,y:-0.58),.init(x:1.05,y:-0.16),.init(x:0,y:0.98),.init(x:-1.05,y:-0.16)])
        if revision>=4 {
            c.fill(path,with:.linearGradient(.init(colors:[redDark.opacity(0.36),red.opacity(0.20),redDark.opacity(0.29)]),startPoint:.init(x:-1,y:-0.6),endPoint:.init(x:1,y:0.9)))
        } else { V.fill(path,&c,redDark,opacity:0.15) }
        V.stroke(path,&c,redLight,width:0.018,opacity:0.68)
        var inset=c;inset.scaleBy(x:0.86,y:0.86)
        V.stroke(path,&inset,yellow,width:0.009,opacity:0.66)
        var s=Path();s.move(to:.init(x:0.49,y:-0.28))
        s.addCurve(to:.init(x:-0.48,y:0.03),control1:.init(x:-0.17,y:-0.73),control2:.init(x:-0.83,y:-0.03))
        s.addCurve(to:.init(x:0.48,y:0.36),control1:.init(x:-0.05,y:0.20),control2:.init(x:0.87,y:0.11))
        s.addQuadCurve(to:.init(x:-0.37,y:0.53),control:.init(x:0.08,y:0.79))
        V.stroke(s,&c,yellow,width:0.054,opacity:0.79)
        if revision>=5 {
            var edge=c;edge.clip(to:path)
            V.stroke(V.line([.init(x:-0.83,y:-0.52),.init(x:0.72,y:-0.52)]),&edge,ice,width:0.005,opacity:0.54)
            // Cut-glass shoulder facets give the hope mark a restrained gold edge.
            for side:CGFloat in [-1,1] {
                V.stroke(V.line([.init(x:side*0.85,y:-0.47),.init(x:side*0.97,y:-0.16),.init(x:side*0.12,y:0.82)]),&edge,yellow,width:0.004,opacity:0.52)
            }
        }
    }
    private static func city(_ c: inout GraphicsContext, size: CGSize, revision: Int) {
        let w=size.width,h=size.height,u=min(w,h),base=h*1.04
        let heights:[CGFloat]=[0.10,0.16,0.11,0.25,0.18,0.29,0.20,0.14,0.24,0.16,0.22]
        for (i,height) in heights.enumerated() {
            let x=w*0.36+CGFloat(i)*u*0.065,y=base-u*height,bw=u*0.052
            let box=V.rect(x,y,bw,u*height)
            V.fill(box,&c,ink,opacity:revision>=3 ? 0.26:0.09)
            V.stroke(box,&c,i%3==0 ? red:blue,width:0.85,opacity:0.45)
            if revision>=3 {
                V.fill(V.rect(x+bw*0.77,y,bw*0.23,u*height),&c,i%3==0 ? red:blue,opacity:0.17)
                for row in 0..<max(2,Int(height/0.025)) {
                    for col in 0..<2 {
                        let window=V.rect(x+bw*0.19+CGFloat(col)*bw*0.45,y+u*0.012+CGFloat(row)*u*0.024,bw*0.13,u*0.006)
                        V.fill(window,&c,row%3==0 ? yellow:ice,opacity:row%3==0 ? 0.52:0.23)
                    }
                }
                V.stroke(V.line([.init(x:x+bw,y:y),.init(x:x+bw+u*0.008,y:y-u*0.009),.init(x:x+bw+u*0.008,y:base)]),&c,ice,width:0.55,opacity:0.26)
                if i%3==0 {
                    V.stroke(V.line([.init(x:x+bw*0.2,y:y),.init(x:x+bw*0.2,y:y-u*0.016),.init(x:x+bw*0.8,y:y-u*0.016),.init(x:x+bw*0.8,y:y)]),&c,yellow,width:0.7,opacity:0.42)
                }
                if revision>=5 {
                    // Sun-catching Art Deco ribs give the same skyline a second
                    // structural value plane rather than another row of boxes.
                    for rib in 0..<3 {
                        let rx=x+bw*(0.16+CGFloat(rib)*0.31)
                        V.stroke(V.line([.init(x:rx,y:y+u*0.005),.init(x:rx,y:base)]),&c,yellow,width:0.45,opacity:rib==0 ? 0.24:0.13)
                    }
                    let terrace=V.line([.init(x:x-bw*0.10,y:base-u*0.016),.init(x:x+bw*1.2,y:base-u*0.016),.init(x:x+bw*1.2,y:base)])
                    V.stroke(terrace,&c,ice,width:0.65,opacity:0.28)
                }
            }
            if i==5 {
                V.stroke(V.line([.init(x:x+bw/2,y:y),.init(x:x+bw/2,y:y-u*0.045)]),&c,yellow,width:0.9,opacity:0.47)
                V.stroke(V.ellipse(x-bw*0.14,y-u*0.067,bw*1.3,u*0.028),&c,ice,width:0.7,opacity:0.39)
            }
        }
        V.stroke(V.line([.init(x:w*0.21,y:base-u*0.008),.init(x:w*1.05,y:base-u*0.008)]),&c,red,width:1.1,opacity:0.39)
    }
    private static func drawGlobe(_ c: inout GraphicsContext, revision: Int) {
        V.stroke(V.circle(0,0,0.85),&c,ice,width:0.012,opacity:0.44)
        V.stroke(V.line([.init(x:0,y:0.85),.init(x:0,y:1.18),.init(x:-0.6,y:1.18),.init(x:0.6,y:1.18)]),&c,red,width:0.016,opacity:0.45)
        if revision>=3 {
            for width:CGFloat in [0.38,0.70] { V.stroke(V.ellipse(-width/2,-0.85,width,1.70),&c,blue,width:0.010,opacity:0.43) }
            for y:CGFloat in [-0.39,0,0.39] { V.stroke(V.ellipse(-0.82,y-0.15,1.64,0.30),&c,blue,width:0.008,opacity:0.39) }
            V.stroke(V.ellipse(-1.02,-0.18,2.04,0.36),&c,yellow,width:0.008,opacity:0.44)
        }
    }

    /// Four independently sampled motion channels. The root owns the single
    /// visibility-gated clock; this renderer owns geometry and no lifecycle.
    static func drawMotion(context: CGContext, size: CGSize, time: Double, revision: Int = 5, element: String? = nil) {
        guard size.width>0,size.height>0 else { return }
        let c=context,t=CGFloat(time),revision=min(5,max(1,revision)),u=min(size.width,size.height)
        func active(_ id:String)->Bool { element == nil || element == id }
        func circle(_ p:CGPoint,_ r:CGFloat)->CGPath { CGPath(ellipseIn:.init(x:p.x-r,y:p.y-r,width:r*2,height:r*2),transform:nil) }
        func line(_ a:CGPoint,_ b:CGPoint)->CGPath { let p=CGMutablePath();p.move(to:a);p.addLine(to:b);return p }
        func stroke(_ p:CGPath,_ color:NSColor,_ alpha:CGFloat,_ width:CGFloat) {
            c.addPath(p);c.setStrokeColor(color.withAlphaComponent(alpha).cgColor);c.setLineWidth(width);c.setLineCap(.round);c.setLineJoin(.round);c.strokePath()
        }
        let warm=NSColor(red:0.965,green:0.82,blue:0.36,alpha:1),scarlet=NSColor(red:1,green:0.46,blue:0.40,alpha:1)
        let light=NSColor(red:0.80,green:0.90,blue:1,alpha:1)
        c.saveGState();defer { c.restoreGState() }
        if active("cape-breeze") {
            c.saveGState();let anchor=motionAnchor(size:size),r=motionScale(size:size)
            c.translateBy(x:anchor.x,y:anchor.y);c.rotate(by:-17 * .pi/180);c.scaleBy(x:r,y:r)
            c.addPath(capePath().cgPath);c.clip()
            for i in 0..<min(5,revision) {
                let fold=capeFoldPath(index:i,phase:t)
                stroke(fold.cgPath,scarlet,0.43,revision>=3 ? 0.007:0.004)
                if revision>=4 { var shifted=CGAffineTransform(translationX:0.022,y:0);if let p=fold.cgPath.copy(using:&shifted) { stroke(p,light,0.13,0.002) } }
            }
            if revision>=5 {
                var hem=Path();hem.move(to:.init(x:-0.94,y:0.57));hem.addCurve(to:.init(x:0.99,y:0.84+sin(t*0.82)*0.055),control1:.init(x:-0.28,y:1.04+sin(t*0.82)*0.04),control2:.init(x:0.49,y:0.76))
                stroke(hem.cgPath,scarlet,0.57,0.006)
                var lightHem=CGAffineTransform(translationX:0,y:-0.018)
                if let p=hem.cgPath.copy(using:&lightHem) { stroke(p,light,0.16,0.0025) }
            }
            c.restoreGState()
        }
        if active("dawn-light") {
            let origin=dawnAnchor(size:size),r=dawnRadius(size:size)
            for i in 0..<revision+1 {
                let angle = -CGFloat.pi*0.72+CGFloat(i)*0.13+sin(t*0.27)*0.055
                let a=CGPoint(x:origin.x+cos(angle)*r*0.78,y:origin.y+sin(angle)*r*0.78)
                let b=CGPoint(x:origin.x+cos(angle)*r*(revision>=3 ? 2.0:1.35),y:origin.y+sin(angle)*r*(revision>=3 ? 2.0:1.35))
                stroke(line(a,b),i%2==0 ? warm:light,0.13+0.14*(sin(t*0.7+CGFloat(i))+1)/2,revision>=4 ? 1.0:0.65)
            }
            if revision>=2 {
                let arc=CGMutablePath();arc.addArc(center:origin,radius:r*(1+0.014*sin(t*0.6)),startAngle:-2.5,endAngle:-0.9,clockwise:false)
                stroke(arc,warm,0.25,0.8)
            }
            if revision>=4 {
                let sun=sunriseAnchor(size:size),sr=sunriseScale(size:size),rise=sin(t*0.36)*u*0.006
                let rim=CGMutablePath();rim.addArc(center:.init(x:sun.x,y:sun.y+rise),radius:sr,startAngle:-2.90,endAngle:-0.24,clockwise:false)
                stroke(rim,warm,0.35+0.09*sin(t*0.55),1.1)
                let halo=CGMutablePath();halo.addArc(center:.init(x:sun.x,y:sun.y+rise),radius:sr*1.045,startAngle:-2.64,endAngle:-0.50,clockwise:false)
                stroke(halo,light,0.13,0.65)
            }
            if revision>=5 {
                let a = -CGFloat.pi*0.61+sin(t*0.4)*0.09,p=CGPoint(x:origin.x+cos(a)*r*1.68,y:origin.y+sin(a)*r*1.68)
                stroke(line(.init(x:p.x-4,y:p.y),.init(x:p.x+4,y:p.y)),warm,0.55,0.8)
                stroke(line(.init(x:p.x,y:p.y-6),.init(x:p.x,y:p.y+6)),warm,0.55,0.8)
            }
        }
        if active("newsroom-orbit") {
            c.saveGState();let anchor=globeAnchor(size:size),r=globeScale(size:size)
            c.translateBy(x:anchor.x,y:anchor.y);c.rotate(by:-11 * .pi/180)
            c.addPath(circle(.zero,r*0.85));c.clip()
            let count=revision>=3 ? 3:1
            for i in 0..<count {
                let angle=t*0.28+CGFloat(i)*CGFloat.pi/3,width=max(0.02,abs(cos(angle)))*r*1.65
                let path=CGPath(ellipseIn:.init(x:-width/2,y:-r*0.85,width:width,height:r*1.70),transform:nil)
                stroke(path,i==1 ? warm:light,0.36,revision>=4 ? 0.9:0.65)
            }
            if revision>=2 { let y=sin(t*0.35)*r*0.39;stroke(CGPath(ellipseIn:.init(x:-r*0.82,y:y-r*0.11,width:r*1.64,height:r*0.22),transform:nil),light,0.25,0.6) }
            if revision>=5 { let a=t*0.38;let p=CGPoint(x:cos(a)*r*0.78,y:sin(a)*r*0.18);c.addPath(circle(p,1.8));c.setFillColor(warm.withAlphaComponent(0.8).cgColor);c.fillPath() }
            c.restoreGState()
            if revision>=3 {
                // Warm light wakes in the same inhabited windows as the static
                // skyline; the small wave belongs to the globe's city, not noise.
                let heights:[CGFloat]=[0.10,0.16,0.11,0.25,0.18,0.29,0.20,0.14,0.24,0.16,0.22]
                for i in 0..<heights.count where i%2==0 || revision>=5 {
                    let x=size.width*0.36+CGFloat(i)*u*0.065,y=size.height*1.04-u*heights[i],bw=u*0.052
                    for row in 0..<2 {
                        let wy=y+u*0.012+CGFloat(row)*u*0.024,wx=x+bw*(row==0 ? 0.19:0.64)
                        let brightness=0.12+0.30*(sin(t*0.47+CGFloat(i)*0.61+CGFloat(row)*0.8)+1)/2
                        stroke(line(.init(x:wx,y:wy),.init(x:wx+bw*0.13,y:wy)),warm,brightness,revision>=5 ? 1.05:0.8)
                    }
                }
            }
        }
        if active("rising-flight") {
            let cycle=(time/7.0).truncatingRemainder(dividingBy:1),progress=CGFloat(cycle<0 ? cycle+1:cycle)
            let lanes=revision>=4 ? 2:1
            for lane in 0..<lanes {
                let position=(progress+CGFloat(lane)*0.42).truncatingRemainder(dividingBy:1),trail=CGMutablePath()
                // Both ends fade with zero slope. The rising passage wraps
                // only while invisible, including the second offset lane.
                let edge=min(1,max(0,min(position/0.12,(1-position)/0.18)))
                let visibility=edge*edge*(3-2*edge)
                let count=revision>=3 ? 18:8
                for i in 0...count {
                    let q=max(0,position-CGFloat(count-i)*(revision>=3 ? 0.008:0.005)),p=flightPoint(progress:q,size:size)
                    if i==0 { trail.move(to:p) } else { trail.addLine(to:p) }
                }
                stroke(trail,lane==0 ? scarlet:warm,0.66*visibility,revision>=3 ? 1.7:1.1)
                if revision>=2 { let p=flightPoint(progress:position,size:size);c.addPath(circle(p,revision>=5 ? 2.4:1.6));c.setFillColor(warm.withAlphaComponent(0.85*visibility).cgColor);c.fillPath() }
                if revision>=5 {
                    c.saveGState();c.translateBy(x:0,y:u*0.008);stroke(trail,light,0.30*visibility,0.6);c.restoreGState()
                    // A small flying hope mark is symbolic light, with no figure.
                    // It shares the trace's zero-slope fade at both cycle ends.
                    if lane==0 {
                        let p=flightPoint(progress:position,size:size),previous=flightPoint(progress:max(0,position-0.006),size:size)
                        let angle=atan2(p.y-previous.y,p.x-previous.x)+CGFloat.pi/2
                        let mark=CGMutablePath();mark.addLines(between:[.init(x:-0.82,y:-0.48),.init(x:0.82,y:-0.48),.init(x:1,y:-0.12),.init(x:0,y:0.95),.init(x:-1,y:-0.12)]);mark.closeSubpath()
                        c.saveGState();c.translateBy(x:p.x,y:p.y);c.rotate(by:angle);let scale=u*0.011;c.scaleBy(x:scale,y:scale)
                        c.addPath(mark);c.setFillColor(NSColor(red:0.94,green:0.17,blue:0.23,alpha:0.42*visibility).cgColor);c.fillPath()
                        stroke(mark,warm,0.80*visibility,0.09)
                        let glint=CGMutablePath();glint.move(to:.init(x:0.41,y:-0.22));glint.addCurve(to:.init(x:-0.39,y:0.04),control1:.init(x:-0.12,y:-0.51),control2:.init(x:-0.62,y:-0.07));glint.addCurve(to:.init(x:0.31,y:0.25),control1:.init(x:-0.09,y:0.14),control2:.init(x:0.60,y:0.09));glint.addQuadCurve(to:.init(x:-0.26,y:0.44),control:.init(x:0.08,y:0.50))
                        stroke(glint,warm,0.78*visibility,0.075)
                        c.restoreGState()
                    }
                }
            }
        }
    }
}
