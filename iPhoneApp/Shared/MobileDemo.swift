import Foundation
import MacBeatsCore

/// Original, authored test lyrics. No audio or commercial lyrics are bundled.
enum MobileDemo {
    static let track = MobileTrack(id: "demo:night-signal", title: "Night Signal",
        artist: "Mac Beats · original demo", album: "Interface studies", duration: 48, service: .demo)

    static let timeline: MobileLyricsTimeline = {
        let rows = [
            "Let the city find its rhythm",
            "Little sparks across the blue",
            "Every word becomes a window",
            "And the light comes dancing through",
            "星の光 we follow the sound",
            "Keep this moment moving slowly",
            "Draw a constellation in the air",
            "Till the night turns into morning"
        ]
        let lines = rows.enumerated().map { row, text in
            let tokens = text.split(separator: " ").map(String.init)
            let start = Double(row) * 6 + 0.4
            let step = 4.8 / Double(tokens.count)
            let words = tokens.enumerated().map { index, token in
                MobileLyricWord(text: token, start: start + Double(index) * step,
                    end: start + Double(index + 1) * step - 0.04)
            }
            return MobileLyricLine(words: words, start: start, end: start + 5.2, text: text)
        }
        return MobileLyricsTimeline(track: track, lines: lines,
            source: "Original demo · authored test cues, no audio", timingQuality: .sourceWords)
    }()
}
