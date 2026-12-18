import AppKit
import QuartzCore

/// Native, resolution-independent painted canvases. They decorate the scene;
/// glyphs, line breaking and lyric typefaces are deliberately outside this API.
@MainActor enum LyricSceneWallpaper {
    struct Palette {
        let base, shade, accent, counter: NSColor
    }
    static func palette(for style:LyricVisualStyle)->Palette {
        func c(_ hex:UInt32)->NSColor {.init(srgbRed:Double(hex>>16&255)/255,green:Double(hex>>8&255)/255,blue:Double(hex&255)/255,alpha:1)}
        let values:(UInt32,UInt32,UInt32,UInt32)
        switch style {
        case .simple: values=(0x090D13,0x151F2B,0xC3D2DD,0x7C91A4)
        case .ship: values=(0x071623,0x123248,0x58DCEB,0xDBA461)
        case .fisheyeVisual,.fisheye: values=(0x17102E,0x302359,0xA58AFC,0xFFB4AA)
        case .visual: values=(0x081C42,0x133B71,0xD8AD36,0x4C93F2)
        case .constellation: values=(0x04080F,0x101B2C,0xF5D563,0xCEDFFA)
        case .spotlight: values=(0x121014,0x28202A,0xDAB776,0xB4BFCD)
        case .ribbon: values=(0x200F20,0x412337,0xE0A4AA,0x6BB4B7)
        case .divideInk: values=(0x0A2335,0x164663,0x6DCBE1,0xF0C997)
        case .sharks: values=(0x04191F,0x0B3540,0x4EC7CB,0xBDD8D9)
        case .moonwalk: values=(0x111024,0x2C2341,0xE9C674,0xBC7797)
        case .sunflower: values=(0x100E27,0x291A4A,0xFFAA54,0xD44794)
        case .spiderVerse: values=(0x050912,0x101F39,0xE43351,0x347CDE)
        case .punkRocker: values=(0x091D45,0x143C78,0xED4352,0xEDC856)
        case .haikyuu: values=(0x141516,0x282B2D,0xE89743,0xE6D7BE)
        case .blueLock: values=(0x06142C,0x113970,0x74BFFD,0xA5E45E)
        case .shinobi: values=(0x17100B,0x3D2011,0xD77331,0xB7A48A)
        case .alchemy: values=(0x260A12,0x5B1723,0xF0C55A,0xABB7C0)
        default: values=(0x10121A,0x252C3B,0xB0BBDD,0xC3A6D5)
        }
        return Palette(base:c(values.0),shade:c(values.1),accent:c(values.2),counter:c(values.3))
    }
    /// Supporting environments expand a lyric scene without repeating its hero
    /// illustration. Stable variant indexes are persisted separately from QA passes.
    static func variantNames(for style:LyricVisualStyle)->[String] {
        switch style {
        case .simple:return ["Quiet gallery", "Stone & silk", "Night architecture"]
        case .ship:return ["Coastal atlas", "Harbour after dark", "Tidal islands"]
        case .fisheyeVisual,.fisheye:return ["Optical glass", "Prism chamber", "Iridescent aperture"]
        case .visual:return ["Cobalt printshop", "Ochre cut-paper", "Electric exhibition"]
        case .constellation:return ["Deep observatory", "Nebula veil", "Lunar horizon"]
        case .spotlight:return ["Velvet auditorium", "Backstage architecture", "Balcony lights"]
        case .ribbon:return ["Woven dusk", "Silk pavilion", "Pleated rose"]
        case .divideInk:return ["Cobalt canvas", "Painted headland", "Studio wall"]
        case .sharks:return ["Bathymetric blue", "Midnight reef", "Sunken light"]
        case .moonwalk:return ["Deco after dark", "Hollywood marble", "Midnight vinyl"]
        case .sunflower:return ["Brooklyn brick", "Streetlight print", "Painted fire escape"]
        case .spiderVerse:return ["Noir architecture", "Chromatic newsprint", "Rain on glass"]
        case .punkRocker:return ["Metropolis night", "Royal concert paper", "Skyward light"]
        case .haikyuu:return ["Charcoal gym", "Arena rafters", "After-hours bleachers"]
        case .blueLock:return ["Striker tunnel", "Floodlight canopy", "Ego architecture"]
        case .shinobi:return ["Cedar & ember", "Village eaves", "Manga weather"]
        case .alchemy:return ["Crimson foundry", "Brass archive", "Steel cathedral"]
        default:return ["Painted atmosphere", "Quiet geometry", "Midnight texture"]
        }
    }
    static func variantName(for style:LyricVisualStyle,designVariant:Int)->String {
        variantNames(for:style)[min(2,max(0,designVariant))]
    }
    static func clock(for style:LyricVisualStyle)->LyricModeClockStyle {
        switch style {
        case .simple:return .minimal
        case .ship:return .splitFlap
        case .fisheyeVisual,.fisheye:return .digital
        case .visual:return .rounded
        case .constellation:return .orbit
        case .spotlight,.sharks:return .editorial
        case .ribbon:return .minimal
        case .divideInk:return .brush
        case .moonwalk:return .noir
        case .sunflower:return .manga
        case .spiderVerse:return .comic
        case .punkRocker:return .stencil
        case .haikyuu:return .varsity
        case .blueLock:return .condensed
        case .shinobi:return .shinobi
        case .alchemy:return .alchemy
        default:return .minimal
        }
    }
    /// Decorative pigment is kept outside the lyric field and the actual clock/
    /// player envelopes. These are atmosphere layers, never lyric art replicas.
    static func clearRegions(size:CGSize,protectedRects:[CGRect]=[])->[CGRect] {
        let bounds=CGRect(origin:.zero,size:size)
        let center=CGRect(x:size.width*0.18,y:size.height*0.22,width:size.width*0.64,height:size.height*0.56)
        let defaults=[CGRect(x:16,y:max(0,size.height-224),width:min(492,size.width*0.62),height:208),
            CGRect(x:max(0,size.width-368),y:max(0,size.height-470),width:min(368,size.width),height:min(470,size.height))]
        return ([center]+(protectedRects.isEmpty ? defaults:protectedRects)).compactMap { rect in
            guard [rect.minX,rect.minY,rect.width,rect.height].allSatisfy(\.isFinite),rect.width>0,rect.height>0 else{return nil}
            let value=rect.intersection(bounds);return value.isEmpty ? nil:value
        }
    }
    /// The protected rectangle is completely clear; the surrounding48points
    /// release paint gradually, so no rectangular "cutout" appears in a wash.
    private static func eraseDetails(_ c:CGContext,regions:[CGRect]) {
        c.saveGState();c.setBlendMode(.destinationOut)
        for region in regions {
            for band in stride(from:12,through:0,by:-1) {
                let padding=CGFloat(band)*4
                c.setFillColor(NSColor.white.withAlphaComponent(1/CGFloat(band+1)).cgColor)
                c.addPath(CGPath(roundedRect:region.insetBy(dx:-padding,dy:-padding),cornerWidth:22+padding,cornerHeight:22+padding,transform:nil));c.fillPath()
            }
        }
        c.restoreGState()
    }
    static func detailMask(size:CGSize,regions:[CGRect])->CGImage? {
        // A half-point mask has a48point feather and is cached until geometry
        // changes. It avoids three full Retina mask rasters per display.
        guard size.width.isFinite,size.height.isFinite,size.width>0,size.height>0,size.width<=8192,size.height<=8192 else{return nil}
        let factor:CGFloat=0.5,w=max(1,Int(ceil(size.width*factor))),h=max(1,Int(ceil(size.height*factor)))
        guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{return nil}
        c.scaleBy(x:factor,y:factor);c.setFillColor(NSColor.white.cgColor);c.fill(CGRect(origin:.zero,size:size));eraseDetails(c,regions:regions);return c.makeImage()
    }
    static func draw(context c:CGContext,style:LyricVisualStyle,size:CGSize,refinement:Int=3,designVariant:Int=0,protectedRects:[CGRect]=[]) {
        guard size.width>0,size.height>0,size.width.isFinite,size.height.isFinite else{return}
        let p=palette(for:style),u=min(size.width,size.height),stage=min(3,max(1,refinement)),variant=min(2,max(0,designVariant)),bounds=CGRect(origin:.zero,size:size)
        c.saveGState();defer{c.restoreGState()};c.clip(to:bounds);c.setFillColor(p.base.cgColor);c.fill(bounds)
        let orientation=CGFloat((style.rendererIndex*7)%13)/13
        if let wash=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[p.shade.cgColor,p.base.cgColor] as CFArray,locations:[0,1]) {
            c.drawRadialGradient(wash,startCenter:.init(x:size.width*(0.72+orientation*0.22),y:size.height*(0.10+orientation*0.18)),startRadius:0,
                endCenter:.init(x:size.width*0.64,y:size.height*0.5),endRadius:u*1.08,options:.drawsAfterEndLocation)
        }
        c.saveGState();c.beginTransparencyLayer(auxiliaryInfo:nil)
        var seed=UInt64(style.rendererIndex+37+variant*101)&*0x4D41434245415453
        func random()->CGFloat {seed=seed&*6364136223846793005&+1;return CGFloat((seed>>32)&65535)/65535}
        let direction:CGFloat
        switch style {case .ribbon,.divideInk:direction=0.34;case .shinobi,.sharks:direction = -0.17;case .moonwalk,.spotlight:direction=0.08;default:direction=0.16+orientation*0.12}
        for index in 0..<(stage==1 ? 12:stage==2 ? 28:44) {
            let x=random()*size.width,y=random()*size.height,span=u*(0.20+random()*0.62),width=u*(0.012+random()*0.050)
            let path=CGMutablePath();path.move(to:.init(x:x,y:y))
            path.addCurve(to:.init(x:x+span,y:y+span*direction),control1:.init(x:x+span*0.28,y:y-width*0.55),control2:.init(x:x+span*0.72,y:y+span*direction-width*0.2))
            path.addCurve(to:.init(x:x+span*0.90,y:y+span*direction+width*0.5),control1:.init(x:x+span*1.02,y:y+span*direction+width*0.2),control2:.init(x:x+span*0.98,y:y+span*direction+width*0.4))
            path.addCurve(to:.init(x:x,y:y+width*0.18),control1:.init(x:x+span*0.56,y:y+span*direction*0.7+width*0.4),control2:.init(x:x+span*0.22,y:y+width*0.2));path.closeSubpath()
            c.setFillColor((index%7==0 ? p.accent:p.counter).withAlphaComponent(stage==1 ? 0.010:stage==2 ? 0.012:0.014).cgColor);c.addPath(path);c.fillPath()
            if stage>=3 {
                c.setLineCap(.round);c.setLineWidth(max(0.25,u*0.0004));c.setStrokeColor(p.counter.withAlphaComponent(0.028).cgColor)
                for k in 0..<3 {let q=CGFloat(k)*width*0.12;c.move(to:.init(x:x+span*0.07,y:y+q));c.addCurve(to:.init(x:x+span*0.88,y:y+span*direction+q),control1:.init(x:x+span*0.32,y:y+q-width*0.10),control2:.init(x:x+span*0.67,y:y+span*direction*0.6+q));c.strokePath()}
            }
        }
        if stage>=2 {
            let glows:[(CGFloat,CGFloat,CGFloat,NSColor)]
            switch style {
            case .visual:glows=[(0.03,0.15,0.34,p.accent),(0.98,0.83,0.30,p.counter)]
            case .punkRocker:glows=[(0.99,0.35,0.36,p.accent),(0.04,0.04,0.30,p.counter)]
            case .haikyuu:glows=[(0.13,0.00,0.38,p.accent),(0.99,0.18,0.28,p.counter)]
            case .blueLock:glows=[(0.99,0.32,0.35,p.counter),(0.08,0.01,0.42,p.accent)]
            case .alchemy:glows=[(0.02,0.25,0.36,p.accent),(0.95,0.02,0.38,p.counter)]
            case .shinobi:glows=[(0.02,0.13,0.43,p.accent),(0.99,0.05,0.30,p.counter)]
            case .spiderVerse:glows=[(0.98,0.10,0.38,p.accent),(0.02,0.17,0.35,p.counter)]
            case .constellation:glows=[(0.03,0.08,0.32,p.accent),(0.99,0.86,0.30,p.counter)]
            case .sunflower:glows=[(0.00,0.12,0.35,p.accent),(0.99,0.12,0.40,p.counter)]
            case .moonwalk:glows=[(0.99,0.76,0.34,p.accent),(0.08,0.02,0.34,p.counter)]
            default:glows=[(0.03,0.15,0.30,p.counter),(0.98,0.08,0.35,p.accent)]
            }
            for (x,y,radius,color) in glows {
                if let glow=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[color.withAlphaComponent(stage==3 ? 0.10:0.055).cgColor,color.withAlphaComponent(0).cgColor] as CFArray,locations:[0,1]) {
                    let center=CGPoint(x:x*size.width,y:y*size.height);c.drawRadialGradient(glow,startCenter:center,startRadius:0,endCenter:center,endRadius:u*radius,options:[])
                }
            }
        }
        if stage>=3 {
            for index in 0..<840 {let x=random()*size.width,y=random()*size.height,side=u*(0.0004+random()*0.0008)
                c.setFillColor((index%3==0 ? NSColor.black:p.counter).withAlphaComponent(0.04).cgColor);c.fill(CGRect(x:x,y:y,width:side*(index%5==0 ? 3:1),height:side))}
        }
        if stage>=2 { drawEnvironment(c,style:style,size:size,variant:variant,palette:p,detail:stage==3 ? 1:0.65) }
        eraseDetails(c,regions:clearRegions(size:size,protectedRects:protectedRects));c.endTransparencyLayer();c.restoreGState()
    }
    /// Supporting architecture lives on the canvas perimeter. Its perspective,
    /// material and scale differ from the foreground lyric props; the final
    /// feathered exclusion mask remains the authority for text/UI clearance.
    private static func drawEnvironment(_ c:CGContext,style:LyricVisualStyle,size:CGSize,variant:Int,palette p:Palette,detail:CGFloat) {
        let w=size.width,h=size.height,u=min(w,h),v=CGFloat(variant)
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x*w,y:y*h)}
        func stroke(_ path:CGPath,_ color:NSColor,_ alpha:CGFloat=0.18,_ width:CGFloat=0.0012) {
            c.saveGState();c.setLineCap(.round);c.setLineJoin(.round)
            c.addPath(path);c.setStrokeColor(color.withAlphaComponent(alpha*detail*0.22).cgColor);c.setLineWidth(max(1,u*width*4));c.strokePath()
            c.addPath(path);c.setStrokeColor(color.withAlphaComponent(min(0.36,alpha*1.28)*detail).cgColor);c.setLineWidth(max(0.8,u*width*1.18));c.strokePath();c.restoreGState()
        }
        func lines(_ pts:[CGPoint],_ color:NSColor,_ alpha:CGFloat=0.18,_ width:CGFloat=0.0012,close:Bool=false) {
            guard let first=pts.first else{return};let path=CGMutablePath();path.move(to:first);pts.dropFirst().forEach{path.addLine(to:$0)};if close{path.closeSubpath()};stroke(path,color,alpha,width)
        }
        func slab(_ pts:[CGPoint],_ color:NSColor,_ alpha:CGFloat=0.12) {
            let path=CGMutablePath();path.addLines(between:pts);path.closeSubpath();c.addPath(path);c.setFillColor(color.withAlphaComponent(min(0.36,alpha*1.28)*detail).cgColor);c.fillPath()
        }
        func ellipse(_ center:CGPoint,_ rx:CGFloat,_ ry:CGFloat,_ color:NSColor,_ alpha:CGFloat=0.16,_ width:CGFloat=0.001) {
            stroke(CGPath(ellipseIn:CGRect(x:center.x-rx,y:center.y-ry,width:rx*2,height:ry*2),transform:nil),color,alpha,width)
        }
        func curve(_ a:CGPoint,_ b:CGPoint,_ c1:CGPoint,_ c2:CGPoint,_ color:NSColor,_ alpha:CGFloat=0.16,_ width:CGFloat=0.001) {
            let path=CGMutablePath();path.move(to:a);path.addCurve(to:b,control1:c1,control2:c2);stroke(path,color,alpha,width)
        }
        func seam(_ x:CGFloat,_ y:CGFloat,_ length:CGFloat,_ angle:CGFloat,_ color:NSColor,_ alpha:CGFloat=0.15) {
            let dx=cos(angle)*length*u,dy=sin(angle)*length*u
            lines([q(x,y),CGPoint(x:x*w+dx,y:y*h+dy)],color,alpha)
        }
        func rivet(_ x:CGFloat,_ y:CGFloat,_ color:NSColor) {
            let center=q(x,y);ellipse(center,u*0.003,u*0.003,color,0.22)
            lines([CGPoint(x:center.x-u*0.002,y:center.y),CGPoint(x:center.x+u*0.002,y:center.y)],color,0.20,0.0006)
        }
        func floor(_ horizon:CGFloat,_ spacing:CGFloat,_ color:NSColor,_ alpha:CGFloat=0.15) {
            for i in -7...7 {lines([q(0.5,horizon),q(0.5+CGFloat(i)*spacing,-0.05)],color,alpha)}
            for j in 0..<7 {let f=CGFloat(j)/6,y=horizon*(1-pow(1-f,2));lines([q(-0.02,y),q(1.02,y)],color,alpha*(1-f*0.45))}
        }
        func beams(_ top:CGFloat,_ color:NSColor,_ alpha:CGFloat=0.14) {
            for j in 0..<7 {let x=CGFloat(j)/6;lines([q(x,1.04),q(0.5+(x-0.5)*0.76,top)],color,alpha)}
            for j in 0..<4 {let y=top+CGFloat(j)*(1.05-top)/3;lines([q(0,y),q(1,y)],color,alpha)}
        }
        c.saveGState();defer{c.restoreGState()};c.setLineCap(.round);c.setLineJoin(.round)
        // Broad matte/faceted forms provide readable material at thumbnail scale;
        // fine linework below carries craft when viewed at native resolution.
        // All forms share the same final quiet-zone mask as the painted texture.
        switch style {
        case .blueLock:
            for side in [CGFloat(0),1] {
                let sign:CGFloat=side==0 ? 1:-1,depth=0.12+v*0.018
                slab([q(side,-0.04),q(side+sign*depth,0.06),q(side+sign*(depth-0.025),0.78),q(side,1.02)],p.counter,0.028)
                slab([q(side,-0.04),q(side+sign*0.075,0.02),q(side+sign*0.045,0.81),q(side,1.02)],NSColor.black,0.32)
                slab([q(side+sign*0.075,0.02),q(side+sign*depth,0.06),q(side+sign*(depth-0.025),0.78),q(side+sign*0.045,0.81)],p.accent,0.10)
                for i in 0..<3 {let y=0.20+CGFloat(i)*0.14,xx=side+sign*(0.032+CGFloat(i%2)*0.015)
                    slab([q(xx,y),q(xx+sign*0.032,y+0.008),q(xx+sign*0.030,y+0.037),q(xx,y+0.029)],p.counter,variant==1 ? 0.13:0.065)
                    lines([q(xx,y+0.029),q(xx+sign*0.030,y+0.037)],p.counter,0.26,0.0014)
                }
            }
            if variant==1 {slab([q(0.15,0.98),q(0.85,0.98),q(0.76,0.91),q(0.24,0.91)],NSColor.black,0.25)}
        case .haikyuu:
            if variant==0 {
                for i in -8...8 {let x=0.5+CGFloat(i)*0.08
                    slab([q(0.5+(x-0.5)*0.22,0.20),q(0.5+(x+0.071-0.5)*0.22,0.20),q(x+0.071,-0.03),q(x,-0.03)],i%3==0 ? p.counter:p.accent,i%2==0 ? 0.075:0.032)
                    for k in 0..<3 {let off=CGFloat(k)*0.014;lines([q(0.5+(x+off-0.5)*0.22,0.20),q(x+off,-0.03)],p.counter,0.055,0.0006)}
                }
            } else if variant==1 {
                for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                    slab([q(side,1),q(side+sign*0.18,0.96),q(side+sign*0.10,0.19),q(side,0.09)],NSColor.black,0.37)
                    slab([q(side+sign*0.10,0.19),q(side+sign*0.18,0.96),q(side+sign*0.20,0.94),q(side+sign*0.13,0.19)],p.counter,0.08)
                }
            } else {
                for side in [CGFloat(0),1] {for i in 0..<7 {let y=0.015+CGFloat(i)*0.026,inner=0.07+CGFloat(i)*0.02,sign:CGFloat=side==0 ? 1:-1
                    slab([q(side,y),q(side+sign*inner,y),q(side+sign*(inner+0.018),y+0.018),q(side,y+0.018)],i%2==0 ? p.counter:p.accent,0.06)
                    slab([q(side,y+0.018),q(side+sign*(inner+0.018),y+0.018),q(side+sign*(inner+0.018),y+0.026),q(side,y+0.026)],NSColor.black,0.26)
                }}
            }
        case .alchemy:
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                slab([q(side,0),q(side+sign*0.13,0),q(side+sign*(variant==2 ? 0.10:0.075),0.88),q(side,1.04)],NSColor.black,0.36)
                slab([q(side+sign*0.03,0),q(side+sign*0.055,0),q(side+sign*0.055,0.95),q(side+sign*0.03,0.97)],p.counter,0.075)
                slab([q(side+sign*0.055,0),q(side+sign*0.075,0),q(side+sign*0.075,0.93),q(side+sign*0.055,0.95)],p.accent,0.055)
                for j in 0..<6 {let y=0.04+CGFloat(j)*0.145;slab([q(side+sign*0.01,y),q(side+sign*0.16,y+0.035),q(side+sign*0.16,y+0.054),q(side+sign*0.01,y+0.019)],p.counter,0.055)}
            }
        case .moonwalk:
            if variant<2 {
                for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                    slab([q(side,0),q(side+sign*0.14,0),q(side+sign*0.14,0.84),q(side+sign*0.02,0.95)],NSColor.black,0.30)
                    for i in 0..<4 {let x=side+sign*(0.018+CGFloat(i)*0.031)
                        slab([q(x,0),q(x+sign*0.012,0),q(x+sign*0.012,0.88-CGFloat(i)*0.025),q(x,0.90-CGFloat(i)*0.025)],p.accent,0.09)
                    }
                }
            } else {
                let d=CGMutablePath();d.addEllipse(in:CGRect(x:w*0.76,y:-u*0.14,width:u*0.56,height:u*0.56));c.addPath(d);c.setFillColor(NSColor.black.withAlphaComponent(0.30*detail).cgColor);c.fillPath()
            }
        case .shinobi:
            if variant==0 {
                for side in [CGFloat(0.015),0.985] {let sign:CGFloat=side<0.5 ? 1:-1
                    for i in 0..<5 {let x=side+sign*CGFloat(i)*0.026,height=0.23+CGFloat((i*3+1)%5)*0.074
                        var points=[q(x-0.018,0),q(x+0.018,0)]
                        for j in 0..<7 {let y=CGFloat(j)*height/7,span=(height-y)*0.12;points.append(q(x+span,y));points.append(q(x+span*0.25,y+height*0.10))}
                        points.append(q(x,height));for j in (0..<7).reversed() {let y=CGFloat(j)*height/7,span=(height-y)*0.12;points.append(q(x-span*0.25,y+height*0.10));points.append(q(x-span,y))}
                        slab(points,NSColor.black,0.31)
                    }
                }
            } else if variant==1 {
                for side in [CGFloat(0.025),0.975] {let sign:CGFloat=side<0.5 ? 1:-1
                    for j in 0..<3 {let y=0.10+CGFloat(j)*0.24
                        slab([q(side-0.03*sign,y),q(side+0.14*sign,y+0.055),q(side+0.035*sign,y+0.12),q(side-0.05*sign,y+0.075)],NSColor.black,0.27)
                        slab([q(side-0.03*sign,y),q(side+0.14*sign,y+0.055),q(side+0.13*sign,y+0.078),q(side-0.025*sign,y+0.023)],p.accent,0.075)
                    }
                }
            } else {slab([q(-0.05,0),q(-0.05,0.17),q(0.08,0.20),q(0.19,0.13),q(0.30,0.15),q(0.46,0.03),q(1.05,0.05),q(1.05,-0.03)],NSColor.black,0.23)}
        case .spiderVerse,.sunflower:
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                slab([q(side,0),q(side+sign*(variant==1 ? 0.10:0.14),0),q(side+sign*0.10,0.67),q(side,0.84)],NSColor.black,0.32)
                slab([q(side+sign*0.10,0),q(side+sign*0.14,0),q(side+sign*0.10,0.67),q(side+sign*0.075,0.64)],style == .sunflower ? p.accent:p.counter,0.06)
            }
        case .punkRocker:
            if variant==0 {
                for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                    slab([q(side,-0.03),q(side+sign*0.13,-0.03),q(side+sign*0.13,0.34),q(side+sign*0.075,0.38),q(side+sign*0.04,0.36),q(side+sign*0.04,0.28),q(side,0.29)],p.counter,0.035)
                    slab([q(side,-0.03),q(side+sign*0.075,-0.03),q(side+sign*0.075,0.38),q(side+sign*0.04,0.36),q(side+sign*0.04,0.28),q(side,0.29)],NSColor.black,0.30)
                    for j in 0..<6 {let x=side+sign*(0.013+CGFloat(j)*0.017);lines([q(x,0),q(x,0.25+CGFloat(j%2)*0.06)],p.counter,0.10,0.0012)}
                }
            } else if variant==2 {
                slab([q(-0.04,1.06),q(0.05,1.06),q(0.26,-0.05),q(0.09,-0.05)],p.counter,0.04)
                slab([q(1.04,1.06),q(0.98,1.06),q(0.72,-0.05),q(0.88,-0.05)],p.accent,0.045)
            }
        case .spotlight:
            if variant==0 {
                for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                    for i in 0..<6 {let x=side+sign*CGFloat(i)*0.026,path=CGMutablePath()
                        path.move(to:q(x,-0.05));path.addCurve(to:q(x,1.05),control1:q(x+sign*0.035,0.32),control2:q(x-sign*0.025,0.75));path.addLine(to:q(x+sign*0.022,1.05));path.addCurve(to:q(x+sign*0.022,-0.05),control1:q(x-sign*0.006,0.72),control2:q(x+sign*0.05,0.30));path.closeSubpath();c.addPath(path);c.setFillColor(NSColor.black.withAlphaComponent((i%2==0 ? 0.28:0.12)*detail).cgColor);c.fillPath()
                    }
                }
            } else {for side in [CGFloat(0.02),0.98] {slab([q(side-0.018,0),q(side+0.018,0),q(side+0.018,1),q(side-0.018,1)],NSColor.black,0.28)}}
        case .ship,.divideInk:
            if variant==1 || style == .ship && variant==2 {
                for i in 0..<3 {let dy=CGFloat(i)*0.015;slab([q(-0.04,-0.03),q(-0.04,0.07+dy),q(0.035,0.10+dy),q(0.10,0.16+dy),q(0.16,0.15+dy),q(0.22,0.09+dy),q(0.28,0.06+dy),q(0.39,0.07+dy),q(0.48,-0.03)],i==1 ? p.accent:p.shade,0.10)}
            }
        case .sharks:
            if variant==1 {for side in [CGFloat(0.03),0.97] {let sign:CGFloat=side<0.5 ? 1:-1;for i in 0..<8 {let x=side+sign*CGFloat(i)*0.013,y=0.08+CGFloat((i*3)%5)*0.026
                slab([q(x,0),q(x+sign*0.007,y*0.4),q(x+sign*0.02,y*0.9),q(x+sign*0.008,y),q(x-sign*0.015,y*0.6),q(x-sign*0.006,0)],NSColor.black,0.28)
            }}}
        case .ribbon:
            for side in [CGFloat(0.02),0.98] {let sign:CGFloat=side<0.5 ? 1:-1
                let path=CGMutablePath();path.move(to:q(side,-0.04));path.addCurve(to:q(side+sign*0.05,1.05),control1:q(side+sign*0.14,0.3),control2:q(side-sign*0.07,0.73));path.addLine(to:q(side+sign*0.12,1.05));path.addCurve(to:q(side+sign*0.07,-0.04),control1:q(side+sign*0.02,0.72),control2:q(side+sign*0.18,0.29));path.closeSubpath();c.addPath(path);c.setFillColor(p.accent.withAlphaComponent(0.055*detail).cgColor);c.fillPath()
            }
        default:break
        }
        switch style {
        case .simple:
            if variant==0 {
                // Quiet gallery framing: material reveals, never a second hero.
                for i in 0..<5 {let x=0.035+CGFloat(i)*0.012;lines([q(x,0.10),q(x,0.91),q(0.35,0.91)],p.counter,0.045+CGFloat(i)*0.008)}
                slab([q(0.85,0.03),q(1.02,0.10),q(1.02,0.84),q(0.91,0.80)],p.counter,0.035)
            } else if variant==1 {
                for i in 0..<9 {let y=0.04+CGFloat(i)*0.022;curve(q(-0.05,y),q(1.05,y+0.015),q(0.18,y+0.035),q(0.72,y-0.025),p.counter,0.08,0.0008)}
                for i in 0..<3 {ellipse(q(0.91,0.88),u*(0.10+CGFloat(i)*0.012),u*(0.035+CGFloat(i)*0.004),p.accent,0.07)}
            } else {
                lines([q(0.025,0.02),q(0.025,0.94),q(0.60,0.94)],p.counter,0.12)
                lines([q(0.05,0.02),q(0.05,0.90),q(0.32,0.90)],p.accent,0.08)
                floor(0.16,0.16,p.counter,0.055)
            }
        case .ship:
            if variant==0 {
                for j in 0..<11 {let y=CGFloat(j)*0.018;curve(q(-0.05,y+0.01),q(1.04,y+0.035),q(0.21,y+0.11),q(0.73,y-0.04),p.accent,0.17-CGFloat(j)*0.007)}
                for j in 0..<4 {let d=CGFloat(j)*0.014;lines([q(0.035-d,0.14),q(0.08-d,0.22),q(0.15+d,0.20),q(0.19+d,0.13),q(0.12,0.07)],p.counter,0.15,0.0008,close:true)}
            } else if variant==1 {
                slab([q(-0.02,0.10),q(0.08,0.24),q(0.14,0.25),q(0.19,0.13),q(0.30,0.03)],p.counter,0.10)
                for i in 0..<7 {let x=0.03+CGFloat(i)*0.025;lines([q(x,0.02),q(x,0.13+sin(CGFloat(i))*0.02)],p.accent,0.17)}
                lines([q(0.90,0.05),q(0.90,0.33),q(0.925,0.36),q(0.95,0.33),q(0.95,0.05)],p.counter,0.20,0.0014,close:true)
                curve(q(0.92,0.34),q(0.60,0.91),q(0.72,0.58),q(0.71,0.85),p.counter,0.12)
            } else {
                for i in 0..<9 {let y=CGFloat(i)*0.015;curve(q(0.73,0.02+y),q(1.06,0.23+y),q(0.79,0.13+y),q(0.92,0.10+y),p.accent,0.19-CGFloat(i)*0.01)}
                for i in 0..<4 {let x=0.01+CGFloat(i)*0.03;curve(q(x,-0.03),q(x+0.07,0.86),q(x+0.11,0.18),q(x-0.06,0.58),p.counter,0.11)}
            }
        case .fisheyeVisual,.fisheye:
            let center=q(variant==1 ? 0.92:0.08,variant==2 ? 0.17:0.86)
            if variant==0 {
                for i in 0..<9 {ellipse(center,u*(0.12+CGFloat(i)*0.024),u*(0.046+CGFloat(i)*0.008),i%3==0 ? p.counter:p.accent,0.18-CGFloat(i)*0.01)}
                for i in 0..<5 {curve(q(-0.03,0.04+CGFloat(i)*0.013),q(1.04,0.17+CGFloat(i)*0.02),q(0.23,0.26),q(0.81,-0.15),p.counter,0.13)}
            } else if variant==1 {
                for i in 0..<7 {let x=0.015+CGFloat(i)*0.025;slab([q(x,0.03),q(x+0.012,0.08),q(x+0.07,0.94),q(x+0.045,0.98)],i%2==0 ? p.accent:p.counter,0.055)}
                for i in 0..<5 {let d=CGFloat(i)*0.022;lines([q(0.82+d,-0.05),q(0.91+d,0.55),q(0.81+d,1.05)],p.counter,0.15)}
            } else {
                for i in 0..<18 {let angle=CGFloat(i)*0.22;seam(0.88,0.10,0.36,angle,p.accent,0.13)}
                for i in 0..<6 {ellipse(center,u*(0.14+CGFloat(i)*0.016),u*(0.14+CGFloat(i)*0.016),p.counter,0.12)}
            }
        case .visual:
            if variant==0 {
                slab([q(-0.03,0.04),q(0.13,0.03),q(0.22,0.15),q(0.09,0.26),q(-0.03,0.20)],p.accent,0.23)
                for i in 0..<6 {let y=0.08+CGFloat(i)*0.024;curve(q(-0.04,y),q(0.27,y+0.035),q(0.04,y+0.06),q(0.18,y-0.02),p.counter,0.20)}
                for i in 0..<13 {let x=0.70+CGFloat(i)*0.022;lines([q(x,0.91),q(x+0.07,1.03)],p.accent,0.22,0.0018)}
            } else if variant==1 {
                let strips:[(CGFloat,CGFloat,CGFloat,CGFloat)]=[(0.015,0.05,0.13,0.17),(0.77,0.02,0.26,0.12),(0.35,0.91,0.25,0.09)]
                for (x,y,ww,hh) in strips {slab([q(x,y),q(x+ww,y+0.014),q(x+ww-0.012,y+hh),q(x-0.018,y+hh-0.015)],p.accent,0.20)}
                for j in 0..<20 {let x=0.78+CGFloat(j%5)*0.037,y=0.025+CGFloat(j/5)*0.029;ellipse(q(x,y),u*0.006,u*0.006,p.counter,0.19)}
            } else {
                for i in 0..<8 {let x=CGFloat(i)*0.025;lines([q(0.02+x,0.03),q(0.02+x,0.18+x),q(0.33+x,0.18+x)],p.accent,0.15,0.0016)}
                for i in 0..<4 {ellipse(q(0.91,0.13),u*(0.08+CGFloat(i)*0.014),u*(0.08+CGFloat(i)*0.014),p.counter,0.22)}
                slab([q(0.39,0.92),q(0.62,0.97),q(0.68,0.93),q(0.45,0.88)],p.accent,0.15)
            }
        case .constellation:
            if variant==0 {
                for i in 0..<6 {let d=CGFloat(i)*0.015;curve(q(-0.10,0.09+d),q(1.07,0.18+d),q(0.27,0.30+d),q(0.67,-0.02+d),p.counter,0.10,0.0018)}
                for i in 0..<5 {ellipse(q(0.90,0.91),u*(0.12+CGFloat(i)*0.016),u*(0.035+CGFloat(i)*0.006),p.accent,0.15)}
            } else if variant==1 {
                for i in 0..<11 {let x=0.015+CGFloat(i)*0.013;curve(q(x,-0.06),q(x+0.07,1.05),q(x+0.11,0.25),q(x-0.04,0.78),i%4==0 ? p.accent:p.counter,0.06+CGFloat(i%3)*0.015,0.005)}
            } else {
                let path=CGMutablePath();path.move(to:q(-0.05,0.04));path.addQuadCurve(to:q(1.05,0.04),control:q(0.50,0.34));stroke(path,p.counter,0.20,0.0012)
                for i in 0..<6 {let y=CGFloat(i)*0.018;curve(q(-0.05,y-0.02),q(1.05,y-0.02),q(0.28,y+0.08),q(0.73,y+0.07),p.accent,0.09)}
            }
            // Dust is a disconnected sky field, not a second lyric constellation.
            for i in 0..<90 {let x=CGFloat((i*67+19)%997)/997,y=CGFloat((i*173+59)%991)/991,r=u*(i%9==0 ? 0.0012:0.00055);c.setFillColor((i%8==0 ? p.accent:p.counter).withAlphaComponent((i%9==0 ? 0.25:0.12)*detail).cgColor);c.fillEllipse(in:CGRect(x:x*w,y:y*h,width:r,height:r))}
        case .spotlight:
            if variant==0 {
                for side in [CGFloat(0),1] {for i in 0..<8 {let x=side==0 ? CGFloat(i)*0.017:1-CGFloat(i)*0.017;curve(q(x,-0.05),q(x+0.012,1.05),q(x+0.035,0.32),q(x-0.035,0.73),i%2==0 ? p.accent:p.counter,0.10,0.003)}}
            } else if variant==1 {
                for side in [CGFloat(0.045),0.955] {lines([q(side,0.02),q(side,0.97)],p.counter,0.20,0.0018);for i in 0..<6 {let y=0.10+CGFloat(i)*0.14;lines([q(side-0.035,y),q(side+0.035,y+0.12),q(side-0.035,y+0.12),q(side+0.035,y+0.24)],p.accent,0.15)}}
                beams(0.88,p.counter,0.10)
            } else {
                for i in 0..<6 {let y=0.015+CGFloat(i)*0.021;curve(q(-0.03,y),q(1.03,y),q(0.3,y+0.055),q(0.70,y+0.055),p.accent,0.16)}
                for i in 0..<27 {ellipse(q(0.025+CGFloat(i)*0.036,0.04+sin(CGFloat(i))*0.006),u*0.0018,u*0.0018,p.counter,0.35)}
            }
        case .ribbon:
            if variant==0 {
                for i in 0..<16 {let x=0.005+CGFloat(i)*0.012;curve(q(x,-0.03),q(x+0.015,1.03),q(x+0.08,0.24),q(x-0.07,0.76),i%5==0 ? p.counter:p.accent,0.12,0.0014)}
                for i in 0..<7 {let y=CGFloat(i)*0.024;curve(q(0.63,y),q(1.03,y+0.05),q(0.77,y+0.07),q(0.88,y-0.01),p.counter,0.15)}
            } else if variant==1 {
                for i in 0..<7 {let d=CGFloat(i)*0.02;lines([q(-0.04+d,0.03),q(0.06+d,0.95),q(0.94-d,0.95),q(1.04-d,0.03)],p.accent,0.11,0.002)}
            } else {
                for side in [CGFloat(0),1] {for i in 0..<12 {let x=side==0 ? CGFloat(i)*0.014:1-CGFloat(i)*0.014;curve(q(x,-0.05),q(x,1.05),q(x+(side==0 ? 0.10:-0.10),0.25),q(x+(side==0 ? -0.08:0.08),0.76),i%3==0 ? p.counter:p.accent,0.16,0.0017)}}
            }
        case .divideInk:
            if variant==0 {
                for i in 0..<7 {let y=CGFloat(i)*0.025;curve(q(-0.05,y),q(0.42,y+0.09),q(0.11,y+0.06),q(0.28,y+0.015),p.accent,0.12,0.016-CGFloat(i)*0.001)}
                for i in 0..<13 {seam(0.81+CGFloat(i%3)*0.04,0.04+CGFloat(i/3)*0.028,0.10,0.26,p.counter,0.11)}
            } else if variant==1 {
                for i in 0..<7 {let d=CGFloat(i)*0.014;curve(q(-0.02,0.03+d),q(1.02,0.06+d),q(0.20,0.29+d),q(0.70,-0.05+d),p.counter,0.14,0.002)}
                slab([q(0.015,0.08),q(0.09,0.19),q(0.18,0.17),q(0.26,0.04),q(0.35,-0.03)],p.accent,0.16)
            } else {
                for i in 0..<15 {let x=CGFloat(i)*0.012;curve(q(-0.03+x,0.20),q(0.14+x,1.03),q(0.11+x,0.40),q(-0.01+x,0.80),p.accent,0.09,0.007)}
                for i in 0..<6 {seam(0.66+CGFloat(i)*0.05,0.025,0.18,0.10+CGFloat(i)*0.09,p.counter,0.19)}
            }
        case .sharks:
            if variant==0 {
                for i in 0..<13 {let d=CGFloat(i)*0.018;curve(q(-0.08,0.05+d),q(1.04,0.02+d),q(0.27,0.34+d),q(0.68,-0.11+d),p.accent,0.16-CGFloat(i)*0.005)}
            } else if variant==1 {
                for side in [CGFloat(0.04),0.96] {for i in 0..<7 {let x=side+(side<0.5 ? 1:-1)*CGFloat(i)*0.014,height=0.08+CGFloat(i%4)*0.055;curve(q(x,0),q(x+0.01,height),q(x-0.026,height*0.35),q(x+0.035,height*0.7),p.accent,0.21,0.002);seam(x,height*0.52,0.035,side<0.5 ? 0.45:2.7,p.counter,0.16)}}
            } else {
                for i in 0..<6 {let x=0.08+CGFloat(i)*0.17;slab([q(x-0.015,1.05),q(x+0.012,1.05),q(x+0.19,-0.05),q(x-0.10,-0.05)],p.accent,0.025+CGFloat(i%2)*0.012)}
                for i in 0..<5 {ellipse(q(0.91,0.17),u*(0.03+CGFloat(i)*0.017),u*(0.008+CGFloat(i)*0.005),p.counter,0.14)}
            }
        case .moonwalk:
            if variant==0 {
                for side in [CGFloat(0),1] {for i in 0..<5 {let x=side==0 ? 0.025+CGFloat(i)*0.024:0.975-CGFloat(i)*0.024;lines([q(x,0.02),q(x,0.91-CGFloat(i)*0.025),q(0.5,0.98-CGFloat(i)*0.025)],p.accent,0.18,0.0012)}}
                floor(0.16,0.16,p.counter,0.10)
            } else if variant==1 {
                for i in 0..<8 {let d=CGFloat(i)*0.012;lines([q(0.03+d,0.03),q(0.03+d,0.84-d),q(0.5,1.04-d),q(0.97-d,0.84-d),q(0.97-d,0.03)],i%3==0 ? p.counter:p.accent,0.14,0.0014)}
            } else {
                for i in 0..<22 {ellipse(q(0.93,0.11),u*(0.085+CGFloat(i)*0.009),u*(0.085+CGFloat(i)*0.009),i%6==0 ? p.accent:p.counter,0.09,0.0007)}
                for i in 0..<7 {seam(0.025+CGFloat(i)*0.017,0.02,0.29,1.2,p.accent,0.14)}
            }
        case .sunflower:
            if variant==0 {
                for j in 0..<8 {let y=0.015+CGFloat(j)*0.025;lines([q(-0.02,y),q(0.16,y)],p.counter,0.20);for i in 0..<4 {let x=CGFloat(i)*0.047+(j%2==0 ? 0:0.023);lines([q(x,y),q(x,y+0.025)],p.accent,0.14)}}
                for i in 0..<6 {let x=0.84+CGFloat(i)*0.025;lines([q(x,0.03),q(x,0.88)],p.accent,0.08)}
            } else if variant==1 {
                for i in 0..<18 {let x=0.70+CGFloat(i%6)*0.056,y=0.012+CGFloat(i/6)*0.045;ellipse(q(x,y),u*(0.003+CGFloat(i%3)*0.002),u*(0.003+CGFloat(i%3)*0.002),i%2==0 ? p.accent:p.counter,0.15)}
                for i in 0..<5 {let y=0.88+CGFloat(i)*0.025;curve(q(-0.03,y),q(1.05,y+0.01),q(0.3,y+0.06),q(0.74,y-0.02),p.counter,0.09)}
            } else {
                for side in [CGFloat(0.035),0.965] {for j in 0..<6 {let y=0.04+CGFloat(j)*0.15;lines([q(side-0.035,y),q(side+0.035,y),q(side+0.035,y+0.075),q(side-0.035,y+0.075)],p.accent,0.18,0.0015);lines([q(side-0.025,y),q(side+0.025,y+0.075)],p.counter,0.16)}}
            }
        case .spiderVerse:
            if variant==0 {
                for side in [CGFloat(0),1] {for j in 0..<5 {let offset=CGFloat(j)*0.022,x=side==0 ? offset:1-offset;lines([q(x,0),q(x,0.82+offset),q(side==0 ? 0.23:0.77,1.02)],j%2==0 ? p.accent:p.counter,0.13,0.0014)}}
                floor(0.14,0.20,p.counter,0.08)
            } else if variant==1 {
                for side in [CGFloat(0.035),0.965] {for j in 0..<13 {for i in 0..<5 {let x=side+(side<0.5 ? 1:-1)*CGFloat(i)*0.018,y=0.025+CGFloat(j)*0.078,r=u*(0.0015+CGFloat((j+i)%4)*0.0007);c.setFillColor((j%3==0 ? p.accent:p.counter).withAlphaComponent(0.19*detail).cgColor);c.fillEllipse(in:CGRect(x:x*w,y:y*h,width:r*2,height:r*2))}}}
                slab([q(0.18,-0.02),q(0.64,0.02),q(0.59,0.08),q(0.12,0.03)],p.accent,0.11)
            } else {
                for i in 0..<18 {let x=0.01+CGFloat(i%4)*0.027,y=CGFloat(i/4)*0.22;curve(q(x,y),q(x+0.008,y+0.16),q(x-0.009,y+0.06),q(x+0.015,y+0.12),i%4==0 ? p.accent:p.counter,0.14,0.0008)}
                for i in 0..<9 {let x=0.75+CGFloat(i)*0.035;lines([q(x,-0.03),q(x+0.03,0.24)],p.accent,0.08,0.0025)}
            }
        case .punkRocker:
            if variant==0 {
                // Recessed, asymmetric city facades expand the original hope
                // scene; there is no second crest, cape or foreground skyline.
                for side in [CGFloat(0),1] {for i in 0..<4 {
                    let sign:CGFloat=side==0 ? 1:-1,x=side+sign*CGFloat(i)*0.037,roof=0.10+CGFloat((i*3+1)%5)*0.032
                    slab([q(x,-0.02),q(x+sign*0.034,-0.02),q(x+sign*0.034,roof),q(x+sign*0.007,roof+0.028),q(x,roof+0.01)],p.counter,0.055)
                    lines([q(x,0),q(x,roof+0.01),q(x+sign*0.007,roof+0.028),q(x+sign*0.034,roof)],p.counter,0.20,0.0012)
                    lines([q(x+sign*0.034,roof),q(x+sign*0.034,0)],p.accent,0.14,0.001)
                    for row in 0..<4 {for col in 0..<2 {let xx=x+sign*(0.009+CGFloat(col)*0.012),yy=0.025+CGFloat(row)*roof*0.19
                        lines([q(xx,yy),q(xx+sign*0.004,yy)],p.counter,(row+col+i)%3==0 ? 0.26:0.09,0.0018)}}
                }}
                for i in 0..<7 {seam(0.31+CGFloat(i)*0.07,0.95,0.16,0.20,p.counter,0.14)}
            } else if variant==1 {
                let corners:[(CGFloat,CGFloat,CGFloat)]=[(0.03,0.04,0.12),(0.80,0.02,-0.12),(0.34,0.94,0.04)]
                for (x,y,a) in corners {c.saveGState();c.translateBy(x:x*w,y:y*h);c.rotate(by:a);slab([.zero,CGPoint(x:w*0.19,y:0),CGPoint(x:w*0.20,y:h*0.15),CGPoint(x:-w*0.01,y:h*0.13)],p.accent,0.16);for j in 0..<9 {let yy=CGFloat(j)*h*0.016;lines([CGPoint(x:0,y:yy),CGPoint(x:w*0.19,y:yy+u*0.004)],p.counter,0.08,0.0007)};c.restoreGState()}
            } else {
                for i in 0..<11 {let x=CGFloat(i)*0.11;lines([q(0.5,1.18),q(x,-0.04)],i%3==0 ? p.accent:p.counter,0.09+CGFloat(i%3)*0.025,0.0017)}
                for i in 0..<6 {let y=0.015+CGFloat(i)*0.018;curve(q(-0.05,y),q(1.05,y+0.01),q(0.33,y+0.04),q(0.70,y-0.02),p.accent,0.12)}
            }
        case .haikyuu:
            if variant==0 {
                floor(0.20,0.09,p.accent,0.16)
                for side in [CGFloat(0.045),0.955] {for j in 0..<4 {let y=0.05+CGFloat(j)*0.18;lines([q(side,y),q(side,y+0.13)],p.counter,0.15,0.0024)}}
            } else if variant==1 {
                beams(0.83,p.counter,0.18)
                for side in [CGFloat(0.025),0.975] {for j in 0..<5 {let y=0.10+CGFloat(j)*0.18;lines([q(side,y),q(side+(side<0.5 ? 0.06:-0.06),y+0.14)],p.accent,0.15,0.002)}}
            } else {
                for side in [CGFloat(0),1] {for j in 0..<7 {let y=0.015+CGFloat(j)*0.027;let inner=0.06+CGFloat(j)*0.019;lines([q(side,y),q(side==0 ? inner:1-inner,y),q(side==0 ? inner+0.018:1-inner-0.018,y+0.022)],j%3==0 ? p.accent:p.counter,0.18,0.0017)}}
            }
        case .blueLock:
            if variant==0 {
                for i in 0..<7 {let d=CGFloat(i)*0.025;lines([q(-0.03+d,0.01),q(0.02+d,0.83-d),q(0.5,1.10-d),q(0.98-d,0.83-d),q(1.03-d,0.01)],i%4==0 ? p.counter:p.accent,0.20-CGFloat(i)*0.013,0.0016)}
                for side in [CGFloat(0.03),0.97] {for j in 0..<7 {rivet(side,0.05+CGFloat(j)*0.11,p.counter)}}
            } else if variant==1 {
                beams(0.84,p.accent,0.19)
                for side in [CGFloat(0.045),0.955] {for j in 0..<6 {let y=0.07+CGFloat(j)*0.14;lines([q(side-0.02,y),q(side+0.02,y),q(side+0.02,y+0.045),q(side-0.02,y+0.045)],p.counter,0.20,0.0008,close:true)}}
            } else {
                for side in [CGFloat(0),1] {for i in 0..<10 {let d=CGFloat(i)*0.018,xx=side==0 ? d:1-d;lines([q(xx,-0.02),q(xx+(side==0 ? 0.09:-0.09),0.31),q(xx+(side==0 ? 0.04:-0.04),0.73),q(xx+(side==0 ? 0.15:-0.15),1.04)],i%4==0 ? p.counter:p.accent,0.16,0.0011)}}
                for i in 0..<8 {let x=0.22+CGFloat(i)*0.082;lines([q(x,0.96),q(x+0.028,1.04)],p.counter,0.22,0.0024)}
            }
        case .shinobi:
            if variant==0 {
                for side in [CGFloat(0.015),0.985] {for i in 0..<5 {let x=side+(side<0.5 ? 1:-1)*CGFloat(i)*0.025,height=0.17+CGFloat((i*3)%5)*0.09;lines([q(x,0),q(x,height)],p.counter,0.16,0.002);for k in 0..<5 {let y=height*(0.20+CGFloat(k)*0.15),span=(height-y)*0.13;lines([q(x-span,y),q(x,y+height*0.10),q(x+span,y)],p.accent,0.13,0.0016)}}}
            } else if variant==1 {
                for side in [CGFloat(0.025),0.975] {for j in 0..<4 {let y=0.06+CGFloat(j)*0.22,sgn:CGFloat=side<0.5 ? 1:-1;lines([q(side-0.02*sgn,y),q(side+0.12*sgn,y+0.07),q(side+0.02*sgn,y+0.11),q(side-0.04*sgn,y+0.08)],p.accent,0.18,0.0017);for i in 0..<6 {let x=side+CGFloat(i)*0.016*sgn;lines([q(x,y+0.045),q(x+0.035*sgn,y+0.09)],p.counter,0.12)}}}
            } else {
                for i in 0..<8 {let y=CGFloat(i)*0.023;curve(q(-0.08,y+0.01),q(1.08,y+0.01),q(0.22,y+0.20),q(0.70,y-0.07),p.accent,0.12,0.003)}
                for i in 0..<12 {seam(0.85+CGFloat(i%4)*0.035,0.04+CGFloat(i/4)*0.055,0.14,1.1,p.counter,0.10)}
            }
        case .alchemy:
            if variant==0 {
                for side in [CGFloat(0.035),0.965] {lines([q(side,0.01),q(side,0.96)],p.counter,0.21,0.004);for j in 0..<6 {let y=0.06+CGFloat(j)*0.15;let inward:CGFloat=side<0.5 ? 0.13:-0.13;lines([q(side,y),q(side+inward,y+0.11),q(side,y+0.11)],p.accent,0.19,0.0018);rivet(side,y,p.counter)}}
                for j in 0..<3 {let y=0.01+CGFloat(j)*0.033;lines([q(-0.02,y),q(1.02,y)],p.counter,0.12,0.0024)}
            } else if variant==1 {
                for side in [CGFloat(0.035),0.965] {for i in 0..<9 {let d=CGFloat(i)*0.012,sign:CGFloat=side<0.5 ? 1:-1;lines([q(side+d*sign,0.025),q(side+d*sign,0.94),q(0.5,1.06+d)],p.accent,0.15,0.001)}}
                for i in 0..<13 {let x=0.20+CGFloat(i)*0.05;lines([q(x,0.02),q(x,0.035+CGFloat(i%4)*0.012)],p.counter,0.20,0.001)}
            } else {
                for i in 0..<6 {let d=CGFloat(i)*0.023;lines([q(0.02+d,0.015),q(0.02+d,0.76),q(0.50,1.13-d),q(0.98-d,0.76),q(0.98-d,0.015)],i%2==0 ? p.accent:p.counter,0.19,0.0018)}
                floor(0.17,0.13,p.counter,0.10)
            }
        default:
            for i in 0..<8 {seam(CGFloat(i)*0.14,0.01,0.23,0.2+v*0.3,p.counter,0.12)}
        }
        drawSupportingCraft(c,style:style,size:size,variant:variant,palette:p,detail:detail)
    }
    /// Second-scale craft complements the existing broad environment: recessed
    /// construction, cast shadows, material seams and peripheral natural forms.
    /// It never draws a character, lyric prop, ball, web or transmutation seal.
    /// The caller applies the same exact text/clock/player quiet mask afterward.
    private static func drawSupportingCraft(_ c:CGContext,style:LyricVisualStyle,size:CGSize,variant:Int,palette p:Palette,detail:CGFloat) {
        let w=size.width,h=size.height,u=min(w,h),finish:CGFloat=1.22
        func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x*w,y:y*h)}
        func line(_ pts:[CGPoint],_ color:NSColor,_ alpha:CGFloat=0.14,_ width:CGFloat=0.001,close:Bool=false) {
            guard let first=pts.first else{return}
            c.beginPath();c.move(to:first);for point in pts.dropFirst(){c.addLine(to:point)};if close{c.closePath()}
            c.setStrokeColor(color.withAlphaComponent(alpha*detail*finish).cgColor);c.setLineWidth(max(0.55,u*width));c.strokePath()
        }
        func fill(_ pts:[CGPoint],_ color:NSColor,_ alpha:CGFloat=0.09) {
            c.beginPath();c.addLines(between:pts);c.closePath();c.setFillColor(color.withAlphaComponent(alpha*detail*finish).cgColor);c.fillPath()
        }
        func box(_ x:CGFloat,_ y:CGFloat,_ ww:CGFloat,_ hh:CGFloat,_ color:NSColor,_ alpha:CGFloat=0.12) {
            c.setFillColor(color.withAlphaComponent(alpha*detail*finish).cgColor);c.fill(CGRect(x:x*w,y:y*h,width:ww*w,height:hh*h))
        }
        func arc(_ from:CGPoint,_ to:CGPoint,_ a:CGPoint,_ b:CGPoint,_ color:NSColor,_ alpha:CGFloat=0.14,_ width:CGFloat=0.001) {
            c.beginPath();c.move(to:from);c.addCurve(to:to,control1:a,control2:b);c.setStrokeColor(color.withAlphaComponent(alpha*detail*finish).cgColor);c.setLineWidth(max(0.55,u*width));c.strokePath()
        }
        func recessed(_ x:CGFloat,_ y:CGFloat,_ ww:CGFloat,_ hh:CGFloat,_ tint:NSColor,_ alpha:CGFloat=0.15) {
            box(x,y,ww,hh,NSColor.black,0.23)
            fill([q(x,y),q(x+ww,y),q(x+ww-0.003,y+0.005),q(x+0.003,y+0.005)],tint,alpha)
            line([q(x,y+hh),q(x+ww,y+hh),q(x+ww,y)],tint,alpha*0.7,0.0007)
        }
        func bolt(_ x:CGFloat,_ y:CGFloat,_ tint:NSColor,_ alpha:CGFloat=0.22) {
            let r=u*0.0024,at=q(x,y)
            c.setFillColor(NSColor.black.withAlphaComponent(0.30*detail).cgColor);c.fillEllipse(in:CGRect(x:at.x-r,y:at.y-r,width:r*2,height:r*2))
            line([CGPoint(x:at.x-r*0.5,y:at.y+r*0.4),CGPoint(x:at.x+r*0.6,y:at.y+r*0.4)],tint,alpha,0.00065)
        }
        func slats(_ x:CGFloat,_ y:CGFloat,_ ww:CGFloat,_ hh:CGFloat,_ count:Int,_ tint:NSColor) {
            recessed(x,y,ww,hh,tint,0.18)
            for j in 0..<count {let yy=y+CGFloat(j+1)*hh/CGFloat(count+1);line([q(x+0.003,yy),q(x+ww-0.003,yy+0.001)],tint,0.16,0.0008)}
        }
        func lantern(_ x:CGFloat,_ y:CGFloat,_ height:CGFloat,_ tint:NSColor) {
            let width=height*0.21
            box(x-width*0.54,y-height*0.16,width*1.08,height*0.09,NSColor.black,0.30)
            fill([q(x-width,y+height*0.50),q(x,y+height),q(x+width,y+height*0.50)],NSColor.black,0.22)
            line([q(x-width,y+height*0.50),q(x,y+height),q(x+width,y+height*0.50)],tint,0.18)
            recessed(x-width*0.46,y,width*0.92,height*0.42,tint,0.22)
        }
        c.saveGState();defer{c.restoreGState()};c.setLineCap(.round);c.setLineJoin(.round)
        switch style {
        case .simple:
            // Honed stone, a cropped display alcove and low plinths; no hero art.
            for side in [CGFloat(0),1] {
                let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<5 {let yy=0.025+CGFloat(j)*0.027,depth=0.055+CGFloat(j)*0.012
                    fill([q(side,yy),q(side+sign*depth,yy),q(side+sign*(depth+0.018),yy+0.009),q(side,yy+0.009)],p.counter,0.045)
                    line([q(side,yy+0.009),q(side+sign*(depth+0.018),yy+0.009)],p.counter,0.12,0.0007)
                }
                for j in 0..<7 {let y=0.10+CGFloat(j)*0.12
                    arc(q(side+sign*0.012,y),q(side+sign*0.11,y+0.018),q(side+sign*0.03,y+0.025),q(side+sign*0.09,y-0.01),p.counter,0.055,0.0006)
                }
                if variant==1 {slats(side==0 ? 0.025:0.92,0.22,0.055,0.25,9,p.counter)}
                if variant==2 {recessed(side==0 ? 0.02:0.95,0.18,0.03,0.44,p.counter,0.15)}
            }
        case .ship:
            // A working quay and engraved coastal soundings expand the horizon.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<6 {let x=side+sign*(0.012+CGFloat(j)*0.025),y=0.015+CGFloat(j%2)*0.008
                    fill([q(x,y),q(x+sign*0.015,y),q(x+sign*0.014,y+0.032),q(x+sign*0.003,y+0.034)],NSColor.black,0.27)
                    line([q(x,y+0.034),q(x+sign*0.014,y+0.032)],p.counter,0.22,0.0013)
                    arc(q(x+sign*0.005,y+0.022),q(x+sign*0.027,y+0.026),q(x+sign*0.012,y+0.010),q(x+sign*0.021,y+0.011),p.counter,0.11,0.001)
                }
            }
            for i in 0..<18 {let x=0.012+CGFloat(i)*0.056,y=0.005+CGFloat((i*7)%5)*0.014
                line([q(x,y),q(x+0.011,y+0.004)],p.accent,0.15,0.0008)
                if variant==0 {line([q(x,y),q(x,y+0.008)],p.counter,0.11,0.0007)}
            }
            if variant==2 {for j in 0..<5 {let d=CGFloat(j)*0.009;arc(q(0.78,0.015+d),q(1.04,0.14+d),q(0.84,0.14+d),q(0.93,0.08+d),p.counter,0.15)}}
        case .fisheyeVisual,.fisheye:
            // Optical bench glass is distinct from the foreground moving symbols.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<8 {let y=0.035+CGFloat(j)*0.115,x=side+sign*(0.012+CGFloat(j%3)*0.013)
                    fill([q(x,y),q(x+sign*0.042,y+0.025),q(x+sign*0.048,y+0.087),q(x+sign*0.006,y+0.063)],j%2==0 ? p.counter:p.accent,0.065)
                    line([q(x,y),q(x+sign*0.006,y+0.063),q(x+sign*0.048,y+0.087)],p.counter,0.19,0.0009)
                }
            }
            for i in 0..<32 {let x=CGFloat(i)/31,y=variant==2 ? 0.016:0.982
                line([q(x,y),q(x,y+(y<0.5 ? 1:-1)*(i%4==0 ? 0.012:0.005))],p.accent,0.15,0.0006)
            }
        case .visual:
            // Registration strips, ink wells and layered exhibition corners.
            for side in [CGFloat(0.01),0.87] {
                let y:CGFloat=variant==1 ? 0.028:0.06
                for j in 0..<4 {recessed(side+CGFloat(j)*0.024,y,0.016,0.014,j%2==0 ? p.accent:p.counter,0.23)}
                for j in 0..<6 {let yy=y+0.031+CGFloat(j)*0.009;line([q(side,yy),q(side+0.11,yy)],p.counter,0.12,0.0007)}
            }
            for j in 0..<4 {let x=0.31+CGFloat(j)*0.09
                fill([q(x,0.95),q(x+0.042,0.972),q(x+0.067,0.943),q(x+0.025,0.921)],j%2==0 ? p.accent:p.counter,0.13)
                line([q(x+0.004,0.95),q(x+0.043,0.968)],p.counter,0.21,0.0007)
            }
            if variant==2 {for j in 0..<5 {let y=0.025+CGFloat(j)*0.024;slats(0.018,y,0.066,0.014,2,p.counter)}}
        case .constellation:
            // A distant observatory and crater strata anchor a disconnected sky.
            let sx:CGFloat=variant==1 ? 0.88:0.07,sy:CGFloat=0.035
            fill([q(sx-0.037,sy),q(sx+0.037,sy),q(sx+0.034,sy+0.043),q(sx-0.034,sy+0.043)],NSColor.black,0.32)
            arc(q(sx-0.034,sy+0.043),q(sx+0.034,sy+0.043),q(sx-0.034,sy+0.094),q(sx+0.034,sy+0.094),p.counter,0.21,0.0011)
            line([q(sx-0.008,sy+0.049),q(sx-0.006,sy+0.083),q(sx+0.007,sy+0.083),q(sx+0.009,sy+0.049)],p.accent,0.16,0.0007)
            for i in 0..<9 {let x=0.005+CGFloat(i)*0.032,yy=0.007+CGFloat(i%3)*0.004
                arc(q(x,yy),q(x+0.025,yy),q(x+0.005,yy+0.012),q(x+0.020,yy+0.012),p.counter,0.10,0.0007)
            }
            if variant==1 {for j in 0..<7 {let y=0.87+CGFloat(j)*0.017;arc(q(0.37,y),q(0.67,y+0.01),q(0.45,y+0.05),q(0.57,y-0.04),p.accent,0.055,0.008)}}
        case .spotlight:
            // Balcony coffers and brass rosettes support, rather than duplicate,
            // the lyric spotlight. The proscenium stays cropped at the margins.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<8 {let y=0.02+CGFloat(j)*0.107,x=side+sign*0.016
                    fill([q(x,y),q(x+sign*0.057,y+0.012),q(x+sign*0.056,y+0.069),q(x,y+0.064)],NSColor.black,0.18)
                    line([q(x,y),q(x+sign*0.057,y+0.012),q(x+sign*0.056,y+0.069)],p.accent,0.18,0.0009)
                    for k in 0..<3 {let xx=x+sign*(0.011+CGFloat(k)*0.014);line([q(xx,y+0.021),q(xx,y+0.053)],p.counter,0.09,0.0006)}
                }
            }
            if variant==2 {for j in 0..<18 {let x=CGFloat(j)/17;box(x-0.005,0.006,0.010,0.008,p.counter,0.22)}}
        case .ribbon:
            // The weave is a fabric surface; it does not introduce another ribbon.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<14 {let y=0.01+CGFloat(j)*0.015
                    arc(q(side,y),q(side+sign*0.145,y+0.022),q(side+sign*0.048,y+0.014),q(side+sign*0.10,y+0.006),j%4==0 ? p.counter:p.accent,0.12,0.0007)
                    for k in 0..<5 {let x=side+sign*(0.012+CGFloat(k)*0.025);line([q(x,y-0.002),q(x+sign*0.003,y+0.010)],p.counter,0.095,0.0006)}
                }
                if variant==1 {for k in 0..<8 {let x=side+sign*(0.012+CGFloat(k)*0.013);line([q(x,0.82),q(x,0.88+CGFloat(k%3)*0.009)],p.accent,0.12)}}
            }
        case .divideInk:
            // Hand-worked studio plaster and a cropped engraved coastal shelf.
            for j in 0..<16 {let x=0.008+CGFloat(j)*0.016,yy=0.01+CGFloat(j%4)*0.008
                line([q(x,yy),q(x+0.018,yy+0.025)],p.counter,0.15,0.0006)
                if variant==1 {line([q(x,yy),q(x+0.022,yy-0.004)],p.accent,0.13,0.0009)}
            }
            for j in 0..<7 {let y=0.80+CGFloat(j)*0.031
                arc(q(0.012,y),q(0.14,y+0.013),q(0.042,y+0.034),q(0.10,y-0.013),p.counter,0.08,0.001)
            }
            if variant==2 {for j in 0..<5 {let x=0.86+CGFloat(j)*0.025;slats(x,0.015,0.018,0.11+CGFloat(j%2)*0.03,7,p.counter)}}
        case .sharks:
            // Fan-coral/sea-grass silhouettes occupy the seabed edges. No animal
            // or foreground shark is repeated in the wallpaper.
            for side in [CGFloat(0.025),0.975] {let sign:CGFloat=side<0.5 ? 1:-1
                for j in 0..<6 {let x=side+sign*CGFloat(j)*0.021,height=0.07+CGFloat((j*5+variant)%4)*0.025
                    arc(q(x,0),q(x+sign*0.012,height),q(x-sign*0.018,height*0.25),q(x+sign*0.026,height*0.72),p.counter,0.17,0.0011)
                    for k in 0..<5 {let yy=height*(0.22+CGFloat(k)*0.14),spread=0.01+CGFloat(k%2)*0.007
                        arc(q(x,yy),q(x+sign*spread,yy+0.023),q(x+sign*spread,yy+0.004),q(x+sign*spread*0.3,yy+0.020),p.accent,0.15,0.0008)
                        arc(q(x,yy),q(x-sign*spread,yy+0.019),q(x-sign*spread,yy+0.004),q(x-sign*spread*0.3,yy+0.019),p.accent,0.12,0.0008)
                    }
                }
            }
            if variant==2 {for j in 0..<7 {let y=0.88+CGFloat(j)*0.014;arc(q(0.40,y),q(0.66,y+0.011),q(0.48,y+0.027),q(0.60,y-0.015),p.counter,0.10,0.0012)}}
        case .moonwalk:
            // Stepped theatre entry ornament, inset marble and brass edge work.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<5 {let x=side+sign*(0.014+CGFloat(j)*0.025),height=0.13+CGFloat(j)*0.019
                    line([q(x,0),q(x,height),q(x+sign*0.016,height+0.012)],p.accent,0.21,0.001)
                    recessed(side==0 ? x+0.004:x-0.012,0.023,0.008,height*0.56,p.counter,0.15)
                }
                for j in 0..<4 {let y=0.035+CGFloat(j)*0.20
                    line([q(side+sign*0.01,y),q(side+sign*0.09,y+0.025),q(side+sign*0.11,y+0.010)],p.counter,0.12,0.0007)
                }
            }
            if variant==1 {for j in 0..<7 {let x=0.32+CGFloat(j)*0.06;fill([q(x,0.95),q(x+0.018,0.985),q(x+0.036,0.95)],p.accent,0.09)}}
        case .sunflower,.spiderVerse:
            // Cropped service architecture keeps comics' city depth without
            // duplicating any mask, spider, web or character from lyric art.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                let x:CGFloat=side==0 ? 0.012:0.921
                for row in 0..<6 {let y=0.018+CGFloat(row)*0.145
                    recessed(x,y,0.055,0.074,p.counter,0.20)
                    line([q(x+0.025,y),q(x+0.025,y+0.074)],p.accent,0.15,0.0007)
                    line([q(x,y+0.041),q(x+0.055,y+0.041)],p.counter,0.12,0.0007)
                    fill([q(x-0.003,y-0.003),q(x+0.061,y-0.003),q(x+0.071,y+0.002),q(x+0.007,y+0.002)],p.counter,0.08)
                    bolt(side+sign*0.085,y+0.028,p.accent,0.18)
                }
                line([q(side+sign*0.09,0),q(side+sign*0.09,0.47),q(side+sign*0.115,0.50),q(side+sign*0.115,0.96)],p.counter,0.14,0.0017)
            }
            if variant==1 {for j in 0..<11 {let x=0.34+CGFloat(j)*0.031;line([q(x,0.96),q(x+0.012,0.985)],p.accent,0.14,0.0006)}}
            if variant==2 {for j in 0..<5 {let y=0.015+CGFloat(j)*0.026;line([q(0.74,y),q(0.98,y+0.013)],p.counter,0.11,0.0008)}}
        case .punkRocker:
            // Receding civic/city facade, brass window frames and cornice relief.
            // Hope stays in the foreground cape/crest; no second emblem is drawn.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<4 {let x=side+sign*(0.012+CGFloat(j)*0.032),height=0.10+CGFloat((j*3+variant)%4)*0.031
                    let bx=side==0 ? x:x-0.025
                    recessed(bx,0.004,0.023,height,p.counter,0.13)
                    for row in 0..<5 {let y=0.014+CGFloat(row)*height*0.16;box(bx+0.005,y,0.003,0.007,p.counter,(row+j)%3==0 ? 0.27:0.085);box(bx+0.014,y,0.003,0.007,p.accent,(row+j)%4==0 ? 0.17:0.06)}
                    line([q(bx-0.002,height+0.004),q(bx+0.028,height+0.004),q(bx+0.026,height+0.012),q(bx,height+0.012)],p.counter,0.18,0.0008)
                }
            }
            if variant==1 {
                for j in 0..<5 {let x=0.30+CGFloat(j)*0.08
                    line([q(x,0.925),q(x+0.032,0.925),q(x+0.032,0.985),q(x,0.985)],p.counter,0.14,0.0008,close:true)
                    for row in 0..<3 {recessed(x+0.006,0.936+CGFloat(row)*0.012,0.020,0.006,p.accent,0.13)}
                }
            } else if variant==2 {
                for j in 0..<9 {let x=0.27+CGFloat(j)*0.055,y=0.015+CGFloat(j%2)*0.007
                    fill([q(x,y),q(x+0.045,y+0.002),q(x+0.045,y+0.013),q(x+0.014,y+0.009)],p.counter,0.07)
                }
            }
        case .haikyuu:
            // Gym construction: timber lapped joints, storage cupboards and
            // vented rafters. The foreground owns the court/net/ball graphics.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<5 {let y=0.015+CGFloat(j)*0.18,x=side+sign*0.018
                    fill([q(x,y),q(x+sign*0.042,y),q(x+sign*0.041,y+0.12),q(x,y+0.13)],NSColor.black,0.19)
                    line([q(x,y+0.13),q(x+sign*0.041,y+0.12),q(x+sign*0.042,y)],p.counter,0.17,0.001)
                    for k in 0..<3 {bolt(side+sign*(0.024+CGFloat(k)*0.012),y+0.019,p.accent,0.18)}
                }
                slats(side==0 ? 0.082:0.875,0.036,0.043,0.108,7,p.accent)
            }
            for j in 0..<8 {let x=0.27+CGFloat(j)*0.068
                fill([q(x,0.955),q(x+0.018,0.955),q(x+0.027,0.982),q(x+0.009,0.982)],p.counter,0.08)
                line([q(x+0.009,0.959),q(x+0.020,0.979)],p.accent,0.18,0.0008)
            }
            if variant==2 {for j in 0..<7 {let x=0.01+CGFloat(j)*0.025;recessed(x,0.011,0.018,0.022,p.counter,0.14)}}
        case .blueLock:
            // Luminous stadium skin, cable-tied catwalks and lamp housings.
            // Angular construction cells are deliberately not jigsaw pieces.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for row in 0..<8 {let y=0.012+CGFloat(row)*0.117
                    for col in 0..<3 {let x=side+sign*(0.009+CGFloat(col)*0.023),hh=0.045
                        fill([q(x,y),q(x+sign*0.019,y+hh*0.40),q(x+sign*0.014,y+hh),q(x-sign*0.005,y+hh*0.60)],(row+col)%4==0 ? p.counter:p.accent,0.065)
                        line([q(x,y),q(x+sign*0.019,y+hh*0.40),q(x+sign*0.014,y+hh)],p.accent,0.17,0.0008)
                    }
                    bolt(side+sign*0.091,y+0.022,p.counter,0.22)
                }
            }
            for j in 0..<9 {let x=0.25+CGFloat(j)*0.063,y:CGFloat=0.959
                recessed(x,y,0.039,0.023,p.counter,0.23)
                for k in 0..<3 {box(x+0.005+CGFloat(k)*0.010,y+0.006,0.006,0.010,k==1 ? p.counter:p.accent,0.21)}
                if variant != 0 {line([q(x+0.02,y),q(0.5+(x-0.5)*0.84,0.884)],p.counter,0.10,0.00065)}
            }
            if variant==2 {for j in 0..<10 {let x=0.02+CGFloat(j)*0.105;line([q(x,0.013),q(x+0.055,0.025),q(x+0.067,0.014)],p.counter,0.14,0.001)}}
        case .shinobi:
            // Cropped cedar brackets, shutter joinery and engraved rain bands.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                for j in 0..<4 {let y=0.035+CGFloat(j)*0.205,x=side+sign*0.012
                    line([q(x,y),q(x+sign*0.075,y+0.017),q(x+sign*0.094,y+0.042)],p.counter,0.19,0.002)
                    line([q(x+sign*0.015,y+0.003),q(x+sign*0.027,y+0.068),q(x+sign*0.061,y+0.019)],p.accent,0.17,0.001)
                    for k in 0..<4 {let xx=x+sign*(0.007+CGFloat(k)*0.014);line([q(xx,y+0.009),q(xx+sign*0.014,y+0.012)],p.counter,0.15,0.0006)}
                }
                if variant==1 {slats(side==0 ? 0.085:0.87,0.04,0.046,0.13,8,p.counter)}
            }
            if variant==0 {lantern(0.095,0.015,0.105,p.accent);lantern(0.915,0.015,0.075,p.counter)}
            if variant==2 {for j in 0..<22 {let x=0.29+CGFloat(j)*0.020;line([q(x,0.93),q(x-0.010,0.995)],p.counter,0.11,0.00055)}}
        case .alchemy:
            // Cast plate seams, ventilation and a brass/steel archive. No seal
            // or geometric spell from the foreground is repeated.
            for side in [CGFloat(0),1] {let sign:CGFloat=side==0 ? 1:-1
                let x:CGFloat=side==0 ? 0.015:0.926
                for row in 0..<6 {let y=0.014+CGFloat(row)*0.143
                    recessed(x,y,0.052,0.107,p.counter,0.17)
                    for k in 0..<3 {bolt(side+sign*(0.02+CGFloat(k)*0.019),y+0.009,p.accent,0.25);bolt(side+sign*(0.02+CGFloat(k)*0.019),y+0.096,p.counter,0.18)}
                    if variant==1 {for k in 0..<4 {recessed(x+0.007+CGFloat(k)*0.010,y+0.025,0.006,0.052,p.accent,0.12)}}
                    else {slats(x+0.008,y+0.024,0.034,0.046,4,p.counter)}
                }
            }
            for j in 0..<8 {let x=0.27+CGFloat(j)*0.067
                fill([q(x,0.953),q(x+0.037,0.953),q(x+0.029,0.988),q(x+0.008,0.988)],NSColor.black,0.20)
                line([q(x+0.008,0.988),q(x+0.029,0.988),q(x+0.037,0.953)],p.accent,0.17,0.001)
                bolt(x+0.019,0.962,p.counter,0.21)
            }
        default:break
        }
    }
    static func thumbnail(style:LyricVisualStyle,size:CGSize=CGSize(width:480,height:270),refinement:Int=3,designVariant:Int=0)->CGImage? {
        guard size.width.isFinite,size.height.isFinite,size.width>0,size.height>0,size.width<=8192,size.height<=8192,size.width*size.height<=24_000_000,
            let c=CGContext(data:nil,width:Int(size.width),height:Int(size.height),bitsPerComponent:8,bytesPerRow:Int(size.width)*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{return nil}
        // Gallery cards show a scaled full scene. Fixed-point UI envelopes and
        // their48point feather must scale with that scene; applying them to the
        // tiny card itself would erase almost all of the artwork being chosen.
        let projection=max(1,max(1280/size.width,800/size.height))
        c.scaleBy(x:1/projection,y:1/projection)
        draw(context:c,style:style,size:CGSize(width:size.width*projection,height:size.height*projection),refinement:refinement,designVariant:designVariant);return c.makeImage()
    }
}

/// A cached native painted canvas with three soft perimeter glows. It never
/// repeats a lyric motif and never creates a CPU animation timer.
@MainActor final class LyricSceneWallpaperView:NSView {
    private var style:LyricVisualStyle = .simple
    private var refinement=3,designVariant=0
    private var laidOutBounds=CGRect.null,marksNeedConfiguration=true
    private var active=false
    private var protectedRects:[CGRect]=[],maskKey:[CGRect]=[]
    private let marks=(0..<3).map{_ in CAGradientLayer()}
    private let detailGroup=CALayer(),detailMask=CALayer()
    override var isOpaque:Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    var motionRunning:Bool {marks.contains{$0.animation(forKey:"sceneDrift") != nil}}
    override init(frame:NSRect){
        super.init(frame:frame);wantsLayer=true;layer?.masksToBounds=true
        layer?.addSublayer(detailGroup);detailGroup.mask=detailMask
        for mark in marks {detailGroup.addSublayer(mark);mark.type = .radial}
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder){nil}
    func setProtectedRects(_ rects:[CGRect]) {guard protectedRects != rects else{return};protectedRects=rects;needsDisplay=true;needsLayout=true}
    func configure(style:LyricVisualStyle,refinement:Int=3,active:Bool,scale:CGFloat,designVariant:Int=0){
        let next=min(3,max(1,refinement)),variant=min(2,max(0,designVariant)),changed=self.style != style || self.refinement != next || self.designVariant != variant
        if changed,window?.isVisible == true,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {let fade=CATransition();fade.type = .fade;fade.duration=0.28;layer?.add(fade,forKey:"sceneChange")}
        self.style=style;self.refinement=next;self.active=active;self.designVariant=variant
        let scaleChanged=layer?.contentsScale != scale;layer?.contentsScale=scale
        if scaleChanged || changed {marksNeedConfiguration=true;needsDisplay=true;needsLayout=true};updateMotion()
    }
    override func draw(_ dirtyRect:NSRect){guard let c=NSGraphicsContext.current?.cgContext else{return};LyricSceneWallpaper.draw(context:c,style:style,size:bounds.size,refinement:refinement,designVariant:designVariant,protectedRects:protectedRects)}
    override func layout(){
        super.layout()
        let sizeChanged=laidOutBounds != bounds
        if sizeChanged {laidOutBounds=bounds;needsDisplay=true;marksNeedConfiguration=true}
        configureMasks()
        if marksNeedConfiguration {configureMarks();marksNeedConfiguration=false}
        updateMotion()
    }
    private func configureMasks(){
        let regions=LyricSceneWallpaper.clearRegions(size:bounds.size,protectedRects:protectedRects),key=[bounds]+regions
        guard key != maskKey else{return};maskKey=key
        detailGroup.frame=bounds;detailMask.frame=bounds
        detailMask.contents=LyricSceneWallpaper.detailMask(size:bounds.size,regions:regions)
        detailMask.contentsGravity = .resize;detailMask.minificationFilter = .linear;detailMask.magnificationFilter = .linear
    }
    private func configureMarks(){
        let p=LyricSceneWallpaper.palette(for:style),u=min(bounds.width,bounds.height)
        for (i,mark) in marks.enumerated(){
            mark.bounds=CGRect(x:0,y:0,width:u*0.44,height:u*0.32)
            let xs:[[CGFloat]]=[[0.01,0.99,0.82],[0.02,0.96,0.42],[0.09,0.99,0.64]]
            let ys:[[CGFloat]]=[[0.06,0.10,0.98],[0.91,0.05,0.99],[0.04,0.34,1.01]]
            mark.position=CGPoint(x:bounds.width*xs[designVariant][i],y:bounds.height*ys[designVariant][i])
            let color=i==1 ? p.counter:p.accent;mark.colors=[color.withAlphaComponent(0.045).cgColor,color.withAlphaComponent(0).cgColor];mark.locations=[0,1];mark.startPoint=CGPoint(x:0.5,y:0.5);mark.endPoint=CGPoint(x:1,y:1);mark.opacity=0.7;mark.contentsScale=layer?.contentsScale ?? 1
        }
    }
    private func updateMotion(){
        let should=active && window?.isVisible == true && !isHiddenOrHasHiddenAncestor && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (i,mark) in marks.enumerated(){
            if should && mark.animation(forKey:"sceneDrift")==nil {
                let a=CABasicAnimation(keyPath:"transform.translation.y");a.fromValue = -3-i;a.toValue=3+i;a.duration=9+Double(i)*2;a.autoreverses=true;a.repeatCount = .infinity;a.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut);a.timeOffset=ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy:a.duration*2);mark.add(a,forKey:"sceneDrift")
            } else if !should {mark.removeAnimation(forKey:"sceneDrift")}
        }
    }
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();updateMotion()}
    override func viewDidHide(){super.viewDidHide();updateMotion()}
    override func viewDidUnhide(){super.viewDidUnhide();updateMotion()}
    func suspend(){active=false;marks.forEach{$0.removeAllAnimations()};layer?.removeAllAnimations()}
}
