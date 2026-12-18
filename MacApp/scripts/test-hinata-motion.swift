import AppKit
import CoreVideo
import ImageIO
import CryptoKit
@preconcurrency import AVFoundation

/// Isolated native vector/animation proof. The standalone warm court is an
/// external preview plate; it is never loaded by the application renderer.
@main @MainActor enum HinataMotionProof {
    static var checks = 0
    static let width = 960, height = 960, fps = 60
    static func expect(_ value: Bool, _ message: String) throws {
        checks += 1
        if !value { throw NSError(domain: "MacBeatsHinataMotion", code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func write(_ value: [String: Any], _ url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }
    static func raster(size: CGSize, progress: Double,
                       scale: Int = 2, margin: Int = 0) -> NSBitmapImageRep {
        let w = Int(size.width) + margin*2, h = Int(size.height) + margin*2
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w*scale, pixelsHigh: h*scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let c = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        c.clear(.init(x: 0, y: 0, width: w*scale, height: h*scale))
        c.translateBy(x: CGFloat(margin*scale), y: CGFloat((Int(size.height)+margin)*scale))
        c.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        BeatsSportsClickArtwork.draw(context: c, theme: .haikyuu, size: size,
            progress: progress, revision: 5)
        return bitmap
    }
    static func alphaStats(_ bitmap: NSBitmapImageRep, region: CGRect, scale: Int) -> (mean: Double, pixels: Int) {
        let p = bitmap.bitmapData!, a = bitmap.bitmapFormat.contains(.alphaFirst) ? 0 : 3
        let x0 = max(0, Int(ceil(region.minX*CGFloat(scale))))
        let y0 = max(0, Int(ceil(region.minY*CGFloat(scale))))
        let x1 = min(bitmap.pixelsWide, Int(floor(region.maxX*CGFloat(scale))))
        let y1 = min(bitmap.pixelsHigh, Int(floor(region.maxY*CGFloat(scale))))
        var sum = 0.0, count = 0, nonempty = 0
        if x1>x0 && y1>y0 {
            for y in y0..<y1 { for x in x0..<x1 {
                let alpha = p[y*bitmap.bytesPerRow+x*4+a]; sum += Double(alpha)/255; count += 1
                if alpha>0 { nonempty += 1 }
            }}
        }
        return (count>0 ? sum/Double(count) : 0, nonempty)
    }
    static func ballColorCounts(_ bitmap:NSBitmapImageRep,sample:BeatsHinataSpriteArtwork.Sample,scale:Int)->(blue:Int,yellow:Int) {
        let p=bitmap.bitmapData!,first=bitmap.bitmapFormat.contains(.alphaFirst),a=first ? 0:3
        let radius=max(sample.ballAxes.width,sample.ballAxes.height)
        let x0=max(0,Int((sample.ballCenter.x-radius)*CGFloat(scale))),x1=min(bitmap.pixelsWide,Int((sample.ballCenter.x+radius)*CGFloat(scale))+1)
        let y0=max(0,Int((sample.ballCenter.y-radius)*CGFloat(scale))),y1=min(bitmap.pixelsHigh,Int((sample.ballCenter.y+radius)*CGFloat(scale))+1)
        var blue=0,yellow=0
        for y in y0..<y1 {for x in x0..<x1 {
            let i=y*bitmap.bytesPerRow+x*4
            if p[i+a]<160 {continue}
            let r=Double(p[i+(first ? 1:0)])/255,g=Double(p[i+(first ? 2:1)])/255,b=Double(p[i+(first ? 3:2)])/255
            if b>r*1.25 && b>g*1.10 && b>0.20 {blue+=1}
            if r>0.45 && g>0.35 && b<min(r,g)*0.62 {yellow+=1}
        }}
        return(blue,yellow)
    }
    static func background(_ c: CGContext, image: CGImage, size: CGSize) {
        c.saveGState(); defer { c.restoreGState() }
        c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)
        c.draw(image, in: .init(origin: .zero, size: size))
    }
    static func standalone(_ c: CGContext, plate: CGImage, progress: Double,opacity:CGFloat = 1) {
        let size = CGSize(width: width, height: height)
        background(c, image: plate, size: size)
        let sample = BeatsSportsClickArtwork.hinataSample(size: .init(width: 72, height: 48),
            progress: progress)!
        let profile = BeatsSportsClickArtwork.hinataProfile
        let after = max(0, min(1, (progress-profile.contact)/(1-profile.contact)))
        let pan: CGFloat = 2.5
        let cameraX: CGFloat = 14.3 + CGFloat(after*after*(3-2*after))*pan
        let cameraY: CGFloat = 8 - max(0, 33.84-sample.actorHip.y)*0.18
        c.saveGState(); defer { c.restoreGState() }
        let zoom = CGFloat(width)/42
        c.scaleBy(x: zoom, y: zoom); c.translateBy(x: -cameraX, y: -cameraY);c.setAlpha(opacity)
        // End-point artwork is intentionally blank in the app. The preview
        // holds the same first/last source pose just inside that finite range.
        BeatsSportsClickArtwork.draw(context: c, theme: .haikyuu, size: .init(width: 72, height: 48),
            progress: min(0.999999, max(0.000001, progress)), revision: 5)
    }
    static func saveImage(_ image: CGImage, url: URL) throws {
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        try expect(CGImageDestinationFinalize(destination), "Native preview PNG writes successfully")
    }
    static func movie(out: URL, plate: CGImage) throws -> [String: Any] {
        let url = out.appendingPathComponent("hinata-whip.mp4")
        try? FileManager.default.removeItem(at: url)
        let profile = BeatsSportsClickArtwork.hinataProfile
        let prelude = 0.40, tail = 0.35, loopDuration = prelude+profile.duration+tail
        let frames = Int(ceil(loopDuration*Double(fps)))*2
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000,
                AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: fps]])
        input.expectsMediaDataInRealTime = false
        let attributes: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true, kCVPixelBufferCGBitmapContextCompatibilityKey as String: true]
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        writer.add(input); try expect(writer.startWriting(), "Native video writer starts")
        writer.startSession(atSourceTime: .zero)
        let loopFrames = frames/2
        var posters = Set<String>()
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                if writer.status != .writing {throw NSError(domain:"HinataEncoder",code:1,userInfo:[NSLocalizedDescriptionKey:String(describing:writer.error)])}
                Thread.sleep(forTimeInterval: 0.001)
            }
            var storage: CVPixelBuffer?
            let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                attributes as CFDictionary, &storage)
            try expect(status == kCVReturnSuccess, "Native preview pixel buffer allocates")
            let buffer = storage!; CVPixelBufferLockBaseAddress(buffer, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue)!
            c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: 1, y: -1)
            let time = Double(frame%loopFrames)/Double(fps)
            let progress = min(1, max(0, (time-prelude)/profile.duration))
            func ease(_ x:Double)->Double {let q=min(1,max(0,x));return q*q*(3-2*q)}
            let initial = frame<loopFrames ? 1:ease(time/0.12)
            let ending = 1-ease((time-prelude-profile.duration-0.10)/max(0.01,tail-0.10))
            standalone(c,plate:plate,progress:progress,opacity:CGFloat(initial*ending))
            if frame<loopFrames {
                for (name, phase) in [("start", 0.0), ("contact", profile.contact), ("follow", min(0.95, profile.contact+0.16))]
                    where !posters.contains(name) && progress>=phase {
                    if let image = c.makeImage() {
                        try saveImage(image, url: out.appendingPathComponent("hinata-whip-\(name).png")); posters.insert(name)
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            try expect(adapter.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: Int32(fps))),
                "Actual native renderer frame appends to video")
        }
        input.markAsFinished(); let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        try expect(done.wait(timeout: .now()+30) == .success && writer.status == .completed,
            "Native H.264 export completes")
        let data = try Data(contentsOf: url)
        return ["style": "Whip spike", "title": "Whip spike", "file": url.lastPathComponent,
            "frames": frames, "fps": fps, "durationSeconds": Double(frames)/Double(fps),
            "bytes": data.count, "sha256": digest(data), "width": width, "height": height,"loops":2,"initialPoseHoldSeconds":prelude,"tailFadeSeconds":tail-0.10]
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/hinata-motion-1.35")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var report: [String: Any] = ["passed": false, "productionPreferencesChanged": false]
        do {
            guard let info = BeatsHinataSpriteArtwork.assetInfo else { throw NSError(domain: "HinataMissingAtlas", code: 1) }
            let originalData = try Data(contentsOf: info.url), atlasSHA = digest(originalData)
            try expect(info.width==1774 && info.height==887 && info.frameCount==8 && info.isVector,
                "The complete accepted eight-pose vector document loads with calibrated source metadata")
            try expect(info.url.pathExtension=="pdf" && info.estimatedDecodedBytes==0,
                "Runtime resource is vector-only PDF, without a fixed raster atlas allocation")
            let document = CGPDFDocument(info.url as CFURL)!
            for index in 1...8 {
                let page = document.page(at:index)!
                var resources:CGPDFDictionaryRef?;var xobjects:CGPDFDictionaryRef?;var fonts:CGPDFDictionaryRef?
                _ = CGPDFDictionaryGetDictionary(page.dictionary!,"Resources",&resources)
                if let resources {
                    _ = CGPDFDictionaryGetDictionary(resources,"XObject",&xobjects)
                    _ = CGPDFDictionaryGetDictionary(resources,"Font",&fonts)
                }
                try expect(xobjects == nil && fonts == nil,"Each pose page is native paths without embedded raster images or font substitutions")
            }
            report["asset"] = ["url": info.url.path, "width": info.width, "height": info.height,
                "frameCount": info.frameCount, "compressedBytes": originalData.count,
                "estimatedDecodedRGBABytes": info.estimatedDecodedBytes, "sha256": atlasSHA,
                "isVector":info.isVector,"vectorPageSize":[info.pageSize.width,info.pageSize.height],
                "vectorPathStorageBytes":info.pathStorageBytes,"sourceAtlasSize":[info.width,info.height]]
            report["bundleURL"] = Bundle.main.bundleURL.path
            report["bundleIsApplication"] = Bundle.main.bundleURL.pathExtension == "app"
            if ProcessInfo.processInfo.environment["MACBEATS_HINATA_ASSET_PROBE"] == "1" {
                let sample = BeatsSportsClickArtwork.hinataSample(size: .init(width: 86, height: 48), progress: 0.55)!
                let image = raster(size: .init(width: 86, height: 48), progress: 0.55)
                let core = alphaStats(image, region: sample.actorCoreBounds.insetBy(dx: 0.7, dy: 0.7), scale: 2)
                try expect(core.mean>0.85 && core.pixels>12, "Bundle-loaded atlas actually paints opaque jersey material")
                try image.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("bundle-contact-2x.png"))
                report["coreMeanAlpha"] = core.mean; report["passed"] = true; report["checks"] = checks
                try write(report, out.appendingPathComponent("verification.json")); return
            }
            var variants: [[String: Any]] = [], motionHashes = Set<String>()
            do {
                let dir = out.appendingPathComponent("whip"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let profile = BeatsSportsClickArtwork.hinataProfile
                let contact = BeatsSportsClickArtwork.hinataSample(size: .init(width: 86, height: 48), progress: profile.contact)!
                let error = hypot(contact.hand.x-contact.handSurfacePoint.x, contact.hand.y-contact.handSurfacePoint.y)
                try expect(error<0.00001 && contact.assetLoaded, "Actual source-art palm reaches the physically squashed ball surface")
                let contactBitmap=raster(size:.init(width:86,height:48),progress:profile.contact,scale:6)
                let material=ballColorCounts(contactBitmap,sample:contact,scale:6)
                try expect(material.blue>8 && material.yellow>8,"Whip paints visible blue and yellow material in its actual contact ball")
                let first = BeatsSportsClickArtwork.hinataSample(size: .init(width: 72, height: 48), progress: 0)!
                try expect(first.firstPose==0 && first.secondPose==0 && first.ballCenter.y<first.guideHand.y,
                    "Whip begins with the reference rear pose and ball above its raised guide hand")
                var timeline = "", outside = 0, blendMeans: [Double] = [], transitions = Set<Int>(),drawMilliseconds:[Double] = []
                for index in 0...240 {
                    let progress = Double(index)/240
                    let sample = BeatsSportsClickArtwork.hinataSample(size: .init(width: 86, height: 48), progress: progress)!
                    let drawStart=CFAbsoluteTimeGetCurrent()
                    let bitmap = raster(size: .init(width: 86, height: 48), progress: progress, margin: 5)
                    drawMilliseconds.append((CFAbsoluteTimeGetCurrent()-drawStart)*1000)
                    let p = bitmap.bitmapData!, alpha = bitmap.bitmapFormat.contains(.alphaFirst) ? 0 : 3
                    for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide where p[y*bitmap.bytesPerRow+x*4+alpha]>0 {
                        if x<10 || x>=182 || y<10 || y>=106 { outside += 1 }
                    }}
                    try expect([sample.hand.x, sample.hand.y, sample.ballCenter.x, sample.ballCenter.y,
                        sample.ballAxes.width, sample.ballAxes.height, sample.poseBlend].allSatisfy { $0.isFinite },
                        "Painter-used geometry remains finite over the entire animation")
                    if index%12==0 {
                        let native = raster(size: .init(width: 86, height: 48), progress: progress)
                        let data = native.representation(using: .png, properties: [:])!; timeline += digest(data)
                        try data.write(to: dir.appendingPathComponent(String(format: "native-%03d-2x.png", index)))
                    }
                    if sample.secondPose != sample.firstPose && sample.poseBlend>0.35 && sample.poseBlend<0.65
                        && transitions.insert(sample.firstPose).inserted {
                        let native = raster(size: .init(width: 86, height: 48), progress: progress, scale: 6)
                        let core = alphaStats(native, region: sample.actorCoreBounds.insetBy(dx: 0.7, dy: 0.7), scale: 6)
                        blendMeans.append(core.mean)
                        try expect(core.mean>0.90, "Registered jersey remains opaque during a mid-pose dissolve")
                        try native.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("blend-\(sample.firstPose)-6x.png"))
                    }
                }
                try expect(outside==0, "Unclipped source-art painter remains inside its86×48scene at241native samples")
                try expect(transitions.count>=5, "Multiple actual source-pose transitions are observed, not a static translated image")
                motionHashes.insert(digest(Data(timeline.utf8)))
                variants.append(["style":"Whip spike", "duration": profile.duration, "contact": profile.contact,
                    "surfaceErrorPoints": error, "nativeSamples": 241, "outsideSceneAlphaPixels": outside,
                    "observedPoseTransitions": transitions.count, "midBlendJerseyMeanAlpha": blendMeans,
                    "native2xSoftwareRenderMilliseconds":["median":drawMilliseconds.sorted()[drawMilliseconds.count/2],
                        "p95":drawMilliseconds.sorted()[Int(Double(drawMilliseconds.count-1)*0.95)],
                        "maximum":drawMilliseconds.max() ?? 0],"ballTreatment":BeatsHinataSpriteArtwork.ballTreatment.name,"nativeContactBallColorPixels":["blue":material.blue,"yellow":material.yellow]])
            }
            try expect(motionHashes.count==1, "The sole Whip native source-art timeline completes")
            report["variants"] = variants
            if ProcessInfo.processInfo.environment["MACBEATS_HINATA_SKIP_VIDEO"] != "1" {
                let plateURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MACBEATS_HINATA_COURT_PLATE"]
                    ?? "docs/assets/hinata-reference-1.35/CourtPlate.png")
                guard let source = CGImageSourceCreateWithURL(plateURL as CFURL, nil),
                      let plate = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw NSError(domain: "HinataMissingPreviewPlate", code: 1) }
                var movies: [[String: Any]] = []
                movies.append(try movie(out: out, plate: plate))
                report["movies"] = movies; report["standaloneCourtPlate"] = plateURL.path
            }
            try expect(digest(try Data(contentsOf: info.url))==atlasSHA, "Atlas resource remains unchanged throughout proof/export")
            report["checks"] = checks; report["passed"] = true
            report["scope"] = "Actual production cached CGPDFPage vector/CGContext renderer, not a recreated humanoid. One native pose/ball timeline and optional60fpsH.264standaloneexports. Warmcourtplate is previewonly, neverappbackground. No installedapp/compositorFPSclaim; generatedart is reference-led, notliteralpixelcopy."
            try write(report, out.appendingPathComponent("verification.json"))
            print("PASS Hinata source-art motion: \(checks) checks;Whip spike,8rearposes,241native samples; \(out.path)")
        } catch {
            report["checks"] = checks; report["error"] = String(describing: error)
            try? write(report, out.appendingPathComponent("verification.json")); throw error
        }
    }
}
