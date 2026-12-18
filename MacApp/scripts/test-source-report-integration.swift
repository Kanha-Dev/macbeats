import AppKit

private enum IntegrationFailure: Error { case assertion(String) }

private struct CatalogPlan {
    let prefix: String
    let delay: Double
    let fails: Bool
    init(prefix: String, delay: Double, fails: Bool = false) { self.prefix = prefix; self.delay = delay; self.fails = fails }
}

/// Every URL, including an unexpected endpoint, is intercepted. There is no
/// fallback to a real network request and no installed app is addressed.
private final class SourceReportProtocol: URLProtocol, @unchecked Sendable {
    private static let stateLock = NSLock()
    nonisolated(unsafe) private static var plans: [CatalogPlan] = []
    nonisolated(unsafe) private static var fallback = "fixture"
    nonisolated(unsafe) private static var fallbackFails = false
    nonisolated(unsafe) private static var lrclibPrefix = "fixture"
    nonisolated(unsafe) private static var requests = 0
    nonisolated(unsafe) private static var lyricRequests = 0
    nonisolated(unsafe) private static var cancellations = 0
    private let lifecycleLock = NSLock()
    private var stopped = false
    private var delivered = false

    static func configure(_ values: [CatalogPlan], lrclib: String = "library") {
        stateLock.lock(); defer { stateLock.unlock() }
        plans = values; fallback = values.last?.prefix ?? "fixture"; fallbackFails = values.last?.fails ?? false; lrclibPrefix = lrclib
    }
    static func counts() -> (requests: Int, lyrics: Int, cancellations: Int) {
        stateLock.lock(); defer { stateLock.unlock() }
        return (requests, lyricRequests, cancellations)
    }
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Self.self]
        configuration.httpShouldSetCookies = false; configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func text(_ prefix: String) -> [String] {
        (0..<7).map { "\(prefix)first\($0) \(prefix)middle\($0) \(prefix)last\($0)" }
    }
    static func yrc(_ prefix: String) -> String {
        text(prefix).enumerated().map { row, text in
            let start = 5_000 + row * 10_000
            let cues = text.split(separator: " ").enumerated().map { index, word in "(\(start + index * 1_000),700,0)\(word)" }.joined(separator: " ")
            return "[\(start),3000]" + cues
        }.joined(separator: "\n")
    }
    static func enhanced(_ prefix: String) -> String {
        text(prefix).enumerated().map { row, text in
            let start = 5 + row * 10
            func stamp(_ seconds: Int) -> String { String(format: "%02d:%02d.00", seconds / 60, seconds % 60) }
            let cues = text.split(separator: " ").enumerated().map { index, word in "<\(stamp(start + index))>\(word) " }.joined()
            return "[\(stamp(start))]" + cues + "<\(stamp(start + 3))>"
        }.joined(separator: "\n")
    }
    override func startLoading() {
        let url = request.url!
        Self.stateLock.lock()
        Self.requests += 1
        let isLyric = url.path.contains("song/lyric")
        let plan: CatalogPlan
        if isLyric {
            Self.lyricRequests += 1
            plan = Self.plans.isEmpty ? .init(prefix: Self.fallback, delay: 0.01, fails: Self.fallbackFails) : Self.plans.removeFirst()
        } else { plan = .init(prefix: Self.fallback, delay: 0.01) }
        let lrclib = Self.lrclibPrefix
        Self.stateLock.unlock()
        let body: Any
        let status: Int
        if url.path.contains("search/get") {
            status = 200
            body = ["result": ["songs": [["id": 123, "name": "Signal", "artists": [["name": "Paper Moon"]], "duration": 100_000]]]]
        } else if isLyric {
            status = 200; body = ["yrc": ["lyric": Self.yrc(plan.prefix)]]
        } else if url.host == "lrclib.net", url.path.hasSuffix("/get") {
            status = 200
            body = ["id": 456, "trackName": "Signal", "artistName": "Paper Moon", "duration": 100,
                    "hasWordSync": true, "syncedLyrics": Self.enhanced(lrclib)]
        } else if url.host == "lrclib.net", url.path.hasSuffix("/search") {
            status = 200; body = [] as [String]
        } else { status = 404; body = [:] as [String: String] }
        let data = try! JSONSerialization.data(withJSONObject: body)
        DispatchQueue.global().asyncAfter(deadline: .now() + plan.delay) { [self] in
            lifecycleLock.lock()
            guard !stopped else { lifecycleLock.unlock(); return }
            delivered = true
            lifecycleLock.unlock()
            if plan.fails { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {
        lifecycleLock.lock(); let cancelled = !delivered && !stopped; stopped = true; lifecycleLock.unlock()
        if cancelled { Self.stateLock.lock(); Self.cancellations += 1; Self.stateLock.unlock() }
    }
}

@MainActor private final class CoordinatorFixture {
    let support: URL
    let settings: AppSettings
    let provider: LyricsProvider
    let coordinator: PlaybackCoordinator
    let session: URLSession
    let suite: String
    let defaults: UserDefaults
    var latest: LumnDashboardModel?
    var reports: [LyricSourceReport] = []
    var unselectedFrameCount = 0
    var sequence = 0
    var connected = true
    var advertisement = false
    var document = "source-report-doc"
    var nativeSession = UUID().uuidString
    private var lastHeartbeat = -Double.infinity
    private var started = false

    init(root: URL, policy: LyricSourcePolicy, existingProvider: LyricsProvider? = nil, session: URLSession? = nil) throws {
        support = root
        precondition(support.path != ChromePlaybackReader.fileURL.deletingLastPathComponent().path)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        suite = "MacBeatsSourceReportFixture.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        settings = AppSettings(defaults: defaults)
        settings.lyricSourcePolicy = policy
        settings.keepLyricsVisible = true; settings.alwaysVisible = false; settings.lockLyricsEnabled = false
        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.style = .simple; settings.lockStyle = .simple
        self.session = session ?? SourceReportProtocol.session()
        provider = existingProvider ?? LyricsProvider(cacheDirectory: support.appendingPathComponent("Lyrics"), session: self.session)
        guard let screen = NSScreen.screens.first else { throw IntegrationFailure.assertion("An AppKit screen is required") }
        let descriptor = DisplayDescriptor(id: "uuid:source-report-fixture", legacyID: "1", name: "Source report fixture",
            frame: NSRect(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true)
        let overlays = OverlayController(topologyProvider: { .init(displays: [descriptor]) }, screenProvider: { _ in screen },
            observeDisplays: false, presentsWindows: false, usesLockIntegration: false)
        coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support, lyricsProvider: provider)
        coordinator.presentationChanged = { [weak self] model in
            guard let self else { return }
            latest = model
            if reports.last != model.lyricSources { reports.append(model.lyricSources) }
            if model.lyricSources.selectedProvider == nil, coordinator.livePresentation.frame != nil { unselectedFrameCount += 1 }
        }
    }
    func start() throws { try heartbeat(); started = true; coordinator.start() }
    func close() {
        if started { coordinator.stop(); started = false }
        session.invalidateAndCancel()
        defaults.removePersistentDomain(forName: suite)
    }
    func heartbeat() throws {
        sequence += 1
        let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
        let value: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 71,
            "mediaId": "AbCdEfGhI03", "title": "Signal", "artist": "Paper Moon", "pageURL": "https://music.youtube.com/watch?v=AbCdEfGhI03",
            "duration": 100, "position": 5.2, "playbackRate": 1, "paused": true, "buffering": false, "isAdvertisement": advertisement,
            "observedAt": now, "receivedAt": now, "sampledAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
            "sequence": sequence, "event": "fixture", "connected": connected, "documentID": document, "nativeSessionID": nativeSession]
        try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        lastHeartbeat = uptime
    }
    func native(_ prefix: String, revision: String, status: String = "untimed") throws {
        if sequence == 0 { try heartbeat() }
        let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
        var value: [String: Any] = ["protocolVersion": 1, "mediaId": "AbCdEfGhI03", "tabId": 71, "documentID": document,
            "sourceSequence": sequence, "capturedAt": now, "publishedAt": now, "receivedAt": now, "receivedUptime": uptime,
            "nativeSessionID": nativeSession, "revision": revision, "status": status, "source": "YouTube Music", "lines": [],
            "attribution": "Fixture \(prefix)"]
        if status == "untimed" { value["plainLines"] = SourceReportProtocol.text(prefix) }
        if status == "timed" {
            value["lines"] = SourceReportProtocol.text(prefix).enumerated().map { row, text in
                ["text": text, "startMilliseconds": 5_000 + row * 10_000, "endMilliseconds": 8_000 + row * 10_000] as [String: Any]
            }
        }
        try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("native-youtube-lyrics.json"), options: .atomic)
    }
    func pump(_ seconds: Double) throws {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if ProcessInfo.processInfo.systemUptime - lastHeartbeat > 0.25 { try heartbeat() }
            RunLoop.main.run(until: min(end, Date().addingTimeInterval(0.01)))
        } while Date() < end
    }
    func wait(_ name: String, timeout: Double = 6, _ condition: () -> Bool) throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition(), Date() < end { try pump(0.025) }
        guard condition() else {
            throw IntegrationFailure.assertion("Timeout: \(name); status=\(coordinator.status), report=\(String(describing: latest?.lyricSources)), HTTP=\(SourceReportProtocol.counts())")
        }
    }
}

@main @MainActor enum SourceReportIntegrationTests {
    private static var checks = 0
    static func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw IntegrationFailure.assertion(message) }
        checks += 1; print("PASS \(message)")
    }
    static func asyncValue<T>(_ operation: @escaping () async throws -> T) throws -> T {
        var result: Result<T, Error>?
        let task = Task { do { result = .success(try await operation()) } catch { result = .failure(error) } }
        let end = Date().addingTimeInterval(6)
        while result == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard let result else { task.cancel(); throw IntegrationFailure.assertion("Async fixture operation timed out") }
        return try result.get()
    }
    static func row(_ report: LyricSourceReport, _ provider: LyricCatalogSource) -> LyricProviderObservation {
        report.rows.first { $0.provider == provider }!
    }
    static func main() throws {
        setbuf(stdout, nil)
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!).appendingPathComponent("SourceReports")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 100, mediaID: "AbCdEfGhI03")

        SourceReportProtocol.configure([.init(prefix: "automatic", delay: 0.65)])
        let automatic = try CoordinatorFixture(root: root.appendingPathComponent("AutomaticTier"), policy: .bestAutomatic)
        let automaticBefore = SourceReportProtocol.counts()
        try automatic.native("automatic", revision: "automatic-native"); try automatic.start()
        try automatic.wait("automatic exact phase in flight") { SourceReportProtocol.counts().lyrics > automaticBefore.lyrics }
        try check(automatic.latest?.lyricSources.phase == .checking && automatic.latest?.lyricSources.selectedProvider == nil
                  && automatic.coordinator.livePresentation.frame == nil,
                  "Automatic keeps native fallback unselected while its exact-word phase is pending")
        try automatic.wait("automatic exact match") { automatic.latest?.lyricSources.phase == .complete && automatic.latest?.lyricSources.selectedProvider == .netEase }
        try check(automatic.latest?.lyricSources.selectedTiming == .sourceWords && automatic.latest?.lyricLine?.contains("automatic") == true,
                  "The production coordinator adopts the first eligible ranked exact timeline")
        try check(row(automatic.latest!.lyricSources, .communityTTML).check == .notChecked && row(automatic.latest!.lyricSources, .lrclib).check == .notChecked
                  && automatic.unselectedFrameCount == 0,
                  "Automatic's published report and rendered frame agree, and skipped sources stay unqueried")
        automatic.close()

        SourceReportProtocol.configure([.init(prefix: "initial", delay: 0.65)])
        let initial = try CoordinatorFixture(root: root.appendingPathComponent("Immediate"), policy: .nativeAndNetEase)
        defer { initial.close() }
        try initial.native("initial", revision: "initial-native"); try initial.start()
        try initial.wait("immediate native text", timeout: 0.5) { initial.latest?.lyricSources.selectedTiming == .untimed }
        try check(initial.latest?.lyricSources.phase == .checking && initial.latest?.lyricSources.selectedProvider == .nativeYouTube,
                  "The real coordinator presents native text while catalog checks are pending")
        try initial.wait("word promotion") { initial.latest?.lyricSources.phase == .complete && initial.latest?.lyricSources.selectedProvider == .netEase }
        try check(initial.latest?.lyricSources.selectedTiming == .sourceWords && row(initial.latest!.lyricSources, .netEase).sourceWordCount == 21,
                  "Asynchronous catalog promotion publishes actual source-word counts")
        let beforeRead = SourceReportProtocol.counts().requests
        let selected = try asyncValue { try await initial.provider.preferredTimedLyrics(for: request,
            nativeLyrics: NativeLyricsTimingAssist.plainEvidence(TimedLyrics(lines: SourceReportProtocol.text("initial").map { LyricLine(words: [], start: 0, end: 0, originalText: $0) }, source: "YouTube Music", isWordSynced: false, isUntimed: true)), policy: .nativeAndNetEase) }
        for _ in 0..<16 {
            _ = try asyncValue { await initial.provider.sourceReport(for: request, nativeLyrics: nil, nativeObserved: false,
                policy: .nativeAndNetEase, selected: selected) }
        }
        try check(SourceReportProtocol.counts().requests == beforeRead, "Repeated report reads and cached candidates add zero HTTP requests")

        let beforeRetry = SourceReportProtocol.counts()
        SourceReportProtocol.configure([.init(prefix: "retryOld", delay: 1.5), .init(prefix: "retryNew", delay: 0.01)])
        initial.coordinator.retryLyrics()
        try initial.wait("old retry is in flight") { SourceReportProtocol.counts().lyrics > beforeRetry.lyrics }
        try check(initial.latest?.lyricSources.selectedProvider == .netEase && initial.latest?.lyricSources.selectedTiming == .sourceWords
                  && initial.latest?.lyricLine?.contains("initial") == true,
                  "An in-flight retry retains the previously selected source-word timeline and rendered lyric")
        initial.coordinator.retryLyrics()
        try initial.wait("new retry wins") { initial.latest?.lyricSources.phase == .complete && initial.latest?.lyricLine?.contains("retryNew") == true }
        try initial.pump(1.65)
        try check(initial.latest?.lyricLine?.contains("retryNew") == true && SourceReportProtocol.counts().cancellations > beforeRetry.cancellations,
                  "A canceled same-track retry cannot replace the latest generation")
        initial.close()

        SourceReportProtocol.configure([.init(prefix: "nativeOld", delay: 1.5), .init(prefix: "nativeNew", delay: 0.01)])
        let revision = try CoordinatorFixture(root: root.appendingPathComponent("NativeRevision"), policy: .nativeAndNetEase)
        defer { revision.close() }
        let revisionStart = SourceReportProtocol.counts()
        try revision.native("nativeOld", revision: "native-old"); try revision.start()
        try revision.wait("old native lookup in flight") { SourceReportProtocol.counts().lyrics > revisionStart.lyrics }
        try revision.native("nativeNew", revision: "native-new")
        try revision.wait("new native revision wins") { revision.latest?.lyricSources.phase == .complete && revision.latest?.lyricLine?.contains("nativeNew") == true }
        try revision.pump(1.65)
        try check(revision.latest?.lyricLine?.contains("nativeNew") == true && revision.latest?.lyricSources.selectedTiming == .sourceWords,
                  "A native revision invalidates an older same-track catalog generation")
        let reportBoundary = revision.reports.count
        try revision.native("nativeLatest", revision: "native-latest-lines", status: "timed")
        try revision.wait("timed native revision retires prior word result") {
            revision.latest?.lyricSources.phase == .complete && revision.latest?.lyricSources.selectedProvider == .nativeYouTube
                && revision.latest?.lyricLine?.contains("nativeLatest") == true
        }
        try check(revision.reports.dropFirst(reportBoundary).filter { $0.phase == .checking }.allSatisfy {
            $0.selectedProvider != .netEase
        } && revision.latest?.lyricSources.selectedTiming == .estimated,
                  "A non-retry native revision clears prior word-source selection and adopts the current native windows")
        try check(initial.unselectedFrameCount == 0 && revision.unselectedFrameCount == 0,
                  "Published selection and actual preview frames stay consistent during retry and revision generations")
        revision.close()

        SourceReportProtocol.configure([.init(prefix: "policyOld", delay: 1.5)], lrclib: "policyNew")
        let policy = try CoordinatorFixture(root: root.appendingPathComponent("Policy"), policy: .nativeAndNetEase)
        defer { policy.close() }
        let policyStart = SourceReportProtocol.counts()
        try policy.native("policyOld", revision: "policy-native"); try policy.start()
        try policy.wait("old policy lookup in flight") { SourceReportProtocol.counts().lyrics > policyStart.lyrics }
        policy.settings.lyricSourcePolicy = .lrclibWords
        try policy.wait("new source policy wins") { policy.latest?.lyricSources.phase == .complete && policy.latest?.lyricSources.selectedProvider == .lrclib }
        try policy.pump(1.65)
        try check(policy.latest?.lyricSources.policy == .lrclibWords && policy.latest?.lyricLine?.contains("policyNew") == true,
                  "A late lookup from the previous preference cannot replace the new source")
        try check(row(policy.latest!.lyricSources, .netEase).check == .notChecked, "A new policy does not inherit the previous policy’s checked rows")
        policy.close()

        SourceReportProtocol.configure([.init(prefix: "cached", delay: 0.01)])
        let cacheSupport = root.appendingPathComponent("Cache")
        let cacheSession = SourceReportProtocol.session()
        defer { cacheSession.invalidateAndCancel() }
        let cacheProvider = LyricsProvider(cacheDirectory: cacheSupport.appendingPathComponent("Lyrics"), session: cacheSession)
        let firstCached = try asyncValue { try await cacheProvider.lyrics(for: request, policy: .netEaseWords) }
        try check(firstCached?.isWordSynced == true, "A genuine catalog timeline is persisted in isolated cache storage")
        let cachedHTTP = SourceReportProtocol.counts().requests
        let restartedSession = SourceReportProtocol.session()
        let restartedProvider = LyricsProvider(cacheDirectory: cacheSupport.appendingPathComponent("Lyrics"), session: restartedSession)
        let cached = try CoordinatorFixture(root: cacheSupport, policy: .netEaseWords, existingProvider: restartedProvider, session: restartedSession)
        defer { cached.close() }
        try cached.start()
        try cached.wait("cached source quality") { cached.latest?.lyricSources.phase == .complete && cached.latest?.lyricSources.selectedProvider == .netEase }
        try check(cached.latest?.lyricSources.selectedTiming == .sourceWords && SourceReportProtocol.counts().requests == cachedHTTP,
                  "A restarted coordinator reports cached selected word quality without HTTP")
        try check(row(cached.latest!.lyricSources, .lrclib).check == .notChecked && row(cached.latest!.lyricSources, .communityTTML).check == .notChecked,
                  "A cached selected timeline does not fabricate observations for other catalogs")
        _ = try asyncValue { try await restartedProvider.importLyrics(data: Data("[00:05.00]Imported fixture words\n[00:08.00]Final imported phrase".utf8), format: "lrc", for: request) }
        cached.coordinator.retryLyrics()
        try cached.wait("import priority") { cached.latest?.lyricSources.phase == .complete && cached.latest?.lyricSources.selectedProvider == .imported }
        try check(cached.latest?.lyricSources.selectedTiming == .estimated && SourceReportProtocol.counts().requests == cachedHTTP,
                  "A recording import wins over strict catalog selection without starting catalog requests")
        SourceReportProtocol.configure([.init(prefix: "afterRemoval", delay: 0.75)])
        cached.coordinator.removeImportedLyrics()
        try cached.wait("import removal retires its timeline") {
            cached.latest?.lyricSources.phase == .checking && cached.latest?.lyricSources.selectedProvider == nil
        }
        try check(cached.latest?.lyricLine == nil && cached.coordinator.livePresentation.frame == nil && cached.latest?.hasImportedLyrics == false,
                  "Removing an import clears its selected and rendered timeline during the replacement lookup")
        try cached.wait("catalog replaces removed import") {
            cached.latest?.lyricSources.phase == .complete && cached.latest?.lyricSources.selectedProvider == .netEase
                && cached.latest?.lyricLine?.contains("afterRemoval") == true
        }
        try check(cached.latest?.lyricSources.selectedTiming == .sourceWords && SourceReportProtocol.counts().requests > cachedHTTP,
                  "Import removal performs a fresh catalog check and cannot retain the removed override")
        cached.close()

        SourceReportProtocol.configure([.init(prefix: "offline", delay: 0.05, fails: true)])
        let failure = try CoordinatorFixture(root: root.appendingPathComponent("TransportFailure"), policy: .nativeAndNetEase)
        defer { failure.close() }
        let failureHTTP = SourceReportProtocol.counts().requests
        try failure.native("offline", revision: "offline-native"); try failure.start()
        try failure.wait("native survives transport failure") {
            failure.latest?.lyricSources.phase == .complete && row(failure.latest!.lyricSources, .netEase).check == .incomplete
        }
        try check(failure.latest?.lyricSources.selectedProvider == .nativeYouTube && failure.latest?.lyricSources.selectedTiming == .untimed
                  && SourceReportProtocol.counts().requests > failureHTTP,
                  "Real URL transport errors leave native lyrics selected and mark the attempted catalog incomplete")
        try check(row(failure.latest!.lyricSources, .lrclib).check == .notChecked && row(failure.latest!.lyricSources, .communityTTML).check == .notChecked,
                  "A failed catalog request cannot mark unrelated unqueried providers unavailable")
        let failureReportHTTP = SourceReportProtocol.counts().requests
        _ = try asyncValue { await failure.provider.sourceReport(for: request, nativeLyrics: nil, nativeObserved: false,
            policy: .nativeAndNetEase, selected: nil) }
        try check(SourceReportProtocol.counts().requests == failureReportHTTP, "Reading failed lookup evidence does not retry HTTP implicitly")
        failure.close()

        SourceReportProtocol.configure([])
        let reconnect = try CoordinatorFixture(root: root.appendingPathComponent("Reconnect"), policy: .nativeYouTube)
        defer { reconnect.close() }
        let reconnectHTTP = SourceReportProtocol.counts().requests
        try reconnect.native("resume", revision: "resume-native"); try reconnect.start()
        try reconnect.wait("native before disconnect") { reconnect.latest?.lyricSources.phase == .complete && reconnect.latest?.lyricSources.selectedProvider == .nativeYouTube }
        reconnect.connected = false; try reconnect.heartbeat()
        try reconnect.wait("disconnect empties report") { reconnect.latest?.lyricSources == .empty }
        try check(reconnect.latest?.isConnected == false, "Disconnect hides all previous recording evidence")
        reconnect.connected = true; try reconnect.heartbeat()
        try reconnect.wait("native after reconnect") { reconnect.latest?.lyricSources.phase == .complete && reconnect.latest?.lyricSources.selectedTiming == .untimed }
        try check(reconnect.latest?.lyricSources.selectedProvider == .nativeYouTube, "Resume rebuilds source evidence for the same recording")
        reconnect.advertisement = true; try reconnect.heartbeat()
        try reconnect.wait("advertisement empties report") { reconnect.latest?.lyricSources == .empty }
        reconnect.advertisement = false; try reconnect.heartbeat()
        try reconnect.wait("native after advertisement") { reconnect.latest?.lyricSources.phase == .complete && reconnect.latest?.lyricSources.selectedTiming == .untimed }
        try check(reconnect.latest?.lyricSources.selectedProvider == .nativeYouTube, "Returning from an ad starts a fresh source generation")
        reconnect.document = "new-document"; reconnect.nativeSession = UUID().uuidString
        try reconnect.native("newContext", revision: "context-native"); try reconnect.heartbeat()
        try reconnect.wait("new browser document context") { reconnect.latest?.lyricSources.phase == .complete && reconnect.latest?.lyricSources.selectedSource?.contains("newContext") == true }
        try check(reconnect.latest?.lyricSources.selectedSource?.contains("newContext") == true && SourceReportProtocol.counts().requests == reconnectHTTP,
                  "Browser session/document changes adopt only their matching native record without HTTP")
        print("Source report integration passed: \(checks) checks through the actual coordinator, timer, reader and provider; all HTTP intercepted, no windows shown, no audio or lock integration opened, isolated preferences/storage only.")
    }
}
