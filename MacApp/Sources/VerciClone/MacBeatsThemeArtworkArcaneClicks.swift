import AppKit

/// Radial transmutation, falling starlight and a mechanical turntable are
/// intentionally different spatial gestures. All coordinates fit a 54×30 box.
@MainActor enum BeatsArcaneClickArtwork {
    static func draw(context c: CGContext, theme: MacBeatsAppTheme, size: CGSize, progress: Double, revision: Int) {
        guard [.fullmetalAlchemist,.constellation,.visual].contains(theme),
              size.width > 0, size.height > 0, progress.isFinite, progress > 0, progress < 1 else { return }
        let v=min(5,max(1,revision)),t=CGFloat(progress),p=theme.palette
        let scale=min(size.width/54,size.height/30)
        c.saveGState();defer{c.restoreGState()}
        c.translateBy(x:(size.width-54*scale)/2,y:(size.height-30*scale)/2);c.scaleBy(x:scale,y:scale)
        func smooth(_ x: CGFloat)->CGFloat {let u=min(1,max(0,x));return u*u*(3-2*u)}
        func stroke(_ points:[CGPoint],_ color:NSColor,_ width:CGFloat=1){
            guard let f=points.first else{return};c.beginPath();c.move(to:f);for pt in points.dropFirst(){c.addLine(to:pt)}
            c.setStrokeColor(color.cgColor);c.setLineWidth(width);c.setLineCap(.round);c.setLineJoin(.round);c.strokePath()
        }
        func ring(_ center:CGPoint,_ r:CGFloat,_ color:NSColor,_ width:CGFloat=1){
            c.setStrokeColor(color.cgColor);c.setLineWidth(width);c.strokeEllipse(in:.init(x:center.x-r,y:center.y-r,width:r*2,height:r*2))
        }
        func dot(_ pt:CGPoint,_ r:CGFloat,_ color:NSColor){c.setFillColor(color.cgColor);c.fillEllipse(in:.init(x:pt.x-r,y:pt.y-r,width:r*2,height:r*2))}
        func star(_ at:CGPoint,_ r:CGFloat,_ color:NSColor){
            let pts=(0...10).map{i in let a=CGFloat(i) * .pi/5 - .pi/2,rr=i.isMultiple(of:2) ? r:r*0.38;return CGPoint(x:at.x+cos(a)*rr,y:at.y+sin(a)*rr)}
            c.beginPath();c.addLines(between:pts);c.setFillColor(color.cgColor);c.fillPath()
        }
        switch theme {
        case .fullmetalAlchemist:
            // The circle draws in place, counter-rotates and snaps inward at
            // contact. Its release carries damped charge into three small runes.
            let q=smooth(t/0.48),after=max(0,t-0.52),kick=after>0 ? exp(-after*14)*sin(after*38):0
            let r:CGFloat = v==1 ? 10: max(2,11*q-(v>=3 ? smooth(after/0.14)*2:0)+kick*1.2)
            let center=CGPoint(x:28,y:15)
            c.saveGState();c.translateBy(x:center.x,y:center.y)
            let turn=v>=2 ? t * .pi*0.7:0;c.rotate(by:turn)
            for (idx,rr) in [r,r*0.77].enumerated(){
                c.beginPath();c.addArc(center:.zero,radius:rr,startAngle:0,endAngle:2 * .pi*q,clockwise:false)
                c.setStrokeColor((idx==0 ? p.accent:p.secondary).cgColor);c.setLineWidth(idx==0 ? 1.15:0.65);c.strokePath()
            }
            if v>=2 {
                stroke((0...3).map{i in let a=CGFloat(i)*2 * .pi/3;return .init(x:cos(a)*r*0.75,y:sin(a)*r*0.75)},p.accent,0.85)
                if v>=4 {c.rotate(by:-turn*2);stroke((0...3).map{i in let a=CGFloat(i)*2 * .pi/3 + .pi;return .init(x:cos(a)*r*0.57,y:sin(a)*r*0.57)},p.secondary,0.7)}
            }
            if v>=3 {for i in 0..<8 {let a=CGFloat(i) * .pi/4;stroke([.init(x:cos(a)*r*0.89,y:sin(a)*r*0.89),.init(x:cos(a)*r*0.99,y:sin(a)*r*0.99)],p.accent,0.6)}}
            c.restoreGState()
            let flash=max(0,1-abs(t-0.54)/0.11)
            if v>=3 && flash>0 {ring(center,2.5+flash*3,p.secondary.withAlphaComponent(flash),1.1)}
            if v>=5 && t>0.5 {
                let a=smooth((t-0.5)/0.20)
                for i in 0..<3 {let angle=CGFloat(i)*2 * .pi/3;let pt=CGPoint(x:center.x+cos(angle)*(13+a*2),y:center.y+sin(angle)*(9+a*2));stroke([.init(x:pt.x-1,y:pt.y+1),pt,.init(x:pt.x+1.5,y:pt.y-1.5)],p.accent.withAlphaComponent(1-Double(a)*0.6),0.8)}
            }
        case .constellation:
            // A meteor falls from the upper-right, curves into the button,
            // flashes at impact and leaves suspended stardust as it rebounds.
            func position(_ x:CGFloat)->CGPoint {
                if x<=0.52 {let u=smooth(x/0.52);return .init(x:47-20*u-(v>=2 ? sin(u * .pi)*6:0),y:2+20*u*u)}
                let u=smooth((x-0.52)/0.48);return .init(x:27-4*u,y:22-(v>=3 ? sin(u * .pi)*5:0))
            }
            let head=position(t)
            if v>=2 {
                for lane in 0..<(v>=4 ? 3:2) {
                    var points:[CGPoint]=[]
                    for i in 0...10 {let tt=max(0,t-CGFloat(i)*0.013);var pt=position(tt);pt.x+=CGFloat(lane-1)*1.1;points.append(pt)}
                    stroke(points,p.secondary.withAlphaComponent(0.56-Double(lane)*0.12),lane==1 ? 1:0.6)
                }
            }
            star(head,v==1 ? 2.3:3.2,p.accent)
            let flash=max(0,1-abs(t-0.52)/0.10)
            if v>=3 && flash>0 {ring(.init(x:27,y:22),2+flash*4,p.secondary.withAlphaComponent(flash),0.9);stroke([.init(x:21,y:24),.init(x:33,y:24)],p.accent.withAlphaComponent(flash),1.2)}
            if v>=4 {for (i,pt) in [CGPoint(x:8,y:6),.init(x:17,y:10),.init(x:42,y:25)].enumerated(){let r=0.65+max(0,sin(t*8+CGFloat(i)))*0.45;dot(pt,r,p.secondary.withAlphaComponent(0.6))}}
            if v>=5 && t>0.52 {for i in 0..<4 {let angle=CGFloat(i) * .pi/2+0.3,u=(t-0.52)/0.48;dot(.init(x:27+cos(angle)*(3+u*7),y:22+sin(angle)*(1+u*4)),max(0.25,0.9-u*0.6),p.accent.withAlphaComponent(Double(1-u)*0.85))}}
        case .visual:
            // The needle lands on a spinning record; the platter flexes and
            // equalizer columns answer the contact, rather than flying across.
            let center=CGPoint(x:23,y:16),post=CGPoint(x:44,y:6),contact=CGFloat(0.52)
            let after=max(0,t-contact),bounce=exp(-after*16)*sin(after*36)
            let rotation=t*(v>=2 ? 8:4),r:CGFloat=10+(v>=4 ? bounce*0.4:0)
            ring(center,r,p.accent,1.25);ring(center,r*0.72,p.secondary.withAlphaComponent(0.65),0.6)
            if v>=3 {ring(center,r*0.48,p.accent.withAlphaComponent(0.5),0.6)}
            dot(center,2.4,p.accent)
            for i in 0..<2 {let a=rotation+CGFloat(i) * .pi;stroke([.init(x:center.x+cos(a)*r*0.80,y:center.y+sin(a)*r*0.80),.init(x:center.x+cos(a+0.32)*r*0.80,y:center.y+sin(a+0.32)*r*0.80)],p.secondary,0.9)}
            if v>=2 {
                let settle=smooth(t/contact),lift=v>=4 ? bounce*1.2:0
                let needle=CGPoint(x:32+6*(1-settle),y:14-10*(1-settle)-lift)
                ring(post,1.5,p.accent,0.8);stroke([post,.init(x:40,y:12),needle],p.accent,1.15)
                stroke([needle,.init(x:needle.x-2,y:needle.y+1.2)],p.secondary,1.4)
            }
            if v>=3 && t>0.50 {
                for i in 0..<3 {let xx:CGFloat=43+CGFloat(i)*4,h:CGFloat=2+max(0,sin((t-0.5)*12+CGFloat(i)))*(v>=5 ? 7:5);stroke([.init(x:xx,y:27),.init(x:xx,y:27-h)],i==1 ? p.secondary:p.accent,1.35)}
            }
            if v>=5 {stroke([.init(x:8,y:28),.init(x:38,y:28)],p.secondary.withAlphaComponent(0.4),0.7)}
        default:break
        }
    }
}
