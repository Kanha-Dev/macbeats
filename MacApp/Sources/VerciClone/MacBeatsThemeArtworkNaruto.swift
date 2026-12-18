import AppKit
import SwiftUI

/// The accepted 1.21 six-part chakra mural returns: fox, spectral armor, seal,
/// kunai, shuriken and wind. Rich orange material is drawn inside that same
/// authored silhouette instead of replacing it with the 1.23 caramel mask.
enum BeatsNarutoArtwork {
    private typealias V=BeatsArtworkVector
    // Fixed theme drawing inks keep vector Canvas work independent of UI actors.
    private static func ink(_ hex: UInt32) -> Color {
        Color(nsColor: NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
    }
    private enum Motif { case fox, armor, seal, kunai, shuriken, wind }
    private static let composition: [(CGFloat,CGFloat,CGFloat,Double)] = [
        (0.85,0.27,0.30,-4),(0.14,0.64,0.19,4),(0.70,0.88,0.23,-7),
        (0.93,0.65,0.12,19),(0.31,0.15,0.10,-17),(0.31,0.95,0.16,3)
    ]
    private static let motifs: [Motif] = [.fox,.armor,.seal,.kunai,.shuriken,.wind]
    private static func restoredPass(_ direction: BeatsThemeArtDirection) -> Int { [9,12,15,18,20][direction.revision-1] }
    static func shurikenAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.31,y:size.height*0.15) }
    static func shurikenScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.10 }
    static func motionAnchor(size: CGSize) -> CGPoint { shurikenAnchor(size:size) }
    static func motionScale(size: CGSize) -> CGFloat { shurikenScale(size:size) }
    static func foxAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.85,y:size.height*0.33) }
    static func foxScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.30 }
    static func motifBounds(size: CGSize,direction: BeatsThemeArtDirection) -> [CGRect] {
        let unit=min(size.width,size.height),pass=restoredPass(direction)
        let envelopes:[CGRect] = [
            .init(x:-1.2,y:-1.2,width:2.4,height:2.4),
            .init(x:-1.17,y:-1.20,width:2.34,height:2.40),
            .init(x:-0.8,y:-0.8,width:1.90,height:1.60),
            .init(x:-0.33,y:-1.0,width:0.66,height:2.20),
            .init(x:-1,y:-1,width:2,height:2),
            .init(x:-1.1,y:-1.2,width:2.2,height:2.4)
        ]
        return composition.enumerated().map { index,p in
            let radius=max(14,unit*p.2),q=envelopes[index].applying(.init(rotationAngle:p.3 * .pi/180)),y=p.1+(pass>=19 && index==0 ? 0.06:0)
            return .init(x:size.width*p.0+q.minX*radius,y:size.height*y+q.minY*radius,width:q.width*radius,height:q.height*radius)
        }
    }
    static func drawShowcase(context: inout GraphicsContext,size: CGSize,direction: BeatsThemeArtDirection) { draw(context:&context,size:size,direction:direction) }
    static func draw(context: inout GraphicsContext,size: CGSize,direction: BeatsThemeArtDirection) {
        guard size.width>0,size.height>0 else { return }
        let pass=restoredPass(direction),unit=min(size.width,size.height)
        let accent=ink(0xFFB364),secondary=ink(0xD2B9EF),text=ink(0xFFF2DE)
        for index in motifs.indices {
            let p=composition[index],ink=index%3==2 && pass>=13 ? text:index%2==0 ? accent:secondary
            var local=context
            local.translateBy(x:size.width*p.0,y:size.height*(p.1+(pass>=19 && index==0 ? 0.06:0)))
            local.rotate(by:.degrees(p.3));let radius=max(14,unit*p.2);local.scaleBy(x:radius,y:radius)
            if direction.revision>=3 { material(motifs[index],in:&local,accent:accent,secondary:secondary,revision:direction.revision) }
            draw(motifs[index],in:&local,ink:ink,opacity:pass>=20 ? 0.34:pass>=10 ? 0.30:0.24,detail:pass>=9)
            if pass>=12 { interior(motifs[index],in:&local,ink:ink,pass:pass) }
        }
        var texture=Path()
        for i in 0..<90 {let x=CGFloat((i*179+37)%997)/997*size.width,y=CGFloat((i*263+91)%991)/991*size.height,r:CGFloat=0.8;texture.addEllipse(in:.init(x:x,y:y,width:r*2,height:r*2))}
        context.fill(texture,with:.color(secondary.opacity(0.10)))
        if pass>=11 {connectors(in:&context,size:size,ink:accent,secondary:secondary,pass:pass)}
        var stitch=Path()
        for i in 0..<12 {let x=CGFloat(i+1)/13*size.width,y=size.height*(i%2==0 ? 0.37:0.75);stitch.move(to:.init(x:x-3,y:y));stitch.addLine(to:.init(x:x+3,y:y));stitch.move(to:.init(x:x,y:y-3));stitch.addLine(to:.init(x:x,y:y+3))}
        context.stroke(stitch,with:.color(accent.opacity(0.15)),lineWidth:0.8)
    }
    /// Material follows the archived tail and helmet contours. Light facets,
    /// ink notches and narrow rim strokes keep the orange mural dimensional.
    private static func material(_ motif: Motif,in c: inout GraphicsContext,accent: Color,secondary: Color,revision: Int) {
        let ink=V.rgb(0x100907),warm=V.rgb(0xF76722),light=V.rgb(0xFFD2A0)
        if motif == .fox {
            for i in 0..<9 {
                let a=CGFloat(i)*CGFloat.pi/8-CGFloat.pi,x=cos(a),y=sin(a)
                var tail=Path();tail.move(to:.init(x:x*0.22,y:y*0.22+0.35))
                tail.addCurve(to:.init(x:x*1.16,y:y*1.14),control1:.init(x:x*0.42-y*0.25,y:y*0.42+x*0.25),control2:.init(x:x*0.8-y*0.16,y:y*0.8+x*0.16))
                tail.addQuadCurve(to:.init(x:x*0.30,y:y*0.3+0.35),control:.init(x:x*0.95+y*0.3,y:y*0.95-x*0.3));tail.closeSubpath()
                c.fill(tail,with:.linearGradient(.init(colors:[ink.opacity(0.24),warm.opacity(i%2==0 ? 0.12:0.05),accent.opacity(0.02)]),startPoint:.init(x:0,y:0.35),endPoint:.init(x:x*1.16,y:y*1.14)))
                if revision>=4 {
                    var fold=Path();fold.move(to:.init(x:x*0.25,y:y*0.25+0.32))
                    fold.addCurve(to:.init(x:x*1.06,y:y*1.04),control1:.init(x:x*0.45-y*0.17,y:y*0.45+x*0.17),control2:.init(x:x*0.78-y*0.13,y:y*0.78+x*0.13))
                    V.stroke(fold,&c,light,width:0.004,opacity:i%2==0 ? 0.27:0.12)
                }
            }
            let head=V.polygon([.init(x:-0.49,y:0.25),.init(x:-0.46,y:-0.29),.init(x:-0.15,y:-0.05),.init(x:0.15,y:-0.05),.init(x:0.46,y:-0.29),.init(x:0.49,y:0.25),.init(x:0.2,y:0.59),.init(x:0,y:0.73),.init(x:-0.2,y:0.59)])
            c.fill(head,with:.linearGradient(.init(colors:[warm.opacity(0.20),ink.opacity(0.44)]),startPoint:.init(x:0,y:-0.3),endPoint:.init(x:0,y:0.75)))
            if revision>=4 {
                for side:CGFloat in [-1,1] {
                    V.fill(V.polygon([.init(x:side*0.45,y:-0.23),.init(x:side*0.22,y:-0.03),.init(x:side*0.31,y:0.12)]),&c,ink,opacity:0.54)
                    V.stroke(V.line([.init(x:side*0.33,y:0.235),.init(x:side*0.17,y:0.28)]),&c,light,width:0.009,opacity:0.66)
                    V.fill(V.polygon([.init(x:side*0.10,y:0.36),.init(x:side*0.30,y:0.40),.init(x:side*0.15,y:0.61),.init(x:0,y:0.60)]),&c,warm,opacity:0.18)
                }
            }
            if revision>=5 {
                var snarl=Path();snarl.move(to:.init(x:-0.15,y:0.58));snarl.addQuadCurve(to:.init(x:0.15,y:0.58),control:.init(x:0,y:0.73));V.stroke(snarl,&c,light,width:0.006,opacity:0.35)
                for side:CGFloat in [-1,1] {V.fill(V.polygon([.init(x:side*0.09,y:0.61),.init(x:side*0.14,y:0.60),.init(x:side*0.11,y:0.68)]),&c,light,opacity:0.40)}
            }
        } else if motif == .armor {
            let helmet=V.polygon([.init(x:-0.4,y:-0.8),.init(x:-0.65,y:-0.44),.init(x:-0.56,y:0.12),.init(x:0,y:0.37),.init(x:0.56,y:0.12),.init(x:0.65,y:-0.44),.init(x:0.4,y:-0.8)])
            c.fill(helmet,with:.linearGradient(.init(colors:[secondary.opacity(0.09),ink.opacity(0.30)]),startPoint:.init(x:-0.65,y:-0.8),endPoint:.init(x:0.65,y:0.4)))
            if revision>=4 {for side:CGFloat in [-1,1] {V.fill(V.polygon([.init(x:side*0.35,y:0.2),.init(x:side*0.9,y:0.1),.init(x:side*1.1,y:0.6),.init(x:side*0.55,y:0.72)]),&c,secondary,opacity:0.055)}}
            if revision>=5 {for side:CGFloat in [-1,1] {V.stroke(V.line([.init(x:side*0.39,y:-0.33),.init(x:side*0.12,y:-0.23)]),&c,light,width:0.010,opacity:0.41)}}
        } else if motif == .kunai && revision>=4 {
            V.fill(V.polygon([.init(x:0,y:-1),.init(x:-0.33,y:0),.init(x:0,y:0.23)]),&c,light,opacity:0.10)
            V.fill(V.polygon([.init(x:0,y:-1),.init(x:0.33,y:0),.init(x:0,y:0.23)]),&c,ink,opacity:0.35)
        }
    }
    private static func interior(_ motif: Motif,in c: inout GraphicsContext,ink: Color,pass: Int) {
        // Authored contours replace 1.21's generic rectangles and curved hatch
        // plates, while its actual Naruto silhouettes and positions stay intact.
        switch motif {
        case .fox:
            for side:CGFloat in [-1,1] {
                V.stroke(V.line([.init(x:side*0.14,y:0.36),.init(x:side*0.20,y:0.49),.init(x:side*0.09,y:0.62)]),&c,ink,width:0.006,opacity:0.20)
                if pass>=15 {V.stroke(V.line([.init(x:side*0.42,y:-0.22),.init(x:side*0.36,y:0.05)]),&c,ink,width:0.007,opacity:0.16)}
            }
        case .armor:
            for side:CGFloat in [-1,1] {
                let jaw=V.line([.init(x:side*0.50,y:-0.43),.init(x:side*0.38,y:0.03),.init(x:0,y:0.25)])
                V.stroke(jaw,&c,ink,width:0.006,opacity:0.18)
                if pass>=15 {
                    for row in 0..<3 {let y=CGFloat(row)*0.13+0.30;V.stroke(V.line([.init(x:side*0.56,y:y),.init(x:side*0.86,y:y-0.06)]),&c,ink,width:0.005,opacity:0.16)}
                    V.stroke(V.line([.init(x:side*0.07,y:0.39),.init(x:side*0.27,y:0.49),.init(x:side*0.09,y:0.62)]),&c,ink,width:0.005,opacity:0.17)
                }
            }
        case .seal:
            if pass>=15 {
                V.stroke(V.circle(0,0,0.88),&c,ink,width:0.004,opacity:0.16,dash:[0.025,0.05])
                for i in 0..<8 {let a=CGFloat(i)*CGFloat.pi/4;V.stroke(V.line([.init(x:cos(a)*0.92,y:sin(a)*0.92),.init(x:cos(a)*1.02,y:sin(a)*1.02)]),&c,ink,width:0.007,opacity:0.26)}
            }
        case .kunai:
            V.stroke(V.line([.init(x:-0.22,y:-0.05),.init(x:-0.06,y:-0.59)]),&c,ink,width:0.005,opacity:0.30)
            if pass>=17 {for i in 0..<5 {let y=CGFloat(i)*0.11+0.25;V.stroke(V.line([.init(x:-0.09,y:y),.init(x:0.09,y:y+0.045)]),&c,ink,width:0.004,opacity:0.22)}}
        case .shuriken:
            if pass>=15 {for i in 0..<4 {let a=CGFloat(i)*CGFloat.pi/2;V.stroke(V.line([.init(x:cos(a)*0.23,y:sin(a)*0.23),.init(x:cos(a)*0.79,y:sin(a)*0.79)]),&c,ink,width:0.005,opacity:0.21)}}
        case .wind:
            if pass>=17 {for i in 0..<7 {let x=CGFloat(i)*0.27-0.92,y=sin(CGFloat(i)*0.6)*0.25;V.stroke(V.line([.init(x:x,y:y),.init(x:x+0.09,y:y-0.01)]),&c,ink,width:0.004,opacity:0.19)}}
        }
    }

    private static func connectors(in c: inout GraphicsContext,size: CGSize,ink: Color,secondary: Color,pass: Int) {
        let w=size.width,h=size.height;var p=Path()
        for i in 0..<4 {let y=h*(0.63+CGFloat(i)*0.07);p.move(to:.init(x:0,y:y));p.addCurve(to:.init(x:w,y:y-h*0.09),control1:.init(x:w*0.34,y:y-h*0.2),control2:.init(x:w*0.6,y:y+h*0.2))}
        c.stroke(p,with:.color(secondary.opacity(0.11)),style:.init(lineWidth:0.8,lineCap:.round))
        if pass>=14 {var orbit=Path();orbit.addEllipse(in:.init(x:w*0.55,y:h*0.63,width:w*0.37,height:h*0.22));c.stroke(orbit,with:.color(ink.opacity(0.13)),style:.init(lineWidth:0.7,dash:[4,8]))}
        if pass>=16 {var badge=Path();let x=w*0.96,y=h*0.92,r:CGFloat=9;for i in 0..<6 {let a=CGFloat(i)*CGFloat.pi/3,q=CGPoint(x:x+cos(a)*r,y:y+sin(a)*r);if i==0 {badge.move(to:q)}else{badge.addLine(to:q)}};badge.closeSubpath();c.stroke(badge,with:.color(ink.opacity(0.36)),lineWidth:0.8);c.fill(Path(ellipseIn:.init(x:x-2,y:y-2,width:4,height:4)),with:.color(ink.opacity(0.5)))}
    }
    private static func draw(_ motif: Motif,in c: inout GraphicsContext,ink: Color,opacity: Double,detail: Bool) {
        var p=Path(),fill=Path()
        func line(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat) {p.move(to:.init(x:x,y:y));p.addLine(to:.init(x:a,y:b))}
        func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat) {p.addEllipse(in:.init(x:x-r,y:y-r,width:r*2,height:r*2))}
        func polygon(_ points:[CGPoint]) {p.move(to:points[0]);p.addLines(Array(points.dropFirst()));p.closeSubpath()}
        func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {p.addRoundedRect(in:.init(x:x,y:y,width:w,height:h),cornerSize:.init(width:0.05,height:0.05))}
        switch motif {
        case .wind:
            for row in 0..<3 {let dy=CGFloat(row)*0.36-0.4;p.move(to:.init(x:-1.1,y:dy));p.addCurve(to:.init(x:1.1,y:dy),control1:.init(x:-0.4,y:dy-0.8),control2:.init(x:0.3,y:dy+0.8))}
        case .seal:
            for i in 0...100 {let t=CGFloat(i)/100,a=t*CGFloat.pi*5,r=t*0.78,q=CGPoint(x:cos(a)*r,y:sin(a)*r);if i==0 {p.move(to:q)} else {p.addLine(to:q)}};p.addLines([.init(x:0.95,y:-0.45),.init(x:1.1,y:0.25),.init(x:0.55,y:0.68)])
        case .kunai:
            polygon([.init(x:0,y:-1),.init(x:-0.33,y:0),.init(x:0,y:0.23),.init(x:0.33,y:0)]);line(0,-0.75,0,0.15);rect(-0.12,0.22,0.24,0.62);circle(0,1,0.18);for i in 0..<4 {let y=CGFloat(i)*0.13+0.27;line(-0.12,y,0.12,y+0.09)}
        case .shuriken:
            var points:[CGPoint]=[];for i in 0..<8 {let a=CGFloat(i)*CGFloat.pi/4,r:CGFloat=i%2 == 0 ? 1 : 0.24;points.append(.init(x:cos(a)*r,y:sin(a)*r))};polygon(points);circle(0,0,0.13)
        case .fox:
            // Original nine-tail silhouette: the tails read as flame ribbons,
            // with a compact angular fox face at their shared center.
            for i in 0..<9 {
                let a = CGFloat(i) * .pi / 8 - .pi, x=cos(a), y=sin(a)
                p.move(to:.init(x:x*0.22,y:y*0.22+0.35))
                p.addCurve(to:.init(x:x*1.16,y:y*1.14),control1:.init(x:x*0.42-y*0.25,y:y*0.42+x*0.25),control2:.init(x:x*0.8-y*0.16,y:y*0.8+x*0.16))
                p.addQuadCurve(to:.init(x:x*0.30,y:y*0.3+0.35),control:.init(x:x*0.95+y*0.3,y:y*0.95-x*0.3))
            }
            polygon([.init(x:-0.49,y:0.25),.init(x:-0.46,y:-0.29),.init(x:-0.15,y:-0.05),.init(x:0.15,y:-0.05),.init(x:0.46,y:-0.29),.init(x:0.49,y:0.25),.init(x:0.2,y:0.59),.init(x:0,y:0.73),.init(x:-0.2,y:0.59)])
            line(-0.34,0.22,-0.12,0.31);line(0.34,0.22,0.12,0.31);polygon([.init(x:-0.09,y:0.46),.init(x:0.09,y:0.46),.init(x:0,y:0.55)])
            for side:CGFloat in [-1,1] {for i in 0..<3 {let y=CGFloat(i)*0.1+0.38;line(side*0.22,y,side*0.55,y-0.04)}}
        case .armor:
            polygon([.init(x:-0.4,y:-0.8),.init(x:-0.65,y:-0.44),.init(x:-0.56,y:0.12),.init(x:0,y:0.37),.init(x:0.56,y:0.12),.init(x:0.65,y:-0.44),.init(x:0.4,y:-0.8)])
            line(-0.4,-0.8,-0.58,-1.18);line(0.4,-0.8,0.58,-1.18);line(-0.39,-0.33,-0.12,-0.23);line(0.39,-0.33,0.12,-0.23)
            for side:CGFloat in [-1,1] {
                polygon([.init(x:side*0.35,y:0.2),.init(x:side*0.9,y:0.1),.init(x:side*1.1,y:0.6),.init(x:side*0.55,y:0.72)])
                for i in 0..<4 {let y=CGFloat(i)*0.2+0.35;line(side*0.1,y,side*(0.5-CGFloat(i)*0.05),y-0.13)}
            }
            line(0,0.24,0,1.15);line(-0.58,1,0.58,1)
        }
        if detail {fill=p;c.fill(fill,with:.color(ink.opacity(opacity*0.07)),style:.init(eoFill:true))}
        c.stroke(p,with:.color(ink.opacity(opacity)),style:.init(lineWidth:detail ? 0.015:0.012,lineCap:.round,lineJoin:.round))
    }
}
