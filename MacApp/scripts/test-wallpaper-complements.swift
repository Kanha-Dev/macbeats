import AppKit
import CryptoKit
import CoreText
import ImageIO

/// Production renderer + mode + controls, held at the same cue as the art tests.
/// The renderer uses full bounds: this is an art-composition comparison, not the
/// OverlayController's production clock/player-reserved immersive layout.
/// This fixture changes no live preferences, windows, playback or permissions.
@main @MainActor enum WallpaperComplementProof {
    static var checks=0
    static let scale:CGFloat=2
    static func expect(_ b:Bool,_ message:String)throws { checks+=1;if !b { throw NSError(domain:"WallpaperComplementProof",code:1,userInfo:[NSLocalizedDescriptionKey:message]) } }
    static func context(_ size:CGSize)->CGContext { let w=Int(size.width*scale),h=Int(size.height*scale);return CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)! }
    static func data(_ image:CGImage)->Data { let c=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.draw(image,in:.init(x:0,y:0,width:image.width,height:image.height));return Data(bytes:c.data!,count:c.bytesPerRow*c.height) }
    static func hash(_ image:CGImage)->String { SHA256.hash(data:data(image)).map { String(format:"%02x",$0) }.joined() }
    static func png(_ image:CGImage,_ url:URL)throws { let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);try expect(CGImageDestinationFinalize(d),"Native PNG export") }
    static func capture(_ view:NSView)->CGImage { view.layoutSubtreeIfNeeded();let s=view.bounds.size,b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(s.width*scale),pixelsHigh:Int(s.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!;b.size=s;b.bitmapData!.initialize(repeating:0,count:b.bytesPerRow*b.pixelsHigh);view.cacheDisplay(in:view.bounds,to:b);return b.cgImage! }
    static func label(_ text:String,_ at:CGPoint,_ c:CGContext) {c.textPosition=at;CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[.font:CTFontCreateWithName("Helvetica-Bold" as CFString,11,nil),.foregroundColor:NSColor.white.cgColor])),c)}
    static func sheet(_ rows:[(CGImage,String)],_ url:URL)throws { let w=480,h=324,rowCount=max(1,(rows.count+2)/3),c=CGContext(data:nil,width:w*3,height:h*rowCount,bitsPerComponent:8,bytesPerRow:w*3*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!;c.setFillColor(NSColor(white:0.025,alpha:1).cgColor);c.fill(.init(x:0,y:0,width:c.width,height:c.height));for(i,row) in rows.enumerated(){let x=(i%3)*w,y=(rowCount-1-i/3)*h;c.draw(row.0,in:.init(x:x,y:y+24,width:w,height:300));label(row.1,.init(x:x+8,y:y+7),c)};try png(c.makeImage()!,url) }
    static func run()throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited);NSApp.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let words=["We","could","be","heroes","just","for","one","night","Feel","every","word","together"].enumerated().map {RenderedWord(text:$0.element,lineID:$0.offset/4)}
        let sizes=[("main",CGSize(width:1280,height:800)),("portrait",CGSize(width:800,height:900))]
        var rows=[[String:Any]](),allCompositions=Set<String>()
        for(canvas,size) in sizes {for style:LyricVisualStyle in [.blueLock,.punkRocker] {
            let bounds=CGRect(origin:.zero,size:size),palette=LyricSceneWallpaper.palette(for:style),theme=LockControlsTheme(style:style,primary:.white,accent:palette.accent,secondary:palette.counter)
            let wallpaper=LyricModeWallpaper.allCases.first {$0.sceneStyle==style}!
            let player=MacBeatsLockControlsView(control:{_ in}),playerFrame=LockControlsGeometry.frame(in:bounds,safeAreaTop:0,collapsed:false,lyricMode:true)
            player.frame=CGRect(origin:.zero,size:playerFrame.size);player.update(.init(model:.init(title:"We could be heroes",artist:"Mac Beats composition proof",position:92,duration:210,paused:false,sourceLabel:"YouTube Music · Chrome"),theme:theme,collapsed:false,lyricMode:true,unlockedDisplayMode:true),animated:false,externallyAnimated:true);player.presentMotion(modeProgress:1,collapsedProgress:0,hiddenProgress:0)
            let playerImage=capture(player)
            var collection=[(CGImage,String)]()
            let artName = style == .blueLock ? "Fracture" : "Original Hope"
            try autoreleasepool {
                let renderer=LyricRendererView(frame:bounds);renderer.setDisplayScale(scale)
                let state=LyricRenderState(words:words,activeIndex:5,progress:0.48,style:style,primary:.white,highlight:.systemOrange,secondary:.systemCyan,energy:0.4,bass:0.3,beat:0.4,playbackTime:17.25,animationIntensity:1,playing:false)
                renderer.update(state)
                let foreground=renderer.renderDisplaySnapshot()!,native=renderer.subviews.compactMap {$0 as? ConstellationRendererView}.first!,art=renderer.renderArtworkSnapshot()!
                let gc=context(size);gc.scaleBy(x:scale,y:scale);native.typographyLayerSnapshot().render(in:gc);let glyph=gc.makeImage()!
                try png(art,out.appendingPathComponent("\(style.rendererIndex)-\(artName)-\(canvas)-actual-art-2x.png"))
                for design in 0...2 {try autoreleasepool {
                    let mode=MacBeatsLyricModeView(frame:bounds);mode.clockDateOverride=Date(timeIntervalSince1970:1_794_059_130)
                    mode.update(active:true,theme:theme,artwork:nil,displayScale:scale,presentation:.init(clockStyle:.automatic,clockPosition:.init(x:0.18,y:0.84),wallpaper:wallpaper,reservesAuthenticationArea:false,wallpaperDesignVariant:design),animated:false,externallyDriven:true);mode.renderTransition(progress:1,transitioning:false,reduceMotion:true)
                    let backdrop=capture(mode),c=context(size),pixels=CGRect(x:0,y:0,width:c.width,height:c.height)
                    c.draw(backdrop,in:pixels);c.draw(foreground,in:pixels);c.draw(playerImage,in:.init(x:playerFrame.minX*scale,y:playerFrame.minY*scale,width:playerFrame.width*scale,height:playerFrame.height*scale));let composition=c.makeImage()!
                    let id="\(style.rendererIndex)-\(artName)-wallpaper\(design)-\(canvas)",digest=hash(composition);allCompositions.insert(digest)
                    try png(composition,out.appendingPathComponent(id+"-2x.png"));collection.append((composition,artName+" · "+LyricSceneWallpaper.variantName(for:style,designVariant:design)))
                    let protections=[mode.clockFrame.insetBy(dx:-18,dy:-52),CGRect(x:max(0,size.width-368),y:max(0,size.height-470),width:min(368,size.width),height:min(470,size.height))]
                    let detail=context(size),base=context(size);detail.scaleBy(x:scale,y:scale);base.scaleBy(x:scale,y:scale)
                    LyricSceneWallpaper.draw(context:detail,style:style,size:size,refinement:3,designVariant:design,protectedRects:protections);LyricSceneWallpaper.draw(context:base,style:style,size:size,refinement:1,designVariant:design,protectedRects:protections)
                    let d=[UInt8](data(detail.makeImage()!)),b=[UInt8](data(base.makeImage()!)),g=[UInt8](data(glyph)),a=[UInt8](data(art))
                    var contrasts=[Double](),artDetailDeltas=[Double](),glyphCount=0
                    func linear(_ s:Double)->Double {s<=0.04045 ? s/12.92:pow((s+0.055)/1.055,2.4)}
                    for i in stride(from:0,to:d.count,by:16) {
                        if g[i+3]>100 { let l=0.2126*linear(Double(d[i])/255)+0.7152*linear(Double(d[i+1])/255)+0.0722*linear(Double(d[i+2])/255);contrasts.append(1.05/(l+0.05));glyphCount+=1 }
                        if a[i+3]>32 {artDetailDeltas.append((abs(Double(d[i])-Double(b[i]))+abs(Double(d[i+1])-Double(b[i+1]))+abs(Double(d[i+2])-Double(b[i+2])))/(3*255))}
                    }
                    try expect(!contrasts.isEmpty,"Actual glyph coverage");let p05=contrasts.sorted()[Int(Double(contrasts.count)*0.05)];try expect(p05>7,"Glyph wallpaper contrast ≥7:1 at95percent");try expect(bounds.contains(mode.clockFrame)&&bounds.contains(playerFrame),"Matched clock/player on canvas")
                    let artMean=artDetailDeltas.reduce(0,+)/Double(max(1,artDetailDeltas.count));try expect(artMean<0.035,"Wallpaper added mean channel interference below3.5percent under actual art")
                    rows.append(["style":style.rawValue,"art":artName,"wallpaper":LyricSceneWallpaper.variantName(for:style,designVariant:design),"canvas":canvas,"imageSHA256":digest,"glyphSHA256":hash(glyph),"actualGlyphSamples":glyphCount,"wallpaperWhiteContrastP05":p05,"meanAddedWallpaperChannelDeltaUnderNativeArt":artMean,"artSampleCount":artDetailDeltas.count,"clock":mode.resolvedClockStyle.rawValue])
                    mode.suspendTransition();try expect(!mode.animationRunning && !mode.clockTickRunning,"No retained CPU clocks")
                }}
                renderer.setRenderingEnabled(false)
            }
            try sheet(collection,out.appendingPathComponent("\(style.rendererIndex)-\(canvas)-three-complements.png"));player.suspendAnimations()
        }}
        try expect(allCompositions.count==12,"Every art/wallpaper pair distinct on both canvases")
        let report:[String:Any]=["passed":true,"checks":checks,"composedNativeCaptures":12,"artCaptures":4,"rows":rows,"scope":"Actual production LyricRendererView foreground + MacBeatsLyricModeView wallpaper and matched clock + expanded native player,2x offscreen. Same heldcue as focused art tests. Actual glyph/foreground masks sampled separately. Environmental overlap metric is mean additional RGB detail under foreground art; no claim that zero wallpaper pixels ever lie behind atmospheric native art. No live UI or compositor performance claim."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS wallpaper complements: \(checks) checks,12 native compositions")
    }
    static func main() {do {try run()}catch {fputs("FAIL wallpaper complements: \(error.localizedDescription)\n",stderr);exit(1)}}
}
