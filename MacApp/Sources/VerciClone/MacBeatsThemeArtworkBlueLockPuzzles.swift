import AppKit
import SwiftUI

/// Authored jigsaw plates inspired by Isagi's reconstruction imagery. Every
/// Ego drift position is periodic and analytic; no view, image, task or timer lives here.
enum BeatsBlueLockPuzzleArtwork {
    static let loopDuration: Double = 24
    struct PieceSample: Sendable {
        let id: Int
        let center: CGPoint
        let size, rotation, scaleX, scaleY, shear, depth, opacity: CGFloat
        let lime, wire: Bool
        let turn: Int
        var bounds: CGRect { .init(x: center.x-size*1.25, y: center.y-size*1.25, width: size*2.5, height: size*2.5) }
    }
    private struct CachedPath: @unchecked Sendable { let value: CGPath }
    private static let cachedPiece = CachedPath(value: makePiecePath())
    static var piecePath: CGPath { cachedPiece.value }
    private static func rotate(_ p: CGPoint, by a: CGFloat) -> CGPoint { .init(x:p.x*cos(a)-p.y*sin(a),y:p.x*sin(a)+p.y*cos(a)) }
    static func samples(time: Double, size: CGSize) -> [PieceSample] {
        guard time.isFinite, size.width>0, size.height>0, size.width.isFinite, size.height.isFinite else { return [] }
        let phase=CGFloat(time.truncatingRemainder(dividingBy:loopDuration)/loopDuration)*2 * .pi
        let w=size.width,h=size.height,u=min(w,h)
        let anchors:[CGPoint]=[.init(x:0.26,y:0.12),.init(x:0.33,y:0.055),.init(x:0.74,y:0.06),.init(x:0.80,y:0.12),.init(x:0.33,y:0.36),.init(x:0.43,y:0.43),.init(x:0.79,y:0.40),.init(x:0.91,y:0.47),.init(x:0.20,y:0.43),.init(x:0.16,y:0.25),.init(x:0.93,y:0.12),.init(x:0.61,y:0.47)]
        return (0..<24).map { id in
            let i=CGFloat(id),p=phase+i*0.79,a=anchors[id%12],small=id>=12
            var center=CGPoint(x:w*a.x+sin(p)*u*(small ? 0.018:0.027),y:h*a.y+cos(p)*u*(small ? 0.015:0.022))
            if small { center.x += id%2==0 ? u*0.025 : -u*0.025; center.y += u*0.035 }
            let depth=sin(p+1.2),edge=u*(small ? 0.016:0.035)*(0.88+depth*0.12)
            let rotation=sin(p)*0.30+i*0.53,sx=0.72+0.28*pow(cos(p),2),sy=0.86+0.14*pow(sin(p),2),shear=sin(p)*0.13
            let opacity=(small ? 0.26:0.63)+0.12*(sin(p)+1)/2
            return .init(id:id,center:center,size:edge,rotation:rotation,scaleX:sx,scaleY:sy,shear:shear,depth:depth,opacity:opacity,lime:id%4==0,wire:id%3==0,turn:id%4)
        }
    }
    static func bounds(size: CGSize) -> [CGRect] {samples(time:0,size:size).map(\.bounds)}
    static func draw(context: inout GraphicsContext, size: CGSize, time: Double = 0) {
        context.withCGContext { draw(context:$0,size:size,time:time) }
    }
    static func draw(context c: CGContext, size: CGSize, time: Double) {
        let pieces=samples(time:time,size:size);guard !pieces.isEmpty else{return}
        c.saveGState();defer{c.restoreGState()};c.setLineCap(.round);c.setLineJoin(.round)
        for piece in pieces.sorted(by:{$0.depth == $1.depth ? $0.id<$1.id:$0.depth<$1.depth}) {drawPiece(c,piece)}
    }
    private static func drawPiece(_ c: CGContext, _ p: PieceSample) {
        c.saveGState();defer{c.restoreGState()}
        c.translateBy(x:p.center.x,y:p.center.y);c.rotate(by:p.rotation)
        c.concatenate(.init(a:p.scaleX,b:0,c:p.shear,d:p.scaleY,tx:0,ty:0));c.scaleBy(x:p.size,y:p.size);c.rotate(by:CGFloat(p.turn)*CGFloat.pi/2)
        let path=piecePath,ink=p.lime ? UInt32(0xB7F76E):UInt32(0x74D1FF)
        // Stacked cut edges give the plate thickness; all geometry is native.
        if !p.wire {
            c.saveGState();c.translateBy(x:0.085,y:0.11);fill(c,path,rgb(0x010B1B,alpha:p.opacity*0.84));stroke(c,path,rgb(0x12577D,alpha:p.opacity*0.55),0.035);c.restoreGState()
            fill(c,path,rgb(p.lime ? 0x3B7534:0x0B527F,alpha:p.opacity*0.38))
            c.saveGState();c.addPath(path);c.clip()
            let facet=CGMutablePath();facet.move(to:.init(x:-0.55,y:-0.55));facet.addLine(to:.init(x:0.55,y:-0.55));facet.addLine(to:.init(x:-0.2,y:0.55));facet.closeSubpath();fill(c,facet,rgb(p.lime ? 0xC9F995:0x8EDFFF,alpha:p.opacity*0.12));c.restoreGState()
        }
        if p.id%4==0 {stroke(c,path,rgb(ink,alpha:p.opacity*0.07),0.18);stroke(c,path,rgb(ink,alpha:p.opacity*0.13),0.09)}
        stroke(c,path,rgb(ink,alpha:p.opacity),max(0.022,0.92/max(1,p.size)))
        c.saveGState();c.scaleBy(x:0.89,y:0.89);stroke(c,path,rgb(0xD7F5F5,alpha:p.opacity*(p.wire ? 0.12:0.23)),0.013);c.restoreGState()
        line(c,[.init(x:-0.40,y:-0.43),.init(x:-0.21,y:-0.43)],color:rgb(0xE3FCF4,alpha:p.opacity*0.85),width:0.026)
        line(c,[.init(x:0.43,y:0.20),.init(x:0.43,y:0.42),.init(x:0.20,y:0.42)],color:rgb(0x0C2C4E,alpha:p.opacity*0.58),width:0.035)
    }
    private static func rgb(_ v: UInt32, alpha: CGFloat) -> CGColor {.init(red:CGFloat(v>>16&255)/255,green:CGFloat(v>>8&255)/255,blue:CGFloat(v&255)/255,alpha:alpha)}
    private static func fill(_ c:CGContext,_ p:CGPath,_ color:CGColor){c.addPath(p);c.setFillColor(color);c.fillPath()}
    private static func stroke(_ c:CGContext,_ p:CGPath,_ color:CGColor,_ width:CGFloat){c.addPath(p);c.setStrokeColor(color);c.setLineWidth(width);c.strokePath()}
    private static func line(_ c:CGContext,_ points:[CGPoint],color:CGColor,width:CGFloat){guard let first=points.first else{return};c.beginPath();c.move(to:first);for p in points.dropFirst(){c.addLine(to:p)};c.setStrokeColor(color);c.setLineWidth(width);c.strokePath()}
    private static func makePiecePath() -> CGPath {
        let p=CGMutablePath();p.move(to:.init(x:-0.44,y:-0.5))
        // Two true knobs and two matching sockets; rounded shoulders retain
        // their jigsaw silhouette even in the small gallery and Retina views.
        func edge(_ rotation:CGFloat,_ outward:Bool) {
            func q(_ x:CGFloat,_ y:CGFloat)->CGPoint{rotate(.init(x:x,y:y),by:rotation)}
            let sign:CGFloat=outward ? -1:1
            p.addLine(to:q(-0.15,-0.5))
            p.addCurve(to:q(-0.18,-0.5+sign*0.12),control1:q(-0.10,-0.5),control2:q(-0.18,-0.5+sign*0.04))
            p.addCurve(to:q(0,-0.5+sign*0.30),control1:q(-0.23,-0.5+sign*0.22),control2:q(-0.12,-0.5+sign*0.30))
            p.addCurve(to:q(0.18,-0.5+sign*0.12),control1:q(0.12,-0.5+sign*0.30),control2:q(0.23,-0.5+sign*0.22))
            p.addCurve(to:q(0.15,-0.5),control1:q(0.18,-0.5+sign*0.04),control2:q(0.10,-0.5))
            p.addLine(to:q(0.44,-0.5));p.addQuadCurve(to:q(0.5,-0.44),control:q(0.5,-0.5))
        }
        edge(0,true);edge(.pi/2,true);edge(.pi,false);edge(.pi*1.5,false);p.closeSubpath();return p
    }
}
