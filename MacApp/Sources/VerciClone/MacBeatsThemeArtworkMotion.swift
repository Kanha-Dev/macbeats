import AppKit

/// Coordinated motif drawing for the one studio motion view. Every element can
/// be sampled independently; no drawing function creates a clock or a view.
@MainActor enum BeatsThemeMotionArtwork {
    static func elements(for theme: MacBeatsAppTheme) -> [String] {
        switch theme {
        case .original: []
        case .visual, .jjk: ["vinyl-reflections", "cassette-reels", "signal-bars", "sound-ribbon"]
        case .spiderman: ["hanging-spider", "web-zip", "city-lights", "swing-trace"]
        case .naruto: ["chakra-wind", "turning-shuriken", "seal-charge", "kunai-glint"]
        case .superman: BeatsSupermanArtwork.motionElements
        case .blueLock: BeatsBlueLockArtwork.motionElements
        case .haikyuu: BeatsHaikyuuArtwork.motionElements
        case .constellation: BeatsConstellationArtwork.motionElements
        case .fullmetalAlchemist: BeatsFullmetalArtwork.motionElements
        }
    }

    static func draw(context c: CGContext, theme: MacBeatsAppTheme, size: CGSize,
                     time: Double, revision: Int = 5, element: String? = nil) {
        guard size.width > 0, size.height > 0, time.isFinite else { return }
        let stage = min(5, max(1, revision)), time = max(0, time)
        if let element, !elements(for: theme).contains(element) { return }
        c.saveGState(); defer { c.restoreGState() }
        switch theme {
        case .original: break
        case .visual, .jjk: visual(c, size, CGFloat(time), stage, element)
        case .spiderman: spider(c, size, CGFloat(time), stage, element)
        case .naruto: naruto(c, size, CGFloat(time), stage, element)
        case .superman: BeatsSupermanArtwork.drawMotion(context:c,size:size,time:time,revision:stage,element:element)
        case .blueLock: BeatsBlueLockArtwork.drawMotion(context:c,size:size,time:time,revision:stage,element:element)
        case .haikyuu: BeatsHaikyuuArtwork.drawMotion(context:c,size:size,time:time,revision:stage,element:element)
        case .constellation: BeatsConstellationArtwork.drawMotion(context:c,size:size,time:time,revision:stage,element:element)
        case .fullmetalAlchemist: BeatsFullmetalArtwork.drawMotion(context:c,size:size,time:time,revision:stage,element:element)
        }
    }

    private static func wants(_ element: String?, _ name: String) -> Bool { element == nil || element == name }
    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn:.init(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2),transform:nil)
    }
    private static func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
        let p=CGMutablePath();p.move(to:a);p.addLine(to:b);return p
    }
    private static func stroke(_ c: CGContext, _ path: CGPath, _ color: NSColor, _ alpha: CGFloat, _ width: CGFloat) {
        c.addPath(path);c.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
        c.setLineWidth(width);c.setLineCap(.round);c.setLineJoin(.round);c.setLineDash(phase:0,lengths:[]);c.strokePath()
    }
    private static func fill(_ c: CGContext, _ path: CGPath, _ color: NSColor, _ alpha: CGFloat) {
        c.addPath(path);c.setFillColor(color.withAlphaComponent(alpha).cgColor);c.fillPath()
    }
    private static func local(_ c: CGContext, _ center: CGPoint, _ radius: CGFloat, _ angle: CGFloat = 0,
                              _ draw: (CGContext) -> Void) {
        c.saveGState();c.translateBy(x:center.x,y:center.y);c.rotate(by:angle);c.scaleBy(x:radius,y:radius)
        draw(c);c.restoreGState()
    }
    private static func cubic(_ t: CGFloat, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGPoint {
        let q=1-t
        return .init(x:q*q*q*a.x+3*q*q*t*b.x+3*q*t*t*c.x+t*t*t*d.x,
                     y:q*q*q*a.y+3*q*q*t*b.y+3*q*t*t*c.y+t*t*t*d.y)
    }
    private static func trace(_ c: CGContext, progress: CGFloat, length: CGFloat, samples: Int,
                              color: NSColor, alpha: CGFloat, width: CGFloat, point: (CGFloat) -> CGPoint) {
        let p=CGMutablePath()
        for i in 0...samples {
            let q=point(max(0,min(1,progress-length+length*CGFloat(i)/CGFloat(samples))))
            if i==0 {p.move(to:q)} else {p.addLine(to:q)}
        }
        stroke(c,p,color,alpha,width)
    }

    private static func visual(_ c: CGContext, _ size: CGSize, _ t: CGFloat, _ stage: Int, _ element: String?) {
        let p=MacBeatsAppTheme.visual.palette,u=min(size.width,size.height),level=CGFloat(stage-1)/4
        if wants(element,"vinyl-reflections") {
            let a=BeatsVisualArtwork.motionAnchor(size:size),r=BeatsVisualArtwork.motionScale(size:size)
            local(c,a,r,t*(0.26-level*0.07)) { c in
                let radii:[CGFloat]=stage<2 ? [0.48,0.89]:[0.48,0.70,0.89]
                for (index,radius) in radii.enumerated() {
                    let sweep=CGMutablePath();sweep.addArc(center:.zero,radius:radius,startAngle:-0.58,endAngle:-0.12,clockwise:false)
                    stroke(c,sweep,p.onAccent,0.38+0.06*sin(t*0.8+CGFloat(index)),0.006)
                    if stage>=3 {
                        let opposed=CGMutablePath();opposed.addArc(center:.zero,radius:radius+0.025,startAngle:2.62,endAngle:2.93,clockwise:false)
                        stroke(c,opposed,p.onAccent,stage>=5 ? 0.20:0.29,0.003)
                    }
                    if stage>=4 {
                        let edge=CGMutablePath();edge.addArc(center:.zero,radius:radius,startAngle:-0.14,endAngle:-0.07,clockwise:false)
                        stroke(c,edge,p.onAccent,0.60,0.003)
                    }
                }
            }
        }
        if wants(element,"cassette-reels") {
            local(c,BeatsVisualArtwork.tapeAnchor(size:size),BeatsVisualArtwork.tapeScale(size:size),-13 * .pi/180) { c in
                for (reel,x) in [CGFloat(-0.43),0.43].enumerated() {
                    let count=stage>=2 ? 5:3,turn=t*(0.88-level*0.22)*(reel==0 ? 1:0.82)
                    for i in 0..<count {
                        let a=turn+CGFloat(i) * .pi * 2/CGFloat(count)
                        stroke(c,line(.init(x:x+cos(a)*0.07,y:-0.11+sin(a)*0.07),.init(x:x+cos(a)*0.17,y:-0.11+sin(a)*0.17)),p.accent,0.67,stage>=4 ? 0.012:0.009)
                    }
                    if stage>=3 {stroke(c,circle(.init(x:x,y:-0.11),0.038),p.onAccent,0.45+0.16*sin(t+CGFloat(reel)),0.007)}
                }
                if stage>=4 {
                    let tape=CGMutablePath();tape.move(to:.init(x:-0.43,y:0.075))
                    tape.addQuadCurve(to:.init(x:0.43,y:0.075),control:.init(x:0,y:0.087+sin(t*0.7)*0.012))
                    stroke(c,tape,p.accent,0.32,0.006)
                }
            }
        }
        if wants(element,"signal-bars") {
            let b=BeatsVisualArtwork.signalBaseline(size:size)
            for i in 0..<12 {
                let wave=(sin(t*(stage>=3 ? 1.45:1.8)+CGFloat(i)*0.63)+1)/2
                let shaped=stage>=2 ? pow(wave,1.30):wave
                let h=u*0.075*(0.28+0.72*shaped),x=b.x+CGFloat(i)*u*0.018
                if stage>=4 {stroke(c,line(.init(x:x+1,y:b.y),.init(x:x+1,y:b.y-h)),p.onAccent,0.20,4.5)}
                stroke(c,line(.init(x:x,y:b.y),.init(x:x,y:b.y-h)),p.accent,stage>=5 ? 0.60:0.68,3.0)
                if stage>=3 {
                    let peak=b.y-h-u*(0.008+0.007*wave)
                    stroke(c,line(.init(x:x-1.2,y:peak),.init(x:x+1.2,y:peak)),p.accent,0.47,0.9)
                }
            }
        }
        if wants(element,"sound-ribbon") {
            let progress=0.12+0.78*(sin(t*(0.36-level*0.05))+1)/2
            let point: (CGFloat)->CGPoint = { q in cubic(q,.init(x:-size.width*0.1,y:size.height*0.773),
                .init(x:size.width*0.35,y:size.height*0.243),.init(x:size.width*0.57,y:size.height*1.193),.init(x:size.width*1.06,y:size.height*0.543)) }
            trace(c,progress:progress,length:stage>=3 ? 0.09:0.045,samples:stage>=2 ? 18:6,color:p.accent,alpha:0.40,width:stage>=4 ? 2.1:1.3,point:point)
            if stage>=2 {fill(c,circle(point(progress),stage>=5 ? 2.0:2.5),p.accent,0.65)}
            if stage>=4 {stroke(c,circle(point(progress),4.5),p.accent,0.15+0.07*sin(t),0.8)}
        }
    }

    private static func spider(_ c: CGContext, _ size: CGSize, _ t: CGFloat, _ stage: Int, _ element: String?) {
        let p=MacBeatsAppTheme.spiderman.palette,u=min(size.width,size.height),level=CGFloat(stage-1)/4
        if wants(element,"hanging-spider") {
            // Keep the legacy channel identifier for stored fixture/report
            // compatibility. It now carries one tiny crawling spider, while
            // the accepted 1.21 mural (including its silk motif) stays untouched.
            drawSpiderCrawl(c,size:size,time:Double(t),variant:stage<=2 ? 1:stage<=4 ? 2:selectedSpiderCrawlVariation,detail:stage)
        }
        if wants(element,"web-zip") {
            let origin=CGPoint(x:size.width*0.84,y:size.height*0.77),r=u*0.36,angle = -3 * CGFloat.pi/4 - 7 * .pi/180
            let progress=0.20+0.72*(sin(t*(0.50-level*0.10))+1)/2
            let point:(CGFloat)->CGPoint={q in .init(x:origin.x+cos(angle)*r*q,y:origin.y+sin(angle)*r*q)}
            trace(c,progress:progress,length:stage>=3 ? 0.15:0.07,samples:12,color:p.text,alpha:stage>=5 ? 0.44:0.55,width:stage>=2 ? 1.3:0.8,point:point)
            fill(c,circle(point(progress),stage>=4 ? 2:1.4),p.accent,0.72)
            if stage>=4 {stroke(c,circle(point(progress),5),p.secondary,0.21,0.7)}
        }
        if wants(element,"city-lights") {
            local(c,.init(x:size.width*0.63,y:size.height*0.96),u*0.27) { c in
                for i in 0..<8 {
                    let x=CGFloat(i)*0.28-1.1,h=CGFloat([4,6,3,9,5,7,4,6][i])*0.16
                    for row in 0..<(stage>=3 ? 3:1) {
                        let y=0.8-h+0.12+CGFloat(row)*0.19
                        guard y<0.65 else{continue}
                        let a=0.12+0.30*(sin(t*(stage>=5 ? 0.48:0.7)+CGFloat(i)*0.71+CGFloat(row)*0.45)+1)/2
                        stroke(c,line(.init(x:x+0.06,y:y),.init(x:x+0.17,y:y)),i%3==0 ? p.accent:p.secondary,a,stage>=2 ? 0.013:0.008)
                        if stage>=4 {stroke(c,line(.init(x:x+0.115,y:y-0.025),.init(x:x+0.115,y:y+0.025)),p.text,a*0.55,0.004)}
                    }
                }
            }
        }
        if wants(element,"swing-trace") {
            let a=CGPoint(x:size.width*0.96,y:0),b=CGPoint(x:size.width*0.83,y:size.height*0.49),d=CGPoint(x:size.width*0.67,y:size.height)
            let point:(CGFloat)->CGPoint={q in let z=1-q;return .init(x:z*z*a.x+2*z*q*b.x+q*q*d.x,y:z*z*a.y+2*z*q*b.y+q*q*d.y)}
            let progress=0.25+0.60*(sin(t*(0.36-level*0.06)+0.4)+1)/2
            trace(c,progress:progress,length:stage>=2 ? 0.07:0.025,samples:stage>=3 ? 16:6,color:p.secondary,alpha:stage>=5 ? 0.34:0.45,width:stage>=4 ? 1.5:0.9,point:point)
            if stage>=3 {fill(c,circle(point(progress),1.5),p.text,0.62)}
            if stage>=4 {stroke(c,circle(point(progress),4.2),p.accent,0.17,0.65)}
        }
    }

    /// Three genuine motion studies remain addressable through the five
    /// existing revision samples; production chooses the peripheral third one.
    static let spiderCrawlVariations = ["Quiet wall patrol", "Silk-orbit walk", "Peripheral skyline crawl"]
    static let selectedSpiderCrawlVariation = 3
    static let spiderCrawlDuration: Double = 64

    static func spiderCrawlSample(time: Double, size: CGSize, variant: Int = 3)
        -> (center: CGPoint, heading: CGFloat, radius: CGFloat, gait: CGFloat) {
        let u=min(size.width,size.height),variant=min(3,max(1,variant)),t=CGFloat(max(0,time))
        let duration:CGFloat=variant==1 ? 44:variant==2 ? 54:CGFloat(spiderCrawlDuration)
        let phase=t/duration * 2 * .pi
        let point: (CGFloat) -> CGPoint
        if variant==1 {
            // A quiet vertical patrol rounds both ends instead of reversing its
            // heading abruptly. Its route hugs the right-hand page margin.
            point={a in .init(x:size.width*0.963+cos(a)*u*0.012,
                             y:size.height*0.51+sin(a)*size.height*0.33)}
        } else if variant==2 {
            // This version walks an existing web contour, with a wider route
            // that proved more conspicuous behind the scene's reading surface.
            let rx=min(u*0.22,size.width*0.12),ry=u*0.19
            point={a in .init(x:size.width*0.84+cos(a-0.75)*rx,
                             y:size.height*0.75+sin(a-0.75)*ry)}
        } else {
            // A periodic Catmull-Rom path has matched positions and tangents at
            // every join and at the cycle seam. It skirts the skyline rather
            // than crossing the lyrics' central reading area.
            let route:[CGPoint]=[
                .init(x:size.width*0.94,y:size.height*0.14),
                .init(x:size.width*0.980,y:size.height*0.36),
                .init(x:size.width*0.978,y:size.height*0.66),
                .init(x:size.width*0.936,y:size.height*0.88),
                .init(x:size.width*0.842,y:size.height*0.946),
                .init(x:size.width*0.816,y:size.height*0.84),
                .init(x:size.width*0.864,y:size.height*0.58),
                .init(x:size.width*0.894,y:size.height*0.30)]
            point={a in
                let cycle=a/(2 * .pi),wrapped=cycle-floor(cycle),position=wrapped*CGFloat(route.count)
                let index=Int(floor(position)),q=position-CGFloat(index),q2=q*q,q3=q2*q
                let count=route.count,p0=route[(index+count-1)%count],p1=route[index%count],p2=route[(index+1)%count],p3=route[(index+2)%count]
                func axis(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat)->CGFloat {
                    0.5*((2*b)+(-a+c)*q+(2*a-5*b+4*c-d)*q2+(-a+3*b-3*c+d)*q3)
                }
                return .init(x:axis(p0.x,p1.x,p2.x,p3.x),y:axis(p0.y,p1.y,p2.y,p3.y))
            }
        }
        let center=point(phase),before=point(phase-0.0001),after=point(phase+0.0001)
        // Authored spider points toward local -Y, so tangent rotation adds pi/2.
        let heading=atan2(after.y-before.y,after.x-before.x) + .pi/2
        let radius=min(5.4,max(3.2,u*(variant==3 ? 0.0056:0.0061)))
        return (center,heading,radius,t*(variant==3 ? 5.2:variant==2 ? 6.1:4.3))
    }

    static func drawSpiderCrawl(_ c: CGContext, size: CGSize, time: Double, variant: Int = 3, detail: Int = 5) {
        guard size.width>0,size.height>0,time.isFinite else{return}
        let sample=spiderCrawlSample(time:time,size:size,variant:variant),p=MacBeatsAppTheme.spiderman.palette
        local(c,sample.center,sample.radius,sample.heading) { c in
            // A slim abdomen, separate thorax and eight articulated legs read
            // as an animal at ~24pt, rather than a scaled-down logo or cursor.
            let abdomen=CGPath(ellipseIn:.init(x:-0.53,y:-0.03,width:1.06,height:1.45),transform:nil)
            fill(c,abdomen,p.sidebar,0.86)
            stroke(c,abdomen,p.secondary,0.28,0.22)
            stroke(c,abdomen,p.accent,0.66,0.10)
            let thorax=circle(.init(x:0,y:-0.46),0.39)
            fill(c,thorax,p.accent,0.54);stroke(c,thorax,p.accent,0.72,0.09)
            for side:CGFloat in [-1,1] {for leg in 0..<4 {
                let rootY=CGFloat(leg)*0.30-0.48
                // Alternating tetrapods keep one set of feet planted while the
                // other set reaches forward. The opposing side is half a cycle
                // apart; no common-mode fidget or disconnected leg particles.
                let phase=sample.gait+CGFloat(leg) * .pi+(side<0 ? .pi:0)
                let reach=sin(phase)*(variant==3 ? 0.36:0.22),lift=max(0,cos(phase))*0.16
                let knee=CGPoint(x:side*(1.04+lift),y:rootY-0.42+reach*0.25)
                let foot=CGPoint(x:side*(1.90-lift*0.28),y:rootY+0.25+reach)
                let path=CGMutablePath();path.move(to:.init(x:side*0.30,y:rootY));path.addLine(to:knee);path.addLine(to:foot)
                if detail>=4 {stroke(c,path,p.secondary,0.18,0.24)}
                stroke(c,path,p.accent,variant==3 ? 0.62:0.69,0.105)
                if detail>=3 {stroke(c,line(.init(x:foot.x,y:foot.y),.init(x:foot.x-side*0.08,y:foot.y-0.08)),p.text,0.25,0.045)}
            }}
            if detail>=2 {
                stroke(c,line(.init(x:0,y:0.22),.init(x:0,y:0.92)),p.accent,0.50,0.065)
                stroke(c,line(.init(x:-0.17,y:0.42),.init(x:0.17,y:0.68)),p.accent,0.40,0.06)
            }
            if detail>=4 {
                for x:CGFloat in [-0.14,0.14] {fill(c,circle(.init(x:x,y:-0.67),0.045),p.text,0.62)}
            }
        }
    }

    private static func naruto(_ c: CGContext, _ size: CGSize, _ t: CGFloat, _ stage: Int, _ element: String?) {
        let p=MacBeatsAppTheme.naruto.palette,u=min(size.width,size.height),level=CGFloat(stage-1)/4
        if wants(element,"chakra-wind") {
            local(c,BeatsNarutoArtwork.foxAnchor(size:size),BeatsNarutoArtwork.foxScale(size:size),-4 * .pi/180) { c in
                for i in 0..<9 where stage>=3 || i.isMultiple(of:stage==1 ? 4:2) {
                    let angle=CGFloat(i) * .pi/8 - .pi,x=cos(angle),y=sin(angle)
                    let progress=0.25+0.60*(sin(t*(0.70-level*0.16)+CGFloat(i)*0.7)+1)/2
                    let point:(CGFloat)->CGPoint={q in cubic(q,.init(x:x*0.22,y:y*0.22+0.35),
                        .init(x:x*0.42-y*0.25,y:y*0.42+x*0.25),.init(x:x*0.8-y*0.16,y:y*0.8+x*0.16),.init(x:x*1.16,y:y*1.14))}
                    trace(c,progress:progress,length:stage>=4 ? 0.15:0.07,samples:stage>=2 ? 14:5,color:p.accent,alpha:stage>=5 ? 0.43:0.50,width:stage>=4 ? 0.006:0.004,point:point)
                    if stage>=2 {fill(c,circle(point(progress),0.009),p.text,0.47)}
                }
            }
        }
        if wants(element,"turning-shuriken") {
            local(c,BeatsNarutoArtwork.shurikenAnchor(size:size),BeatsNarutoArtwork.shurikenScale(size:size),t*(0.45-level*0.16)) { c in
                let star=CGMutablePath()
                for i in 0..<8 {let a=CGFloat(i) * .pi/4,r:CGFloat=i%2==0 ? 0.70:0.20,q=CGPoint(x:cos(a)*r,y:sin(a)*r);if i==0 {star.move(to:q)}else{star.addLine(to:q)}}
                star.closeSubpath();fill(c,star,p.secondary,stage>=3 ? 0.13:0.08);stroke(c,star,p.secondary,0.62,0.012)
                stroke(c,circle(.zero,0.09),p.accent,0.78,0.012)
                if stage>=2 {for i in 0..<4 {let a=CGFloat(i) * .pi/2;stroke(c,line(.init(x:cos(a)*0.23,y:sin(a)*0.23),.init(x:cos(a)*0.62,y:sin(a)*0.62)),p.text,stage>=5 ? 0.35:0.45,0.004)}}
                if stage>=4 {stroke(c,circle(.zero,0.14),p.text,0.26,0.004)}
            }
        }
        if wants(element,"seal-charge") {
            local(c,.init(x:size.width*0.70,y:size.height*0.88),u*0.23,-7 * .pi/180) { c in
                let point:(CGFloat)->CGPoint={q in let a=q * .pi*5,r=q*0.78;return .init(x:cos(a)*r,y:sin(a)*r)}
                let progress=0.17+0.70*(sin(t*(0.42-level*0.08))+1)/2
                trace(c,progress:progress,length:stage>=3 ? 0.10:0.045,samples:stage>=2 ? 22:10,color:p.accent,alpha:stage>=5 ? 0.45:0.54,width:stage>=4 ? 0.009:0.006,point:point)
                if stage>=2 {fill(c,circle(point(progress),0.016),p.text,0.55)}
                if stage>=4 {
                    let arc=CGMutablePath();arc.addArc(center:.zero,radius:0.88,startAngle:-t*0.16,endAngle:-t*0.16+0.43,clockwise:false)
                    stroke(c,arc,p.secondary,0.30,0.005)
                }
            }
        }
        if wants(element,"kunai-glint") {
            local(c,.init(x:size.width*0.93,y:size.height*0.65),u*0.12,19 * .pi/180) { c in
                let blade=CGMutablePath();blade.addLines(between:[.init(x:0,y:-1),.init(x:-0.33,y:0),.init(x:0,y:0.23),.init(x:0.33,y:0)]);blade.closeSubpath()
                c.saveGState();c.addPath(blade);c.clip()
                let progress=(sin(t*(0.72-level*0.20)+0.7)+1)/2,y = -0.88+progress*1.04
                let tilt:CGFloat=stage>=3 ? 0.13:0
                let shine=line(.init(x:-0.4,y:y-tilt),.init(x:0.4,y:y+tilt))
                if stage>=4 {stroke(c,shine,p.accent,0.10,0.065)}
                stroke(c,shine,p.text,stage>=5 ? 0.46:0.60,stage>=2 ? 0.015:0.009)
                c.restoreGState()
                if stage>=4 {stroke(c,circle(.init(x:0,y:1),0.18),p.secondary,0.16+0.10*(sin(t*0.55)+1)/2,0.007)}
            }
        }
    }
}
