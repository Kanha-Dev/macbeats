import Foundation

@main
struct BrowserLyricsTests {
    @MainActor static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mac-beats-browser-tests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        var wallTime = 1_000.0, uptime = 100.0
        let publisher = BrowserLyricsPublisher(directory: directory, now: { wallTime }, uptime: { uptime })
        let snapshotData = Data(#"{"protocolVersion":1,"source":"youtube-music-chrome","tabId":7,"mediaId":"test-track","title":"Test","artist":"Artist","album":null,"artworkURL":null,"pageURL":"https://music.youtube.com/watch?v=test-track","duration":100,"position":2,"playbackRate":1,"paused":false,"buffering":false,"isAdvertisement":false,"observedAt":100,"sequence":1,"event":"test","connected":true}"#.utf8)
        let snapshot = try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: snapshotData)
        let lyrics = TimedLyrics(lines: [LyricLine(words: [LyricWord(text: "hello", start: 1, end: 2)], start: 1, end: 2)],
                                 source: "Test provider", isWordSynced: true)
        func output() throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: Data(contentsOf: publisher.fileURL)) as! [String: Any]
        }
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: lyrics, status: "Ready", timingOffset: 0.25, style: "Constellation")
        let initial = try output()
        assert(initial["mediaId"] as? String == "test-track")
        assert(initial["mode"] as? String == "macBeats")
        assert(initial["sceneRefinement"] as? Int == 10)
        assert(initial["wordArtRefinement"] as? Int == 10)
        assert(initial["timing"] as? String == "word")
        assert(initial["timingOffset"] as? Double == 0.25)
        assert((initial["expiresAt"] as! Double) - (initial["createdAt"] as! Double) == 8)
        let before = try Data(contentsOf: publisher.fileURL)
        let counts = publisher.workCounts
        for _ in 0..<1_000 {
            publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: lyrics, status: "Ready", timingOffset: 0.25, style: "Constellation")
        }
        let unchanged = try Data(contentsOf: publisher.fileURL)
        assert(unchanged == before, "identical presentation ticks must not rewrite publication")
        assert(publisher.workCounts == counts, "unchanged ticks must not rebuild or serialize the timeline or envelope")
        uptime += 2; wallTime += 2
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: lyrics, status: "Ready", timingOffset: 0.25, style: "Constellation")
        let renewed = try output()
        assert(renewed["revision"] as? String == initial["revision"] as? String, "keepalive preserves revision")
        assert(renewed["createdAt"] as? Double == wallTime)
        assert(renewed["expiresAt"] as? Double == wallTime + 8)
        assert(publisher.workCounts.timelineBuilds == counts.timelineBuilds)
        assert(publisher.workCounts.semanticSerializations == counts.semanticSerializations)
        assert(publisher.workCounts.publicationSerializations == counts.publicationSerializations + 1)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: lyrics, status: "Ready", timingOffset: 0.25, style: "Constellation")
        let changed = try output()
        assert(changed["mode"] as? String == "default")
        assert(changed["revision"] as? String != initial["revision"] as? String)
        assert(publisher.workCounts.timelineBuilds == counts.timelineBuilds, "mode changes reuse timeline dictionaries")
        // A different immutable Array storage with identical contents must be
        // rechecked but preserve the semantic revision and avoid a new write.
        var copiedLines = lyrics.lines
        copiedLines.append(LyricLine(words: [], start: 4, end: 5)); copiedLines.removeLast()
        let replacement = TimedLyrics(lines: copiedLines, source: lyrics.source, isWordSynced: lyrics.isWordSynced)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: replacement, status: "Ready", timingOffset: 0.25, style: "Constellation")
        assert(publisher.workCounts.timelineBuilds == counts.timelineBuilds + 1)
        let identicalReplacement = try output()
        assert(identicalReplacement["revision"] as? String == changed["revision"] as? String)
        let revised = TimedLyrics(lines: [LyricLine(words: [LyricWord(text: "updated", start: 1, end: 3)], start: 1, end: 3)], source: "New source", isWordSynced: false)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Ready", timingOffset: 0.25, style: "Constellation")
        let revisedOutput = try output()
        assert(revisedOutput["source"] as? String == "New source")
        assert(revisedOutput["timing"] as? String == "estimated")
        assert(revisedOutput["revision"] as? String != changed["revision"] as? String)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Ready", sceneRefinement: -4)
        let lowScene = try output(); assert(lowScene["sceneRefinement"] as? Int == 1)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Ready", sceneRefinement: 99)
        let highScene = try output(); assert(highScene["sceneRefinement"] as? Int == 10)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Ready", wordArtRefinement: -1)
        let lowWordArt = try output(); assert(lowWordArt["wordArtRefinement"] as? Int == 1)
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Ready", wordArtRefinement: 11)
        let highWordArt = try output(); assert(highWordArt["wordArtRefinement"] as? Int == 10)
        let beforeEnvelopeChanges = publisher.workCounts.timelineBuilds
        for (status, offset, style) in [("Paused", 0.25, "Constellation"), ("Paused", 0.5, "Constellation"), ("Paused", 0.5, "Visual")] {
            publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: status, timingOffset: offset, style: style)
            let value = try output()
            assert(value["message"] as? String == status)
            assert(value["timingOffset"] as? Double == offset)
            assert(value["style"] as? String == style)
        }
        assert(publisher.workCounts.timelineBuilds == beforeEnvelopeChanges, "presentation changes never rebuild unchanged words")
        let native = TimedLyrics(lines: lyrics.lines, source: "YouTube Music · native line timing", isWordSynced: false)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: native, status: "Ready", style: "Simple",
            palette: ["#aabbcc", "#ddaaff", "#998877"])
        let nativeOutput = try output()
        assert(nativeOutput["timing"] as? String == "line", "native line cues must never claim word precision")
        assert(nativeOutput["palette"] as? [String] == ["#aabbcc", "#ddaaff", "#998877"])
        let segmented = TimedLyrics(lines: lyrics.lines, source: "YouTube Music · native line timing · estimated words", isWordSynced: false)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: segmented, status: "Ready")
        let segmentedOutput = try output()
        assert(segmentedOutput["timing"] as? String == "estimated", "native line attribution must not hide the word estimate status")
        let nativeWithWords = TimedLyrics(lines: lyrics.lines, source: "YouTube Music · native line timing + QQ word timing", isWordSynced: true)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: nativeWithWords, status: "Ready")
        let realWordOutput = try output()
        assert(realWordOutput["timing"] as? String == "word", "actual source words outrank native line attribution")
        let mixed = TimedLyrics(lines: [LyricLine(words: [
            LyricWord(text: "original", start: 1, end: 2, timing: .sourceWord),
            LyricWord(text: "phrase", start: 2.5, end: 3, timing: .estimated)
        ], start: 1, end: 3)], source: "Public TTML", isWordSynced: false)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: mixed, status: "Ready")
        let mixedOutput = try output()
        assert(mixedOutput["timing"] as? String == "mixed")
        assert(mixedOutput["sourceWordCount"] as? Int == 1 && mixedOutput["estimatedWordCount"] as? Int == 1)
        let mixedWords = ((mixedOutput["lines"] as! [[String: Any]])[0]["words"] as! [[String: Any]])
        assert(mixedWords[0]["timing"] as? String == "sourceWord" && mixedWords[1]["timing"] as? String == "estimated")
        let longWords = (0..<170).map { index in LyricWord(text: "word\(index)", start: Double(index), end: Double(index) + 0.5,
            timing: index == 1 ? .estimated : .sourceWord) }
        let longMixed = TimedLyrics(lines: [LyricLine(words: longWords, start: 0, end: 170)], source: "Long mixed fixture", isWordSynced: false)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: longMixed, status: "Ready")
        let longOutput = try output(), emitted = (longOutput["lines"] as! [[String: Any]])[0]["words"] as! [[String: Any]]
        assert(emitted.count == 160 && longOutput["sourceWordCount"] as? Int == 159 && longOutput["estimatedWordCount"] as? Int == 1,
            "Mixed browser counts describe the actual bounded output")
        let hugeLines: [LyricLine] = (0..<300).map { index in
            let start = Double(index) * 2
            let words: [LyricWord] = [
                LyricWord(text: "source", start: start, end: start + 0.5, timing: .sourceWord),
                LyricWord(text: "estimate", start: start + 1, end: start + 1.5, timing: .estimated)
            ]
            return LyricLine(words: words, start: start, end: start + 1.5, originalText: String(repeating: "x", count: 2000))
        }
        let hugeMixed = TimedLyrics(lines: hugeLines, source: "Oversize mixed fixture", isWordSynced: false)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: hugeMixed, status: "Ready")
        let hugeOutput = try output()
        assert(hugeOutput["status"] as? String == "unavailable" && hugeOutput["timing"] as? String == "none")
        assert(hugeOutput["sourceWordCount"] as? Int == 0 && hugeOutput["estimatedWordCount"] as? Int == 0 && (hugeOutput["lines"] as! [[String: Any]]).isEmpty,
            "Oversized mixed publication cannot retain false timing counts after clearing its body")
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: native, status: "Ready", style: "Simple")
        let nativeBuilds = publisher.workCounts.timelineBuilds
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: native, status: "Ready", style: "Cutout", palette: ["#ffffff"])
        assert(publisher.workCounts.timelineBuilds == nativeBuilds, "style/palette changes reuse immutable lyric data")
        let shippedRefinement = try output()
        assert(shippedRefinement["styleRefinement"] as? Int == 10, "Shipped style refinement is10 without changing the legacy design iteration")
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: native, status: "Ready", style: "Punk Rocker", styleRefinement: 3)
        let thirdRefinement = try output()
        assert(thirdRefinement["styleRefinement"] as? Int == 3)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: native, status: "Ready", style: "Punk Rocker", styleRefinement: 99)
        let boundedRefinement = try output()
        assert(boundedRefinement["styleRefinement"] as? Int == 10)
        assert(publisher.workCounts.timelineBuilds == nativeBuilds, "Style refinement invalidates presentation only")
        publisher.publish(mode: .default, snapshot: snapshot, lyrics: revised, status: "Paused", timingOffset: 0.5, style: "Visual")
        let buildsBeforeTrackChange = publisher.workCounts.timelineBuilds
        let otherSnapshotData = Data(String(data: snapshotData, encoding: .utf8)!.replacingOccurrences(of: "test-track", with: "other-track").utf8)
        let otherSnapshot = try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: otherSnapshotData)
        publisher.publish(mode: .default, snapshot: otherSnapshot, lyrics: revised, status: "Paused", timingOffset: 0.5, style: "Visual")
        let otherTrack = try output()
        assert(otherTrack["mediaId"] as? String == "other-track")
        assert(publisher.workCounts.timelineBuilds == buildsBeforeTrackChange)
        let original = ["青い風と Tokyo の朝", "", "「明日へ」走ろう、君と！"]
        let plain = TimedLyrics(lines: original.map { LyricLine(words: [], start: 0, end: 0, originalText: $0) }, source: "YouTube Music · Source: LyricFind", isWordSynced: false, isUntimed: true)
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: plain, status: "Native lyrics", style: "Naruto", designIteration: 3)
        let plainOutput = try output()
        assert(plainOutput["timing"] as? String == "untimed" && plainOutput["status"] as? String == "ready")
        assert(plainOutput["designIteration"] as? Int == 3)
        let plainLines = plainOutput["lines"] as! [[String: Any]]
        assert(plainLines.map { $0["text"] as! String } == original)
        assert(plainLines.allSatisfy { ($0["words"] as! [Any]).isEmpty && ($0["start"] as! Double) == 0 && ($0["end"] as! Double) == 0 })
        let readingBuilds = publisher.workCounts.timelineBuilds
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: plain, status: "Ready",
            textMode: "romanized", readingOrigin: "local", readingStatus: "Locally converted; pronunciation can vary.")
        let localReading = try output()
        assert(localReading["textMode"] as? String == "romanized" && localReading["readingOrigin"] as? String == "local")
        assert(localReading["readingStatus"] as? String == "Locally converted; pronunciation can vary.")
        assert(localReading["timing"] as? String == "untimed", "Writing metadata cannot turn text-only lyrics into timed lyrics")
        publisher.publish(mode: .macBeats, snapshot: snapshot, lyrics: plain, status: "Ready",
            textMode: "romanized", readingOrigin: "source", readingStatus: "Supplied reading")
        let suppliedReading = try output()
        assert(suppliedReading["readingOrigin"] as? String == "source" && suppliedReading["revision"] as? String != localReading["revision"] as? String)
        assert(publisher.workCounts.timelineBuilds == readingBuilds, "Reading metadata updates reuse the immutable timeline")
        publisher.publish(mode: .macBeats, snapshot: nil, lyrics: nil, status: "Waiting")
        let empty = try output()
        assert(empty["mediaId"] is NSNull)
        assert(empty["status"] as? String == "waiting")
        assert((empty["lines"] as? [Any])?.isEmpty == true)
        let preference: [String: Any] = ["id": "request-one", "mode": "default", "style": "Simple", "textMode": "romanized", "createdAt": Date().timeIntervalSince1970, "tabId": 7]
        try JSONSerialization.data(withJSONObject: preference).write(to: publisher.preferenceURL, options: [.atomic])
        assert(publisher.readPreference()?.mode == .default)
        assert(publisher.readPreference()?.style == "Simple")
        assert(publisher.readPreference()?.textMode == "romanized")
        assert(publisher.readPreference(after: "request-one") == nil)
        for invalid in [["mode": "other"], ["createdAt": Date().timeIntervalSince1970 - 11], ["textMode": "english-translation"]] {
            let value = preference.merging(invalid) { _, new in new }
            try JSONSerialization.data(withJSONObject: value).write(to: publisher.preferenceURL, options: [.atomic])
            assert(publisher.readPreference() == nil)
        }
        print("PASS browser publication: 1,000 unchanged ticks do zero encoding; keepalive reuses timeline/revision; timeline and presentation invalidation; preference expiry")
    }
}
