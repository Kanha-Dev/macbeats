import AppKit
import CryptoKit
import ImageIO
import CoreText

/// Windowless native checks. An optional prior verification.json proves the
/// accepted Current artwork and typography remain byte-identical.
@main @MainActor enum LyricBackdropTests {
    static let styles:[LyricVisualStyle]=[.blueLock,.haikyuu,.alchemy,.shinobi,.spiderVerse,.punkRocker]
    static let words=["We","could","be","heroes","just","for","one","night","Feel","every","word","together"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/4)}
    static func digest(_ data:Data)->String{SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
    static func png(_ image:CGImage,to url:URL)throws{let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);precondition(CGImageDestinationFinalize(d))}
    static func pixels(_ layer:CALayer,size:CGSize)->Data{let w=Int(size.width*2),h=Int(size.height*2),c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.scaleBy(x:2,y:2);layer.render(in:c);return Data(bytes:c.data!,count:c.bytesPerRow*c.height)}
    static func state(_ style:LyricVisualStyle,time:Double=17.25,intensity:Double=1)->LyricRenderState{.init(words:words,activeIndex:5,progress:0.48,style:style,primary:.white,highlight:.systemOrange,secondary:.systemCyan,energy:0.4,bass:0.3,beat:0.4,playbackTime:time,animationIntensity:intensity,playing:false)}
    static func geometryHash(_ native:ConstellationRendererView)throws->String{let d=native.sceneDiagnostics;return digest(try JSONSerialization.data(withJSONObject:["words":d["wordLayers"] ?? [],"rows":d["logicalRows"] ?? 0,"indexes":d["selectedIndexes"] ?? [],"hero":d["blueHeroSlots"] ?? []],options:[.sortedKeys]))}
    static func poseValues(_ p:LyricBackdropArtwork.Pose)->[Double]{[p.position.x,p.position.y,p.rotation,p.scale,p.scaleX,p.scaleY,p.shear,Double(p.opacity),p.strokeEnd]}
    static func resized(_ image:CGImage,width:Int)->CGImage{let h=Int(Double(width)*Double(image.height)/Double(image.width)),c=CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.interpolationQuality = .high;c.draw(image,in:.init(x:0,y:0,width:width,height:h));return c.makeImage()!}
    static func main()throws{
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        var baseline:[[String:Any]]=[]
        if CommandLine.arguments.count>2{baseline=(try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))) as! [String:Any])["rows"] as! [[String:Any]]}
        var rows:[[String:Any]]=[],preservedRGBA=0,preservedGlyphs=0,clearanceChecks=0,motionFrames=0,shortMotion:[[String:Any]]=[]
        let background=NSColor(srgbRed:0.018,green:0.026,blue:0.045,alpha:1)
        for(canvas,size)in[("main",CGSize(width:1280,height:800)),("narrow",CGSize(width:744,height:700)),("mini",CGSize(width:360,height:240))]{
            for style in styles{
                let view=LyricRendererView(frame:CGRect(origin:.zero,size:size));view.setDisplayScale(2);view.update(state(style))
                let image=view.renderSnapshot(background:background)!,native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
                let glyphData=pixels(native.typographyLayerSnapshot(),size:size),glyph=digest(glyphData),geometry=try geometryHash(native),rgba=digest(image.dataProvider!.data! as Data)
                let filename=style.rawValue.replacingOccurrences(of:" ",with:"-")+"-"+canvas
                try png(image,to:out.appendingPathComponent(filename+".png"));try png(view.renderArtworkSnapshot()!,to:out.appendingPathComponent(filename+"-art-only.png"))
                if let old=baseline.first(where:{$0["style"] as? String==style.rawValue && $0["canvas"] as? String==canvas && $0["variant"] as? String=="current"}){
                    precondition(old["glyphSHA256"] as? String==glyph && old["geometrySHA256"] as? String==geometry,"Typography changed: \(style) \(canvas)");preservedGlyphs+=1
                    if !LyricBackdropArtwork.supports(style){precondition(old["imageSHA256"] as? String==rgba,"Accepted Current pixels changed: \(style) \(canvas)");preservedRGBA+=1}
                }
                rows.append(["style":style.rawValue,"canvas":canvas,"glyphSHA256":glyph,"geometrySHA256":geometry,"imageSHA256":rgba])
                if LyricBackdropArtwork.supports(style){
                    let scene=LyricBackdropScene()
                    for t in [0.0,0.25,0.5,1,2]{
                        scene.update(state(style,time:t),size:size,time:t,scale:2,protectedRects:native.artTextExclusionRects,sample:true)
                        let art=pixels(scene.root,size:size);var overlap=0
                        glyphData.withUnsafeBytes{g in art.withUnsafeBytes{a in let gp=g.bindMemory(to:UInt8.self),ap=a.bindMemory(to:UInt8.self);for i in stride(from:3,to:gp.count,by:4){if gp[i]>32 && ap[i]>0{overlap+=1}}}}
                        precondition(overlap==0,"Final art crossed glyph pixels: \(style) \(canvas) @\(t)");clearanceChecks+=1
                    }
                    precondition(scene.retainedLayerCount<32 && scene.visibleLayers>0)
                }
                let configured=native.sceneDiagnostics["glyphConfigurations"] as! Int
                for t in [17.5,18,19]{view.update(state(style,time:t));_=view.renderSnapshot();precondition(native.sceneDiagnostics["glyphConfigurations"] as? Int==configured,"Motion rebuilt typography")}
                view.setRenderingEnabled(false)
            }
        }
        for style in LyricBackdropArtwork.styles{
            let geometry=LyricBackdropArtwork.geometry(style:style,size:.init(width:1280,height:800));precondition(!geometry.isEmpty && geometry.count<32)
            for mark in geometry{
                let a=poseValues(LyricBackdropArtwork.pose(mark,time:0,intensity:1)),b=poseValues(LyricBackdropArtwork.pose(mark,time:48,intensity:1))
                precondition(zip(a,b).allSatisfy{abs($0-$1)<0.00001},"Loop discontinuity")
                let z=poseValues(LyricBackdropArtwork.pose(mark,time:0,intensity:0)),later=poseValues(LyricBackdropArtwork.pose(mark,time:19,intensity:0));precondition(z==later,"Zero-motion moved")
                let epsilon=0.0001,am=poseValues(LyricBackdropArtwork.pose(mark,time:-epsilon,intensity:1)),ap=poseValues(LyricBackdropArtwork.pose(mark,time:epsilon,intensity:1)),bm=poseValues(LyricBackdropArtwork.pose(mark,time:48-epsilon,intensity:1)),bp=poseValues(LyricBackdropArtwork.pose(mark,time:48+epsilon,intensity:1))
                precondition(zip(zip(ap,am),zip(bp,bm)).allSatisfy{abs(($0.0-$0.1)-($1.0-$1.1))<0.00001},"Loop velocity discontinuity")
                for frame in 0...480{let p=poseValues(LyricBackdropArtwork.pose(mark,time:Double(frame)/10,intensity:1.6));precondition(p.allSatisfy{$0.isFinite} && p[3]>0 && p[4]>0 && p[5]>0)}
            }
            let view=LyricRendererView(frame:.init(x:0,y:0,width:1280,height:800));view.setDisplayScale(2)
            var imageHashes:Set<String>=[],frames:[CGImage]=[]
            for t in [0.0,0.25,0.5,1,2]{view.update(state(style,time:t));let image=view.renderSnapshot(background:background)!;try png(image,to:out.appendingPathComponent(style.rawValue.replacingOccurrences(of:" ",with:"-")+"-motion-\(t).png"));imageHashes.insert(digest(image.dataProvider!.data! as Data));motionFrames+=1}
            precondition(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || imageHashes.count==5,"Short-time motion is not visible")
            let gifURL=out.appendingPathComponent(style.rawValue.replacingOccurrences(of:" ",with:"-")+"-motion-2s.gif"),gif=CGImageDestinationCreateWithURL(gifURL as CFURL,"com.compuserve.gif" as CFString,61,nil)!
            CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
            for frame in 0...60{view.update(state(style,time:Double(frame)/30));let image=resized(view.renderSnapshot(background:background)!,width:800);frames.append(image);CGImageDestinationAddImage(gif,image,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:1.0/30]] as CFDictionary)}
            precondition(CGImageDestinationFinalize(gif));shortMotion.append(["style":style.rawValue,"distinctSamples":imageHashes.count,"seconds":2,"fps":30,"nativeFrames":frames.count]);view.setRenderingEnabled(false)
        }
        let clipped=LyricBackdropScene(),size=CGSize(width:640,height:400)
        clipped.update(state(.blueLock,time:0),size:size,time:0,scale:1,protectedRects:[.init(x:-60,y:-60,width:120,height:120),.init(x:600,y:340,width:150,height:120)],sample:true)
        let padded=CGContext(data:nil,width:800,height:560,bitsPerComponent:8,bytesPerRow:3200,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;padded.translateBy(x:80,y:80);clipped.root.render(in:padded);let bytes=padded.data!.assumingMemoryBound(to:UInt8.self)
        for y in 0..<560{for x in 0..<800 where x<80 || x>=720 || y<80 || y>=480{precondition(bytes[y*3200+x*4+3]==0,"Art escaped viewport")}}
        for i in 0..<90{_=LyricBackdropArtwork.geometry(style:.blueLock,size:.init(width:1000+i,height:700));_=LyricBackdropArtwork.soccerPitchPath(in:.init(x:0,y:0,width:1000+i,height:200))}
        precondition(LyricBackdropArtwork.cacheDiagnostics["layouts"]!<=48 && LyricBackdropArtwork.cacheDiagnostics["pitches"]!<=24)
        var capturedTimers:[BeatsDisplayFrameClock]=[];weak var renderer:LyricRendererView?;weak var native:ConstellationRendererView?
        func timer(_ object:Any)->BeatsDisplayFrameClock?{guard let v=Mirror(reflecting:object).children.first(where:{$0.label=="timer"})?.value else{return nil};return Mirror(reflecting:v).children.first?.value as? BeatsDisplayFrameClock}
        autoreleasepool{let v=LyricRendererView(frame:.init(x:0,y:0,width:640,height:360));renderer=v;let n=v.subviews.compactMap{$0 as? ConstellationRendererView}.first!;native=n;if let t=timer(v){capturedTimers.append(t)};if let t=timer(n){capturedTimers.append(t)};v.setRenderingEnabled(true);v.update(state(.blueLock));_=v.renderDisplaySnapshot();v.setRenderingEnabled(false)}
        precondition(renderer==nil && native==nil && capturedTimers.count==2 && capturedTimers.allSatisfy{!$0.isValid},"Temporary renderers retained a timer")
        let report:[String:Any]=["passed":true,"nativeCompositions":rows.count,"preservedCurrentRGBA":preservedRGBA,"preservedTypographyAndGeometry":preservedGlyphs,"newArtGlyphClearanceCompositions":clearanceChecks,"backgroundPixelsOverGlyphs":0,"shortMotion":shortMotion,"nativeMotionSamples":motionFrames,"loopValueAndVelocityContinuous":true,"loopSeconds":48,"zeroMotionStable":true,"nativeReduceMotion":NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,"nativeViewportOutsidePixels":0,"singleRetainedBankLayerCap":32,"layoutCacheCap":48,"pitchCacheCap":24,"temporaryRenderersReleased":true,"temporaryTimersInvalidated":2,"rows":rows,"scope":"Actual native windowless renderer snapshots and analytic art motion; no installed UI, GPU/compositor FPS or subjective device test." ]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS final artwork: \(rows.count) native compositions, \(preservedRGBA) Current RGBA, \(preservedGlyphs) typography/geometry, \(clearanceChecks) glyph masks, 2 real 30fps native clips")
    }
}
