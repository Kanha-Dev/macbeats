import Foundation

public enum MobileMusicService: String, Codable, CaseIterable, Sendable {
    case youtubeMusic, spotify, appleMusic, demo

    public var displayName: String {
        switch self {
        case .youtubeMusic: "YouTube Music"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .demo: "Original demo"
        }
    }
}

public struct MobileTrack: Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let album: String?
    public let duration: Double?
    public let artworkURL: URL?
    public let service: MobileMusicService

    public init(id: String, title: String, artist: String, album: String? = nil,
                duration: Double?, artworkURL: URL? = nil, service: MobileMusicService) {
        self.id = id; self.title = title; self.artist = artist; self.album = album
        self.duration = duration; self.artworkURL = artworkURL; self.service = service
    }

    var request: LyricsTrackRequest {
        LyricsTrackRequest(title: title, artist: artist, album: album, duration: duration,
            mediaID: service == .youtubeMusic && id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil ? id : nil)
    }

    /// Service identifiers alone are not recording proof. Reused IDs must also
    /// retain title, artist, named edit and duration before a timeline can bind.
    func matchesRecording(_ other: MobileTrack) -> Bool {
        guard id == other.id, service == other.service,
              request.playbackIdentity == other.request.playbackIdentity else { return false }
        switch (duration, other.duration) {
        case let (left?, right?): return left.isFinite && right.isFinite && abs(left - right) <= 1
        case (nil, nil): return true
        default: return false
        }
    }
}

/// Describes timestamp provenance, not measured acoustic accuracy. A parser's
/// source word cues are never relabeled as perfect or sample-accurate timing.
public enum MobileTimingQuality: String, Codable, CaseIterable, Sendable {
    case sourceWords, estimatedWords, line, text

    public var displayName: String {
        switch self {
        case .sourceWords: "Source word timestamps"
        case .estimatedWords: "Estimated word timing"
        case .line: "Line timing"
        case .text: "Lyrics text only"
        }
    }
}

public struct MobileLyricWord: Codable, Hashable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double
    public let isEstimated: Bool

    public init(text: String, start: Double, end: Double, isEstimated: Bool = false) {
        self.text = text; self.start = start; self.end = end; self.isEstimated = isEstimated
    }
}

public struct MobileLyricLine: Codable, Hashable, Sendable {
    public let words: [MobileLyricWord]
    public let start: Double
    public let end: Double
    public let text: String

    public init(words: [MobileLyricWord], start: Double, end: Double, text: String) {
        self.words = words; self.start = start; self.end = end; self.text = text
    }
}

public struct MobileLyricsTimeline: Codable, Equatable, Sendable {
    public let track: MobileTrack
    public var trackID: String { track.id }
    public let lines: [MobileLyricLine]
    public let source: String
    public let timingQuality: MobileTimingQuality
    public let duration: Double?

    public init(track: MobileTrack, lines: [MobileLyricLine], source: String,
                timingQuality: MobileTimingQuality, duration: Double? = nil) {
        self.track = track; self.lines = lines; self.source = source
        self.timingQuality = timingQuality; self.duration = duration ?? track.duration
    }

    /// Untimed text has no active line. Instrumental gaps retain no artificial
    /// highlight; renderers may keep a neighboring line visible as context.
    public func activeLineIndex(at position: Double) -> Int? {
        guard timingQuality != .text, position.isFinite, position >= 0 else { return nil }
        return lines.lastIndex { position >= $0.start && position < $0.end }
    }

    public func activeWordIndex(in line: Int, at position: Double) -> Int? {
        guard [.sourceWords, .estimatedWords].contains(timingQuality), lines.indices.contains(line), position.isFinite else { return nil }
        return lines[line].words.lastIndex { position >= $0.start && position < $0.end }
    }

    init(_ lyrics: TimedLyrics, track: MobileTrack) {
        let quality: MobileTimingQuality
        if lyrics.isUntimed { quality = .text }
        else if lyrics.isWordSynced { quality = .sourceWords }
        else if lyrics.words.contains(where: { $0.timing == .estimated }) || LyricsTimingQuality.hasWordGranularity(lyrics.lines) {
            quality = .estimatedWords
        } else { quality = .line }
        self.init(track: track, lines: lyrics.lines.map { line in
            MobileLyricLine(words: line.words.map {
                MobileLyricWord(text: $0.text, start: $0.start, end: $0.end,
                    isEstimated: !lyrics.isWordSynced && $0.timing != .sourceWord)
            }, start: line.start, end: line.end, text: line.text)
        }, source: lyrics.source, timingQuality: quality, duration: track.duration)
    }

    var isValid: Bool {
        guard !track.id.isEmpty, !lines.isEmpty, lines.count <= 1_200,
              duration.map({ $0.isFinite && $0 > 0 && $0 <= 86_400 }) ?? true,
              !source.isEmpty, source.count <= 1_024 else { return false }
        let limit = duration.map { $0 + 2 } ?? 86_400
        var previous = -1.0
        for line in lines {
            guard !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  line.text.count <= 2_000, line.words.count <= 500 else { return false }
            if timingQuality == .text {
                guard line.words.isEmpty, line.start == 0, line.end == 0 else { return false }
                continue
            }
            guard line.start.isFinite, line.end.isFinite, line.start >= 0, line.start >= previous,
                  line.end > line.start, line.end <= limit, !line.words.isEmpty else { return false }
            previous = line.start
            var wordStart = line.start
            for word in line.words {
                guard !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      word.text.count <= 256, word.start.isFinite, word.end.isFinite,
                      word.start >= wordStart, word.start >= line.start, word.end > word.start,
                      word.end <= line.end + 0.001,
                      timingQuality != .sourceWords || !word.isEstimated else { return false }
                wordStart = word.start
            }
        }
        if timingQuality == .sourceWords {
            // A public DTO/relay cannot establish word granularity merely by
            // setting its quality flag; reuse the production lexical guard.
            let sourceLines = lines.map { line in
                LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start, end: $0.end) },
                          start: line.start, end: line.end, originalText: line.text)
            }
            guard LyricsTimingQuality.hasWordGranularity(sourceLines) else { return false }
        }
        return true
    }
}

public enum MobileLyricImportError: Error, Sendable {
    case unreadableText, unsupportedFormat, invalidTiming
}

/// The desktop engine is copied byte-for-byte and hash-verified by the sync
/// script. It retains exact-first recording verification and existing provider
/// priority. This facade never treats another app's metadata as native YouTube
/// lyric evidence, and never observes other iOS apps by itself.
public actor MobileLyricEngine {
    private let provider: LyricsProvider

    /// Caller supplies an app-sandbox cache, keeping previews/tests isolated.
    public init(cacheDirectory: URL) { provider = LyricsProvider(cacheDirectory: cacheDirectory) }

    public func lookup(for track: MobileTrack, forceRefresh: Bool = false) async throws -> MobileLyricsTimeline? {
        guard Self.validTrack(track) else { return nil }
        guard let lyrics = try await provider.lyrics(for: track.request, forceRefresh: forceRefresh,
                                                     nativeLyrics: nil, policy: .bestAutomatic) else { return nil }
        let result = MobileLyricsTimeline(lyrics, track: track)
        return result.isValid ? result : nil
    }

    /// Pure parser for files selected by the user or original demo fixtures.
    /// LRC estimates stay labeled estimates; text is never spread over a song.
    public nonisolated static func parseImport(data: Data, format: String, for track: MobileTrack) throws -> MobileLyricsTimeline {
        guard data.count <= 4_000_000, let text = String(data: data, encoding: .utf8) else { throw MobileLyricImportError.unreadableText }
        guard validTrack(track) else { throw MobileLyricImportError.invalidTiming }
        let parsed: TimedLyrics?
        switch format.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". \n\r\t")) {
        case "lrc": parsed = LyricsParser.lrc(text, duration: track.duration, source: "Imported LRC")
        case "yrc": parsed = LyricsParser.yrc(text, source: "Imported YRC · word timing")
        case "ttml": parsed = TTMLLyricsParser.parse(text, source: "Imported TTML · word/syllable timing")?.lyrics
        case "qrc": parsed = QRCLyricsParser.parse(text, source: "Imported QRC · word timing")?.lyrics
        case "lyricsfile", "yaml", "yml": parsed = LyricsParser.lyricsfile(text, source: "Imported Lyricsfile")
        default: throw MobileLyricImportError.unsupportedFormat
        }
        guard let parsed, LyricsTimingQuality.isUsable(parsed, duration: track.duration) else { throw MobileLyricImportError.invalidTiming }
        let result = MobileLyricsTimeline(parsed.withProvenance(.init(provider: .imported, format: format,
                                                                      verification: .importedRecording)), track: track)
        guard result.isValid else { throw MobileLyricImportError.invalidTiming }
        return result
    }

    static func validTrack(_ track: MobileTrack) -> Bool {
        !track.id.isEmpty && track.id.count <= 512 && !track.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && track.title.count <= 2_000 && track.artist.count <= 2_000
            && (track.duration.map { $0.isFinite && $0 > 0 && $0 <= 86_400 } ?? true)
    }
}
