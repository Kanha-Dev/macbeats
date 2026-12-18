import AppKit
import CryptoKit
import ImageIO

@main struct WallpaperVariantProof {
    @MainActor static func main() {
        do {try run()} catch {FileHandle.standardError.write(Data("FAIL wallpaper variants: \(error)\n".utf8));exit(1)}
    }
    static func require(_ ok:Bool,_ message:String="Assertion") throws {if !ok {throw NSError(domain:"WallpaperVariants",code:1,userInfo:[NSLocalizedDescriptionKey:message])}}
    @MainActor static func run() throws {
        _ = NSApplication.shared
        let out=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/wallpaper-variants")
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        var rows:[[String:Any]]=[],checks=0,totalSamples=0
        let sizes=[CGSize(width:1280,height:800),CGSize(width:800,height:900)]
        var landscape:[[CGImage]]=[[],[],[]],gallery:[[CGImage]]=[[],[],[]],galleryRows=[[String:Any]]()
        for style in LyricVisualStyle.allCases {
            let names=LyricSceneWallpaper.variantNames(for:style)
            try require(names.count==3 && Set(names).count==3);checks+=1
            for (sizeIndex,size) in sizes.enumerated() {
                let protected=[CGRect(x:24,y:size.height-188,width:min(310,size.width*0.40),height:164),
                    CGRect(x:size.width-332,y:size.height-318,width:308,height:294),
                    CGRect(x:40,y:205,width:96,height:210),CGRect(x:size.width-125,y:150,width:100,height:195)]
                var hashes:Set<String>=[]
                for variant in 0..<3 {
                    let image=render(style,size,3,variant,protected)
                    let reference=render(style,size,1,variant,protected)
                    let a=bytes(image),b=bytes(reference);var samples=0,minContrast=100.0
                    try save(image,to:out.appendingPathComponent("current.png"));try save(reference,to:out.appendingPathComponent("reference.png"))
                    for rect in LyricSceneWallpaper.clearRegions(size:size,protectedRects:protected).map({$0.insetBy(dx:25,dy:25)}) where rect.width>0 && rect.height>0 {
                        for y in stride(from:Int(rect.minY),through:Int(rect.maxY),by:11) {
                            for x in stride(from:Int(rect.minX),through:Int(rect.maxX),by:11) {
                                // CGImage rows start at the visual top; supplied rectangles use AppKit bottom-left points.
                                let i=((image.height-1-y)*image.width+x)*4
                                try require(Array(a[i..<i+4])==Array(b[i..<i+4]),"Decorative artwork crossed a protected interior: \(style) / \(variant) / \(x),\(y) \(Array(a[i..<i+4])) / \(Array(b[i..<i+4]))")
                                try require(a[i+3]==255)
                                let rgb=[a[i],a[i+1],a[i+2]].map{value->Double in let x=Double(value)/255;return x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4)}
                                minContrast=min(minContrast,1.05/(rgb[0]*0.2126+rgb[1]*0.7152+rgb[2]*0.0722+0.05));samples+=1
                            }
                        }
                    }
                    try require(samples>100 && minContrast>=7,"Protected text contrast")
                    let hash=SHA256.hash(data:Data(a)).map{String(format:"%02x",$0)}.joined();hashes.insert(hash)
                    let stem=String(style.rendererIndex)+"-"+String(variant)+"-"+String(sizeIndex)
                    try save(image,to:out.appendingPathComponent(stem+".png"))
                    if sizeIndex==0 {landscape[variant].append(image)}
                    rows.append(["style":style.rawValue,"variant":variant,"name":names[variant],"size":[Int(size.width),Int(size.height)],"SHA256":hash,"protectedSamples":samples,"minimumWhiteContrast":minContrast]);checks+=3;totalSamples+=samples
                }
                try require(hashes.count==3,"Wallpaper choices are indistinguishable");checks+=1
            }
            var galleryHashes=Set<String>()
            for variant in 0..<3 {
                let thumb=LyricSceneWallpaper.thumbnail(style:style,size:.init(width:480,height:270),refinement:3,designVariant:variant)!
                let plain=LyricSceneWallpaper.thumbnail(style:style,size:.init(width:480,height:270),refinement:1,designVariant:variant)!
                let painted=bytes(thumb),base=bytes(plain)
                let detailPixels=stride(from:0,to:painted.count,by:4).filter {painted[$0] != base[$0] || painted[$0+1] != base[$0+1] || painted[$0+2] != base[$0+2]}.count
                try require(detailPixels>480*270/250,"Gallery detail was erased by unscaled full-size exclusions: \(style)/\(variant)")
                let hash=SHA256.hash(data:Data(painted)).map {String(format:"%02x",$0)}.joined();galleryHashes.insert(hash)
                gallery[variant].append(thumb)
                try save(thumb,to:out.appendingPathComponent("gallery-\(style.rendererIndex)-\(variant).png"))
                galleryRows.append(["style":style.rawValue,"variant":variant,"SHA256":hash,"visibleDecorativePixels":detailPixels]);checks+=1
            }
            try require(galleryHashes.count==3,"Gallery choices are indistinguishable: \(style)");checks+=1
        }
        for variant in 0..<3 {try sheet(landscape[variant],variant:variant,to:out.appendingPathComponent("collection-\(variant+1).png"));try sheet(gallery[variant],variant:variant,to:out.appendingPathComponent("gallery-collection-\(variant+1).png"))}
        let view=LyricSceneWallpaperView(frame:NSRect(x:0,y:0,width:1280,height:800))
        view.configure(style:.blueLock,active:true,scale:2,designVariant:2);view.layoutSubtreeIfNeeded()
        try require(!view.motionRunning,"Offscreen view retained ambient animation")
        view.needsDisplay=false
        for _ in 0..<30 {view.needsLayout=true;view.layoutSubtreeIfNeeded()}
        try require(!view.needsDisplay,"Stable repeated layouts request expensive background repaint")
        view.suspend();try require(!view.motionRunning);checks+=3
        let report:[String:Any]=["passed":true,"styles":17,"variantsPerStyle":3,"nativeWallpapers":rows.count,"nativeThumbnails":galleryRows.count,"checks":checks,"protectedInteriorSamples":totalSamples,"rows":rows,"galleryRows":galleryRows,"scope":"Actual native vector wallpapers at landscape and portrait sizes and gallery thumbnails. Supplied exclusion rectangles checked; complete foreground/clock/player compositions are a separate integration proof. No installed UI or compositor FPS claim."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS wallpaper variants: \(checks) checks, \(rows.count) native images, \(totalSamples) clear protected samples")
    }
    @MainActor static func render(_ style:LyricVisualStyle,_ size:CGSize,_ refinement:Int,_ variant:Int,_ protected:[CGRect])->CGImage {
        let c=CGContext(data:nil,width:Int(size.width),height:Int(size.height),bitsPerComponent:8,bytesPerRow:Int(size.width)*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        LyricSceneWallpaper.draw(context:c,style:style,size:size,refinement:refinement,designVariant:variant,protectedRects:protected)
        return c.makeImage()!
    }
    static func bytes(_ image:CGImage)->[UInt8] {Array(image.dataProvider!.data! as Data)}
    static func save(_ image:CGImage,to url:URL)throws {let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);try require(CGImageDestinationFinalize(d))}
    @MainActor static func sheet(_ images:[CGImage],variant:Int,to url:URL)throws {
        let tileW=384,tileH=268,width=tileW*3,height=tileH*6
        let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(NSColor(white:0.025,alpha:1).cgColor);c.fill(CGRect(x:0,y:0,width:width,height:height))
        for (i,image) in images.enumerated() {
            let x=(i%3)*tileW,y=height-(i/3+1)*tileH
            c.draw(image,in:CGRect(x:x,y:y+28,width:tileW,height:240))
            let style=LyricVisualStyle.allCases[i]
            let caption=style.rawValue+" · "+LyricSceneWallpaper.variantName(for:style,designVariant:variant)
            let graphics=NSGraphicsContext(cgContext:c,flipped:false);NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=graphics
            (caption as NSString).draw(at:CGPoint(x:x+8,y:y+7),withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.medium),.foregroundColor:NSColor(white:0.9,alpha:1)])
            NSGraphicsContext.restoreGraphicsState()
        }
        try save(c.makeImage()!,to:url)
    }
}
