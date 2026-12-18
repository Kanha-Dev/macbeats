import AppKit
import ImageIO

@main @MainActor enum AmbientPreviewCanvasTests {
    static var checks = 0
    static func check(_ yes: Bool, _ note: String) { guard yes else { fputs("FAIL: \(note)\n",stderr); exit(1) }; checks += 1 }
    static func bytes(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    static func alpha(_ image: CGImage, _ x: Int, _ y: Int) -> Double { Double(bytes(image)[y*image.bytesPerRow+x*4+3])/255 }
    static func mass(_ image: CGImage, corner: Bool = false) -> Double {
        let b = bytes(image); var total = 0.0
        for y in 0..<(corner ? min(40,image.height):image.height) { for x in 0..<(corner ? min(40,image.width):image.width) { total += Double(b[y*image.bytesPerRow+x*4+3])/255 } }
        return total
    }
    static func interiorMaximum(_ image: CGImage, inset: Int) -> Double {
        let b = bytes(image); var peak = 0
        guard image.width > inset*2, image.height > inset*2 else { return 0 }
        for y in inset..<(image.height-inset) { for x in inset..<(image.width-inset) { peak = max(peak,Int(b[y*image.bytesPerRow+x*4+3])) } }
        return Double(peak)/255
    }
    static func save(_ image: CGImage, _ url: URL) {
        let target = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(target,image,nil); check(CGImageDestinationFinalize(target),"PNG export")
    }
    static func reduced(_ image: CGImage, width: Int, height: Int) -> CGImage {
        let c = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high; c.draw(image,in:.init(x:0,y:0,width:width,height:height)); return c.makeImage()!
    }
    static func quarterCrestError(_ preview: CGImage, _ reference: CGImage) -> Double {
        let a = bytes(preview), b = bytes(reference); var difference = 0.0, total = 0.0
        // The upper-left quarter includes both the rounded corner and the
        // traveling crest. Restricting it avoids diluting error with the center.
        for y in 0..<min(60,preview.height) { for x in 0..<preview.width/2 {
            let av = Double(a[y*preview.bytesPerRow+x*4+3])/255, bv = Double(b[y*reference.bytesPerRow+x*4+3])/255
            difference += abs(av-bv); total += max(av,bv)
        } }
        return difference/max(0.0001,total)
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath:CommandLine.arguments[1]); try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let primary = NSColor(srgbRed:0.66,green:0.16,blue:1,alpha:1), secondary = NSColor(srgbRed:0.19,green:0.18,blue:1,alpha:1)
        let families:[AmbientAnimationMode]=[.wavePerimeter,.cometTrail,.plasmaStorm,.emberWake]
        func speed(_ mode:AmbientAnimationMode,_ version:LightMotionVersion)->Double {
            switch mode {case .wavePerimeter:return 0.14;case .cometTrail:return 0.19;case .plasmaStorm:return 0.12;case .emberWake:return 0.14;default:return 0.075}
        }
        let profiles:[(String,AmbientAnimationMode,LightMotionVersion,Double)] = families.flatMap{mode in mode.availableVersions.map{version in (mode.rawValue+" · "+version.title(for:mode),mode,version,speed(mode,version))}}+[("Orbit",.perimeter,.four,0.075)]

        var results: [[String:Any]] = []
        for size in [CGSize(width:220,height:200),CGSize(width:320,height:180),CGSize(width:420,height:140)] { for (name,mode,version,speed) in profiles {
            let view = AmbientLightView(frame:CGRect(origin:.zero,size:size)); view.layoutSubtreeIfNeeded(); view.setDisplayScale(2)
            check(view.rendererAvailable,"Actual preview Metal pipeline")
            let virtual = CGSize(width:1600,height:1600*size.height/size.width)
            var state = AmbientRenderState(primary:primary,secondary:secondary,intensity:0.5,bass:0.4,treble:0.3,beat:0.6,time:0.135/speed,thickness:0.38,glow:0.72,mode:mode,version:version)
            view.update(state); let raw = view.renderDisplaySnapshot()!, before = view.qualityDiagnostics
            view.setLogicalRenderSize(virtual); let image = view.renderDisplaySnapshot()!, diagnostics = view.qualityDiagnostics
            let width = Int(size.width*2), height = Int(size.height*2)
            check(image.width == width && image.height == height,"\(name) retains the actual small Retina drawable")
            check(diagnostics["drawableWidth"] as? Int == width && diagnostics["drawableHeight"] as? Int == height,"Virtual coordinates never allocate a full-screen preview drawable")
            check(diagnostics["logicalWidth"] as? Double == Double(size.width) && diagnostics["logicalHeight"] as? Double == Double(size.height),"Actual view bounds remain independently inspectable")
            check(diagnostics["effectiveRenderWidth"] as? Double == 1600 && abs((diagnostics["effectiveRenderHeight"] as! Double)-Double(virtual.height)) < 0.000001,"The shader receives the full logical scene at the preview aspect ratio")
            check(abs((diagnostics["logicalPointFootprint"] as! Double)-1600/Double(width)) < 0.000001,"Antialiasing uses the actual logical-points-per-preview-pixel footprint")
            check(bytes(view.renderSnapshot(width:width,height:height)!) == bytes(image),"Default snapshot coordinates honor the explicit logical override")
            if mode != .perimeter {
                let inset = Int(ceil(175*CGFloat(width)/1600))+2
                check(interiorMaximum(image,inset:inset) == 0,"\(name) confines all new light to the scaled edge band")
            }
            let reference = AmbientLightView(frame:CGRect(origin:.zero,size:virtual)); reference.layoutSubtreeIfNeeded(); reference.setDisplayScale(1); reference.update(state)
            let full = reference.renderDisplaySnapshot()!, downsampled = reduced(full,width:width,height:height)
            let relativeMass = mass(image)/max(0.0001,mass(downsampled)), crestError = quarterCrestError(image,downsampled)
            check(relativeMass > 0.70 && relativeMass < 1.30,"\(name) preview retains the native scene's normalized light coverage")
            check(crestError < 0.48,"\(name) quarter crest follows the downsampled native scene")
            if mode == .wavePerimeter && size.width == 220 {
                check(abs(mass(image,corner:true)-mass(downsampled,corner:true))/max(0.0001,mass(downsampled,corner:true)) < 0.30,"\(name) preview corner matches the independently reduced full-scene water volume")
            }
            state.notchWidth = 208; state.notchDepth = 32; view.update(state); let notched = view.renderDisplaySnapshot()!
            check(alpha(notched,width/2,2) == 0,"\(name) virtual notch leaves its actual cutout transparent")
            if size.width == 220 && mode == .wavePerimeter && version == .one {
                save(raw,out.appendingPathComponent("preview-before-logical-canvas.png")); save(image,out.appendingPathComponent("preview-after-logical-canvas.png")); save(notched,out.appendingPathComponent("preview-after-notch.png")); save(downsampled,out.appendingPathComponent("native-scene-reduced-reference.png"))
            }
            state.notchWidth = 0; state.notchDepth = 0; view.update(state); view.setLogicalRenderSize(nil)
            check(bytes(view.renderDisplaySnapshot()!) == bytes(raw),"Clearing the preview override restores identical default runtime pixels")
            check(view.qualityDiagnostics["logicalPointFootprint"] as? Double == before["logicalPointFootprint"] as? Double,"Default runtime pixel footprint is unchanged")
            for invalid in [CGSize.zero,CGSize(width:CGFloat.nan,height:200),CGSize(width:CGFloat.infinity,height:200),CGSize(width:-10,height:200),CGSize(width:100000,height:200)] {
                view.setLogicalRenderSize(virtual); view.setLogicalRenderSize(invalid)
                check(view.qualityDiagnostics["effectiveRenderWidth"] as? Double == Double(size.width),"Invalid virtual canvas dimensions safely reset the override")
            }
            results.append(["profile":name,"size":[Double(size.width),Double(size.height)],"virtualSize":[Double(virtual.width),Double(virtual.height)],"drawable":[width,height],"normalizedNativeMassRatio":relativeMass,"upperQuarterCrestError":crestError,"cornerAlphaMassBefore":mass(raw,corner:true),"cornerAlphaMassAfter":mass(image,corner:true),"cornerNativeReferenceMass":mass(downsampled,corner:true),"cornerPreviewToNativeRatio":mass(image,corner:true)/max(0.0001,mass(downsampled,corner:true)),"diagnostics":diagnostics])
        } }
        let report: [String:Any] = ["passed":true,"checks":checks,"scope":"Actual Metal preview canvas coordinates, small physical Retina drawables, scaled edge confinement, corner coverage, downsampled native-scene correspondence, notch and nil/invalid override restoration. The logical preview override preserves the native rendering budget.","cases":results]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS \(checks) logical preview-canvas checks across \(results.count) cases")
    }
}
