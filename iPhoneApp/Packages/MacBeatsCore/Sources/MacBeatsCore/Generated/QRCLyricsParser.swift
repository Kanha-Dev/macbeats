import Foundation

struct QRCLyricsDocument: Sendable {
    let lyrics: TimedLyrics
    let metadata: [String: String]
}

/// QQ's QRC uses song-absolute millisecond timestamps AFTER each text chunk.
/// Container durations occasionally omit a final held note. Only a bounded
/// extension to a real word end before the next line is accepted; word times
/// are never stretched, fabricated, or inferred from the requested duration.
enum QRCLyricsParser {
    static func parse(_ text: String, source: String = "QQ · word timing") -> QRCLyricsDocument? {
        guard text.utf8.count <= 500_000,
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { return nil }
        let reader = Reader(), parser = XMLParser(data: Data(text.utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), !reader.failed, let content = reader.content else { return nil }
        let string = content as NSString
        let metadataPattern = try! NSRegularExpression(pattern: #"\[([A-Za-z][A-Za-z0-9_]{0,31}):([^\]]*)\]"#)
        var metadata: [String: String] = [:]
        for match in metadataPattern.matches(in: content, range: NSRange(location: 0, length: string.length)) {
            let key = string.substring(with: match.range(at: 1)).lowercased()
            let value = string.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.count <= 2_000, metadata[key] == nil || metadata[key] == value else { return nil }
            metadata[key] = value
        }
        // Nonzero offset semantics are not documented by this gateway. Keep
        // the metadata and reject rather than silently shift the entire song.
        if let raw = metadata["offset"] { guard let value = Double(raw), value == 0 else { return nil } }
        let headerPattern = try! NSRegularExpression(pattern: #"\[(\d{1,9}),(\d{1,9})\]"#)
        let wordPattern = try! NSRegularExpression(pattern: #"\((\d{1,9}),(\d{1,9})\)"#)
        let headers = headerPattern.matches(in: content, range: NSRange(location: 0, length: string.length))
        guard !headers.isEmpty, headers.count <= 1_500 else { return nil }
        let prefix = string.substring(to: headers[0].range.location)
        let prefixWithoutMetadata = metadataPattern.stringByReplacingMatches(in: prefix, range: NSRange(prefix.startIndex..., in: prefix), withTemplate: "")
        guard prefixWithoutMetadata.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        func milliseconds(_ match: NSTextCheckingResult, _ field: Int, _ value: NSString) -> Double? {
            guard let result = Double(value.substring(with: match.range(at: field))), result.isFinite, result >= 0, result <= 86_400_000 else { return nil }
            return result / 1_000
        }
        var lines: [LyricLine] = [], previousStart = -1.0
        for (index, header) in headers.enumerated() {
            guard let start = milliseconds(header, 1, string), let duration = milliseconds(header, 2, string),
                  duration > 0, start > previousStart, start + duration <= 86_400 else { return nil }
            previousStart = start
            let upper = index + 1 < headers.count ? headers[index + 1].range.location : string.length
            let body = string.substring(with: NSRange(location: NSMaxRange(header.range), length: upper - NSMaxRange(header.range))) as NSString
            let stamps = wordPattern.matches(in: body as String, range: NSRange(location: 0, length: body.length))
            guard !stamps.isEmpty, stamps.count <= 160 else { return nil }
            let creditText = wordPattern.stringByReplacingMatches(in: body as String, range: NSRange(location: 0, length: body.length), withTemplate: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isInitialCredit(creditText, start: start, index: index, metadata: metadata) {
                if index == 0 { metadata["credittitle"] = creditText }
                continue
            }
            var words: [LyricWord] = [], pieces: [String] = [], cursor = 0, previousWord = start
            for stamp in stamps {
                let raw = body.substring(with: NSRange(location: cursor, length: stamp.range.location - cursor))
                let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !word.isEmpty, word.count <= 256,
                      word.range(of: #"\[\d|\(\d+,\d+\)|[\x00-\x08\x0B\x0C\x0E-\x1F]"#, options: .regularExpression) == nil,
                      let time = milliseconds(stamp, 1, body), let length = milliseconds(stamp, 2, body),
                      length > 0, time >= start, time >= previousWord, time + length <= 86_400 else { return nil }
                words.append(LyricWord(text: word, start: time, end: time + length))
                pieces.append(raw); previousWord = time; cursor = NSMaxRange(stamp.range)
            }
            guard body.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let original = pieces.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            var end = start + duration
            let lastWordEnd = words.map(\.end).max() ?? end
            let nextStart = index + 1 < headers.count ? milliseconds(headers[index + 1], 1, string) : nil
            if lastWordEnd > end {
                guard lastWordEnd - end <= 2.0, let next = nextStart, lastWordEnd <= next + 0.000_001 else { return nil }
                end = lastWordEnd
            }
            if let next = nextStart, end > next + 0.000_001 {
                // Some QRC containers run into the next line even though
                // their genuine words end exactly at that boundary. Repair
                // only the bounded empty container tail, never a word cue.
                guard end - next <= 2.0, lastWordEnd <= next + 0.000_001 else { return nil }
                end = next
            }
            guard words.allSatisfy({ $0.start < end && $0.end <= end + 0.001 }) else { return nil }
            lines.append(LyricLine(words: words, start: start, end: end, originalText: original))
        }
        guard !lines.isEmpty else { return nil }
        let genuine = LyricsTimingQuality.hasWordGranularity(lines)
        let lyrics = TimedLyrics(lines: genuine ? lines : LyricsParser.expandPhraseCues(lines),
                                 source: genuine ? source : source.replacingOccurrences(of: "word timing", with: "estimated words from phrase timing"),
                                 isWordSynced: genuine,
                                 provenance: LyricTimestampProvenance(provider: .qq, format: "QRC", verification: .unverified))
        guard LyricsTimingQuality.isUsable(lyrics, duration: nil) else { return nil }
        return QRCLyricsDocument(lyrics: lyrics, metadata: metadata)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
    private static func isInitialCredit(_ text: String, start: Double, index: Int, metadata: [String: String]) -> Bool {
        guard start <= 5, index <= 4 else { return false }
        if text.range(of: #"(?i)^(?:lyrics?\s+by|written\s+by|composed\s+by|composer|songwriter|arranged\s+by|作词|作詞|作曲|编曲|編曲)\s*[:：]"#, options: .regularExpression) != nil { return true }
        guard index == 0, let title = metadata["ti"], let artist = metadata["ar"], !title.isEmpty, !artist.isEmpty else { return false }
        let creditTitle = text.replacingOccurrences(of: #"(?i)\s*[\(\[]\s*(?:\d{4}\s+)?remaster(?:ed)?(?:\s+\d{4})?\s*[\)\]]"#, with: "", options: .regularExpression)
        return [" - ", " — ", " – "].contains { separator in normalized(creditTitle) == normalized(title + separator + artist) }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var content: String?, failed = false
        private var depth = 0, nodes = 0, root = false
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
            depth += 1; nodes += 1
            guard depth <= 16, nodes <= 100 else { failed = true; parser.abortParsing(); return }
            if depth == 1 { root = name == "QrcInfos"; if !root { failed = true; parser.abortParsing(); return } }
            if let value = attributes["LyricContent"] {
                guard root, content == nil, value.utf8.count <= 480_000 else { failed = true; parser.abortParsing(); return }
                content = value
            }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) { depth -= 1 }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { failed = true; parser.abortParsing() }
        }
    }
}
