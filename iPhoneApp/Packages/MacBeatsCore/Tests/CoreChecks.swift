import Foundation

/// Standalone runner: Command Line Tools do not bundle XCTest/Swift Testing.
@main struct MobileCoreChecks {
    static func main() throws {
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            checks += 1
            if !condition() { fatalError(message) }
        }
        func near(_ actual: Double?, _ expected: Double, _ message: String) {
            expect(actual.map { abs($0 - expected) < 0.000_001 } ?? false, message)
        }
        let track = MobileTrack(id: "original-lanterns", title: "Lantern Road", artist: "Fixture Performer",
                                duration: 20, service: .demo)
        let time = Date(timeIntervalSince1970: 1_000), sessionID = UUID()
        func sample(position: Double = 1, rate: Double = 1, playing: Bool = true,
                    id: UUID = sessionID, sequence: UInt64 = 0, recording: MobileTrack? = nil,
                    date: Date = Date(timeIntervalSince1970: 1_000), uptime: Double = 100) -> MobilePlaybackState {
            MobilePlaybackState(track: recording ?? track, position: position, sampledAt: date, rate: rate,
                isPlaying: playing, sessionID: id, sequence: sequence, receivedAt: date, receivedUptime: uptime)
        }
        let advancing = sample()
        near(advancing.interpolatedPosition(at: time.addingTimeInterval(0.5), uptime: 100.5), 1.5, "Monotonic playback interpolation")
        near(sample(rate: 2).interpolatedPosition(at: time.addingTimeInterval(0.5), uptime: 100.5), 2, "Playback rate applied once")
        near(sample(playing: false).interpolatedPosition(at: time.addingTimeInterval(3), uptime: 103), 1, "Pause freezes position")
        near(sample(position: 19).interpolatedPosition(at: time.addingTimeInterval(2), uptime: 102), 20, "Recording duration clamps end")
        expect(advancing.interpolatedPosition(at: time.addingTimeInterval(4), uptime: 104) == nil, "Stale sample rejected at boundary")
        expect(advancing.interpolatedPosition(at: time.addingTimeInterval(60), uptime: 100.2) == nil, "Sleep/wall-time freshness veto")
        expect(advancing.interpolatedPosition(at: time.addingTimeInterval(-2), uptime: 100.2) == nil, "Backward clock jump rejected")
        expect(advancing.interpolatedPosition(at: time, uptime: 99) == nil, "Previous-boot monotonic rejected")
        expect(sample(position: .nan).interpolatedPosition(at: time, uptime: 100) == nil, "NaN rejected")
        expect(sample(position: -1).interpolatedPosition(at: time, uptime: 100) == nil, "Negative position rejected")
        expect(sample(rate: .infinity).interpolatedPosition(at: time, uptime: 100) == nil, "Invalid rate rejected")
        let transit = MobilePlaybackState(track: track, position: 1, sampledAt: time, isPlaying: true,
            sessionID: sessionID, receivedAt: time.addingTimeInterval(0.3), receivedUptime: 100)
        near(transit.interpolatedPosition(at: time.addingTimeInterval(0.5), uptime: 100.2), 1.5, "Transit age included without wall-time advancing")

        let lrcText = "[00:01.000]Lanterns glow\n[00:03.000]Home again\n[00:05.000]"
        let lrc = try MobileLyricEngine.parseImport(data: Data(lrcText.utf8), format: "lrc", for: track)
        expect(lrc.trackID == track.id && lrc.track.service == .demo, "Timeline recording and service binding")
        expect(lrc.timingQuality == .estimatedWords && lrc.lines.flatMap(\.words).allSatisfy(\.isEstimated), "Line LRC never claims source words")
        expect(lrc.lines.map(\.text) == ["Lanterns glow", "Home again"], "Original line text retained")
        expect(lrc.activeLineIndex(at: 1) == 0 && lrc.activeLineIndex(at: 3) == 1, "Actual line boundaries")
        expect(lrc.activeLineIndex(at: 0) == nil && lrc.activeLineIndex(at: 5) == nil, "No fabricated highlights in gaps")
        expect(lrc.activeWordIndex(in: 10, at: 2) == nil, "Word lookup rejects invalid line")
        let yrcText = "[1000,2000](1000,500,0)Lanterns (2000,800,0)glow\n[4000,2000](4000,500,0)Home (5000,800,0)again"
        let yrc = try MobileLyricEngine.parseImport(data: Data(yrcText.utf8), format: "yrc", for: track)
        expect(yrc.timingQuality == .sourceWords && yrc.lines.flatMap(\.words).allSatisfy { !$0.isEstimated }, "Authored YRC cues preserved")
        near(yrc.lines[0].words[1].start, 2, "Source word absolute start retained")
        near(yrc.lines[0].words[1].end, 2.8, "Source word end retained")
        expect(yrc.activeWordIndex(in: 0, at: 1.7) == nil, "Instrumental word gap preserved")
        let xml = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body dur=\"20\"><div><p begin=\"1\" end=\"3\"><span begin=\"1\" end=\"2\">青い</span><span begin=\"2\" end=\"3\">空</span></p></div></body></tt>"
        let ttml = try MobileLyricEngine.parseImport(data: Data(xml.utf8), format: "ttml", for: track)
        expect(ttml.timingQuality == .sourceWords && ttml.lines[0].words.map(\.text) == ["青い", "空"], "Japanese authored spans readable")
        let mixedXML = "<tt xmlns=\"http://www.w3.org/ns/ttml\"><body dur=\"20\"><div><p begin=\"1\" end=\"4\"><span begin=\"1\" end=\"2\">Clear </span><span begin=\"2\" end=\"4\">blue skies</span></p></div></body></tt>"
        let mixed = try MobileLyricEngine.parseImport(data: Data(mixedXML.utf8), format: "ttml", for: track)
        expect(mixed.timingQuality == .estimatedWords && !mixed.lines[0].words[0].isEstimated, "Mixed cue truth preserved per word")
        expect(mixed.lines[0].words.dropFirst().allSatisfy(\.isEstimated), "Coarse TTML span retains estimate flags")
        do {
            _ = try MobileLyricEngine.parseImport(data: Data("plain original text".utf8), format: "lrc", for: track)
            fatalError("Plain text must not become invented whole-song timing")
        } catch MobileLyricImportError.invalidTiming { checks += 1 }
        do {
            _ = try MobileLyricEngine.parseImport(data: Data(xml.utf8), format: "exe", for: track)
            fatalError("Unsupported format")
        } catch MobileLyricImportError.unsupportedFormat { checks += 1 }

        var state = MobileLyricSession(sessionID: sessionID)
        expect(!state.applyTimeline(yrc, sessionID: sessionID), "Async timeline cannot arrive before recording")
        expect(!state.applyPlayback(sample(id: UUID()), at: time, uptime: 100), "Wrong connection rejected")
        expect(state.applyPlayback(sample(), at: time, uptime: 100), "First active sample accepted")
        expect(state.applyTimeline(yrc, sessionID: sessionID), "Matching timeline accepted")
        let fakeExact = MobileLyricsTimeline(track: track,
            lines: [MobileLyricLine(words: [MobileLyricWord(text: "Lanterns glow", start: 1, end: 3)], start: 1, end: 3, text: "Lanterns glow")],
            source: "Coarse relay fixture", timingQuality: .sourceWords)
        expect(!state.applyTimeline(fakeExact, sessionID: sessionID), "Whole-line cue cannot claim exact word timing via DTO flag")
        expect(state.activeLine(at: time, uptime: 100)?.text == "Lanterns glow", "Session presents actual line")
        expect(!state.applyTimeline(yrc, sessionID: UUID()), "Old async connection rejected")
        expect(!state.applyPlayback(sample(position: 10), at: time, uptime: 100), "Duplicate sequence cannot overwrite seek state")
        expect(state.applyPlayback(sample(position: 4, sequence: 2), at: time, uptime: 100), "New seek sample accepted immediately")
        near(state.playback?.interpolatedPosition(at: time, uptime: 100), 4, "Seek does not smooth through wrong cue")
        expect(!state.applyPlayback(sample(position: 1, sequence: 1), at: time, uptime: 100), "Out-of-order sample rejected")
        expect(state.applyPlayback(sample(position: 4, playing: false, sequence: 3), at: time, uptime: 100), "Pause sample accepted")
        expect(state.activeLine(at: time, uptime: 100) == nil, "Paused lock lyric presentation hidden")
        expect(state.timeline != nil, "Pause retains timeline for foreground context")
        let wrongService = MobileTrack(id: track.id, title: track.title, artist: track.artist, duration: 20, service: .spotify)
        let wrongTimeline = MobileLyricsTimeline(track: wrongService, lines: yrc.lines, source: yrc.source, timingQuality: yrc.timingQuality)
        expect(!state.applyTimeline(wrongTimeline, sessionID: sessionID), "Same ID from another service rejected")
        let remix = MobileTrack(id: track.id, title: track.title + " (Remix)", artist: track.artist, duration: 20, service: .demo)
        expect(!state.applyTimeline(MobileLyricsTimeline(track: remix, lines: yrc.lines, source: yrc.source, timingQuality: yrc.timingQuality), sessionID: sessionID), "Named version mismatch rejected")
        let other = MobileTrack(id: "next", title: "Next Road", artist: track.artist, duration: 20, service: .demo)
        expect(state.applyPlayback(sample(sequence: 4, recording: other), at: time, uptime: 100), "New recording accepted")
        expect(state.timeline == nil && !state.applyTimeline(yrc, sessionID: sessionID), "Track change clears old lyric and rejects late result")
        state.reset()
        expect(state.timeline == nil && state.playback == nil && state.sessionID != sessionID, "Reconnect clears all bindings")
        expect(!state.applyPlayback(sample(sequence: 5), at: time, uptime: 100), "Old session remains rejected after reconnect")

        // Real production policy with no native YouTube evidence, exactly as the
        // mobile facade invokes it: later supplied words beat first line timing.
        let words = LyricsParser.yrc(yrcText)!
        let lines = LyricsParser.lrc(lrcText, duration: 20)!
        func candidate(_ lyrics: TimedLyrics, provider: LyricCatalogSource, duration: Double = 20,
                       title: String = "Lantern Road") -> LyricsCandidate {
            LyricsCandidate(lyrics: lyrics.withProvenance(.init(provider: provider, format: "fixture", verification: .catalogMetadata)),
                matchScore: 9, recordedDuration: duration, recordingArtist: track.artist, recordingTitle: title)
        }
        let selection = LyricPolicySelection.select(for: track.request, native: nil,
            candidates: [candidate(lines, provider: .netEase), candidate(words, provider: .lrclib)], policy: .bestAutomatic)
        expect(selection?.provenance?.provider == .lrclib && selection?.isWordSynced == true, "Exact-first priority preserved with no native evidence")
        expect(LyricPolicySelection.select(for: track.request, native: nil,
            candidates: [candidate(lines, provider: .netEase)], policy: .trueWordOnly) == nil, "Strict words rejects estimates")
        expect(LyricPolicySelection.select(for: track.request, native: nil,
            candidates: [candidate(words, provider: .lrclib, duration: 25)], policy: .bestAutomatic) == nil, "Wrong recording duration rejected")
        expect(LyricPolicySelection.select(for: track.request, native: nil,
            candidates: [candidate(words, provider: .lrclib, title: "Lantern Road (Remix)")], policy: .bestAutomatic) == nil, "Wrong recording version rejected")
        let roundTrip = try JSONDecoder().decode(MobileLyricsTimeline.self, from: JSONEncoder().encode(mixed))
        expect(roundTrip == mixed, "Public transport DTO preserves mixed timing and Japanese-safe text")
        let decodedClock = try JSONDecoder().decode(MobilePlaybackState.self, from: JSONEncoder().encode(advancing))
        near(decodedClock.interpolatedPosition(at: time.addingTimeInterval(0.2), uptime: 100.2), 1.2, "Clock transport preserves exact binding")
        print("Mobile core: \(checks) checks passed (clock, session binding, real parsers, source-policy parity; no live providers)")
    }
}
