import AppKit
import CoreText
import CryptoKit
import Metal

/// Real Metal uploads in never-presented views. All state and event gates belong
/// to this process; no playback, installed application or permissions are used.
@main @MainActor enum BitmapUploadProof {
    static var checks = 0
    static var scenarios = 0

    static func expect(_ value: Bool, _ message: String) throws {
        checks += 1
        if !value { throw NSError(domain: "BitmapUploadProof", code: checks,
                                 userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    static func bitmap(_ width: Int, _ height: Int, clip: CGRect?, seed: Int,
                       padded: Bool = true, text: Bool = false) -> CGContext {
        let row = padded ? ((width * 4 + 63) / 64 + 1) * 64 : width * 4
        let context = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Poison padding so a region-width stride or incorrect source offset
        // cannot accidentally compare equal to a tightly packed source.
        context.data!.initializeMemory(as: UInt8.self, repeating: 0xA5,
                                      count: context.bytesPerRow * height)
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.saveGState()
        if let clip { context.clip(to: clip) }
        let color = CGColor(red: CGFloat((seed * 37 % 200) + 30) / 255,
                            green: CGFloat((seed * 71 % 200) + 30) / 255,
                            blue: CGFloat((seed * 113 % 200) + 30) / 255, alpha: 0.83)
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(red: 0.95, green: 0.8, blue: 0.16, alpha: 0.61))
        context.setLineWidth(text ? 7.25 : 0.75)
        context.move(to: CGPoint(x: 0.25, y: CGFloat(height) * 0.19))
        context.addLine(to: CGPoint(x: CGFloat(width) - 0.375, y: CGFloat(height) * 0.81))
        context.strokePath()
        if text {
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: "夜の Tokyo — दिल", attributes: [
                    .font: CTFontCreateUIFontForLanguage(.system, 130, nil)!,
                    .foregroundColor: NSColor.white.cgColor]))
            context.textPosition = CGPoint(x: 1650.375, y: 1150.625)
            CTLineDraw(line, context)
        }
        context.restoreGState()
        return context
    }

    static func visibleBytes(_ context: CGContext) -> Data {
        var data = Data(capacity: context.width * context.height * 4)
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        for row in 0..<context.height {
            data.append(bytes.advanced(by: row * context.bytesPerRow), count: context.width * 4)
        }
        return data
    }

    static func compare(_ partial: RuntimeMetalView, _ full: RuntimeMetalView,
                        _ context: CGContext, bounds: CGRect?, _ label: String) throws {
        try expect(partial.setBitmap(context, contentBounds: bounds), "Partial upload accepted: " + label)
        try expect(full.setBitmap(context), "Full upload accepted: " + label)
        let expected = visibleBytes(context)
        try expect(partial.bitmapUploadTestBytes() == expected, "Every partial texture texel matches CPU RGBA: " + label)
        try expect(full.bitmapUploadTestBytes() == expected, "Every full texture texel matches CPU RGBA: " + label)
        try expect(partial.bitmapUploadTestBytes() == full.bitmapUploadTestBytes(), "Partial/full textures agree: " + label)
        scenarios += 1
    }

    static func rowOracle() throws {
        let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8,
            bytesPerRow: 32, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.clear(CGRect(x: 0, y: 0, width: 4, height: 4))
        c.setFillColor(CGColor(colorSpace: c.colorSpace!, components: [1, 0, 0, 1])!)
        c.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        c.setFillColor(CGColor(colorSpace: c.colorSpace!, components: [0, 0, 1, 1])!)
        c.fill(CGRect(x: 0, y: 3, width: 1, height: 1))
        let bytes = [UInt8](visibleBytes(c))
        try expect(Array(bytes[0..<4]) == [0, 0, 255, 255], "Raw bitmap row zero is the top CG row")
        try expect(Array(bytes[48..<52]) == [255, 0, 0, 255], "Bottom CG row maps to the last raw row")
    }

    static func busyPool(_ device: MTLDevice) throws {
        let view = RuntimeMetalView(frame: CGRect(x: 0, y: 0, width: 32, height: 24), device: device)
        guard let gate = device.makeSharedEvent() else { throw NSError(domain: "MissingMetalSharedEvent", code: 1) }
        defer { gate.signaledValue = 1 }
        for index in 0..<3 {
            let rect = CGRect(x: 3 + index * 8, y: 2 + index * 5, width: 4, height: 3)
            let c = bitmap(32, 24, clip: rect, seed: 100 + index)
            try expect(view.setBitmap(c, contentBounds: rect), "Initialize a separately owned pool texture")
            try expect(view.bitmapUploadTestHold(gate, value: 1), "Register a real gated GPU reader")
        }
        try expect(view.uploadTexturePoolSize == 3 && view.bitmapUploadTestReaderCount() == 3,
                   "Three real readers exhaust the bounded pool")
        let oldBounds = view.bitmapUploadTestBounds()
        let oldPixels = view.uploadedPixels
        let oldSkipped = view.skippedBusyUploads
        let latest = CGRect(x: 25, y: 1, width: 4, height: 2)
        let latestBitmap = bitmap(32, 24, clip: latest, seed: 120)
        try expect(view.setBitmap(latestBitmap, contentBounds: latest), "Busy upload retains the previous frame")
        try expect(view.skippedBusyUploads == oldSkipped + 1 && view.uploadTexturePoolSize == 3,
                   "Busy upload skips without a fourth allocation")
        try expect(view.bitmapUploadTestBounds() == oldBounds && view.uploadedPixels == oldPixels,
                   "Busy skip does not advance successful per-texture bounds or pixel count")
        gate.signaledValue = 1
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        while view.bitmapUploadTestReaderCount() > 0 && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        try expect(view.bitmapUploadTestReaderCount() == 0, "GPU completion bookkeeping drains")
        try expect(view.setBitmap(latestBitmap, contentBounds: latest), "Latest frame uploads when a slot becomes free")
        try expect(view.bitmapUploadTestBytes() == visibleBytes(latestBitmap),
                   "Reused pool texture clears its own older region after skipped intermediate frames")
        view.retireSourceResourcesWhenIdle()
        try expect(view.bitmapUploadTestBounds().isEmpty && view.uploadTexturePoolSize == 0,
                   "Retirement releases texture bounds with the texture pool")

        // Resize while the completion task is delayed. The captured texture
        // must remain alive until its ObjectIdentifier bookkeeping is removed.
        let resized = RuntimeMetalView(frame: CGRect(x: 0, y: 0, width: 16, height: 12), device: device)
        guard let resizeGate = device.makeSharedEvent() else { throw NSError(domain: "MissingMetalSharedEvent", code: 2) }
        defer { resizeGate.signaledValue = 1 }
        let first = bitmap(16, 12, clip: CGRect(x: 2, y: 2, width: 3, height: 3), seed: 130)
        try expect(resized.setBitmap(first, contentBounds: CGRect(x: 2, y: 2, width: 3, height: 3)), "Initial resize texture")
        let weakTexture = resized.bitmapUploadTestWeakTexture()
        try expect(resized.bitmapUploadTestHold(resizeGate, value: 1), "Gated resize reader")
        let next = bitmap(20, 10, clip: CGRect(x: 12, y: 1, width: 3, height: 3), seed: 131)
        try expect(resized.setBitmap(next, contentBounds: CGRect(x: 12, y: 1, width: 3, height: 3)), "Resize initializes a new texture")
        try expect(resized.lastUploadPixels == 200 && resized.bitmapUploadTestBytes() == visibleBytes(next),
                   "Resized texture receives full initialization and correct padded rows")
        try expect(weakTexture.texture != nil, "Old texture survives resize while a GPU reader owns its identifier")
        resizeGate.signaledValue = 1
        let resizeDeadline = ProcessInfo.processInfo.systemUptime + 5
        while resized.bitmapUploadTestReaderCount() > 0 && ProcessInfo.processInfo.systemUptime < resizeDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        }
        try expect(resized.bitmapUploadTestReaderCount() == 0, "Resized old-reader bookkeeping drains safely")
        resized.retireSourceResourcesWhenIdle()
        try expect(resized.bitmapUploadTestBounds().isEmpty, "Resized metadata retires completely")
    }

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.last!)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try rowOracle()
        let partial = RuntimeMetalView(frame: CGRect(x: 0, y: 0, width: 8, height: 6))
        let full = RuntimeMetalView(frame: CGRect(x: 0, y: 0, width: 8, height: 6))
        var gpu = false
        var retinaHash = "not available"
        if let device = partial.device, partial.hasMetalRenderer, full.hasMetalRenderer {
            gpu = true
            for y in 0..<6 { for x in 0..<8 {
                let rect = CGRect(x: x, y: y, width: 1, height: 1)
                try compare(partial, full, bitmap(8, 6, clip: rect, seed: y * 8 + x + 1), bounds: rect,
                            "every single-pixel position \(x),\(y)")
            }}
            for (index, rect) in [CGRect(x: 1.125, y: 0.375, width: 3.5, height: 2.25),
                CGRect(x: -1.5, y: 2.25, width: 4.75, height: 4), CGRect(x: 6.125, y: 4.75, width: 4, height: 3),
                CGRect(x: 20, y: 20, width: 2, height: 2), CGRect(x: 20, y: 20, width: 2, height: 2),
                CGRect.zero].enumerated() {
                try compare(partial, full, bitmap(8, 6, clip: rect, seed: 60 + index), bounds: rect,
                            "fractional/edge/empty \(index)")
            }
            let unknown = bitmap(8, 6, clip: nil, seed: 70)
            try compare(partial, full, unknown, bounds: nil, "unknown bounds remain full")
            try expect(partial.lastUploadPixels == 48, "Nil metadata forces a full upload")
            try compare(partial, full, bitmap(8, 6, clip: nil, seed: 71),
                        bounds: CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1), "invalid metadata is conservative")
            try expect(partial.lastUploadPixels == 48, "Invalid bounds force a full upload")
            let gray = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 16,
                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            let boundsBeforeInvalidFormat = partial.bitmapUploadTestBounds()
            try expect(!partial.setBitmap(gray, contentBounds: .zero), "Unsupported pixel format rejects safely")
            try expect(partial.bitmapUploadTestBounds() == boundsBeforeInvalidFormat, "Rejected bitmap keeps successful metadata")

            // A generic CGImage can contain pixels anywhere; its upload must
            // invalidate the bounded-region optimization on that pooled slot.
            let generic = bitmap(1648, 8, clip: nil, seed: 80)
            partial.setImage(generic.makeImage()!)
            try expect(partial.lastUploadPixels == 1648 * 8, "Generic direct CGImage upload is full")
            let bounded = CGRect(x: 1450.25, y: 2, width: 25.5, height: 3)
            try compare(partial, full, bitmap(1648, 8, clip: bounded, seed: 81), bounds: bounded,
                        "bounded bitmap after unknown CGImage")
            try expect(partial.lastUploadPixels == 1648 * 8, "Previous full image is completely cleared")
            try compare(partial, full, bitmap(1648, 8, clip: bounded, seed: 82), bounds: bounded, "stable bounded upload")
            try expect(partial.lastUploadPixels < 1648 * 8, "Stable bounded upload transfers fewer pixels")
            try busyPool(device)

            // Native Retina drawable and original1.35xFisheye source density.
            let size = CGSize(width: 1728, height: 1117)
            let a = RuntimeMetalView(frame: CGRect(origin: .zero, size: size), device: device)
            let b = RuntimeMetalView(frame: CGRect(origin: .zero, size: size), device: device)
            a.setDisplayScale(2); b.setDisplayScale(2)
            let source = LyricRenderQuality.pixelSize(bounds: size, scale: 2 * 1.35)
            for (index, rect) in [CGRect(x: 300.25, y: 450.75, width: 3200.5, height: 1800.25),
                                  CGRect(x: 1500.125, y: 700.375, width: 1800.75, height: 1200.25)].enumerated() {
                let c = bitmap(Int(source.width), Int(source.height), clip: rect, seed: 150 + index, text: true)
                try compare(a, b, c, bounds: rect, "Retina source \(index)")
            }
            for view in [a, b] {
                view.setLens(style: .fisheyeVisual, progress: 0.37, opacity: 0.82,
                    transition: 0.67, centerY: 0.445, motion: 1, continuousTextMotion: true)
            }
            let imageA = a.renderSnapshot(width: 3456, height: 2234, background: .clear)!
            let imageB = b.renderSnapshot(width: 3456, height: 2234, background: .clear)!
            let bytesA = imageA.dataProvider!.data! as Data, bytesB = imageB.dataProvider!.data! as Data
            try expect(bytesA == bytesB, "Actual Retina GPU Fisheye output is byte-identical to full uploads")
            try expect(imageA.width == 3456 && imageA.height == 2234 && source.width > 3456,
                       "Native drawable and oversampled source resolution are preserved")
            retinaHash = SHA256.hash(data: bytesA).map { String(format: "%02x", $0) }.joined()
        } else {
            let c = bitmap(8, 6, clip: nil, seed: 1)
            try expect(!partial.setBitmap(c, contentBounds: .zero), "Unavailable Metal rejects direct uploads")
            partial.setImage(c.makeImage()!)
            try expect(partial.subviews.contains { ($0 as? NSImageView)?.image != nil },
                       "Unavailable Metal retains a real image fallback")
        }
        try expect(!NSApp.windows.contains { $0.isVisible }, "No test window was presented")
        let report: [String: Any] = ["passed": true, "checks": checks, "scenarios": scenarios,
            "actualMetalCoverage": gpu, "retinaGPUOutputSHA256": retinaHash,
            "windowsPresented": false, "productionPreferencesChanged": false,
            "scope": "Actual partial/full pooled textures, all tiny pixel positions, fractional/edge/empty/nil bounds, padded rows, rejected format, generic image, gated GPU readers, resize/retirement and one Retina oversampled Fisheye GPU comparison. No compositor FPS or physical monitor claim."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: output.appendingPathComponent("verification.json"))
        print("PASS bitmap uploads: \(checks) checks, \(scenarios) full-texel comparisons; Metal coverage \(gpu)")
    }
}
