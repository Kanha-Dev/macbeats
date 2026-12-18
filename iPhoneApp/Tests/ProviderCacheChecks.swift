import Foundation

/// Exercise the pinned provider's real save/read/lookup paths without network.
private final class CacheFixtureProtocol: URLProtocol, @unchecked Sendable {
    enum Mode { case words, estimates }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var mode = Mode.words
    nonisolated(unsafe) private static var count = 0

    static func configure(_ value: Mode) { lock.lock(); mode = value; count = 0; lock.unlock() }
    static var requestCount: Int { lock.lock(); defer { lock.unlock() }; return count }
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
        Self.lock.lock(); let mode = Self.mode; Self.count += 1; Self.lock.unlock()
        let body: Any
        let status: Int
        if url.host == "music.163.com", url.path.contains("search/get") {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "s" }?.value ?? ""
            let title = query.hasSuffix(" Paper Moon") ? String(query.dropLast(" Paper Moon".count)) : query
            let index = Int(title.split(separator: " ").last ?? "0") ?? 0
            body = ["result": ["songs": [["id": 123 + index, "name": title,
                "artists": [["name": "Paper Moon"]], "duration": 100_000]]]]
            status = 200
        } else if url.host == "music.163.com", url.path.contains("song/lyric") {
            body = mode == .words
                ? ["yrc": ["lyric": "[1000,3000](1000,500,0)Morning (2000,500,0)window (3000,500,0)glow"]]
                : ["lrc": ["lyric": "[00:01.00]Morning window glow\n[00:04.00]"]]
            status = 200
        } else if url.host == "lrclib.net", url.path.hasSuffix("/search") {
            body = [] as [String]; status = 200
        } else {
            body = [:] as [String: String]; status = 404
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main enum ProviderCacheChecks {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MacBeatsPortableCache-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = CacheFixtureProtocol.session()
        defer { transport.invalidateAndCancel() }
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            checks += 1; precondition(condition(), message)
        }
        func provider(_ name: String) -> LyricsProvider {
            LyricsProvider(cacheDirectory: root.appendingPathComponent(name).appendingPathComponent("Lyrics"), session: transport)
        }

        // Distinct metadata keys mirror Apple Music/Spotify requests, with no
        // YouTube ID shortcut or mutation of the provider's private dictionaries.
        CacheFixtureProtocol.configure(.words)
        let songs = (0..<24).map { LyricsTrackRequest(title: "Signal \($0)", artist: "Paper Moon", duration: 100) }
        let live = provider("Songs")
        for song in songs {
            let lyrics = try await live.lyrics(for: song)
            expect(lyrics?.isWordSynced == true, "A real catalog lookup must produce authored cues for every recording")
        }
        let liveCounts = await live.memoryCacheCounts
        expect(liveCounts.timelines == 16, "More than sixteen distinct songs cannot grow the retained timeline cache")
        let beforeDisk = CacheFixtureProtocol.requestCount
        let evicted = try await live.lyrics(for: songs[0])
        expect(evicted?.isWordSynced == true && CacheFixtureProtocol.requestCount == beforeDisk,
               "An evicted timeline is recovered through the verified disk path without HTTP")
        let cold = provider("Songs")
        for song in songs { _ = try await cold.lyrics(for: song) }
        let coldCounts = await cold.memoryCacheCounts
        expect(coldCounts.timelines == 16 && CacheFixtureProtocol.requestCount == beforeDisk,
               "Cold disk adoption has the same sixteen-timeline bound and performs no HTTP")

        var allMisses = true
        for index in 0..<260 {
            let result = try await live.lyrics(for: .init(title: "Missing song \(index)", artist: "Paper Moon", duration: 100),
                                                policy: .nativeYouTube)
            allMisses = allMisses && result == nil
        }
        let missCounts = await live.memoryCacheCounts
        expect(allMisses && missCounts.misses == 128 && CacheFixtureProtocol.requestCount == beforeDisk,
               "Negative results stay bounded at 128 without catalog requests in native-only mode")
        await live.trimMemoryCaches(at: Date().addingTimeInterval(301))
        let expiredMisses = await live.memoryCacheCounts
        expect(expiredMisses.misses == 0 && expiredMisses.timelines == 16,
               "Five-minute miss expiry releases negatives while retaining authored word cues")
        await live.trimMemoryCaches(at: Date().addingTimeInterval(14 * 24 * 3600 + 1))
        let expiredWords = await live.memoryCacheCounts
        expect(expiredWords.timelines == 0, "Fourteen-day authored timelines are released from memory")

        CacheFixtureProtocol.configure(.estimates)
        let estimate = provider("Estimate")
        let estimateRequest = LyricsTrackRequest(title: "Signal 99", artist: "Paper Moon", duration: 100)
        let estimated = try await estimate.lyrics(for: estimateRequest)
        expect(estimated?.isWordSynced == false && estimated?.isUntimed == false,
               "The fixture must exercise an Automatic estimate saved by the actual provider")
        await estimate.trimMemoryCaches(at: Date().addingTimeInterval(121))
        let expiredEstimates = await estimate.memoryCacheCounts
        expect(expiredEstimates.timelines == 0, "Automatic estimates leave memory after two minutes")

        let cache = root.appendingPathComponent("Estimate/Lyrics")
        let files = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        expect(files.count == 1, "A real successful lookup must persist one proof-bearing disk entry")
        var record = try JSONSerialization.jsonObject(with: Data(contentsOf: files[0])) as! [String: Any]
        record["savedAt"] = Date().addingTimeInterval(-121).timeIntervalSinceReferenceDate
        try JSONSerialization.data(withJSONObject: record).write(to: files[0], options: .atomic)
        CacheFixtureProtocol.configure(.words)
        let restart = provider("Estimate")
        let upgraded = try await restart.lyrics(for: estimateRequest)
        expect(upgraded?.isWordSynced == true && CacheFixtureProtocol.requestCount > 0,
               "An expired disk estimate is rejected and a fresh lookup can adopt authored word timing")
        print("Portable provider cache: \(checks) checks passed (network-save and cold disk bounds 16, negatives 128, 120/300-second and 14-day lifetimes; all HTTP intercepted, no iOS APIs compiled)")
    }
}
