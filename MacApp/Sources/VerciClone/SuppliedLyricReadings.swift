import Foundation

struct SuppliedLyricReading: Sendable {
    let lyrics: TimedLyrics
    let status: String
}

/// Only source-declared romanization tracks qualify. A Latin alphabet alone
/// cannot distinguish a pronunciation track from an English translation.
enum SuppliedLyricReadings {
    static func usesLatinLetters(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        return !letters.isEmpty && letters.allSatisfy { scalar in
            let value = scalar.value
            return (0x0041...0x024F).contains(value) || (0x1D00...0x1EFF).contains(value)
                || (0xAB30...0xAB6F).contains(value) || (0xFF21...0xFF5A).contains(value)
        }
    }

    static func netEase(_ text: String, original: TimedLyrics, duration: Double?) -> TimedLyrics? {
        guard text.utf8.count <= 512_000, !original.isUntimed,
              let parsed = LyricsParser.yrc(text, source: "NetEase · supplied romanization · word timing")
                ?? LyricsParser.lrc(text, duration: duration, source: "NetEase · supplied romanization"),
              parsed.lines.count <= 1_200, usesLatinLetters(parsed.lines.map(\.text).joined(separator: "\n")) else { return nil }
        // Different start windows would be another edit/recording or an
        // unaligned auxiliary track, not permission to stretch its clock.
        var output: [LyricLine] = [], used = Set<Int>()
        for primary in original.lines {
            let choices = parsed.lines.indices.filter { !used.contains($0) && abs(parsed.lines[$0].start - primary.start) <= 0.15 }
            guard let index = choices.min(by: { abs(parsed.lines[$0].start - primary.start) < abs(parsed.lines[$1].start - primary.start) }) else {
                guard usesLatinLetters(primary.text) else { return nil }
                output.append(primary); continue
            }
            used.insert(index)
            let reading = parsed.lines[index]
            let words: [LyricWord]
            if parsed.isWordSynced {
                guard reading.words.allSatisfy({ $0.start + 0.002 >= primary.start && $0.end <= primary.end + 0.002 }) else { return nil }
                words = reading.words
            } else { words = LyricsParser.estimatedWords(reading.text, start: primary.start, end: primary.end) }
            output.append(.init(words: words, start: primary.start, end: primary.end, originalText: reading.text))
        }
        // Extra nonempty reading lines also contradict the verified primary.
        guard used.count == parsed.lines.count, !output.isEmpty else { return nil }
        let exact = parsed.isWordSynced && output.allSatisfy { $0.words.allSatisfy { $0.timing != .estimated } }
            && LyricsTimingQuality.hasWordGranularity(output)
        return TimedLyrics(lines: output, source: "NetEase · supplied romanization" + (exact ? " · word timing" : " · estimated words"),
                           isWordSynced: exact, provenance: original.provenance)
    }

    static func ttml(_ text: String, original: TimedLyrics, source: String) -> TimedLyrics? {
        guard text.utf8.count <= 2_000_000,
              text.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil,
              text.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { return nil }
        let reader = RomanTrackReader(), parser = XMLParser(data: Data(text.utf8))
        parser.shouldResolveExternalEntities = false; parser.delegate = reader
        guard parser.parse(), !reader.failed else { return nil }
        var paragraphs: [String] = [], passthrough = Set<Int>(), declaredCaptures = 0
        for (lineIndex, primary) in original.lines.enumerated() {
            guard let anchor = reader.anchors.first(where: { abs($0.start - primary.start) <= 0.002 && abs($0.end - primary.end) <= 0.002 }) else { return nil }
            let tracks = anchor.readings + (anchor.key.flatMap { reader.headerReadings[$0] } ?? [])
            let unique = Dictionary(grouping: tracks, by: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
            let capture: RomanTrackReader.Capture
            if unique.isEmpty {
                guard usesLatinLetters(primary.text) else { return nil }
                passthrough.insert(lineIndex); paragraphs.append(paragraph(primary)); continue
            } else {
                guard unique.count == 1, let track = tracks.first, usesLatinLetters(track.text), track.text.count <= 2_000 else { return nil }
                capture = track; declaredCaptures += 1
            }
            let complete = !capture.hasUntimedWords && !capture.fragments.isEmpty
                && capture.fragments.map(\.text).joined().filter { !$0.isWhitespace } == capture.text.filter { !$0.isWhitespace }
            let body: String
            if complete {
                body = capture.fragments.map { "<span begin=\"\($0.start)\" end=\"\($0.end)\">\(escape($0.text))</span>" }.joined()
            } else { body = escape(capture.text) }
            paragraphs.append("<p begin=\"\(primary.start)\" end=\"\(primary.end)\">\(body)</p>")
        }
        guard !paragraphs.isEmpty, declaredCaptures > 0 else { return nil }
        let synthetic = "<tt><body>" + paragraphs.joined() + "</body></tt>"
        guard let parsed = TTMLLyricsParser.parse(synthetic, source: source + " · supplied romanization · word/syllable timing")?.lyrics else { return nil }
        let lines = parsed.lines.enumerated().map { passthrough.contains($0.offset) ? original.lines[$0.offset] : $0.element }
        let exact = parsed.isWordSynced && (passthrough.isEmpty || original.isWordSynced)
        return TimedLyrics(lines: lines, source: source + " · supplied romanization" + (exact ? " · word timing" : " · estimated words"),
                           isWordSynced: exact, provenance: original.provenance)
    }

    /// Apply only the constant offset established by the primary's existing
    /// recording/native-clock verification. Never infer one from reading text.
    static func calibrated(_ reading: TimedLyrics, primary: TimedLyrics, admitted: TimedLyrics, duration: Double? = nil) -> TimedLyrics? {
        guard let first = primary.lines.first, let anchored = admitted.lines.first else { return nil }
        let originalWords = primary.words, admittedWords = admitted.words
        let wordOffset = originalWords.first.flatMap { original in admittedWords.first.map { $0.start - original.start } }
        let sameWordClock = originalWords.count == admittedWords.count && !originalWords.isEmpty
            && wordOffset.map { offset in
                offset.isFinite && zip(originalWords, admittedWords).allSatisfy {
                    NativeLyricsTimingAssist.lexicalValues($0.text) == NativeLyricsTimingAssist.lexicalValues($1.text)
                        && abs(($1.start - $0.start) - offset) <= 0.003 && abs(($1.end - $0.end) - offset) <= 0.003
                }
            } == true
        // Native text can regroup editorial paragraphs and trim their silent
        // tails while retaining every actual source-word boundary unchanged.
        let offset = sameWordClock ? wordOffset! : anchored.start - first.start
        let sameLineClock = primary.lines.count == admitted.lines.count && zip(primary.lines, admitted.lines).allSatisfy {
            abs(($1.start - $0.start) - offset) <= 0.003 && abs(($1.end - $0.end) - offset) <= 0.003
        }
        let hasSourceWordEvidence = primary.isWordSynced || primary.sourceWordCount > 0
        guard offset.isFinite, sameWordClock || (!hasSourceWordEvidence && sameLineClock) else { return nil }
        let lines = reading.lines.map { line in
            LyricLine(words: line.words.map { .init(text: $0.text, start: $0.start + offset, end: $0.end + offset, timing: $0.timing) },
                      start: line.start + offset, end: line.end + offset, originalText: line.originalText)
        }
        let result = TimedLyrics(lines: lines, source: reading.source, isWordSynced: reading.isWordSynced,
                                 isUntimed: reading.isUntimed, provenance: admitted.provenance)
        return LyricsTimingQuality.isUsable(result, duration: duration) ? result : nil
    }

    private static func paragraph(_ line: LyricLine) -> String {
        let words = line.words.map { "<span begin=\"\($0.start)\" end=\"\($0.end)\">\(escape($0.text)) </span>" }.joined()
        return "<p begin=\"\(line.start)\" end=\"\(line.end)\">\(words)</p>"
    }
    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private final class RomanTrackReader: NSObject, XMLParserDelegate {
        struct Fragment { var text: String; let start: Double; let end: Double }
        struct Capture { var text = ""; var fragments: [Fragment] = []; var hasUntimedWords = false }
        struct Anchor { let start: Double; let end: Double; let key: String?; var readings: [Capture] = [] }
        var anchors: [Anchor] = [], headerReadings: [String: [Capture]] = [:], failed = false
        private var stack: [String] = [], ignored: [Bool] = [], nodes = 0
        private var anchor: Anchor?, capture: Capture?, captureDepth: Int?, headerKey: String?
        private var fragment: Fragment?, fragmentDepth: Int?
        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
        private func attr(_ values: [String: String], _ name: String) -> String? { values.first { local($0.key) == name }?.value }
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]) {
            nodes += 1
            guard nodes <= 50_000, stack.count < 64 else { failed = true; parser.abortParsing(); return }
            let name = local(elementName), role = attr(attributes, "role") ?? ""
            let skip = ignored.last == true || ["x-translation", "x-bg"].contains(role) || name == "translations"
            stack.append(name); ignored.append(skip)
            guard !skip else { return }
            if name == "p", stack.contains("body") {
                guard anchor == nil, anchors.count < 1_200,
                      let start = TTMLLyricsParser.seconds(attributes["begin"]), let end = TTMLLyricsParser.seconds(attributes["end"]), end > start else {
                    failed = true; parser.abortParsing(); return
                }
                anchor = Anchor(start: start, end: end, key: attr(attributes, "key"))
            }
            let inline = name == "span" && ["x-roman", "x-romanization"].contains(role) && anchor != nil
            let header = name == "text" && stack.contains("transliterations") && attributes["for"] != nil
            if inline || header {
                guard capture == nil else { failed = true; parser.abortParsing(); return }
                capture = Capture(); captureDepth = stack.count; headerKey = header ? attributes["for"] : nil
            }
            if name == "span", capture != nil,
               let start = TTMLLyricsParser.seconds(attributes["begin"]), let end = TTMLLyricsParser.seconds(attributes["end"]), end > start {
                // A timed container may wrap the whole reading's child words.
                if fragment != nil {
                    guard fragmentDepth == captureDepth, fragment?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true else {
                        failed = true; parser.abortParsing(); return
                    }
                    fragment = nil
                }
                fragment = Fragment(text: "", start: start, end: end); fragmentDepth = stack.count
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard !failed, ignored.last != true, capture != nil else { return }
            capture?.text.append(string)
            if fragment != nil { fragment?.text.append(string) }
            else if string.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) { capture?.hasUntimedWords = true }
            else if let count = capture?.fragments.count, count > 0 { capture?.fragments[count - 1].text.append(string) }
        }
        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let name = local(elementName)
            defer { if !stack.isEmpty { stack.removeLast() }; if !ignored.isEmpty { ignored.removeLast() } }
            guard ignored.last != true else { return }
            if fragmentDepth == stack.count, let fragment {
                capture?.fragments.append(fragment); self.fragment = nil; fragmentDepth = nil
            }
            if captureDepth == stack.count, let capture {
                if let headerKey { headerReadings[headerKey, default: []].append(capture) }
                else { anchor?.readings.append(capture) }
                self.capture = nil; captureDepth = nil; headerKey = nil
            }
            if name == "p", let anchor { anchors.append(anchor); self.anchor = nil }
        }
    }
}
