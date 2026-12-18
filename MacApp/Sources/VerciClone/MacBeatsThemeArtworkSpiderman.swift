import AppKit
import SwiftUI

/// The accepted 1.21 comic canvas, restored from its archived authored paths.
/// Production pass 20 retains all six original positions, stroke weights,
/// printed interiors, connectors and halftone rather than reinterpreting them.
enum BeatsSpidermanArtwork {
    private enum Motif { case spider, city, web, eyes, sneaker, burst }
    // Fixed 1.21 sRGB drawing inks; Canvas never reads main-actor UI palettes.
    private static func ink(_ hex: UInt32) -> Color {
        Color(nsColor: NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
    }
    private static let composition: [(CGFloat, CGFloat, CGFloat, Double)] = [
        (0.90,0.20,0.21,0),(0.63,0.96,0.27,0),(0.84,0.77,0.36,-7),
        (0.16,0.61,0.13,-13),(0.30,0.15,0.12,-17),(0.26,0.94,0.12,3)
    ]
    private static let motifs: [Motif] = [.spider,.city,.web,.eyes,.sneaker,.burst]
    // Five fixture stages retain the original pass-20 production result.
    private static func restoredPass(_ direction: BeatsThemeArtDirection) -> Int { [9,12,15,18,20][direction.revision-1] }
    static func motionAnchor(size: CGSize) -> CGPoint { .init(x:size.width*0.91,y:size.height*0.22) }
    static func motionScale(size: CGSize) -> CGFloat { min(size.width,size.height)*0.21 }
    static func motifBounds(size: CGSize, direction: BeatsThemeArtDirection) -> [CGRect] {
        let unit=min(size.width,size.height),pass=restoredPass(direction)
        let bounds:[CGRect] = [
            .init(x:-0.88,y:-1.3,width:1.76,height:1.75),
            .init(x:-1.25,y:-0.64,width:3.31,height:1.49),
            .init(x:-1.1,y:-1.1,width:2.2,height:2.2),
            .init(x:-1,y:-0.45,width:2,height:0.85),
            .init(x:-1,y:-0.6,width:2.2,height:1.43),
            .init(x:-1,y:-1,width:2,height:2)
        ]
        return composition.enumerated().map { index,p in
            let radius=max(14,unit*p.2), q=bounds[index].applying(.init(rotationAngle:p.3 * .pi/180))
            let y=p.1 + (pass>=19 && index==0 ? 0.06:0)
            return .init(x:size.width*p.0+q.minX*radius,y:size.height*y+q.minY*radius,width:q.width*radius,height:q.height*radius)
        }
    }
    static func drawShowcase(context: inout GraphicsContext,size: CGSize,direction: BeatsThemeArtDirection) { draw(context:&context,size:size,direction:direction) }
    static func draw(context: inout GraphicsContext,size: CGSize,direction: BeatsThemeArtDirection) {
        guard size.width>0,size.height>0 else { return }
        let pass=restoredPass(direction),unit=min(size.width,size.height)
        let accent=ink(0xFF4059),secondary=ink(0x538CFF),text=ink(0xFAF8F5)
        for index in motifs.indices {
            let p=composition[index],ink=index%3==2 && pass>=13 ? text:index%2==0 ? accent:secondary
            var local=context
            local.translateBy(x:size.width*p.0,y:size.height*(p.1+(pass>=19 && index==0 ? 0.06:0)))
            local.rotate(by:.degrees(p.3));let radius=max(14,unit*p.2);local.scaleBy(x:radius,y:radius)
            draw(motifs[index],in:&local,ink:ink,opacity:pass>=20 ? 0.34:pass>=10 ? 0.30:0.24,detail:pass>=9)
            if pass>=12 { interior(motifs[index],in:&local,ink:ink,pass:pass) }
        }
        var texture=Path()
        for i in 0..<90 { let x=CGFloat((i*179+37)%997)/997*size.width,y=CGFloat((i*263+91)%991)/991*size.height,r:CGFloat=1.3;texture.addEllipse(in:.init(x:x,y:y,width:r*2,height:r*2)) }
        context.fill(texture,with:.color(secondary.opacity(0.15)))
        if pass>=11 { connectors(in:&context,size:size,ink:accent,secondary:secondary,pass:pass) }
        var stitch=Path()
        for i in 0..<12 {let x=CGFloat(i+1)/13*size.width,y=size.height*(i%2==0 ? 0.37:0.75);stitch.move(to:.init(x:x-3,y:y));stitch.addLine(to:.init(x:x+3,y:y));stitch.move(to:.init(x:x,y:y-3));stitch.addLine(to:.init(x:x,y:y+3))}
        context.stroke(stitch,with:.color(accent.opacity(0.15)),lineWidth:0.8)
    }
    private static func interior(_ motif: Motif, in c: inout GraphicsContext, ink: Color, pass:Int) {
        var detail=Path()
        // Interior contours keep the original line drawings recognizable at
        // large Retina sizes; they are authored geometry, not enlarged bitmaps.
        if pass >= 12 {
            for side:CGFloat in [-1,1] {
                detail.move(to:.init(x:side*0.48,y:-0.35))
                detail.addQuadCurve(to:.init(x:side*0.47,y:0.47),control:.init(x:side*0.22,y:0.05))
            }
            c.stroke(detail,with:.color(ink.opacity(0.10)),style:.init(lineWidth:0.006,lineCap:.round))
        }
        if pass >= 13 {
            var fill=Path()
            switch motif {
            case .eyes: for side:CGFloat in [-1,1] {fill.addLines([.init(x:side*0.12,y:0),.init(x:side*0.92,y:-0.39),.init(x:side*0.69,y:0.30)]);fill.closeSubpath()}
            default: fill.addRoundedRect(in:.init(x:-0.7,y:-0.4,width:1.4,height:0.8),cornerSize:.init(width:0.12,height:0.12))
            }
            c.fill(fill,with:.color(ink.opacity(0.045)),style:.init(eoFill:true))
        }
        if pass >= 15 && [.spider].contains(motif) {
            var aura=Path();aura.addEllipse(in:.init(x:-1.14,y:-1.17,width:2.28,height:2.34))
            c.stroke(aura,with:.color(ink.opacity(0.09)),style:.init(lineWidth:0.01,dash:[0.02,0.045]))
        }
        if pass >= 17 {
            var hatch=Path()
            for i in 0..<5 {let x=CGFloat(i)*0.12-0.4;hatch.move(to:.init(x:x,y:0.65));hatch.addLine(to:.init(x:x+0.22,y:0.43))}
            c.stroke(hatch,with:.color(ink.opacity(0.13)),lineWidth:0.008)
        }
        if pass >= 18 {
            var glint=Path();glint.move(to:.init(x:0.87,y:-0.91));glint.addLine(to:.init(x:0.87,y:-0.73));glint.move(to:.init(x:0.78,y:-0.82));glint.addLine(to:.init(x:0.96,y:-0.82))
            c.stroke(glint,with:.color(ink.opacity(0.35)),style:.init(lineWidth:0.012,lineCap:.round))
        }
    }


    private static func connectors(in c: inout GraphicsContext,size: CGSize,ink: Color,secondary: Color,pass: Int) {
        let w=size.width,h=size.height;var p=Path();let anchor=CGPoint(x:w*0.96,y:0)
        for i in 0..<7 {p.move(to:anchor);p.addQuadCurve(to:.init(x:w*(0.40+CGFloat(i)*0.09),y:h),control:.init(x:w*0.83,y:h*0.49))}
        c.stroke(p,with:.color(secondary.opacity(0.11)),style:.init(lineWidth:0.8,lineCap:.round))
        if pass>=14 {var orbit=Path();orbit.addEllipse(in:.init(x:w*0.55,y:h*0.63,width:w*0.37,height:h*0.22));c.stroke(orbit,with:.color(ink.opacity(0.13)),style:.init(lineWidth:0.7,dash:[4,8]))}
        if pass>=16 {
            var badge=Path();let x=w*0.96,y=h*0.92,r:CGFloat=9
            for i in 0..<6 {let a=CGFloat(i)*CGFloat.pi/3,q=CGPoint(x:x+cos(a)*r,y:y+sin(a)*r);if i==0 {badge.move(to:q)}else {badge.addLine(to:q)}};badge.closeSubpath()
            c.stroke(badge,with:.color(ink.opacity(0.36)),lineWidth:0.8)
            c.fill(Path(ellipseIn:.init(x:x-2,y:y-2,width:4,height:4)),with:.color(ink.opacity(0.5)))
        }
    }
    private static func draw(_ motif: Motif,in c: inout GraphicsContext,ink: Color,opacity: Double,detail: Bool) {
        var p=Path(),fill=Path()
        func line(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat) {p.move(to:.init(x:x,y:y));p.addLine(to:.init(x:a,y:b))}
        func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat) {p.addEllipse(in:.init(x:x-r,y:y-r,width:r*2,height:r*2))}
        func polygon(_ points:[CGPoint]) {p.move(to:points[0]);p.addLines(Array(points.dropFirst()));p.closeSubpath()}
        func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {p.addRoundedRect(in:.init(x:x,y:y,width:w,height:h),cornerSize:.init(width:0.05,height:0.05))}
        switch motif {
        case .spider:
            line(0,-1.3,0,-0.3);circle(0,0.15,0.3);circle(0,-0.2,0.16)
            for side:CGFloat in [-1,1] {for i in 0..<4 {let y=CGFloat(i)*0.16-0.23;line(side*0.2,y,side*(0.55+CGFloat(i%2)*0.13),y-0.28);line(side*(0.55+CGFloat(i%2)*0.13),y-0.28,side*0.88,y+0.1)}}
        case .city:
            for i in 0..<8 {let x=CGFloat(i)*0.28-1.1,h=CGFloat([4,6,3,9,5,7,4,6][i])*0.16;rect(x,0.8-h,0.24,h);if detail {for j in 0..<3 {line(x+0.06,0.7-CGFloat(j)*0.19,x+0.17,0.7-CGFloat(j)*0.19)}}};line(-1.25,0.85,1.3,0.85)
        case .web:
            for i in 0..<9 {let a=CGFloat(i)*CGFloat.pi/4;line(0,0,cos(a)*1.1,sin(a)*1.1)}
            for r in [CGFloat(0.25),0.5,0.75,1.0] {var q:[CGPoint]=[];for i in 0..<8 {let a=CGFloat(i)*CGFloat.pi/4;q.append(.init(x:cos(a)*r,y:sin(a)*r))};polygon(q)}
        case .eyes:
            for side:CGFloat in [-1,1] {polygon([.init(x:side*0.12,y:0),.init(x:side*1,y:-0.45),.init(x:side*0.73,y:0.4),.init(x:side*0.35,y:0.38)])}
        case .sneaker:
            p.move(to:.init(x:-1,y:0.6));p.addLines([.init(x:-0.8,y:-0.6),.init(x:-0.25,y:-0.3),.init(x:0.3,y:0.15),.init(x:0.9,y:0.35)]);p.addQuadCurve(to:.init(x:1,y:0.68),control:.init(x:1.2,y:0.4));p.addLine(to:.init(x:-1,y:0.68));line(-0.9,0.83,0.95,0.83);for i in 0..<4 {let x=CGFloat(i)*0.18-0.35;line(x,-0.2+CGFloat(i)*0.11,x-0.1,0.05+CGFloat(i)*0.11)}
        case .burst:
            var points:[CGPoint]=[];for i in 0..<20 {let a=CGFloat(i)*CGFloat.pi/10,r:CGFloat=i%2 == 0 ? 1 : 0.58;points.append(.init(x:cos(a)*r,y:sin(a)*r))};polygon(points)
        }
        if detail {fill=p;c.fill(fill,with:.color(ink.opacity(opacity*0.07)),style:.init(eoFill:true))}
        c.stroke(p,with:.color(ink.opacity(opacity)),style:.init(lineWidth:detail ? 0.015:0.012,lineCap:.round,lineJoin:.round))
    }
}
