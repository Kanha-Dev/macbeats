import Foundation

struct TTMLLyricsDocument: Sendable {
    let lyrics: TimedLyrics
    let metadata: [String: [String]]
    /// Declared by the source document's body, never copied from a lookup query.
    let recordedDuration: Double?
    /// Adjacent source containers sometimes round the same boundary differently.
    /// Each repair clips only an earlier end by at most two milliseconds.
    let roundingRepairCount: Int
}

/// The AMLL/Apple lyric profile uses song-absolute clock values on paragraphs
/// and inline spans. This deliberately does not guess frame rates or relative
/// time containers from arbitrary TTML documents.
enum TTMLLyricsParser {
    static func parse(_ text: String, source: String = "AMLL TTML DB · word/syllable timing") -> TTMLLyricsDocument? {
        guard text.utf8.count <= 2_000_000,
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { return nil }
        let delegate = Reader(source: source), parser = XMLParser(data: Data(text.utf8))
        parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), !delegate.failed, !delegate.lines.isEmpty else { return nil }
        guard let repaired = repairLineBoundaries(delegate.lines) else { return nil }
        let lines = repaired.lines
        let genuine = lines.allSatisfy { $0.words.allSatisfy { $0.timing == .sourceWord } }
            && LyricsTimingQuality.hasWordGranularity(lines)
        // A coarse span in one line must not replace every other authored word
        // boundary in the document with a fresh line-length estimate.
        let mixed = lines.contains { $0.words.contains { $0.timing == .sourceWord } }
        let label = genuine ? source : source.replacingOccurrences(of: "word/syllable timing", with: mixed ? "source word cues + local estimates" : "estimated words from line timing")
        let lyrics = TimedLyrics(lines: lines,
                                 source: label,
                                 isWordSynced: genuine)
        if let duration = delegate.recordedDuration {
            let limit = duration + 0.002_000_001
            guard lines.allSatisfy({ $0.end <= limit && $0.words.allSatisfy { $0.end <= limit } }) else { return nil }
        }
        guard LyricsTimingQuality.isUsable(lyrics, duration: delegate.recordedDuration) else { return nil }
        return TTMLLyricsDocument(lyrics: lyrics, metadata: delegate.metadata, recordedDuration: delegate.recordedDuration,
                                 roundingRepairCount: repaired.count + delegate.roundingRepairCount)
    }

    private static func repairLineBoundaries(_ input: [LyricLine]) -> (lines: [LyricLine], count: Int)? {
        var result: [LyricLine] = [], count = 0
        for line in input {
            if let previous = result.last {
                guard line.start >= previous.start else { return nil }
                let overlap = previous.end - line.start
                if overlap > 0.000_001 {
                    guard overlap <= 0.002_000_001, let last = previous.words.last else { return nil }
                    var words = previous.words
                    if last.end > line.start {
                        guard line.start > last.start else { return nil }
                        words[words.count - 1] = LyricWord(text: last.text, start: last.start, end: line.start, timing: last.timing)
                    }
                    result[result.count - 1] = LyricLine(words: words, start: previous.start, end: line.start, originalText: previous.originalText)
                    count += 1
                }
            }
            result.append(line)
        }
        return (result, count)
    }

    static func seconds(_ value: String?) -> Double? {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: Double?
        if text.hasSuffix("ms") { result = Double(text.dropLast(2)).map { $0 / 1_000 } }
        else if text.hasSuffix("s") { result = Double(text.dropLast()) }
        // Apple's lyric TTML profile also uses song-absolute decimal seconds.
        // Accept bounded decimal syntax only, not frame counts or exponents.
        else if text.range(of: #"^\d+(?:\.\d+)?$"#, options: .regularExpression) != nil { result = Double(text) }
        else {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard (2...3).contains(parts.count), let last = parts.last.flatMap(Double.init), last >= 0, last < 60 else { return nil }
            let whole = parts.dropLast().compactMap(Int.init)
            guard whole.count == parts.count - 1, whole.allSatisfy({ $0 >= 0 }), parts.count != 3 || whole[1] < 60 else { return nil }
            result = whole.reduce(0.0) { $0 * 60 + Double($1) } * 60 + last
        }
        return result.flatMap { $0.isFinite && $0 >= 0 && $0 < 86_400 ? $0 : nil }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        struct Fragment { var text: String; let start: Double; let end: Double }
        struct Paragraph { let start: Double?; let end: Double?; var text = ""; var fragments: [Fragment] = []; var hasUntimedText = false }
        let source: String
        var lines: [LyricLine] = [], metadata: [String: [String]] = [:], failed = false
        var recordedDuration: Double?
        var roundingRepairCount = 0
        private var stack: [String] = [], ignored: [Bool] = [], nodes = 0
        private var paragraph: Paragraph?, fragment: Fragment?, fragmentDepth: Int?
        private var metadataText: String?, metadataKey: String?

        init(source: String) { self.source = source }
        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
        private func attr(_ attributes: [String: String], _ name: String) -> String? {
            attributes.first { local($0.key) == name }?.value
        }
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
            nodes += 1
            guard nodes <= 50_000, stack.count < 64 else { failed = true; parser.abortParsing(); return }
            let name = local(elementName), role = attr(attributes, "role") ?? ""
            let skip = ignored.last == true || ["x-translation", "x-roman", "x-romanization", "x-bg"].contains(role)
            stack.append(name); ignored.append(skip)
            if name == "meta", let key = attributes["key"], let value = attributes["value"], key.count <= 80, value.count <= 2_000 {
                metadata[key, default: []].append(value)
            }
            if stack.contains("head") {
                if name == "title" { metadataKey = "musicName"; metadataText = "" }
                if name == "name", stack.contains("agent") { metadataKey = "artists"; metadataText = "" }
                return
            }
            guard !skip else { return }
            if name == "body", let declared = attributes["dur"] {
                guard let duration = TTMLLyricsParser.seconds(declared), duration > 0 else { failed = true; parser.abortParsing(); return }
                recordedDuration = duration
            }
            if name == "p" {
                guard paragraph == nil, lines.count < 1_200 else { failed = true; parser.abortParsing(); return }
                paragraph = Paragraph(start: TTMLLyricsParser.seconds(attributes["begin"]), end: TTMLLyricsParser.seconds(attributes["end"]))
            } else if name == "span", paragraph != nil, let start = TTMLLyricsParser.seconds(attributes["begin"]), let end = TTMLLyricsParser.seconds(attributes["end"]) {
                // Nested timed spans would otherwise duplicate primary text.
                guard fragment == nil, end > start else { failed = true; parser.abortParsing(); return }
                fragment = Fragment(text: "", start: start, end: end); fragmentDepth = stack.count
            } else if name == "br", paragraph != nil {
                paragraph?.text.append("\n"); fragment?.text.append("\n")
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard !failed, ignored.last != true else { return }
            if metadataText != nil { metadataText?.append(string); return }
            guard paragraph != nil else { return }
            paragraph?.text.append(string)
            if fragment != nil { fragment?.text.append(string) }
            else if string.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) { paragraph?.hasUntimedText = true }
            else if let count = paragraph?.fragments.count, count > 0 {
                // Word-delimiting spaces may sit outside the timed spans.
                paragraph?.fragments[count - 1].text.append(string)
            }
        }
        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let name = local(elementName)
            defer { if !stack.isEmpty { stack.removeLast() }; if !ignored.isEmpty { ignored.removeLast() } }
            if let key = metadataKey, let text = metadataText, name == "title" || name == "name" {
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty, value.count <= 2_000 { metadata[key, default: []].append(value) }
                metadataKey = nil; metadataText = nil
            }
            guard ignored.last != true else { return }
            if name == "span", fragmentDepth == stack.count, let current = fragment {
                paragraph?.fragments.append(current); fragment = nil; fragmentDepth = nil
            }
            if name == "p", let current = paragraph {
                paragraph = nil
                guard let line = makeLine(current) else { failed = true; parser.abortParsing(); return }
                if let line { lines.append(line) }
            }
        }
        /// Outer optional = malformed; inner nil = empty decorative paragraph.
        private func makeLine(_ value: Paragraph) -> LyricLine?? {
            let text = value.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return .some(nil) }
            guard text.count <= 2_000 else { return nil }
            var fragments = value.fragments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let start = value.start ?? fragments.first?.start, end = value.end ?? fragments.last?.end
            guard let start, let end, end > start else { return nil }
            for index in fragments.indices {
                let fragment = fragments[index]
                guard fragment.start + 0.000_001 >= start, fragment.end > fragment.start, fragment.end <= end + 0.000_001 else { return nil }
                if index > 0 {
                    let previous = fragments[index - 1], overlap = previous.end - fragment.start
                    if overlap > 0.000_001 {
                        guard overlap <= 0.002_000_001, fragment.start > previous.start else { return nil }
                        fragments[index - 1] = Fragment(text: previous.text, start: previous.start, end: fragment.start)
                        roundingRepairCount += 1
                    }
                }
            }
            let covered = fragments.map(\.text).joined().filter { !$0.isWhitespace }
            let complete = !value.hasUntimedText && covered == text.filter { !$0.isWhitespace }
            if !complete || fragments.isEmpty {
                let words = LyricsParser.estimatedWords(text, start: start, end: end)
                return words.isEmpty ? nil : .some(LyricLine(words: words, start: start, end: end, originalText: text))
            }
            // Spaces delimit Latin words; source syllables within a word are
            // joined using their actual first/last boundaries. CJK spans keep
            // their actual source granularity instead of inventing subdivisions.
            var words: [LyricWord] = [], pending: Fragment?
            func appendCue(_ cue: Fragment) {
                let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                if LyricsParser.estimatedTokens(text).count > 1 {
                    words.append(contentsOf: LyricsParser.estimatedWords(text, start: cue.start, end: cue.end))
                } else { words.append(LyricWord(text: text, start: cue.start, end: cue.end, timing: .sourceWord)) }
            }
            func flush() {
                if let pending { appendCue(pending) }
                pending = nil
            }
            for fragment in fragments {
                let cjk = fragment.text.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#, options: .regularExpression) != nil
                if cjk {
                    flush()
                    // Keep authored CJK syllable groups intact. Their bounded
                    // source granularity is checked by LyricsTimingQuality.
                    let sourceWord = LyricWord(text: fragment.text.trimmingCharacters(in: .whitespacesAndNewlines), start: fragment.start, end: fragment.end, timing: .sourceWord)
                    if LyricsTimingQuality.hasWordGranularity([LyricLine(words: [sourceWord], start: sourceWord.start, end: sourceWord.end)]) {
                        words.append(sourceWord)
                    } else { words.append(contentsOf: LyricsParser.estimatedWords(sourceWord.text, start: sourceWord.start, end: sourceWord.end)) }
                    continue
                }
                if fragment.text.first?.isWhitespace == true { flush() }
                if let old = pending { pending = Fragment(text: old.text + fragment.text, start: old.start, end: fragment.end) }
                else { pending = fragment }
                if fragment.text.last?.isWhitespace == true { flush() }
            }
            flush()
            guard !words.isEmpty else { return nil }
            return .some(LyricLine(words: words, start: start, end: end, originalText: text))
        }
    }
}
