import Foundation

private final class ReadingProtocol: URLProtocol, @unchecked Sendable {
    enum Mode { case netEaseExact, communityExact, estimates, missing, incomplete, delayed, partialDelayed }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var mode: Mode = .estimates
    nonisolated(unsafe) private static var trace: [String] = []
    static func reset(_ value: Mode) { lock.lock(); mode = value; trace = []; lock.unlock() }
    static func requests() -> [String] { lock.lock(); defer { lock.unlock() }; return trace }
    static func yrc(_ latin: Bool) -> String {
        (0..<7).map { index in
            let start = 5_000 + index * 10_000
            let tokens = latin ? ["kimi ", "wo ", "omou"] : ["君", "を", "想う"]
            return "[\(start),3000]" + tokens.enumerated().map { "(\(start + $0.offset * 1000),900,0)\($0.element)" }.joined()
        }.joined(separator: "\n")
    }
    static var roma: String { (0..<7).map { String(format: "[%02d:%02d.000]kimi wo omou", (5 + $0 * 10) / 60, (5 + $0 * 10) % 60) }.joined(separator: "\n") }
    static func ttml(exact: Bool = true, header: Bool = false, role: String = "x-roman", allLatin: Bool = false, noReading: Bool = false) -> String {
        let metadata = "<head><metadata><meta key=\"musicName\" value=\"Reading fixture\"/><meta key=\"artists\" value=\"Fixture artist\"/><meta key=\"ncmMusicId\" value=\"42\"/>"
        let headerText = header ? "<iTunesMetadata><transliterations><transliteration xml:lang=\"ja-Latn\">" + (0..<7).map { "<text for=\"L\($0)\">kimi wo omou</text>" }.joined() + "</transliteration></transliterations></iTunesMetadata>" : ""
        let body = (0..<7).map { index -> String in
            let start = 5 + index * 10
            let main = allLatin ? ["kimi ","wo ","omou"] : ["君","を","想う"]
            let primary = main.enumerated().map { "<span begin=\"\(start + $0.offset)\" end=\"\(Double(start + $0.offset) + 0.9)\">\($0.element)</span>" }.joined()
            let reading = exact ? ["kimi ","wo ","omou"].enumerated().map { "<span begin=\"\(start + $0.offset)\" end=\"\(Double(start + $0.offset) + 0.9)\">\($0.element)</span>" }.joined() : "kimi wo omou"
            let auxiliary = header || noReading ? "" : "<span role=\"\(role)\" xml:lang=\"ja-Latn\">\(reading)</span>"
            return "<p begin=\"\(start)\" end=\"\(start + 3)\" key=\"L\(index)\">\(primary)\(auxiliary)</p>"
        }.joined()
        return "<tt>" + metadata + headerText + "</metadata></head><body dur=\"100\">" + body + "</body></tt>"
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        Self.lock.lock(); let mode = Self.mode; Self.trace.append(path); Self.lock.unlock()
        if mode == .delayed || (mode == .partialDelayed && url.host == "raw.githubusercontent.com") { return }
        var status = 200, body: Any = [:], raw: Data?
        if path.contains("search/get") { body = ["result":["songs":[["id":42,"name":"Reading fixture","artists":[["name":"Fixture artist"]],"duration":100000]]]] }
        else if path.contains("song/lyric") {
            if mode == .incomplete { status = 500 }
            else { var payload: [String: Any] = ["yrc":["lyric":Self.yrc(false)]]
                if mode != .missing { payload[mode == .netEaseExact ? "yromalrc" : "romalrc"] = ["lyric":mode == .netEaseExact ? Self.yrc(true) : Self.roma] }
                body = payload
            }
        } else if url.host == "raw.githubusercontent.com", mode == .communityExact { raw = Data(Self.ttml().utf8) }
        else { status = 404 }
        let data = raw ?? (try! JSONSerialization.data(withJSONObject: body))
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type":"application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct SuppliedReadingChecks {
    static func main() async throws {
        var checks = 0
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message); checks += 1; print("PASS \(message)")
        }
        let proof = LyricTimestampProvenance(provider: .netEase, format: "YRC", recordID: "42", verification: .catalogMetadata)
        let primary = LyricsParser.yrc(ReadingProtocol.yrc(false))!.withProvenance(proof)
        let roma = SuppliedLyricReadings.netEase(ReadingProtocol.roma, original: primary, duration: 100)!
        check(!roma.isWordSynced && roma.source.contains("estimated words"), "Source romanization LRC is honestly estimated")
        check(roma.words.count == 21 && roma.words.allSatisfy { $0.timing == .estimated }, "Line readings produce real in-line estimates, not one phrase mislabeled words")
        check(zip(roma.lines, primary.lines).allSatisfy { $0.start == $1.start && $0.end == $1.end }, "Estimates stay inside paired primary line windows")
        let exact = SuppliedLyricReadings.netEase(ReadingProtocol.yrc(true), original: primary, duration: 100)!
        check(exact.isWordSynced && exact.words.count == 21, "Actual YRC reading word timestamps retain exact classification")
        check(exact.words[1].start == 6 && exact.words[1].end == 6.9, "Reading timestamps are retained rather than borrowed from another word")
        check(SuppliedLyricReadings.netEase(ReadingProtocol.roma.replacingOccurrences(of: "[00:05.000]", with: "[00:06.000]"), original: primary, duration: 100) == nil, "Misaligned source romanization is rejected")
        check(SuppliedLyricReadings.netEase(ReadingProtocol.roma + "\n[01:20.00]extra reading", original: primary, duration: 100) == nil, "Extra reading lines cannot silently map to another edit")
        check(SuppliedLyricReadings.netEase(ReadingProtocol.roma.replacingOccurrences(of: "kimi wo omou", with: "我爱你"), original: primary, duration: 100) == nil, "Non-Latin translation is not a pronunciation reading")
        let doc = ReadingProtocol.ttml(), parsedPrimary = TTMLLyricsParser.parse(doc)!.lyrics.withProvenance(proof)
        let inline = SuppliedLyricReadings.ttml(doc, original: parsedPrimary, source: "Community TTML")!
        check(inline.isWordSynced && inline.words.count == 21, "Explicit inline romanization word cues are exact")
        check(inline.lines[0].text == "kimi wo omou", "Primary and auxiliary text are never mixed")
        let lineDoc = ReadingProtocol.ttml(exact: false)
        let lineReading = SuppliedLyricReadings.ttml(lineDoc, original: parsedPrimary, source: "Community TTML")!
        check(!lineReading.isWordSynced && lineReading.estimatedWordCount == 21, "Plain auxiliary line text uses estimated words inside known windows")
        let headerDoc = ReadingProtocol.ttml(header: true)
        check(SuppliedLyricReadings.ttml(headerDoc, original: parsedPrimary, source: "Community TTML")?.lines[0].text == "kimi wo omou", "Header transliteration resolves only by its actual line key")
        check(SuppliedLyricReadings.ttml(ReadingProtocol.ttml(role: "x-translation"), original: parsedPrimary, source: "Community TTML") == nil, "English translation role is never substituted for romanization")
        check(SuppliedLyricReadings.ttml(headerDoc.replacingOccurrences(of: "for=\"L0\"", with: "for=\"other\""), original: parsedPrimary, source: "Community TTML") == nil, "Unlinked header text cannot claim primary cue bounds")
        let latinDoc = ReadingProtocol.ttml(allLatin: true, noReading: true)
        let latinPrimary = TTMLLyricsParser.parse(latinDoc)!.lyrics
        check(SuppliedLyricReadings.ttml(latinDoc, original: latinPrimary, source: "Community TTML") == nil, "An ordinary Latin lyric document is not mislabeled source-supplied romanization")
        check(SuppliedLyricReadings.ttml("<!DOCTYPE tt [<!ENTITY e SYSTEM 'file:///etc/passwd'>]>" + doc, original: parsedPrimary, source: "Community TTML") == nil, "External/entity XML is rejected")
        let shifted = TimedLyrics(lines: primary.lines.map { .init(words: $0.words.map { .init(text: $0.text, start: $0.start + 0.3, end: $0.end + 0.3, timing: $0.timing) }, start: $0.start + 0.3, end: $0.end + 0.3, originalText: $0.text) }, source: primary.source, isWordSynced: true, provenance: proof)
        let calibrated = SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: shifted)!
        check(abs(calibrated.lines[0].start - 5.3) < 0.0001 && !calibrated.isWordSynced, "Existing constant recording offset applies without upgrading reading timing")
        check(SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: shifted, duration: 100) != nil, "A verified reading remains usable inside the recording duration")
        check(SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: shifted, duration: 40) == nil, "A constant offset cannot publish reading cues beyond the recording duration")
        let trimmed = TimedLyrics(lines: primary.lines.map { .init(words: $0.words, start: $0.start, end: $0.words.last!.end, originalText: $0.text) }, source: primary.source, isWordSynced: true, provenance: proof)
        check(SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: trimmed) != nil, "Native paragraph tail trimming preserves actual word-clock proof")
        let regrouped = TimedLyrics(lines: [.init(words: primary.words, start: primary.words.first!.start, end: primary.words.last!.end)], source: primary.source, isWordSynced: true, provenance: proof)
        check(SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: regrouped) != nil, "Editorial regrouping cannot invalidate identical flattened source-word timestamps")
        let drifted = TimedLyrics(lines: primary.lines.enumerated().map { index, line in
            .init(words: line.words.enumerated().map { wordIndex, word in .init(text: word.text, start: word.start, end: word.end + (index == 0 && wordIndex == 0 ? 0.1 : 0), timing: word.timing) }, start: line.start, end: line.end, originalText: line.text)
        }, source: primary.source, isWordSynced: true, provenance: proof)
        check(SuppliedLyricReadings.calibrated(roma, primary: primary, admitted: drifted) == nil, "Unchanged paragraph windows cannot conceal a drifting source-word clock")
        check(SuppliedLyricReadings.usesLatinLetters("Türkçe sözler") && !SuppliedLyricReadings.usesLatinLetters("世界"), "Latin script validation retains accents without treating Han as English")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("supplied-reading-tests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func provider() -> LyricsProvider {
            let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [ReadingProtocol.self]
            return LyricsProvider(cacheDirectory: folder.appendingPathComponent(UUID().uuidString).appendingPathComponent("Lyrics"), session: URLSession(configuration: configuration))
        }
        let request = LyricsTrackRequest(title: "Reading fixture", artist: "Fixture artist", duration: 100)
        ReadingProtocol.reset(.netEaseExact)
        let early = try await provider().suppliedRomanizedLyrics(for: request, original: primary)!
        check(early.lyrics.isWordSynced && early.lyrics.timingProvider == .netEase, "Highest-ranked eligible supplied exact source wins")
        check(!ReadingProtocol.requests().contains(where: { $0.contains("ncm-lyrics") || $0.contains("lrclib") }), "Exact reading stops later provider requests")
        ReadingProtocol.reset(.communityExact)
        let lateProvider = provider(), late = try await lateProvider.suppliedRomanizedLyrics(for: request, original: primary)!
        check(late.lyrics.timingProvider == .communityTTML && late.lyrics.isWordSynced, "Lower-ranked exact reading beats earlier source estimates")
        let count = ReadingProtocol.requests().count
        _ = try await lateProvider.suppliedRomanizedLyrics(for: request, original: primary)
        check(ReadingProtocol.requests().count == count, "Mode toggles reuse bounded complete reading result")
        // Seed a lower-ranked reading through a manual-source lookup; a new
        // Automatic reading lookup must still inspect NetEase first.
        ReadingProtocol.reset(.communityExact)
        let seeded = provider()
        _ = try await seeded.sourceCandidates(for: request, policy: .communityTTML)
        ReadingProtocol.reset(.netEaseExact)
        let preloaded = try await seeded.suppliedRomanizedLyrics(for: request, original: primary)!
        check(preloaded.lyrics.timingProvider == .netEase, "Cached lower-ranked reading cannot preempt an unqueried higher source")
        ReadingProtocol.reset(.estimates)
        let estimate = try await provider().suppliedRomanizedLyrics(for: request, original: primary)!
        check(estimate.lyrics.timingProvider == .netEase && !estimate.lyrics.isWordSynced, "Estimates are selected only after exact-capable sources miss")
        check(ReadingProtocol.requests().contains(where: { $0.contains("ncm-lyrics") }) && ReadingProtocol.requests().contains("/getLyrics"), "Exact-tier fallthrough really checks declared-reading-capable providers")
        ReadingProtocol.reset(.missing)
        let noReading = provider()
        check(try await noReading.suppliedRomanizedLyrics(for: request, original: primary) == nil, "Clean no-variant result returns nil for local fallback")
        let missingCount = ReadingProtocol.requests().count
        _ = try await noReading.suppliedRomanizedLyrics(for: request, original: primary)
        check(ReadingProtocol.requests().count == missingCount, "Clean negative results have bounded short-lived caching")
        ReadingProtocol.reset(.netEaseExact)
        check(try await noReading.suppliedRomanizedLyrics(for: request, original: primary, forceRefresh: true)?.lyrics.isWordSynced == true, "Explicit Retry bypasses a negative reading cache")
        ReadingProtocol.reset(.incomplete)
        do { _ = try await provider().suppliedRomanizedLyrics(for: request, original: primary); check(false, "Incomplete lookup must throw") }
        catch LyricsProvider.SuppliedReadingLookupError.incomplete { check(true, "Transport failure is incomplete, not confirmed no reading") }
        ReadingProtocol.reset(.missing)
        let imported = TimedLyrics(lines: primary.lines, source: "Imported fixture", isWordSynced: true, provenance: .init(provider: .imported, format: "YRC", verification: .importedRecording))
        check(try await provider().suppliedRomanizedLyrics(for: request, original: imported) == nil && ReadingProtocol.requests().isEmpty, "Explicit imports never trigger an external replacement lookup")
        ReadingProtocol.reset(.delayed)
        let start = Date()
        do { _ = try await provider().suppliedRomanizedLyrics(for: request, original: primary); check(false, "Delayed lookup must expire") }
        catch LyricsProvider.SuppliedReadingLookupError.incomplete { check(Date().timeIntervalSince(start) < 10.5, "Whole source-first lookup has a nine-second cooperative deadline") }
        ReadingProtocol.reset(.partialDelayed)
        let partialStart = Date()
        let partial = try await provider().suppliedRomanizedLyrics(for: request, original: primary)
        check(partial?.lyrics.timingProvider == .netEase && partial?.lyrics.isWordSynced == false,
              "A later stalled exact provider cannot discard an already verified supplied estimate")
        check(partial?.status.contains("unavailable") == true && Date().timeIntervalSince(partialStart) < 10.5,
              "Deadline fallback retains the supplied-source label and discloses incomplete checks")
        print("Supplied lyric readings: \(checks) extractor, timing, recording, ranking, cache and deadline checks passed")
    }
}
