import Foundation

private enum OrderFailure: Error { case assertion(String) }
private final class OrderedSourceProtocol: URLProtocol, @unchecked Sendable {
    enum Mode: String { case earlyExact, lateExact, estimated, nativeLineEstimates, aliasExact, aliasMissing, aliasFailure, textOnly, delayed }
    static let matchingText = ["Morning window glow", "City lights awaken", "Gentle moments linger", "Silver clouds drift", "Quiet hearts wander", "Golden hours fade", "Distant stars shimmer"]
    static var matchingLRC: String { matchingText.enumerated().map { String(format: "[%02d:%02d.00]", (5 + $0.offset * 10) / 60, (5 + $0.offset * 10) % 60) + $0.element }.joined(separator: "\n") + "\n[01:10.00]" }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var mode: Mode = .earlyExact
    nonisolated(unsafe) private static var trace: [String] = []
    nonisolated(unsafe) private static var stopped = 0
    static func reset(_ value: Mode) { lock.lock(); mode = value; trace = []; stopped = 0; lock.unlock() }
    static func state() -> (Mode, [String], Int) { lock.lock(); defer { lock.unlock() }; return (mode, trace, stopped) }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!, path = url.path
        let stage: String
        if url.host == "www.youtube.com", path == "/oembed" { stage = "Video title" }
        else if path.contains("search/get") { stage = "NetEase search" }
        else if path.contains("song/lyric") { stage = "NetEase lyrics" }
        else if url.host == "raw.githubusercontent.com" { stage = "Community TTML" }
        else if url.host == "lrclib.net" { stage = "LRCLIB" }
        else if path.hasPrefix("/qq/") { stage = "QQ" }
        else { stage = "Better Lyrics TTML" }
        Self.lock.lock(); let mode = Self.mode; Self.trace.append(stage); Self.lock.unlock()
        if mode == .delayed { return }
        let isAliasMode = [.aliasExact, .aliasMissing, .aliasFailure].contains(mode)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let isLiveQuery = query.contains { $0.value?.contains("Live") == true }
        let isAliasLyrics = stage == "NetEase lyrics" && query.contains { $0.name == "id" && $0.value == "124" }
        var status = 200
        var body: Any = [:]
        if stage == "Video title" {
            if mode == .aliasFailure {
                client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost)); return
            }
            if isAliasMode { body = ["title": "Paper Moon - Signal Official Audio"] }
            else { status = 404 }
        } else if stage == "NetEase search" {
            let songs: [[String: Any]] = isAliasMode && !isLiveQuery && mode != .aliasExact ? []
                : [["id": isAliasMode && !isLiveQuery ? 124 : 123, "name": isAliasMode && isLiveQuery ? "Signal (Live)" : "Signal", "artists": [["name": "Paper Moon"]], "duration": 100000]]
            body = ["result": ["songs": songs]]
        } else if stage == "NetEase lyrics" && mode != .textOnly {
            body = mode == .nativeLineEstimates ? ["lrc": ["lyric": Self.matchingLRC]] : mode == .earlyExact || isAliasLyrics
                ? ["yrc": ["lyric": "[1000,3000](1000,500,0)Morning (2000,500,0)window (3000,500,0)glow"]]
                : ["lrc": ["lyric": "[00:01.00]Morning window glow\n[00:04.00]"]]
        } else if stage == "LRCLIB" && path == "/api/get" && mode != .textOnly && !isAliasMode {
            body = ["id": 456, "trackName": "Signal", "artistName": "Paper Moon", "duration": 100,
                    "syncedLyrics": mode == .nativeLineEstimates ? Self.matchingLRC : mode == .lateExact
                    ? "[00:01.00]<00:01.00>Morning <00:02.00>window <00:03.00>glow<00:04.00>"
                    : "[00:01.00]Morning window glow\n[00:04.00]"]
        } else if stage == "LRCLIB" && path == "/api/search" { body = [] }
        else { status = 404 }
        let data = try! JSONSerialization.data(withJSONObject: body)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { Self.lock.lock(); Self.stopped += 1; Self.lock.unlock() }
}

@main @MainActor struct AutomaticSourceOrderTests {
    private static var checks = 0
    private static var cases: [[String: Any]] = []
    private static let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100, mediaID: "AbCdEfGhI03")
    private static var nativeText: TimedLyrics {
        TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "Morning window glow")],
            source: "YouTube Music", isWordSynced: false, isUntimed: true)
    }
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw OrderFailure.assertion(message) }; checks += 1; print("PASS \(message)")
    }
    private static func provider(_ directory: URL, cacheName: String? = nil) -> LyricsProvider {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OrderedSourceProtocol.self]
        return LyricsProvider(cacheDirectory: directory.appendingPathComponent(cacheName ?? UUID().uuidString).appendingPathComponent("Lyrics"),
                              session: URLSession(configuration: configuration))
    }
    private static func record(_ name: String, _ selected: TimedLyrics?, report: LyricSourceReport) {
        cases.append(["name": name, "provider": selected?.timingProvider.rawValue ?? "none",
            "timing": selected?.syncDisplayLabel ?? "none", "trace": OrderedSourceProtocol.state().1,
            "checks": report.rows.map { ["provider": $0.provider.rawValue, "status": $0.check.rawValue, "selected": $0.selected] }])
    }
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("automatic-source-order-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        OrderedSourceProtocol.reset(.earlyExact)
        let early = provider(directory)
        let earlyResult = try await early.lyrics(for: request, nativeLyrics: nativeText)
        let earlyTrace = OrderedSourceProtocol.state().1
        try check(earlyResult?.isWordSynced == true && earlyResult?.timingProvider == .netEase, "Automatic returns the first eligible exact source instead of native text")
        try check(earlyTrace == ["NetEase search", "NetEase lyrics"], "An exact NetEase result skips all later provider requests")
        let earlyReport = await early.sourceReport(for: request, nativeLyrics: nativeText, nativeObserved: true, policy: .bestAutomatic, selected: earlyResult)
        try check(earlyReport.rows.first { $0.provider == .lrclib }?.check == .notChecked && earlyReport.rows.first { $0.provider == .communityTTML }?.check == .notChecked,
                  "Unrequested providers remain Not checked in current-song results")
        _ = try await early.lyrics(for: request, nativeLyrics: nativeText)
        try check(OrderedSourceProtocol.state().1 == earlyTrace, "An unchanged request reuses exact raw candidates without another request")
        record("early exact", earlyResult, report: earlyReport)

        // Raw cache identity is the recording/policy, not stale native admission.
        // A new native clock rejects these catalog anchors and resumes the tail.
        let revisedNative = TimedLyrics(lines: [LyricLine(words: [LyricWord(text: "A different source shelf", start: 1, end: 4)], start: 1, end: 4, originalText: "A different source shelf")],
            source: "YouTube Music · native line timing", isWordSynced: false)
        let revisedResult = try await early.lyrics(for: request, nativeLyrics: revisedNative)
        try check(revisedResult?.isWordSynced == false && revisedResult?.timingProvider == .nativeYouTube,
                  "Changed native clocks cannot reuse a formerly admitted catalog timeline")
        let revisionTrace = OrderedSourceProtocol.state().1
        try check(revisionTrace.contains("Community TTML") && revisionTrace.contains("LRCLIB") && revisionTrace.contains("Better Lyrics TTML") && revisionTrace.contains("QQ"),
                  "Changed native evidence resumes every previously unchecked exact provider")
        try check(revisionTrace.filter { $0 == "NetEase lyrics" }.count == 1, "Resumed exact search reuses observed NetEase cues rather than refetching them")
        record("native revision resumes providers", revisedResult,
               report: await early.sourceReport(for: request, nativeLyrics: revisedNative, nativeObserved: true, policy: .bestAutomatic, selected: revisedResult))

        OrderedSourceProtocol.reset(.lateExact)
        let late = provider(directory)
        let lateResult = try await late.lyrics(for: request, nativeLyrics: nativeText)
        let lateTrace = OrderedSourceProtocol.state().1
        try check(lateResult?.isWordSynced == true && lateResult?.timingProvider == .lrclib,
                  "LRCLIB exact words beat an earlier NetEase estimate and native text")
        try check(lateTrace.firstIndex(of: "NetEase lyrics")! < lateTrace.firstIndex(of: "Community TTML")!
                  && lateTrace.firstIndex(of: "Community TTML")! < lateTrace.firstIndex(of: "LRCLIB")!,
                  "Exact sources are requested one by one in documented rank order")
        try check(!lateTrace.contains("Better Lyrics TTML") && !lateTrace.contains("QQ"), "A later exact success also skips lower-ranked gateway requests")
        let lateReport = await late.sourceReport(for: request, nativeLyrics: nativeText, nativeObserved: true, policy: .bestAutomatic, selected: lateResult)
        try check(lateReport.selectedProvider == .lrclib && lateReport.rows.first { $0.provider == .netEase }?.timing == .estimated,
                  "The source report distinguishes the winning exact source from an earlier estimate")
        record("later exact beats estimates", lateResult, report: lateReport)

        OrderedSourceProtocol.reset(.estimated)
        let estimated = provider(directory)
        let estimatedResult = try await estimated.lyrics(for: request, nativeLyrics: nativeText)
        let estimateTrace = OrderedSourceProtocol.state().1
        try check(estimatedResult?.isWordSynced == false && estimatedResult?.isUntimed == false && estimatedResult?.timingProvider == .netEase,
                  "The highest-ranked eligible estimate wins only after exact sources finish")
        try check(estimateTrace.contains("QQ") && estimateTrace.contains("Better Lyrics TTML"), "An early estimate cannot short-circuit the exact tier")
        record("estimates after every exact provider", estimatedResult,
               report: await estimated.sourceReport(for: request, nativeLyrics: nativeText, nativeObserved: true, policy: .bestAutomatic, selected: estimatedResult))
        OrderedSourceProtocol.reset(.nativeLineEstimates)
        let matchingNativeLines = TimedLyrics(lines: OrderedSourceProtocol.matchingText.enumerated().map { index, text in
            let start = Double(5 + index * 10), end = index == 6 ? 70 : start + 10
            return LyricLine(words: [LyricWord(text: text, start: start, end: end)], start: start, end: end, originalText: text)
        },
            source: "YouTube Music · native line timing", isWordSynced: false)
        let nativeCompetition = provider(directory)
        let catalogEstimate = try await nativeCompetition.lyrics(for: request, nativeLyrics: matchingNativeLines)
        try check(catalogEstimate?.timingProvider == .netEase && catalogEstimate?.isUntimed == false && catalogEstimate?.isWordSynced == false,
                  "Eligible catalog word estimates beat native line estimates after the exact tier")
        try check(OrderedSourceProtocol.state().1.contains("QQ") && OrderedSourceProtocol.state().1.contains("Better Lyrics TTML"),
                  "Native line timing cannot skip any exact provider before choosing a catalog estimate")
        record("catalog estimate before native lines", catalogEstimate,
               report: await nativeCompetition.sourceReport(for: request, nativeLyrics: matchingNativeLines, nativeObserved: true, policy: .bestAutomatic, selected: catalogEstimate))

        OrderedSourceProtocol.reset(.textOnly)
        let onlyNativeLines = provider(directory)
        let nativeEstimate = try await onlyNativeLines.lyrics(for: request, nativeLyrics: matchingNativeLines)
        try check(nativeEstimate?.timingProvider == .nativeYouTube && nativeEstimate?.isUntimed == false && nativeEstimate?.isWordSynced == false,
                  "Native line-derived word estimates remain available only after catalog timed results are unavailable")
        try check(OrderedSourceProtocol.state().1.contains("QQ"), "Native line fallback waits for the complete exact search")

        OrderedSourceProtocol.reset(.textOnly)
        let text = provider(directory)
        let textResult = try await text.lyrics(for: request, nativeLyrics: nativeText)
        try check(textResult?.isUntimed == true && OrderedSourceProtocol.state().1.contains("QQ"), "Text-only native lyrics are the last fallback after every timed provider")
        record("text only last", textResult,
               report: await text.sourceReport(for: request, nativeLyrics: nativeText, nativeObserved: true, policy: .bestAutomatic, selected: textResult))

        OrderedSourceProtocol.reset(.delayed)
        let cancelled = provider(directory)
        let pending = Task { try await cancelled.lyrics(for: request, nativeLyrics: nativeText) }
        for _ in 0..<100 where OrderedSourceProtocol.state().1.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        pending.cancel()
        do { _ = try await pending.value; throw OrderFailure.assertion("Cancelled lookup published fallback") }
        catch is CancellationError { }
        let cancelledReport = await cancelled.sourceReport(for: request, nativeLyrics: nativeText, nativeObserved: true, policy: .bestAutomatic, selected: nil)
        try check(cancelledReport.selectedProvider == nil && cancelledReport.rows.first { $0.provider == .netEase }?.check == .notChecked,
                  "Cancellation cannot publish fallback or persist a partial lookup as completed")
        try check(OrderedSourceProtocol.state().2 > 0, "Cancelling an exact phase cancels its URL loading")
        record("cancelled exact phase", nil, report: cancelledReport)

        // Imports precede even the exact phase, and manual policies keep their
        // explicit native-only behavior without unwanted catalog requests.
        OrderedSourceProtocol.reset(.earlyExact)
        let importedProvider = provider(directory)
        _ = try await importedProvider.importLyrics(data: Data("[00:01.00]My imported line\n[00:04.00]".utf8), format: "lrc", for: request)
        let imported = try await importedProvider.lyrics(for: request, nativeLyrics: nativeText)
        try check(imported?.timingProvider == .imported && OrderedSourceProtocol.state().1.isEmpty, "Recording imports remain above every Automatic tier")
        let manual = provider(directory)
        let manualResult = try await manual.lyrics(for: request, nativeLyrics: nativeText, policy: .nativeYouTube)
        try check(manualResult?.isUntimed == true && OrderedSourceProtocol.state().1.isEmpty, "The explicit YouTube Music choice remains native-only")

        let missingMetadata = try await manual.lyrics(for: .init(title: "Signal", artist: "", duration: 100), nativeLyrics: nativeText)
        try check(missingMetadata?.isUntimed == true && OrderedSourceProtocol.state().1.isEmpty,
                  "Missing catalog metadata still permits validated exact-video native text without network queries")

        let aliasRequest = LyricsTrackRequest(title: "Signal (Live)", artist: "Paper Moon", duration: 100, mediaID: "AbCdEfGhI03")
        for mode in [OrderedSourceProtocol.Mode.aliasExact, .aliasMissing, .aliasFailure] {
            OrderedSourceProtocol.reset(mode)
            let aliasProvider = provider(directory)
            let selected = try await aliasProvider.lyrics(for: aliasRequest)
            let trace = OrderedSourceProtocol.state().1
            try check(trace.contains("Video title") && trace.firstIndex(of: "QQ")! < trace.firstIndex(of: "Video title")!,
                      "A primary estimate checks every exact source before the permitted alternate video title")
            if mode == .aliasExact {
                try check(selected?.isWordSynced == true && selected?.source.contains("video edit") == true,
                          "Exact words from permitted alternate metadata beat a primary estimate")
            } else {
                try check(selected?.isWordSynced == false && selected?.isUntimed == false && selected?.timingProvider == .netEase,
                          "A missing or failed alternate lookup preserves the verified primary estimate")
            }
        }

        OrderedSourceProtocol.reset(.estimated)
        let cacheName = "PersistedAutomatic"
        let persisted = provider(directory, cacheName: cacheName)
        let persistedEstimate = try await persisted.lyrics(for: request)
        try check(persistedEstimate?.isWordSynced == false && persistedEstimate?.isUntimed == false,
                  "A native-less Automatic estimate is persisted only after the exact phase completes")
        let cacheFolder = directory.appendingPathComponent(cacheName).appendingPathComponent("Lyrics")
        let cacheFile = try FileManager.default.contentsOfDirectory(at: cacheFolder, includingPropertiesForKeys: nil).first!
        let currentCache = try JSONSerialization.jsonObject(with: Data(contentsOf: cacheFile)) as! [String: Any]
        try check(currentCache["version"] as? Int == 8, "Automatic cache entries identify the catalog-before-native ranked-search schema independently of manual policies")
        for legacyVersion in [5, 6, 7] {
            var oldEstimate = currentCache; oldEstimate["version"] = legacyVersion
            try JSONSerialization.data(withJSONObject: oldEstimate).write(to: cacheFile, options: .atomic)
            OrderedSourceProtocol.reset(.earlyExact)
            let restarted = provider(directory, cacheName: cacheName)
            let recovered = try await restarted.lyrics(for: request)
            try check(recovered?.isWordSynced == true && recovered?.timingProvider == .netEase,
                      "Persisted legacy schema \(legacyVersion) estimate cannot bypass Automatic's exact tier after restart")
            try check(OrderedSourceProtocol.state().1 == ["NetEase search", "NetEase lyrics"],
                      "Rejecting legacy schema \(legacyVersion) triggers real exact-provider lookup")
        }
        // Fresh ranked-search evidence may briefly avoid duplicate work; an
        // estimated cache cannot hide new exact availability for fourteen days.
        var freshEstimate = currentCache; freshEstimate["savedAt"] = Date().timeIntervalSinceReferenceDate
        try JSONSerialization.data(withJSONObject: freshEstimate).write(to: cacheFile, options: .atomic)
        OrderedSourceProtocol.reset(.earlyExact)
        let freshRestart = provider(directory, cacheName: cacheName)
        let reusedFresh = try await freshRestart.lyrics(for: request)
        try check(reusedFresh?.isWordSynced == false && OrderedSourceProtocol.state().1.isEmpty,
                  "A fresh exhaustive exact-phase fallback avoids duplicate requests for at most two minutes")
        var agedEstimate = currentCache; agedEstimate["savedAt"] = Date().addingTimeInterval(-180).timeIntervalSinceReferenceDate
        try JSONSerialization.data(withJSONObject: agedEstimate).write(to: cacheFile, options: .atomic)
        OrderedSourceProtocol.reset(.earlyExact)
        let agedRestart = provider(directory, cacheName: cacheName)
        let upgraded = try await agedRestart.lyrics(for: request)
        try check(upgraded?.isWordSynced == true && OrderedSourceProtocol.state().1 == ["NetEase search", "NetEase lyrics"],
                  "An expired ranked-search estimate checks exact sources again instead of reusing a fourteen-day fallback")
        record("expired persisted estimate upgrades to exact", upgraded,
               report: await agedRestart.sourceReport(for: request, nativeLyrics: nil, nativeObserved: false, policy: .bestAutomatic, selected: upgraded))

        // A background process must not retain every song it has encountered.
        // Exercise both network-save and cold disk-adoption paths; evicted RAM
        // entries must still recover the same proof-checked words without HTTP.
        OrderedSourceProtocol.reset(.earlyExact)
        let bounded = provider(directory, cacheName: "BoundedSongs")
        let manySongs = (0..<24).map { index in
            LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100,
                               mediaID: String(format: "Cache%06d", index))
        }
        for song in manySongs {
            let result = try await bounded.lyrics(for: song)
            try check(result?.isWordSynced == true, "Each distinct cache recording retains exact words")
        }
        let boundedCounts = await bounded.memoryCacheCounts
        try check(boundedCounts.timelines == 16, "Successful song lookups retain at most sixteen timelines in RAM")
        OrderedSourceProtocol.reset(.delayed)
        let evicted = try await bounded.lyrics(for: manySongs[0])
        try check(evicted?.isWordSynced == true && OrderedSourceProtocol.state().1.isEmpty,
                  "An evicted song reloads exact disk lyrics without another network lookup")
        let cold = provider(directory, cacheName: "BoundedSongs")
        for song in manySongs { _ = try await cold.lyrics(for: song) }
        let coldCounts = await cold.memoryCacheCounts
        try check(coldCounts.timelines == 16 && OrderedSourceProtocol.state().1.isEmpty,
                  "Cold disk-cache adoption obeys the same memory bound and avoids HTTP")
        for index in 0..<260 {
            _ = try await bounded.lyrics(for: .init(title: "Missing song \(index)", artist: "Paper Moon", duration: 100),
                                         policy: .nativeYouTube)
        }
        let missCounts = await bounded.memoryCacheCounts
        try check(missCounts.misses == 128 && OrderedSourceProtocol.state().1.isEmpty,
                  "Distinct native-only misses stay bounded without catalog requests")
        await bounded.trimMemoryCaches(at: Date().addingTimeInterval(301))
        let expiredMisses = await bounded.memoryCacheCounts
        try check(expiredMisses.misses == 0 && expiredMisses.timelines == 16,
                  "Expired negative entries are removed while authored word timelines remain")
        await bounded.trimMemoryCaches(at: Date().addingTimeInterval(14 * 24 * 3600 + 1))
        let expiredWords = await bounded.memoryCacheCounts
        try check(expiredWords.timelines == 0, "Expired authored timelines are released from RAM")
        await freshRestart.trimMemoryCaches(at: Date().addingTimeInterval(121))
        let expiredEstimate = await freshRestart.memoryCacheCounts
        try check(expiredEstimate.timelines == 0, "Automatic estimates leave RAM after their two-minute lifetime")

        let evidence = URL(fileURLWithPath: "build/source-order-1.13")
        try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
        let report: [String: Any] = ["checks": checks, "exactOrder": LyricSourcePolicy.automaticExactOrder.map(\.rawValue),
            "estimatedOrder": LyricSourcePolicy.automaticEstimatedOrder.map(\.rawValue), "cases": cases,
            "scope": "Production provider, parser, selection and observation paths with URLProtocol response fixtures. No network, audio ground truth, Chrome interaction, or installed preference writes."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: evidence.appendingPathComponent("verification.json"))
        print("PASS \(checks) staged Automatic source checks")
    }
}
