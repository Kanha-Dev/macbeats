import AppKit

@MainActor private final class ModePreviewFixtureWindow: NSWindow {
    override var isVisible: Bool { true }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

@main enum ModePreviewTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let source = LiveLyricsPresentation()
        let words = ["Original", "live", "words"].map { RenderedWord(text: $0) }
        func refresh() {
            source.update(.init(trackID: "mode-preview-fixture", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset), end: Double($0.offset + 1)) },
                position: 1.2, sampledAt: ProcessInfo.processInfo.systemUptime, playing: true, energy: 0, bass: 0, beat: 0), ambient: nil)
        }
        refresh()
        let preview = BeatsModePreviewView(source: source)
        let window = ModePreviewFixtureWindow(contentRect: NSRect(x: -10000, y: -10000, width: 800, height: 300),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = preview
        let appearance = LyricPresentationSettings(style: .visual, primary: .white, highlight: .systemPink, secondary: .systemPurple,
            fontName: "SF Pro", fontScale: 1, autoSync: false, darkBackdrop: false, opacity: 1, animationIntensity: 1)
        var changes: [NSPoint] = []
        preview.configure(presentation: .init(), theme: .init(style: .visual, primary: .white, accent: .systemPink, secondary: .systemPurple),
            artwork: nil, source: source, appearance: appearance, clockPositionChanged: { changes.append($0) })
        preview.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        let mode = descendants(preview).compactMap { $0 as? MacBeatsLyricModeView }.first!
        let renderer = descendants(preview).compactMap { $0 as? LyricRendererView }.first!
        let gpu = descendants(renderer).compactMap { $0 as? RuntimeMetalView }.first!
        precondition(preview.rendering && mode.active && mode.animationRunning)
        let clockForeground = mode.clockForegroundView
        precondition(clockForeground.superview === renderer.superview && renderer.superview?.subviews.last === clockForeground,
            "Settings preview keeps the actual clock above the complete lyric/art renderer")
        precondition(!clockForeground.isHidden && clockForeground.hitTest(.zero) == nil,
            "The native foreground is visible and click-through for clock dragging")
        precondition(preview.hitTest(NSPoint(x: preview.frame.midX, y: preview.frame.midY)) === preview,
            "native clock gestures must reach the preview rather than its click-through renderer children")
        precondition(renderer.bounds.size == preview.logicalDisplaySize && mode.bounds.size == preview.logicalDisplaySize)
        precondition(preview.bounds.insetBy(dx: -0.0001, dy: -0.0001).contains(preview.previewSceneFrame)
            && abs(preview.previewSceneFrame.height - 300) < 0.0001,
            "preview bounds \(preview.bounds), scene \(preview.previewSceneFrame)")
        let scale = preview.previewSceneFrame.width / preview.logicalDisplaySize.width
        precondition(abs(preview.clockFrameInPreview.width - mode.clockFrame.width * scale) < 0.0001,
            "the display-sized clock must scale with the whole scene instead of enlarging its font")
        precondition((renderer.qualityDiagnostics["composedWords"] as? Int ?? 0) > 0, "preview must render actual supplied words")
        preview.configure(presentation: .init(clockStyle: .alchemy, wallpaper: .whitePaint),
            theme: .init(style: .visual, primary: .white, accent: .systemPink, secondary: .systemPurple),
            artwork: nil, source: source, appearance: appearance, clockPositionChanged: { changes.append($0) })
        preview.layoutSubtreeIfNeeded()
        precondition(mode.resolvedClockStyle == .alchemy && mode.active,
            "visible preview must apply a new clock/wallpaper without requiring hide/show")
        func event(_ type: NSEvent.EventType, _ normalized: NSPoint) -> NSEvent {
            let frame = preview.previewSceneFrame
            let local = NSPoint(x: frame.minX + normalized.x * frame.width, y: frame.minY + normalized.y * frame.height)
            let location = preview.convert(local, to: nil)
            return NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        preview.mouseDown(with: event(.leftMouseDown, .init(x: 0.6, y: 0.5)))
        preview.mouseDragged(with: event(.leftMouseDragged, .init(x: 0.9, y: 0.92)))
        preview.mouseUp(with: event(.leftMouseUp, .init(x: 0.9, y: 0.92)))
        precondition(!changes.isEmpty)
        let actual = changes.last!
        precondition((0...1).contains(actual.x) && (0...1).contains(actual.y))
        precondition(abs(actual.x - mode.clockFrame.midX / preview.logicalDisplaySize.width) < 0.0001
            && abs(actual.y - mode.clockFrame.midY / preview.logicalDisplaySize.height) < 0.0001,
            "the callback must publish the actual clamped clock position")
        let logical = preview.logicalDisplaySize
        preview.setFrameSize(NSSize(width: 500, height: 220)); preview.layoutSubtreeIfNeeded()
        precondition(preview.logicalDisplaySize == logical && renderer.bounds.size == logical)
        precondition(preview.previewSceneFrame.width <= 500.0001 && preview.previewSceneFrame.height <= 220.0001)
        preview.isHidden = true
        precondition(!preview.rendering && !mode.active && !mode.animationRunning)
        precondition(clockForeground.isHidden && !mode.clockTickRunning,
            "Hidden Settings preview retires the detached clock foreground and its timer")
        precondition(gpu.isPaused, "hidden mode previews must stop the actual GPU animation clock")
        refresh(); preview.isHidden = false; preview.updateVisibility()
        precondition(preview.rendering && mode.active)
        precondition(!clockForeground.isHidden && mode.clockTickRunning,
            "Reopening the preview restores the same native clock foreground")
        source.update(nil, ambient: nil); preview.tick()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        precondition(gpu.isHidden && gpu.isPaused, "missing live source must not show generic or retained words")
        preview.stop(); precondition(!preview.rendering && !mode.active && !mode.animationRunning)
        precondition(clockForeground.isHidden && !mode.clockTickRunning,
            "Unmount leaves no detached clock content or timer")
        window.close()
        print("PASS mode preview: full-display logical geometry, scaled clock proportions, actual live words, native mouse safety-clamped callbacks, resize, hidden/unmount clock+drift+renderer suspension and no-demo clearing")
    }
    @MainActor static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
}
