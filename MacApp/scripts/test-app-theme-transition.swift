import AppKit
import QuartzCore

@MainActor private final class ThemeTransitionTestDrawing: NSView {
    override func draw(_ dirtyRect: NSRect) { NSColor(srgbRed: 0.8, green: 0.2, blue: 0.1, alpha: 1).setFill(); bounds.fill() }
}

@main enum AppThemeTransitionTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let suite = "MacBeatsThemeTransition.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let timeline = BeatsAppThemeFadeTimeline(began: 10)
        precondition(timeline.opacity(at: 9) == 1 && timeline.opacity(at: 10) == 1 && timeline.opacity(at: 11) == 0)
        var last: Float = 1
        for index in 0...1000 {
            let alpha = timeline.opacity(at: 10 + Double(index) / 1000 * BeatsAppThemeFadeTimeline.duration)
            precondition(alpha >= 0 && alpha <= last + 0.00001); last = alpha
        }
        precondition(timeline.opacity(at: 10.001) > 0.999 && timeline.opacity(at: 10.379) < 0.001,
            "Both ends ease continuously instead of cutting or stepping")
        let red = image(1, 0, 0), blue = image(0, 0, 1), green = image(0, 1, 0)
        let blend = BeatsAppThemeSnapshot.composite(current: blue, outgoing: red, opacity: 0.25)!
        near(pixel(blend), [0.25, 0, 0.75, 1], tolerance: 0.015)
        let untouched = BeatsAppThemeSnapshot.composite(current: blue, outgoing: red, opacity: 1)!
        near(pixel(untouched), pixel(red), tolerance: 0.001)
        let cut = BeatsAppThemeSnapshot.leavingLiveRegions(red, regions: [.init(x: 0, y: 0, width: 4, height: 4)],
            bounds: .init(x: 0, y: 0, width: 8, height: 8), flipped: true)!
        let bitmap = NSBitmapImageRep(cgImage: cut)
        precondition(bitmap.colorAt(x: 1, y: 1)!.alphaComponent == 0 && bitmap.colorAt(x: 1, y: 6)!.alphaComponent > 0.99
            && bitmap.colorAt(x: 6, y: 1)!.alphaComponent > 0.99,
            "A live renderer is transparent in the chrome snapshot, not replaced by a black Metal tile")
        let drawing = ThemeTransitionTestDrawing(frame: .init(x: 0, y: 0, width: 200, height: 100))
        let retina = BeatsAppThemeSnapshot.capture(drawing, scale: 2)!
        precondition(retina.width == 400 && retina.height == 200, "Retained text/artwork must keep the window's native Retina resolution")

        var visible = true, reduced = false
        var capturedThemes: [MacBeatsAppTheme] = []
        let environment = BeatsAppThemeTransitionEnvironment(reduceMotion: { reduced }, isVisible: { _ in visible }, capture: { _, _ in
            capturedThemes.append(settings.appTheme)
            switch settings.appTheme { case .spiderman: return red; case .blueLock: return blue; default: return green }
        })
        let content = NSView(frame: .init(x: 0, y: 0, width: 200, height: 100))
        let button = NSButton(title: "Still interactive", target: nil, action: nil)
        button.frame = .init(x: 20, y: 20, width: 140, height: 32); content.addSubview(button)
        let surface = BeatsAppThemeTransitionView(contentView: content, settings: settings, environment: environment)
        let parent = NSView(frame: content.frame); parent.addSubview(surface)
        surface.setFrameSize(content.frame.size); surface.layoutSubtreeIfNeeded()
        precondition(!surface.isTransitioning && surface.pendingWorkCount == 0 && surface.retainedBytes == 0)
        settings.appTheme = .spiderman
        precondition(capturedThemes == [.original], "Snapshot must be captured synchronously before the theme mutates")
        precondition(surface.isTransitioning && surface.pendingWorkCount == 1 && surface.visibleOpacity == 1)
        settings.appTheme = .spiderman
        precondition(surface.captureCount == 1, "Selecting the current theme must not allocate or animate")
        let point = button.convert(.init(x: button.bounds.midX, y: button.bounds.midY), to: parent)
        precondition(surface.hitTest(point) === button, "The retained CALayer must never intercept the actual controls")
        settle(0.12)
        precondition(surface.pendingWorkCount == 1 && surface.visibleOpacity > 0 && surface.visibleOpacity < 1)
        let prior = surface.snapshotImage!, alpha = surface.visibleOpacity
        let expected = BeatsAppThemeSnapshot.composite(current: red, outgoing: prior, opacity: alpha)!
        settings.appTheme = .blueLock
        precondition(surface.rebaseCount == 1 && capturedThemes == [.original, .spiderman])
        near(pixel(surface.snapshotImage!), pixel(expected), tolerance: 0.03)
        let pending = pixel(surface.snapshotImage!)
        settings.appTheme = .naruto
        precondition(surface.rebaseCount == 2 && surface.pendingWorkCount == 1)
        near(pixel(surface.snapshotImage!), pending, tolerance: 0.001)
        settle(BeatsAppThemeFadeTimeline.duration + 0.15)
        precondition(!surface.isTransitioning && surface.pendingWorkCount == 0 && surface.retainedBytes == 0 && surface.completedCount == 1,
            "Finite completion must release every retained bitmap and callback")
        let idleCaptures = surface.captureCount; settle(0.08); precondition(surface.captureCount == idleCaptures)
        reduced = true; settings.appTheme = .superman
        precondition(!surface.isTransitioning && surface.captureCount == idleCaptures && surface.pendingWorkCount == 0,
            "Reduce Motion must skip capture/animation work")
        reduced = false; settings.appTheme = .visual
        precondition(surface.isTransitioning)
        visible = false; settings.appTheme = .fullmetalAlchemist
        precondition(!surface.isTransitioning && surface.pendingWorkCount == 0 && surface.retainedBytes == 0)
        visible = true; settings.appTheme = .blueLock
        precondition(surface.isTransitioning)
        surface.setFrameSize(.init(width: 300, height: 150)); surface.layoutSubtreeIfNeeded()
        precondition(!surface.isTransitioning && surface.pendingWorkCount == 0 && surface.retainedBytes == 0,
            "Window resizing must not retain a stretched low-resolution outgoing shell")
        let count = surface.captureCount
        let otherSuite = suite + ".other", otherDefaults = UserDefaults(suiteName: otherSuite)!
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        let other = AppSettings(defaults: otherDefaults); other.appTheme = .spiderman
        precondition(surface.captureCount == count, "Other settings instances must not trigger this window")
        settings.appTheme = .original; settle(0.01)
        let beforeAppearance = surface.captureCount
        settings.originalAppearance = .dark
        precondition(surface.captureCount == beforeAppearance + 1, "Original Light/Dark changes use the same pre-mutation transition")
        settings.originalAppearance = .dark
        precondition(surface.captureCount == beforeAppearance + 1)
        surface.cancelTransition()
        precondition(surface.pendingWorkCount == 0 && surface.retainedBytes == 0)
        precondition(NSApp.windows.allSatisfy { !$0.isVisible }, "This fixture must not show or activate a window")
        print("PASS app-theme transitions: Retina snapshots, monotonic eased timing, partial/pending rapid-change rebasing, live-render holes, pre-mutation notification, no-op/input preservation, finite release, Reduce Motion/hidden/resize cancellation, settings scope and Original appearance; no visible windows or production preferences")
    }
    @MainActor static func settle(_ duration: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(duration)) }
    static func image(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColorSpace(CGColorSpace(name: CGColorSpace.sRGB)!)
        context.setFillColor([red, green, blue, 1]); context.fill(.init(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()!
    }
    @MainActor static func pixel(_ image: CGImage) -> [Double] {
        var bytes = [UInt8](repeating: 0, count: 4)
        bytes.withUnsafeMutableBytes { storage in
            let context = CGContext(data: storage.baseAddress!, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            context.draw(image, in: .init(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes.map { Double($0) / 255 }
    }
    static func near(_ actual: [Double], _ expected: [Double], tolerance: Double) {
        precondition(zip(actual, expected).allSatisfy { abs($0 - $1) <= tolerance }, "Pixel mismatch: \(actual) versus \(expected)")
    }
}
