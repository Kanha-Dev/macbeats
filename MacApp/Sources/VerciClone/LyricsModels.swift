import Foundation

struct LyricsTrackRequest: Codable, Hashable, Sendable {
    let title: String
    let artist: String
    let album: String?
    let duration: Double?
    let mediaID: String?

    init(title: String, artist: String, album: String? = nil, duration: Double? = nil, mediaID: String? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.mediaID = mediaID
    }

    var playbackIdentity: String { LyricsMatch.playbackIdentity(for: self) }
}

enum LyricWordTiming: String, Codable, Hashable, Sendable { case sourceWord, estimated }

struct LyricWord: Codable, Hashable, Sendable {
    let text: String
    let start: Double
    let end: Double
    /// Optional for older formats/caches, whose track-level flag remains valid.
    let timing: LyricWordTiming?
    init(text: String, start: Double, end: Double, timing: LyricWordTiming? = nil) {
        self.text = text; self.start = start; self.end = end; self.timing = timing
    }
}

struct LyricLine: Codable, Hashable, Sendable {
    let words: [LyricWord]
    let start: Double
    let end: Double
    let originalText: String?

    init(words: [LyricWord], start: Double, end: Double, originalText: String? = nil) {
        self.words = words; self.start = start; self.end = end; self.originalText = originalText
    }

    var text: String { originalText ?? words.map(\.text).joined(separator: " ") }
}

enum LyricCatalogSource: String, Codable, Sendable {
    case nativeYouTube, netEase, lrclib, communityTTML, qq, betterLyricsTTML, imported, unknown
}

enum LyricRecordingVerification: String, Codable, Sendable {
    case exactVideo, catalogMetadata, linkedRecordingID, crossSourceAnchors, nativeTextAndDuration, importedRecording, unverified
}

struct LyricTimestampProvenance: Codable, Sendable {
    let provider: LyricCatalogSource
    let format: String
    let recordID: String?
    let sourceURL: String?
    let verification: LyricRecordingVerification
    let calibrationReference: String?
    let offsetSeconds: Double?

    init(provider: LyricCatalogSource, format: String, recordID: String? = nil, sourceURL: String? = nil,
         verification: LyricRecordingVerification, calibrationReference: String? = nil, offsetSeconds: Double? = nil) {
        self.provider = provider; self.format = format; self.recordID = recordID; self.sourceURL = sourceURL
        self.verification = verification; self.calibrationReference = calibrationReference; self.offsetSeconds = offsetSeconds
    }
}

struct TimedLyrics: Codable, Sendable {
    let lines: [LyricLine]
    let source: String
    /// True means every lexical cue has source word/syllable timing. False also
    /// covers mixed source/estimated words, estimated words and native line cues.
    let isWordSynced: Bool
    /// Untimed lines have empty words and zero sentinel bounds, never cue times.
    let isUntimed: Bool
    let provenance: LyricTimestampProvenance?

    init(lines: [LyricLine], source: String, isWordSynced: Bool, isUntimed: Bool = false, provenance: LyricTimestampProvenance? = nil) {
        self.lines = lines; self.source = source; self.isWordSynced = isWordSynced; self.isUntimed = isUntimed; self.provenance = provenance
    }
    private enum CodingKeys: String, CodingKey { case lines, source, isWordSynced, isUntimed, provenance }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lines = try values.decode([LyricLine].self, forKey: .lines)
        source = try values.decode(String.self, forKey: .source)
        isWordSynced = try values.decode(Bool.self, forKey: .isWordSynced)
        isUntimed = try values.decodeIfPresent(Bool.self, forKey: .isUntimed) ?? false
        provenance = try values.decodeIfPresent(LyricTimestampProvenance.self, forKey: .provenance)
    }

    var words: [LyricWord] { lines.flatMap(\.words) }
    var sourceWordCount: Int { isUntimed ? 0 : (isWordSynced ? words.count : words.filter { $0.timing == .sourceWord }.count) }
    var estimatedWordCount: Int { isUntimed || isWordSynced ? 0 : words.filter { $0.timing != .sourceWord }.count }
    var hasMixedWordTiming: Bool { !isWordSynced && sourceWordCount > 0 && estimatedWordCount > 0 }
    var sourceWordFraction: Double { words.isEmpty ? 0 : Double(sourceWordCount) / Double(words.count) }
    var timingQualityRank: Int { isWordSynced ? 2 : (hasMixedWordTiming && sourceWordFraction >= 0.9 ? 1 : 0) }
    func withProvenance(_ value: LyricTimestampProvenance) -> TimedLyrics {
        TimedLyrics(lines: lines, source: source, isWordSynced: isWordSynced, isUntimed: isUntimed, provenance: value)
    }
}

enum LyricsParser {
    /// Display-only estimates inside a real source line window. Never use this
    /// to distribute untimed text across an entire song.
    static func estimatedWords(_ text: String, start: Double, end: Double) -> [LyricWord] {
        guard start.isFinite, end.isFinite, end > start else { return [] }
        let pieces = estimatedTokens(text)
        let weights = pieces.map { piece in Double(max(1, piece.filter { $0.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) } }.count)) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return [] }
        var consumed = 0.0
        return pieces.enumerated().map { index, text in
            let lower = start + (end - start) * consumed / total
            consumed += weights[index]
            return LyricWord(text: text, start: lower, end: index == pieces.count - 1 ? end : start + (end - start) * consumed / total, timing: .estimated)
        }
    }

    static func estimatedNativeLines(_ native: TimedLyrics) -> TimedLyrics? {
        guard !native.isUntimed, !native.isWordSynced, LyricsTimingQuality.isUsable(native, duration: nil),
              native.source.hasPrefix("YouTube Music"), native.source.contains("native line timing") else { return nil }
        let lines = native.lines.map { LyricLine(words: estimatedWords($0.text, start: $0.start, end: $0.end), start: $0.start, end: $0.end, originalText: $0.text) }
        guard lines.allSatisfy({ !$0.words.isEmpty }) else { return nil }
        return TimedLyrics(lines: lines, source: native.source + " · estimated words", isWordSynced: false, provenance:
            LyricTimestampProvenance(provider: .nativeYouTube, format: "native-line-estimate", verification: .exactVideo))
    }

    static func expandPhraseCues(_ lines: [LyricLine]) -> [LyricLine] {
        lines.map { line in
            let words = line.words.flatMap { word in
                estimatedTokens(word.text).count > 1 ? estimatedWords(word.text, start: word.start, end: word.end) : [word]
            }
            return LyricLine(words: words, start: line.start, end: line.end, originalText: line.text)
        }
    }

    /// Reads LRCLIB's ordinary block-style Lyricsfile word records. This is a
    /// deliberately strict subset, not a general YAML interpreter: aliases,
    /// tags, flow collections and multiline text fall back to LRC instead.
    static func lyricsfile(_ text: String, source: String = "LRCLIB · word timing") -> TimedLyrics? {
        struct WordRecord { var text: String?; var start: Double?; var end: Double? }
        struct LineRecord { var text: String?; var start: Double?; var end: Double?; var words: [WordRecord] = [] }
        var lines: [LineRecord] = []
        var currentLine: LineRecord?
        var currentWord: WordRecord?
        var inLines = false
        var lineIndent: Int?
        var wordIndent: Int?
        var inWords = false
        var offset: Double = 0
        func finishWord() {
            if let word = currentWord { currentLine?.words.append(word) }
            currentWord = nil
        }
        func finishLine() {
            finishWord()
            if let line = currentLine { lines.append(line) }
            currentLine = nil
            wordIndent = nil
            inWords = false
        }
        for raw in text.components(separatedBy: .newlines) {
            guard !raw.contains("\t") else { return nil }
            let content = raw.trimmingCharacters(in: .whitespaces)
            if content.isEmpty || content.hasPrefix("#") { continue }
            let indent = raw.prefix(while: { $0 == " " }).count
            if !inLines {
                if content.hasPrefix("offset_ms:"), let value = Double(content.dropFirst("offset_ms:".count).trimmingCharacters(in: .whitespaces)) {
                    offset = value / 1000
                }
                if content == "lines:" { inLines = true }
                continue
            }
            if indent == 0 && !content.hasPrefix("-") { break }
            let isItem = content.hasPrefix("- ")
            let field = isItem ? String(content.dropFirst(2)) : content
            if isItem {
                if lineIndent == nil { lineIndent = indent }
                if indent == lineIndent {
                    finishLine()
                    currentLine = LineRecord()
                } else if inWords && indent > (lineIndent ?? -1) {
                    if let wordIndent, wordIndent != indent { return nil }
                    wordIndent = indent
                    finishWord()
                    currentWord = WordRecord()
                } else { return nil }
            }
            guard currentLine != nil, let colon = field.firstIndex(of: ":") else { return nil }
            let key = String(field[..<colon])
            let value = String(field[field.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if key == "words" {
                guard value.isEmpty || value == "[]" else { return nil }
                inWords = true
                continue
            }
            if currentWord != nil && indent > (wordIndent ?? -1) || (isItem && indent == wordIndent) {
                switch key {
                case "text":
                    guard let decoded = yamlText(value) else { return nil }
                    currentWord?.text = decoded
                case "start_ms": currentWord?.start = Double(value).map { $0 / 1000 + offset }
                case "end_ms": currentWord?.end = Double(value).map { $0 / 1000 + offset }
                default: break
                }
            } else {
                finishWord()
                inWords = false
                switch key {
                case "text":
                    guard let decoded = yamlText(value) else { return nil }
                    currentLine?.text = decoded
                case "start_ms": currentLine?.start = Double(value).map { $0 / 1000 + offset }
                case "end_ms": currentLine?.end = Double(value).map { $0 / 1000 + offset }
                default: break
                }
            }
        }
        finishLine()
        guard !lines.isEmpty else { return nil }
        var result: [LyricLine] = []
        var allWordSynced = true
        for (index, line) in lines.enumerated() {
            guard let start = line.start, start.isFinite, start >= 0, start < 86_400 else { return nil }
            if line.words.isEmpty {
                guard let text = line.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let next = index + 1 < lines.count ? lines[index + 1].start : nil
                let end = line.end ?? next ?? start + 5
                guard end.isFinite, end > start else { return nil }
                let startStamp = String(format: "[%02d:%06.3f]", Int(start) / 60, start.truncatingRemainder(dividingBy: 60))
                let endStamp = String(format: "[%02d:%06.3f]", Int(end) / 60, end.truncatingRemainder(dividingBy: 60))
                guard let estimated = lrc(startStamp + text + "\n" + endStamp, duration: end, source: source) else { return nil }
                result.append(contentsOf: estimated.lines)
                allWordSynced = false
                continue
            }
            var words: [LyricWord] = []
            for (wordIndex, word) in line.words.enumerated() {
                guard let text = word.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                      let wordStart = word.start, wordStart.isFinite, wordStart >= start,
                      wordStart >= (words.last?.start ?? start) else { return nil }
                let nextStart = wordIndex + 1 < line.words.count ? line.words[wordIndex + 1].start : nil
                let nextLine = index + 1 < lines.count ? lines[index + 1].start : nil
                let end = word.end ?? nextStart ?? line.end ?? nextLine ?? wordStart + 1
                guard end.isFinite, end > wordStart, end < 86_400 else { return nil }
                words.append(.init(text: text, start: wordStart, end: end))
            }
            let end = max(line.end ?? words.last!.end, words.last!.end)
            guard end.isFinite, end > start, end < 86_400 else { return nil }
            let combined = line.words.compactMap(\.text).joined()
            let declared = line.text.flatMap { text in
                LyricsMatch.normalize(text).replacingOccurrences(of: " ", with: "") == LyricsMatch.normalize(combined).replacingOccurrences(of: " ", with: "") ? text : nil
            }
            result.append(.init(words: words, start: start, end: end, originalText: declared ?? combined))
        }
        guard result.map(\.start) == result.map(\.start).sorted() else { return nil }
        guard !result.isEmpty else { return nil }
        let genuine = allWordSynced && LyricsTimingQuality.hasWordGranularity(result)
        return TimedLyrics(lines: genuine ? result : expandPhraseCues(result), source: genuine ? source : source + " · estimated words", isWordSynced: genuine)
    }

    private static func yamlText(_ value: String) -> String? {
        if value.hasPrefix("\"") {
            return try? JSONDecoder().decode(String.self, from: Data(value.utf8))
        }
        if value.hasPrefix("'") {
            guard value.count >= 2, value.hasSuffix("'") else { return nil }
            return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        guard !value.isEmpty, !"[\u{7b}&*!|>".contains(value.first!), value != "null", value != "~" else { return nil }
        return value.components(separatedBy: " #").first
    }

    /// NetEase's YRC stores milliseconds and absolute (not line-relative) word starts.
    static func yrc(_ text: String, source: String = "NetEase · word timing") -> TimedLyrics? {
        guard text.utf8.count <= 4_000_000 else { return nil }
        let header = regex(#"^\[(\d+),(\d+)\]"#)
        let token = regex(#"\((\d+),(\d+)(?:,\d+)?\)(.*?)(?=\(\d+,\d+(?:,\d+)?\)|$)"#)
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            guard raw.count <= 8_000, lines.count <= 1_200 else { return nil }
            let range = NSRange(raw.startIndex..., in: raw)
            guard let match = header.firstMatch(in: raw, range: range) else {
                if raw.hasPrefix("[") { return nil }
                continue
            }
            guard
                  let start = number(match, 1, raw).map({ $0 / 1000 }),
                  let duration = number(match, 2, raw).map({ $0 / 1000 }),
                  start >= 0, duration > 0, start + duration < 86_400,
                  lines.last.map({ start >= $0.start }) ?? true else { return nil }
            let declaredEnd = start + duration
            let bodyRange = NSRange(location: match.range.length, length: range.length - match.range.length)
            var words: [LyricWord] = []
            var originalPieces: [String] = []
            let tokens = token.matches(in: raw, range: bodyRange)
            guard let first = tokens.first, first.range.location == bodyRange.location, tokens.count <= 256 else { return nil }
            for item in tokens {
                guard let wordStart = number(item, 1, raw).map({ $0 / 1000 }),
                      let wordDuration = number(item, 2, raw).map({ $0 / 1000 }),
                      let textRange = Range(item.range(at: 3), in: raw) else { return nil }
                let wordText = String(raw[textRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard wordText.range(of: #"\(-?\d+,"#, options: .regularExpression) == nil else { return nil }
                if !wordText.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) {
                    guard wordDuration >= 0, wordStart >= start - 0.05, wordStart <= declaredEnd + 0.05 else { return nil }
                    // Authored zero-length punctuation marks are formatting,
                    // not sung words. Preserve them in the original body.
                    originalPieces.append(String(raw[textRange])); continue
                }
                guard !wordText.isEmpty, wordDuration > 0,
                      wordStart >= start - 0.05, wordStart < declaredEnd + 0.05,
                      wordStart + wordDuration <= declaredEnd + 0.5,
                      words.last.map({ wordStart >= $0.start }) ?? true else { return nil }
                words.append(.init(text: wordText, start: max(start, wordStart), end: wordStart + wordDuration))
                originalPieces.append(String(raw[textRange]))
            }
            guard !words.isEmpty else { return nil }
            lines.append(.init(words: words, start: start, end: max(declaredEnd, words.last?.end ?? declaredEnd), originalText: originalPieces.joined().trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        let genuine = LyricsTimingQuality.hasWordGranularity(lines)
        return lines.isEmpty ? nil : TimedLyrics(lines: genuine ? lines : expandPhraseCues(lines), source: genuine ? source : source.replacingOccurrences(of: "word timing", with: "estimated words from phrase timing"), isWordSynced: genuine)
    }

    /// Supports repeated line timestamps, LRC offsets and Enhanced LRC word timestamps.
    static func lrc(_ text: String, duration: Double? = nil, source: String = "LRCLIB") -> TimedLyrics? {
        let timestamp = regex(#"\[(\d+):(\d{1,2}(?:[\.:]\d+)?)\]"#)
        let offsetRegex = regex(#"(?i)\[offset:([+-]?\d+)\]"#)
        let offset = offsetRegex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            .flatMap { number($0, 1, text) }.map { -$0 / 1000 } ?? 0
        struct Entry {
            let start: Double
            let text: String
            let enhanced: [LyricWord]
        }
        var entries: [Entry] = []
        for raw in text.components(separatedBy: .newlines) {
            let matches = timestamp.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
            guard let last = matches.last, let lastRange = Range(last.range, in: raw) else { continue }
            let content = String(raw[lastRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let enhanced = enhancedWords(content, offset: offset)
            let displayText = content.replacingOccurrences(of: #"<\d+:\d{1,2}(?:\.\d+)?>"#, with: "", options: .regularExpression)
            let originalTime = matches.first.flatMap { first in
                number(first, 1, raw).flatMap { minutes in
                    lrcSeconds(first, 2, raw).map { max(0, minutes * 60 + $0 + offset) }
                }
            } ?? 0
            for match in matches {
                guard let minutes = number(match, 1, raw), let seconds = lrcSeconds(match, 2, raw), seconds < 60 else { continue }
                let time = max(0, minutes * 60 + seconds + offset)
                guard time < 86_400 else { continue }
                // Repeated enhanced lines need their own relative offset.
                let adjustment = time - originalTime
                let repeated = enhanced.map { LyricWord(text: $0.text, start: $0.start + adjustment, end: $0.end + adjustment, timing: $0.timing) }
                entries.append(.init(start: time, text: displayText, enhanced: repeated))
            }
        }
        entries.sort { $0.start < $1.start }
        var lines: [LyricLine] = []
        var allEnhanced = true
        for (index, entry) in entries.enumerated() where !entry.text.isEmpty {
            let next = entries.dropFirst(index + 1).first { $0.start > entry.start }?.start
            let naturalEnd = min(next ?? duration ?? entry.start + 5, entry.start + 15)
            let end = max(entry.start + 0.05, naturalEnd)
            let words: [LyricWord]
            if !entry.enhanced.isEmpty {
                words = entry.enhanced.enumerated().map { item in
                    let next = item.offset + 1 < entry.enhanced.count ? entry.enhanced[item.offset + 1].start : end
                    let wordEnd = item.element.end > item.element.start ? item.element.end : next
                    return .init(text: item.element.text, start: item.element.start, end: max(item.element.start + 0.02, wordEnd))
                }
            } else {
                allEnhanced = false
                let pieces = estimatedTokens(entry.text)
                guard !pieces.isEmpty else { continue }
                let weights = pieces.map { piece in
                    Double(max(1, piece.filter { character in
                        character.unicodeScalars.contains { CharacterSet.letters.union(.decimalDigits).contains($0) }
                    }.count))
                }
                let total = weights.reduce(0, +)
                var cursor = entry.start
                words = zip(pieces, weights).map { piece, weight in
                    let wordEnd = cursor + (end - entry.start) * weight / total
                    defer { cursor = wordEnd }
                    return .init(text: piece, start: cursor, end: wordEnd)
                }
            }
            let plain = entry.text.replacingOccurrences(of: #"<\d+:\d{1,2}(?:\.\d+)?>"#, with: "", options: .regularExpression)
            lines.append(.init(words: words, start: entry.start, end: max(end, words.last?.end ?? end), originalText: plain))
        }
        let genuine = allEnhanced && LyricsTimingQuality.hasWordGranularity(lines)
        return lines.isEmpty ? nil : TimedLyrics(lines: genuine ? lines : expandPhraseCues(lines), source: genuine ? source + " · word timing" : source + " · estimated words", isWordSynced: genuine)
    }

    private static func enhancedWords(_ text: String, offset: Double) -> [LyricWord] {
        let pattern = regex(#"<(\d+):(\d{1,2}(?:\.\d+)?)>([^<]*)"#)
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let first = matches.first, let firstRange = Range(first.range, in: text),
              text[..<firstRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return matches.enumerated().compactMap { index, item in
            guard let minutes = number(item, 1, text), let seconds = number(item, 2, text), seconds < 60,
                  let textRange = Range(item.range(at: 3), in: text) else { return nil }
            let word = String(text[textRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return nil }
            let start = max(0, minutes * 60 + seconds + offset)
            let next = index + 1 < matches.count ? matches[index + 1] : nil
            let end = next.flatMap { item in
                number(item, 1, text).flatMap { minute in number(item, 2, text).map { minute * 60 + $0 + offset } }
            } ?? start
            return .init(text: word, start: start, end: end)
        }
    }

    /// Foundation's Unicode word boundaries preserve contractions and split
    /// unspaced languages. Punctuation stays visible with a neighboring word;
    /// it never becomes a separate sung word or receives its own time interval.
    static func estimatedTokens(_ text: String) -> [String] {
        var ranges: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { _, range, _, _ in
            // Foundation can enumerate spaces as word ranges in mixed
            // Japanese/Latin text. They are separators, never sung tokens.
            if !text[range].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { ranges.append(range) }
        }
        guard !ranges.isEmpty else { return [] }
        var tokens: [String] = []
        var cursor = text.startIndex
        let opening: Set<Character> = ["(", "[", "{", "“", "‘", "«", "‹", "「", "『", "（"]
        let joiners = CharacterSet(charactersIn: "-'’‑")
        for range in ranges {
            let gap = String(text[cursor..<range.lowerBound])
            let word = String(text[range])
            let punctuation = gap.filter { !$0.isWhitespace }
            if !tokens.isEmpty, !gap.isEmpty, gap.unicodeScalars.allSatisfy({ joiners.contains($0) }) {
                tokens[tokens.count - 1] += gap + word
            } else {
                var prefix = ""
                for mark in punctuation {
                    let openingQuote = (mark == "\"" || mark == "'") && gap.first?.isWhitespace == true
                    if opening.contains(mark) || openingQuote || tokens.isEmpty { prefix.append(mark) }
                    else { tokens[tokens.count - 1].append(mark) }
                }
                tokens.append(prefix + word)
            }
            cursor = range.upperBound
        }
        let trailing = text[cursor...].filter { !$0.isWhitespace }
        tokens[tokens.count - 1] += trailing
        return tokens
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are compile-time constants owned by this parser.
        try! NSRegularExpression(pattern: pattern)
    }

    private static func number(_ match: NSTextCheckingResult, _ index: Int, _ text: String) -> Double? {
        guard let range = Range(match.range(at: index), in: text) else { return nil }
        return Double(text[range])
    }

    private static func lrcSeconds(_ match: NSTextCheckingResult, _ index: Int, _ text: String) -> Double? {
        guard let range = Range(match.range(at: index), in: text) else { return nil }
        return Double(text[range].replacingOccurrences(of: ":", with: "."))
    }
}

enum LyricsMatch {
    struct TitleIdentity: Equatable {
        let base: String
        let versions: [String]
    }

    static func playbackIdentity(for request: LyricsTrackRequest) -> String {
        let title = titleIdentity(request.title, artist: request.artist, album: request.album)
        let credits = artistParts(request.artist).map(normalize).sorted().joined(separator: "&")
        return [request.mediaID ?? "", title.base, title.versions.joined(separator: "\u{1e}"), credits].joined(separator: "\u{1f}")
    }

    static func score(request: LyricsTrackRequest, title: String, artist: String, duration: Double?, album: String? = nil, maximumDurationDifference: Double? = nil) -> Double? {
        let wanted = titleIdentity(request.title, artist: request.artist, album: request.album)
        let candidate = titleIdentity(title, artist: artist, album: album)
        guard !wanted.base.isEmpty, !candidate.base.isEmpty else { return nil }
        let fullWanted = normalize(removingArtistPrefix(cleanTitle(request.title), artist: request.artist))
        let fullCandidate = normalize(removingArtistPrefix(cleanTitle(title), artist: artist))
        let sameFullName = fullWanted == fullCandidate || fullWanted.replacingOccurrences(of: " ", with: "") == fullCandidate.replacingOccurrences(of: " ", with: "")
        let literalMatch = sameFullName && !titleIdentity(request.title, artist: request.artist).versions.isEmpty && !titleIdentity(title, artist: artist).versions.isEmpty
        let baseMatch = wanted.base == candidate.base || wanted.base.replacingOccurrences(of: " ", with: "") == candidate.base.replacingOccurrences(of: " ", with: "")
        // An unbracketed named remix can be identical to its bracketed spelling.
        // Require every name/version token in that case; never fuzzy-match it.
        guard literalMatch || (baseMatch && wanted.versions == candidate.versions) else { return nil }
        let titleScore = 1.0
        let artistScore = artistSimilarity(request.artist, artist)
        guard artistScore > 0 else { return nil }
        if maximumDurationDifference != nil {
            guard let expected = request.duration, let actual = duration,
                  expected.isFinite, actual.isFinite, expected > 0, actual > 0 else { return nil }
        }
        var durationScore = 0.5
        if let expected = request.duration, let actual = duration,
           expected.isFinite, actual.isFinite, expected > 0, actual > 0 {
            let delta = abs(expected - actual)
            // Several seconds of a different introduction already make timing
            // visibly wrong. Variant recordings use the tighter duration gate.
            let standardTolerance = wanted.versions.isEmpty ? max(2.5, min(5, expected * 0.015)) : max(2, min(4, expected * 0.01))
            let tolerance = min(standardTolerance, maximumDurationDifference ?? standardTolerance)
            guard delta <= tolerance else { return nil }
            durationScore = max(0, 1 - delta / tolerance)
        }
        let albumScore = request.album.flatMap { wanted in album.map { similarity(normalize(wanted), normalize($0)) } } ?? 0
        return titleScore * 5 + artistScore * 3 + durationScore + albumScore * 0.2
    }

    /// Broader queries improve recall; `score` still verifies the original full
    /// version and artist against every result before it can be displayed.
    static func searchTitles(for request: LyricsTrackRequest) -> [String] {
        let full = removingArtistPrefix(cleanTitle(request.title), artist: request.artist)
        let identity = titleIdentity(request.title, artist: request.artist, album: request.album)
        let canonical = ([identity.base] + identity.versions).joined(separator: " ")
        var seen = Set<String>()
        return [full, canonical, identity.base].filter { !normalize($0).isEmpty && seen.insert(normalize($0)).inserted }
    }

    static func searchArtist(_ artist: String) -> String {
        artistParts(artist).first ?? cleanArtist(artist)
    }

    static func samePrimaryArtist(_ lhs: String, _ rhs: String) -> Bool {
        guard let left = artistParts(lhs).first, let right = artistParts(rhs).first else { return false }
        let a = normalize(left), b = normalize(right)
        return !a.isEmpty && a == b
    }

    static func videoTitleCandidate(_ raw: String, request: LyricsTrackRequest) -> String? {
        let parts = raw.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard var title = parts.first, !title.isEmpty else { return nil }
        title = title.replacingOccurrences(of: #"(?i)\s+(?:(?:full|official|hd|hq|4k)\s+)*(?:music\s+video|video\s+song|full\s+song|lyric\s+video|lyrical(?:\s+video)?|audio(?:\s+song)?|lyrics?|video)(?:\s+(?:hd|hq|4k))*\s*$"#, with: "", options: .regularExpression)
        for part in parts.dropFirst() where hasVersionMarker(part) {
            // Pipe-separated album/actor credits are common in music videos;
            // only explicit edition segments become part of the song title.
            if normalize(part).count < 80 { title += " (" + part + ")" }
        }
        let wanted = titleIdentity(request.title, artist: request.artist, album: request.album)
        let actual = titleIdentity(title, artist: request.artist)
        guard !actual.base.isEmpty,
              wanted.base == actual.base || wanted.base.replacingOccurrences(of: " ", with: "") == actual.base.replacingOccurrences(of: " ", with: "") else { return nil }
        return title
    }

    static func titleIdentity(_ title: String, artist: String = "", album: String? = nil) -> TitleIdentity {
        let identity = splitTitle(removingArtistPrefix(cleanTitle(title), artist: artist))
        // Single-release metadata often puts the edition only in its album
        // name. Use it only when the album names this exact song, never infer a
        // song version from an arbitrary album containing the word "live".
        if identity.versions.isEmpty, let album {
            let albumIdentity = splitTitle(cleanTitle(album))
            if albumIdentity.base == identity.base, !albumIdentity.versions.isEmpty { return albumIdentity }
        }
        return identity
    }

    private static func splitTitle(_ title: String) -> TitleIdentity {
        let mutable = NSMutableString(string: title)
        let bracket = try! NSRegularExpression(pattern: #"[\(\[]([^\)\]]+)[\)\]]"#)
        var versions: [String] = []
        for item in bracket.matches(in: title, range: NSRange(title.startIndex..., in: title)).reversed() {
            let detail = (title as NSString).substring(with: item.range(at: 1))
            if hasVersionMarker(detail) {
                versions.append(canonicalVersion(detail))
                mutable.replaceCharacters(in: item.range, with: " ")
            } else if detail.range(of: #"(?i)^\s*(?:feat(?:uring)?\.?|ft\.?)\s"#, options: .regularExpression) != nil {
                mutable.replaceCharacters(in: item.range, with: " ")
            }
        }
        var remaining = mutable as String
        let separators = try! NSRegularExpression(pattern: #"\s+[-–—|]\s+"#)
        for item in separators.matches(in: remaining, range: NSRange(remaining.startIndex..., in: remaining)).reversed() {
            let suffix = (remaining as NSString).substring(from: item.range.location + item.range.length)
            if hasVersionMarker(suffix) {
                versions.append(canonicalVersion(suffix))
                remaining = (remaining as NSString).substring(to: item.range.location)
            }
        }
        // Handle common unbracketed upload labels without stripping arbitrary
        // words from the song name or guessing a remixer's identity.
        let trailing = try! NSRegularExpression(pattern: #"(?i)\s+((?:slowed(?:\s+down)?|sped[\s-]*up|speed[\s-]*up|nightcore|remix|reverb|instrumental|acoustic|radio\s+edit|extended(?:\s+mix)?|redux|reprise|8d)(?:\s*(?:\+|&|and)\s*(?:reverb|slowed))?)\s*$"#)
        if let item = trailing.firstMatch(in: remaining, range: NSRange(remaining.startIndex..., in: remaining)) {
            let detail = (remaining as NSString).substring(with: item.range(at: 1))
            versions.append(canonicalVersion(detail))
            remaining = (remaining as NSString).substring(to: item.range.location)
        }
        return TitleIdentity(base: normalize(remaining), versions: Array(Set(versions.filter { !$0.isEmpty })).sorted())
    }

    private static func hasVersionMarker(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(?:remix|mix|live|acoustic|instrumental|karaoke|cover|slowed|slower|sped|speed[\s-]*up|spedup|nightcore|reverb|8d|edit|version|remaster(?:ed)?|extended|mashup|bootleg|redux|reprise|clean|explicit|mono|stereo)\b"#, options: .regularExpression) != nil
    }

    private static func canonicalVersion(_ text: String) -> String {
        var result = normalize(text)
        for (pattern, replacement) in [
            (#"\b(?:spedup|speedup|speed up|sped up)\b"#, "sped up"),
            (#"\bslowed down\b"#, "slowed"),
            (#"\bremastered\b"#, "remaster"),
            (#"\bmix\b"#, "remix"),
            (#"\b(?:official|music|video|audio|lyrics?|visualizer|version|and|with|hq|hd|4k)\b"#, ""),
        ] { result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
        let canonical = normalize(result)
        return canonical.isEmpty ? normalize(text) : canonical
    }

    static func cleanTitle(_ title: String) -> String {
        let mutable = NSMutableString(string: title)
        let bracket = try! NSRegularExpression(pattern: #"[\(\[]([^\)\]]+)[\)\]]"#)
        for item in bracket.matches(in: title, range: NSRange(title.startIndex..., in: title)).reversed() {
            let detail = (title as NSString).substring(with: item.range(at: 1))
            if !hasVersionMarker(detail), detail.range(of: #"(?i)\b(?:official|lyrics?|music video|audio|visualizer|hd|hq|4k)\b"#, options: .regularExpression) != nil {
                mutable.replaceCharacters(in: item.range, with: " ")
            }
        }
        return (mutable as String)
            .replacingOccurrences(of: #"(?i)\s*[-–—|]\s*(?:official\s+)?(?:music\s+video|audio|lyrics?|lyric\s+video|visualizer)(?:\s+(?:video|hd|hq|4k))*\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanArtist(_ artist: String) -> String {
        artist.replacingOccurrences(of: #"(?i)\s*[-–—]\s*topic$|vevo$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removingArtistPrefix(_ title: String, artist: String) -> String {
        let separator = try! NSRegularExpression(pattern: #"\s+[-–—|]\s+"#)
        guard let item = separator.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) else { return title }
        let prefix = (title as NSString).substring(to: item.range.location)
        guard artistSimilarity(prefix, artist) > 0 else { return title }
        return (title as NSString).substring(from: item.range.location + item.range.length)
    }

    private static func artistParts(_ artist: String) -> [String] {
        cleanArtist(artist).components(separatedBy: try! NSRegularExpression(pattern: #"(?i)\s+(?:feat(?:uring)?\.?|ft\.?)\s+|\s*[,&;]\s*|\s+[x×]\s+"#))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static func artistSimilarity(_ lhs: String, _ rhs: String) -> Double {
        let a = normalize(cleanArtist(lhs)), b = normalize(cleanArtist(rhs))
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b || a.replacingOccurrences(of: " ", with: "") == b.replacingOccurrences(of: " ", with: "") { return 1 }
        let left = artistParts(lhs).map(normalize), right = artistParts(rhs).map(normalize)
        // Match complete credited names, not a shared first name or surname.
        if left.first == right.first { return 0.95 }
        if !Set(left).intersection(right).isEmpty { return 0.8 }
        return 0
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func similarity(_ lhs: String, _ rhs: String) -> Double {
        if lhs == rhs || lhs.replacingOccurrences(of: " ", with: "") == rhs.replacingOccurrences(of: " ", with: "") { return 1 }
        let a = Set(lhs.split(separator: " ")), b = Set(rhs.split(separator: " "))
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(max(a.count, b.count))
    }
}

private extension String {
    func components(separatedBy expression: NSRegularExpression) -> [String] {
        let string = self as NSString
        var cursor = 0
        var parts: [String] = []
        for item in expression.matches(in: self, range: NSRange(startIndex..., in: self)) {
            parts.append(string.substring(with: NSRange(location: cursor, length: item.range.location - cursor)))
            cursor = item.range.location + item.range.length
        }
        parts.append(string.substring(from: cursor))
        return parts
    }
}

enum LyricsTimingQuality {
    /// Word-array keys alone do not establish actual word granularity.
    static func hasWordGranularity(_ lines: [LyricLine]) -> Bool {
        guard !lines.isEmpty else { return false }
        return lines.allSatisfy { line in
            guard !line.words.isEmpty else { return false }
            return line.words.allSatisfy { word in
                if word.text.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#, options: .regularExpression) != nil {
                    let latinWords = LyricsParser.estimatedTokens(word.text).filter { $0.range(of: #"\p{Latin}"#, options: .regularExpression) != nil }.count
                    return latinWords <= 1 && NativeLyricsTimingAssist.lexicalValues(word.text).count <= 4
                }
                return LyricsParser.estimatedTokens(word.text).count <= 1
            }
        }
    }

    static func isUsable(_ lyrics: TimedLyrics, duration: Double?) -> Bool {
        guard !lyrics.isUntimed, !lyrics.lines.isEmpty, !lyrics.words.isEmpty else { return false }
        let limit = duration.flatMap { $0.isFinite && $0 > 0 ? $0 + 2 : nil } ?? 86_400
        for line in lyrics.lines {
            guard line.start.isFinite, line.end.isFinite, line.start >= 0, line.end > line.start,
                  line.start < limit, !line.words.isEmpty else { return false }
            var previous = line.start
            for word in line.words {
                guard !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      word.start.isFinite, word.end.isFinite, word.start >= previous,
                      word.end > word.start, word.end <= limit else { return false }
                previous = word.start
            }
        }
        return true
    }

    static func isUsableUntimed(_ lyrics: TimedLyrics) -> Bool {
        lyrics.isUntimed && !lyrics.isWordSynced && !lyrics.lines.isEmpty && lyrics.lines.count <= 1_200
            && lyrics.lines.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && lyrics.lines.allSatisfy { $0.words.isEmpty && $0.start == 0 && $0.end == 0 && $0.text.count <= 2_000 }
    }
}

/// Complete ordered text alignment, independent of editorial line breaks and
/// CJK tokenizer grouping. Every published cue retains an existing source
/// boundary; this never stretches a recording or invents new word times.
enum NativeLyricsTimingAssist {
    static func lexicalValues(_ text: String) -> [String] { units(text).map(\.value) }
    static func hasCoherentSourceCues(_ lyrics: TimedLyrics) -> Bool { orderedSourceWords(lyrics) != nil }

    static func plainEvidence(_ lyrics: TimedLyrics) -> TimedLyrics {
        TimedLyrics(lines: lyrics.lines.map { LyricLine(words: [], start: 0, end: 0, originalText: $0.text) },
                    source: lyrics.source.replacingOccurrences(of: " · native line timing", with: ""),
                    isWordSynced: false, isUntimed: true, provenance: lyrics.provenance)
    }

    /// Real exact-video LINE clocks are stronger recording evidence than text.
    /// Match complete ordered lexical positions across editorial line breaks,
    /// calibrate one robust constant offset, and reject drift. No cue is warped.
    static func anchoredToNativeLines(native: TimedLyrics, catalog: TimedLyrics, duration: Double?, catalogDuration: Double?) -> TimedLyrics? {
        guard !native.isUntimed, !native.isWordSynced, native.source.contains("native line timing"),
              validRecording(native: plainEvidence(native), catalog: catalog, duration: duration, catalogDuration: catalogDuration),
              let words = orderedSourceWords(catalog) else { return nil }
        let nativeValues = lexicalValues(native.lines.map(\.text).joined(separator: "\n"))
        guard nativeValues == words.flatMap(\.1) else { return nil }
        var cursor = 0, boundaries: [Int: Double] = [:]
        for (word, values) in words { boundaries[cursor] = word.start; cursor += values.count }
        cursor = 0
        var pairs: [(Double, Double)] = []
        for line in native.lines {
            let values = lexicalValues(line.text)
            if values.count >= 2, let time = boundaries[cursor] { pairs.append((time, line.start - time)) }
            cursor += values.count
        }
        guard pairs.count >= 3, let first = pairs.first, let last = pairs.last,
              last.0 - first.0 >= max(15, ((catalog.words.last?.end ?? 0) - (catalog.words.first?.start ?? 0)) * 0.4) else { return nil }
        func median(_ values: [Double]) -> Double { let sorted = values.sorted(); return sorted[sorted.count / 2] }
        let offsets = pairs.map(\.1), offset = median(offsets), residual = offsets.map { abs($0 - offset) }.sorted()
        let third = max(1, offsets.count / 3)
        guard abs(offset) <= 8, residual.last! <= 0.6,
              residual[Int(Double(residual.count - 1) * 0.9)] <= 0.35,
              abs(median(Array(offsets.prefix(third))) - median(Array(offsets.suffix(third)))) <= 0.25 else { return nil }
        let lines = catalog.lines.map { line in
            LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start + offset, end: $0.end + offset, timing: $0.timing) },
                      start: line.start + offset, end: line.end + offset, originalText: line.text)
        }
        let prior = catalog.provenance
        let calibrated = TimedLyrics(lines: lines, source: catalog.source + " · calibrated to native line clocks", isWordSynced: catalog.isWordSynced,
                                     provenance: .init(provider: prior?.provider ?? .unknown, format: prior?.format ?? "source cues", recordID: prior?.recordID,
                                                       sourceURL: prior?.sourceURL, verification: .crossSourceAnchors,
                                                       calibrationReference: "YouTube Music exact-video line clocks", offsetSeconds: offset))
        return align(native: plainEvidence(native), catalog: calibrated, duration: duration, catalogDuration: catalogDuration)
    }
    private struct Unit {
        let value: String
        let range: Range<String.Index>
        let line: Int
    }
    private struct Cue {
        let word: LyricWord
        let firstLine: Int
        let lastLine: Int
    }
    private static func normalized(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
    }
    private static func sectionHeader(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).range(of:
            #"(?i)^\[(?:intro|verse|pre[ -]?chorus|chorus|post[ -]?chorus|bridge|outro|interlude|instrumental|refrain|hook|サビ|コーラス|ブリッジ|イントロ|アウトロ|間奏|Aメロ|Bメロ)(?:\s+\d+)?(?:\s*:\s*[^\[\]\n]{1,80})?\]$"#,
            options: .regularExpression) != nil
    }
    private static func cjk(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x3400...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v)
                || (0x20000...0x323AF).contains(v) || (0x3040...0x30FF).contains(v)
                || (0x31F0...0x31FF).contains(v) || (0xFF66...0xFF9F).contains(v)
                || (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v)
        }
    }
    private static func lexical(_ character: Character) -> Bool {
        character.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) || CharacterSet.nonBaseCharacters.contains($0) }
    }
    private static func units(_ body: String) -> [Unit] {
        var result: [Unit] = [], line = 0, cursor = body.startIndex
        while cursor < body.endIndex {
            let end = body[cursor...].firstIndex(of: "\n") ?? body.endIndex
            if !sectionHeader(String(body[cursor..<end])) {
                var index = cursor, run: String.Index?
                func flush(_ upper: String.Index) {
                    if let lower = run {
                        let value = normalized(String(body[lower..<upper]))
                        if !value.isEmpty { result.append(Unit(value: value, range: lower..<upper, line: line)) }
                    }
                    run = nil
                }
                while index < end {
                    let character = body[index], next = body.index(after: index)
                    if cjk(character) && lexical(character) {
                        flush(index)
                        result.append(Unit(value: normalized(String(character)), range: index..<next, line: line))
                    } else if lexical(character) { if run == nil { run = index } }
                    else if (character == "'" || character == "’"), run != nil, next < end, lexical(body[next]), !cjk(body[next]) {
                        // Apostrophe spelling differs between catalogs. Keep
                        // the native character while comparing the same word.
                    } else { flush(index) }
                    index = next
                }
                flush(end)
            }
            if end == body.endIndex { break }
            cursor = body.index(after: end); line += 1
        }
        return result
    }
    private static func validRecording(native: TimedLyrics, catalog: TimedLyrics, duration: Double?, catalogDuration: Double?) -> Bool {
        guard LyricsTimingQuality.isUsableUntimed(native), LyricsTimingQuality.isUsable(catalog, duration: duration),
              let duration, let catalogDuration, duration.isFinite, catalogDuration.isFinite, duration > 0,
              abs(duration - catalogDuration) <= 1 else { return false }
        return true
    }
    private static func decorated(_ range: Range<String.Index>, in body: String) -> String {
        let opening: Set<Character> = ["(", "[", "{", "“", "‘", "«", "‹", "「", "『", "（", "\""]
        var lower = range.lowerBound, upper = range.upperBound
        while lower > body.startIndex {
            let previous = body.index(before: lower), mark = body[previous]
            guard opening.contains(mark) else { break }
            lower = previous
        }
        while upper < body.endIndex {
            let mark = body[upper]
            guard !mark.isWhitespace, !lexical(mark), !opening.contains(mark) else { break }
            upper = body.index(after: upper)
        }
        return String(body[lower..<upper])
    }

    private static func orderedSourceWords(_ catalog: TimedLyrics) -> [(LyricWord, [String])]? {
        var result: [(LyricWord, [String])] = []
        var previousEnd = -Double.infinity
        for line in catalog.lines {
            if sectionHeader(line.text) || units(line.text).isEmpty { continue }
            guard line.start + 0.000_001 >= previousEnd,
                  let first = line.words.first, let last = line.words.last,
                  first.start + 0.000_001 >= line.start, last.end <= line.end + 0.000_001 else { return nil }
            previousEnd = line.end
            var previousWordEnd = line.start
            for word in line.words {
                guard word.start + 0.000_001 >= previousWordEnd, word.end <= line.end + 0.000_001 else { return nil }
                previousWordEnd = word.end
            }
            let words = line.words.map { ($0, units($0.text).map(\.value)) }.filter { !$0.1.isEmpty }
            guard words.flatMap(\.1) == units(line.text).map(\.value) else { return nil }
            result.append(contentsOf: words)
        }
        return result.isEmpty ? nil : result
    }

    static func align(native: TimedLyrics, catalog: TimedLyrics, duration: Double?, catalogDuration: Double?) -> TimedLyrics? {
        guard validRecording(native: native, catalog: catalog, duration: duration, catalogDuration: catalogDuration),
              let sourceWords = orderedSourceWords(catalog) else { return nil }
        let original = native.lines.map(\.text)
        let body = original.joined(separator: "\n"), nativeUnits = units(body)
        guard !nativeUnits.isEmpty else { return nil }
        guard sourceWords.flatMap(\.1) == nativeUnits.map(\.value) else { return nil }
        var cursor = 0, cues: [Cue] = []
        for (source, values) in sourceWords {
            let first = nativeUnits[cursor], last = nativeUnits[cursor + values.count - 1]
            let text = decorated(first.range.lowerBound..<last.range.upperBound, in: body)
            // A non-sung heading must never acquire a word cue merely because
            // it falls between parts of a differently tokenized source word.
            guard !text.components(separatedBy: "\n").contains(where: sectionHeader) else { return nil }
            cues.append(Cue(word: LyricWord(text: text, start: source.start, end: source.end, timing: source.timing), firstLine: first.line, lastLine: last.line))
            cursor += values.count
        }
        var groups: [(firstLine: Int, lastLine: Int, words: [LyricWord])] = []
        for cue in cues {
            if let last = groups.indices.last, cue.firstLine <= groups[last].lastLine {
                groups[last].lastLine = max(groups[last].lastLine, cue.lastLine); groups[last].words.append(cue.word)
            } else { groups.append((cue.firstLine, cue.lastLine, [cue.word])) }
        }
        var output: [LyricLine] = []
        for (ordinal, group) in groups.enumerated() {
            let startIndex = ordinal == 0 ? 0 : group.firstLine
            let endIndex = ordinal + 1 < groups.count ? groups[ordinal + 1].firstLine : original.count
            output.append(LyricLine(words: group.words, start: group.words.first!.start, end: group.words.last!.end,
                                    originalText: original[startIndex..<endIndex].joined(separator: "\n")))
        }
        guard !output.isEmpty else { return nil }
        guard output.map(\.text).joined(separator: "\n") == original.joined(separator: "\n") else { return nil }
        return TimedLyrics(lines: output, source: native.source + " · timing from " + catalog.source,
                           isWordSynced: catalog.isWordSynced, provenance: catalog.provenance)
    }

    /// A separate catalog body can tolerate a few editorial text differences.
    /// It never applies approximate timestamps to the original native words.
    /// Complete substantive lines/sections and their order remain mandatory.
    static func catalogAlternative(native: TimedLyrics, catalog: TimedLyrics, duration: Double?, catalogDuration: Double?) -> TimedLyrics? {
        guard validRecording(native: native, catalog: catalog, duration: duration, catalogDuration: catalogDuration),
              orderedSourceWords(catalog) != nil else { return nil }
        let originalBody = native.lines.map(\.text).joined(separator: "\n"), otherBody = catalog.lines.map(\.text).joined(separator: "\n")
        guard originalBody.utf8.count <= 100_000, otherBody.utf8.count <= 100_000 else { return nil }
        let original = units(originalBody), other = units(otherBody)
        let n = original.count, m = other.count
        // Native/catalog payload limits alone are too large for quadratic work.
        // UInt16 is safe under this independent lexical/cell allocation limit.
        guard n >= 40, m >= 40, n <= 2_000, m <= 2_000, n * m <= 1_000_000 else { return nil }
        let width = m + 1
        var table = [UInt16](repeating: 0, count: (n + 1) * width)
        for i in 0..<n {
            for j in 0..<m {
                let index = (i + 1) * width + j + 1
                table[index] = original[i].value == other[j].value
                    ? table[i * width + j] + 1 : max(table[i * width + j + 1], table[(i + 1) * width + j])
            }
        }
        let common = Int(table[n * width + m]), edits = n + m - common * 2
        guard edits > 0, edits <= 12, common * 100 >= n * 97, common * 100 >= m * 97 else { return nil }
        var suffix = [UInt16](repeating: 0, count: (n + 1) * width)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                suffix[i * width + j] = original[i].value == other[j].value
                    ? suffix[(i + 1) * width + j + 1] + 1 : max(suffix[(i + 1) * width + j], suffix[i * width + j + 1])
            }
        }
        var a = n, b = m, matchedOriginal = Set<Int>(), matchedOther = Set<Int>()
        while a > 0, b > 0 {
            if original[a - 1].value == other[b - 1].value {
                matchedOriginal.insert(a - 1); matchedOther.insert(b - 1); a -= 1; b -= 1
            } else if table[(a - 1) * width + b] >= table[a * width + b - 1] { a -= 1 }
            else { b -= 1 }
        }
        // A single tiny vocal interjection line may be absent from catalog text.
        // Meaningful hooks such as “na/yeah/hey” are deliberately not exceptions.
        let interjections: Set<String> = ["oh", "ooh", "oooh", "ah", "aah", "ahh", "uh", "mm", "mmm", "hmm", "woah", "whoa", "woo"]
        let unmatchedOriginal = original.indices.filter { !matchedOriginal.contains($0) }.map { original[$0].value }
        let unmatchedOther = other.indices.filter { !matchedOther.contains($0) }.map { other[$0].value }
        guard Set(unmatchedOriginal.filter { !interjections.contains($0) })
            .intersection(unmatchedOther.filter { !interjections.contains($0) }).isEmpty else { return nil }
        var adlibLines = 0
        for (side, entry) in [(original, matchedOriginal), (other, matchedOther)].enumerated() {
            let (sequence, matched) = entry
            var counts: [Int: (total: Int, matched: Int)] = [:]
            var byLine: [Int: [String]] = [:], run: [String] = []
            var ranges: [Int: Range<Int>] = [:]
            for (index, unit) in sequence.enumerated() {
                let old = counts[unit.line] ?? (0, 0)
                counts[unit.line] = (old.total + 1, old.matched + (matched.contains(index) ? 1 : 0))
                byLine[unit.line, default: []].append(unit.value)
                ranges[unit.line] = (ranges[unit.line]?.lowerBound ?? index)..<(index + 1)
                if matched.contains(index) { run.removeAll(keepingCapacity: true) }
                else {
                    run.append(unit.value)
                    guard run.count <= 3 else { return nil }
                }
            }
            for (line, count) in counts {
                let range = ranges[line]!
                // Reject a whole substantive line that ANY optimal alignment
                // could omit. A single traceback can hide a duplicated suffix
                // by matching its new copy and skipping words inside an older
                // line instead. Prefix+suffix scores expose that ambiguity.
                let canOmit: Bool
                if side == 0 {
                    canOmit = (0...m).contains { Int(table[range.lowerBound * width + $0]) + Int(suffix[range.upperBound * width + $0]) == common }
                } else {
                    canOmit = (0...n).contains { Int(table[$0 * width + range.lowerBound]) + Int(suffix[$0 * width + range.upperBound]) == common }
                }
                if count.matched == 0 || canOmit {
                    guard count.total <= 3, byLine[line]!.allSatisfy({ interjections.contains($0) }) else { return nil }
                    adlibLines += 1
                    guard adlibLines <= 1 else { return nil }
                } else if count.matched * 2 < count.total { return nil }
            }
        }
        return TimedLyrics(lines: catalog.lines, source: catalog.source + " · catalog lyrics; YouTube Music text differs",
                           isWordSynced: catalog.isWordSynced, provenance: catalog.provenance)
    }
}

struct LyricsCandidate: Codable, Sendable {
    let lyrics: TimedLyrics
    let matchScore: Double
    let recordedDuration: Double?
    let recordingArtist: String?
    let recordingTitle: String?
    let recordingAlbum: String?

    init(lyrics: TimedLyrics, matchScore: Double, recordedDuration: Double?, recordingArtist: String? = nil, recordingTitle: String? = nil, recordingAlbum: String? = nil) {
        self.lyrics = lyrics; self.matchScore = matchScore; self.recordedDuration = recordedDuration; self.recordingArtist = recordingArtist
        self.recordingTitle = recordingTitle; self.recordingAlbum = recordingAlbum
    }
}

enum LyricsCandidateSelection {
    static func best(_ candidates: [LyricsCandidate]) -> LyricsCandidate? {
        candidates.max { left, right in
            if left.lyrics.timingQualityRank != right.lyrics.timingQualityRank { return left.lyrics.timingQualityRank < right.lyrics.timingQualityRank }
            if abs(left.matchScore - right.matchScore) > 0.0001 { return left.matchScore < right.matchScore }
            let leftSpan = (left.lyrics.words.last?.end ?? 0) - (left.lyrics.words.first?.start ?? 0)
            let rightSpan = (right.lyrics.words.last?.end ?? 0) - (right.lyrics.words.first?.start ?? 0)
            if abs(leftSpan - rightSpan) > 0.01 { return leftSpan < rightSpan }
            return left.lyrics.source > right.lyrics.source
        }
    }

    static func canFinishEarly(_ candidate: LyricsCandidate, for request: LyricsTrackRequest) -> Bool {
        guard candidate.lyrics.isWordSynced, candidate.matchScore >= 8.95,
              let expected = request.duration, let actual = candidate.recordedDuration else { return false }
        return expected.isFinite && actual.isFinite && abs(expected - actual) <= 0.25
    }
}

enum LyricsCacheIdentity {
    static func canReuse(stored: LyricsTrackRequest, for current: LyricsTrackRequest) -> Bool {
        guard stored.mediaID == current.mediaID else { return false }
        if current.duration != nil && stored.duration == nil { return false }
        let gate = current.duration != nil && stored.duration != nil ? 1.0 : nil
        return LyricsMatch.score(request: current, title: stored.title, artist: stored.artist,
                                 duration: stored.duration, album: stored.album, maximumDurationDifference: gate) != nil
    }
}
