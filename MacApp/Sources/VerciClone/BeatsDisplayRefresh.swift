import AppKit
import QuartzCore

/// Rendering follows the physical display. Player/catalog polling is separate.
enum BeatsRefreshRatePolicy {
    static let minimumHighRefreshFPS = 120
    @MainActor static func hardwareMaximum(for view: NSView) -> Int {
        (view.window?.screen ?? NSScreen.main ?? NSScreen.screens.first)?.maximumFramesPerSecond ?? 60
    }
    static func framesPerSecond(hardwareMaximum: Int) -> Int {
        guard (1...1000).contains(hardwareMaximum) else { return 60 }
        guard hardwareMaximum > minimumHighRefreshFPS else { return hardwareMaximum }
        // Fixed-rate displays deliver divisors of their maximum. A120 ceiling
        // would turn a144/165Hz display into72/82.5Hz; choose the nearest native
        // divisor at or above120 instead (144,165,240/2,360/3...).
        let divisor = max(1, hardwareMaximum / minimumHighRefreshFPS)
        // Keep fractional native factors inside the CA range too:241/2 is
        //120.5Hz, so its integral preference/range ceiling must be121.
        return (hardwareMaximum + divisor - 1) / divisor
    }
    static func range(hardwareMaximum: Int) -> CAFrameRateRange {
        let target = Float(framesPerSecond(hardwareMaximum: hardwareMaximum))
        return CAFrameRateRange(minimum: min(Float(minimumHighRefreshFPS), target), maximum: target, preferred: target)
    }
}

/// A visible owner's display-linked clock. The weak relay breaks CADisplayLink's
/// target retention, so releasing the last owner also retires the native link.
/// NSScreen links also support our secure-space panels; a window screen-change
/// notification retargets the same clock when an ordinary window moves.
@MainActor final class BeatsDisplayFrameClock: NSObject {
    @MainActor private final class Relay: NSObject {
        weak var owner: BeatsDisplayFrameClock?
        @objc func frame(_ link: CADisplayLink) { owner?.frame(link) }
    }
    private weak var view: NSView?
    private weak var screenOverride: NSScreen?
    nonisolated(unsafe) private var nativeLink: CADisplayLink?
    private let relay = Relay()
    private let callback: @MainActor (BeatsDisplayFrameClock) -> Void
    nonisolated(unsafe) private(set) var isValid = true
    private var screenIdentity = ""
    private(set) var requestedFramesPerSecond = 60
    private(set) var hardwareMaximumFramesPerSecond = 60
    private(set) var deliveredFrames = 0
    private(set) var lastFrameTimestamp = 0.0
    private(set) var lastTargetTimestamp = 0.0
    private(set) var lastCallbackMilliseconds = 0.0
    private var recentIntervals: [Double] = []
    private var deliveredIntervals: [Double] = []
    private var callbackCosts: [Double] = []
    private var lastDeliveredUptime = 0.0
    var fireDate = Date() { didSet { synchronizePause() } }
    var isRunning: Bool { isValid && fireDate != .distantFuture && nativeLink?.isPaused == false }
    var diagnostics: [String: Any] {
        let intervals = recentIntervals.sorted()
        let median = intervals.isEmpty ? 0 : intervals[intervals.count / 2]
        return ["backend": "CADisplayLink", "requestedFPS": requestedFramesPerSecond,
            "hardwareMaximumFPS": hardwareMaximumFramesPerSecond, "deliveredFrames": deliveredFrames,
            "observedMedianIntervalMs": median * 1000, "observedMedianFPS": median > 0 ? 1 / median : 0,
            "lastCallbackMs": lastCallbackMilliseconds,
            "callbackP95Ms": callbackCosts.sorted().dropFirst(Int(Double(callbackCosts.count) * 0.95)).first ?? 0,
            "deliveredMedianIntervalMs": deliveredIntervals.sorted().dropFirst(deliveredIntervals.count / 2).first.map { $0 * 1000 } ?? 0,
            "deliveredMaxGapMs": (deliveredIntervals.max() ?? 0) * 1000, "running": isRunning]
    }
    init(view: NSView, paused: Bool = false, screenOverride: NSScreen? = nil, callback: @escaping @MainActor (BeatsDisplayFrameClock) -> Void) {
        self.view = view; self.screenOverride = screenOverride; self.callback = callback
        self.fireDate = paused ? .distantFuture : Date()
        super.init()
        relay.owner = self
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSWindow.didChangeScreenNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshDisplay()
    }
    deinit { invalidate(); NotificationCenter.default.removeObserver(self) }
    @objc private func screenChanged(_ note: Notification) {
        if note.name == NSApplication.didChangeScreenParametersNotification || (note.object as? NSWindow) === view?.window { refreshDisplay() }
    }
    func setScreenOverride(_ screen: NSScreen?) { screenOverride = screen; refreshDisplay() }
    func refreshDisplay() {
        guard isValid else { return }
        let screen = screenOverride ?? view?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let maximum = screen?.maximumFramesPerSecond ?? 60
        let identity = screen.map { String(describing: $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] ?? "") } ?? "none"
        guard nativeLink == nil || identity != screenIdentity || maximum != hardwareMaximumFramesPerSecond else { return }
        nativeLink?.invalidate(); nativeLink = nil
        lastFrameTimestamp = 0; lastDeliveredUptime = 0
        recentIntervals.removeAll(keepingCapacity: true); deliveredIntervals.removeAll(keepingCapacity: true); callbackCosts.removeAll(keepingCapacity: true)
        screenIdentity = identity; hardwareMaximumFramesPerSecond = maximum
        requestedFramesPerSecond = BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum: maximum)
        guard let screen else { return }
        let link = screen.displayLink(target: relay, selector: #selector(Relay.frame(_:)))
        link.preferredFrameRateRange = BeatsRefreshRatePolicy.range(hardwareMaximum: maximum)
        nativeLink = link
        link.add(to: .main, forMode: .common)
        synchronizePause()
    }
    private func synchronizePause() {
        nativeLink?.isPaused = !isValid || fireDate == .distantFuture
        if nativeLink?.isPaused == true { lastFrameTimestamp = 0; lastDeliveredUptime = 0; recentIntervals.removeAll(keepingCapacity: true); deliveredIntervals.removeAll(keepingCapacity: true); callbackCosts.removeAll(keepingCapacity: true) }
    }
    private func frame(_ link: CADisplayLink) {
        guard isValid, fireDate != .distantFuture else { return }
        if lastFrameTimestamp > 0 {
            let interval = link.timestamp - lastFrameTimestamp
            if interval > 0, interval < 0.5 {
                if recentIntervals.count == 120 { recentIntervals.removeFirst() }
                recentIntervals.append(interval)
            }
        }
        lastFrameTimestamp = link.timestamp; lastTargetTimestamp = link.targetTimestamp; deliveredFrames += 1
        let started = ProcessInfo.processInfo.systemUptime
        if lastDeliveredUptime > 0 {
            if deliveredIntervals.count == 120 { deliveredIntervals.removeFirst() }
            deliveredIntervals.append(started - lastDeliveredUptime)
        }
        lastDeliveredUptime = started
        callback(self)
        lastCallbackMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1000
        if callbackCosts.count == 120 { callbackCosts.removeFirst() }; callbackCosts.append(lastCallbackMilliseconds)
    }
    /// Explicit synchronous sample for isolated fixtures; it never creates a
    /// timer or changes the display's actual pacing/diagnostics.
    func fire() { guard isValid else { return }; callback(self) }
    nonisolated func invalidate() { isValid = false; nativeLink?.invalidate(); nativeLink = nil }
}

/// The real source timestamps stay immutable/COW. A reverse scan samples a
/// monotonic playback anchor on each visual frame, without refetching lyrics or
/// polling the music player faster. The legacy sample index retains its
/// trailing window for compatibility. Lyric presentation uses the sampled
/// position and exact source ends to distinguish inactive sentence rests.
enum BeatsWordFrameSampling {
    struct Sample: Equatable { var index: Int; var progress: Double; var position: Double }
    static func sample(starts: [Double], ends: [Double], wordCount: Int,
                       position: Double, sampledUptime: Double, rate: Double,
                       playing: Bool, at uptime: Double) -> Sample? {
        let age = uptime - sampledUptime
        guard wordCount > 0, starts.count == wordCount, ends.count == wordCount,
              sampledUptime > 0, age.isFinite, age >= 0, age < 4,
              position.isFinite, rate.isFinite, (0.1...16).contains(rate) else { return nil }
        let current = position + (playing ? age * rate : 0)
        // Preserve provider order, including interleaved duet/translation lines.
        // TimedLyrics.lines.flatMap is not necessarily globally sorted; this is
        // intentionally the same lastIndex policy as LiveLyricsPresentation.
        let index = starts.lastIndex { $0 <= current } ?? -1
        guard index >= 0, ends[index].isFinite, current < ends[index] + 0.75 else { return .init(index: -1, progress: 0, position: current) }
        return .init(index: index, progress: min(1, max(0, (current - starts[index]) / max(0.01, ends[index] - starts[index]))), position: current)
    }
}
