import Foundation

enum BrowserLyricsMode: String, Codable, Sendable {
    case `default` = "default"
    case macBeats = "macBeats"
}

struct BrowserLyricsPreference: Decodable, Sendable {
    let id: String
    let mode: BrowserLyricsMode
    let style: String?
    let textMode: String?
    let createdAt: Double
    let mediaId: String?
    let tabId: Int?
}

/// A local, short-lived publication for the existing Chrome native host. The
/// browser renders the same approved timeline against its own media clock.
@MainActor
final class BrowserLyricsPublisher {
    struct WorkCounts: Equatable {
        var timelineBuilds = 0
        var semanticSerializations = 0
        var publicationSerializations = 0
    }

    private struct TimelineIdentity: Equatable {
        let storage: UInt
        let count: Int
        let source: String
        let wordSynced: Bool
        let untimed: Bool

        init(_ lyrics: TimedLyrics) {
            // LyricLine and its fields are immutable value types. Array copies
            // share storage; replacing/editing its contents allocates new COW
            // storage. Retain the previous timeline below so an address cannot
            // be recycled while it is still used as this cache's identity.
            storage = lyrics.lines.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
            count = lyrics.lines.count
            source = lyrics.source
            wordSynced = lyrics.isWordSynced
            untimed = lyrics.isUntimed
        }
    }

    private struct InputSignature: Equatable {
        let timeline: TimelineIdentity?
        let mode: BrowserLyricsMode
        let hasSnapshot: Bool
        let mediaID: String?
        let title: String
        let artist: String
        let status: String
        let timingOffset: Double
        let style: String
        let palette: [String]
        let designIteration: Int
        let styleRefinement: Int
        let sceneRefinement: Int
        let wordArtRefinement: Int
        let textMode: String
        let readingOrigin: String
        let readingStatus: String
    }

    let directory: URL
    let fileURL: URL
    let preferenceURL: URL
    private(set) var workCounts = WorkCounts()
    private let now: () -> TimeInterval
    private let uptime: () -> TimeInterval
    private var cachedInput: InputSignature?
    private var cachedTimelineIdentity: TimelineIdentity?
    private var retainedTimeline: TimedLyrics?
    private var cachedLines: [[String: Any]] = []
    private var cachedContent: [String: Any]?
    private var cachedSemanticData: Data?
    private var lastContent: Data?
    private var lastWrite = -Double.infinity
    private var revision = UUID().uuidString

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/VerciClone", isDirectory: true),
         now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 },
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.directory = directory
        self.now = now
        self.uptime = uptime
        fileURL = directory.appendingPathComponent("browser-lyrics.json")
        preferenceURL = directory.appendingPathComponent("browser-lyrics-preference.json")
    }

    /// Safe to call each presentation tick: writes only on semantic changes or
    /// a two-second keepalive. No lyric lookup or playback changes happen here.
    func publish(mode: BrowserLyricsMode, snapshot: ChromePlaybackSnapshot?, lyrics: TimedLyrics?,
                        status: String, timingOffset: Double = 0, style: String = "Simple", palette: [String] = [], designIteration: Int = 5,
                        styleRefinement: Int = 10, sceneRefinement: Int = 10, wordArtRefinement: Int = 10,
                        textMode: String = "original", readingOrigin: String = "original", readingStatus: String = "") {
        let timelineIdentity = withExtendedLifetime(retainedTimeline) { lyrics.map(TimelineIdentity.init) }
        let signature = InputSignature(timeline: timelineIdentity, mode: mode, hasSnapshot: snapshot != nil,
            mediaID: snapshot?.mediaId, title: snapshot?.title ?? "", artist: snapshot?.artist ?? "", status: status,
            timingOffset: timingOffset.isFinite ? min(600, max(-600, timingOffset)) : 0, style: style, palette: Array(palette.prefix(3)),
            designIteration: min(5,max(1,designIteration)), styleRefinement: min(10,max(1,styleRefinement)), sceneRefinement: min(10,max(1,sceneRefinement)), wordArtRefinement: min(10,max(1,wordArtRefinement)),
            textMode: ["original", "romanized"].contains(textMode) ? textMode : "original",
            readingOrigin: ["original", "source", "local"].contains(readingOrigin) ? readingOrigin : "original",
            readingStatus: String(readingStatus.prefix(512)))
        let currentUptime = uptime()
        // This is the common 30-Hz path: no dictionaries, word traversal,
        // serialization, or filesystem work for unchanged presentation ticks.
        if signature == cachedInput && currentUptime - lastWrite < 2 { return }
        do {
            if signature != cachedInput {
                if signature.timeline != cachedTimelineIdentity {
                    cachedLines = makeLines(lyrics)
                    retainedTimeline = lyrics
                    cachedTimelineIdentity = signature.timeline
                }
                let lines = cachedLines
                let emittedWords = lines.flatMap { $0["words"] as? [[String: Any]] ?? [] }
                let sourceWords = lyrics?.isWordSynced == true ? emittedWords.count : emittedWords.filter { $0["timing"] as? String == "sourceWord" }.count
                let estimatedWords = lyrics?.isUntimed == true ? 0 : emittedWords.count - sourceWords
                let timing = lines.isEmpty ? "none" : (lyrics!.isUntimed ? "untimed" : (lyrics!.isWordSynced ? "word" : (sourceWords > 0 ? (estimatedWords > 0 ? "mixed" : "word") : (lyrics!.source.contains("native line timing") && !lyrics!.source.contains("estimated words") ? "line" : "estimated"))))
                let state = !lines.isEmpty ? "ready" : (snapshot == nil ? "waiting" :
                    (status.localizedCaseInsensitiveContains("finding") || status.localizedCaseInsensitiveContains("loading") ? "loading" : "unavailable"))
                var content: [String: Any] = ["protocolVersion": 1, "mode": mode.rawValue,
                    "mediaId": signature.mediaID as Any? ?? NSNull(), "title": String(signature.title.prefix(512)),
                    "artist": String(signature.artist.prefix(512)), "status": state,
                    "message": String(status.prefix(512)), "source": String((lyrics?.source ?? "").prefix(256)),
                    "timing": timing, "sourceWordCount": sourceWords, "estimatedWordCount": estimatedWords,
                    "timingOffset": signature.timingOffset, "style": String(style.prefix(64)), "palette": signature.palette,
                    "designIteration":signature.designIteration, "styleRefinement":signature.styleRefinement,
                    "sceneRefinement":signature.sceneRefinement, "wordArtRefinement":signature.wordArtRefinement,
                    "textMode": signature.textMode, "readingOrigin": signature.readingOrigin,
                    "readingStatus": signature.readingStatus, "lines": lines]
                workCounts.semanticSerializations += 1
                var encoded = try JSONSerialization.data(withJSONObject: content, options: [.sortedKeys])
                if encoded.count > 450_000 {
                    content["lines"] = []
                    content["status"] = "unavailable"
                    content["message"] = "This timeline is too large for browser display"
                    content["timing"] = "none"; content["sourceWordCount"] = 0; content["estimatedWordCount"] = 0
                    workCounts.semanticSerializations += 1
                    encoded = try JSONSerialization.data(withJSONObject: content, options: [.sortedKeys])
                }
                cachedContent = content
                cachedSemanticData = encoded
                cachedInput = signature
            }
            guard var content = cachedContent, let encoded = cachedSemanticData,
                  encoded != lastContent || currentUptime - lastWrite >= 2 else { return }
            if encoded != lastContent { revision = UUID().uuidString }
            let timestamp = now()
            content["revision"] = revision
            content["createdAt"] = timestamp
            content["expiresAt"] = timestamp + 8
            workCounts.publicationSerializations += 1
            let output = try JSONSerialization.data(withJSONObject: content, options: [.sortedKeys])
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try output.write(to: fileURL, options: [.atomic])
            lastContent = encoded
            lastWrite = currentUptime
        } catch { NSLog("Mac Beats browser lyrics publication: %@", error.localizedDescription) }
    }

    private func makeLines(_ lyrics: TimedLyrics?) -> [[String: Any]] {
        workCounts.timelineBuilds += 1
        return Array((lyrics?.lines ?? []).prefix(1_500)).compactMap { line in
            guard line.start.isFinite, line.end.isFinite, line.start >= 0, line.end >= line.start else { return nil }
            let words: [[String: Any]] = Array(line.words.prefix(160)).compactMap { word in
                guard word.start.isFinite, word.end.isFinite, word.start >= 0, word.end >= word.start else { return nil }
                var item: [String: Any] = ["text": String(word.text.prefix(256)), "start": word.start, "end": word.end]
                if let timing = word.timing { item["timing"] = timing.rawValue }
                return item
            }
            return ["text": String(line.text.prefix(2_000)), "start": line.start, "end": line.end, "words": words]
        }
    }

    /// Root applies a fresh request to its native preference, then publishes the
    /// resulting mode. The caller tracks the returned id to avoid duplicates.
    func readPreference(after id: String? = nil, fileURL: URL? = nil) -> BrowserLyricsPreference? {
        guard let data = try? Data(contentsOf: fileURL ?? preferenceURL), data.count <= 4_096,
              let preference = try? JSONDecoder().decode(BrowserLyricsPreference.self, from: data),
              preference.id != id, !preference.id.isEmpty, preference.id.count <= 128, preference.style.map({ $0.count <= 64 }) ?? true,
              preference.textMode.map({ ["original", "romanized"].contains($0) }) ?? true,
              preference.createdAt.isFinite,
              preference.tabId.map({ $0 >= 0 }) ?? true,
              preference.mediaId.map({ $0.count <= 256 }) ?? true,
              (-1...10).contains(Date().timeIntervalSince1970 - preference.createdAt) else { return nil }
        return preference
    }
}
