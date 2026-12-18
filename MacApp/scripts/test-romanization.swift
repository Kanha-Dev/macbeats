import Foundation

@main struct RomanizationChecks {
    static func main() throws {
        var checks = 0
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message); checks += 1
        }
        let proof = LyricTimestampProvenance(provider: .imported, format: "YRC", recordID: "original-fixture",
            verification: .importedRecording)
        func source(_ texts: [String], text: String? = nil, start: Double = 1) -> TimedLyrics {
            let words = texts.enumerated().map { index, text in
                LyricWord(text: text, start: start + Double(index), end: start + Double(index) + 0.8)
            }
            return TimedLyrics(lines: [.init(words: words, start: start, end: start + Double(texts.count),
                originalText: text ?? texts.joined(separator: " "))], source: "Imported fixture",
                isWordSynced: true, provenance: proof)
        }
        func sameBounds(_ original: TimedLyrics, _ output: TimedLyrics) -> Bool {
            zip(original.words, output.words).allSatisfy { $0.start == $1.start && $0.end == $1.end }
                && original.words.count == output.words.count
        }
        let hindi = source(["इस", "मिट्टी", "पर"])
        let original = LyricRomanizer.convert(hindi, mode: .original)
        let originalBytes = try encoder.encode(original.lyrics), hindiBytes = try encoder.encode(hindi)
        check(originalBytes == hindiBytes, "Original mode must be exact identity")
        check(!original.changed && !original.usedLineTimingFallback, "Original mode performs no display conversion")
        let hi = LyricRomanizer.convert(hindi, mode: .romanized)
        check(hi.changed && hi.lyrics.lines[0].text.contains("miṭṭī"), "Hindi uses a generated Latin reading without removing pronunciation diacritics")
        check(hi.lyrics.words.count == 3 && sameBounds(hindi, hi.lyrics), "Each authored Hindi word retains its exact source bounds")
        check(hi.lyrics.isWordSynced && !hi.usedLineTimingFallback, "A one-to-one Hindi display does not invent estimated timing")
        check(hi.lyrics.provenance?.recordID == proof.recordID && hi.lyrics.provenance?.verification == proof.verification,
              "Display conversion preserves original recording provenance")
        check(hi.lyrics.words.allSatisfy { $0.timing == .sourceWord }, "Unchanged source intervals retain source-word markers")
        check(hi.status.contains("pronunciation can vary"), "Generated Indic reading is not advertised as verified pronunciation")

        let japanese = source(["世界", "は", "美しい"], text: "世界は美しい")
        let ja = LyricRomanizer.convert(japanese, mode: .romanized)
        check(ja.lyrics.lines[0].text == "sekai ha utsukushii", "Japanese context uses dictionary readings instead of generic Mandarin")
        check(!ja.lyrics.lines[0].text.contains("shì") && !ja.lyrics.lines[0].text.contains("jiè"), "Japanese Kanji must not silently become pinyin")
        check(ja.lyrics.words.map(\.text) == ["sekai", "ha", "utsukushii"], "Romanized Japanese word boundaries follow source cue mapping")
        check(sameBounds(japanese, ja.lyrics) && ja.lyrics.isWordSynced, "One-to-one Japanese word cue bounds remain unchanged")
        check(ja.detectedLanguage == "ja", "Kana supplies whole-lyric Japanese reading context")

        let mixed = source(["君", "を", "love", "tonight"], text: "君を love tonight")
        let mix = LyricRomanizer.convert(mixed, mode: .romanized)
        check(mix.lyrics.lines[0].text == "kimi wo love tonight", "Mixed English/Japanese preserves English words")
        check(mix.detectedLanguage == "ja" && sameBounds(mixed, mix.lyrics), "Kana context works even when a general language recognizer favors English")

        let split = source(["世", "界", "は", "美しい"], text: "世界は美しい")
        let grouped = LyricRomanizer.convert(split, mode: .romanized)
        check(grouped.lyrics.words.map(\.text) == ["sekai", "ha", "utsukushii"], "A dictionary reading spanning character cues forms one readable word")
        check(grouped.lyrics.words[0].start == split.words[0].start && grouped.lyrics.words[0].end == split.words[1].end,
              "Grouped reading keeps the enclosing authored start/end rather than re-estimating the entire line")
        check(grouped.lyrics.words[1].start == split.words[2].start && grouped.lyrics.words[2].end == split.words[3].end,
              "Cue merging leaves unaffected word boundaries intact")
        check(!grouped.lyrics.isWordSynced && grouped.lyrics.words[0].timing == .estimated && grouped.lyrics.words[1].timing == .sourceWord,
              "Merged pronunciation cue is labeled estimated while unaffected authored cues remain source timed")
        check(!grouped.usedLineTimingFallback && grouped.status.contains("Grouped"), "Grouping is not misreported as a whole-line timing fallback")
        check(grouped.lyrics.source.contains("estimated words"), "Native/browser timing classifiers can identify derived timing")

        let context = TimedLyrics(lines: [source(["世界"]).lines[0],
            source(["君", "が", "いる"], text: "君がいる", start: 5).lines[0]], source: "Context fixture", isWordSynced: true)
        let contextual = LyricRomanizer.convert(context, mode: .romanized)
        check(contextual.lyrics.lines[0].text == "sekai", "A Han-only line inherits Japanese context from the rest of the song")

        let ambiguous = source(["世界"], text: "世界")
        let unknown = LyricRomanizer.convert(ambiguous, mode: .romanized)
        check(!unknown.changed && unknown.lyrics.lines[0].text == "世界", "Ambiguous isolated ideographs are not guessed into Mandarin")
        check(unknown.status.contains("unavailable") && !unknown.status.contains("Already"), "Unsupported reading is explicit, not mislabeled Latin")

        for text in ["Türkçe sözler güzel", "English lyrics stay English", "kya hua tera wada", "LOVE stays UPPERCASE"] {
            let input = source(text.split(separator: " ").map(String.init), text: text)
            let output = LyricRomanizer.convert(input, mode: .romanized)
            check(!output.changed && output.lyrics.lines[0].text == text, "Already-Latin text keeps its spelling, accents and capitalization")
            check(output.detectedLanguage == nil && output.status == "Already uses Latin letters.", "Latin script alone must never be called English")
        }

        let punctuation = source(["Hold", "इस", "🔥", "मिट्टी,", "tonight!"], text: "Hold इस 🔥 मिट्टी, tonight!")
        let punct = LyricRomanizer.convert(punctuation, mode: .romanized)
        check(punct.lyrics.lines[0].text == "Hold isa 🔥 miṭṭī, tonight!", "Mixed script keeps punctuation, emoji and English capitalization")
        check(sameBounds(punctuation, punct.lyrics), "Punctuation and emoji do not merge neighboring source cues")

        let untimed = TimedLyrics(lines: [.init(words: [], start: 0, end: 0, originalText: "世界は美しい")],
            source: "YouTube Music", isWordSynced: false, isUntimed: true, provenance: proof)
        let un = LyricRomanizer.convert(untimed, mode: .romanized)
        check(un.lyrics.isUntimed && un.lyrics.words.isEmpty, "Untimed romanization never invents words with timestamps")
        check(un.lyrics.lines[0].start == 0 && un.lyrics.lines[0].end == 0 && un.lyrics.lines[0].text == "sekai ha utsukushii", "Untimed sentinel bounds are preserved")

        let native = TimedLyrics(lines: [.init(words: [.init(text: "世界は美しい", start: 5, end: 8)],
            start: 5, end: 8, originalText: "世界は美しい")], source: "YouTube Music · native line timing", isWordSynced: false)
        let nativeReading = LyricRomanizer.convert(native, mode: .romanized)
        check(nativeReading.lyrics.lines[0].text == "sekai ha utsukushii", "Native line text gets the same generated Japanese reading")
        check(nativeReading.lyrics.words.count == 1 && sameBounds(native, nativeReading.lyrics)
                && nativeReading.lyrics.words[0].timing == native.words[0].timing,
              "Native line remains one whole-line cue with its original bounds and marker")
        check(!nativeReading.lyrics.isWordSynced && !nativeReading.usedLineTimingFallback
                && nativeReading.lyrics.source.contains("native line timing") && !nativeReading.lyrics.source.contains("estimated words"),
              "A romanized native line retains the line-only source classification without claiming estimated words")
        let mismatchedNative = TimedLyrics(lines: [.init(words: [.init(text: "different source token", start: 5, end: 8)],
            start: 5, end: 8, originalText: "世界は美しい")], source: "YouTube Music · native line timing", isWordSynced: false)
        let nativeMismatch = LyricRomanizer.convert(mismatchedNative, mode: .romanized)
        check(nativeMismatch.lyrics.words.count == 1 && sameBounds(mismatchedNative, nativeMismatch.lyrics)
                && !nativeMismatch.lyrics.source.contains("estimated words") && !nativeMismatch.usedLineTimingFallback,
              "Native line context does not invent word clocks when cue spelling differs from authoritative line text")

        let mismatched = TimedLyrics(lines: [.init(words: [.init(text: "different source token", start: 5, end: 8)],
            start: 5, end: 8, originalText: "世界は美しい")], source: "Line window fixture", isWordSynced: false)
        let estimated = LyricRomanizer.convert(mismatched, mode: .romanized)
        check(estimated.usedLineTimingFallback && !estimated.lyrics.isWordSynced, "Unmappable word text uses only the real source line window")
        check(estimated.lyrics.words.count == 3 && estimated.lyrics.words.allSatisfy { $0.start >= 5 && $0.end <= 8 && $0.timing == .estimated },
              "Derived Latin word times are explicitly estimated and bounded by original line timing")
        check(estimated.lyrics.source.contains("estimated words"), "Generated internal boundaries retain an estimated-word label")
        let snapshot = try encoder.encode(hindi)
        _ = LyricRomanizer.convert(hindi, mode: .romanized)
        let unchangedBytes = try encoder.encode(hindi)
        check(unchangedBytes == snapshot, "Conversion leaves the original source timeline untouched")

        let huge = source([String(repeating: "世", count: 140_000)])
        let bound = LyricRomanizer.convert(huge, mode: .romanized)
        check(!bound.changed && bound.status.contains("limit"), "Oversized text has a bounded original-text fallback")
        print("Romanization: \(checks) actual local-reading, source-timing, grouping, mixed-script and untimed checks passed")
    }
}
