import Foundation

enum NativeYouTubeLyricsStatus: String, Decodable, Sendable {
    case timed, untimed, unavailable
}

struct NativeYouTubeLyricsResult: Sendable {
    let revision: String
    let status: NativeYouTubeLyricsStatus
    let lyrics: TimedLyrics?
}

/// Exact-video native cue data is valid only alongside a live, matching source.
/// Cue files are decoded once per file revision; heartbeats do not republish them.
@MainActor
enum NativeYouTubeLyricsReader {
    static let fileURL = ChromePlaybackReader.fileURL.deletingLastPathComponent()
        .appendingPathComponent("native-youtube-lyrics.json")

    private struct Cue: Decodable {
        let text: String
        let startMilliseconds: Int
        let endMilliseconds: Int
    }
    private struct Record: Decodable {
        let protocolVersion: Int
        let mediaId: String
        let tabId: Int
        let documentID: String
        let sourceSequence: Int
        let capturedAt: Double
        let publishedAt: Double
        let receivedAt: Double
        let receivedUptime: Double
        let nativeSessionID: String
        let revision: String
        let status: NativeYouTubeLyricsStatus
        let source: String
        let lines: [Cue]
        let plainLines: [String]?
        let attribution: String?
    }
    private static var cachedURL: URL?
    private static var cachedStamp: String?
    private static var cachedRecord: Record?

    static func readLatest(for snapshot: ChromePlaybackSnapshot, at date: Date = Date(),
                           uptime: Double = ProcessInfo.processInfo.systemUptime,
                           fileURL customURL: URL? = nil) -> NativeYouTubeLyricsResult? {
        guard ["youtube-music-chrome", "youtube-music-safari"].contains(snapshot.source), snapshot.isAvailableForPresentation(at: date, uptime: uptime), !snapshot.isAdvertisement,
              let mediaID = snapshot.mediaId, !mediaID.isEmpty,
              let documentID = snapshot.documentID, !documentID.isEmpty,
              let sessionID = snapshot.nativeSessionID, UUID(uuidString: sessionID) != nil else { return nil }
        let url = customURL ?? fileURL
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber, size.intValue > 0, size.intValue <= 65_536,
              let modified = attributes[.modificationDate] as? Date else {
            cachedURL = nil; cachedStamp = nil; cachedRecord = nil; return nil
        }
        let stamp = "\(modified.timeIntervalSince1970)|\(size)|\(attributes[.systemFileNumber] ?? "")"
        if cachedURL != url || cachedStamp != stamp {
            cachedURL = url; cachedStamp = stamp
            cachedRecord = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
        }
        guard let record = cachedRecord, record.protocolVersion == 1,
              record.mediaId == mediaID, record.tabId == snapshot.tabId,
              record.documentID == documentID, record.nativeSessionID == sessionID,
              record.sourceSequence >= 0, record.sourceSequence <= snapshot.sequence,
              !record.revision.isEmpty, record.revision.count <= 128,
              record.capturedAt.isFinite, record.publishedAt.isFinite, record.receivedAt.isFinite,
              record.receivedUptime.isFinite, record.receivedUptime >= 0,
              record.capturedAt <= record.publishedAt + 1,
              record.publishedAt <= record.receivedAt + 1,
              record.receivedAt <= date.timeIntervalSince1970 + 1, record.receivedUptime <= uptime,
              record.lines.count <= 1_200, record.source == "YouTube Music",
              record.status == .untimed || (record.plainLines?.isEmpty ?? true),
              record.attribution.map({ $0.count <= 256 && !$0.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) }) ?? true else { return nil }
        let identityRevision = "\(sessionID)|\(documentID)|\(mediaID)|\(record.revision)"
        let attribution = record.attribution.flatMap { $0.count <= 256 && !$0.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) ? $0 : nil }
        let source = "YouTube Music" + (attribution.map { " · " + $0 } ?? "")
        guard record.status == .timed else {
            guard record.lines.isEmpty else { return nil }
            if record.status == .untimed, let plain = record.plainLines, !plain.isEmpty {
                let lyrics = TimedLyrics(lines: plain.map { LyricLine(words: [], start: 0, end: 0, originalText: $0) }, source: source, isWordSynced: false, isUntimed: true)
                guard LyricsTimingQuality.isUsableUntimed(lyrics), plain.allSatisfy({ !$0.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 || $0.value == 127 }) }) else { return nil }
                return NativeYouTubeLyricsResult(revision: identityRevision, status: .untimed, lyrics: lyrics)
            }
            return NativeYouTubeLyricsResult(revision: identityRevision, status: record.status, lyrics: nil)
        }
        let limit = snapshot.duration.flatMap { $0 > 0 ? ($0 + 2) * 1_000 : nil } ?? 86_400_000
        var previous = -1
        var lines: [LyricLine] = []
        for cue in record.lines {
            guard !cue.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  cue.text.count <= 2_000, cue.startMilliseconds >= 0,
                  cue.startMilliseconds >= previous, cue.endMilliseconds > cue.startMilliseconds,
                  Double(cue.endMilliseconds) <= limit else { return nil }
            previous = cue.startMilliseconds
            let start = Double(cue.startMilliseconds) / 1_000, end = Double(cue.endMilliseconds) / 1_000
            // Native line cues retain their real end and instrumental gaps.
            // One whole-line unit cannot claim word-by-word timestamps.
            lines.append(LyricLine(words: [LyricWord(text: cue.text, start: start, end: end)],
                                   start: start, end: end, originalText: cue.text))
        }
        let lyrics = TimedLyrics(lines: lines, source: source + " · native line timing", isWordSynced: false)
        guard LyricsTimingQuality.isUsable(lyrics, duration: snapshot.duration) else { return nil }
        return NativeYouTubeLyricsResult(revision: identityRevision, status: .timed, lyrics: lyrics)
    }
}
