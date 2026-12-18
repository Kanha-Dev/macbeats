import AppKit

struct LockControlsTheme {
    let style: LyricVisualStyle
    let primary: NSColor
    let accent: NSColor
    let secondary: NSColor

    func matches(_ other: LockControlsTheme) -> Bool {
        style == other.style && primary.isEqual(other.primary) && accent.isEqual(other.accent) && secondary.isEqual(other.secondary)
    }
}

struct LockControlsPresentation {
    var model: LumnDashboardModel?
    let theme: LockControlsTheme
    var collapsed: Bool
    var hidden: Bool = false
    var showsStylePicker: Bool = true
    var positionSampledUptime: TimeInterval? = nil
    var playbackRate: Double = 1
    var lyricMode: Bool = false
    var trackIdentifier: String? = nil
    var lyricModePresentation: LyricModePresentation = .init()
    var textMode: LyricTextMode = .original
    var readingOrigin: String? = nil
    var readingStatus: String? = nil
    var unlockedDisplayMode = false
    /// Supplied by the overlay, which owns the paused/buffering/ad/stale policy.
    var collapseForcedByInactivePlayback = false
}

enum LockControlsGeometry {
    static let expandedSize = NSSize(width: 320, height: 264)
    static let collapsedSize = NSSize(width: 320, height: 104)
    static let restoreSize = NSSize(width: 256, height: 44)
    static let lyricModeRestoreSize = NSSize(width: 256, height: 80)
    static let lyricModeCollapsedSize = NSSize(width: 320, height: 140)
    static let lyricModeExpandedSize = NSSize(width: 320, height: 300)
    static func frame(in screen: NSRect, safeAreaTop: CGFloat, collapsed: Bool, hidden: Bool = false, lyricMode: Bool = false) -> NSRect {
        let size = hidden ? (lyricMode ? lyricModeRestoreSize : restoreSize)
            : (collapsed ? (lyricMode ? lyricModeCollapsedSize : collapsedSize) : (lyricMode ? lyricModeExpandedSize : expandedSize))
        let margin: CGFloat = 24
        let width = min(size.width, max(200, screen.width - margin * 2))
        let topInset = max(78, safeAreaTop + 42)
        return NSRect(x: screen.maxX - margin - width, y: screen.maxY - topInset - size.height,
                      width: width, height: size.height)
    }
}

@MainActor
final class MacBeatsControlsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private(set) var frameWriteCount = 0
    var interactiveCardFrame: NSRect = .zero
    weak var interactiveControls: MacBeatsLockControlsView?
    var pointerMonitorsRunning: Bool { localMouseMonitor != nil || globalMouseMonitor != nil }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        frameWriteCount += 1; super.setFrame(frameRect,display:flag)
    }
    override func orderFrontRegardless() { super.orderFrontRegardless(); startPointerTracking() }
    override func orderOut(_ sender: Any?) { stopPointerTracking(); super.orderOut(sender) }
    override func close() { stopPointerTracking(); super.close() }
    /// The fixed envelope never consumes clicks in its empty padding. Only
    /// mouse position is observed; no key monitor or event injection is used.
    func updatePointerDisposition(at point: NSPoint = NSEvent.mouseLocation) {
        if interactiveControls?.progress.isDragging == true {
            if ignoresMouseEvents { ignoresMouseEvents = false }; return
        }
        let radius = min(23,interactiveCardFrame.height/2)
        let ignore = !NSBezierPath(roundedRect:interactiveCardFrame,xRadius:radius,yRadius:radius).contains(point)
        if ignoresMouseEvents != ignore { ignoresMouseEvents = ignore }
    }
    private func startPointerTracking() {
        acceptsMouseMovedEvents = true
        guard localMouseMonitor == nil && globalMouseMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved,.leftMouseDragged,.rightMouseDragged,.otherMouseDragged]
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching:mask) { [weak self] event in
            MainActor.assumeIsolated { self?.updatePointerDisposition() }; return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching:mask) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePointerDisposition() }
        }
        updatePointerDisposition()
    }
    private func stopPointerTracking() {
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        localMouseMonitor = nil; globalMouseMonitor = nil; acceptsMouseMovedEvents = false
    }
}

/// The native window remains a bounded320×300 envelope. Only this app-owned
/// card changes geometry, so mode/collapse/hide never resize a WindowServer
/// surface on every animation frame. Transparent padding has no hit target.
@MainActor final class MacBeatsControlsHostingView: NSView {
    let controls: MacBeatsLockControlsView
    private(set) var globalCardFrame = NSRect.zero
    override var isOpaque: Bool { false }
    init(controls: MacBeatsLockControlsView,frame:NSRect) {
        self.controls = controls; super.init(frame:frame)
        wantsLayer = true; layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(controls)
    }
    required init?(coder:NSCoder) { nil }
    override func hitTest(_ point:NSPoint)->NSView? {
        let hit = super.hitTest(point); return hit === self ? nil : hit
    }
    func present(cardFrame:NSRect,modeProgress:Double,collapsedProgress:Double,hiddenProgress:Double) {
        globalCardFrame = cardFrame
        let origin = window?.frame.origin ?? .zero
        let local = cardFrame.offsetBy(dx:-origin.x,dy:-origin.y)
        if controls.frame != local { controls.frame = local; controls.needsLayout = true }
        controls.presentMotion(modeProgress:modeProgress,collapsedProgress:collapsedProgress,hiddenProgress:hiddenProgress)
        controls.layoutSubtreeIfNeeded()
        if let panel = window as? MacBeatsControlsPanel {
            panel.interactiveCardFrame = cardFrame; panel.interactiveControls = controls; panel.updatePointerDisposition()
        }
    }
}

/// The model position is already corrected by the native transport. Advance
/// only the short interval since that measurement; never integrate frame deltas.
struct LockPlaybackClock {
    var position: Double = 0
    var duration: Double = 0
    var sampledUptime: TimeInterval = 0
    var playbackRate: Double = 1
    var playing = false

    func position(at uptime: TimeInterval) -> Double {
        let elapsed = uptime - sampledUptime
        let advance = playing && elapsed.isFinite && elapsed >= 0 ? min(4, elapsed) * playbackRate : 0
        return min(max(0, duration), max(0, position + advance))
    }
}

/// A read-only explanation of the selected lyric result. Music-app identity is
/// intentionally separate: a Spotify song can use a NetEase lyric timeline.
struct LockLyricSourceSummary: Equatable {
    let provider: String
    let accuracy: String
    let compactAccuracy: String
    let detail: String
    var explanation: String {
        let heading = "Lyrics: \(provider)\n\nAccuracy: \(accuracy)\n\n"
        return detail.hasPrefix(heading) ? String(detail.dropFirst(heading.count)) : detail
    }

    static func make(model: LumnDashboardModel?, report effective: LyricSourceReport? = nil,
                     readingOrigin: String?, readingStatus: String?) -> Self {
        guard let model, model.isConnected else {
            return .init(provider: "Lyrics", accuracy: "No song", compactAccuracy: "No song",
                         detail: "Play a song in a connected music app to see its lyric provider and timing.")
        }
        let report = effective ?? model.lyricDisplaySources ?? model.lyricSources
        var timing = report.selectedTiming
        if let displayed = model.lyricDisplayTiming, displayed != timing?.label {
            timing = [LyricObservedTiming.sourceWords, .estimated, .line, .untimed].first { $0.label == displayed } ?? timing
        }
        guard let timing else {
            let searching = report.phase == .checking
            let incomplete = report.rows.contains { $0.check == .incomplete }
            return .init(provider: "Lyrics", accuracy: searching ? "Finding lyrics…" : "No lyrics selected",
                         compactAccuracy: searching ? "Finding…" : "No result",
                         detail: searching ? "Finding a lyric source for this song. Opening this detail does not start another lookup."
                            : incomplete ? "The latest lookup did not finish. No lyric timeline is currently selected; this does not prove that lyrics are unavailable."
                            : "No lyric timeline is currently selected for this song.")
        }
        let provider = report.selectedProvider?.displayName ?? "Unknown source"
        let row = report.rows.first { $0.selected }
        let compact: String
        switch timing {
        case .sourceWords: compact = "Exact words"
        case .mixed, .estimated: compact = "Estimated words"
        case .line: compact = "Line sync"
        case .untimed: compact = "Text only"
        }
        var lines = ["Lyrics: \(provider)", "Accuracy: \(timing.label)"]
        if timing == report.selectedTiming {
            lines.append(timing.detail(sourceWords: row?.sourceWordCount ?? 0, estimatedWords: row?.estimatedWordCount ?? 0))
        } else {
            lines.append(timing.detail())
            if let original = report.selectedTiming { lines.append("Original timeline: \(original.label). The displayed reading uses \(timing.label.lowercased()).") }
        }
        if timing == .sourceWords { lines.append("Exact means the source supplies word timestamps; audio alignment has not been independently measured.") }
        if report.selectedSource?.contains("catalog lyrics; YouTube Music text differs") == true
            || model.lyricSources.selectedSource?.contains("catalog lyrics; YouTube Music text differs") == true {
            lines.append("Catalog lyrics differ from YouTube Music’s text.")
        }
        let origin = readingOrigin ?? model.lyricReadingOrigin
        if origin == "local" { lines.append("Display: locally converted to Latin letters.") }
        else if origin == "source" { lines.append("Display: source-provided Latin-letter reading.") }
        let status = (readingStatus ?? model.lyricDisplayStatus).trimmingCharacters(in: .whitespacesAndNewlines)
        if !status.isEmpty { lines.append(String(status.prefix(512))) }
        if row?.verification == .unverified { lines.append("Recording match is unverified.") }
        if row?.check == .incomplete { lines.append("The latest check was incomplete; an available lyric result is retained.") }
        if let source = report.selectedSource, !source.isEmpty { lines.append("Source: " + String(source.prefix(512))) }
        return .init(provider: provider, accuracy: timing.label, compactAccuracy: compact, detail: lines.joined(separator: "\n\n"))
    }
}

/// One interactive panel, separate from the click-through lyric/rim canvas.
/// Its header remains anchored during expansion; frequently changing progress
/// never invalidates artwork, labels, symbols, or the themed glass background.
@MainActor
final class MacBeatsLockControlsView: NSView {
    private let control: (String) -> Void
    private let glass = NSVisualEffectView()
    private let tint = LockControlsTint()
    private let styleIcon = NSImageView()
    private let styleLabel = lockControlLabel(size: 12, weight: .semibold)
    private let contextLabel = lockControlLabel(size: 9, weight: .medium, alpha: 0.55)
    private let body = NSView()
    private let bodyClip = CAShapeLayer()
    private let art = LockControlsArtwork()
    private let titleLabel = lockControlLabel(size: 14, weight: .semibold)
    private let artistLabel = lockControlLabel(size: 11, weight: .regular, alpha: 0.62)
    private let elapsedLabel = lockControlLabel(size: 10, weight: .medium, alpha: 0.6)
    private let remainingLabel = lockControlLabel(size: 10, weight: .medium, alpha: 0.6)
    let progress = LockControlsProgress()
    private var previousStyle: LockControlButton!
    private var nextStyle: LockControlButton!
    private var compactPlay: LockControlButton!
    private var collapse: LockControlButton!
    private var hideButton: LockControlButton!
    private var restoreButton: LockControlButton!
    private var modeFooter: LockControlButton!
    private var textModeButton: LockWritingModeButton!
    private var clockStyleButton: LockControlButton!
    private var lyricSourceButton: LockLyricSourceRowButton!
    private let lyricSourceDetail = LockLyricSourceDetailView()
    private var lyricSourceSummary: LockLyricSourceSummary?
    private var showingLyricSourceDetail = false
    private var playback: [LockControlButton] = []
    private var presentation: LockControlsPresentation?
    private var clockRowTransitionContext = false
    private var externalMotion: (mode:Double,collapsed:Double,hidden:Double)?
    private var usesExternalMotion = false
    private var lastArtwork: NSImage?
    private var lastPaused: Bool?
    private var lastConnected: Bool?
    private var playbackClock = LockPlaybackClock()
    private var progressTimer: BeatsDisplayFrameClock?
    private weak var renderingScreen: NSScreen?
    func setRenderingScreen(_ screen: NSScreen) { renderingScreen = screen; progressTimer?.setScreenOverride(screen) }
    private var pendingSeek: (position: Double, issuedAt: TimeInterval)?
    private(set) var displayedPosition = 0.0
    var progressAnimationRunning: Bool { progressTimer != nil }
    var presentationTargetFrame: NSRect?
    var isShowingRestore: Bool { presentation?.hidden == true }
    private(set) var contentUpdateCount = 0
    override var isOpaque: Bool { false }

    init(control: @escaping (String) -> Void) {
        self.control = control
        super.init(frame: NSRect(origin: .zero, size: LockControlsGeometry.expandedSize))
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0.2
        layer?.shadowRadius = 18; layer?.shadowOffset = NSSize(width: 0, height: -3)
        glass.material = .hudWindow; glass.blendingMode = .behindWindow; glass.state = .active
        glass.appearance = NSAppearance(named: .vibrantDark)
        glass.wantsLayer = true; glass.layer?.masksToBounds = true
        body.wantsLayer = true; bodyClip.fillColor = NSColor.black.cgColor
        addSubview(glass); addSubview(tint); addSubview(body)
        styleIcon.imageScaling = .scaleProportionallyUpOrDown
        [styleIcon, styleLabel, contextLabel].forEach(addSubview)
        previousStyle = button("chevron.left", "Previous lyric style", action: "previousLockStyle")
        nextStyle = button("chevron.right", "Next lyric style", action: "cycleLockStyle")
        compactPlay = button("play.fill", "Play or pause", action: "playPause")
        collapse = button("chevron.up", "Collapse player", action: "toggleLockControlsCollapsed")
        hideButton = button("xmark", "Hide lock-screen controls", action: "hideLockControls")
        restoreButton = button("music.note", "Show lock-screen controls", action: "showLockControls")
        restoreButton.title = "Show controls"; restoreButton.imagePosition = .imageLeading; restoreButton.alignment = .left
        restoreButton.setAccessibilityIdentifier("restoreLockControls")
        restoreButton.isHidden = true
        modeFooter = LockControlButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Enter lyric mode") { [weak self] in self?.control("toggleLockLyricMode") }
        modeFooter.imagePosition = .imageLeading; modeFooter.alignment = .left
        modeFooter.setAccessibilityIdentifier("toggleLockLyricMode")
        addSubview(modeFooter)
        textModeButton = LockWritingModeButton { [weak self] in self?.control("toggleLyricTextMode") }
        addSubview(textModeButton)
        clockStyleButton = LockControlButton(symbol: "clock.arrow.circlepath", label: "Change clock style") { [weak self] in
            guard self?.presentation?.lyricMode == true else { return }
            self?.control("nextLockClockStyle")
        }
        clockStyleButton.imagePosition = .imageLeading; clockStyleButton.alignment = .left
        clockStyleButton.font = .systemFont(ofSize: 11, weight: .medium)
        clockStyleButton.setAccessibilityIdentifier("cycleLockClockStyle")
        clockStyleButton.isHidden = true; clockStyleButton.isEnabled = false; addSubview(clockStyleButton)
        lyricSourceButton = LockLyricSourceRowButton { [weak self] in self?.toggleLyricSourceDetail() }
        addSubview(lyricSourceButton)
        lyricSourceDetail.isHidden = true
        lyricSourceDetail.close = { [weak self] in self?.closeLyricSourceDetail() }
        progress.seek = { [weak self] fraction in self?.seek(to: fraction) }
        progress.preview = { [weak self] fraction in self?.displayPosition(fraction * (self?.playbackClock.duration ?? 0)) }
        [art, titleLabel, artistLabel, progress, elapsedLabel, remainingLabel].forEach(body.addSubview)
        remainingLabel.alignment = .right
        elapsedLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        remainingLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        for (symbol, label, action) in [("backward.end.fill", "Previous track", "previous"),
            ("gobackward.15", "Back 15 seconds", "seekBackward"), ("play.fill", "Play or pause", "playPause"),
            ("goforward.15", "Forward 15 seconds", "seekForward"), ("forward.end.fill", "Next track", "next")] {
            let item = LockControlButton(symbol: symbol, label: label) { [weak self] in self?.control(action) }
            playback.append(item); body.addSubview(item)
        }
        addSubview(lyricSourceDetail)
        setAccessibilityElement(false)
        setAccessibilityLabel("Mac Beats lock-screen music and style controls")
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateProgressAnimation() }
    override func viewDidHide() { super.viewDidHide(); updateProgressAnimation() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateProgressAnimation() }
    func suspendAnimations() { closeLyricSourceDetail(); progressTimer?.invalidate(); progressTimer = nil; progress.cancelTracking(); textModeButton.setPresentationVisible(false) }

    private func updateProgressAnimation() {
        textModeButton?.setPresentationVisible(window?.isVisible == true && !isHiddenOrHasHiddenAncestor && !showingLyricSourceDetail
            && textModeButton.alphaValue > 0.01)
        let running = window?.isVisible == true && !isHiddenOrHasHiddenAncestor && presentation?.hidden != true
            && presentation?.collapsed != true && playbackClock.playing && !showingLyricSourceDetail
            && (externalMotion == nil || body.alphaValue > 0.01)
        if running, progressTimer == nil {
            progressTimer = BeatsDisplayFrameClock(view: self, screenOverride: renderingScreen) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.updateProgressAnimation()
                self.advanceProgress(at: ProcessInfo.processInfo.systemUptime)
            }
        } else if !running { progressTimer?.invalidate(); progressTimer = nil }
    }

    func advanceProgress(at uptime: TimeInterval) {
        guard !progress.isDragging else { return }
        if let pendingSeek {
            if uptime - pendingSeek.issuedAt < 1.2 { displayPosition(pendingSeek.position); return }
            self.pendingSeek = nil
        }
        displayPosition(playbackClock.position(at: uptime))
    }

    private func displayPosition(_ position: Double) {
        displayedPosition = position
        text(elapsedLabel, Self.time(position))
        text(remainingLabel, playbackClock.duration > 0 ? "−" + Self.time(max(0, playbackClock.duration - position)) : "–:––")
        if !progress.isDragging { progress.fraction = playbackClock.duration > 0 ? position / playbackClock.duration : 0 }
    }

    private func seek(to fraction: Double) {
        guard presentation?.model?.isConnected == true, playbackClock.duration > 0 else { return }
        let position = min(1, max(0, fraction)) * playbackClock.duration
        pendingSeek = (position, ProcessInfo.processInfo.systemUptime)
        displayPosition(position)
        control("seek:" + String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), position))
    }

    private func button(_ symbol: String, _ label: String, action: String) -> LockControlButton {
        let item = LockControlButton(symbol: symbol, label: label) { [weak self] in self?.control(action) }
        addSubview(item); return item
    }
    private func text(_ field: NSTextField, _ value: String) {
        if field.stringValue != value { field.stringValue = value; contentUpdateCount += 1 }
    }

    func update(_ value: LockControlsPresentation, animated: Bool = true, externallyAnimated: Bool = false) {
        usesExternalMotion = externallyAnimated
        if !externallyAnimated { externalMotion = nil }
        let previous = presentation
        presentation = value
        if previous?.hidden != value.hidden || previous?.collapsed != value.collapsed || previous?.lyricMode != value.lyricMode {
            closeLyricSourceDetail()
        }
        if value.hidden && previous?.hidden != true { progress.cancelTracking() }
        let model = value.model
        let connected = model?.isConnected == true
        let uptime = ProcessInfo.processInfo.systemUptime
        let duration = model?.duration ?? 0
        let position = model?.position ?? 0
        playbackClock = LockPlaybackClock(position: position.isFinite ? max(0, position) : 0,
            duration: duration.isFinite ? max(0, duration) : 0,
            sampledUptime: value.positionSampledUptime ?? uptime,
            playbackRate: value.playbackRate.isFinite ? min(16, max(0.1, value.playbackRate)) : 1,
            playing: connected && model?.paused == false)
        if previous?.trackIdentifier != value.trackIdentifier || previous?.model?.title != model?.title || previous?.model?.artist != model?.artist || previous?.model?.duration != model?.duration || !connected {
            pendingSeek = nil; progress.cancelTracking()
        }
        if let pendingSeek, abs(position - pendingSeek.position) < 1.5 { self.pendingSeek = nil }
        progress.isEnabled = connected && playbackClock.duration > 0
        updateProgressAnimation()
        let lightWallpaper = value.lyricMode && value.lyricModePresentation.wallpaper == .whitePaint
        let previousLightWallpaper = previous?.lyricMode == true && previous?.lyricModePresentation.wallpaper == .whitePaint
        if previous?.theme.matches(value.theme) != true || lightWallpaper != previousLightWallpaper {
            tint.theme = value.theme
            styleIcon.image = NSImage(systemSymbolName: Self.styleSymbol(value.theme.style), accessibilityDescription: nil)
            // Controls retain their dark glass surface even over white paint.
            let readable = value.theme.accent.blended(withFraction: lightWallpaper ? 0.78 : 0.28, of: .white) ?? .white
            styleIcon.contentTintColor = readable; styleLabel.textColor = readable
            titleLabel.textColor = lightWallpaper ? .white : value.theme.primary.blended(withFraction: 0.65, of: .white) ?? .white
            progress.accent = readable
            restoreButton.contentTintColor = readable
            clockStyleButton.contentTintColor = readable
            restoreButton.attributedTitle = NSAttributedString(string: "Show controls", attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: readable])
            text(styleLabel, value.theme.style.rawValue)
            styleLabel.setAccessibilityLabel("Lyric style: \(value.theme.style.rawValue)")
            contentUpdateCount += 1
        }
        if value.lyricMode || previous?.lyricMode == true { clockRowTransitionContext = true }
        if previous?.textMode != value.textMode || previous?.readingOrigin != value.readingOrigin
            || previous?.readingStatus != value.readingStatus || previous?.theme.matches(value.theme) != true
            || lightWallpaper != previousLightWallpaper {
            let readable = value.theme.accent.blended(withFraction: lightWallpaper ? 0.78 : 0.28, of: .white) ?? .white
            textModeButton.update(mode: value.textMode, origin: value.readingOrigin, status: value.readingStatus,
                                  accent: readable, animated: animated && previous != nil)
            contentUpdateCount += 1
        }
        let modeChanged = previous?.lyricMode != value.lyricMode || previous?.hidden != value.hidden || previous?.unlockedDisplayMode != value.unlockedDisplayMode
        if modeChanged || previous?.lyricModePresentation.clockStyle != value.lyricModePresentation.clockStyle {
            let style = value.lyricModePresentation.clockStyle.rawValue
            clockStyleButton.title = "Clock · " + style
            clockStyleButton.toolTip = "Clock style: \(style). Click for next style"
            clockStyleButton.setAccessibilityLabel("Clock style: \(style). Next clock style")
            clockStyleButton.isEnabled = value.lyricMode
            contentUpdateCount += 1; needsLayout = true
        }
        if modeChanged {
            let label = value.unlockedDisplayMode ? "Exit Lyric Mode on this display" : value.lyricMode ? "Return to wallpaper" : "Enter lyric mode"
            let symbol = value.lyricMode ? "rectangle.on.rectangle" : "arrow.up.left.and.arrow.down.right"
            modeFooter.setSymbol(symbol)
            let help = value.unlockedDisplayMode ? "Return this display to your Mac. Other displays keep their Lyric Mode." : value.lyricMode ? "Return to wallpaper to show sign-in controls" : label
            modeFooter.toolTip = help; modeFooter.setAccessibilityLabel(label)
            modeFooter.title = value.unlockedDisplayMode ? "Exit" : value.lyricMode ? "Wallpaper" : "Lyric Mode"
            modeFooter.font = .systemFont(ofSize: 11, weight: .medium)
        }
        text(contextLabel, value.collapsed ? (model?.title ?? "No music playing") : "Lyric style")
        text(titleLabel, model?.title ?? "Your music, nearby")
        text(artistLabel, model?.artist ?? "Play music to begin")
        titleLabel.toolTip = model?.title
        artistLabel.toolTip = model?.artist
        contextLabel.toolTip = value.collapsed ? model?.title : "Choose your lyric style"
        styleLabel.toolTip = value.theme.style.rawValue
        // Progress ticks do not rebuild provenance paragraphs or source labels.
        let sourceChanged = lyricSourceSummary == nil || previous?.model?.isConnected != model?.isConnected
            || previous?.model?.lyricSources != model?.lyricSources || previous?.model?.lyricDisplaySources != model?.lyricDisplaySources
            || previous?.model?.lyricDisplayTiming != model?.lyricDisplayTiming || previous?.readingOrigin != value.readingOrigin
            || previous?.readingStatus != value.readingStatus || previous?.model?.lyricReadingOrigin != model?.lyricReadingOrigin
            || previous?.model?.lyricDisplayStatus != model?.lyricDisplayStatus
        let summary = sourceChanged ? LockLyricSourceSummary.make(model: model, readingOrigin: value.readingOrigin, readingStatus: value.readingStatus) : lyricSourceSummary!
        if summary != lyricSourceSummary || previous?.theme.matches(value.theme) != true || lightWallpaper != previousLightWallpaper
            || previous?.model?.musicSourceName != model?.musicSourceName {
            lyricSourceSummary = summary
            let readable = value.theme.accent.blended(withFraction: lightWallpaper ? 0.78 : 0.28, of: .white) ?? .white
            lyricSourceButton.update(summary, musicSource: connected ? model?.musicSourceName ?? "Your music" : "No music", accent: readable)
            if showingLyricSourceDetail { lyricSourceDetail.update(summary, accent: readable) }
            contentUpdateCount += 1
        }
        if lastArtwork !== model?.artwork {
            lastArtwork = model?.artwork; art.image = model?.artwork; contentUpdateCount += 1
        }
        let paused = model?.paused ?? true
        if lastPaused != paused {
            lastPaused = paused
            compactPlay.setSymbol(paused ? "play.fill" : "pause.fill")
            playback[2].setSymbol(paused ? "play.fill" : "pause.fill")
            let label = paused ? "Play" : "Pause"
            compactPlay.setAccessibilityLabel(label); compactPlay.toolTip = label
            playback[2].setAccessibilityLabel(label); playback[2].toolTip = label
            contentUpdateCount += 1
        }
        if lastConnected != connected {
            lastConnected = connected; compactPlay.isEnabled = connected
            playback.forEach { $0.isEnabled = connected }; contentUpdateCount += 1
        }
        advanceProgress(at: uptime)
        if previous?.collapsed != value.collapsed || previous?.hidden != value.hidden || modeChanged
            || previous?.collapseForcedByInactivePlayback != value.collapseForcedByInactivePlayback {
            collapse.setSymbol(value.collapsed ? "chevron.down" : "chevron.up")
            collapse.isEnabled = !value.collapseForcedByInactivePlayback
            let label = value.collapseForcedByInactivePlayback ? "Resume playback to expand player" : value.collapsed ? "Expand player" : "Collapse player"
            collapse.toolTip = value.collapseForcedByInactivePlayback ? "Resume playback to expand the player. Your saved player size is kept." : label
            collapse.setAccessibilityLabel(label)
            tint.collapsed = value.collapsed
            needsLayout = true
        }
        if !externallyAnimated {
            applyPresence(mode: value.lyricMode ? 1 : 0, collapsed: value.collapsed ? 1 : 0, hidden: value.hidden ? 1 : 0)
        }
    }

    /// Toolbar controls are direct card children, outside the retiring media
    /// body. They remain visible and hittable in compact/restore presentations.
    private func applyPresence(mode: Double, collapsed: Double, hidden: Double) {
        let header = 1 - LockModeTransitionMath.smoothstep(0, 0.42, hidden)
        let restore = LockModeTransitionMath.smoothstep(0.58, 1, hidden)
        let media = (1 - LockModeTransitionMath.smoothstep(0, 0.32, collapsed))
            * (1 - LockModeTransitionMath.smoothstep(0, 0.28, hidden))
        for view in [styleIcon, styleLabel, contextLabel, collapse!, hideButton!] {
            view.isHidden = header <= 0.001; view.alphaValue = header
        }
        collapse.alphaValue = header * (collapse.isEnabled ? 1:0.3)
        let styleNavigation = header * (1 - LockModeTransitionMath.smoothstep(0, 0.5, collapsed))
        let showsNavigation = presentation?.showsStylePicker == true && bounds.width >= 288
        for view in [previousStyle!, nextStyle!] {
            view.isHidden = !showsNavigation || styleNavigation <= 0.001; view.alphaValue = styleNavigation
        }
        let compactPresence = LockModeTransitionMath.smoothstep(0.65, 1, collapsed) * header
        compactPlay.isHidden = compactPresence <= 0.001
        compactPlay.alphaValue = compactPresence * (compactPlay.isEnabled ? 1 : 0.3)
        body.isHidden = media <= 0.001; body.alphaValue = media
        restoreButton.isHidden = restore <= 0.001; restoreButton.alphaValue = restore
        // Return stays reachable throughout immersive hide/collapse reversals.
        let modePresence = presentation?.lyricMode == true || mode > 0 ? 1 : 1 - hidden
        modeFooter.isHidden = modePresence <= 0.001; modeFooter.alphaValue = modePresence
        textModeButton.isHidden = false; textModeButton.alphaValue = 1
        // Expanded metadata retires with the media body; the compact source row
        // returns beneath its title after that body has cleared the small card.
        let compactSourceRoom = max(0, 24 - 60 * hidden)
        let sourcePresence = min(1, media + compactPresence * LockModeTransitionMath.smoothstep(12, 24, compactSourceRoom))
        lyricSourceButton.isHidden = sourcePresence <= 0.001; lyricSourceButton.alphaValue = sourcePresence
        tint.collapsed = collapsed > 0.5 || hidden > 0.5
        updateProgressAnimation()
    }

    func presentMotion(modeProgress: Double, collapsedProgress: Double, hiddenProgress: Double) {
        guard usesExternalMotion else { return }
        let mode = min(1, max(0, modeProgress)), collapsed = min(1, max(0, collapsedProgress))
        let hidden = min(1, max(0, hiddenProgress))
        externalMotion = (mode, collapsed, hidden)
        applyPresence(mode: mode, collapsed: collapsed, hidden: hidden)
        needsLayout = true
    }

    var writingControlDiagnostics: [String: Any] {
        let frame = textModeButton.convert(textModeButton.bounds, to: self)
        let available = !textModeButton.isHiddenOrHasHiddenAncestor && textModeButton.alphaValue > 0.01
            && bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame)
        return ["mode": textModeButton.mode.rawValue, "origin": presentation?.readingOrigin ?? "original",
                "status": presentation?.readingStatus ?? "", "pending": textModeButton.searching,
                "availableInLayout": available, "alpha": Double(textModeButton.alphaValue),
                "frame": ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height]]
    }

    private func toggleLyricSourceDetail() {
        guard presentation?.hidden != true, let summary = lyricSourceSummary else { return }
        showingLyricSourceDetail.toggle()
        if showingLyricSourceDetail {
            let light = presentation?.lyricMode == true && presentation?.lyricModePresentation.wallpaper == .whitePaint
            let accent = presentation?.theme.accent.blended(withFraction: light ? 0.78 : 0.28, of: .white) ?? .white
            lyricSourceDetail.update(summary, accent: accent)
            progress.cancelTracking()
        }
        applyLyricSourceDetailVisibility()
    }
    private func closeLyricSourceDetail() {
        guard showingLyricSourceDetail else { return }
        showingLyricSourceDetail = false; applyLyricSourceDetailVisibility()
    }
    private func applyLyricSourceDetailVisibility() {
        lyricSourceDetail.isHidden = !showingLyricSourceDetail
        lyricSourceButton.state = showingLyricSourceDetail ? .on : .off
        for view in [styleIcon, styleLabel, contextLabel, body, previousStyle!, nextStyle!, compactPlay!, collapse!, hideButton!,
                     restoreButton!, modeFooter!, textModeButton!, clockStyleButton!, lyricSourceButton!] {
            view.setAccessibilityHidden(showingLyricSourceDetail)
        }
        needsLayout = true
        updateProgressAnimation()
    }
    var lyricSourceControlDiagnostics: [String: Any] {
        ["provider": lyricSourceSummary?.provider ?? "", "accuracy": lyricSourceSummary?.accuracy ?? "",
         "detail": lyricSourceSummary?.detail ?? "", "detailsOpen": showingLyricSourceDetail,
         "available": !lyricSourceButton.isHiddenOrHasHiddenAncestor && lyricSourceButton.alphaValue > 0.01,
         "musicSource": lyricSourceButton.musicSource,
         "inlineText": lyricSourceButton.inlineText,
         "lineCount": lyricSourceButton.lineCount,
         "frame": [lyricSourceButton.frame.minX, lyricSourceButton.frame.minY, lyricSourceButton.frame.width, lyricSourceButton.frame.height]]
    }

    override func layout() {
        super.layout()
        glass.frame = bounds; tint.frame = bounds
        let motion = externalMotion
        let m = motion?.mode ?? (presentation?.lyricMode == true ? 1 : 0)
        let hidden = motion?.hidden ?? (presentation?.hidden == true ? 1 : 0)
        let collapsed = motion?.collapsed ?? (presentation?.collapsed == true ? 1 : 0)
        let h = bounds.height, width = bounds.width
        let logicalBodyHeight = motion.map { LockControlsGeometry.expandedSize.height + CGFloat(36 * $0.mode) } ?? bounds.height
        body.frame = NSRect(x: 0, y: h - logicalBodyHeight, width: width, height: logicalBodyHeight)
        if motion != nil {
            body.layer?.mask = bodyClip; bodyClip.frame = body.bounds
            bodyClip.path = CGPath(rect: NSRect(x: 0, y: logicalBodyHeight-h, width: width, height: h), transform: nil)
        } else { body.layer?.mask = nil }
        glass.layer?.cornerRadius = isShowingRestore ? 18 : 23
        tint.cornerRadius = isShowingRestore ? 18 : 23
        let ordinaryHeight = isShowingRestore ? LockControlsGeometry.restoreSize.height
            : (presentation?.collapsed == true ? LockControlsGeometry.collapsedSize.height : LockControlsGeometry.expandedSize.height)
        if presentation?.lyricMode != true && h <= ordinaryHeight + 0.01 { clockRowTransitionContext = false }
        let rowHeight = motion.map { CGFloat(36 * $0.mode) }
            ?? (clockRowTransitionContext ? min(36, max(0, h - ordinaryHeight)) : 0)
        var reveal = LockModeTransitionMath.smoothstep(28, 36, rowHeight)
        if motion != nil {
            // A retiring clock is hidden while its row passes the toolbar;
            // reveal it again only after the compact restore grid is clear.
            reveal *= min(1, max(0, 1 - LockModeTransitionMath.smoothstep(0, 0.25, hidden)
                + LockModeTransitionMath.smoothstep(0.9, 1, hidden)))
        }
        clockStyleButton.isHidden = reveal <= 0.001
        clockStyleButton.isEnabled = presentation?.lyricMode == true && reveal > 0.9
        clockStyleButton.alphaValue = reveal
        clockStyleButton.frame = NSRect(x: 12, y: h - 132 + CGFloat(60 * hidden),
            width: max(0, width - 24 - CGFloat(88 * hidden)), height: 28)

        // Header glyphs share 28-point hit targets on a 32-point rhythm.
        let headerY = h - 44
        func headerButton(_ slot: CGFloat) -> NSRect {
            NSRect(x: width - 44 - slot * 32, y: headerY, width: 28, height: 28)
        }
        hideButton.frame = headerButton(0); collapse.frame = headerButton(1)
        nextStyle.frame = headerButton(2); previousStyle.frame = headerButton(3)
        compactPlay.frame = headerButton(2)
        styleIcon.frame = NSRect(x: 16, y: h - 40, width: 20, height: 20)
        let navigationVisible = presentation?.showsStylePicker == true && collapsed < 0.5 && width >= 288
        let headerLimit = navigationVisible ? previousStyle.frame.minX : (collapsed >= 0.5 ? compactPlay.frame.minX : collapse.frame.minX)
        let labelWidth = max(0, headerLimit - 56)
        styleLabel.frame = NSRect(x: 48, y: h - 31, width: labelWidth, height: 16)
        contextLabel.frame = NSRect(x: 48, y: h - 45 + CGFloat(collapsed), width: labelWidth, height: 12)

        // The same toolbar anchors below the header in expanded and compact
        // cards. Restore uses a small two-column grid, never a clipped footer.
        let toolbarY = h - 96
        let normalWriting = NSRect(x: max(12, width - 88), y: toolbarY, width: min(76, max(0, width - 24)), height: 28)
        textModeButton.frame = NSRect(x: normalWriting.minX,
            y: toolbarY + CGFloat((60 - 36 * m) * hidden), width: normalWriting.width, height: 28)
        let modeWidth = max(28, width - 24 - normalWriting.width - 8)
        let modeTitle = presentation?.unlockedDisplayMode == true ? "Exit" : presentation?.lyricMode == true ? "Wallpaper" : "Lyric Mode"
        let iconMode = modeWidth < 80 && hidden < 0.5
        if modeFooter.title != (iconMode ? "" : modeTitle) { modeFooter.title = iconMode ? "" : modeTitle }
        modeFooter.imagePosition = iconMode ? .imageOnly : .imageLeading
        let normalMode = NSRect(x: 12, y: toolbarY, width: modeWidth, height: 28)
        let restoreMode = NSRect(x: width/2 + 6, y: h - 36, width: max(0, width/2 - 18), height: 28)
        modeFooter.frame = LockModeTransitionMath.frame(from: normalMode, to: restoreMode, progress: hidden)
        modeFooter.frame.origin.y = toolbarY + CGFloat(60 * hidden)
        if hidden > 0.99 && m > 0 {
            let returnPresence = LockModeTransitionMath.smoothstep(28, 36, rowHeight)
            modeFooter.alphaValue = returnPresence; modeFooter.isHidden = returnPresence <= 0.001
        }
        let restoreWidth = presentation?.lyricMode == true || m > 0 ? max(0, width/2 - 18) : max(0, width - 112)
        restoreButton.frame = NSRect(x: 12, y: h - 36, width: restoreWidth, height: 28)

        let bodyHeight = body.bounds.height, rowOffset = rowHeight
        art.frame = NSRect(x: 16, y: bodyHeight - 162 - rowOffset, width: 56, height: 56)
        titleLabel.frame = NSRect(x: 84, y: bodyHeight - 126 - rowOffset, width: max(0, width - 100), height: 20)
        artistLabel.frame = NSRect(x: 84, y: bodyHeight - 143 - rowOffset, width: max(0, width - 100), height: 16)
        let expandedSource = NSRect(x: 84, y: h - 168 - rowOffset, width: max(0, width - 100), height: 24)
        let compactSource = NSRect(x: 16, y: h - 68 + CGFloat(60 * hidden), width: max(0, width - 32),
            height: max(0, CGFloat(24 - 60 * hidden)))
        lyricSourceButton.frame = LockModeTransitionMath.frame(from: expandedSource, to: compactSource,
            progress: LockModeTransitionMath.smoothstep(0.32, 0.65, collapsed))
        lyricSourceButton.layoutSubtreeIfNeeded()
        progress.frame = NSRect(x: 16, y: 72, width: max(0, width - 32), height: 24)
        elapsedLabel.frame = NSRect(x: 16, y: 58, width: 80, height: 14)
        remainingLabel.frame = NSRect(x: width - 96, y: 58, width: 80, height: 14)
        for (index, item) in playback.enumerated() {
            let side: CGFloat = index == 2 ? 44 : 32
            let narrow = width < 256
            item.isHidden = narrow && (index == 1 || index == 3)
            let offset = narrow ? CGFloat(index - 2)/2 * min(64, (width-64)/2)
                                : CGFloat(index - 2) * 48
            let center = width/2 + offset
            item.frame = NSRect(x: center - side/2, y: 34 - side/2, width: side, height: side)
        }
        if showingLyricSourceDetail {
            lyricSourceDetail.frame = bounds
            lyricSourceDetail.layoutSubtreeIfNeeded()
        }
        if motion == nil { applyPresence(mode: m, collapsed: collapsed, hidden: hidden) }
    }

    private static func time(_ seconds: Double) -> String {
        let value = Int(max(0, seconds.isFinite ? seconds : 0)); return String(format: "%d:%02d", value / 60, value % 60)
    }
    /// Matches the Settings style gallery; no generic quote icon for the
    /// expressive styles, so the compact toolbar remains recognizable.
    static func styleSymbol(_ style: LyricVisualStyle) -> String {
        switch style {
        case .simple: return "text.alignleft"
        case .ship: return "text.aligncenter"
        case .fisheyeVisual: return "sparkles"
        case .visual, .sunflower: return "text.bubble"
        case .constellation: return "sparkle"
        case .spotlight: return "light.beacon.max"
        case .ribbon: return "wind"
        case .divideInk: return "paintbrush.pointed"
        case .sharks: return "triangle.lefthalf.filled"
        case .moonwalk: return "figure.dance"
        case .spiderVerse: return "burst"
        case .punkRocker: return "scissors"
        case .haikyuu: return "volleyball"
        case .blueLock: return "soccerball"
        case .shinobi: return "hurricane"
        case .alchemy: return "seal"
        default: return "textformat"
        }
    }
}

/// Player route, lyric provider and timing share one quiet metadata row. The
/// complete explanation opens in the existing card, never a separate badge.
@MainActor private final class LockLyricSourceRowButton: NSButton {
    private let clicked: () -> Void
    private var summary: LockLyricSourceSummary?
    private var accent = NSColor.white
    private let sourceLine = lockControlLabel(size: 10, weight: .medium)
    private let timingLine = lockControlLabel(size: 10, weight: .medium)
    private var hovered = false
    private var tracking: NSTrackingArea?
    private var layoutKey = ""
    private(set) var musicSource = ""
    private(set) var inlineText = ""
    private(set) var lineCount = 1
    private let rowFont = NSFont.systemFont(ofSize: 10, weight: .medium)
    init(clicked: @escaping () -> Void) {
        self.clicked = clicked; super.init(frame: .zero)
        isBordered = false; imagePosition = .noImage; title = ""; wantsLayer = true; layer?.masksToBounds = true
        target = self; action = #selector(activate)
        [sourceLine, timingLine].forEach { field in
            field.setAccessibilityElement(false); field.setAccessibilityHidden(true); addSubview(field)
        }
        setAccessibilityIdentifier("lyricSourceAccuracy")
    }
    required init?(coder: NSCoder) { nil }
    func update(_ value: LockLyricSourceSummary, musicSource: String, accent: NSColor) {
        guard summary != value || self.musicSource != musicSource || !self.accent.isEqual(accent) else { return }
        summary = value; self.accent = accent; self.musicSource = musicSource
        setAccessibilityLabel("Music: \(musicSource). Lyric source: \(value.provider). \(value.accuracy). Show details")
        setAccessibilityValue(musicSource + ". " + value.provider + ". " + value.accuracy)
        setAccessibilityHelp("Open lyric provider, timing and display details inside these controls.")
        toolTip = "\(musicSource) · Lyrics: \(value.provider) · \(value.accuracy). Click for details"
        layoutKey = ""; needsLayout = true; needsDisplay = true
    }
    @objc private func activate() { if isEnabled { clicked() } }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(convert(point, from: superview)) else { return nil }
        return self
    }
    private func textWidth(_ value: String) -> CGFloat { (value as NSString).size(withAttributes: [.font: rowFont]).width }
    private func fitting(_ value: String, width: CGFloat) -> String {
        guard width > textWidth("…") else { return "" }
        guard textWidth(value) > width else { return value }
        let letters = Array(value); var low = 0, high = letters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if textWidth(String(letters.prefix(middle)) + "…") <= width { low = middle } else { high = middle - 1 }
        }
        return String(letters.prefix(low)) + "…"
    }
    private func line(_ segments: [(String, NSColor)]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (text, color) in segments {
            result.append(NSAttributedString(string: text, attributes: [.font: rowFont, .foregroundColor: color]))
        }
        return result
    }
    override func layout() {
        super.layout()
        let key = "\(bounds.width)|\(bounds.height)"
        guard key != layoutKey, let summary else { return }; layoutKey = key
        let subdued = NSColor.white.withAlphaComponent(0.62), bright = NSColor.white.withAlphaComponent(0.88)
        let separator = " · ", width = max(0, bounds.width), textWidth = max(0, width - 4)
        let combined = musicSource + separator + summary.provider + separator + summary.compactAccuracy
        if self.textWidth(combined) <= textWidth {
            lineCount = 1; timingLine.isHidden = true
            sourceLine.frame = NSRect(x: 0, y: bounds.midY - 6, width: width, height: 12)
            sourceLine.attributedStringValue = line([(musicSource, subdued), (separator, subdued), (summary.provider, bright), (separator, subdued), (summary.compactAccuracy, accent)])
        } else {
            lineCount = 2; timingLine.isHidden = false
            sourceLine.frame = NSRect(x: 0, y: 0, width: width, height: 12)
            timingLine.frame = NSRect(x: 0, y: 12, width: width, height: 12)
            let provider = width < 160 ? summary.provider.components(separatedBy: " · ").first ?? summary.provider : summary.provider
            let providerText = fitting(provider, width: textWidth)
            let route = fitting(musicSource, width: textWidth - self.textWidth(providerText) - self.textWidth(separator))
            // On narrow cards keep the actual provider first. Only the route
            // may shorten; the timing category always has its own readable line.
            let segments: [(String, NSColor)] = route.isEmpty ? [(providerText, bright)] : width < 160
                ? [(providerText, bright), (separator, subdued), (route, subdued)]
                : [(route, subdued), (separator, subdued), (providerText, bright)]
            sourceLine.attributedStringValue = line(segments)
            timingLine.attributedStringValue = line([(summary.compactAccuracy, accent)])
        }
        inlineText = sourceLine.stringValue + (timingLine.isHidden ? "" : " · " + timingLine.stringValue)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard hovered || cell?.isHighlighted == true else { return }
        NSColor.white.withAlphaComponent(cell?.isHighlighted == true ? 0.09 : 0.045).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: -3, dy: 0), xRadius: 4, yRadius: 4).fill()
    }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        tracking = area; addTrackingArea(area); super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
}

/// An in-card detail sheet keeps the lock screen's existing window/Space and
/// hit region. Even the compact player can scroll the complete explanation.
@MainActor private final class LockLyricSourceDetailView: NSView {
    var close: (() -> Void)?
    private let provider = lockControlLabel(size: 12, weight: .semibold)
    private let accuracy = lockControlLabel(size: 10, weight: .medium)
    private let scroll = NSScrollView()
    private let explanation = NSTextView()
    private var closeButton: LockControlButton!
    private var accent = NSColor.white
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect); wantsLayer = true
        layer?.cornerRadius = 23; layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: 0.035, alpha: 1).cgColor
        layer?.borderWidth = 0.8
        closeButton = LockControlButton(symbol: "xmark", label: "Close lyric source details") { [weak self] in self?.close?() }
        closeButton.setAccessibilityIdentifier("closeLyricSourceDetails")
        provider.setAccessibilityIdentifier("lyricSourceDetailProvider")
        accuracy.setAccessibilityIdentifier("lyricSourceDetailAccuracy")
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        explanation.isEditable = false; explanation.isSelectable = false; explanation.drawsBackground = false
        explanation.font = .systemFont(ofSize: 11); explanation.textColor = NSColor.white.withAlphaComponent(0.83)
        explanation.textContainerInset = NSSize(width: 0, height: 3)
        explanation.textContainer?.lineFragmentPadding = 0
        explanation.isHorizontallyResizable = false; explanation.isVerticallyResizable = true
        explanation.autoresizingMask = [.width]; explanation.textContainer?.widthTracksTextView = true
        explanation.setAccessibilityIdentifier("lyricSourceDetailExplanation")
        explanation.setAccessibilityLabel("Lyric source and timing explanation")
        scroll.documentView = explanation
        [provider, accuracy, scroll, closeButton!].forEach(addSubview)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    func update(_ summary: LockLyricSourceSummary, accent: NSColor) {
        self.accent = accent; layer?.borderColor = accent.withAlphaComponent(0.34).cgColor
        provider.stringValue = summary.provider; provider.toolTip = summary.provider
        accuracy.stringValue = summary.accuracy; accuracy.textColor = accent
        explanation.string = summary.explanation
        explanation.setAccessibilityValue(summary.detail)
        closeButton.contentTintColor = accent
        scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView)
        needsLayout = true; needsDisplay = true
    }
    override func layout() {
        super.layout()
        closeButton.frame = NSRect(x: bounds.width - 40, y: bounds.height - 40, width: 28, height: 28)
        provider.frame = NSRect(x: 16, y: bounds.height - 31, width: max(0, bounds.width - 68), height: 17)
        accuracy.frame = NSRect(x: 16, y: bounds.height - 47, width: max(0, bounds.width - 68), height: 14)
        scroll.frame = NSRect(x: 16, y: 10, width: max(0, bounds.width - 32), height: max(0, bounds.height - 64))
        let width = max(1, scroll.contentSize.width)
        explanation.setFrameSize(NSSize(width: width, height: max(1, scroll.contentSize.height)))
        explanation.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        if let manager = explanation.layoutManager, let container = explanation.textContainer {
            manager.ensureLayout(for: container)
            explanation.setFrameSize(NSSize(width: width, height: max(scroll.contentSize.height, manager.usedRect(for: container).height + 6)))
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        accent.withAlphaComponent(0.19).setFill()
        NSRect(x: 16, y: bounds.height - 55, width: max(0, bounds.width - 32), height: 0.5).fill()
    }
}

/// A compact writing preference, with a non-colour-only state mark.  All
/// source/provenance explanation belongs to its tooltip and accessibility text.
@MainActor final class LockWritingModeButton: NSButton {
    private let clicked: () -> Void
    private var hovered = false
    private var tracking: NSTrackingArea?
    private var accent = NSColor.white
    private var presentationVisible = false
    private let searchArc = CAShapeLayer()
    private let feedbackRing = CAShapeLayer()
    private(set) var mode: LyricTextMode = .original
    private(set) var searching = false
    private(set) var feedbackCount = 0
    private(set) var selectionTransitionCount = 0
    private(set) var searchAnimationStarts = 0
    var searchAnimationRunning: Bool { searchArc.animation(forKey: "writingSearch") != nil }

    init(clicked: @escaping () -> Void) {
        self.clicked = clicked
        super.init(frame: .zero)
        isBordered = false; title = "Original"; image = nil
        font = .systemFont(ofSize: 10, weight: .semibold)
        wantsLayer = true
        layer?.addSublayer(searchArc); layer?.addSublayer(feedbackRing)
        searchArc.fillColor = NSColor.clear.cgColor; searchArc.lineWidth = 1.4
        searchArc.lineCap = .round; searchArc.isHidden = true
        feedbackRing.fillColor = NSColor.clear.cgColor; feedbackRing.lineWidth = 1.3; feedbackRing.opacity = 0
        target = self; action = #selector(activate)
        setAccessibilityIdentifier("toggleLyricTextMode")
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityDisplayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        update(mode: .original, origin: nil, status: nil, accent: .white, animated: false)
    }
    required init?(coder: NSCoder) { nil }

    func update(mode: LyricTextMode, origin: String?, status: String?, accent: NSColor, animated: Bool) {
        let changed = self.mode != mode
        let pending = mode == .romanized && (status?.hasPrefix("Searching") == true || status?.hasPrefix("Preparing") == true)
        let visualChanged = changed || searching != pending || !self.accent.isEqual(accent)
        self.mode = mode; self.accent = accent; searching = pending
        title = mode == .romanized ? "Latin" : "Original"
        state = mode == .romanized ? .on : .off
        let current = mode == .romanized ? "Romanized, Latin letters" : "Original script"
        let target = mode == .romanized ? "Original" : "Latin letters (Romanized)"
        let detail = origin == "local" ? "Locally converted" : origin == "source" ? "Supplied reading" : ""
        toolTip = "\(current). Switch lyrics to \(target)" + (detail.isEmpty ? "" : ". " + detail)
            + (status.flatMap { $0.isEmpty ? nil : $0 }.map { ". " + $0 } ?? "")
        setAccessibilityLabel("Lyrics: \(current). Switch to \(target)")
        setAccessibilityValue(mode.rawValue)
        if visualChanged { needsDisplay = true; needsLayout = true }
        if changed && animated && presentationVisible && window?.isVisible == true && window?.occlusionState.contains(.visible) == true
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            selectionTransitionCount += 1
            let transition = CATransition(); transition.type = .fade; transition.duration = 0.16
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer?.add(transition, forKey: "writingSelection")
        }
        updateSearchAnimation()
    }

    func setPresentationVisible(_ visible: Bool) {
        guard presentationVisible != visible else { return }
        presentationVisible = visible
        updateSearchAnimation()
    }
    @objc private func accessibilityDisplayOptionsChanged(_ notification: Notification) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            feedbackRing.removeAllAnimations(); layer?.removeAnimation(forKey: "writingSelection")
        }
        updateSearchAnimation()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged), name: NSWindow.willCloseNotification, object: window)
        }
        updateSearchAnimation()
    }
    @objc private func windowVisibilityChanged(_ notification: Notification) {
        if notification.name == NSWindow.willCloseNotification { presentationVisible = false }
        updateSearchAnimation()
    }
    override func viewDidHide() { super.viewDidHide(); updateSearchAnimation() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateSearchAnimation() }
    private func updateSearchAnimation() {
        let wasRunning = searchAnimationRunning
        let visible = presentationVisible && window?.isVisible == true
            && window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
        let run = searching && visible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin(); CATransaction.setDisableActions(true)
        searchArc.isHidden = !run
        CATransaction.commit()
        if run && !wasRunning {
            searchAnimationStarts += 1
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0; spin.toValue = 2 * Double.pi; spin.duration = 0.9; spin.repeatCount = .infinity
            searchArc.add(spin, forKey: "writingSearch")
        } else if !run { searchArc.removeAnimation(forKey: "writingSearch") }
        if !visible {
            feedbackRing.removeAllAnimations(); layer?.removeAnimation(forKey: "writingSelection")
        }
        if wasRunning != run { needsDisplay = true }
    }
    @objc private func activate() {
        guard isEnabled else { return }
        feedbackCount += 1
        if presentationVisible && window?.isVisible == true && window?.occlusionState.contains(.visible) == true
            && !isHiddenOrHasHiddenAncestor && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let feedback = CAKeyframeAnimation(keyPath: "opacity")
            feedback.values = [0, 0.95, 0]; feedback.keyTimes = [0, 0.28, 1]; feedback.duration = 0.28
            feedback.timingFunction = CAMediaTimingFunction(name: .easeOut)
            feedbackRing.add(feedback, forKey: "writingFeedback")
        }
        clicked()
    }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let indicator = NSRect(x: bounds.width - 18, y: bounds.midY - 4, width: 8, height: 8)
        searchArc.frame = indicator
        searchArc.path = CGPath(ellipseIn: CGRect(x: 1, y: 1, width: 6, height: 6), transform: nil)
        searchArc.strokeStart = 0.08; searchArc.strokeEnd = 0.76; searchArc.strokeColor = accent.cgColor
        feedbackRing.frame = bounds
        feedbackRing.path = CGPath(roundedRect: bounds.insetBy(dx: 0.8, dy: 0.8), cornerWidth: 10, cornerHeight: 10, transform: nil)
        feedbackRing.strokeColor = accent.cgColor
        CATransaction.commit()
    }
    override func draw(_ dirtyRect: NSRect) {
        let selected = mode == .romanized
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        let pressed = cell?.isHighlighted == true
        let fill = selected ? accent.withAlphaComponent(pressed ? 0.28 : hovered ? 0.22 : 0.15)
                            : NSColor.white.withAlphaComponent(pressed ? 0.14 : hovered ? 0.09 : 0.045)
        fill.setFill(); shape.fill()
        (selected ? accent.withAlphaComponent(0.58) : NSColor.white.withAlphaComponent(0.18)).setStroke()
        shape.lineWidth = 0.8; shape.stroke()
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(selected ? 0.97 : 0.72)]
        let size = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: 10, y: (bounds.height - size.height) / 2), withAttributes: attributes)
        if searching && !searchAnimationRunning {
            let center = NSPoint(x: bounds.width - 14, y: bounds.midY)
            let arc = NSBezierPath(); arc.appendArc(withCenter: center, radius: 3.5, startAngle: 35, endAngle: 295)
            accent.setStroke(); arc.lineWidth = 1.4; arc.lineCapStyle = .round; arc.stroke()
        } else if !searching {
            let center = NSPoint(x: bounds.width - 14, y: bounds.midY)
            if selected {
                accent.setFill(); NSBezierPath(ovalIn: NSRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9)).fill()
                let check = NSBezierPath(); check.move(to: NSPoint(x: center.x - 2, y: center.y))
                check.line(to: NSPoint(x: center.x - 0.5, y: center.y + 1.5)); check.line(to: NSPoint(x: center.x + 2.2, y: center.y - 1.8))
                NSColor(white: 0.04, alpha: 0.92).setStroke(); check.lineWidth = 1.2; check.lineCapStyle = .round; check.lineJoinStyle = .round; check.stroke()
            } else {
                NSColor.white.withAlphaComponent(0.36).setStroke()
                let ring = NSBezierPath(ovalIn: NSRect(x: center.x - 3.2, y: center.y - 3.2, width: 6.4, height: 6.4))
                ring.lineWidth = 1; ring.stroke()
            }
        }
    }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        tracking = area; addTrackingArea(area); super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
}

/// Labeled actions share a fixed glyph column. Native imageLeading spacing
/// otherwise changes with each symbol's intrinsic width (zoom, clock, return).
@MainActor private final class LockControlLabelCell: NSButtonCell {
    private var cachedSource: NSImage?
    private var cachedTint: NSColor?
    private var cachedSymbol: NSImage?

    override func imageRect(forBounds rect: NSRect) -> NSRect {
        guard imagePosition == .imageLeading else { return super.imageRect(forBounds: rect) }
        return NSRect(x: rect.minX + 4, y: rect.midY - 8, width: 16, height: 16)
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        guard imagePosition == .imageLeading else { return super.titleRect(forBounds: rect) }
        let textFont = attributedTitle.length > 0
            ? attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        let height = ("Ag" as NSString).size(withAttributes: [.font: textFont ?? font ?? NSFont.systemFont(ofSize: 11)]).height
        return NSRect(x: rect.minX + 26, y: rect.midY - height / 2,
                      width: max(0, rect.width - 30), height: height)
    }

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        guard imagePosition == .imageLeading, let button = controlView as? NSButton else {
            super.drawInterior(withFrame: cellFrame, in: controlView); return
        }
        let tint = button.contentTintColor ?? .white
        if cachedSource !== image || cachedTint?.isEqual(tint) != true {
            cachedSource = image; cachedTint = tint
            cachedSymbol = image?.withSymbolConfiguration(.init(paletteColors: [tint]))
            cachedSymbol?.isTemplate = false
        }
        if let symbol = cachedSymbol, symbol.size.width > 0, symbol.size.height > 0 {
            let slot = imageRect(forBounds: cellFrame)
            let scale = min(slot.width / symbol.size.width, slot.height / symbol.size.height)
            let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
            let frame = NSRect(x: slot.midX - size.width / 2, y: slot.midY - size.height / 2,
                               width: size.width, height: size.height)
            symbol.draw(in: frame, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.75 : 1,
                        respectFlipped: true, hints: nil)
        }
        let label = NSMutableAttributedString(attributedString: attributedTitle)
        if label.length > 0 {
            let range = NSRange(location: 0, length: label.length)
            if label.attribute(.font, at: 0, effectiveRange: nil) == nil {
                label.addAttribute(.font, value: font ?? NSFont.systemFont(ofSize: 11, weight: .medium), range: range)
            }
            let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
            paragraph.alignment = .left
            label.addAttribute(.paragraphStyle, value: paragraph, range: range)
            label.addAttribute(.foregroundColor, value: tint, range: range)
            label.draw(in: titleRect(forBounds: cellFrame))
        }
    }
}

@MainActor private final class LockControlButton: NSButton {
    private let clicked: () -> Void
    private var symbol = ""
    private var hovered = false
    private var tracking: NSTrackingArea?
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.3 } }
    init(symbol: String, label: String, clicked: @escaping () -> Void) {
        self.clicked = clicked; super.init(frame: .zero)
        cell = LockControlLabelCell(textCell: "")
        isBordered = false; contentTintColor = .white; imagePosition = .imageOnly
        wantsLayer = true; layer?.cornerRadius = 9
        target = self; action = #selector(activate)
        cell?.lineBreakMode = .byTruncatingTail
        toolTip = label; setAccessibilityLabel(label); setSymbol(symbol)
    }
    required init?(coder: NSCoder) { nil }
    func setSymbol(_ value: String) {
        guard symbol != value else { return }; symbol = value
        image = NSImage(systemSymbolName: value, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: value.contains("play") || value.contains("pause") ? 14 : 12, weight: .semibold))
    }
    @objc private func activate() { guard isEnabled else {return};clicked() }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        tracking = area; addTrackingArea(area); super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor }
    override func mouseExited(with event: NSEvent) { hovered = false; layer?.backgroundColor = NSColor.clear.cgColor }
}

@MainActor private final class LockControlsTint: NSView {
    var theme: LockControlsTheme? { didSet { needsDisplay = true } }
    var collapsed = false { didSet { if oldValue != collapsed { needsDisplay = true } } }
    var cornerRadius: CGFloat = 23 { didSet { if oldValue != cornerRadius { needsDisplay = true } } }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius, yRadius: cornerRadius)
        NSGraphicsContext.saveGraphicsState(); shape.addClip()
        NSColor(white: 0.025, alpha: 0.78).setFill(); bounds.fill()
        if let theme {
            NSGradient(starting: theme.accent.withAlphaComponent(0.16), ending: theme.secondary.withAlphaComponent(0.045))?.draw(in: bounds, angle: -30)
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.13).setStroke(); shape.lineWidth = 0.8; shape.stroke()
        if !collapsed {
            NSColor.white.withAlphaComponent(0.08).setFill()
            NSRect(x: 16, y: bounds.height - 61, width: max(0, bounds.width - 32), height: 0.5).fill()
        }
    }
}

@MainActor private final class LockControlsArtwork: NSView {
    /// Resolve/configure the vector symbol once, with an explicit light palette.
    /// A template image drawn directly otherwise inherits black in this context.
    private static let placeholder: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 24, weight: .medium)
            .applying(.init(paletteColors: [NSColor.white.withAlphaComponent(0.82)]))
        let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        symbol?.isTemplate = false
        return symbol
    }()
    var image: NSImage? { didSet { if oldValue !== image { needsDisplay = true } } }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).addClip()
        NSColor.white.withAlphaComponent(0.07).setFill(); bounds.fill()
        if let image { image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1) }
        else { Self.placeholder?.draw(in: bounds.insetBy(dx: 17, dy: 17), from: .zero, operation: .sourceOver, fraction: 1) }
        NSGraphicsContext.restoreGraphicsState()
    }
}

@MainActor final class LockControlsProgress: NSControl {
    var fraction = 0.0 { didSet { if oldValue != fraction { needsDisplay = true } } }
    var accent = NSColor.white { didSet { if !oldValue.isEqual(accent) { needsDisplay = true } } }
    var trackTint = NSColor.white.withAlphaComponent(0.14) { didSet { if !oldValue.isEqual(trackTint) { needsDisplay = true } } }
    var seek: ((Double) -> Void)?
    var preview: ((Double) -> Void)?
    private(set) var isDragging = false
    override var acceptsFirstResponder: Bool { false }
    override var needsPanelToBecomeKey: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { isEnabled }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true); setAccessibilityRole(.slider)
        setAccessibilityLabel("Playback position"); toolTip = "Click or drag to seek"
    }
    required init?(coder: NSCoder) { nil }
    func cancelTracking() { isDragging = false }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    private func fraction(for event: NSEvent) -> Double {
        min(1, max(0, convert(event.locationInWindow, from: nil).x / max(1, bounds.width)))
    }
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isDragging = true; fraction = fraction(for: event); preview?(fraction)
    }
    override func mouseDragged(with event: NSEvent) {
        guard isDragging, isEnabled else { return }
        fraction = fraction(for: event); preview?(fraction)
    }
    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        guard isEnabled else { return }
        fraction = fraction(for: event); seek?(fraction)
    }
    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: 0, y: bounds.midY - 2, width: bounds.width, height: 4)
        trackTint.setFill(); NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        accent.withAlphaComponent(isEnabled ? 0.9 : 0.3).setFill()
        let x = bounds.width * min(1, max(0, fraction))
        NSBezierPath(roundedRect: NSRect(x: 0, y: track.minY, width: x, height: track.height), xRadius: 2, yRadius: 2).fill()
        if isEnabled { NSBezierPath(ovalIn: NSRect(x: min(bounds.maxX - 4, max(4, x)) - 4, y: bounds.midY - 4, width: 8, height: 8)).fill() }
    }
}

@MainActor private func lockControlLabel(size: CGFloat, weight: NSFont.Weight, alpha: CGFloat = 1) -> NSTextField {
    let field = NSTextField(labelWithString: "")
    field.font = .systemFont(ofSize: size, weight: weight); field.textColor = .white.withAlphaComponent(alpha)
    field.lineBreakMode = .byTruncatingTail; field.maximumNumberOfLines = 1
    return field
}
