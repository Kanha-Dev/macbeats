import AppKit
import ImageIO

@main struct LightBackgroundTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: "build/light-background-1.9")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var gallery: [(String, CGImage)] = [], report: [String: Any] = [:]
        for style in LyricVisualStyle.allCases {
            let view = LyricRendererView(frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)); view.setDisplayScale(2)
            var state = LyricRenderState(words: [.init(text: "clarity")], activeIndex: 0, progress: 0.48, style: style,
                primary: NSColor(white: 0.065, alpha: 1), highlight: NSColor(srgbRed: 0.16, green: 0.19, blue: 0.23, alpha: 1),
                secondary: NSColor(white: 0.24, alpha: 1), animationIntensity: 0, playing: false)
            view.update(state)
            let prior = view.renderDisplaySnapshot(background: .white)!
            state.lightBackground = true; view.update(state)
            let image = view.renderDisplaySnapshot(background: .white)!
            let pixels = metrics(image, comparedTo: prior)
            guard image.width == 3200, image.height == 2000, pixels.dark > 300 else { throw failure("\(style.rawValue): no actual high-contrast timed foreground on white") }
            if style.usesNativeScene && ![.divideInk, .punkRocker].contains(style) {
                guard pixels.changed > 500 else { throw failure("\(style.rawValue): light paper did not alter actual timed ink pixels") }
                let native = view.subviews.compactMap { $0 as? ConstellationRendererView }.first!
                let text = textLayers(native.layer!).filter { $0.string != nil && !$0.isHidden }
                guard text.allSatisfy({ layer in
                    guard let color = layer.foregroundColor, let rgb = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return false }
                    return luminance(rgb.redComponent, rgb.greenComponent, rgb.blueComponent) < 0.1834
                }) else { throw failure("\(style.rawValue): timed glyph model retained bright ink on light paper") }
            }
            let slug = style.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
            try save(image, output.appendingPathComponent("\(slug)-timed-white-2x.png"))
            gallery.append((style.rawValue, image)); report[style.rawValue] = ["pixelsAtLeast4_5To1AgainstWhite": pixels.dark, "changedPixelsFromDarkCanvasPolicy": pixels.changed,
                "materialPolicy": [.divideInk, .punkRocker].contains(style) ? "Local dark brush / individually contrasting colored paper retained" : "Dark supplied canvas ink / muted dark context / dark accent"]
            view.setRenderingEnabled(false)
            print("PASS \(style.rawValue): actual3200×2000 timed white-canvas pixels; readable ink/local material policy")
            fflush(stdout)
        }
        try save(sheet(gallery), output.appendingPathComponent("all-visible-timed-white-canvas.png"))
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("contrast.json"))
        print("PASS all\(LyricVisualStyle.allCases.count) timed white-canvas styles; gallery and contrast counts saved")
    }
    @MainActor static func textLayers(_ layer: CALayer) -> [CATextLayer] {
        ((layer as? CATextLayer).map { [$0] } ?? []) + (layer.sublayers ?? []).flatMap(textLayers)
    }
    static func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return linear(r) * 0.2126 + linear(g) * 0.7152 + linear(b) * 0.0722
    }
    static func metrics(_ image: CGImage, comparedTo prior: CGImage) -> (dark: Int, changed: Int) {
        let data = image.dataProvider!.data! as Data, original = prior.dataProvider!.data! as Data
        var dark = 0, changed = 0
        data.withUnsafeBytes { a in original.withUnsafeBytes { b in
            let p = a.bindMemory(to: UInt8.self), q = b.bindMemory(to: UInt8.self)
            for y in stride(from: 0, to: image.height, by: 2) { for x in stride(from: 0, to: image.width, by: 2) {
                let i = y * image.bytesPerRow + x * 4
                if luminance(CGFloat(p[i]) / 255, CGFloat(p[i+1]) / 255, CGFloat(p[i+2]) / 255) < 0.1834 { dark += 1 }
                if (0..<3).contains(where: { abs(Int(p[i+$0]) - Int(q[i+$0])) > 12 }) { changed += 1 }
            } }
        } }
        return (dark, changed)
    }
    @MainActor static func sheet(_ entries: [(String, CGImage)]) -> CGImage {
        let tile = CGSize(width: 640, height: 400), rowHeight = 436, rows = (entries.count + 2) / 3
        let context = CGContext(data: nil, width: 1920, height: rowHeight * rows, bitsPerComponent: 8, bytesPerRow: 1920 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor(white: 0.92, alpha: 1).cgColor); context.fill(CGRect(x: 0, y: 0, width: 1920, height: rowHeight * rows))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, entry) in entries.enumerated() {
            let x = CGFloat(index % 3) * tile.width, y = CGFloat(rows - 1 - index / 3) * CGFloat(rowHeight)
            context.draw(entry.1, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
            (entry.0 as NSString).draw(at: CGPoint(x: x + 12, y: y + tile.height + 5), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.black])
        }
        NSGraphicsContext.restoreGraphicsState(); return context.makeImage()!
    }
    static func save(_ image: CGImage, _ url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw failure("PNG destination") }
        CGImageDestinationAddImage(target, image, nil); guard CGImageDestinationFinalize(target) else { throw failure("PNG write") }
    }
    static func failure(_ message: String) -> NSError { NSError(domain: "LightBackground", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
