import Foundation

/// No request may leave this process, including unexpected future endpoints.
/// Empty catalog responses exercise the native fallback without a live service.
private final class NativeLyricsFixtureProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests: [String] = []

    static var requestCount: Int { lock.lock(); defer { lock.unlock() }; return requests.count }
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Self.self]
        configuration.httpShouldSetCookies = false; configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        Self.lock.lock(); Self.requests.append(url.absoluteString); Self.lock.unlock()
        let body: Any
        let status: Int
        if url.host == "music.163.com", url.path.contains("search/get") {
            body = ["result": ["songs": [] as [String]]]; status = 200
        } else if url.host == "lrclib.net", url.path.hasSuffix("/search") {
            body = [] as [String]; status = 200
        } else if url.host == "api.betterlyrics.org" {
            body = [:] as [String: String]; status = 200
        } else {
            body = [:] as [String: String]; status = 404
        }
        let data = try! JSONSerialization.data(withJSONObject: body)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct NativeYouTubeLyricsTests {
    static func check(_ value: Bool, _ message: String = "Native fixture failed", line: UInt = #line) { precondition(value, message + " at line \(line)") }
    @MainActor static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("native-youtube-lyrics.json")
        let session = UUID().uuidString, now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
        var source: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7,
            "mediaId": "fixture-video", "title": "Original test song", "artist": "Test artist", "pageURL": "https://music.youtube.com/watch?v=fixture-video",
            "duration": 100, "position": 2, "playbackRate": 1, "paused": true, "buffering": false, "isAdvertisement": false,
            "observedAt": now, "sampledAt": now, "receivedAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
            "documentID": "doc", "sequence": 20, "event": "pause", "connected": true, "nativeSessionID": session]
        func snapshot() throws -> ChromePlaybackSnapshot {
            try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: source))
        }
        var record: [String: Any] = ["protocolVersion": 1, "mediaId": "fixture-video", "tabId": 7, "documentID": "doc", "sourceSequence": 15,
            "capturedAt": now, "publishedAt": now, "receivedAt": now, "receivedUptime": uptime, "nativeSessionID": session,
            "revision": "fixture-revision", "status": "timed", "source": "YouTube Music", "lines": [
                ["text": "First original phrase", "startMilliseconds": 1200, "endMilliseconds": 2400],
                ["text": "Second original phrase", "startMilliseconds": 4000, "endMilliseconds": 5100]]]
        func write() throws { try JSONSerialization.data(withJSONObject: record).write(to: file, options: .atomic) }
        func read() throws -> NativeYouTubeLyricsResult? { NativeYouTubeLyricsReader.readLatest(for: try snapshot(), at: Date(timeIntervalSince1970: now), uptime: uptime, fileURL: file) }
        try write()
        let result = try read()!
        check(result.status == .timed && result.lyrics?.isWordSynced == false)
        check(result.lyrics?.words.count == 2 && result.lyrics?.lines[0].end == 2.4 && result.lyrics?.lines[1].start == 4)
        // Safari has its own native-cue channel and session; decoding the same
        // YouTube cue format must not mix it with Chrome's file/session.
        let safariFile = directory.appendingPathComponent("native-youtube-lyrics-safari.json")
        let safariSession = UUID().uuidString
        var safariSource = source; safariSource["source"] = "youtube-music-safari"; safariSource["nativeSessionID"] = safariSession
        var safariRecord = record; safariRecord["nativeSessionID"] = safariSession
        try JSONSerialization.data(withJSONObject: safariRecord).write(to: safariFile, options: .atomic)
        let safariSnapshot = try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: safariSource))
        let safariResult = NativeYouTubeLyricsReader.readLatest(for: safariSnapshot, at: Date(timeIntervalSince1970: now), uptime: uptime, fileURL: safariFile)
        check(safariResult?.lyrics?.lines == result.lyrics?.lines, "Safari preserves actual YouTube line boundaries")
        check(safariResult?.revision != result.revision, "Safari native cue identity stays session-specific")
        check(NativeYouTubeLyricsReader.readLatest(for: safariSnapshot, at: Date(timeIntervalSince1970: now), uptime: uptime, fileURL: file) == nil, "Chrome's native file cannot supply a Safari session")
        check(try read()?.revision == result.revision, "Alternating Safari and Chrome files retains each original cue result")
        source["sequence"] = 21
        check(try read()?.revision == result.revision, "Heartbeat must not retrigger native lookup")
        for (key, replacement) in [("mediaId", "cover" as Any), ("documentID", "other"), ("nativeSessionID", UUID().uuidString), ("tabId", 8), ("sourceSequence", 22)] {
            let old = record[key]; record[key] = replacement; try write()
            check(try read() == nil, "Identity mismatch must be rejected: \(key)")
            record[key] = old
        }
        record["status"] = "untimed"; record["lines"] = []; try write()
        check(try read()?.status == .untimed && read()?.lyrics == nil)
        let originalJapanese = ["青い風と Tokyo の朝", "", "「明日へ」走ろう、君と！"]
        record["plainLines"] = originalJapanese; record["attribution"] = "Source: LyricFind"; try write()
        let plain = try read()!.lyrics!
        check(plain.isUntimed && plain.words.isEmpty && plain.lines.map(\.text) == originalJapanese)
        check(plain.source == "YouTube Music · Source: LyricFind", "Attribution belongs to YouTube's response, not a direct LyricFind lookup")
        check(!LyricsTimingQuality.isUsable(plain, duration: 100))
        let transport = NativeLyricsFixtureProtocol.session()
        defer { transport.invalidateAndCancel() }
        let plainProvider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("PlainLyrics"), session: transport)
        let plainRequest = LyricsTrackRequest(title: "Original Japanese fixture", artist: "Test artist", duration: 100, mediaID: "fixture-video")
        let primary = try await plainProvider.lyrics(for: plainRequest, nativeLyrics: plain)
        check(primary?.isUntimed == true && primary?.lines.map(\.text) == originalJapanese,
              "Native text is the final fallback after every catalog returns no usable timing")
        check(NativeLyricsFixtureProtocol.requestCount > 0, "Automatic must actually check catalogs before untimed native text")
        check(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("PlainLyrics").path))
        check(LyricsParser.estimatedTokens(originalJapanese[0]).allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, "Japanese/Latin separators must not acquire word timing")
        let catalog = LyricsParser.lrc("[00:01.20]青い風と Tokyo の朝\n[00:05.00]「明日へ」走ろう、君と！", duration: 100, source: "Original catalog fixture")!
        let assisted = NativeLyricsTimingAssist.align(native: plain, catalog: catalog, duration: 100, catalogDuration: 100)
        check(assisted != nil && assisted?.isUntimed == false && assisted?.isWordSynced == false)
        check(assisted?.lines.map(\.text).joined(separator: "\n") == originalJapanese.joined(separator: "\n"))
        check(assisted?.words.map(\.start) == catalog.words.map(\.start) && assisted?.words.map(\.end) == catalog.words.map(\.end))
        check(assisted!.source.contains("Source: LyricFind · timing from Original catalog fixture"))
        check(NativeLyricsTimingAssist.align(native: plain, catalog: catalog, duration: 100, catalogDuration: 101.01) == nil)
        check(NativeLyricsTimingAssist.align(native: plain, catalog: catalog, duration: nil, catalogDuration: 100) == nil)
        let romanized = LyricsParser.lrc("[00:01.20]Aoi kaze to Tokyo no asa\n[00:05.00]Ashita e hashirou kimi to", duration: 100)!
        check(NativeLyricsTimingAssist.align(native: plain, catalog: romanized, duration: 100, catalogDuration: 100) == nil)
        let reordered = TimedLyrics(lines: Array(catalog.lines.reversed()), source: catalog.source, isWordSynced: false)
        check(NativeLyricsTimingAssist.align(native: plain, catalog: reordered, duration: 100, catalogDuration: 100) == nil)
        let repeated = TimedLyrics(lines: [plain.lines[0], plain.lines[0], plain.lines[2]], source: plain.source, isWordSynced: false, isUntimed: true)
        check(NativeLyricsTimingAssist.align(native: repeated, catalog: catalog, duration: 100, catalogDuration: 100) == nil, "Partial/duplicate chorus coverage must not align")
        record.removeValue(forKey: "plainLines"); record.removeValue(forKey: "attribution")
        record["status"] = "timed"; record["lines"] = [["text": "Original text", "startMilliseconds": 1000, "endMilliseconds": 1000]]; try write()
        check(try read() == nil)
        source["isAdvertisement"] = true
        check(try read() == nil)
        source["isAdvertisement"] = false; source["nativeConnectionClosed"] = true
        check(try read() == nil)
        source["nativeConnectionClosed"] = false; source["sampledAt"] = now - 6
        check(try read() == nil)
        record["lines"] = [["text": "Original paused phrase", "startMilliseconds": 1200, "endMilliseconds": 2400]]
        try write()
        source["sampledAt"] = now - 60; source["observedAt"] = now - 60
        source["receivedAt"] = now - 60; source["receivedUptime"] = uptime - 60
        source["pausedLeasePublishedAt"] = now; source["pausedLeaseReceivedAt"] = now
        source["pausedLeaseReceivedUptime"] = uptime
        check(try read()?.status == .timed, "Verified paused lease must keep exact native cues available")
        check(try snapshot().estimatedPosition(at: Date(timeIntervalSince1970: now), uptime: uptime) == 2)
        source["paused"] = false
        check(try read() == nil, "Playing source must retain strict freshness")
        source["paused"] = true; source["buffering"] = true
        check(try read() == nil, "Buffering must not acquire a paused lease")
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: transport)
        let request = LyricsTrackRequest(title: "Original test song", artist: "Test artist", duration: 100, mediaID: "fixture-video")
        let native = result.lyrics!
        let preferred = try await provider.lyrics(for: request, nativeLyrics: native)
        check(preferred?.source.contains(native.source) == true)
        check(preferred?.source.contains("estimated words") == true && preferred?.isWordSynced == false)
        check(preferred?.lines.first?.start == native.lines.first?.start && preferred?.lines.first?.end == native.lines.first?.end)
        check(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Lyrics").path), "Native cues must not enter catalog cache")
        let imported = try await provider.importLyrics(data: Data("[00:01.00]Original imported phrase\n[00:04.00]Original final phrase".utf8), format: "lrc", for: request)
        let beforeImportSelection = NativeLyricsFixtureProtocol.requestCount
        let override = try await provider.lyrics(for: request, forceRefresh: true, nativeLyrics: native)
        check(override?.source == imported.source, "User import must outrank native source")
        check(NativeLyricsFixtureProtocol.requestCount == beforeImportSelection, "An import wins before any catalog request")

        // Exercise the actual selection gates with recording-matched authored
        // and estimated candidates, not assumptions about a provider's name.
        let rankedRequest = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100)
        func stamp(_ second: Int) -> String { String(format: "%02d:%02d.00", second / 60, second % 60) }
        let phrases = (0..<7).map { "Small bright window\($0)" }
        let wordLRC = phrases.enumerated().map { index, phrase in
            let start = 5 + index * 10
            let words = phrase.split(separator: " ").enumerated().map { offset, word in "<\(stamp(start + offset))>\(word) " }.joined()
            return "[\(stamp(start))]" + words + "<\(stamp(start + 3))>"
        }.joined(separator: "\n")
        let lineLRC = phrases.enumerated().map { "[\(stamp(5 + $0.offset * 10))]\($0.element)" }.joined(separator: "\n")
        let proof = LyricTimestampProvenance(provider: .lrclib, format: "Fixture LRC", recordID: "fixture", verification: .catalogMetadata)
        let authored = LyricsParser.lrc(wordLRC, duration: 100, source: "LRCLIB fixture")!.withProvenance(proof)
        let estimated = LyricsParser.lrc(lineLRC, duration: 100, source: "LRCLIB estimated fixture")!.withProvenance(proof)
        let nativeText = TimedLyrics(lines: phrases.map { LyricLine(words: [], start: 0, end: 0, originalText: $0) },
            source: "YouTube Music", isWordSynced: false, isUntimed: true)
        let nativeLines = TimedLyrics(lines: authored.lines.map {
            LyricLine(words: [LyricWord(text: $0.text, start: $0.start, end: $0.end, timing: .estimated)],
                      start: $0.start, end: $0.end, originalText: $0.text)
        }, source: "YouTube Music · native line timing", isWordSynced: false)
        func candidate(_ lyrics: TimedLyrics) -> LyricsCandidate {
            .init(lyrics: lyrics, matchScore: 10, recordedDuration: 100, recordingArtist: "Paper Moon", recordingTitle: "Signal")
        }
        func choose(_ values: [TimedLyrics], native: TimedLyrics) -> TimedLyrics? {
            LyricPolicySelection.select(for: rankedRequest, native: native, candidates: values.map(candidate), policy: .bestAutomatic)
        }
        let exactFirst = choose([estimated, authored], native: nativeText)
        check(exactFirst?.isWordSynced == true && exactFirst?.timingProvider == .lrclib,
              "Authored word timestamps outrank estimated catalog words and native text")
        let estimatesSecond = choose([estimated], native: nativeText)
        check(estimatesSecond?.isUntimed == false && estimatesSecond?.isWordSynced == false && estimatesSecond?.timingProvider == .lrclib,
              "Recording-matched catalog estimates precede native text-only fallback")
        let nativeThird = choose([], native: nativeLines)
        check(nativeThird?.isUntimed == false && nativeThird?.isWordSynced == false && nativeThird?.source.contains("estimated words") == true,
              "Native line clocks supply labeled estimates when catalog timing is absent")
        check(choose([], native: nativeText)?.isUntimed == true, "Text-only native lyrics are last")
        check(LyricPolicySelection.select(for: rankedRequest, native: nativeText, candidates: [candidate(estimated)], policy: .trueWordOnly) == nil,
              "Exact-only policy never admits estimates or native plain text")
        print("PASS native YouTube reader: session/document/recording/cache and stale guards, Japanese attribution, native windows, imports, exact → estimate → native lines → text fallback; all HTTP intercepted")
    }
}
