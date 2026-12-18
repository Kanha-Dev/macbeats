import Foundation

private enum Failure: Error { case assertion(String) }
private final class SourceFixtureProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var requests = 0
    private static let lock = NSLock()
    static func requestCount() -> Int { lock.lock(); defer { lock.unlock() }; return requests }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.requests += 1; Self.lock.unlock()
        let url = request.url!, path = url.path
        var status = 200
        let body: [String: Any]
        if path.contains("search/get") { body = ["result": ["songs": [["id": 123, "name": "Signal", "artists": [["name": "Paper Moon"]], "duration": 100000]]]] }
        else if path.contains("song/lyric") { body = ["yrc": ["lyric": "[1000,3000](1000,500,0)Morning (2000,500,0)window (3000,500,0)glow"]] }
        else if url.host == "api.betterlyrics.org", path == "/getLyrics" {
            body = ["ttml": "<tt><head><metadata><agent><name>Paper Moon</name></agent></metadata></head><body dur='100.0'><p begin='1.0' end='3.5'><span begin='1.0' end='1.5'>Morning </span><span begin='2.0' end='2.5'>window </span><span begin='3.0' end='3.5'>glow</span></p></body></tt>"]
        }
        else { status = 404; body = [:] }
        let data = try! JSONSerialization.data(withJSONObject: body)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
@main @MainActor struct SourcePolicyTests {
    static var count = 0
    static func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw Failure.assertion(name) }; count += 1; print("PASS \(name)")
    }
    static func fixture(_ lines: [[String]], shift: Double = 0, source: String = "NetEase · word timing", provider: LyricCatalogSource = .netEase) -> TimedLyrics {
        let output = lines.enumerated().map { row, text in
            let start = 5 + Double(row) * 10 + shift
            let words = text.enumerated().map { LyricWord(text: $0.element, start: start + Double($0.offset), end: start + Double($0.offset) + 0.7) }
            return LyricLine(words: words, start: start, end: start + Double(text.count), originalText: text.joined(separator: " "))
        }
        return TimedLyrics(lines: output, source: source, isWordSynced: true,
                           provenance: .init(provider: provider, format: "fixture actual source cues", recordID: "original-fixture", verification: .catalogMetadata))
    }
    static func candidate(_ lyrics: TimedLyrics, title: String = "Signal", artist: String = "Paper Moon", duration: Double? = 100) -> LyricsCandidate {
        .init(lyrics: lyrics, matchScore: 9, recordedDuration: duration, recordingArtist: artist, recordingTitle: title)
    }
    static func main() async throws {
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100)
        let text = (0..<7).map { ["original\($0)", "morning\($0)", "window\($0)"] }
        let real = fixture(text)
        let plain = NativeLyricsTimingAssist.plainEvidence(TimedLyrics(lines: real.lines, source: "YouTube Music", isWordSynced: false))
        let enhanced = LyricsParser.lrc("[00:01.00]<00:01.00>Morning glow\n[00:04.00]")!
        try check(!enhanced.isWordSynced && enhanced.words.count == 2, "Enhanced phrase is estimated, not true words")
        let phrase = LyricsParser.yrc("[1000,2000](1000,2000,0)Morning glow")!
        try check(!phrase.isWordSynced && phrase.words.count == 2, "YRC phrase is estimated within authored cue")
        try check(LyricsParser.yrc("[1000,2000](1000,500,0)Good (1500,0,0)broken (2000,500,0)end") == nil, "Malformed lexical YRC cue rejects complete candidate")
        try check(LyricsParser.yrc("[1000,2000](2000,500,0)First (1500,500,0)Second") == nil, "Out of order YRC is never silently sorted")
        let punct = LyricsParser.yrc("[1000,2000](1000,0,0)( (1000,500,0)Morning (1500,0,0)) (2000,500,0)glow")!
        try check(punct.isWordSynced && punct.words.count == 2 && punct.lines[0].text.contains("("), "Zero-duration punctuation preserved without fake sung cue")
        let ttml = TTMLLyricsParser.parse("<tt><head><metadata><meta key='ncmMusicId' value='123'/></metadata></head><body><p begin='1s' end='5s'><span begin='1s' end='1.3s'>Morn</span><span begin='1.3s' end='2s'>ing</span> <span begin='3s' end='4s'>glow</span></p></body></tt>")!
        try check(ttml.lyrics.isWordSynced && ttml.lyrics.words.map(\.text) == ["Morning", "glow"], "TTML syllables merge with real interword spaces")
        try check(ttml.lyrics.words[0].end == 2 && ttml.lyrics.words[1].start == 3 && ttml.metadata["ncmMusicId"] == ["123"], "TTML retains actual cue gap and recording metadata")
        let cjk = TTMLLyricsParser.parse("<tt><body><p begin='1s' end='5s'><span begin='1s' end='2s'>朝の</span><span begin='3s' end='4s'>光</span></p></body></tt>")!
        try check(cjk.lyrics.isWordSynced && cjk.lyrics.words.count == 2, "Small authored CJK chunks retain source timestamps")
        let cjkPhrase = TTMLLyricsParser.parse("<tt><body><p begin='1s' end='5s'><span begin='1s' end='2s'>今日は窓を開いて歩こう</span><span begin='3s' end='4s'>明日も遠くへ歩き続ける</span></p></body></tt>")!
        try check(!cjkPhrase.lyrics.isWordSynced, "Two long CJK phrases cannot claim word timing")
        try check(TTMLLyricsParser.parse("<!DOCTYPE tt [<!ENTITY bad SYSTEM 'file:///etc/passwd'>]><tt/>") == nil, "TTML rejects external entity input")
        try check(TTMLLyricsParser.parse("<tt><body><p begin='00:00:01:12' end='3s'>Text</p></body></tt>") == nil, "Unsupported TTML frame clocks reject")
        let decimalTTML = TTMLLyricsParser.parse("<tt><body dur='1:40.250'><p begin='1.125' end='3.5'><span begin='1.125' end='2.0'>Morning </span><span begin='2.5' end='3.5'>glow</span></p></body></tt>")!
        try check(decimalTTML.lyrics.isWordSynced && decimalTTML.lyrics.words[0].start == 1.125 && decimalTTML.lyrics.words[1].end == 3.5, "Decimal TTML seconds preserve authored word timestamps")
        try check(decimalTTML.recordedDuration == 100.25, "TTML duration comes from the source body, not query metadata")
        try check(TTMLLyricsParser.parse("<tt><body dur='2s'><p begin='1s' end='4s'>Outside duration</p></body></tt>") == nil, "TTML source duration bounds its actual cues")
        try check(TTMLLyricsParser.seconds("1e3") == nil && TTMLLyricsParser.seconds("-1.5") == nil && TTMLLyricsParser.seconds("NaN") == nil, "Decimal clocks reject exponent, negative and nonfinite syntax")
        let publicWords = real.withProvenance(.init(provider: .betterLyricsTTML, format: "TTML", verification: .unverified))
        let publicCandidate = LyricsCandidate(lyrics: publicWords, matchScore: 0, recordedDuration: 100, recordingArtist: "Paper Moon")
        let publicSelected = LyricPolicySelection.select(for: request, native: plain, candidates: [publicCandidate], policy: .bestAutomatic)
        try check(publicSelected?.isWordSynced == true && publicSelected?.provenance?.verification == .nativeTextAndDuration, "Public TTML can prove source words using native body, actual performer and declared duration without fabricated title")
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [publicCandidate], policy: .bestAutomatic) == nil, "Public query title cannot substitute for missing native evidence")
        let publicUnknownArtist = LyricsCandidate(lyrics: publicWords, matchScore: 0, recordedDuration: 100)
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [publicUnknownArtist], policy: .bestAutomatic)?.isUntimed == true, "Public query performer cannot fill missing source performer")
        let publicWrongDuration = LyricsCandidate(lyrics: publicWords, matchScore: 0, recordedDuration: 102, recordingArtist: "Paper Moon")
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [publicWrongDuration], policy: .bestAutomatic)?.isUntimed == true, "Public TTML actual duration mismatch rejects")
        let versionedPublic = LyricsTrackRequest(title: "Signal (Live)", artist: "Paper Moon", duration: 100)
        try check(LyricPolicySelection.select(for: versionedPublic, native: plain, candidates: [publicCandidate], policy: .bestAutomatic)?.isUntimed == true, "Titleless public TTML cannot identify a named live/remix version")
        let mixedLines = real.lines.enumerated().map { row, line in
            LyricLine(words: line.words.enumerated().map { index, word in
                LyricWord(text: word.text, start: word.start, end: word.end, timing: row == 0 && index == 1 ? .estimated : .sourceWord)
            }, start: line.start, end: line.end, originalText: line.text)
        }
        let mixedTTML = TimedLyrics(lines: mixedLines, source: "Public TTML", isWordSynced: false, provenance: publicWords.provenance)
        let mixedCandidate = LyricsCandidate(lyrics: mixedTTML, matchScore: 0, recordedDuration: 100, recordingArtist: "Paper Moon")
        let mixedSelected = LyricPolicySelection.select(for: request, native: plain, candidates: [mixedCandidate], policy: .bestAutomatic)
        try check(mixedSelected?.sourceWordCount == 20 && mixedSelected?.estimatedWordCount == 1 && mixedSelected?.hasMixedWordTiming == true, "Native text alignment preserves mixed per-word timing evidence")
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [mixedCandidate], policy: .trueWordOnly) == nil, "Strict word-only rejects even one estimated public TTML word")
        let contradictory = LyricsCandidate(lyrics: publicWords.withProvenance(.init(provider: .betterLyricsTTML, format: "TTML", verification: .crossSourceAnchors)), matchScore: 9,
            recordedDuration: 100, recordingArtist: "Paper Moon", recordingTitle: "Signal (Live)")
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [contradictory], policy: .bestAutomatic)?.isUntimed == true, "Corroboration cannot overwrite a conflicting declared TTML version")
        let longText = (0..<20).map { ["original\($0)", "morning\($0)", "window\($0)"] }
        let longReal = fixture(longText), longPlain = NativeLyricsTimingAssist.plainEvidence(longReal)
        var alternateText = longText; alternateText[8][1] = "mornings8"
        let longAlternative = fixture(alternateText)
        let longMixed = TimedLyrics(lines: longReal.lines.enumerated().map { row, line in
            LyricLine(words: line.words.enumerated().map { index, word in LyricWord(text: word.text, start: word.start, end: word.end,
                timing: row == 0 && index == 1 ? .estimated : .sourceWord) }, start: line.start, end: line.end, originalText: line.text)
        }, source: "Mixed public TTML", isWordSynced: false, provenance: publicWords.provenance)
        let longSelected = LyricPolicySelection.select(for: .init(title: "Signal", artist: "Paper Moon", duration: 200), native: longPlain,
            candidates: [.init(lyrics: longMixed, matchScore: 0, recordedDuration: 200, recordingArtist: "Paper Moon"), candidate(longAlternative, duration: 200)], policy: .bestAutomatic)
        try check(longSelected?.isWordSynced == true && longSelected?.provenance?.provider == .netEase, "Fully authored catalog alternative outranks a mixed exact-text candidate")
        let rankedProviders = LyricSourcePolicy.automaticExactOrder
        let rankedCandidates = rankedProviders.enumerated().map { index, provider in
            candidate(real.withProvenance(.init(provider: provider, format: "fixture authored words", recordID: "ranked-\(index)",
                verification: provider == .qq ? .crossSourceAnchors : .catalogMetadata)))
        }
        for offset in rankedCandidates.indices {
            let remaining = Array(rankedCandidates.dropFirst(offset))
            for order in [remaining, Array(remaining.reversed())] {
                let result = LyricPolicySelection.select(for: request, native: plain, candidates: order, policy: .bestAutomatic)
                try check(result?.timingProvider == rankedProviders[offset] && result?.isWordSynced == true,
                          "Automatic exact provider rank \(offset + 1) is deterministic regardless of completion order")
            }
        }
        let earlyEstimate = TimedLyrics(lines: real.lines, source: "NetEase line estimate", isWordSynced: false,
            provenance: .init(provider: .netEase, format: "LRC", verification: .catalogMetadata))
        let lateExact = real.withProvenance(.init(provider: .lrclib, format: "enhanced LRC", verification: .catalogMetadata))
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [candidate(earlyEstimate), candidate(lateExact)], policy: .bestAutomatic)?.timingProvider == .lrclib,
                  "Lower-ranked exact words beat an earlier higher-ranked estimated source")
        for provider in rankedProviders {
            let estimateLines = provider == .betterLyricsTTML ? real.lines.enumerated().map { row, line in
                LyricLine(words: line.words.enumerated().map { index, word in LyricWord(text: word.text, start: word.start, end: word.end,
                    timing: row == 0 && index == 0 ? .estimated : .sourceWord) }, start: line.start, end: line.end, originalText: line.text)
            } : real.lines
            let estimated = TimedLyrics(lines: estimateLines, source: provider.displayName + " line estimate", isWordSynced: false,
                provenance: .init(provider: provider, format: "line cues", verification: provider == .qq ? .crossSourceAnchors : .catalogMetadata))
            let selected = LyricPolicySelection.select(for: request, native: plain, candidates: [candidate(estimated)], policy: .bestAutomatic)
            try check(selected?.isUntimed == false && selected?.isWordSynced == false,
                      "An eligible \(provider.displayName) estimate beats native text-only lyrics")
        }
        let differentNative = TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "The native shelf is incomplete")], source: "YouTube Music", isWordSynced: false, isUntimed: true)
        let catalogPreferred = LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(real)], policy: .bestAutomatic)
        try check(catalogPreferred?.isWordSynced == true && catalogPreferred?.source.contains("catalog lyrics; YouTube Music text differs") == true,
                  "Automatic preference keeps recording-matched catalog words and labels a different untimed native body")
        let catalogEstimatePreferred = LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(earlyEstimate)], policy: .bestAutomatic)
        try check(catalogEstimatePreferred?.isUntimed == false && catalogEstimatePreferred?.isWordSynced == false
                  && catalogEstimatePreferred?.syncDisplayLabel == "Estimated word by word sync"
                  && catalogEstimatePreferred?.source.contains("catalog lyrics; YouTube Music text differs") == true,
                  "A proven catalog estimate beats differing native text without relabeling estimated words as exact")
        for invalid in [candidate(earlyEstimate, title: "Signal (Live)"), candidate(earlyEstimate, artist: "Other Person"), candidate(earlyEstimate, duration: 102)] {
            try check(LyricPolicySelection.select(for: request, native: differentNative, candidates: [invalid], policy: .bestAutomatic)?.isUntimed == true,
                      "Estimate preference retains recording version, performer and duration rejection")
        }
        let unverifiedEstimate = earlyEstimate.withProvenance(.init(provider: .netEase, format: "LRC", verification: .unverified))
        try check(LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(unverifiedEstimate)], policy: .bestAutomatic)?.isUntimed == true,
                  "Differing native text cannot admit an estimate without independent recording proof")
        try check(LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(real, title: "Signal (Live)")], policy: .bestAutomatic)?.isUntimed == true,
                  "Word preference still rejects a different recording version")
        try check(LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(real, artist: "Other Person")], policy: .bestAutomatic)?.isUntimed == true,
                  "Word preference still rejects a different primary performer")
        try check(LyricPolicySelection.select(for: request, native: differentNative, candidates: [candidate(real, duration: 102)], policy: .bestAutomatic)?.isUntimed == true,
                  "Word preference still rejects a recording duration mismatch")
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [candidate(real)], policy: .bestAutomatic)?.isWordSynced == true, "True catalog words outrank native untimed")
        let nativeLines = TimedLyrics(lines: real.lines.map { LyricLine(words: [LyricWord(text: $0.text, start: $0.start, end: $0.end)], start: $0.start, end: $0.end, originalText: $0.text) }, source: "YouTube Music · native line timing", isWordSynced: false)
        for provider in rankedProviders {
            let providerLines = provider == .betterLyricsTTML ? real.lines.enumerated().map { row, line in
                LyricLine(words: line.words.enumerated().map { index, word in LyricWord(text: word.text, start: word.start, end: word.end,
                    timing: row == 0 && index == 0 ? .estimated : .sourceWord) }, start: line.start, end: line.end, originalText: line.text)
            } : real.lines
            let providerEstimate = TimedLyrics(lines: providerLines, source: provider.displayName + " line estimate", isWordSynced: false,
                provenance: .init(provider: provider, format: "line cues", verification: provider == .qq ? .crossSourceAnchors : .catalogMetadata))
            let selected = LyricPolicySelection.select(for: request, native: nativeLines, candidates: [candidate(providerEstimate)], policy: .bestAutomatic)
            try check(selected?.timingProvider == provider && selected?.isUntimed == false && selected?.isWordSynced == false,
                      "Eligible \(provider.displayName) estimates outrank native line estimates without bypassing native anchor verification")
        }
        let grouped = LyricSourcePolicy.preferenceGroups
        try check(grouped.last?.policies == [.nativeYouTube] && grouped.last?.title == "Line sync or lyrics text",
                  "YouTube Music has its own final line/text preference category")
        try check(grouped.first(where: { $0.title == "Allow estimated sync" })?.policies.contains(.nativeYouTube) == false,
                  "Native YouTube is not presented above estimated catalog choices")
        try check(LyricSourcePolicy.automaticEstimatedOrder == rankedProviders + [.nativeYouTube],
                  "Automatic documents every catalog estimate ahead of native fallback")
        let shifted = fixture(text, shift: 3)
        let anchored = LyricPolicySelection.select(for: request, native: nativeLines, candidates: [candidate(shifted)], policy: .bestAutomatic)!
        try check(anchored.isWordSynced && abs(anchored.words[0].start - 5) < 0.001 && anchored.provenance?.offsetSeconds == -3, "Native exact-video line anchors calibrate constant catalog offset")
        let driftLines = shifted.lines.enumerated().map { i, l in LyricLine(words: l.words.map { LyricWord(text: $0.text, start: $0.start + Double(i), end: $0.end + Double(i)) }, start: l.start + Double(i), end: l.end + Double(i), originalText: l.text) }
        let drift = TimedLyrics(lines: driftLines, source: shifted.source, isWordSynced: true, provenance: shifted.provenance)
        let retained = LyricPolicySelection.select(for: request, native: nativeLines, candidates: [candidate(drift)], policy: .bestAutomatic)!
        try check(!retained.isWordSynced && retained.provenance?.format == "native-line-estimate", "Native line clocks defeat drifting catalog words")
        let shortNative = TimedLyrics(lines: Array(nativeLines.lines.prefix(2)), source: nativeLines.source, isWordSynced: false)
        let shortWords = TimedLyrics(lines: Array(shifted.lines.prefix(2)), source: shifted.source, isWordSynced: true, provenance: shifted.provenance)
        try check(LyricPolicySelection.select(for: request, native: shortNative, candidates: [candidate(shortWords)], policy: .bestAutomatic)?.isWordSynced == false, "Insufficient native anchors keep actual native windows")
        let estimated = TimedLyrics(lines: real.lines, source: "LRCLIB · estimated words", isWordSynced: false, provenance: .init(provider: .lrclib, format: "LRC", verification: .catalogMetadata))
        try check(LyricPolicySelection.select(for: request, native: plain, candidates: [candidate(estimated)], policy: .trueWordOnly) == nil, "Strict word policy rejects line-derived estimates")
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(real, artist: "Other Person")], policy: .bestAutomatic) == nil, "Wrong primary performer rejects")
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(real, title: "Signal (Live)")], policy: .bestAutomatic) == nil, "Live version cannot reuse studio cues")
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(real, duration: 102)], policy: .bestAutomatic) == nil, "Known duration mismatch rejects")
        let rawQQ = real.withProvenance(.init(provider: .qq, format: "QRC", verification: .unverified))
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(rawQQ,duration:nil)], policy: .bestAutomatic) == nil, "Automatic QQ rejects unverified query duration")
        try check(LyricPolicySelection.select(for: request, native: nil, candidates: [candidate(rawQQ,duration:nil)], policy: .qqWordTiming) != nil, "Explicit manual QQ keeps honest unverified candidate available")
        let reference = candidate(TimedLyrics(lines: real.lines, source: "LRCLIB", isWordSynced: false, provenance: estimated.provenance))
        let proof = LyricAnchorVerification.calibrate(shifted.withProvenance(rawQQ.provenance!), against: reference, for: request)
        try check(proof?.anchorCount == 7 && proof?.offset == -3 && proof?.lyrics.provenance?.verification == .crossSourceAnchors, "QQ requires spread independent anchors and constant offset proof")
        try check(LyricAnchorVerification.calibrate(drift, against: reference, for: request) == nil, "QQ cannot warp drift into apparent word accuracy")
        let repeated = fixture(Array(repeating: ["same", "repeated", "chorus"], count: 7))
        try check(LyricAnchorVerification.calibrate(repeated, against: candidate(repeated), for: request) == nil, "Repeated lines alone are ambiguous calibration evidence")
        try check(LyricAnchorVerification.calibrate(rawQQ, against: candidate(publicWords), for: request) == nil, "Unverified public TTML cannot launder QQ recording proof")
        let anonymousProof = LyricAnchorVerification.calibrate(publicWords, against: reference, for: request, declaredDuration: 100)
        try check(anonymousProof?.anchorCount == 7 && anonymousProof?.lyrics.provenance?.provider == .betterLyricsTTML,
                  "Anonymous TTML requires spread independent recording anchors in addition to its own duration")
        try check(LyricAnchorVerification.calibrate(publicWords, against: reference, for: request) == nil,
                  "A requested duration is not a declared TTML duration")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"))
        let imported = try await provider.importLyrics(data: Data("[00:01.00]Original imported line\n[00:04.00]".utf8), format: "lrc", for: request)
        let selected = try await provider.lyrics(for: request, nativeLyrics: plain, policy: .trueWordOnly)
        try check(selected?.source == imported.source && selected?.provenance?.provider == .imported, "User recording import wins even strict source policy")
        let overrides = directory.appendingPathComponent("Overrides")
        let file = try FileManager.default.contentsOfDirectory(at: overrides, includingPropertiesForKeys: nil).first!
        let legacy = TimedLyrics(lines: [LyricLine(words: [LyricWord(text: "Original legacy phrase", start: 1, end: 4)], start: 1, end: 4, originalText: "Original legacy phrase")], source: "Imported legacy", isWordSynced: true)
        let legacyObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy))
        try JSONSerialization.data(withJSONObject: ["version": 1, "lyrics": legacyObject]).write(to: file)
        let normalized = try await provider.lyrics(for: request, policy: .trueWordOnly)
        try check(normalized?.isWordSynced == false && normalized?.words.count == 3 && normalized?.source.contains("estimated") == true, "Legacy imported sentence cues retain priority with honest estimate label")
        let mixed = fixture([["I love you我", "morning"]])
        try check(!LyricsTimingQuality.hasWordGranularity(mixed.lines), "CJK character cannot hide multiple Latin words in one cue")
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [SourceFixtureProtocol.self]
        let isolated = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Network/Lyrics"), session: URLSession(configuration: config))
        let first = try await isolated.sourceCandidates(for: request, policy: .netEase)
        let publicNetwork = try await isolated.lyrics(for: request, nativeLyrics: NativeLyricsTimingAssist.plainEvidence(first[0].lyrics), policy: .betterLyricsTTML)
        try check(publicNetwork?.isWordSynced == true && publicNetwork?.provenance?.provider == .betterLyricsTTML, "Actual public endpoint parsing and source policy adopt proven word cues")
        let requestCount = SourceFixtureProtocol.requestCount()
        let second = try await isolated.sourceCandidates(for: request, policy: .netEase)
        try check(first.count == second.count && SourceFixtureProtocol.requestCount() == requestCount, "Repeated phase reuses bounded raw-candidate cache")
        let wrongRequest = LyricsTrackRequest(title: request.title, artist: "Other Person", duration: request.duration)
        _ = try await isolated.sourceCandidates(for: wrongRequest, policy: .netEase)
        try check(SourceFixtureProtocol.requestCount() > requestCount, "Raw cache cannot cross performer changes")
        let beforePolicy = SourceFixtureProtocol.requestCount()
        let strict = try await isolated.lyrics(for: request, policy: .netEaseWords)
        try check(strict?.isWordSynced == true && SourceFixtureProtocol.requestCount() > beforePolicy, "Policy switches isolate source and result caches")
        let beforeRetry = SourceFixtureProtocol.requestCount()
        _ = try await isolated.lyrics(for: request, forceRefresh: true, nativeLyrics: plain, policy: .bestAutomatic)
        _ = try await isolated.sourceCandidates(for: request, policy: .netEase)
        try check(SourceFixtureProtocol.requestCount() > beforeRetry, "Retry clears candidate cache before immediate native presentation")
        let nativeFirst = NativeLyricsTimingAssist.plainEvidence(first[0].lyrics)
        let firstStrict = try await isolated.lyrics(for: request, nativeLyrics: nativeFirst, policy: .trueWordOnly)
        try check(firstStrict?.isWordSynced == true, "Strict native phase finds current matching source cues")
        let revisedNative = TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "Completely changed native text")], source: "YouTube Music", isWordSynced: false, isUntimed: true)
        let revisedStrict = try await isolated.lyrics(for: request, nativeLyrics: revisedNative, policy: .trueWordOnly)
        try check(revisedStrict?.isWordSynced == true && revisedStrict?.source.contains("catalog lyrics; YouTube Music text differs") == true
                  && revisedStrict?.source.hasPrefix("YouTube Music") == false, "Native revision cannot reuse old aligned text; word preference selects the labeled catalog body")
        print("\(count) source-policy/parser/anchor checks passed")
    }
}
