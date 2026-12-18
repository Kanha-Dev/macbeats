import AppKit

@MainActor private final class PreviewClockFixtureWindow: NSWindow {
    var reportedVisible = true
    override var isVisible: Bool { reportedVisible }
}
@MainActor private final class PreviewClockCounter { var ticks = 0; var activations: [Bool] = [] }
/// Reporting visibility without putting the view in a window deliberately
/// reaches deinit without the usual remove-from-window/dismantle stop calls.
@MainActor private final class DetachedClockPreview: BeatsVisiblePreview {
    private let fixtureWindow: PreviewClockFixtureWindow
    private let counter: PreviewClockCounter
    private var source: LiveLyricsPresentation?
    override var window: NSWindow? { fixtureWindow }
    override var visibleRect: NSRect { bounds }
    override var visibilitySource: LiveLyricsPresentation? { source }
    override var needsSamplingClock: Bool { source?.animatesLyrics ?? true }
    init(window: PreviewClockFixtureWindow, counter: PreviewClockCounter, source: LiveLyricsPresentation? = nil) {
        fixtureWindow = window; self.counter = counter; self.source = source
        super.init(frame: .init(x: 0, y: 0, width: 200, height: 100))
    }
    required init?(coder: NSCoder) { nil }
    override func tick() { counter.ticks += 1 }
    override func setRendering(_ enabled: Bool) { counter.activations.append(enabled) }
}

@main enum PreviewClockLifecycleTests {
    @MainActor static func main() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let window = PreviewClockFixtureWindow(contentRect: .init(x: -10000, y: -10000, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        defer { window.reportedVisible = false; window.close() }
        let counter = PreviewClockCounter()
        weak var weakOrphan: DetachedClockPreview?
        let capturedBeatsDisplayFrameClock: BeatsDisplayFrameClock = autoreleasepool {
            let orphan = DetachedClockPreview(window: window, counter: counter)
            weakOrphan = orphan; orphan.updateVisibility()
            let ticker = clock(of: orphan)
            precondition(ticker.isValid && orphan.samplingClockRunning && orphan.rendering)
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            precondition(counter.ticks > 1, "The positive-control sampling clock must really fire")
            return ticker
        }
        precondition(weakOrphan == nil, "The weak timer callback must not retain the preview")
        if CommandLine.arguments.contains("--expect-orphan") {
            precondition(capturedBeatsDisplayFrameClock.isValid, "The baseline must reproduce the orphaned repeating timer")
            capturedBeatsDisplayFrameClock.invalidate()
            print("PASS negative control: preview released beyond normal stop path while captured RunLoop timer remained valid")
        } else {
            precondition(!capturedBeatsDisplayFrameClock.isValid, "Deallocation must invalidate the actual retained RunLoop timer")
        }

        var regular: DetachedClockPreview? = .init(window: window, counter: counter)
        regular!.updateVisibility(); let first = clock(of: regular!)
        window.reportedVisible = false; regular!.updateVisibility()
        precondition(!first.isValid && !regular!.samplingClockRunning && !regular!.rendering)
        window.reportedVisible = true; regular!.updateVisibility(); let resumed = clock(of: regular!)
        precondition(resumed !== first && resumed.isValid && regular!.rendering)
        regular!.stop(); precondition(!resumed.isValid && !regular!.samplingClockRunning)
        regular!.updateVisibility(); let closing = clock(of: regular!)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
        precondition(!closing.isValid && !regular!.samplingClockRunning && !regular!.rendering)
        regular = nil
        let ticks = counter.ticks
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        precondition(counter.ticks == ticks && !capturedBeatsDisplayFrameClock.isValid && !first.isValid && !resumed.isValid && !closing.isValid)
        window.reportedVisible = true
        let source = LiveLyricsPresentation(), sourceCounter = PreviewClockCounter()
        let now = ProcessInfo.processInfo.systemUptime
        @MainActor func cue(_ position: Double, playing: Bool) -> LiveLyricsPresentation.Frame {
            .init(trackID: "preview-source", words: [RenderedWord(text: "first"), RenderedWord(text: "second")],
                  timing: [.init(text: "first", start: 0, end: 30), .init(text: "second", start: 30, end: 60)],
                  position: position, sampledAt: now, playing: playing, energy: 0, bass: 0, beat: 0)
        }
        source.update(cue(1, playing: true), ambient: nil)
        let preview = DetachedClockPreview(window: window, counter: sourceCounter, source: source)
        preview.updateVisibility(); let active = clock(of: preview)
        precondition(preview.rendering && active.isValid)
        source.update(cue(1, playing: false), ambient: nil)
        precondition(preview.rendering && !preview.samplingClockRunning && !active.isValid,
                     "Paused content stays visible without a display sampler")
        let pausedTicks = sourceCounter.ticks
        source.update(cue(35, playing: false), ambient: nil)
        precondition(sourceCounter.ticks == pausedTicks + 1 && !preview.samplingClockRunning,
                     "An external paused seek refreshes once without waking a display clock")
        source.update(cue(35, playing: true), ambient: nil)
        precondition(preview.rendering && preview.samplingClockRunning)
        source.setPreviewCoverage(locked: true, opaqueScreenFrames: [])
        precondition(!preview.rendering && !preview.samplingClockRunning, "A locked Mac suspends the Studio preview")
        source.setPreviewCoverage(locked: false, opaqueScreenFrames: [])
        precondition(preview.rendering && preview.samplingClockRunning, "Unlocking restores the actual preview clock")
        let screenRect = window.convertToScreen(preview.convert(preview.visibleRect, to: nil))
        source.setPreviewCoverage(locked: false, opaqueScreenFrames: [screenRect.insetBy(dx: -10, dy: -10)])
        precondition(!preview.rendering && !preview.samplingClockRunning, "A fully opaque manual scene suspends its covered preview")
        source.setPreviewCoverage(locked: false, opaqueScreenFrames: [screenRect.offsetBy(dx: 2000, dy: 0)])
        precondition(preview.rendering && preview.samplingClockRunning, "Another monitor's mode keeps this preview running")
        source.setPreviewCoverage(locked: false, opaqueScreenFrames: [screenRect.insetBy(dx: 20, dy: 0)])
        precondition(preview.rendering && preview.samplingClockRunning, "Partially visible preview remains live")
        source.setPreviewCoverage(locked: false, opaqueScreenFrames: [])
        let otherSource = LiveLyricsPresentation()
        otherSource.setPreviewCoverage(locked: true, opaqueScreenFrames: [])
        precondition(preview.rendering && preview.samplingClockRunning, "Other source instances cannot stop this preview")
        var textOnly = cue(35, playing: true); textOnly.isUntimed = true
        source.update(textOnly, ambient: nil)
        precondition(preview.rendering && !preview.samplingClockRunning, "Text-only lyrics need no karaoke sampler")
        source.update(cue(35, playing: true), ambient: nil)
        precondition(preview.samplingClockRunning, "A timed timeline resumes after text-only content")
        source.update(nil, ambient: nil)
        precondition(!preview.samplingClockRunning && preview.rendering, "An empty source releases its sampling clock")
        preview.stop()
        source.update(cue(35, playing: true), ambient: nil)
        precondition(!preview.rendering && !preview.samplingClockRunning, "An owner-stopped preview cannot be restarted by a source event")
        window.reportedVisible = false
        precondition(NSApp.windows.allSatisfy { !$0.isVisible })
        print("PASS preview clock lifecycle: real sampling, deallocation, hidden/closed stop, paused seek, resume, locked/opaque coverage, other monitor and partial visibility, unrelated sources, timed/text-only changes and quiet idle; no presented window or production preferences")
    }
    /// A retained handle lets the regression observe the actual display-linked clock
    /// validity after its owner is gone, instead of asserting a source pattern.
    @MainActor static func clock(of preview: BeatsVisiblePreview) -> BeatsDisplayFrameClock {
        var mirror: Mirror? = Mirror(reflecting: preview)
        while let current = mirror {
            if let value = current.children.first(where: { $0.label == "timer" })?.value as? BeatsDisplayFrameClock { return value }
            mirror = current.superclassMirror
        }
        preconditionFailure("The preview did not create its actual sampling timer")
    }
}
