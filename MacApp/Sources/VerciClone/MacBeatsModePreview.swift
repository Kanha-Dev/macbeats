import AppKit
import SwiftUI

/// Display-sized coordinates are scaled into this preview as one scene, so the
/// clock and lyric fonts keep the proportions they have on the lock screen.
@MainActor
struct BeatsModePreview: NSViewRepresentable {
    let presentation: LyricModePresentation
    let theme: LockControlsTheme
    let artwork: NSImage?
    let source: LiveLyricsPresentation
    let appearance: LyricPresentationSettings
    let clockPositionChanged: (NSPoint) -> Void
    var immersive = true
    var wallpaper: NSImage? = nil
    var showsLyrics = true
    var region: NSRect? = nil
    var live = true
    var displaySize: NSSize? = nil
    var controlsCollapsed = false
    var controlsHidden = false

    func makeNSView(context: Context) -> BeatsModePreviewView { BeatsModePreviewView(source: source) }
    func updateNSView(_ view: BeatsModePreviewView, context: Context) {
        view.configure(presentation: presentation, theme: theme, artwork: artwork, source: source,
                       appearance: appearance, clockPositionChanged: clockPositionChanged,
                       immersive: immersive, wallpaper: wallpaper, showsLyrics: showsLyrics, region: region, live: live, displaySize: displaySize,
                       controlsCollapsed:controlsCollapsed,controlsHidden:controlsHidden)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BeatsModePreviewView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 640, height: proposal.height ?? 300)
    }
    static func dismantleNSView(_ view: BeatsModePreviewView, coordinator: ()) { view.stop() }
}

@MainActor
final class BeatsModePreviewView: BeatsVisiblePreview {
    private let scene = NSView()
    private let wallpaperView = NSImageView()
    private let listeningBackdrop = ListeningBackdropView()
    private let mode = MacBeatsLyricModeView(frame: .zero)
    private let renderer = LyricRendererView(frame: .zero)
    private let waiting = NSTextField(labelWithString: "Waiting for a synced lyric timeline")
    private var source: LiveLyricsPresentation
    private var presentation = LyricModePresentation()
    private var theme = LockControlsTheme(style: .simple, primary: .white, accent: .systemPink, secondary: .systemPurple)
    private var artwork: NSImage?
    private var renderAppearance = LyricRenderState(words: [], activeIndex: -1)
    private var clockPositionChanged: ((NSPoint) -> Void)?
    private var draggingClock = false
    private var immersive = true
    private var showsLyrics = true
    private var region: NSRect?
    private var live = true
    private var requestedDisplaySize: NSSize?
    private var controlsCollapsed=false,controlsHidden=false
    private let began = ProcessInfo.processInfo.systemUptime
    private var lastPublishedClockPosition: NSPoint?
    private var previewScale: CGFloat = 1
    override var visibilitySource: LiveLyricsPresentation? { source }
    override var needsSamplingClock: Bool { !live || source.animatesLyrics }
    private(set) var logicalDisplaySize = NSSize(width: 1728, height: 1117)
    var previewSceneFrame: NSRect { scene.frame }
    var clockFrameInPreview: NSRect { scene.convert(mode.clockFrame, to: self) }
    override var intrinsicContentSize: NSSize { NSSize(width: 640, height: 300) }
    override var acceptsFirstResponder: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(source: LiveLyricsPresentation) {
        self.source = source
        super.init(frame: .zero)
        scene.wantsLayer = true; scene.layer?.backgroundColor = NSColor(white: 0.025, alpha: 1).cgColor
        scene.layer?.masksToBounds = true
        wallpaperView.imageScaling = .scaleAxesIndependently
        scene.addSubview(wallpaperView); scene.addSubview(listeningBackdrop); scene.addSubview(mode); scene.addSubview(renderer)
        mode.installClockForeground(in: scene, above: renderer)
        addSubview(scene)
        waiting.font = .systemFont(ofSize: 12, weight: .medium)
        waiting.textColor = NSColor.white.withAlphaComponent(0.55); waiting.alignment = .center
        waiting.isSelectable = false; waiting.wantsLayer = true; addSubview(waiting)
        renderer.setExternalFrameDriving(true)
        renderer.setRenderingEnabled(false)
        toolTip = "Click or drag in the preview to move the clock"
        setAccessibilityElement(true); setAccessibilityRole(.group)
        setAccessibilityLabel("Live lyric mode preview. Click or drag to position the clock.")
    }
    required init?(coder: NSCoder) { nil }

    func configure(presentation: LyricModePresentation, theme: LockControlsTheme, artwork: NSImage?,
                   source: LiveLyricsPresentation, appearance: LyricPresentationSettings,
                   clockPositionChanged: @escaping (NSPoint) -> Void,
                   immersive: Bool = true, wallpaper: NSImage? = nil, showsLyrics: Bool = true,
                   region: NSRect? = nil, live: Bool = true, displaySize: NSSize? = nil,
                   controlsCollapsed:Bool = false,controlsHidden:Bool = false) {
        self.presentation = presentation; self.theme = theme; self.artwork = artwork; self.source = source
        self.immersive = immersive; self.showsLyrics = showsLyrics; self.region = region; self.live = live
        self.controlsCollapsed=controlsCollapsed;self.controlsHidden=controlsHidden
        requestedDisplaySize = displaySize.flatMap { $0.width.isFinite && $0.height.isFinite && $0.width > 1 && $0.height > 1 ? $0 : nil }
        wallpaperView.image = wallpaper; wallpaperView.isHidden = immersive || wallpaper == nil
        listeningBackdrop.isHidden = immersive || !appearance.darkBackdrop || !showsLyrics
        toolTip = immersive ? "Click or drag in the preview to move the clock" : "Your lyric area at display proportions"
        setAccessibilityLabel(immersive ? "Live lyric mode preview. Click or drag to position the clock." : "Live wallpaper lyric preview")
        waiting.textColor = (immersive && presentation.wallpaper == .whitePaint ? NSColor.black : NSColor.white).withAlphaComponent(0.55)
        self.clockPositionChanged = clockPositionChanged
        renderAppearance.style = appearance.style; renderAppearance.primary = theme.primary
        renderAppearance.blueLockDesign = appearance.blueLockDesign
        renderAppearance.highlight = theme.accent; renderAppearance.secondary = theme.secondary
        if immersive && presentation.wallpaper == .whitePaint {
            renderAppearance.primary = NSColor(white: 0.09, alpha: 1)
            renderAppearance.highlight = NSColor(srgbRed: 0.43, green: 0.12, blue: 0.18, alpha: 1)
            renderAppearance.secondary = NSColor(white: 0.23, alpha: 1)
        }
        renderAppearance.fontName = appearance.fontName; renderAppearance.fontScale = appearance.fontScale
        renderAppearance.opacity = appearance.opacity; renderAppearance.animationIntensity = appearance.animationIntensity
        synchronizeContentGeometry(); updateVisibility()
        mode.update(active: rendering && immersive, theme: theme, artwork: artwork,
            displayScale: window?.backingScaleFactor ?? 2, presentation: presentation, animated: false)
        tick()
    }

    override func layout() {
        super.layout(); synchronizeContentGeometry(); updateVisibility(); tick()
    }

    override func synchronizeContentGeometry() {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let screen = window?.screen ?? NSScreen.main
        let size = requestedDisplaySize ?? screen?.frame.size ?? NSSize(width: 1728, height: 1117)
        logicalDisplaySize = size
        previewScale = min(bounds.width / size.width, bounds.height / size.height)
        let target = NSRect(x: bounds.midX - size.width * previewScale / 2,
            y: bounds.midY - size.height * previewScale / 2, width: size.width * previewScale, height: size.height * previewScale)
        if scene.frame != target { scene.frame = target }
        let logical = NSRect(origin: .zero, size: size)
        if scene.bounds != logical { scene.bounds = logical }
        if mode.frame != logical { mode.frame = logical }
        if wallpaperView.frame != logical { wallpaperView.frame = logical }
        if listeningBackdrop.frame != logical { listeningBackdrop.frame = logical }
        if renderer.frame != logical { renderer.frame = logical }
        mode.update(active:rendering && immersive,theme:theme,artwork:artwork,
            displayScale:window?.backingScaleFactor ?? 2,presentation:presentation,animated:false)
        mode.layoutSubtreeIfNeeded()
        let player=immersive ? LockControlsGeometry.frame(in:logical,safeAreaTop:0,collapsed:controlsCollapsed,hidden:controlsHidden,lyricMode:true):nil
        let viewport=immersive ? ImmersiveSceneLayout.lyricViewport(in:logical,clockFrame:mode.targetClockFrame,playerFrame:player,horizontalGutter:renderAppearance.style == .ribbon ? 56:12)
            : LockLyricLayout.region(in:logical,normalized:region,lyricMode:false)
        renderer.setPresentationViewport(viewport, expandedContext: immersive)
        // One logical-pixel texture already oversamples the small preview.
        // AppKit scales the whole display scene; fonts are never recomputed at
        // the preview's much smaller layout size.
        renderer.setDisplayScale(max(1, previewScale * (window?.backingScaleFactor ?? 2)))
        mode.layoutSubtreeIfNeeded(); renderer.layoutSubtreeIfNeeded()
        waiting.frame = NSRect(x: target.minX + 12, y: target.midY - 10, width: max(1, target.width - 24), height: 20)
    }

    override func setRendering(_ enabled: Bool) {
        renderer.setRenderingEnabled(enabled)
        mode.update(active: enabled && immersive, theme: theme, artwork: artwork,
            displayScale: window?.backingScaleFactor ?? 2, presentation: presentation, animated: false)
        if !enabled { draggingClock = false }
    }

    override func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        var state = live ? (source.frame?.sample(at: now) ?? LyricRenderState(words: [], activeIndex: -1, playing: false))
            : LiveLyricsPresentation.demoState(elapsed: now - began, playing: rendering)
        if !showsLyrics { state = LyricRenderState(words: [], activeIndex: -1, playing: false) }
        waiting.stringValue = showsLyrics ? "Waiting for a synced lyric timeline" : "Lyrics hidden"
        waiting.isHidden = !state.words.isEmpty
        state.style = renderAppearance.style; state.primary = renderAppearance.primary
        state.blueLockDesign = renderAppearance.blueLockDesign
        state.highlight = renderAppearance.highlight; state.secondary = renderAppearance.secondary
        state.fontName = renderAppearance.fontName; state.fontScale = renderAppearance.fontScale
        state.opacity = renderAppearance.opacity; state.animationIntensity = renderAppearance.animationIntensity
        state.typographyReferenceSize = logicalDisplaySize
        state.expandedContext = immersive
        state.lightBackground = immersive && presentation.wallpaper == .whitePaint
        state.playing = state.playing && rendering
        renderer.update(state)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return !isHiddenOrHasHiddenAncestor && bounds.contains(local) && visibleRect.contains(local) ? self : nil
    }
    override func resetCursorRects() { addCursorRect(previewSceneFrame, cursor: .crosshair) }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard rendering, immersive, previewSceneFrame.contains(point) else { return }
        draggingClock = true; lastPublishedClockPosition = nil; moveClock(with: event)
    }
    override func mouseDragged(with event: NSEvent) { if draggingClock { moveClock(with: event) } }
    override func mouseUp(with event: NSEvent) {
        guard draggingClock else { return }; moveClock(with: event); draggingClock = false
    }
    private func moveClock(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil), rect = previewSceneFrame
        guard rect.width > 0, rect.height > 0 else { return }
        presentation.clockPosition = NSPoint(x: min(1, max(0, (point.x - rect.minX) / rect.width)),
                                              y: min(1, max(0, (point.y - rect.minY) / rect.height)))
        mode.update(active: rendering, theme: theme, artwork: artwork,
            displayScale: window?.backingScaleFactor ?? 2, presentation: presentation, animated: false)
        mode.layoutSubtreeIfNeeded()
        let actual = NSPoint(x: mode.clockFrame.midX / logicalDisplaySize.width,
                             y: mode.clockFrame.midY / logicalDisplaySize.height)
        presentation.clockPosition = actual
        synchronizeContentGeometry()
        if lastPublishedClockPosition != actual {
            lastPublishedClockPosition = actual; clockPositionChanged?(actual)
        }
    }
}
