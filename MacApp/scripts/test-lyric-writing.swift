import AppKit
import CryptoKit

private enum WritingFailure: Error { case assertion(String) }

/// No real endpoint is reachable, including during a retaining retry.
private final class WritingProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    enum ResponseMode: Equatable { case missing, supplied, noReading, delayedSupplied }
    nonisolated(unsafe) private static var responseMode = ResponseMode.missing
    nonisolated(unsafe) private static var requestCount = 0
    nonisolated(unsafe) private static var readingRequestCount = 0
    nonisolated(unsafe) private static var cancellationCount = 0
    static let hindiLines = ["दुनिया मेरे साथ", "चलो फिर गाएं", "रात हमें बुलाए", "दिल की आवाज", "सुबह फिर आए", "सपने सच होंगे", "चलते रहना साथी"]
    static let latinLines = ["duniya mere saath", "chalo phir gaayen", "raat hame bulaaye", "dil ki aavaaz", "subah phir aaye", "sapne sach honge", "chalte rahna saathi"]
    static func configure(_ mode: ResponseMode) { lock.lock(); responseMode = mode; lock.unlock() }
    static var readingRequests: Int { lock.lock(); defer { lock.unlock() }; return readingRequestCount }
    static var cancellations: Int { lock.lock(); defer { lock.unlock() }; return cancellationCount }
    static var primaryYRC: String {
        hindiLines.enumerated().map { row, line in
            let start = 5_000 + row * 10_000
            return "[\(start),3000]" + line.split(separator: " ").enumerated().map { index, word in
                "(\(start + index * 900),700,0)\(word) "
            }.joined()
        }.joined(separator: "\n")
    }
    static func lrc(_ lines: [String]) -> String {
        lines.enumerated().map { row, line in
            String(format: "[%02d:%02d.00]", (5 + row * 10) / 60, (5 + row * 10) % 60) + line
        }.joined(separator: "\n") + "\n[01:08.00]"
    }
    private let lifecycleLock = NSLock()
    private var stopped = false
    static var requests: Int { lock.lock(); defer { lock.unlock() }; return requestCount }
    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Self.self]; configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.requestCount += 1; let mode = Self.responseMode
        if mode == .delayedSupplied { Self.readingRequestCount += 1 }
        Self.lock.unlock()
        let delay = mode == .missing ? 0.65 : mode == .delayedSupplied ? 0.8 : 0.01
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            lifecycleLock.lock(); let active = !stopped; lifecycleLock.unlock()
            guard active else { return }
            let url = request.url!, path = url.path
            var status = 404
            var body: Any = [:]
            if mode != .missing, path.contains("search/get") {
                status = 200
                body = ["result": ["songs": [["id": 812345, "name": "Original reading", "artists": [["name": "Mac Beats fixture"]], "duration": 100000]]]]
            } else if mode != .missing, path.contains("song/lyric") {
                status = 200
                var response: [String: Any] = ["yrc": ["lyric": Self.primaryYRC], "lrc": ["lyric": Self.lrc(Self.hindiLines)]]
                if mode != .noReading { response["romalrc"] = ["lyric": Self.lrc(Self.latinLines)] }
                body = response
            }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status,
                httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body)); client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {
        lifecycleLock.lock(); stopped = true; lifecycleLock.unlock()
        Self.lock.lock(); Self.cancellationCount += 1; Self.lock.unlock()
    }
}

@MainActor private final class WritingFixture {
    let support: URL
    let settings: AppSettings
    let provider: LyricsProvider
    let coordinator: PlaybackCoordinator
    let session: URLSession
    let suite = "MacBeatsLyricWritingFixture." + UUID().uuidString
    let defaults: UserDefaults
    var latest: LumnDashboardModel?
    var id = "Writing0001"
    var title = "Original reading"
    var sequence = 0
    var nativeRevision = "writing-native"
    var nativeLines = WritingProtocol.hindiLines
    var nativeTimed = false
    let nativeSession = UUID().uuidString
    private var lastHeartbeat = -Double.infinity

    init(root: URL, policy: LyricSourcePolicy = .nativeAndNetEase) throws {
        support = root
        precondition(root.path != ChromePlaybackReader.fileURL.deletingLastPathComponent().path)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)!
        settings = AppSettings(defaults: defaults)
        settings.lyricSourcePolicy = policy; settings.keepLyricsVisible = true; settings.lockLyricsEnabled = false
        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.style = .simple; settings.lockStyle = .simple; settings.browserLyricsMode = "macBeats"
        session = WritingProtocol.session()
        provider = LyricsProvider(cacheDirectory: root.appendingPathComponent("Lyrics"), session: session)
        guard let screen = NSScreen.screens.first else { throw WritingFailure.assertion("An AppKit screen is required") }
        let descriptor = DisplayDescriptor(id: "uuid:writing-fixture", legacyID: "1", name: "Writing fixture",
            frame: NSRect(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true)
        let overlays = OverlayController(topologyProvider: { .init(displays: [descriptor]) }, screenProvider: { _ in screen },
            observeDisplays: false, presentsWindows: false, usesLockIntegration: false)
        coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: root, lyricsProvider: provider)
        coordinator.presentationChanged = { [weak self] in self?.latest = $0 }
    }
    var request: LyricsTrackRequest { .init(title: title, artist: "Mac Beats fixture", duration: 100, mediaID: id) }
    func overrideURL() -> URL {
        let key = SHA256.hash(data: Data(("youtube:" + id).utf8)).map { String(format: "%02x", $0) }.joined()
        return support.appendingPathComponent("Overrides/" + key + ".json")
    }
    func importWords(_ lines: [[String]]) throws -> TimedLyrics {
        let yrc = lines.enumerated().map { row, words in
            let start = 5_000 + row * 10_000
            return "[\(start),3000]" + words.enumerated().map { index, word in
                "(\(start + index * 900),700,0)\(word) "
            }.joined()
        }.joined(separator: "\n")
        let request = self.request, provider = self.provider
        return try Self.value { try await provider.importLyrics(data: Data(yrc.utf8), format: "yrc", for: request) }
    }
    func start() throws {
        try heartbeat(); try native()
        _ = try ChromePlaybackReader.readLatest(at: support.appendingPathComponent("playback.json"))
        coordinator.start()
    }
    func close() { coordinator.stop(); session.invalidateAndCancel(); defaults.removePersistentDomain(forName: suite) }
    func heartbeat() throws {
        sequence += 1
        let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
        let value: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 73,
            "mediaId": id, "title": title, "artist": "Mac Beats fixture", "pageURL": "https://music.youtube.com/watch?v=" + id,
            "duration": 100, "position": 5.2, "playbackRate": 1, "paused": true, "buffering": false, "isAdvertisement": false,
            "observedAt": now, "receivedAt": now, "sampledAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
            "sequence": sequence, "event": "fixture", "connected": true, "documentID": "writing-doc", "nativeSessionID": nativeSession]
        try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        lastHeartbeat = uptime
    }
    func native() throws {
        let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
        var value: [String: Any] = ["protocolVersion": 1, "mediaId": id, "tabId": 73, "documentID": "writing-doc",
            "sourceSequence": sequence, "capturedAt": now, "publishedAt": now, "receivedAt": now, "receivedUptime": uptime,
            "nativeSessionID": nativeSession, "revision": nativeRevision, "status": nativeTimed ? "timed" : "untimed",
            "source": "YouTube Music", "attribution": "Synthetic fixture", "lines": []]
        if nativeTimed {
            value["lines"] = nativeLines.enumerated().map { row, text in
                ["text": text, "startMilliseconds": 5_000 + row * 10_000, "endMilliseconds": 8_000 + row * 10_000] as [String: Any]
            }
        } else { value["plainLines"] = nativeLines }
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
        while !condition(), Date() < end { try pump(0.02) }
        guard condition() else { throw WritingFailure.assertion("Timeout: \(name), status=\(coordinator.status), display=\(latest?.lyricDisplayStatus ?? "none")") }
    }
    func browser() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: Data(contentsOf: support.appendingPathComponent("browser-lyrics.json"))) as! [String: Any]
    }
    static func value<T>(_ operation: @escaping () async throws -> T) throws -> T {
        var result: Result<T, Error>?
        let task = Task { do { result = .success(try await operation()) } catch { result = .failure(error) } }
        let end = Date().addingTimeInterval(5)
        while result == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard let result else { task.cancel(); throw WritingFailure.assertion("Async fixture timed out") }
        return try result.get()
    }
}

@main @MainActor enum LyricWritingTests {
    static var checks = 0
    static func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw WritingFailure.assertion(message) }
        checks += 1; print("PASS " + message)
    }
    static func main() throws {
        setbuf(stdout, nil); _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!).appendingPathComponent("Writing")
        let fixture = try WritingFixture(root: root.appendingPathComponent("Imported")); defer { fixture.close() }
        try check(fixture.settings.lyricTextMode == .original, "Existing installations keep Original as the default")
        let original = try fixture.importWords(fixture.nativeLines.map { $0.split(separator: " ").map(String.init) })
        let originalFile = try Data(contentsOf: fixture.overrideURL())
        let expected = LyricRomanizer.convert(original, mode: .romanized)
        try check(original.isWordSynced && expected.changed, "Fixture provides real original word cues and convertible text")
        try fixture.start()
        try fixture.wait("original imported timeline") { fixture.latest?.lyricSources.phase == .complete && fixture.latest?.lyricSources.selectedProvider == .imported }
        try check(fixture.coordinator.livePresentation.frame?.words.map(\.text) == original.words.map(\.text), "Original mode leaves the live studio/overlay word stream unchanged")
        let lookups = fixture.coordinator.sourceLookupCount, requests = WritingProtocol.requests
        fixture.settings.lyricTextMode = .romanized
        try fixture.wait("romanized display") { fixture.latest?.lyricReadingOrigin == "local"
            && fixture.coordinator.livePresentation.frame?.words.map(\.text) == expected.lyrics.words.map(\.text) }
        try check(fixture.coordinator.livePresentation.frame?.words.map(\.text) == expected.lyrics.words.map(\.text)
                  && fixture.coordinator.livePresentation.frame?.timing == expected.lyrics.words,
                  "Studio and overlays share converted spelling with preserved cue windows")
        try check(fixture.latest?.lyricSources.selectedTiming == .sourceWords && fixture.latest?.lyricSources.selectedProvider == .imported,
                  "The source report retains the original import and original exact-word evidence")
        try check(fixture.latest?.lyricDisplayTiming == expected.lyrics.syncDisplayLabel,
                  "Displayed timing is reported separately from original source timing")
        let publication = try fixture.browser(), lines = publication["lines"] as! [[String: Any]]
        try check(lines.map { $0["text"] as! String } == expected.lyrics.lines.map(\.text), "Chrome receives the same converted line text")
        try check(publication["sourceWordCount"] as? Int == expected.lyrics.sourceWordCount
                  && publication["estimatedWordCount"] as? Int == expected.lyrics.estimatedWordCount,
                  "Chrome counts original and derived word timing accurately")
        try check(fixture.coordinator.sourceLookupCount == lookups && WritingProtocol.requests == requests,
                  "Imported lyrics retain precedence and perform zero remote reading queries")
        let storedOriginal = try Data(contentsOf: fixture.overrideURL())
        try check(storedOriginal == originalFile, "Converted spelling never overwrites the imported source file")
        let conversions = fixture.coordinator.displayConversionCount
        try fixture.pump(0.5)
        fixture.settings.lyricTextMode = .original
        try fixture.wait("Original restored") { fixture.coordinator.livePresentation.frame?.words.map(\.text) == original.words.map(\.text) }
        fixture.settings.lyricTextMode = .romanized
        try fixture.wait("cached reading restored") { fixture.latest?.lyricReadingOrigin == "local"
            && fixture.coordinator.livePresentation.frame?.words.map(\.text) == expected.lyrics.words.map(\.text) }
        try check(fixture.coordinator.displayConversionCount == conversions, "Presentation ticks and repeated mode choices reuse one bounded conversion")

        let request = fixture.request, provider = fixture.provider
        try WritingFixture.value { try await provider.removeOverride(for: request) }
        fixture.coordinator.retryLyrics()
        try fixture.wait("retaining retry pending") { WritingProtocol.requests > requests && fixture.latest?.lyricSources.phase == .checking }
        fixture.settings.lyricTextMode = .original
        try fixture.wait("Original during retry") { fixture.coordinator.livePresentation.frame?.words.map(\.text) == original.words.map(\.text) }
        fixture.settings.lyricTextMode = .romanized
        try fixture.wait("mode change while retry pending") { fixture.latest?.lyricReadingOrigin == "local"
            && fixture.coordinator.livePresentation.frame?.words.map(\.text) == expected.lyrics.words.map(\.text) }
        try check(fixture.coordinator.livePresentation.frame?.words.map(\.text) == expected.lyrics.words.map(\.text),
                  "A retaining retry cannot strand a mode change in Preparing")
        try fixture.wait("retaining retry complete", timeout: 12) { fixture.latest?.lyricSources.phase == .complete }
        try check(fixture.latest?.lyricSources.selectedProvider == .imported && fixture.coordinator.displayConversionCount == conversions,
                  "A weaker retry retains the original exact timeline and reuses its display conversion")

        fixture.id = "Writing0002"; fixture.title = "New recording"
        fixture.nativeLines = Array(repeating: "New recording only", count: 7); fixture.nativeRevision = "new-recording"
        let replacement = try fixture.importWords(fixture.nativeLines.map { $0.split(separator: " ").map(String.init) })
        try fixture.heartbeat(); try fixture.native()
        fixture.settings.lyricTextMode = .original
        try fixture.wait("new recording") { fixture.latest?.title == "New recording" && fixture.coordinator.livePresentation.frame?.words.map(\.text) == replacement.words.map(\.text) }
        fixture.settings.lyricTextMode = .romanized
        fixture.coordinator.stop()
        try fixture.pump(0.25)
        try check(fixture.coordinator.livePresentation.frame == nil, "Stop cancels display work and cannot revive a prior recording")

        WritingProtocol.configure(.supplied)
        let supplied = try WritingFixture(root: root.appendingPathComponent("Supplied")); defer { supplied.close() }
        try supplied.start()
        try supplied.wait("catalog original", timeout: 12) {
            supplied.latest?.lyricSources.phase == .complete && supplied.latest?.lyricSources.selectedProvider == .netEase
        }
        let suppliedOriginalWords = supplied.coordinator.livePresentation.frame!.words.map(\.text)
        let suppliedOriginalSource = supplied.latest?.lyricSources.selectedSource
        let suppliedConversions = supplied.coordinator.displayConversionCount
        supplied.coordinator.sendControl("toggleLyricTextMode")
        try supplied.wait("source-provided reading", timeout: 20) { supplied.latest?.lyricReadingOrigin == "source" }
        let providedPublication = try supplied.browser(), providedLines = providedPublication["lines"] as! [[String: Any]]
        try check(supplied.settings.lyricTextMode == .romanized && providedLines.map { $0["text"] as! String } == WritingProtocol.latinLines,
                  "The native language-button action publishes declared source romanization")
        try check(supplied.coordinator.displayConversionCount == suppliedConversions && supplied.coordinator.suppliedReadingLookupCount > 0,
                  "Supplied Latin lyrics win before any local conversion")
        try check(providedPublication["readingOrigin"] as? String == "source" && supplied.latest?.lyricReadingOrigin == "source",
                  "Browser and native presentation both identify source-provided readings")
        try check(providedPublication["timing"] as? String == "estimated" && supplied.latest?.lyricSources.selectedTiming == .sourceWords,
                  "Source romanization with line windows remains estimated while original authored word evidence stays exact")
        try check(supplied.latest?.lyricSources.selectedSource == suppliedOriginalSource && supplied.latest?.lyricSources.selectedProvider == .netEase,
                  "Supplied display text cannot replace the canonical recording report")
        let providedRequests = WritingProtocol.requests, providedLookups = supplied.coordinator.suppliedReadingLookupCount
        supplied.settings.lyricTextMode = .original
        try supplied.wait("source reading return to original") {
            supplied.coordinator.livePresentation.frame?.words.map(\.text) == suppliedOriginalWords && supplied.latest?.lyricReadingOrigin == "original"
        }
        supplied.settings.lyricTextMode = .romanized
        try supplied.wait("source reading cache") { supplied.latest?.lyricReadingOrigin == "source" }
        try supplied.pump(0.4)
        try check(WritingProtocol.requests == providedRequests && supplied.coordinator.suppliedReadingLookupCount == providedLookups,
                  "Repeated source-reading toggles and presentation ticks reuse bounded cached work")
        supplied.coordinator.stop()

        WritingProtocol.configure(.noReading)
        let fallback = try WritingFixture(root: root.appendingPathComponent("LocalFallback")); defer { fallback.close() }
        try fallback.start()
        try fallback.wait("fallback original", timeout: 12) {
            fallback.latest?.lyricSources.phase == .complete && fallback.latest?.lyricSources.selectedProvider == .netEase
        }
        fallback.settings.lyricTextMode = .romanized
        try fallback.wait("source search then local fallback", timeout: 25) { fallback.latest?.lyricReadingOrigin == "local" }
        let localPublication = try fallback.browser()
        try check(fallback.coordinator.suppliedReadingLookupCount > 0 && fallback.coordinator.displayConversionCount == 1,
                  "A missing supplied reading searches first then performs one local conversion")
        try check(localPublication["readingOrigin"] as? String == "local"
                  && (localPublication["readingStatus"] as? String)?.localizedCaseInsensitiveContains("local") == true
                  && fallback.latest?.lyricDisplayStatus.localizedCaseInsensitiveContains("local") == true,
                  "Local fallback is explicitly labeled in native settings and browser output")
        let fallbackRequests = WritingProtocol.requests, fallbackLookups = fallback.coordinator.suppliedReadingLookupCount
        fallback.settings.lyricTextMode = .original; try fallback.pump(0.15)
        fallback.settings.lyricTextMode = .romanized
        try fallback.wait("local fallback cache") { fallback.latest?.lyricReadingOrigin == "local" }
        try check(WritingProtocol.requests == fallbackRequests && fallback.coordinator.suppliedReadingLookupCount == fallbackLookups
                  && fallback.coordinator.displayConversionCount == 1,
                  "Missing-reading results and local conversion are reused without duplicate searches")
        WritingProtocol.configure(.supplied)
        fallback.coordinator.retryLyrics()
        try fallback.wait("Retry refreshes missing supplied reading", timeout: 25) { fallback.latest?.lyricReadingOrigin == "source" }
        try check(fallback.coordinator.suppliedReadingLookupCount > fallbackLookups && fallback.coordinator.displayConversionCount == 1,
                  "Explicit Retry refreshes a cached missing reading and adopts newly supplied Latin text")
        fallback.coordinator.stop()

        WritingProtocol.configure(.noReading)
        let pending = try WritingFixture(root: root.appendingPathComponent("Pending")); defer { pending.close() }
        try pending.start()
        try pending.wait("pending fixture original", timeout: 12) {
            pending.latest?.lyricSources.phase == .complete && pending.latest?.lyricSources.selectedProvider == .netEase
        }
        let pendingOriginalWords = pending.coordinator.livePresentation.frame!.words.map(\.text)
        WritingProtocol.configure(.delayedSupplied)
        let pendingRequests = WritingProtocol.readingRequests, pendingCancellations = WritingProtocol.cancellations
        pending.settings.lyricTextMode = .romanized
        try pending.wait("delayed source lookup") { WritingProtocol.readingRequests > pendingRequests }
        pending.settings.lyricTextMode = .original
        try pending.wait("original cancels source lookup") { pending.latest?.lyricReadingOrigin == "original" }
        try pending.pump(1.1)
        try check(pending.coordinator.livePresentation.frame?.words.map(\.text) == pendingOriginalWords
                  && pending.latest?.lyricReadingOrigin == "original" && WritingProtocol.cancellations > pendingCancellations,
                  "Returning to Original cancels pending source work and rejects late Latin text")
        let nextPendingRequest = WritingProtocol.readingRequests
        pending.settings.lyricTextMode = .romanized
        try pending.wait("second delayed source lookup") { WritingProtocol.readingRequests > nextPendingRequest }
        pending.id = "Writing0003"; pending.title = "Fresh recording"
        pending.nativeLines = Array(repeating: "Fresh recording only", count: 7); pending.nativeRevision = "fresh-reading"
        let freshRecording = try pending.importWords(pending.nativeLines.map { $0.split(separator: " ").map(String.init) })
        try pending.heartbeat(); try pending.native()
        try pending.wait("recording changes during reading lookup") {
            pending.latest?.title == "Fresh recording" && pending.coordinator.livePresentation.frame?.words.map(\.text) == freshRecording.words.map(\.text)
        }
        try pending.pump(1.1)
        try check(pending.coordinator.livePresentation.frame?.words.map(\.text) == freshRecording.words.map(\.text),
                  "A recording change prevents an obsolete supplied reading from publishing")
        pending.coordinator.stop()

        WritingProtocol.configure(.noReading)
        let stopped = try WritingFixture(root: root.appendingPathComponent("StoppedLookup")); defer { stopped.close() }
        try stopped.start()
        try stopped.wait("stop fixture original", timeout: 12) {
            stopped.latest?.lyricSources.phase == .complete && stopped.latest?.lyricSources.selectedProvider == .netEase
        }
        WritingProtocol.configure(.delayedSupplied)
        let stopRequests = WritingProtocol.readingRequests
        stopped.settings.lyricTextMode = .romanized
        try stopped.wait("source lookup before stop") { WritingProtocol.readingRequests > stopRequests }
        stopped.coordinator.stop(); try stopped.pump(1.1)
        try check(stopped.coordinator.livePresentation.frame == nil,
                  "Stopping during a supplied-reading search cannot revive native lyrics")

        WritingProtocol.configure(.missing)
        let untimed = try WritingFixture(root: root.appendingPathComponent("Untimed"), policy: .nativeYouTube); defer { untimed.close() }
        untimed.settings.lyricTextMode = .romanized
        try untimed.start()
        try untimed.wait("untimed converted text", timeout: 25) { untimed.latest?.lyricSources.selectedTiming == .untimed && untimed.latest?.lyricReadingOrigin == "local" }
        let untimedPublication = try untimed.browser(), untimedLines = untimedPublication["lines"] as! [[String: Any]]
        try check(untimed.coordinator.livePresentation.frame?.isUntimed == true && untimed.coordinator.livePresentation.frame?.timing.isEmpty == true,
                  "Untimed romanized text remains untimed in the native presentation")
        try check(untimedPublication["timing"] as? String == "untimed" && untimedLines.allSatisfy { ($0["words"] as! [Any]).isEmpty },
                  "Untimed romanized text never fabricates word timestamps in Chrome")
        print("Lyric writing integration: \(checks) checks passed")
    }
}
