import AppKit
import QuartzCore

/// Exact critically damped integration keeps one continuous position/velocity
/// across reversals and remains stable when a display misses a frame.
struct LockModeTransitionPhase {
    private(set) var value = 0.0
    private(set) var velocity = 0.0
    private(set) var target = 0.0
    private var sampledAt: TimeInterval?
    var running: Bool { abs(target - value) > 0.0004 || abs(velocity) > 0.004 }
    mutating func retarget(_ active: Bool, at time: TimeInterval, animated: Bool) {
        advance(to: time); target = active ? 1 : 0; sampledAt = time
        if !animated { value = target; velocity = 0 }
    }
    mutating func advance(to time: TimeInterval) {
        guard time.isFinite else { return }
        defer { sampledAt = time }
        guard let previous = sampledAt else { return }
        let elapsed = max(0, time - previous)
        guard elapsed > 0 else { return }
        let frequency = 12.0, displacement = value - target
        let coefficient = velocity + frequency * displacement, decay = exp(-frequency * elapsed)
        value = target + (displacement + coefficient * elapsed) * decay
        velocity = (velocity - frequency * coefficient * elapsed) * decay
        if value < 0 { value = 0; velocity = max(0, velocity) }
        if value > 1 { value = 1; velocity = min(0, velocity) }
        if !running { value = target; velocity = 0 }
    }
}

private struct LockModeRectSpring {
    private(set) var value = NSRect.zero
    private var target = NSRect.zero
    private var velocity = [CGFloat](repeating: 0, count: 4)
    private var sampledAt: TimeInterval?
    var running: Bool {
        let a = [value.minX,value.minY,value.width,value.height], b = [target.minX,target.minY,target.width,target.height]
        return zip(a,b).contains { abs($0-$1) > 0.015 } || velocity.contains { abs($0) > 0.15 }
    }
    mutating func retarget(_ rect: NSRect, at time: TimeInterval, animated: Bool) {
        advance(to: time)
        if sampledAt == nil || !animated { value = rect; velocity = [CGFloat](repeating: 0, count: 4) }
        target = rect; sampledAt = time
    }
    mutating func advance(to time: TimeInterval) {
        guard time.isFinite, let previous = sampledAt else { return }
        let elapsed = max(0, time - previous)
        sampledAt = time
        guard elapsed > 0 else { return }
        let frequency = 12.0, decay = exp(-frequency * elapsed)
        var a = [value.minX,value.minY,value.width,value.height]
        let b = [target.minX,target.minY,target.width,target.height]
        for index in 0..<4 {
            let displacement = Double(a[index]-b[index]), speed = Double(velocity[index])
            let coefficient = speed + frequency * displacement
            a[index] = b[index] + CGFloat((displacement + coefficient * elapsed) * decay)
            velocity[index] = CGFloat((speed - frequency * coefficient * elapsed) * decay)
        }
        value = NSRect(x:a[0],y:a[1],width:max(1,a[2]),height:max(1,a[3]))
        if !running { value = target; velocity = [CGFloat](repeating: 0, count: 4) }
    }
}

enum LockModeTransitionMath {
    static func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
        let phase = min(1, max(0, (value-lower) / max(0.0001,upper-lower)))
        return phase*phase*(3-2*phase)
    }
    static func frame(from: NSRect, to: NSRect, progress: Double) -> NSRect {
        let p = CGFloat(min(1,max(0,progress)))
        return NSRect(x:from.minX+(to.minX-from.minX)*p,y:from.minY+(to.minY-from.minY)*p,
            width:from.width+(to.width-from.width)*p,height:from.height+(to.height-from.height)*p)
    }
}

/// One fixed-resolution lyric canvas follows a logical viewport. No bitmap
/// handoff, endpoint frame write, or affine glyph magnification is involved.
/// The player card moves inside a fixed native window envelope, keeping window
/// server resizing out of the animation clock.
@MainActor final class LockModeSurfaceTransition {
    private let lyrics: NSView
    private let renderer: LyricRendererView
    private let mode: MacBeatsLyricModeView
    private weak var controlsHost: MacBeatsControlsHostingView?
    private weak var ordinaryBackdrop: NSView?
    private weak var light: NSView?
    private var timer: BeatsDisplayFrameClock?
    private var phase = LockModeTransitionPhase()
    private var controlsMode = LockModeTransitionPhase()
    private var controlsModeTarget = false
    private var lyricVisibility = LockModeTransitionPhase()
    private var lightVisibility = LockModeTransitionPhase()
    private var collapsePhase = LockModeTransitionPhase()
    private var hiddenPhase = LockModeTransitionPhase()
    private var card = LockModeRectSpring()
    private var immersiveViewport = LockModeRectSpring()
    private var immersiveViewportTarget:NSRect?
    private var compactViewport = false
    private var viewportCanvasSize = NSSize.zero
    private var ordinaryFrame = NSRect.zero
    private var preferredFocusFrame: NSRect?
    private var fullFrame = NSRect.zero
    private var targetMode = false, configured = false, controlsConfigured = false
    private var lyricsVisible = false, lightsVisible = false, reduceMotion = false, canAnimate = false
    private var hasPresentedLyrics = false, hasPresentedLights = false
    private var controlsTarget: NSRect?
    private var collapsedTarget = false, hiddenTarget = false
    private let automaticClock: Bool
    private(set) var liveCueIndex: Int?
    private(set) var sampledFrames = 0
    private(set) var maxSampleMilliseconds = 0.0
    private var maximumViewportMs = 0.0, maximumCardMs = 0.0, maximumBackdropMs = 0.0
    private var activeSamples: [Double] = []
    var phaseCostDiagnostics: [String:Double] {
        let ordered = activeSamples.sorted()
        return ["viewportMaxMs":maximumViewportMs,"cardMaxMs":maximumCardMs,"backdropMaxMs":maximumBackdropMs,
            "activeMeanMs":ordered.isEmpty ? 0 : ordered.reduce(0,+)/Double(ordered.count),
            "activeP95Ms":ordered.isEmpty ? 0 : ordered[min(ordered.count-1,Int(Double(ordered.count)*0.95))],
            "activeSamples":Double(ordered.count)]
    }
    var settled: (() -> Void)?
    var running: Bool { phase.running || controlsMode.running || card.running || immersiveViewport.running || collapsePhase.running || hiddenPhase.running || lyricVisibility.running || lightVisibility.running }
    var lyricsPresenting: Bool { lyricsVisible || lyricVisibility.value > 0 || lyricVisibility.running }
    var lightsPresenting: Bool { lightsVisible || lightVisibility.value > 0 || lightVisibility.running }
    var lyricOpacity: Double { lyricVisibility.value }
    var lightOpacity: Double { lightVisibility.value }
    var animationClockRunning: Bool { timer != nil }
    var progress: Double { phase.value }
    var visualFrame: NSRect { LockModeTransitionMath.frame(from:ordinaryFrame,to:compactViewport ? immersiveViewport.value:fullFrame,progress:phase.value) }
    var controlsVisualFrame: NSRect { card.value }
    var controlsModeProgress: Double { controlsMode.value }
    var controlsCollapsedProgress: Double { collapsePhase.value }
    var controlsHiddenProgress: Double { hiddenPhase.value }
    // Retained diagnostics explicitly report that the old snapshot bridge is gone.
    var retainedCaptureCount: Int { 0 }
    var captureCount: Int { 0 }
    var capturedCueIndex: Int? { nil }
    var captureDeadline: TimeInterval? { nil }
    var liveOpacity: Double { lyrics.alphaValue }
    var outgoingOpacity: Double { 0 }

    init(lyrics:NSView,renderer:LyricRendererView,mode:MacBeatsLyricModeView,host:NSView,
         controlsPanel:NSPanel? = nil,controlsHost:MacBeatsControlsHostingView? = nil,
         ordinaryBackdrop:NSView? = nil,light:NSView? = nil,automaticClock:Bool = true,iteration:Int = 5) {
        self.lyrics = lyrics; self.renderer = renderer; self.mode = mode
        self.controlsHost = controlsHost; self.ordinaryBackdrop = ordinaryBackdrop; self.light = light; self.automaticClock = automaticClock
    }

    @discardableResult
    func prepare(active:Bool,ordinaryFrame:NSRect,fullFrame:NSRect,preferredFocusFrame:NSRect? = nil,lyricsVisible:Bool,
                 displayScale:CGFloat,animated:Bool,lightsVisible:Bool = false,cueIndex:Int? = nil,words:[RenderedWord]? = nil,
                 animatesViewportChanges:Bool = false,
                 reduceMotion:Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                 at time:TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        phase.advance(to:time); lyricVisibility.advance(to:time); lightVisibility.advance(to:time)
        let changed = configured && targetMode != active
        self.ordinaryFrame = ordinaryFrame; self.fullFrame = fullFrame; self.preferredFocusFrame = preferredFocusFrame
        self.reduceMotion = reduceMotion; canAnimate = configured && animated && !reduceMotion
        let resized=viewportCanvasSize != lyrics.bounds.size
        if immersiveViewportTarget != fullFrame || !canAnimate && immersiveViewport.running || resized {
            immersiveViewport.retarget(fullFrame,at:time,animated:canAnimate && animatesViewportChanges && !resized && (active || targetMode))
            immersiveViewportTarget=fullFrame
        }
        viewportCanvasSize=lyrics.bounds.size;compactViewport=animatesViewportChanges
        if !configured || self.lyricsVisible != lyricsVisible || !canAnimate && lyricVisibility.running {
            lyricVisibility.retarget(lyricsVisible,at:time,animated:canAnimate && hasPresentedLyrics)
        }
        if !configured || self.lightsVisible != lightsVisible || !canAnimate && lightVisibility.running {
            lightVisibility.retarget(lightsVisible,at:time,animated:canAnimate && hasPresentedLights)
        }
        self.lyricsVisible = lyricsVisible; self.lightsVisible = lightsVisible
        hasPresentedLyrics = hasPresentedLyrics || lyricsVisible
        hasPresentedLights = hasPresentedLights || lightsVisible
        // A fading cue remains the same frozen cue until its presentation retires.
        if lyricsVisible { liveCueIndex = cueIndex }
        else if !lyricsPresenting { liveCueIndex = nil }
        targetMode = active
        if changed || !configured || !canAnimate && phase.running { phase.retarget(active,at:time,animated:canAnimate) }
        configured = true
        return changed
    }

    func configureControls(ordinary:NSRect,immersive:NSRect,collapsed:Bool = false,hidden:Bool = false,
                           modeSelected:Bool? = nil,at time:TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // Playback may fade the background while its Exit/Latin/clock controls
        // retain a readable two-row restore layout. Reuse the same finite clock.
        let selected = modeSelected ?? targetMode
        let target = selected ? immersive : ordinary
        let animated = controlsConfigured && canAnimate
        if !controlsConfigured || selected != controlsModeTarget || !animated && controlsMode.running {
            controlsMode.retarget(selected,at:time,animated:animated);controlsModeTarget = selected
        }
        if controlsTarget != target || !animated && card.running {
            card.retarget(target,at:time,animated:animated); controlsTarget = target
        }
        if !controlsConfigured || collapsedTarget != collapsed || !animated && collapsePhase.running {
            collapsePhase.retarget(collapsed,at:time,animated:animated)
        }
        if !controlsConfigured || hiddenTarget != hidden || !animated && hiddenPhase.running {
            hiddenPhase.retarget(hidden,at:time,animated:animated)
        }
        collapsedTarget = collapsed; hiddenTarget = hidden; controlsConfigured = true
    }

    func retainPresentedCue(_ index: Int?) { if !lyricsVisible { liveCueIndex = index } }
    func present(at time:TimeInterval = ProcessInfo.processInfo.systemUptime) {
        sample(at:time)
        if running && automaticClock && timer == nil {
            timer = BeatsDisplayFrameClock(view: renderer, screenOverride: renderer.renderingScreen) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.sample(at:ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    func sample(at time:TimeInterval) {
        let started = ProcessInfo.processInfo.systemUptime, wasRunning = running
        phase.advance(to:time); controlsMode.advance(to:time); card.advance(to:time); immersiveViewport.advance(to:time); collapsePhase.advance(to:time); hiddenPhase.advance(to:time)
        lyricVisibility.advance(to:time); lightVisibility.advance(to:time)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // The backing canvas never changes size. Native glyph/vector geometry
        // follows this viewport; raster sources retain the full projected size.
        let viewportStarted = ProcessInfo.processInfo.systemUptime
        let focus = phase.value > 0 ? LyricFocusReference(canvas:lyrics.bounds,ordinary:ordinaryFrame,preferred:preferredFocusFrame ?? ordinaryFrame,safe:compactViewport ? immersiveViewport.value:fullFrame,progress:phase.value) : nil
        renderer.setPresentationViewport(visualFrame,expandedContext:phase.value >= 0.5,focusReference:focus)
        maximumViewportMs = max(maximumViewportMs,(ProcessInfo.processInfo.systemUptime-viewportStarted)*1000)
        lyrics.layer?.setAffineTransform(.identity); lyrics.alphaValue = lyricVisibility.value
        light?.alphaValue = lightVisibility.value
        let cardStarted = ProcessInfo.processInfo.systemUptime
        if controlsConfigured {
            controlsHost?.present(cardFrame:card.value,modeProgress:controlsMode.value,
                collapsedProgress:collapsePhase.value,hiddenProgress:hiddenPhase.value)
        }
        maximumCardMs = max(maximumCardMs,(ProcessInfo.processInfo.systemUptime-cardStarted)*1000)
        ordinaryBackdrop?.alphaValue = (1-phase.value)*lyricVisibility.value
        let backdropStarted = ProcessInfo.processInfo.systemUptime
        mode.renderTransition(progress:phase.value,transitioning:phase.running,reduceMotion:reduceMotion)
        maximumBackdropMs = max(maximumBackdropMs,(ProcessInfo.processInfo.systemUptime-backdropStarted)*1000)
        CATransaction.commit()
        sampledFrames += 1
        let elapsed = (ProcessInfo.processInfo.systemUptime-started)*1000
        maxSampleMilliseconds = max(maxSampleMilliseconds,elapsed)
        if wasRunning || running {
            if activeSamples.count >= 240 { activeSamples.removeFirst() }
            activeSamples.append(elapsed)
        }
        if !lyricsPresenting { liveCueIndex = nil }
        if !running {
            timer?.invalidate(); timer = nil
            if wasRunning { settled?() }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        phase.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false)
        controlsMode.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false);controlsModeTarget = false
        lyricVisibility.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false)
        lightVisibility.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false)
        lyricsVisible = false; lightsVisible = false
        // An unconfigured desktop card has zero size. Reset its unsampled
        // spring instead of retargeting that zero rectangle, which the geometry
        // integrator would clamp to1pt and keep trying to reach forever.
        card = LockModeRectSpring()
        immersiveViewport=LockModeRectSpring();immersiveViewportTarget=nil;viewportCanvasSize = .zero;compactViewport=false
        collapsePhase.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false)
        hiddenPhase.retarget(false,at:ProcessInfo.processInfo.systemUptime,animated:false)
        configured = false; controlsConfigured = false; controlsTarget = nil
        renderer.setPresentationViewport(nil)
        lyrics.layer?.setAffineTransform(.identity); lyrics.alphaValue = lyricVisibility.value
        light?.alphaValue = lightVisibility.value
        mode.suspendTransition(); ordinaryBackdrop?.alphaValue = 1; liveCueIndex = nil
    }
}
