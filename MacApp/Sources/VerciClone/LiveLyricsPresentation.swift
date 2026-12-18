import AppKit

/// The studio reads the same in-memory timeline and clock as the overlays.
/// Updating this source does not invalidate the SwiftUI window every frame.
@MainActor final class LiveLyricsPresentation {
    static let previewVisibilityDidChange = Notification.Name("MacBeatsPreviewVisibilityDidChange")
    struct Frame {
        let trackID: String
        let words: [RenderedWord]
        let timing: [LyricWord]
        let position: Double
        let sampledAt: Double
        let playing: Bool
        var playbackRate: Double = 1
        let energy: Double
        let bass: Double
        let beat: Double
        var isUntimed = false
        var isMusicOnly = false

        func sample(at uptime: Double) -> LyricRenderState? {
            let age = uptime - sampledAt
            guard age.isFinite, age >= 0, age < 4, position.isFinite,
                  playbackRate.isFinite, (0.1...16).contains(playbackRate),
                  !words.isEmpty else { return nil }
            if isUntimed {
                return LyricRenderState(words: words, activeIndex: 0, progress: 0,
                    energy: 0, bass: 0, beat: 0, playbackTime: position,
                    playing: false, isUntimed: true)
            }
            if isMusicOnly {
                var state = LyricRenderState(words:LyricRenderState.musicRestWords,activeIndex:0,
                    energy:energy,bass:bass,beat:beat,playbackTime:position,playing:playing)
                state.isLyricRest = true
                return state
            }
            guard timing.count == words.count else { return nil }
            let position = position + (playing ? age * playbackRate : 0)
            let index = timing.lastIndex { $0.start <= position } ?? -1
            let state = LyricRenderState(words: words, activeIndex: max(0,index), progress: 0,
                energy: energy, bass: bass, beat: beat, playbackTime: position,
                playing: playing)
            return state.presentingTimedLyrics(at:position,anchor:index >= 0 ? index:nil,
                start:index >= 0 ? timing[index].start:0,end:index >= 0 ? timing[index].end:0)
        }
    }
    private(set) var frame: Frame?
    private(set) var ambient: AmbientRenderState?
    private(set) var ambientByDisplay: [String: AmbientRenderState] = [:]
    private var screenLocked = false
    private var opaqueScreenFrames: [CGRect] = []
    func update(_ frame: Frame?, ambient: AmbientRenderState?, ambientByDisplay: [String: AmbientRenderState] = [:]) {
        let samplingChanged = self.frame?.playing != frame?.playing || self.frame?.isUntimed != frame?.isUntimed
            || self.ambient?.playing != ambient?.playing
        self.frame = frame
        self.ambient = ambient
        self.ambientByDisplay = ambientByDisplay
        // Paused/empty previews need source/seek updates, not a120Hz sampler.
        // Active previews read this same source from their own display link.
        if samplingChanged || !animatesLyrics {
            NotificationCenter.default.post(name: Self.previewVisibilityDidChange, object: self)
        }
    }
    var animatesLyrics: Bool { frame?.playing == true && frame?.isUntimed != true }
    func setPreviewCoverage(locked: Bool, opaqueScreenFrames: [CGRect]) {
        let frames = opaqueScreenFrames.filter { !$0.isEmpty && [$0.minX, $0.minY, $0.width, $0.height].allSatisfy(\.isFinite) }
        guard screenLocked != locked || self.opaqueScreenFrames != frames else { return }
        screenLocked = locked; self.opaqueScreenFrames = frames
        NotificationCenter.default.post(name: Self.previewVisibilityDidChange, object: self)
    }
    func allowsPreview(in view: NSView) -> Bool {
        guard !screenLocked else { return false }
        guard let window = view.window else { return true }
        let visible = window.convertToScreen(view.convert(view.visibleRect, to: nil))
        // Be conservative for windows spanning displays: suspend only when a
        // complete visible preview lies beneath one known opaque canvas.
        return !opaqueScreenFrames.contains { $0.contains(visible) }
    }
    var hasLyrics: Bool { frame?.sample(at: ProcessInfo.processInfo.systemUptime) != nil }

    private static let demoWords = "let these little lights carry every word across the quiet room tonight hold that spark a little longer while the stars move gently into view let the next bright moment find its place and leave a glowing trail behind we can watch the silver threads unfold until the whole sky starts to sing".split(separator: " ").enumerated().map { RenderedWord(text: String($0.element), lineID: $0.offset / 5) }
    /// Explicit preview material only. Missing live lyrics never select this.
    static func demoState(elapsed: TimeInterval, playing: Bool) -> LyricRenderState {
        let wordTime = max(0, elapsed).truncatingRemainder(dividingBy: Double(demoWords.count) * 0.65)
        return LyricRenderState(words: demoWords, activeIndex: min(demoWords.count - 1, Int(wordTime / 0.65)),
            progress: (wordTime / 0.65).truncatingRemainder(dividingBy: 1), energy: 0.35, bass: 0.25,
            beat: max(0, sin(elapsed * 4)) * 0.3, playbackTime: elapsed, playing: playing)
    }
}
