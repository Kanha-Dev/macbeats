import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = root.appendingPathComponent("Verci.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(pixels) / 100, y: CGFloat(pixels) / 100)
        NSColor(srgbRed: 0.035, green: 0.045, blue: 0.08, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 96, height: 96), xRadius: 21, yRadius: 21).fill()
        let gradient = NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.32, blue: 0.56, alpha: 1), NSColor(srgbRed: 0.68, green: 0.53, blue: 1, alpha: 1), NSColor(srgbRed: 0.25, green: 0.83, blue: 0.95, alpha: 1)])!
        for (i, height) in [18.0, 34.0, 53.0, 64.0, 43.0, 24.0].enumerated() {
            let path = NSBezierPath(roundedRect: NSRect(x: 17 + Double(i) * 11, y: 50 - height / 2, width: 7, height: height), xRadius: 3.5, yRadius: 3.5)
            gradient.draw(in: path, angle: 65)
        }
        NSColor.white.withAlphaComponent(0.12).setStroke()
        let edge = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 2.5, width: 95, height: 95), xRadius: 20.5, yRadius: 20.5)
        edge.lineWidth = 0.75; edge.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(filename))
    }
}
