import Foundation

@main struct TTMLWordPreservationTests {
    static func main() throws {
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { fatalError(message) }
        }
        func document(_ body: String, duration: String = "20") -> String {
            "<tt xmlns=\"http://www.w3.org/ns/ttml\" xmlns:ttm=\"http://www.w3.org/ns/ttml#metadata\"><head><metadata><ttm:agent><ttm:name>Fixture Performer</ttm:name></ttm:agent></metadata></head><body dur=\"\(duration)\"><div>\(body)</div></body></tt>"
        }
        let mixedXML = document("""
        <p begin="1.125" end="4.550"><span begin="1.125" end="1.500">Vel</span><span begin="1.500" end="1.950">vet </span><span begin="2.100" end="2.700">and then </span><span begin="3.250" end="4.550">skies</span></p>
        <p begin="6.000" end="8.125"><span begin="6.000" end="6.800">Hold </span><span begin="7.200" end="8.125">still</span></p>
        """)
        guard let mixed = TTMLLyricsParser.parse(mixedXML) else { fatalError("Mixed word document rejected") }
        expect(mixed.recordedDuration == 20, "Source body duration is retained independently")
        expect(mixed.metadata["artists"] == ["Fixture Performer"], "Actual artist metadata is retained")
        expect(!mixed.lyrics.isWordSynced && mixed.lyrics.hasMixedWordTiming, "Mixed timing is labeled honestly")
        expect(mixed.lyrics.sourceWordCount == 4 && mixed.lyrics.estimatedWordCount == 2, "Only two coarse-span words receive estimates")
        expect(mixed.lyrics.lines[0].text == "Velvet and then skies", "Original editorial text is preserved")
        let words = mixed.lyrics.words
        expect(words[0] == LyricWord(text: "Velvet", start: 1.125, end: 1.950, timing: .sourceWord), "Authored syllables form one word using exact first/last source boundaries")
        expect(words[3] == LyricWord(text: "skies", start: 3.250, end: 4.550, timing: .sourceWord), "An adjacent coarse span cannot overwrite an authored cue")
        expect(words[4] == LyricWord(text: "Hold", start: 6.000, end: 6.800, timing: .sourceWord), "A different line retains its original word start/end")
        expect(words.filter { $0.timing == .estimated }.allSatisfy { $0.start >= 2.1 && $0.end <= 2.7 }, "Estimates are constrained to the actual coarse fragment")
        expect(mixed.roundingRepairCount == 0 && NativeLyricsTimingAssist.hasCoherentSourceCues(mixed.lyrics), "Ordinary mixed content remains coherent without repairs")

        let uncoveredXML = document("""
        <p begin="1" end="2"><span begin="1" end="2">Clear</span></p>
        <p begin="3" end="5">A <span begin="4" end="5">window</span></p>
        """)
        let uncovered = TTMLLyricsParser.parse(uncoveredXML)!
        expect(uncovered.lyrics.sourceWordCount == 1 && uncovered.lyrics.estimatedWordCount == 2, "Untimed text affects only its containing line")
        expect(uncovered.lyrics.words[0].start == 1 && uncovered.lyrics.words[0].end == 2, "Other authored lines survive an uncovered-text fallback")

        let overlapXML = document("""
        <p begin="1" end="2.001"><span begin="1" end="2.001">One</span></p>
        <p begin="2" end="3"><span begin="2" end="3">Two</span></p>
        """)
        let overlap = TTMLLyricsParser.parse(overlapXML)!
        expect(overlap.roundingRepairCount == 1, "One rounded paragraph boundary is reported")
        expect(overlap.lyrics.words[0].end == 2 && overlap.lyrics.words[0].start == 1, "One millisecond clips the earlier end only")
        expect(overlap.lyrics.words[1].start == 2 && overlap.lyrics.words[1].end == 3, "The next source cue is never shifted")
        expect(overlap.lyrics.isWordSynced && NativeLyricsTimingAssist.hasCoherentSourceCues(overlap.lyrics), "Bounded rounding repair preserves a coherent authored timeline")
        expect(TTMLLyricsParser.parse(overlapXML.replacingOccurrences(of: "2.001", with: "2.003")) == nil, "A larger overlap is rejected instead of silently warped")
        expect(TTMLLyricsParser.parse(document("<p begin=\"3\" end=\"4\">Later</p><p begin=\"1\" end=\"2\">Earlier</p>")) == nil, "Out-of-order paragraphs are rejected")
        let fragmentOverlap = TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"3\"><span begin=\"1\" end=\"2.002\">First </span><span begin=\"2\" end=\"3\">last</span></p>"))!
        expect(fragmentOverlap.roundingRepairCount == 1 && fragmentOverlap.lyrics.words[0].end == 2, "The same bounded repair applies between adjacent inline cues")
        expect(TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"3\"><span begin=\"1\" end=\"2.003\">First </span><span begin=\"2\" end=\"3\">last</span></p>")) == nil, "Large inline overlap is rejected")

        let cjk = TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"3\"><span begin=\"1\" end=\"2\">青い</span><span begin=\"2\" end=\"3\">空</span></p>"))!
        expect(cjk.lyrics.isWordSynced && cjk.lyrics.words.count == 2, "Authored Japanese spans retain original glyph groups and timings")
        let coarseCJK = TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"3\"><span begin=\"1\" end=\"3\">青い空を見つめる</span></p>"))!
        expect(!coarseCJK.lyrics.isWordSynced && coarseCJK.lyrics.sourceWordCount == 0, "A whole Japanese phrase does not claim source word granularity")
        expect(TTMLLyricsParser.seconds("4.623") == 4.623 && TTMLLyricsParser.seconds("1:45.564") == 105.564, "Apple absolute decimal seconds and clock forms agree")
        expect(TTMLLyricsParser.seconds("1e3") == nil && TTMLLyricsParser.seconds("25f") == nil && TTMLLyricsParser.seconds("86400") == nil, "Unbounded/exponent/frame time forms stay rejected")
        expect(TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"4\"><span begin=\"1\" end=\"4\">Beyond</span></p>", duration: "2")) == nil, "Source body duration strictly bounds actual paragraph and word ends")
        expect(TTMLLyricsParser.parse(document("<p begin=\"1\" end=\"2.001\"><span begin=\"1\" end=\"2.001\">Rounded</span></p>", duration: "2")) != nil, "Only the documented two-millisecond source rounding tolerance is allowed")
        expect(TTMLLyricsParser.parse("<!DOCTYPE tt [<!ENTITY lyric SYSTEM 'file:///etc/passwd'>]>" + document("<p begin=\"1\" end=\"2\">&lyric;</p>")) == nil, "External entities remain forbidden")
        let encoded = try JSONEncoder().encode(mixed.lyrics)
        let decoded = try JSONDecoder().decode(TimedLyrics.self, from: encoded)
        expect(decoded.sourceWordCount == 4 && decoded.estimatedWordCount == 2, "Mixed provenance survives storage")
        print("TTML preservation passed: authored cue retention, local phrase estimates, honest counts, 2 ms bounded repairs, source duration, Japanese spans, and hostile input.")
    }
}
