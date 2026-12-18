import AppKit

/// A small local color histogram avoids muddy averages on multicolored artwork.
@MainActor enum ArtworkPalette {
    final class Entry { let colors: (NSColor, NSColor, NSColor); init(_ colors: (NSColor, NSColor, NSColor)) { self.colors = colors } }
    private static let cache: NSCache<NSImage, Entry> = { let cache = NSCache<NSImage, Entry>(); cache.countLimit = 12; return cache }()
    static func extract(_ image: NSImage) -> (NSColor, NSColor, NSColor)? {
        if let entry = cache.object(forKey: image) { return entry.colors }
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 40, height: 40)); NSGraphicsContext.restoreGraphicsState()
        struct Bucket { var r = 0.0; var g = 0.0; var b = 0.0; var weight = 0.0 }
        var bins: [Int: Bucket] = [:]
        for y in 0..<40 { for x in 0..<40 {
            guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
            let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
            let hi = max(r, g, b), lo = min(r, g, b)
            guard hi > 0.09 && lo < 0.94 else { continue }
            let saturation = hi > 0 ? (hi - lo) / hi : 0
            let weight = 0.12 + pow(saturation, 1.4) * (0.4 + hi * 0.6)
            let key = (min(7, Int(r * 8)) << 6) | (min(7, Int(g * 8)) << 3) | min(7, Int(b * 8))
            var bin = bins[key] ?? Bucket(); bin.r += r * weight; bin.g += g * weight; bin.b += b * weight; bin.weight += weight; bins[key] = bin
        } }
        let dominant = bins.values.max { $0.weight < $1.weight }
        let base = dominant.map { NSColor(srgbRed: $0.r / $0.weight, green: $0.g / $0.weight, blue: $0.b / $0.weight, alpha: 1) } ?? NSColor(srgbRed: 0.7, green: 0.7, blue: 0.7, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Preserve neutral covers as neutral instead of inventing a saturated hue.
        var vivid = saturation < 0.12 ? saturation : min(0.9, max(0.5, saturation))
        func luminance(_ color: NSColor) -> Double {
            let c = color.usingColorSpace(.sRGB)!
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return linear(c.redComponent) * 0.2126 + linear(c.greenComponent) * 0.7152 + linear(c.blueComponent) * 0.0722
        }
        // Blue hues need more white mixed in to remain readable on a dark scene.
        for _ in 0..<20 {
            if luminance(NSColor(hue: hue, saturation: vivid, brightness: 1, alpha: 1)) >= 0.22 { break }
            vivid *= 0.9
        }
        let colors = (
            NSColor(hue: hue, saturation: min(0.55, saturation * 0.75), brightness: 0.96, alpha: 1),
            NSColor(hue: hue, saturation: vivid, brightness: 1, alpha: 1),
            NSColor(hue: hue, saturation: min(0.62, saturation), brightness: 0.68, alpha: 1)
        )
        cache.setObject(Entry(colors), forKey: image)
        return colors
    }
}
