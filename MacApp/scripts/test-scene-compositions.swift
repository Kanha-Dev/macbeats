import AppKit
import CryptoKit
import ImageIO
import CoreText

@main @MainActor enum SceneCompositionProof {
    static var checks=0
    static let scale:CGFloat=2
    static func expect(_ b:Bool,_ message:String)throws{checks+=1;if !b{throw NSError(domain:"SceneCompositionProof",code:1,userInfo:[NSLocalizedDescriptionKey:message])}}
    static func hash(_ data:Data)->String{SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
    static func data(_ image:CGImage)->Data{let c=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.draw(image,in:.init(x:0,y:0,width:image.width,height:image.height));return Data(bytes:c.data!,count:c.bytesPerRow*c.height)}
    static func png(_ image:CGImage,_ url:URL)throws{let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);try expect(CGImageDestinationFinalize(d),"Native PNG export")}
    static func capture(_ view:NSView)->CGImage{view.layoutSubtreeIfNeeded();let s=view.bounds.size,b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(s.width*scale),pixelsHigh:Int(s.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!;b.size=s;b.bitmapData!.initialize(repeating:0,count:b.bytesPerRow*b.pixelsHigh);view.cacheDisplay(in:view.bounds,to:b);return b.cgImage!}
    static func sheet(_ images:[(CGImage,String)],columns:Int,to url:URL)throws{let w=384,h=264,rows=(images.count+columns-1)/columns,c=CGContext(data:nil,width:w*columns,height:h*rows,bitsPerComponent:8,bytesPerRow:w*columns*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.setFillColor(NSColor(white:0.035,alpha:1).cgColor);c.fill(.init(x:0,y:0,width:c.width,height:c.height));for(i,item)in images.enumerated(){let x=(i%columns)*w,y=(rows-1-i/columns)*h;c.draw(item.0,in:.init(x:x,y:y+24,width:w,height:240));c.textPosition = .init(x:x+8,y:y+7);CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:item.1,attributes:[.font:CTFontCreateWithName("Helvetica-Bold" as CFString,11,nil),.foregroundColor:NSColor.white.cgColor])),c)};try png(c.makeImage()!,url)}
    static func main()throws{
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited);NSApp.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let words=["Every","moment","feels","alive","We","find","a","place","to","shine","Here","together"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/4)}
        let styles=LyricModeWallpaper.allCases.compactMap(\.sceneStyle)
        var rows=[[String:Any]](),finals=[(CGImage,String)](),comparisons=[(CGImage,String)](),finalHashes=Set<String>()
        let sizes=[("main",CGSize(width:1280,height:800)),("narrow",CGSize(width:800,height:600))]
        for(canvas,size)in sizes{for style in styles{try autoreleasepool{
            let palette=LyricSceneWallpaper.palette(for:style),theme=LockControlsTheme(style:style,primary:.white,accent:palette.accent,secondary:palette.counter),bounds=CGRect(origin:.zero,size:size)
            let renderer=LyricRendererView(frame:bounds);renderer.setDisplayScale(scale)
            let state=LyricRenderState(words:words,activeIndex:5,progress:0.48,style:style,primary:.white,highlight:palette.accent,secondary:palette.counter,fontScale:1,energy:0.42,bass:0.38,beat:0.65,playbackTime:17.25,animationIntensity:1,playing:false,typographyReferenceSize:size,expandedContext:true)
            renderer.update(state);let foreground=renderer.renderDisplaySnapshot()!,art=renderer.renderArtworkSnapshot()!
            let native=renderer.subviews.compactMap{$0 as? ConstellationRendererView}.first!,glyphLayer=native.typographyLayerSnapshot(),gc=CGContext(data:nil,width:Int(size.width*scale),height:Int(size.height*scale),bitsPerComponent:8,bytesPerRow:Int(size.width*scale)*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            gc.scaleBy(x:scale,y:scale);glyphLayer.render(in:gc);let glyph=gc.makeImage()!,glyphBytes=data(style.usesNativeScene ? glyph:foreground)
            let player=MacBeatsLockControlsView(control:{_ in}),playerFrame=LockControlsGeometry.frame(in:bounds,safeAreaTop:0,collapsed:false,lyricMode:true)
            player.frame=CGRect(origin:.zero,size:playerFrame.size);player.update(.init(model:.init(title:"Every moment",artist:"Mac Beats native preview",position:92,duration:210,paused:false,sourceLabel:"YouTube Music · Chrome"),theme:theme,collapsed:false,lyricMode:true,unlockedDisplayMode:true),animated:false,externallyAnimated:true)
            player.presentMotion(modeProgress:1,collapsedProgress:0,hiddenProgress:0);let playerImage=capture(player)
            let mode=MacBeatsLyricModeView(frame:bounds);mode.clockDateOverride=Date(timeIntervalSince1970:1_794_059_130)
            let wallpaper=LyricModeWallpaper.allCases.first{$0.sceneStyle==style}!
            var stageHashes=Set<String>(),detailsInsideClearance=0,contrastSamples=[Double](),artistSamples=[Double]()
            var local=[(CGImage,String)]()
            for pass in 1...3{
                mode.wallpaperDesignIteration=pass;mode.update(active:true,theme:theme,artwork:nil,displayScale:scale,presentation:.init(clockStyle:.automatic,clockPosition:.init(x:0.18,y:0.84),wallpaper:wallpaper,reservesAuthenticationArea:false),animated:false,externallyDriven:true);mode.renderTransition(progress:1,transitioning:false,reduceMotion:true)
                let backdrop=capture(mode),c=CGContext(data:nil,width:foreground.width,height:foreground.height,bitsPerComponent:8,bytesPerRow:foreground.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.draw(backdrop,in:CGRect(x:0,y:0,width:c.width,height:c.height));c.draw(foreground,in:CGRect(x:0,y:0,width:c.width,height:c.height));c.draw(playerImage,in:CGRect(x:playerFrame.minX*scale,y:playerFrame.minY*scale,width:playerFrame.width*scale,height:playerFrame.height*scale));let composed=c.makeImage()!
                let id=String(style.rendererIndex)+"-"+canvas+"-pass"+String(pass);try png(composed,out.appendingPathComponent(id+"-2x.png"));stageHashes.insert(hash(data(composed)));local.append((composed,style.rawValue+" · "+String(pass)))
                if pass==3 {
                    finalHashes.insert(hash(data(composed)));finals.append((composed,style.rawValue+" · "+canvas))
                    try png(art,out.appendingPathComponent(String(style.rendererIndex)+"-"+canvas+"-actual-art-mask-2x.png"))
                    let detail=CGContext(data:nil,width:c.width,height:c.height,bitsPerComponent:8,bytesPerRow:c.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!,base=CGContext(data:nil,width:c.width,height:c.height,bitsPerComponent:8,bytesPerRow:c.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                    detail.scaleBy(x:scale,y:scale);base.scaleBy(x:scale,y:scale)
                    let protections=[mode.clockFrame.insetBy(dx:-18,dy:-52),CGRect(x:max(0,size.width-368),y:max(0,size.height-470),width:min(368,size.width),height:min(470,size.height))]
                    LyricSceneWallpaper.draw(context:detail,style:style,size:size,refinement:3,protectedRects:protections)
                    LyricSceneWallpaper.draw(context:base,style:style,size:size,refinement:0,protectedRects:protections)
                    let db=data(detail.makeImage()!),bb=data(base.makeImage()!),ab=data(art)
                    let mask=CGContext(data:nil,width:c.width,height:c.height,bitsPerComponent:8,bytesPerRow:c.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                    mask.scaleBy(x:scale,y:scale);mask.setFillColor(NSColor.white.cgColor)
                    for region in LyricSceneWallpaper.clearRegions(size:size,protectedRects:protections) {mask.fill(region.insetBy(dx:24,dy:24))}
                    let mb=data(mask.makeImage()!)
                    db.withUnsafeBytes{dd in bb.withUnsafeBytes{bd in glyphBytes.withUnsafeBytes{gd in ab.withUnsafeBytes{ad in
                        let d=dd.bindMemory(to:UInt8.self),b=bd.bindMemory(to:UInt8.self),g=gd.bindMemory(to:UInt8.self),a=ad.bindMemory(to:UInt8.self),m=[UInt8](mb)
                        func linear(_ value:Double)->Double{value<=0.04045 ? value/12.92:pow((value+0.055)/1.055,2.4)}
                        for y in stride(from:0,to:c.height,by:2){for x in stride(from:0,to:c.width,by:2){let offset=(y*c.width+x)*4
                            if m[offset+3]>0 && (d[offset] != b[offset] || d[offset+1] != b[offset+1] || d[offset+2] != b[offset+2]){detailsInsideClearance+=1}
                            let luminance=0.2126*linear(Double(d[offset])/255)+0.7152*linear(Double(d[offset+1])/255)+0.0722*linear(Double(d[offset+2])/255)
                            if g[offset+3]>100{contrastSamples.append((1.05)/(luminance+0.05))}
                            if a[offset+3]>32{artistSamples.append(luminance)}
                        }}
                    }}}}
                }
            }
            try expect(stageHashes.count==3,"Three real complementary refinements "+style.rawValue)
            try expect(bounds.contains(mode.clockFrame) && bounds.contains(playerFrame),"Actual matched clock and full player remain on canvas")
            try expect(detailsInsideClearance==0,"Decorative wallpaper detail stays outside clock/player/lyric clear interiors: \(style.rawValue), \(canvas), \(detailsInsideClearance)")
            try expect(!contrastSamples.isEmpty,"Actual native glyph or GPU foreground coverage is present")
            if !contrastSamples.isEmpty{let p05=contrastSamples.sorted()[Int(Double(contrastSamples.count)*0.05)];try expect(p05>7,"At least95percentofglyphmask samples retain7:1white-to-wallpaper contrast")}
            if canvas=="main"{comparisons+=local}
            rows.append(["style":style.rawValue,"canvas":canvas,"nativeRefinements":stageHashes.count,"selectedRefinement":3,"actualClock":mode.resolvedClockStyle.rawValue,"glyphRGBA256":hash(glyphBytes),"artRGBA256":hash(data(art)),"actualArtMaskSamples":artistSamples.count,"contrastMaskKind":style.usesNativeScene ? "native typography only":"actual GPU foreground (includes word paper/art)","contrastSampleCount":contrastSamples.count,"detailPixelsInsideClearInteriors":detailsInsideClearance,"whiteContrastP05":contrastSamples.isEmpty ? 0:contrastSamples.sorted()[Int(Double(contrastSamples.count)*0.05)]])
            mode.suspendTransition();player.suspendAnimations();renderer.setRenderingEnabled(false)
            try expect(!mode.animationRunning && !mode.clockTickRunning && !player.progressAnimationRunning,"Nonpresenting samples retain no CPU animation clock")
        }}}
        try expect(finalHashes.count==34,"All17scenes retain distinct composition on both canvases")
        try sheet(finals.filter{$0.1.hasSuffix("main")},columns:4,to:out.appendingPathComponent("seventeen-compositions-main-final.png"))
        try sheet(finals.filter{$0.1.hasSuffix("narrow")},columns:4,to:out.appendingPathComponent("seventeen-compositions-narrow-final.png"))
        try sheet(comparisons,columns:3,to:out.appendingPathComponent("all-three-composed-refinements.png"))
        let report:[String:Any]=["passed":true,"checks":checks,"composedNativeCaptures":102,"scenes":rows,"selectedRefinement":3,"windowsPresented":false,"productionPreferencesChanged":false,"scope":"Actual production wallpaper+matched clock+native full-density lyrics/art+expanded player, offscreen native2x. Wallpaperclearance checks measure decorativepass3 vs pass1inside protectedinteriors; basegradient intentionally remains. Whitecontrast is wallpaper-to-white only, not a guarantee for every brushfill/glyphcolor. Nativeartmask is measured independently from typography. Metal styles use actual foregroundcoverage includingwordpaper/art because their native typography-only layer is empty; this broader mask is explicitly labeledperrow. This is not GPU/compositor/physicaldisplayvalidation."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS scene compositions: \(checks) checks")
    }
}
