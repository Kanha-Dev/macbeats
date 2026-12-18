import AppKit
import CryptoKit
import ImageIO
import CoreText

/// Final Fracture / Original Hope art. An optional frozen 1.39 run supplies the
/// selected reference compositions; no alternatives remain in production.
@main @MainActor enum FinalLyricArtTests {
    static let reviewed:[LyricVisualStyle]=[.blueLock,.punkRocker]
    static let words=["We","could","be","heroes","just","for","one","night","Feel","every","word","together"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/4)}
    static func hash(_ data:Data)->String{SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
    static func state(_ style:LyricVisualStyle,time:Double=17.25,intensity:Double=1)->LyricRenderState{
        var v=LyricRenderState(words:words,activeIndex:5,progress:0.48,style:style,primary:.white,highlight:.systemOrange,secondary:.systemCyan,energy:0.4,bass:0.3,beat:0.4,playbackTime:time,animationIntensity:intensity,playing:false)
        #if MACBEATS_ART_BASELINE
        v.artworkVariant = style == .blueLock ? .cinematic:.original
        #endif
        return v
    }
    static func marks(_ style:LyricVisualStyle,_ size:CGSize)->[LyricBackdropArtwork.Mark]{
        #if MACBEATS_ART_BASELINE
        return LyricBackdropArtwork.geometry(style:style,variant:style == .blueLock ? .cinematic:.original,size:size)
        #else
        return LyricBackdropArtwork.geometry(style:style,size:size)
        #endif
    }
    static func png(_ image:CGImage,_ url:URL){let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);precondition(CGImageDestinationFinalize(d))}
    static func load(_ url:URL)->CGImage{CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL,nil)!,0,nil)!}
    static func rgba(_ image:CGImage)->Data{let c=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.setBlendMode(.copy);c.draw(image,in:.init(x:0,y:0,width:image.width,height:image.height));return Data(bytes:c.data!,count:c.bytesPerRow*c.height)}
    static func image(_ layer:CALayer,_ size:CGSize,scale:CGFloat=2)->CGImage{let w=Int(size.width*scale),h=Int(size.height*scale),c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.scaleBy(x:scale,y:scale);layer.render(in:c);return c.makeImage()!}
    static func geometryHash(_ native:ConstellationRendererView)throws->String{let d=native.sceneDiagnostics;return hash(try JSONSerialization.data(withJSONObject:["words":d["wordLayers"] ?? [],"rows":d["logicalRows"] ?? 0,"indexes":d["selectedIndexes"] ?? [],"hero":d["blueHeroSlots"] ?? []],options:[.sortedKeys]))}
    static func values(_ p:LyricBackdropArtwork.Pose)->[Double]{[p.position.x,p.position.y,p.rotation,p.scale,p.scaleX,p.scaleY,p.shear,Double(p.opacity),p.strokeEnd]}
    static func resized(_ image:CGImage,_ width:Int)->CGImage{let h=Int(Double(width)*Double(image.height)/Double(image.width)),c=CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.interpolationQuality = .high;c.draw(image,in:.init(x:0,y:0,width:width,height:h));return c.makeImage()!}
    static func sheet(_ rows:[(String,[CGImage])],_ url:URL){let cell=CGSize(width:480,height:300),head:CGFloat=42,w=1920,h=Int((cell.height+head)*CGFloat(rows.count)),c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.setFillColor(NSColor(white:0.025,alpha:1).cgColor);c.fill(.init(x:0,y:0,width:w,height:h));NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:false);for(i,row)in rows.enumerated(){let y=CGFloat(h)-CGFloat(i+1)*(cell.height+head);(row.0 as NSString).draw(at:.init(x:14,y:y+cell.height+12),withAttributes:[.font:NSFont.systemFont(ofSize:17,weight:.semibold),.foregroundColor:NSColor.white]);for(j,img)in row.1.enumerated(){c.draw(img,in:.init(x:CGFloat(j)*cell.width,y:y,width:cell.width,height:cell.height))}};NSGraphicsContext.restoreGraphicsState();png(c.makeImage()!,url)}
    static func main()throws{
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let baseline=CommandLine.arguments.count>2 ? URL(fileURLWithPath:CommandLine.arguments[2]):nil
        let repeatedBaseline=CommandLine.arguments.count>3 ? URL(fileURLWithPath:CommandLine.arguments[3]):nil
        var repeatedRows:[String:[String:Any]]=[:]
        if let repeatedBaseline{let data=try Data(contentsOf:repeatedBaseline.appendingPathComponent("verification.json")),obj=try JSONSerialization.jsonObject(with:data) as! [String:Any];for row in obj["rows"] as! [[String:Any]]{repeatedRows[row["id"] as! String]=row}}
        // Independent same-version references may differ in isolated CoreText
        // edge antialiasing. Require a whole-frame exact match to one capture,
        // never a tolerance, per-pixel union or changed glyph geometry.
        var referenceRows:[String:[String:Any]]=[:]
        if let baseline{let data=try Data(contentsOf:baseline.appendingPathComponent("verification.json")),obj=try JSONSerialization.jsonObject(with:data) as! [String:Any];for row in obj["rows"] as! [[String:Any]]{referenceRows[row["id"] as! String]=row}}
        let background=NSColor(srgbRed:0.018,green:0.026,blue:0.045,alpha:1),sizes:[(String,CGSize)]=[("main",.init(width:1280,height:800)),("narrow",.init(width:744,height:700)),("mini",.init(width:360,height:240)),("portrait",.init(width:600,height:900))]
        var checks=0,masks=0,footprints=0,exactCompositions=0,exactGlyphs=0,capeChanges=0,rows:[[String:Any]]=[],contact:[(String,[CGImage])]=[]
        for(canvas,size)in sizes{
            let styles=canvas == "main" ? LyricVisualStyle.allCases:reviewed
            for style in styles{
                let view=LyricRendererView(frame:.init(origin:.zero,size:size));view.setDisplayScale(2);view.update(state(style))
                let full=view.renderSnapshot(background:background)!,native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!,glyph=image(native.typographyLayerSnapshot(),size),fullData=rgba(full),glyphData=rgba(glyph),geometry=try geometryHash(native),id="\(style.rendererIndex)-\(canvas)"
                png(full,out.appendingPathComponent(id+".png"));png(glyph,out.appendingPathComponent(id+"-glyph.png"))
                var row:[String:Any]=["id":id,"style":style.rawValue,"canvas":canvas,"fullSHA256":hash(fullData),"glyphSHA256":hash(glyphData),"geometrySHA256":geometry]
                if let baseline,let old=referenceRows[id]{
                    let repeatRow=repeatedRows[id],glyphHash=hash(glyphData)
                    let exactGlyph=old["glyphSHA256"] as? String==glyphHash || repeatRow?["glyphSHA256"] as? String==glyphHash
                    guard exactGlyph && old["geometrySHA256"] as? String==geometry else { throw NSError(domain:"FinalLyricArt",code:1,userInfo:[NSLocalizedDescriptionKey:"Final art changed actual typography: \(id)"]) };exactGlyphs+=1
                    let oldFull=rgba(load(baseline.appendingPathComponent(id+".png")));precondition(oldFull.count==fullData.count)
                    let repeatedFull=repeatedBaseline.map{rgba(load($0.appendingPathComponent(id+".png")))}
                    if style == .punkRocker{
                        var changed=0,minX=full.width,minY=full.height,maxX=0,maxY=0,redder=0
                        oldFull.withUnsafeBytes{aa in fullData.withUnsafeBytes{bb in let a=aa.bindMemory(to:UInt8.self),b=bb.bindMemory(to:UInt8.self);for i in stride(from:0,to:a.count,by:4){if a[i] != b[i] || a[i+1] != b[i+1] || a[i+2] != b[i+2] || a[i+3] != b[i+3]{let pixel=i/4,x=pixel%full.width,y=pixel/full.width;precondition(x<full.width*36/100,"Non-cape foreground pixels changed: \(id)");changed+=1;minX=min(minX,x);minY=min(minY,y);maxX=max(maxX,x);maxY=max(maxY,y);if Int(b[i])-Int(b[i+1])>Int(a[i])-Int(a[i+1]){redder+=1}}}}}
                        precondition(changed>0 && redder>0,"Cape did not gain scarlet color");capeChanges+=1;row["capeChangedPixels"]=changed;row["changedBoundsPixels"]=[minX,minY,maxX,maxY];row["scarletShiftPixels"]=redder
                    }else{guard oldFull==fullData || repeatedFull==fullData else {throw NSError(domain:"FinalLyricArt",code:2,userInfo:[NSLocalizedDescriptionKey:"Unrelated or selected Fracture RGBA changed: \(id)"])};exactCompositions+=1}
                }
                if reviewed.contains(style){
                    let scene=LyricBackdropScene(),geometryMarks=marks(style,size);precondition(geometryMarks.count==(style == .blueLock ? 24:12))
                    for t in [0.0,0.25,0.5,1,2]{let s=state(style,time:t);scene.update(s,size:size,time:t,scale:2,protectedRects:native.artTextExclusionRects,sample:true);let art=rgba(image(scene.root,size));var overlap=0;glyphData.withUnsafeBytes{aa in art.withUnsafeBytes{bb in let a=aa.bindMemory(to:UInt8.self),b=bb.bindMemory(to:UInt8.self);for i in stride(from:3,to:a.count,by:4){if a[i]>32 && b[i]>0{overlap+=1}}}};precondition(overlap==0,"Art crossed actual glyph pixels: \(id)");masks+=1}
                    precondition(scene.legacyOpacity==1 && scene.retainedLayerCount<=24)
                    for mark in geometryMarks{
                        let zero=values(LyricBackdropArtwork.pose(mark,time:0,intensity:0));precondition(zero==values(LyricBackdropArtwork.pose(mark,time:19,intensity:0)))
                        precondition(zip(values(LyricBackdropArtwork.pose(mark,time:0,intensity:1)),values(LyricBackdropArtwork.pose(mark,time:48,intensity:1))).allSatisfy{abs($0-$1)<0.00001})
                        // Exact120Hz phase samples across the seam, plus a full
                        //48-second motion envelope at0.1-second steps.
                        for frame in -4...244{let p=LyricBackdropArtwork.pose(mark,time:Double(frame)/120,intensity:1.6);precondition(values(p).allSatisfy{$0.isFinite} && p.scale>0 && p.scaleX>0 && p.scaleY>0);checks+=1}
                        for frame in 0...480{let p=LyricBackdropArtwork.pose(mark,time:Double(frame)/10,intensity:1.6),r=mark.radius*p.scale,c=cos(p.rotation),s=sin(p.rotation);var transform=CGAffineTransform(a:c*r*p.scaleX,b:s*r*p.scaleX,c:r*(c*p.shear-s*p.scaleY),d:r*(s*p.shear+c*p.scaleY),tx:p.position.x,ty:p.position.y);let box=mark.path.copy(using:&transform)!.boundingBoxOfPath;precondition(box.minX>=11 && box.minY>=11 && box.maxX<=size.width-11 && box.maxY<=size.height-11,"Motion escaped gutter: \(id) \(mark.kind)");footprints+=1}
                    }
                }
                rows.append(row);view.setRenderingEnabled(false)
            }
        }
        let scene=LyricBackdropScene(),size=CGSize(width:1280,height:800);var v=state(.blueLock),protected=[CGRect(x:400,y:300,width:150,height:80)]
        scene.update(v,size:size,time:0,scale:2,protectedRects:protected,sample:true);let configurations=scene.staticConfigurationUpdates,maskCount=scene.maskRebuilds
        for frame in 1...240{scene.update(v,size:size,time:Double(frame)/120,scale:2,protectedRects:protected,sample:true)}
        precondition(scene.staticConfigurationUpdates==configurations && scene.maskRebuilds==maskCount,"Retained final art rebuilt static data at120Hz")
        v.highlight = .systemPink;scene.update(v,size:size,time:2,scale:2,protectedRects:protected,sample:true);precondition(scene.staticConfigurationUpdates==configurations+1)
        scene.update(v,size:size,time:2,scale:1,protectedRects:protected,sample:true);precondition(scene.staticConfigurationUpdates==configurations+2)
        protected[0].origin.x += 0.00001;scene.update(v,size:size,time:2,scale:1,protectedRects:protected,sample:true);precondition(scene.maskRebuilds==maskCount+1)
        v.style = .simple;scene.update(v,size:size,time:2,scale:1,protectedRects:[],sample:true);precondition(scene.root.isHidden && scene.visibleLayers==0)
        v.style = .blueLock;scene.update(v,size:size,time:2,scale:1,protectedRects:[],sample:true);precondition(!scene.root.isHidden && scene.visibleLayers==24)
        let pieces=marks(.blueLock,size).filter{$0.kind=="puzzleFracture"};precondition(pieces.count==18 && Set(pieces.map{$0.center.x}).count==18 && Set(pieces.map{$0.center.y}).count==18,"Fracture lost irregular scatter")
        for style in reviewed{
            let view=LyricRendererView(frame:.init(origin:.zero,size:size));view.setDisplayScale(2);var captures:[CGImage]=[],motionHashes:Set<String>=[]
            for time in [0.0,0.5,1,2]{view.update(state(style,time:time));captures.append(view.renderSnapshot(background:background)!);let s=LyricBackdropScene();s.update(state(style,time:time),size:size,time:time,scale:2,protectedRects:[],sample:true);motionHashes.insert(hash(rgba(image(s.root,size))))}
            precondition(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || motionHashes.count==4)
            let name=style == .blueLock ? "Blue Lock · Fracture":"Punk Rocker · Original Hope · Scarlet cape"
            contact.append((name+" /0s ·0.5s ·1s ·2s",captures))
            let gif=CGImageDestinationCreateWithURL(out.appendingPathComponent("\(style.rendererIndex)-motion.gif") as CFURL,"com.compuserve.gif" as CFString,61,nil)!;CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
            for frame in 0...60{view.update(state(style,time:Double(frame)/30));CGImageDestinationAddImage(gif,resized(view.renderSnapshot(background:background)!,800),[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:1.0/30]] as CFDictionary)}
            precondition(CGImageDestinationFinalize(gif));view.setRenderingEnabled(false)
        }
        sheet(contact,out.appendingPathComponent("final-artwork.png"))
        for i in 0..<90{_=marks(.blueLock,.init(width:1000+i,height:700))};precondition(LyricBackdropArtwork.cacheDiagnostics["layouts"]!<=48)
        #if MACBEATS_ART_BASELINE
        let isBaseline=true
        #else
        let isBaseline=false
        #endif
        let report:[String:Any]=["passed":true,"baseline":isBaseline,"selectedArt":["Blue Lock":"Fracture","Punk Rocker":"Original Hope"],"compositions":rows.count,"exactReferenceCompositions":exactCompositions,"exactReferenceTypography":exactGlyphs,"scarletCapeComparisons":capeChanges,"independentSameVersionReferenceRepeat":repeatedBaseline != nil,"referenceComparison":"Exact whole frame to reference A or independent same-version B; no tolerance and no per-pixel mixing","glyphMasks":masks,"glyphOverlapPixels":0,"motionFootprints":footprints,"motionPhase120HzSamples":checks,"static120HzReuseTicks":240,"layoutCacheCap":48,"motionClips":2,"motionClipFPS":30,"rows":rows,"scope":"Actual native windowless compositions and retained-vector sampling.120Hz numeric phase validation is not a physical compositorFPS claim; GIFs are offline30fps proofs." ]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS final lyric art: \(rows.count) native compositions, \(masks) glyph masks, \(footprints) sampled footprints; \(exactCompositions) exact reference RGBA /\(exactGlyphs) exact type, \(capeChanges) isolated scarlet cape comparisons")
    }
}
