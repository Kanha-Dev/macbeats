import AppKit
import ImageIO
import UniformTypeIdentifiers

// Original resolution-independent mark; the exported project includes the PNG
// and never needs to execute this optional generator during an iOS build.
let size = 1024
let directory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Configuration/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
    bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let graphics = NSGraphicsContext(cgContext: context, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.imageInterpolation = .high
NSColor(calibratedRed: 0.025, green: 0.035, blue: 0.06, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()
let panel = NSBezierPath(roundedRect: NSRect(x: 82, y: 82, width: 860, height: 860), xRadius: 240, yRadius: 240)
NSGradient(colors: [NSColor(calibratedRed: 0.07, green: 0.17, blue: 0.22, alpha: 1),
    NSColor(calibratedRed: 0.03, green: 0.06, blue: 0.10, alpha: 1)])!.draw(in: panel, angle: -40)
NSColor(calibratedRed: 0.2, green: 0.82, blue: 0.83, alpha: 0.28).setStroke()
panel.lineWidth = 3
panel.stroke()
let bars: [(CGFloat, CGFloat)] = [(230, 140), (324, 270), (418, 438), (512, 570), (606, 360), (700, 218)]
for (index, bar) in bars.enumerated() {
    let x = bar.0
    let height = bar.1
    let rect = NSRect(x: x, y: 512 - height / 2, width: 56, height: height)
    let path = NSBezierPath(roundedRect: rect, xRadius: 28, yRadius: 28)
    let start = NSColor(calibratedRed: 0.2 + CGFloat(index) * 0.035, green: 0.94, blue: 0.83, alpha: 1)
    NSGradient(starting: start, ending: NSColor(calibratedRed: 0.13, green: 0.60, blue: 0.85, alpha: 1))!.draw(in: path, angle: 90)
}
NSColor(calibratedRed: 1, green: 0.7, blue: 0.32, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: 725, y: 739, width: 52, height: 52)).fill()
NSGraphicsContext.restoreGraphicsState()
let image = context.makeImage()!
let output = CGImageDestinationCreateWithURL(directory.appendingPathComponent("AppIcon-1024.png") as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, image, nil)
precondition(CGImageDestinationFinalize(output), "PNG export failed")
print("Original opaque 1024px app icon generated.")
