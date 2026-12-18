import AppKit
import SwiftUI

/// Reuses the same full-card choices as styles and clocks, with no extra menu.
@MainActor struct BeatsLightColorControls: View {
    let settings: AppSettings
    var status: String = ""
    var onChange: () -> Void = {}
    @BeatsUIState(wrappedValue: 0) private var revision: Int
    @Environment(\.macBeatsTheme) private var theme
    var body: some View {
        let _ = revision
        VStack(alignment: .leading, spacing: 14) {
            BeatsPreferenceGallery(label: "Light color source", selection: Binding(get: { settings.lightColorSource }, set: {
                settings.lightColorSource = $0; revision += 1; onChange()
            }), choices: LightColorSource.allCases.map {
                .init(value: $0, title: $0.title, detail: $0.detail, symbol: $0.symbol,
                      identifier: "light-color-source-" + $0.rawValue)
            }, columnCount: 2)
            if settings.lightColorSource == .custom {
                HStack(spacing: 20) {
                    ColorPicker("Primary", selection: color(\.lightCustomPrimary), supportsOpacity: false)
                        .accessibilityIdentifier("light-custom-primary")
                    ColorPicker("Secondary", selection: color(\.lightCustomSecondary), supportsOpacity: false)
                        .disabled(!settings.ambientTwoColors).accessibilityIdentifier("light-custom-secondary")
                }
            }
            Text(Self.caption(status: status, source: settings.lightColorSource))
                .beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("light-color-status")
        }
    }
    static func caption(status: String, source: LightColorSource) -> String {
        // Selection is immediate; its asynchronous palette/status may arrive
        // later. Never describe the preceding source under the new selection.
        status.hasPrefix(source.title) ? status : "Updating light colors…"
    }
    private func color(_ key: ReferenceWritableKeyPath<AppSettings, NSColor>) -> Binding<Color> {
        Binding(get: { Color(nsColor: settings[keyPath: key]) }, set: {
            settings[keyPath: key] = NSColor($0); revision += 1; onChange()
        })
    }
}

// Native preview rendering, visibility and teardown stay outside the navigation shell.
@MainActor struct BeatsLyricPreview: NSViewRepresentable {
    let source: LiveLyricsPresentation
    let live: Bool
    let style: LyricVisualStyle
    let primary: NSColor
    let highlight: NSColor
    let secondary: NSColor
    let fontName: String
    let fontScale: Double
    let intensity: Double
    let opacity: Double
    var blueLockDesign: BlueLockDesign = .egoStrike
    var fillsAvailableCanvas = false
    func makeNSView(context: Context) -> BeatsLyricsPreviewView { BeatsLyricsPreviewView(source: source) }
    func updateNSView(_ view: BeatsLyricsPreviewView, context: Context) {
        view.configure(live: live, style: style, primary: primary, highlight: highlight, secondary: secondary,
                       fontName: fontName, fontScale: fontScale, intensity: intensity, opacity: opacity, fillsAvailableCanvas: fillsAvailableCanvas, blueLockDesign: blueLockDesign)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BeatsLyricsPreviewView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 640, height: proposal.height ?? 250)
    }
    static func dismantleNSView(_ view: BeatsLyricsPreviewView, coordinator: ()) { view.stop() }
}

@MainActor class BeatsVisiblePreview: NSView {
    nonisolated(unsafe) private var timer: BeatsDisplayFrameClock?
    private weak var observedClip: NSClipView?
    private var stoppedByOwner = false
    private(set) var rendering = false
    var needsSamplingClock: Bool { true }
    var visibilitySource: LiveLyricsPresentation? { nil }
    var samplingClockRunning: Bool { timer != nil }
    override init(frame: NSRect) {
        super.init(frame: frame)
        // NSViewRepresentable clips and composites this native subtree through
        // Core Animation. Give the bridge its own transparent backing layer so
        // its Metal children remain attached to that presentation hierarchy.
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = true
        let center = NotificationCenter.default
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(windowVisibilityChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(windowClosed(_:)), name: NSWindow.willCloseNotification, object: nil)
        center.addObserver(self, selector: #selector(appVisibilityChanged(_:)), name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appVisibilityChanged(_:)), name: NSApplication.didResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(sourceVisibilityChanged(_:)), name: LiveLyricsPresentation.previewVisibilityDidChange, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    deinit { timer?.invalidate(); NotificationCenter.default.removeObserver(self) }
    @objc private func windowVisibilityChanged(_ note: Notification) { if note.object as? NSWindow === window { updateVisibility() } }
    @objc private func appVisibilityChanged(_ note: Notification) { updateVisibility() }
    @objc private func sourceVisibilityChanged(_ note: Notification) {
        guard !stoppedByOwner, let visibilitySource, note.object as AnyObject? === visibilitySource else { return }
        updateVisibility()
        if rendering { tick() }
    }
    @objc private func windowClosed(_ note: Notification) { if note.object as? NSWindow === window { stop() } }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); synchronizeContentGeometry(); bindClip(); updateVisibility() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); synchronizeContentGeometry() }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        synchronizeContentGeometry()
        needsLayout = true
        updateVisibility()
    }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); bindClip(); updateVisibility() }
    override func viewDidHide() { super.viewDidHide(); updateVisibility() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateVisibility() }
    private func bindClip() {
        let clip = enclosingScrollView?.contentView
        guard observedClip !== clip else { return }
        if let observedClip { NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: observedClip) }
        observedClip = clip
        if let clip {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: clip)
        }
    }
    @objc private func clipBoundsChanged(_ note: Notification) { updateVisibility() }
    func updateVisibility() {
        stoppedByOwner = false
        bindClip()
        synchronizeContentGeometry()
        // WindowServer can mark the entire window occluded beneath our own
        // transparent full-screen canvas. That flag cannot gate this embedded
        // renderer: visible window + actual view clipping are authoritative.
        guard let window, window.isVisible, !window.isMiniaturized,
              !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty,
              visibilitySource?.allowsPreview(in: self) != false else { suspendRendering(); return }
        rendering = true
        if needsSamplingClock && timer == nil {
            let ticker = BeatsDisplayFrameClock(view: self) { [weak self] ticker in
                guard let self else { ticker.invalidate(); return }
                self.tick()
            }
            timer = ticker
            tick()
        } else if !needsSamplingClock {
            timer?.invalidate(); timer = nil
        }
        // Child views receive their own AppKit visibility callbacks. Reassert
        // activation even if the parent timer was already created earlier.
        setRendering(true)
    }
    func synchronizeContentGeometry() {}
    func tick() {}
    func setRendering(_ enabled: Bool) {}
    func stop() { stoppedByOwner = true; suspendRendering() }
    private func suspendRendering() { timer?.invalidate(); timer = nil; rendering = false; setRendering(false) }
}

@MainActor final class BeatsLyricsPreviewView: BeatsVisiblePreview {
    private let renderer = LyricRendererView(frame: .zero)
    private let source: LiveLyricsPresentation
    private let began = ProcessInfo.processInfo.systemUptime
    private var live = true
    private var fillsAvailableCanvas = false
    private var hasRenderableCue = false
    private var renderAppearance = LyricRenderState(words: [], activeIndex: -1)
    override var visibilitySource: LiveLyricsPresentation? { source }
    override var needsSamplingClock: Bool { !live || source.animatesLyrics }

    init(source: LiveLyricsPresentation) { self.source = source; super.init(frame: .zero); renderer.isHidden = true; renderer.setExternalFrameDriving(true); addSubview(renderer) }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: NSSize { NSSize(width: 640, height: 250) }
    override func layout() {
        super.layout()
        synchronizeContentGeometry()
        updateVisibility(); tick()
    }
    override func synchronizeContentGeometry() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let width = min(bounds.width, bounds.height * 1.6)
        let height = width * 0.625
        let target = fillsAvailableCanvas ? bounds
            : NSRect(x: (bounds.width - width)/2, y: (bounds.height - height)/2, width: width, height: height)
        if renderer.frame != target { renderer.frame = target }
        renderer.setDisplayScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        renderer.layoutSubtreeIfNeeded()
    }
    func configure(live: Bool, style: LyricVisualStyle, primary: NSColor, highlight: NSColor, secondary: NSColor, fontName: String, fontScale: Double, intensity: Double, opacity: Double, fillsAvailableCanvas: Bool = false, blueLockDesign: BlueLockDesign = .egoStrike) {
        self.fillsAvailableCanvas = fillsAvailableCanvas
        self.live = live; renderAppearance.style = style;renderAppearance.primary = primary; renderAppearance.highlight = highlight; renderAppearance.secondary = secondary
        renderAppearance.blueLockDesign = blueLockDesign
        renderAppearance.fontName = fontName; renderAppearance.fontScale = fontScale; renderAppearance.animationIntensity = intensity; renderAppearance.opacity = opacity
        updateVisibility(); tick()
    }
    override func setRendering(_ enabled: Bool) { renderer.setRenderingEnabled(enabled && hasRenderableCue) }
    override func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        var state: LyricRenderState
        if live {
            state = source.frame?.sample(at: now) ?? LyricRenderState(words: [], activeIndex: -1, playing: false)
        } else {
            state = LiveLyricsPresentation.demoState(elapsed: now - began, playing: rendering)
        }
        state.style = renderAppearance.style;state.primary = renderAppearance.primary; state.highlight = renderAppearance.highlight; state.secondary = renderAppearance.secondary
        state.blueLockDesign = renderAppearance.blueLockDesign
        state.fontName = renderAppearance.fontName; state.fontScale = renderAppearance.fontScale; state.animationIntensity = renderAppearance.animationIntensity; state.opacity = renderAppearance.opacity
        state.playing = state.playing && rendering
        // Hide the entire native bridge when Live has no source content.
        // Inactive rest sentences are content; only their highlight is absent. Inner
        // glyph/Metal layers may still retain their last composited frame while
        // the preview is stopped; they must not sit behind the waiting label.
        let hadRenderableCue = hasRenderableCue
        hasRenderableCue = state.words.indices.contains(state.activeIndex)
        renderer.isHidden = !hasRenderableCue
        // Clear the retained glyph/texture once, even after a stopped preview.
        // The hidden bridge never presents this cleanup; later empty samples
        // stay disabled and do no raster work.
        if hadRenderableCue && !hasRenderableCue { renderer.setRenderingEnabled(true) }
        renderer.update(state)
        renderer.setRenderingEnabled(rendering && hasRenderableCue)
    }
}

@MainActor struct BeatsLightPreview: NSViewRepresentable {
    let source: LiveLyricsPresentation
    let settings: AppSettings
    let primary: NSColor
    let secondary: NSColor
    var live = true
    func makeNSView(context: Context) -> BeatsLightPreviewView { BeatsLightPreviewView(source: source, settings: settings) }
    func updateNSView(_ view: BeatsLightPreviewView, context: Context) { view.configure(primary: primary, secondary: secondary, live: live) }
    static func dismantleNSView(_ view: BeatsLightPreviewView, coordinator: ()) { view.stop() }
}
@MainActor final class BeatsLightPreviewView: BeatsVisiblePreview {
    private let light = AmbientLightView(frame: .zero)
    private let source: LiveLyricsPresentation
    private let settings: AppSettings
    private var primary: NSColor = .white
    private var secondary: NSColor = .white
    private var live = true
    private let began = ProcessInfo.processInfo.systemUptime
    override var visibilitySource: LiveLyricsPresentation? { source }
    override var needsSamplingClock: Bool { settings.ambientEnabled && (!live || source.ambient?.playing == true) }
    init(source: LiveLyricsPresentation, settings: AppSettings) { self.source = source; self.settings = settings; super.init(frame: .zero); addSubview(light) }
    required init?(coder: NSCoder) { nil }
    override func layout() { super.layout(); synchronizeContentGeometry(); updateVisibility(); tick() }
    override func synchronizeContentGeometry() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        if light.frame != bounds { light.frame = bounds }
        light.setDisplayScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        light.setLogicalRenderSize(previewLogicalSize)
        light.layoutSubtreeIfNeeded()
    }
    private var previewLogicalSize: CGSize {
        // Keep the real screen's point-sized crests in proportion while the
        // GPU still renders only this small preview's backing pixels.
        CGSize(width: 1600, height: 1600 * max(1, bounds.height) / max(1, bounds.width))
    }
    func configure(primary: NSColor, secondary: NSColor, live: Bool = true) { self.primary = primary; self.secondary = secondary; self.live = live; updateVisibility(); tick() }
    override func setRendering(_ enabled: Bool) { light.setRenderingEnabled(enabled && settings.ambientEnabled && (!live || source.ambient?.playing == true)) }
    override func tick() {
        // Explicit Demo is local preview material. It never starts playback,
        // requests audio access or changes the real desktop/lock-screen light.
        let sample: AmbientRenderState?
        if live { sample = source.ambient } else {
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            sample = AmbientRenderState(primary: primary, secondary: secondary,
                intensity: 0.42 + 0.12 * sin(elapsed * 1.7), bass: 0.3 + 0.2 * sin(elapsed * 2.4),
                treble: 0.32, beat: pow(max(0, sin(elapsed * 3.8)), 8), time: elapsed, playing: true)
        }
        guard var state = sample else {
            light.isHidden = true; light.setRenderingEnabled(false); return
        }
        // Live carries the coordinator's independent light palette. Demo uses
        // the last resolved palette too, rather than the lyric preview colors.
        let displayPalette = window?.screen.flatMap { source.ambientByDisplay[DisplayTopology.stableID(for: $0)] } ?? source.ambient
        if let palette = displayPalette { state.primary = palette.primary; state.secondary = palette.secondary }
        else {
            state.primary = settings.lightCustomPrimary; state.secondary = settings.lightCustomSecondary
        }
        state.mode = settings.ambientMode
        state.version = settings.motionVersion(for: state.mode)
        state.thickness = settings.ambientThickness; state.glow = settings.ambientGlow; state.twoColors = settings.ambientTwoColors
        state.notchWidth = settings.ambientNotch ? previewLogicalSize.width*0.13 : 0; state.notchDepth = settings.ambientNotch ? 32 : 0
        let visible = rendering && settings.ambientEnabled && state.playing
        light.isHidden = !visible; light.setRenderingEnabled(visible); light.update(state)
    }
}


@MainActor struct BeatsPlacementEditor: NSViewRepresentable {
    let region: LockLyricsRegion
    let wallpaper: NSImage?
    let lyricLine: String?
    var context: [String] = []
    var activeLine: Int = 0
    var fontScale: Double = 1
    let changed: (LockLyricsRegion) -> Void
    func makeNSView(context: Context) -> BeatsPlacementEditorView { BeatsPlacementEditorView() }
    func updateNSView(_ view: BeatsPlacementEditorView, context: Context) {
        view.region = region; view.wallpaper = wallpaper; view.lyricLine = lyricLine; view.lyricContext = self.context
        view.activeLine = activeLine; view.fontScale = fontScale; view.changed = changed; view.needsDisplay = true
    }
}

@MainActor final class BeatsPlacementEditorView: NSView {
    var region = LockLyricsRegion()
    var wallpaper: NSImage?
    var lyricLine: String?
    var lyricContext: [String] = []
    var activeLine: Int = 0
    var fontScale: Double = 1
    var changed: ((LockLyricsRegion) -> Void)?
    private var original = LockLyricsRegion()
    private var anchor = NSPoint.zero
    private var corner: Int?
    private var creating = false
    private var area: NSRect { let r = region.rect; return NSRect(x: r.minX*bounds.width, y: r.minY*bounds.height, width: r.width*bounds.width, height: r.height*bounds.height) }
    private var corners: [NSPoint] { let r = area; return [.init(x:r.minX,y:r.minY), .init(x:r.maxX,y:r.minY), .init(x:r.minX,y:r.maxY), .init(x:r.maxX,y:r.maxY)] }
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Lyric placement canvas. Drag the area or corners; precise position sliders are below.") }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.07, alpha: 1).setFill(); bounds.fill()
        if let wallpaper, wallpaper.size.width > 0, wallpaper.size.height > 0 {
            let scale = max(bounds.width/wallpaper.size.width, bounds.height/wallpaper.size.height)
            let size = NSSize(width: wallpaper.size.width*scale, height: wallpaper.size.height*scale)
            wallpaper.draw(in: NSRect(x: bounds.midX-size.width/2, y: bounds.midY-size.height/2, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 0.65)
        }
        let safeFont = NSFont.systemFont(ofSize: 11, weight: .medium)
        ("Clock" as NSString).draw(in: NSRect(x: bounds.midX-35, y: bounds.height-32, width: 70, height: 20), withAttributes: [.font:safeFont, .foregroundColor:NSColor.white.withAlphaComponent(0.65)])
        ("Sign in" as NSString).draw(in: NSRect(x: bounds.midX-35, y: 12, width: 70, height: 20), withAttributes: [.font:safeFont, .foregroundColor:NSColor.white.withAlphaComponent(0.65)])
        let rect = area
        let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        NSColor.systemPurple.withAlphaComponent(0.18).setFill(); path.fill()
        NSColor(srgbRed: 0.77, green: 0.64, blue: 1, alpha: 1).setStroke(); path.lineWidth = 2; path.stroke()
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byWordWrapping
        let fontSize = max(7, 12 * (fontScale.isFinite ? fontScale : 1))
        let lineHeight = fontSize * 2.1
        let lines = lyricContext.isEmpty ? [lyricLine?.isEmpty == false ? lyricLine! : "Waiting for lyrics"] : lyricContext
        NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: rect.insetBy(dx: 7, dy: 7)).addClip()
        for (index, text) in lines.enumerated() {
            let y = rect.midY - fontSize / 2 + Double(activeLine - index) * lineHeight
            let lineRect = NSRect(x: rect.minX + 12, y: y, width: max(1, rect.width - 24), height: lineHeight)
            (text as NSString).draw(in: lineRect, withAttributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: index == activeLine ? .semibold : .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(index == activeLine ? 1 : 0.4), .paragraphStyle: paragraph])
        }
        NSGraphicsContext.restoreGraphicsState()
        for point in corners { let handle = NSBezierPath(ovalIn: NSRect(x:point.x-5, y:point.y-5, width:10, height:10)); NSColor.white.setFill(); handle.fill() }
    }
    private func normalized(_ event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: min(1,max(0,p.x/max(1,bounds.width))), y: min(1,max(0,p.y/max(1,bounds.height))))
    }
    override func mouseDown(with event: NSEvent) {
        original = region; anchor = normalized(event)
        let point = convert(event.locationInWindow, from: nil)
        corner = corners.firstIndex { hypot($0.x-point.x, $0.y-point.y) < 14 }
        creating = corner == nil && !area.contains(point)
    }
    override func mouseDragged(with event: NSEvent) {
        let p = normalized(event)
        var value = original
        if creating {
            value = .init(x:min(anchor.x,p.x), y:min(anchor.y,p.y), width:abs(p.x-anchor.x), height:abs(p.y-anchor.y))
        } else if let corner {
            let fixedX = corner % 2 == 0 ? original.x+original.width : original.x
            let fixedY = corner < 2 ? original.y+original.height : original.y
            value = .init(x:min(fixedX,p.x), y:min(fixedY,p.y), width:abs(p.x-fixedX), height:abs(p.y-fixedY))
        } else { value.x += p.x-anchor.x; value.y += p.y-anchor.y }
        region = value.clamped; changed?(region); needsDisplay = true
    }
}
