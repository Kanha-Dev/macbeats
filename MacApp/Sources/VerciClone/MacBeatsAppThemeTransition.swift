import AppKit
import MetalKit
import QuartzCore

/// Matches the Core Animation curve when a presentation layer is unavailable
/// (for example, before its first compositor frame). No sampling clock is used.
struct BeatsAppThemeFadeTimeline {
    static let duration: TimeInterval = 0.38
    let began: TimeInterval
    var duration: TimeInterval = Self.duration
    func opacity(at time: TimeInterval) -> Float {
        guard time.isFinite, began.isFinite, duration.isFinite, duration > 0 else { return 0 }
        let progress = min(1, max(0, (time - began) / duration))
        if progress == 0 { return 1 }; if progress == 1 { return 0 }
        // Cubic Bezier (0.4, 0, 0.2, 1): solve x before evaluating y.
        func cubic(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        var lower = 0.0, upper = 1.0
        for _ in 0..<18 {
            let mid = (lower + upper) / 2
            if cubic(mid, 0.4, 0.2) < progress { lower = mid } else { upper = mid }
        }
        return Float(1 - cubic((lower + upper) / 2, 0, 1))
    }
}

@MainActor enum BeatsAppThemeSnapshot {
    // A normal 1120 × 790 Retina shell uses about 14 MB transiently. Extremely
    // large windows stay bounded rather than allocating an unlimited bitmap.
    static let maximumPixels = 16_777_216
    static func capture(_ view: NSView, scale: CGFloat) -> CGImage? {
        let size = view.bounds.size
        guard size.width.isFinite, size.height.isFinite, (size.width * size.height).isFinite, size.width > 1, size.height > 1 else { return nil }
        let nativeScale = scale.isFinite ? max(1, min(3, scale)) : 1
        let boundedScale = min(nativeScale, sqrt(CGFloat(maximumPixels) / (size.width * size.height)))
        let width = max(1, Int(floor(size.width * boundedScale)))
        let height = max(1, Int(floor(size.height * boundedScale)))
        guard width <= maximumPixels / height,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        bitmap.bitmapData?.initialize(repeating: 0, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap.cgImage
    }
    /// Rebase from what the user currently sees, including a partly faded old
    /// shell. Only our own window is captured; no screen-recording API is used.
    static func composite(current: CGImage, outgoing: CGImage, opacity: Float) -> CGImage? {
        let alpha = opacity.isFinite ? min(1, max(0, opacity)) : 0
        if alpha <= 0 { return current }; if alpha >= 1, current.width == outgoing.width, current.height == outgoing.height { return outgoing }
        guard current.width > 0, current.height > 0, current.width <= maximumPixels / current.height,
              let context = CGContext(data: nil, width: current.width, height: current.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: current.width, height: current.height)
        context.draw(current, in: bounds)
        context.setAlpha(CGFloat(alpha)); context.draw(outgoing, in: bounds)
        return context.makeImage()
    }
    static func liveRegions(in root: NSView) -> [NSRect] {
        func visit(_ view: NSView) -> [NSRect] {
            guard !view.isHiddenOrHasHiddenAncestor else { return [] }
            if view !== root && (view is BeatsVisiblePreview || view is MTKView) {
                let rect = view.convert(view.visibleRect, to: root).intersection(root.bounds)
                return rect.isNull || rect.width <= 1 || rect.height <= 1 ? [] : [rect]
            }
            return view.subviews.flatMap(visit)
        }
        return visit(root)
    }
    static func leavingLiveRegions(_ image: CGImage, regions: [NSRect], bounds: NSRect, flipped: Bool) -> CGImage? {
        guard !regions.isEmpty else { return image }
        guard bounds.width > 0, bounds.height > 0,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let xScale = CGFloat(image.width) / bounds.width, yScale = CGFloat(image.height) / bounds.height
        for rect in regions {
            let clipped = rect.intersection(bounds)
            guard !clipped.isNull else { continue }
            let y = flipped ? bounds.maxY - clipped.maxY : clipped.minY - bounds.minY
            context.clear(CGRect(x: (clipped.minX - bounds.minX) * xScale, y: y * yScale,
                                 width: clipped.width * xScale, height: clipped.height * yScale).integral)
        }
        return context.makeImage()
    }
}

@MainActor struct BeatsAppThemeTransitionEnvironment {
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var isVisible: (NSView) -> Bool = { view in
        guard let window = view.window, window.isVisible, !window.isMiniaturized,
              !view.isHiddenOrHasHiddenAncestor, view.visibleRect.width > 1, view.visibleRect.height > 1 else { return false }
        return window.occlusionState.contains(.visible) || (window.isKeyWindow && NSApp.isActive)
    }
    var capture: (NSView, CGFloat) -> CGImage? = { BeatsAppThemeSnapshot.capture($0, scale: $1) }
}

/// One native overlay bridges the entire SwiftUI shell between app themes:
/// artwork, color, typography and layout fade together, while input continues
/// directly into the existing hosting view underneath the CALayer.
@MainActor final class BeatsAppThemeTransitionView: NSView, @preconcurrency CAAnimationDelegate {
    let contentView: NSView
    private let environment: BeatsAppThemeTransitionEnvironment
    private let snapshotLayer = CALayer()
    private var retainedSnapshot: CGImage?
    private var timeline: BeatsAppThemeFadeTimeline?
    private var generation = UUID()
    private var pendingCommit: DispatchWorkItem?
    private var pendingCleanup: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObserver: NSObjectProtocol?
    private var lastSize = NSSize.zero
    private var lastScale: CGFloat = 0
    private(set) var captureCount = 0
    private(set) var rebaseCount = 0
    private(set) var completedCount = 0
    private(set) var skippedCount = 0
    var isTransitioning: Bool { retainedSnapshot != nil }
    var retainedBytes: Int { retainedSnapshot.map { $0.bytesPerRow * $0.height } ?? 0 }
    var pendingWorkCount: Int { (pendingCommit == nil ? 0 : 1) + (pendingCleanup == nil ? 0 : 1) }
    var snapshotImage: CGImage? { retainedSnapshot }
    var visibleOpacity: Float {
        guard retainedSnapshot != nil else { return 0 }
        guard let timeline else { return 1 }
        return snapshotLayer.presentation()?.opacity ?? timeline.opacity(at: CACurrentMediaTime())
    }

    init(contentView: NSView, settings: AppSettings, environment: BeatsAppThemeTransitionEnvironment? = nil) {
        self.contentView = contentView; self.environment = environment ?? .init()
        super.init(frame: contentView.frame)
        wantsLayer = true; layer?.masksToBounds = true
        addSubview(contentView)
        snapshotLayer.isHidden = true; snapshotLayer.contentsGravity = .resize
        snapshotLayer.zPosition = 10_000
        layer?.addSublayer(snapshotLayer)
        setAccessibilityElement(false)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AppSettings.appThemeWillChangeNotification, object: settings, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.prepareThemeChange() }
        })
        for name in [NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, NSWindow.didChangeOcclusionStateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, note.object as? NSWindow === self.window else { return }
                    if name == NSWindow.willCloseNotification || !self.canAnimate { self.cancelTransition() }
                }
            })
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.environment.reduceMotion() == true { self?.cancelTransition() } }
        }
    }
    required init?(coder: NSCoder) { nil }
    deinit {
        pendingCommit?.cancel(); pendingCleanup?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
    }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 1
        if lastSize != bounds.size || (lastScale > 0 && lastScale != scale) { cancelTransition() }
        lastSize = bounds.size; lastScale = scale
        if contentView.frame != bounds { contentView.frame = bounds }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        snapshotLayer.frame = bounds; snapshotLayer.contentsScale = scale
        CATransaction.commit()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { cancelTransition() }
        needsLayout = true
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); cancelTransition(); needsLayout = true }
    private var canAnimate: Bool {
        !environment.reduceMotion() && bounds.width > 1 && bounds.height > 1 && environment.isVisible(self)
    }
    @discardableResult func prepareThemeChange() -> Bool {
        guard canAnimate else { skippedCount += 1; cancelTransition(); return false }
        contentView.layoutSubtreeIfNeeded(); contentView.displayIfNeeded()
        let scale = window?.backingScaleFactor ?? 1
        guard let current = environment.capture(contentView, scale) else { skippedCount += 1; cancelTransition(); return false }
        captureCount += 1
        let visible: CGImage
        if let retainedSnapshot {
            let alpha = visibleOpacity
            visible = BeatsAppThemeSnapshot.composite(current: current, outgoing: retainedSnapshot, opacity: alpha) ?? current
            rebaseCount += 1
        } else { visible = current }
        let liveRegions = BeatsAppThemeSnapshot.liveRegions(in: contentView)
        guard let chrome = BeatsAppThemeSnapshot.leavingLiveRegions(visible, regions: liveRegions, bounds: contentView.bounds, flipped: contentView.isFlipped) else {
            skippedCount += 1; cancelTransition(); return false
        }
        replaceSnapshot(chrome)
        let expected = generation
        let commit = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.commitThemeChange(expected) } }
        pendingCommit = commit; DispatchQueue.main.async(execute: commit)
        return true
    }
    private func replaceSnapshot(_ image: CGImage) {
        generation = UUID(); pendingCommit?.cancel(); pendingCommit = nil; pendingCleanup?.cancel(); pendingCleanup = nil
        snapshotLayer.removeAllAnimations(); retainedSnapshot = image; timeline = nil
        CATransaction.begin(); CATransaction.setDisableActions(true)
        snapshotLayer.frame = bounds; snapshotLayer.contents = image; snapshotLayer.opacity = 1; snapshotLayer.isHidden = false
        CATransaction.commit()
    }
    private func commitThemeChange(_ expected: UUID) {
        guard generation == expected else { return }; pendingCommit = nil
        guard canAnimate, retainedSnapshot != nil else { cancelTransition(); return }
        contentView.layoutSubtreeIfNeeded(); contentView.displayIfNeeded()
        let began = CACurrentMediaTime()
        timeline = .init(began: began)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = BeatsAppThemeFadeTimeline.duration
        fade.beginTime = snapshotLayer.convertTime(began, from: nil)
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        fade.delegate = self; fade.setValue(expected.uuidString, forKey: "themeTransitionGeneration")
        CATransaction.begin(); CATransaction.setDisableActions(true)
        snapshotLayer.opacity = 0; snapshotLayer.add(fade, forKey: "app-theme-fade")
        CATransaction.commit()
        // CA normally releases on completion. The finite fallback also covers
        // a display sleeping before it submits its first animation frame.
        let cleanup = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.finishThemeChange(expected) } }
        pendingCleanup = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + BeatsAppThemeFadeTimeline.duration + 0.08, execute: cleanup)
    }
    func animationDidStop(_ animation: CAAnimation, finished flag: Bool) {
        guard flag, let raw = animation.value(forKey: "themeTransitionGeneration") as? String,
              let expected = UUID(uuidString: raw) else { return }
        finishThemeChange(expected)
    }
    private func finishThemeChange(_ expected: UUID) {
        guard generation == expected, retainedSnapshot != nil else { return }
        completedCount += 1; cancelTransition()
    }
    func cancelTransition() {
        generation = UUID(); pendingCommit?.cancel(); pendingCommit = nil; pendingCleanup?.cancel(); pendingCleanup = nil
        timeline = nil; retainedSnapshot = nil
        snapshotLayer.removeAllAnimations()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        snapshotLayer.contents = nil; snapshotLayer.opacity = 0; snapshotLayer.isHidden = true
        CATransaction.commit()
    }
}
