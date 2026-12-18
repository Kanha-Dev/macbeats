import CoreFoundation
import Foundation
import NaturalLanguage

enum LyricTextMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case original, romanized
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "Original (default)"
        case .romanized: "Romanized (Latin letters)"
        }
    }
    var detail: String {
        switch self {
        case .original: "Show the text supplied by the matched lyric source."
        case .romanized: "Generate Latin-letter readings on this Mac, without translating the meaning. Pronunciation can vary."
        }
    }
}

struct LyricRomanizationResult: Sendable {
    let lyrics: TimedLyrics
    let status: String
    /// A whole-lyric language inference, never English merely because of script.
    let detectedLanguage: String?
    let changed: Bool
    /// Some words were estimated within existing line windows, not from a
    /// fabricated whole-song clock. Grouped source-cue windows are separate.
    let usedLineTimingFallback: Bool
}

/// Display-only, bounded conversion. Selection, recording proof, imports and
/// persistent source caches must continue to use the unmodified input timeline.
enum LyricRomanizer {
    private static let maximumCharacters = 131_072
    private static let maximumLineCharacters = 4_096
    private static let maximumLines = 2_048
    private static let maximumWords = 20_000

    private struct Piece {
        let range: NSRange
        let text: String
        let isLexical: Bool
        let unresolved: Bool
    }

    static func requiresRomanization(_ lyrics: TimedLyrics) -> Bool {
        lyrics.lines.contains { containsNonLatinLetters($0.text) }
    }

    static func convert(_ original: TimedLyrics, mode: LyricTextMode) -> LyricRomanizationResult {
        guard mode == .romanized else { return result(original, "Original source text.") }
        guard original.lines.count <= maximumLines,
              original.lines.reduce(0, { $0 + $1.words.count }) <= maximumWords else {
            return result(original, "Romanization unavailable: lyrics exceed the display limit.")
        }
        var units = 0
        for line in original.lines {
            units += line.text.utf16.count
            guard units <= maximumCharacters else {
                return result(original, "Romanization unavailable: lyrics exceed the display limit.")
            }
        }
        let text = original.lines.map(\.text).joined(separator: "\n")
        guard containsNonLatinLetters(text) else { return result(original, "Already uses Latin letters.") }
        let language = inferredLanguage(text)
        // Kana anywhere in the song disambiguates Han-only words/lines in a
        // mixed English/Japanese song. Generic ToLatin must never read those
        // ideographs as Mandarin.
        let japanese = containsKana(text) || language == "ja"
        let nativeLineTiming = !original.isWordSynced
            && original.source.contains("native line timing")
            && !original.source.contains("estimated words")
        var changed = false, derivedTiming = false, lineFallback = false, unresolved = false
        var output: [LyricLine] = []
        output.reserveCapacity(original.lines.count)
        for line in original.lines {
            if Task.isCancelled { return result(original, "Romanization canceled.") }
            guard line.text.utf16.count <= maximumLineCharacters else {
                output.append(line); unresolved = true; continue
            }
            let pieces = japanese ? japanesePieces(line.text) : genericPieces(line.text)
            let rendered = render(pieces)
            unresolved = unresolved || pieces.contains(where: \.unresolved) || containsNonLatinLetters(rendered)
            changed = changed || rendered != line.text
            if original.isUntimed {
                output.append(LyricLine(words: [], start: line.start, end: line.end, originalText: rendered))
                continue
            }
            // A native line cue has no internal word clock to preserve or
            // estimate. More Latin words in its reading do not create one.
            if nativeLineTiming, line.words.count == 1, let cue = line.words.first {
                output.append(LyricLine(words: [.init(text: rendered, start: cue.start, end: cue.end,
                    timing: cue.timing)], start: line.start, end: line.end, originalText: rendered))
                continue
            }
            if let mapped = mappedWords(line, pieces: pieces, originallyWordSynced: original.isWordSynced) {
                derivedTiming = derivedTiming || mapped.derived
                output.append(LyricLine(words: mapped.words, start: line.start, end: line.end, originalText: rendered))
            } else if rendered != line.text, line.start.isFinite, line.end.isFinite, line.end > line.start {
                let words = LyricsParser.estimatedWords(rendered, start: line.start, end: line.end)
                output.append(LyricLine(words: words, start: line.start, end: line.end, originalText: rendered))
                derivedTiming = true; lineFallback = true
            } else {
                output.append(line)
                unresolved = unresolved || rendered != line.text
            }
        }
        guard changed else {
            return result(original, unresolved
                ? "A reliable Latin reading is unavailable for some characters; original text kept."
                : "Already uses Latin letters.", language: language)
        }
        var source = original.source + " · romanized display"
        if derivedTiming { source += " · estimated words" }
        let displayed = TimedLyrics(lines: output, source: source,
            isWordSynced: original.isWordSynced && !derivedTiming,
            isUntimed: original.isUntimed, provenance: original.provenance)
        var status = "Generated Latin reading; pronunciation can vary."
        if lineFallback { status += " Some word positions are estimated inside the original line times." }
        else if derivedTiming { status += " Grouped reading cues use estimated timing." }
        if unresolved { status += " Uncertain characters remain in their original script." }
        return .init(lyrics: displayed, status: status, detectedLanguage: language,
                     changed: true, usedLineTimingFallback: lineFallback)
    }

    private static func result(_ lyrics: TimedLyrics, _ status: String, language: String? = nil) -> LyricRomanizationResult {
        .init(lyrics: lyrics, status: status, detectedLanguage: language, changed: false, usedLineTimingFallback: false)
    }

    private static func inferredLanguage(_ text: String) -> String? {
        if containsKana(text) { return "ja" }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(16_384)))
        guard let language = recognizer.dominantLanguage,
              (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.8 else { return nil }
        return language.rawValue
    }

    private static func genericPieces(_ text: String) -> [Piece] {
        tokenizedPieces(text, japanese: false)
    }

    private static func japanesePieces(_ text: String) -> [Piece] {
        tokenizedPieces(text, japanese: true)
    }

    private static func tokenizedPieces(_ text: String, japanese: Bool) -> [Piece] {
        let source = text as NSString, length = source.length
        let locale = japanese ? Locale(identifier: "ja_JP") as CFLocale : nil
        guard let tokenizer = CFStringTokenizerCreate(nil, text as CFString,
            CFRange(location: 0, length: length), kCFStringTokenizerUnitWord | kCFStringTokenizerAttributeLatinTranscription,
            locale) else {
            return [.init(range: NSRange(location: 0, length: length), text: text,
                          isLexical: true, unresolved: containsNonLatinLetters(text))]
        }
        var pieces: [Piece] = [], cursor = 0, count = 0
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0, count <= length + 1 {
            count += 1
            let raw = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let range = NSRange(location: raw.location, length: raw.length)
            guard range.location >= cursor, range.length > 0, NSMaxRange(range) <= length else { break }
            if range.location > cursor {
                let gap = NSRange(location: cursor, length: range.location - cursor)
                pieces.append(.init(range: gap, text: source.substring(with: gap), isLexical: false, unresolved: false))
            }
            let token = source.substring(with: range)
            let reading = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            let replacement: String
            if !containsNonLatinLetters(token) { replacement = token }
            else if japanese, let reading, !reading.isEmpty, !containsNonLatinLetters(reading) { replacement = reading }
            else if !containsHan(token) { replacement = token.applyingTransform(.toLatin, reverse: false) ?? token }
            else { replacement = token }
            pieces.append(.init(range: range, text: replacement, isLexical: true,
                                unresolved: containsNonLatinLetters(replacement)))
            cursor = NSMaxRange(range)
        }
        if cursor < length {
            let rest = NSRange(location: cursor, length: length - cursor)
            let tail = source.substring(with: rest)
            pieces.append(.init(range: rest, text: tail, isLexical: false, unresolved: containsNonLatinLetters(tail)))
        }
        return pieces
    }

    private static func render(_ pieces: [Piece]) -> String {
        var output = "", previousLexical = false
        for piece in pieces {
            if previousLexical, piece.isLexical,
               output.last?.isLetter == true, piece.text.first?.isLetter == true { output += " " }
            output += piece.text
            previousLexical = piece.isLexical
        }
        return output
    }

    private static func mappedWords(_ line: LyricLine, pieces: [Piece], originallyWordSynced: Bool) -> (words: [LyricWord], derived: Bool)? {
        guard !line.words.isEmpty else { return nil }
        let source = line.text as NSString
        var ranges: [NSRange] = [], cursor = 0
        for word in line.words {
            guard !word.text.isEmpty, cursor <= source.length else { return nil }
            let range = source.range(of: word.text, options: .literal,
                                     range: NSRange(location: cursor, length: source.length - cursor))
            guard range.location != NSNotFound else { return nil }
            ranges.append(range); cursor = NSMaxRange(range)
        }
        var parents = Array(ranges.indices)
        func root(_ value: Int) -> Int {
            var value = value
            while parents[value] != value { value = parents[value] }
            return value
        }
        var rangeCursor = 0
        for piece in pieces where piece.isLexical {
            while rangeCursor < ranges.count, NSMaxRange(ranges[rangeCursor]) <= piece.range.location { rangeCursor += 1 }
            let first = rangeCursor
            var last = first
            while last + 1 < ranges.count, ranges[last + 1].location < NSMaxRange(piece.range) { last += 1 }
            guard first < ranges.count, NSIntersectionRange(ranges[first], piece.range).length > 0 else { return nil }
            guard ranges[first].location <= piece.range.location,
                  NSMaxRange(ranges[last]) >= NSMaxRange(piece.range) else { return nil }
            for index in first...last { parents[root(index)] = root(first) }
        }
        var output: [LyricWord] = [], derived = false, index = 0, pieceCursor = 0
        while index < line.words.count {
            let lower = index, identifier = root(index)
            while index + 1 < line.words.count, root(index + 1) == identifier { index += 1 }
            let upper = index
            let range = NSRange(location: ranges[lower].location, length: NSMaxRange(ranges[upper]) - ranges[lower].location)
            var selected: [Piece] = []
            while pieceCursor < pieces.count, NSMaxRange(pieces[pieceCursor].range) <= range.location { pieceCursor += 1 }
            var candidate = pieceCursor
            while candidate < pieces.count, pieces[candidate].range.location < NSMaxRange(range) {
                let piece = pieces[candidate]
                candidate += 1
                let intersection = NSIntersectionRange(piece.range, range)
                guard intersection.length > 0 else { continue }
                // Never split a dictionary reading into arbitrary bytes. Gaps
                // retain source text and can be clipped at original cue edges.
                if piece.isLexical {
                    guard intersection == piece.range else { return nil }
                    selected.append(piece)
                } else {
                    let part = (piece.text as NSString).substring(with: NSRange(
                        location: intersection.location - piece.range.location, length: intersection.length))
                    selected.append(.init(range: intersection, text: part, isLexical: false, unresolved: piece.unresolved))
                }
            }
            let text = render(selected).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let merged = upper > lower
            let multipleReadings = text.split(whereSeparator: \.isWhitespace).count > 1
                && line.words[lower].text.split(whereSeparator: \.isWhitespace).count == 1
            let estimate = merged || multipleReadings
            let first = line.words[lower], last = line.words[upper]
            output.append(.init(text: text, start: first.start, end: last.end,
                timing: estimate ? .estimated : (originallyWordSynced ? .sourceWord : first.timing)))
            derived = derived || estimate
            index += 1
        }
        return (output, derived)
    }

    private static func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar) && ((0x3040...0x30FF).contains(scalar.value)
                || (0x31F0...0x31FF).contains(scalar.value) || (0xFF66...0xFF9D).contains(scalar.value))
        }
    }
    private static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x3400...0x4DBF).contains(scalar.value) || (0x4E00...0x9FFF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value) || (0x20000...0x3134F).contains(scalar.value)
        }
    }
    private static func containsNonLatinLetters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            guard CharacterSet.letters.contains(scalar) else { return false }
            let value = scalar.value
            return !((0x0041...0x024F).contains(value) || (0x1D00...0x1EFF).contains(value)
                || (0xAB30...0xAB6F).contains(value) || (0xFF21...0xFF5A).contains(value))
        }
    }
}
