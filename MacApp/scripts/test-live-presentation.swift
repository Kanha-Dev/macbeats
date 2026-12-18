import AppKit

@main
struct LivePresentationTests {
    @MainActor static func main() {
        let timing = [LyricWord(text: "current", start: 10, end: 11),
                      LyricWord(text: "track", start: 11, end: 13),
                      LyricWord(text: "words", start: 14, end: 15)]
        let words = timing.map { RenderedWord(text: $0.text) }
        func frame(position: Double = 10.25, sampledAt: Double = 100, playing: Bool = true,
                   trackID: String = "track-one") -> LiveLyricsPresentation.Frame {
            .init(trackID: trackID, words: words, timing: timing, position: position, sampledAt: sampledAt,
                  playing: playing, energy: playing ? 0.6 : 0, bass: playing ? 0.3 : 0, beat: playing ? 0.5 : 0)
        }
        func close(_ a: Double, _ b: Double) { precondition(abs(a - b) < 0.000001, "\(a) differs from \(b)") }
        let playing = frame()
        precondition(playing.sample(at: 99.999) == nil, "reversed monotonic time must fail closed")
        precondition(playing.sample(at: .infinity) == nil && playing.sample(at: .nan) == nil)
        let advanced = playing.sample(at: 100.5)!
        close(advanced.playbackTime, 10.75); close(advanced.progress, 0.75)
        precondition(advanced.activeIndex == 0 && advanced.playing)
        let next = playing.sample(at: 101)!
        close(next.playbackTime, 11.25); close(next.progress, 0.125)
        precondition(next.activeIndex == 1 && next.words == words)
        var doubleSpeed = playing
        doubleSpeed.playbackRate = 2
        let accelerated = doubleSpeed.sample(at: 100.5)!
        close(accelerated.playbackTime, 11.25); close(accelerated.progress, 0.125)
        precondition(accelerated.activeIndex == 1)
        var invalidRate = playing; invalidRate.playbackRate = 0
        precondition(invalidRate.sample(at: 100) == nil)

        let paused = frame(position: 11.5, sampledAt: 200, playing: false)
        for uptime in [200.0, 201, 203.999] {
            let value = paused.sample(at: uptime)!
            close(value.playbackTime, 11.5); close(value.progress, 0.25)
            precondition(value.activeIndex == 1 && !value.playing && value.energy == 0)
        }
        precondition(paused.sample(at: 204) == nil && playing.sample(at: 104) == nil, "four-second stale boundary must clear source")
        let seeked = frame(position: 14.2, sampledAt: 202)
        close(seeked.sample(at: 202)!.progress, 0.2)
        precondition(seeked.sample(at: 202)!.activeIndex == 2)
        let backwardsSeek = frame(position: 10.1, sampledAt: 203)
        close(backwardsSeek.sample(at: 203)!.progress, 0.1)
        precondition(backwardsSeek.sample(at: 203)!.activeIndex == 0)
        let gap = frame(position: 13.8, sampledAt: 250).sample(at: 250)!
        precondition(gap.activeIndex == 1 && gap.isCueEndHold && gap.hasPresentedCue && !gap.hasActiveCue && !gap.isLyricRest && gap.playing && gap.progress == 1,
            "studio previews keep the completed word's endpoint pose without extending the source cue")
        let afterFinal = frame(position: 17, sampledAt: 250).sample(at: 250)!
        precondition(afterFinal.words == LyricRenderState.musicRestWords && !afterFinal.isCueEndHold && !afterFinal.hasActiveCue,
            "two song-seconds after the final word ends, previews use music symbols")
        let otherWord = RenderedWord(text: "new recording")
        let other = LiveLyricsPresentation.Frame(trackID: "other-track", words: [otherWord],
            timing: [LyricWord(text: otherWord.text, start: 0, end: 2)], position: 0.5, sampledAt: 300,
            playing: true, energy: 0, bass: 0, beat: 0)
        precondition(other.trackID != playing.trackID)
        precondition(other.sample(at: 300)!.words == [otherWord], "new track cannot retain the former track's words")
        close(other.sample(at: 300)!.progress, 0.25)
        let mismatched = LiveLyricsPresentation.Frame(trackID: "bad", words: words, timing: [], position: 0,
            sampledAt: 100, playing: true, energy: 0, bass: 0, beat: 0)
        precondition(mismatched.sample(at: 100) == nil)
        let nativePlain = LiveLyricsPresentation.Frame(trackID: "native-plain", words: [RenderedWord(text: "夜のTokyoで踊ろう")],
            timing: [], position: 40, sampledAt: 100, playing: true, energy: 1, bass: 1, beat: 1, isUntimed: true)
        for time in [100.0, 101, 103.9] {
            let plain = nativePlain.sample(at: time)!
            precondition(plain.isUntimed && !plain.playing && plain.progress == 0 && plain.energy == 0)
            precondition(plain.words[0].text == "夜のTokyoで踊ろう" && plain.playbackTime == 40,
                "available native Japanese text must remain exact without an invented karaoke clock")
        }
        precondition(nativePlain.sample(at: 104) == nil)
        let empty = LiveLyricsPresentation.Frame(trackID: "missing", words: [], timing: [], position: 0,
            sampledAt: 100, playing: true, energy: 0, bass: 0, beat: 0)
        precondition(empty.sample(at: 100) == nil, "missing lyrics must never substitute demonstration words")
        let source = LiveLyricsPresentation()
        precondition(source.frame == nil && !source.hasLyrics)
        source.update(other, ambient: nil)
        precondition(source.frame?.trackID == "other-track")
        source.update(nil, ambient: nil)
        precondition(source.frame == nil && !source.hasLyrics)
        print("PASS live presentation: monotonic advance/reversal, 2x rate, paused clock, seeks/new track, exact stale boundary, missing/mismatched timeline has no demo fallback")
    }
}
