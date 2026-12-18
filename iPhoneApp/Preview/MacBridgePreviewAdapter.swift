import Foundation
import MacBeatsCore

/// Read-only adapter to this Mac's existing Chrome bridge. No network listener,
/// native player observation, browser automation or playback command is added.
final class MacBridgePreviewAdapter {
    private(set) var status = "Waiting for the Mac Chrome bridge."
    private let directory: URL
    private var publication: Publication?
    private var publicationStamp: Date?
    private var cachedTimeline: MobileLyricsTimeline?
    private var timelineKey: String?

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/VerciClone", isDirectory: true)) {
        self.directory = directory
    }

    func read(now: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> MobileSourceInput? {
        let url = directory.appendingPathComponent("playback.json")
        guard boundedFile(url, maximum: 32_000),
              let sample = try? ChromePlaybackReader.readLatest(at: url),
              sample.isAvailableForPresentation(at: now, uptime: uptime),
              !sample.isAdvertisement, !sample.buffering,
              !sample.title.isEmpty, !sample.artist.isEmpty,
              (0.1...4).contains(sample.playbackRate) else {
            status = "No fresh Chrome song. Play music in a supported Chrome tab with Mac Beats running."
            cachedTimeline = nil; timelineKey = nil
            return nil
        }
        let service: MobileMusicService
        switch sample.source {
        case "youtube-music-chrome": service = .youtubeMusic
        case "spotify-chrome": service = .spotify
        case "apple-music-chrome": service = .appleMusic
        default: return nil
        }
        let artwork = sample.artworkURL.flatMap(URL.init(string:)).flatMap { url -> URL? in
            guard url.scheme == "https", url.user == nil, url.password == nil else { return nil }
            return url
        }
        let duration = sample.duration.flatMap { $0 > 0 && $0 <= 86_400 ? $0 : nil }
        let track = MobileTrack(id: sample.trackIdentifier, title: sample.title, artist: sample.artist,
            album: sample.album, duration: duration, artworkURL: artwork, service: service)
        let lyricsURL = directory.appendingPathComponent("browser-lyrics.json")
        let attributes = try? FileManager.default.attributesOfItem(atPath: lyricsURL.path)
        let stamp = attributes?[.modificationDate] as? Date
        if stamp != publicationStamp || publication == nil {
            publicationStamp = stamp
            publication = boundedFile(lyricsURL, maximum: 450_000)
                ? (try? Data(contentsOf: lyricsURL)).flatMap { try? JSONDecoder().decode(Publication.self, from: $0) } : nil
        }
        let valid = publication.flatMap { $0.matches(sample, now: now) ? $0 : nil }
        let key = valid.map { "\($0.revision)|\(track.id)|\(track.title)|\(track.artist)|\(service.rawValue)|\(duration ?? -1)" }
        if key != timelineKey {
            timelineKey = key
            cachedTimeline = valid?.timeline(for: track)
        }
        let identity = [sample.source, sample.nativeSessionID ?? "legacy", String(sample.tabId), sample.documentID ?? "legacy"].joined(separator: "|")
        status = "Connected to \(service.displayName) in Chrome."
        return MobileSourceInput(track: track, position: sample.estimatedPosition(at: now, uptime: uptime),
            rate: sample.playbackRate, isPlaying: !sample.paused,
            connectionID: identity, timeline: valid == nil ? nil : cachedTimeline,
            timingOffset: valid?.timingOffset ?? 0,
            detail: "Read-only local Chrome bridge")
    }

    private func boundedFile(_ url: URL, maximum: Int) -> Bool {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return false }
        return size > 0 && size <= maximum
    }

    private struct Publication: Decodable {
        struct Line: Decodable {
            struct Word: Decodable { let text: String; let start, end: Double; let timing: String? }
            let text: String; let start, end: Double; let words: [Word]
        }
        let protocolVersion: Int
        let mediaId: String?
        let title, artist, status, source, timing, revision: String
        let createdAt, expiresAt, timingOffset: Double
        let lines: [Line]

        func matches(_ sample: ChromePlaybackSnapshot, now: Date) -> Bool {
            protocolVersion == 1 && status == "ready" && !revision.isEmpty && revision.count <= 160
                && mediaId == sample.mediaId && normalized(title) == normalized(sample.title)
                && normalized(artist) == normalized(sample.artist)
                && createdAt.isFinite && expiresAt.isFinite && expiresAt > createdAt
                && expiresAt - createdAt <= 8.1
                && now.timeIntervalSince1970 >= createdAt - 1 && now.timeIntervalSince1970 < expiresAt
                && timingOffset.isFinite && abs(timingOffset) <= 600
                && !source.isEmpty && source.count <= 1_024 && !lines.isEmpty && lines.count <= 1_200
                && ["word", "mixed", "estimated", "line", "untimed"].contains(timing)
        }

        func timeline(for track: MobileTrack) -> MobileLyricsTimeline? {
            // Legacy publications omit per-word tags. An explicit estimate
            // can never be promoted by a contradictory top-level word flag.
            let markers = lines.flatMap(\.words).compactMap(\.timing)
            guard markers.allSatisfy({ ["sourceWord", "estimated"].contains($0) }),
                  !(timing == "word" && markers.contains("estimated")) else { return nil }
            let quality: MobileTimingQuality
            switch timing {
            case "word": quality = .sourceWords
            case "mixed", "estimated": quality = .estimatedWords
            case "line": quality = .line
            case "untimed": quality = .text
            default: return nil
            }
            let mapped = lines.map { line in
                MobileLyricLine(words: quality == .text ? [] : line.words.map { word in
                    MobileLyricWord(text: word.text, start: word.start, end: word.end,
                        isEstimated: quality != .sourceWords && word.timing != "sourceWord")
                }, start: quality == .text ? 0 : line.start, end: quality == .text ? 0 : line.end, text: line.text)
            }
            // MobileLyricSession performs the shared recording, duration,
            // bounded-shape and timestamp granularity checks before displaying.
            return MobileLyricsTimeline(track: track, lines: mapped, source: source, timingQuality: quality)
        }

        private func normalized(_ text: String) -> String {
            text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ").lowercased()
        }
    }
}
