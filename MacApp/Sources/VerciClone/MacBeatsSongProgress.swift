import AppKit
import SwiftUI

/// One monotonic clock drives the fill and labels between source samples.
/// Seeking previews locally and commits one command when the drag ends.
@MainActor struct BeatsSongProgress: NSViewRepresentable {
    let model: LumnDashboardModel
    let accent: NSColor
    let control: (String) -> Void
    var visibilitySource: LiveLyricsPresentation? = nil
    func makeNSView(context: Context) -> BeatsSongProgressView { BeatsSongProgressView() }
    func updateNSView(_ view: BeatsSongProgressView, context: Context) {
        view.update(model, accent: accent, control: control, visibilitySource: visibilitySource)
    }
    static func dismantleNSView(_ view: BeatsSongProgressView, coordinator: ()) { view.suspend() }
}

@MainActor final class BeatsSongProgressView: NSView {
    let progress = LockControlsProgress()
    let elapsed = NSTextField(labelWithString: "0:00")
    let duration = NSTextField(labelWithString: "–:––")
    private var clock = LockPlaybackClock()
    private var timer: BeatsDisplayFrameClock?
    private var control: ((String) -> Void)?
    private weak var visibilitySource: LiveLyricsPresentation?
    private var identity = ""
    private var pendingSeek: (position: Double, uptime: TimeInterval)?
    private(set) var animationRunning = false
    private(set) var displayedPosition = 0.0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        [elapsed, duration].forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
            $0.textColor = .labelColor
            addSubview($0)
        }
        duration.alignment = .right
        progress.trackTint = .separatorColor
        progress.setAccessibilityLabel("Song progress")
        progress.preview = { [weak self] fraction in
            guard let self else { return }
            self.display(fraction * self.clock.duration)
        }
        progress.seek = { [weak self] fraction in
            guard let self, self.progress.isEnabled else { return }
            let target = min(1, max(0, fraction)) * self.clock.duration
            let now = ProcessInfo.processInfo.systemUptime
            self.pendingSeek = (target, now)
            self.clock.position = target; self.clock.sampledUptime = now
            self.display(target); self.control?("seek:\(target)")
        }
        addSubview(progress)
    }
    required init?(coder: NSCoder) { nil }

    func update(_ model: LumnDashboardModel, accent: NSColor, control: @escaping (String) -> Void, visibilitySource: LiveLyricsPresentation? = nil) {
        self.control = control
        self.visibilitySource = visibilitySource
        let nextIdentity = model.trackIdentifier ?? (model.title + "|" + model.artist + "|\(model.duration)")
        if nextIdentity != identity || !model.isConnected {
            progress.cancelTracking(); pendingSeek = nil; identity = nextIdentity
        }
        let total = model.duration.isFinite ? max(0, model.duration) : 0
        clock = LockPlaybackClock(position: model.position.isFinite ? max(0, model.position) : 0,
            duration: total, sampledUptime: model.sampledUptime,
            playbackRate: model.playbackRate.isFinite ? min(16, max(0.1, model.playbackRate)) : 1,
            playing: model.isConnected && !model.paused)
        if let pending = pendingSeek {
            let age = ProcessInfo.processInfo.systemUptime - pending.uptime
            if age >= 0, age < 0.65, abs(clock.position - pending.position) > 2 {
                clock.position = pending.position; clock.sampledUptime = pending.uptime
            } else { pendingSeek = nil }
        }
        progress.accent = accent
        progress.isEnabled = model.isConnected && total > 0
        if !progress.isDragging { display(clock.position(at: ProcessInfo.processInfo.systemUptime)) }
        updateClockVisibility()
    }
    override func layout() {
        super.layout()
        progress.frame = NSRect(x: 0, y: 16, width: bounds.width, height: 26)
        elapsed.frame = NSRect(x: 0, y: 0, width: 90, height: 16)
        duration.frame = NSRect(x: max(0, bounds.width - 90), y: 0, width: 90, height: 16)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        if let window {
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged), name: name, object: window)
            }
            NotificationCenter.default.addObserver(self, selector: #selector(sourceVisibilityChanged(_:)), name: LiveLyricsPresentation.previewVisibilityDidChange, object: nil)
        }
        updateClockVisibility()
    }
    override func viewDidHide() { super.viewDidHide(); updateClockVisibility() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateClockVisibility() }
    @objc private func visibilityChanged() { updateClockVisibility() }
    @objc private func sourceVisibilityChanged(_ note: Notification) {
        guard let visibilitySource, note.object as AnyObject? === visibilitySource else { return }
        updateClockVisibility()
    }
    private func updateClockVisibility() {
        let visible = window?.isVisible == true && window?.isMiniaturized != true && !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
            && visibilitySource?.allowsPreview(in: self) != false
        let animate = visible && clock.playing && progress.isEnabled
        if animate && timer == nil {
            self.timer = BeatsDisplayFrameClock(view: self) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
        } else if !animate {
            timer?.invalidate(); timer = nil
            // A paused track is still seekable. Its normal source heartbeats
            // must not cancel a drag before the user releases the scrubber.
            if !visible { progress.cancelTracking() }
        }
        animationRunning = animate
    }
    func tick(at uptime: TimeInterval? = nil) {
        guard !progress.isDragging else { return }
        display(clock.position(at: uptime ?? ProcessInfo.processInfo.systemUptime))
    }
    private func display(_ position: Double) {
        displayedPosition = position
        let elapsedText = Self.time(position), totalText = clock.duration > 0 ? Self.time(clock.duration) : "–:––"
        if elapsed.stringValue != elapsedText { elapsed.stringValue = elapsedText }
        if duration.stringValue != totalText { duration.stringValue = totalText }
        if !progress.isDragging { progress.fraction = clock.duration > 0 ? position / clock.duration : 0 }
        progress.setAccessibilityValue(clock.duration > 0 ? "\(Self.time(position)) of \(Self.time(clock.duration))" : "Unavailable")
    }
    func suspend() { timer?.invalidate(); timer = nil; animationRunning = false; progress.cancelTracking() }
    private static func time(_ value: Double) -> String {
        let seconds = Int(max(0, value.isFinite ? value : 0))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }
}
