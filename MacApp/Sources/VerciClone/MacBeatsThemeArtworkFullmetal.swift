import AppKit
import SwiftUI

/// Large engineered line art restored from the1.21 composition. The sigil is
/// intentionally cropped by the right edge; hand, chain and watch share a scene.
enum BeatsFullmetalArtwork {
    private typealias V=BeatsArtworkVector
    private static let gold=V.rgb(0xFFE16C),light=V.rgb(0xFFF2B9),steel=V.rgb(0xC1CDD5),dark=V.rgb(0x29131E),red=V.rgb(0xC3484D)
    static func motionAnchor(size:CGSize)->CGPoint{.init(x:size.width*0.84,y:size.height*0.33)}
    static func motionScale(size:CGSize)->CGFloat{min(size.width,size.height)*0.32}
    static func motifBounds(size:CGSize,direction:BeatsThemeArtDirection)->[CGRect]{
        let r=motionScale(size:size),c=motionAnchor(size:size),u=min(size.width,size.height)
        return [.init(x:c.x-r,y:c.y-r,width:r*2,height:r*2),.init(x:size.width*0.13-u*0.25,y:size.height*0.71-u*0.30,width:u*0.50,height:u*0.57),.init(x:size.width*0.78-u*0.22,y:size.height*0.98-u*0.25,width:u*0.44,height:u*0.48)]
    }
    static func drawShowcase(context:inout GraphicsContext,size:CGSize,direction:BeatsThemeArtDirection){draw(context:&context,size:size,direction:direction)}
    static func draw(context:inout GraphicsContext,size:CGSize,direction d:BeatsThemeArtDirection){
        guard size.width>0,size.height>0 else{return}
        let u=min(size.width,size.height),r=motionScale(size:size)
        var sigil=context;sigil.translateBy(x:motionAnchor(size:size).x,y:motionAnchor(size:size).y);sigil.scaleBy(x:r,y:r)
        circle(&sigil,d.revision)
        var hand=V.place(context,size:size,center:.init(x:0.13,y:0.71),radius:u*0.22,rotation:-12)
        gauntlet(&hand,d.revision)
        var clock=V.place(context,size:size,center:.init(x:0.78,y:0.98),radius:u*0.21,rotation:-9)
        watch(&clock,d.revision)
        chain(&context,size:size,revision:d.revision)
        V.stroke(V.line([.init(x:0,y:size.height*0.95),.init(x:size.width,y:size.height*0.91)]),&context,gold,width:0.8,opacity:0.18)
        if d.revision>=3 {
            // The bench datum meets both wrist and watch; the second receding
            // line makes the circle read as an etched laboratory environment.
            V.stroke(V.line([.init(x:size.width*0.31,y:size.height),.init(x:size.width*0.80,y:size.height*0.48)]),&context,steel,width:0.6,opacity:0.11)
        }
        if d.revision>=5 {
            // Sparse calibration details belong to the laboratory's shared
            // coordinate system, not the generic crosses used in1.21.
            for i in 0..<7{let x=size.width*(0.04+CGFloat(i)*0.13),y=size.height*0.947-CGFloat(i)*0.7;V.stroke(V.line([.init(x:x,y:y),.init(x:x,y:y-5)]),&context,gold,width:0.7,opacity:0.22)}
        }
    }
    private static func circle(_ c:inout GraphicsContext,_ revision:Int){
        for r:CGFloat in [1,0.91,0.77]{V.stroke(V.circle(0,0,r),&c,gold,width:r==1 ? 0.009:0.004,opacity:r==1 ? 0.45:0.29)}
        for offset:CGFloat in [0,CGFloat.pi]{let pts=(0..<3).map{i->CGPoint in let a=CGFloat(i)*CGFloat.pi*2/3-CGFloat.pi/2+offset;return .init(x:cos(a)*0.80,y:sin(a)*0.80)};V.stroke(V.polygon(pts),&c,gold,width:0.005,opacity:0.29)}
        for i in 0..<24{let a=CGFloat(i)*CGFloat.pi/12;V.stroke(V.line([.init(x:cos(a)*0.93,y:sin(a)*0.93),.init(x:cos(a)*0.985,y:sin(a)*0.985)]),&c,gold,width:0.005,opacity:0.34)}
        if revision>=2 {
            V.stroke(V.circle(0,0,0.55),&c,light,width:0.003,opacity:0.20)
            for i in 0..<48{let a=CGFloat(i)*CGFloat.pi/24,r:CGFloat=i%4==0 ? 0.92:0.955;V.stroke(V.line([.init(x:cos(a)*r,y:sin(a)*r),.init(x:cos(a)*0.985,y:sin(a)*0.985)]),&c,gold,width:i%4==0 ? 0.006:0.0027,opacity:i%4==0 ? 0.46:0.30)}
            for i in 0..<6{let a=CGFloat(i)*CGFloat.pi/3;V.stroke(V.circle(cos(a)*0.79,sin(a)*0.79,0.047),&c,light,width:0.003,opacity:0.37)}
        }
        if revision>=4 {
            var band=V.circle(0,0,1);band.addPath(V.circle(0,0,0.91))
            c.fill(band,with:.linearGradient(.init(colors:[light.opacity(0.08),gold.opacity(0.02),dark.opacity(0.07)]),startPoint:.init(x:-1,y:-1),endPoint:.init(x:1,y:1)),style:.init(eoFill:true))
            var arc=Path();arc.addArc(center:.zero,radius:0.998,startAngle:.degrees(128),endAngle:.degrees(232),clockwise:false);V.stroke(arc,&c,light,width:0.004,opacity:0.44)
        }
        if revision>=5 {
            for i in 0..<12{var glyph=c;glyph.rotate(by:.degrees(Double(i)*30));V.stroke(V.line([.init(x:-0.018,y:-0.855),.init(x:-0.018,y:-0.820),.init(x:0.018,y:-0.820),.init(x:0.018,y:-0.842)]),&glyph,light,width:0.0028,opacity:0.34);V.stroke(V.line([.init(x:-0.025,y:-0.866),.init(x:0.026,y:-0.866)]),&glyph,gold,width:0.0025,opacity:0.32)}
            V.stroke(V.circle(0,0,0.725),&c,gold,width:0.0022,opacity:0.18,dash:[0.009,0.018])
        }
    }
    private static func gauntlet(_ c:inout GraphicsContext,_ revision:Int){
        let palm=V.polygon([.init(x:-0.50,y:0.45),.init(x:-0.66,y:0.02),.init(x:-0.58,y:-0.56),.init(x:-0.20,y:-0.72),.init(x:0.50,y:-0.55),.init(x:0.60,y:-0.03),.init(x:0.36,y:0.47)])
        let wrist=V.polygon([.init(x:-0.50,y:0.38),.init(x:0.37,y:0.40),.init(x:0.48,y:1.07),.init(x:-0.59,y:1.07)])
        let thumb=V.polygon([.init(x:-0.56,y:-0.06),.init(x:-0.96,y:-0.45),.init(x:-1.11,y:-0.24),.init(x:-0.66,y:0.36),.init(x:-0.46,y:0.30)])
        for shape in [palm,wrist,thumb]{if revision>=4{c.fill(shape,with:.linearGradient(.init(colors:[steel.opacity(0.12),red.opacity(0.04),dark.opacity(0.10)]),startPoint:.init(x:-1,y:-1),endPoint:.init(x:1,y:1)))};V.stroke(shape,&c,steel,width:0.010,opacity:0.38)}
        V.stroke(V.rect(-0.37,0.11,0.71,0.24,corner:0.035),&c,steel,width:0.005,opacity:0.28)
        for (i,x) in [CGFloat(-0.34),-0.07,0.20,0.46].enumerated(){let tip:CGFloat=[-1.09,-1.27,-1.20,-1.01][i],w:CGFloat=i==3 ? 0.19:0.23;let finger=V.rect(x-w/2,tip,w,-tip-0.12,corner:0.047);V.stroke(finger,&c,steel,width:0.010,opacity:0.40)
            if revision>=2{for y in [tip+0.27,tip+0.57,-0.20]{V.stroke(V.line([.init(x:x-w*0.42,y:y),.init(x:x+w*0.42,y:y+0.025)]),&c,steel,width:0.006,opacity:0.32)};V.stroke(V.circle(x,-0.12,0.075),&c,gold,width:0.007,opacity:0.42)}
            if revision>=4{V.stroke(V.line([.init(x:x-w*0.25,y:tip+0.08),.init(x:x-w*0.25,y:-0.25)]),&c,light,width:0.006,opacity:0.34)}
        }
        if revision>=2{V.stroke(V.polygon([.init(x:-0.37,y:0.06),.init(x:0.31,y:0.07),.init(x:0.33,y:0.35),.init(x:-0.40,y:0.31)]),&c,steel,width:0.007,opacity:0.35);V.stroke(V.line([.init(x:-0.51,y:0.70),.init(x:0.43,y:0.71)]),&c,steel,width:0.008,opacity:0.39);V.stroke(V.circle(0,0.72,0.105),&c,gold,width:0.008,opacity:0.38)}
        if revision>=5{for x:CGFloat in [-0.40,0.30]{for y:CGFloat in [0.47,0.97]{V.fill(V.circle(x,y,0.019),&c,light,opacity:0.55)}};V.stroke(V.line([.init(x:-0.44,y:1.00),.init(x:0.36,y:1.00)]),&c,light,width:0.003,opacity:0.38)}
    }
    private static func watch(_ c:inout GraphicsContext,_ revision:Int){
        for r:CGFloat in [0.90,0.83,0.69]{V.stroke(V.circle(0,0.08,r),&c,r==0.90 ? gold:steel,width:r==0.90 ? 0.010:0.005,opacity:0.36)}
        V.stroke(V.circle(0,-0.99,0.15),&c,gold,width:0.012,opacity:0.37);V.stroke(V.rect(-0.11,-0.87,0.22,0.15,corner:0.035),&c,steel,width:0.007,opacity:0.37)
        V.stroke(V.line([.init(x:-0.38,y:0.12),.init(x:0,y:0.08),.init(x:0.28,y:-0.38)]),&c,steel,width:0.007,opacity:0.34)
        if revision>=2{for i in 0..<12{let a=CGFloat(i)*CGFloat.pi/6;V.stroke(V.line([.init(x:cos(a)*0.58,y:0.08+sin(a)*0.58),.init(x:cos(a)*0.66,y:0.08+sin(a)*0.66)]),&c,steel,width:i%3==0 ? 0.011:0.005,opacity:0.42)};V.stroke(V.line([.init(x:-0.38,y:0.12),.init(x:0,y:0.08),.init(x:0.28,y:-0.38)]),&c,light,width:0.012,opacity:0.45);V.stroke(V.circle(0,0.08,0.037),&c,gold,width:0.009,opacity:0.5)}
        if revision>=4{c.fill(V.circle(0,0.08,0.82),with:.linearGradient(.init(colors:[steel.opacity(0.07),dark.opacity(0.01),steel.opacity(0.03)]),startPoint:.init(x:-1,y:-1),endPoint:.init(x:1,y:1)))}
        if revision>=5{for i in 0..<60 where i%5 != 0{let a=CGFloat(i)*CGFloat.pi/30;V.stroke(V.line([.init(x:cos(a)*0.64,y:0.08+sin(a)*0.64),.init(x:cos(a)*0.67,y:0.08+sin(a)*0.67)]),&c,gold,width:0.0025,opacity:0.30)}}
    }
    private static func chain(_ c:inout GraphicsContext,size:CGSize,revision:Int){
        let u=min(size.width,size.height),start=CGPoint(x:size.width*0.20,y:size.height*0.86),end=CGPoint(x:size.width*0.77,y:size.height*0.77)
        if revision<3{var drape=Path();drape.move(to:start);drape.addQuadCurve(to:end,control:.init(x:(start.x+end.x)/2,y:max(start.y,end.y)+u*0.13));V.stroke(drape,&c,steel,width:1.1,opacity:0.23);return}
        let count=max(24,min(70,Int(hypot(end.x-start.x,end.y-start.y)/(u*0.018))))
        for i in 0...count{let t=CGFloat(i)/CGFloat(count),x=start.x+(end.x-start.x)*t,y=start.y+(end.y-start.y)*t+sin(t*CGFloat.pi)*u*0.10;var link=c;link.translateBy(x:x,y:y);link.rotate(by:.radians(atan2(end.y-start.y+cos(t*CGFloat.pi)*u*0.10*CGFloat.pi,end.x-start.x)));let r=u*0.012;V.stroke(V.ellipse(-r,-r*(i%2==0 ? 0.50:0.25),r*2,r*(i%2==0 ? 1.0:0.5)),&link,steel,width:0.9,opacity:0.31)}
    }


    /// Independent mechanisms share the existing sigil, watch, chain and steel
    /// geometry. One caller-owned presentation clock drives every channel.
    static let motionElements = ["sigil-charge", "watch-hands", "chain-metal-glint", "triangle-current"]
    static let motionRevisionNames = [
        "Registered mechanisms and single charge",
        "Trailed charge and watch counterweight",
        "Paired alchemy and connected steel light",
        "Calibrated rune sequence and material response",
        "Coordinated transmutation cadence and precise light"
    ]
    static func drawMotion(context c: CGContext, size: CGSize, time: Double,
                           revision: Int = 5, element: String? = nil) {
        guard size.width > 0, size.height > 0, time.isFinite else { return }
        let rev = min(5,max(1,revision)), t = CGFloat(max(0,time)), stage = CGFloat(rev-1)/4
        let w = size.width, h = size.height, u = min(w,h)
        func color(_ hex: UInt32, _ alpha: CGFloat) -> CGColor {
            CGColor(srgbRed:CGFloat((hex >> 16) & 255)/255,
                    green:CGFloat((hex >> 8) & 255)/255,
                    blue:CGFloat(hex & 255)/255,alpha:min(1,max(0,alpha)))
        }
        func stroke(_ path: CGPath, _ ink: UInt32, _ alpha: CGFloat, _ width: CGFloat) {
            c.addPath(path); c.setStrokeColor(color(ink,alpha)); c.setLineWidth(width); c.strokePath()
        }
        func circle(_ q: CGPoint, _ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn:.init(x:q.x-radius,y:q.y-radius,width:radius*2,height:radius*2),transform:nil)
        }
        func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
            let p=CGMutablePath();p.move(to:a);p.addLine(to:b);return p
        }
        func polygon(_ points:[CGPoint]) -> CGPath {
            let p=CGMutablePath();p.addLines(between:points);p.closeSubpath();return p
        }
        func fill(_ path:CGPath,_ ink:UInt32,_ alpha:CGFloat) {
            c.addPath(path);c.setFillColor(color(ink,alpha));c.fillPath()
        }
        func layer(_ body:()->Void) {c.saveGState();body();c.restoreGState()}
        c.saveGState();defer{c.restoreGState()}
        c.setLineCap(.round);c.setLineJoin(.round)

        if element == nil || element == "sigil-charge" {
            layer {
                let center=motionAnchor(size:size),radius=motionScale(size:size)
                c.translateBy(x:center.x,y:center.y);c.scaleBy(x:radius,y:radius)
                let angle=t*(0.16-stage*0.05)+2.40,span:CGFloat=0.19+stage*0.31
                let tail=CGMutablePath();tail.addArc(center:.zero,radius:0.91,startAngle:angle-span,endAngle:angle,clockwise:false)
                stroke(tail,0xFFE16C,0.27+stage*0.17,0.004+stage*0.0015)
                fill(circle(.init(x:cos(angle)*0.91,y:sin(angle)*0.91),0.006+stage*0.004),0xFFF2B9,0.65)
                if rev >= 2 {
                    let wake=CGMutablePath();wake.addArc(center:.zero,radius:0.91,startAngle:angle-span*1.8,endAngle:angle-span,clockwise:false)
                    stroke(wake,0xC3484D,0.09+stage*0.08,0.005)
                }
                if rev >= 3 {
                    let counter=CGMutablePath(),a = -angle+2.4
                    counter.addArc(center:.zero,radius:0.77,startAngle:a-0.22,endAngle:a,clockwise:false)
                    stroke(counter,0xFFF2B9,0.21+stage*0.10,0.003)
                }
                if rev >= 4 {
                    // Existing radial calibration marks illuminate in place.
                    for i in 0..<24 {
                        let a=CGFloat(i)*CGFloat.pi/12
                        let delta=atan2(sin(a-angle),cos(a-angle)),gain=exp(-pow(delta/0.23,2))
                        stroke(line(.init(x:cos(a)*0.93,y:sin(a)*0.93),.init(x:cos(a)*0.985,y:sin(a)*0.985)),
                               0xFFF2B9,gain*(0.22+stage*0.18),0.0035)
                    }
                }
            }
        }

        if element == nil || element == "watch-hands" {
            layer {
                // Includes the static watch's -9-degree placement and .08 dial offset.
                c.translateBy(x:w*0.78,y:h*0.98);c.rotate(by:-9 * .pi/180)
                c.scaleBy(x:u*0.21,y:u*0.21);c.translateBy(x:0,y:0.08)
                let second=t*(0.84-stage*0.23)-CGFloat.pi/2
                let minute=t*(0.035-stage*0.013)-1.03
                let secondEnd=CGPoint(x:cos(second)*0.61,y:sin(second)*0.61)
                stroke(line(.zero,secondEnd),0xFFE16C,0.35+stage*0.19,0.005+stage*0.0015)
                if rev >= 2 {
                    stroke(line(.zero,.init(x:-cos(second)*0.13,y:-sin(second)*0.13)),0xC1CDD5,0.36,0.005)
                    fill(circle(.init(x:-cos(second)*0.11,y:-sin(second)*0.11),0.018),0xC1CDD5,0.23)
                }
                if rev >= 3 {
                    stroke(line(.zero,.init(x:cos(minute)*0.43,y:sin(minute)*0.43)),0xFFF2B9,0.36,0.009)
                }
                fill(circle(.zero,0.020+stage*0.006),0xFFE16C,0.44+stage*0.17)
                if rev >= 4 {
                    fill(circle(secondEnd,0.011),0xFFF2B9,0.61)
                    let glint=CGMutablePath();glint.addArc(center:.zero,radius:0.69,
                        startAngle:second-0.055,endAngle:second+0.055,clockwise:false)
                    stroke(glint,0xFFF2B9,0.22+stage*0.12,0.003)
                }
            }
        }

        if element == nil || element == "chain-metal-glint" {
            let start=CGPoint(x:w*0.20,y:h*0.86),end=CGPoint(x:w*0.77,y:h*0.77)
            let count=max(24,min(70,Int(hypot(end.x-start.x,end.y-start.y)/(u*0.018))))
            let progress=0.5+0.46*sin(t*(0.34-stage*0.11)-0.9)
            let falloff:CGFloat=0.045+stage*0.015
            for i in 0...count {
                let q=CGFloat(i)/CGFloat(count),gain=exp(-pow((q-progress)/falloff,2))
                guard gain > 0.007 else {continue}
                let x=start.x+(end.x-start.x)*q,y=start.y+(end.y-start.y)*q+sin(q * .pi)*u*0.10
                layer {
                    c.translateBy(x:x,y:y)
                    c.rotate(by:atan2(end.y-start.y+cos(q * .pi)*u*0.10 * .pi,end.x-start.x))
                    let r=u*0.012,height=r*(i%2==0 ? 1:0.5)
                    let link=CGPath(ellipseIn:.init(x:-r,y:-height/2,width:r*2,height:height),transform:nil)
                    stroke(link,0xFFF2B9,gain*(0.22+stage*0.19),0.7+stage*0.20)
                    if rev >= 4 {
                        stroke(line(.init(x:-r*0.5,y:-height*0.35),.init(x:r*0.3,y:-height*0.35)),
                               0xC1CDD5,gain*0.30,0.45)
                    }
                }
            }
            if rev >= 3 {
                layer {
                    // Reflected light clips to the exact steel gauntlet planes.
                    c.translateBy(x:w*0.13,y:h*0.71);c.rotate(by:-12 * .pi/180);c.scaleBy(x:u*0.22,y:u*0.22)
                    let metal=CGMutablePath()
                    metal.addPath(polygon([.init(x:-0.50,y:0.45),.init(x:-0.66,y:0.02),.init(x:-0.58,y:-0.56),.init(x:-0.20,y:-0.72),.init(x:0.50,y:-0.55),.init(x:0.60,y:-0.03),.init(x:0.36,y:0.47)]))
                    metal.addPath(polygon([.init(x:-0.50,y:0.38),.init(x:0.37,y:0.40),.init(x:0.48,y:1.07),.init(x:-0.59,y:1.07)]))
                    metal.addPath(polygon([.init(x:-0.56,y:-0.06),.init(x:-0.96,y:-0.45),.init(x:-1.11,y:-0.24),.init(x:-0.66,y:0.36),.init(x:-0.46,y:0.30)]))
                    for (i,x) in [CGFloat(-0.34),-0.07,0.20,0.46].enumerated() {
                        let tip:CGFloat=[-1.09,-1.27,-1.20,-1.01][i],width:CGFloat=i==3 ? 0.19:0.23
                        metal.addPath(CGPath(roundedRect:.init(x:x-width/2,y:tip,width:width,height:-tip-0.12),cornerWidth:0.047,cornerHeight:0.047,transform:nil))
                    }
                    c.addPath(metal);c.clip()
                    let x=sin(t*(0.30-stage*0.04))*0.70-0.15
                    if let sheen=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                        colors:[color(0xC1CDD5,0),color(0xFFF2B9,0.07+stage*0.06),color(0xC1CDD5,0)] as CFArray,
                        locations:[0,0.5,1]) {
                        c.drawLinearGradient(sheen,start:.init(x:x-0.25,y:-1.4),end:.init(x:x+0.28,y:1.2),options:[])
                    }
                }
            }
        }

        if element == nil || element == "triangle-current" {
            layer {
                let center=motionAnchor(size:size),radius=motionScale(size:size)
                c.translateBy(x:center.x,y:center.y);c.scaleBy(x:radius,y:radius)
                func point(_ progress:CGFloat,_ offset:CGFloat)->CGPoint {
                    let wrapped=(progress+1).truncatingRemainder(dividingBy:1),position=wrapped*3
                    let side=Int(position),fraction=position-CGFloat(side)
                    let eased=(1-cos(fraction * .pi))/2
                    let q=fraction*(1-stage)+eased*stage
                    let a=CGFloat(side)*CGFloat.pi*2/3-CGFloat.pi/2+offset
                    let b=CGFloat(side+1)*CGFloat.pi*2/3-CGFloat.pi/2+offset
                    return .init(x:(cos(a)*(1-q)+cos(b)*q)*0.80,
                                 y:(sin(a)*(1-q)+sin(b)*q)*0.80)
                }
                let progress=(t*(0.14-stage*0.045)+0.08).truncatingRemainder(dividingBy:1)
                let passes=rev>=3 ? 2:1
                for pass in 0..<passes {
                    let offset=CGFloat(pass) * .pi
                    let q=pass==0 ? progress:1-progress
                    if rev >= 2 {
                        let count=8+rev*2,span:CGFloat=0.032+stage*0.034
                        for i in 0..<count {
                            let a=q-span+CGFloat(i)/CGFloat(count)*span,b=a+span/CGFloat(count)
                            stroke(line(point(a,offset),point(b,offset)),pass==0 ? 0xFFE16C:0xC1CDD5,
                                   (0.015+CGFloat(i)/CGFloat(count)*0.31)*(pass==0 ? 1:0.65),0.003)
                        }
                    }
                    let head=point(q,offset)
                    fill(circle(head,0.007+stage*0.004),pass==0 ? 0xFFF2B9:0xFFE16C,pass==0 ? 0.70:0.43)
                    if rev >= 4 {stroke(circle(head,0.023),0xFFE16C,0.13+stage*0.04,0.0025)}
                }
            }
        }
    }
}
