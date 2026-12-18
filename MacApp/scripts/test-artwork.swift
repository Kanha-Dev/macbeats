import AppKit

@main
struct ArtworkPaletteTests {
    @MainActor
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }
        func solid(_ color: NSColor) -> NSImage {
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            let c = color.usingColorSpace(.sRGB)!
            let pixel = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { UInt8(($0 * 255).rounded()) }
            let bytes = bitmap.bitmapData!
            for y in 0..<40 { for x in 0..<40 {
                let offset = y * bitmap.bytesPerRow + x * 4
                for channel in 0..<4 { bytes[offset + channel] = pixel[channel] }
            } }
            let image = NSImage(size: NSSize(width: 40, height: 40)); image.addRepresentation(bitmap)
            return image
        }
        func rgb(_ color: NSColor) -> NSColor { color.usingColorSpace(.sRGB)! }
        func saturation(_ color: NSColor) -> CGFloat {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            rgb(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return s
        }
        func contrastAgainstBlack(_ color: NSColor) -> Double {
            let c = rgb(color)
            func linear(_ v: CGFloat) -> Double { let d = Double(v); return d <= 0.04045 ? d / 12.92 : pow((d + 0.055) / 1.055, 2.4) }
            let luminance = 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
            return (luminance + 0.05) / 0.05
        }
        let inputs: [(String, NSColor)] = [("red", .red), ("blue", .blue),
            ("gray", NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)), ("white", .white), ("black", .black)]
        for (name, color) in inputs {
            let image = solid(color)
            guard let colors = ArtworkPalette.extract(image) else { failures.append("\(name): extraction failed"); continue }
            let primary = rgb(colors.0), accent = rgb(colors.1), secondary = rgb(colors.2)
            check([primary, accent, secondary].allSatisfy { $0.alphaComponent == 1 }, "\(name): palette must stay opaque")
            check(contrastAgainstBlack(primary) >= 4.5, "\(name): primary text contrast on black below 4.5")
            check(contrastAgainstBlack(accent) >= 3, "\(name): enlarged active text contrast on black below 3")
            if name == "red" { check(accent.redComponent > accent.blueComponent + 0.25, "red: dominant hue changed") }
            if name == "blue" { check(accent.blueComponent > accent.redComponent + 0.25, "blue: dominant hue changed") }
            if ["gray", "white", "black"].contains(name) {
                check([primary, accent, secondary].allSatisfy { saturation($0) <= 0.12 }, "\(name): neutral cover invented a saturated hue")
            }
            if let cached = ArtworkPalette.extract(image) {
                check(colors.0 === cached.0 && colors.1 === cached.1 && colors.2 === cached.2, "\(name): cached colors were not reused")
            } else { failures.append("\(name): cached extraction failed") }
            print(String(format: "%@: primary contrast %.2f; active contrast %.2f; active saturation %.3f", name, contrastAgainstBlack(primary), contrastAgainstBlack(accent), saturation(accent)))
        }
        if failures.isEmpty { print("PASS: solid artwork hue, readable text, neutral colors, and cache reuse") }
        else { failures.forEach { print("FAIL: " + $0) }; exit(1) }
    }
}
