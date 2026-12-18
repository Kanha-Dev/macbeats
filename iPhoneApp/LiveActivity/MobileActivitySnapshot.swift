import Foundation

/// A small, display-only sample. A Live Activity never receives the lyric timeline,
/// artwork bytes, credentials, or access to another music app.
struct MobileActivitySnapshot: Codable, Hashable, Sendable {
    var sessionID: String
    var trackID: String
    var title: String
    var artist: String
    var currentLine: String
    var currentWord: String?
    var nextLine: String?
    var source: String
    var timing: String
    var sampledPosition: Double
    var duration: Double
    var isPlaying: Bool
    var style: String
    /// Optional tokens are from the active source line, never split or timed by
    /// the extension. The index distinguishes repeated words in that same line.
    var wordTexts: [String]? = nil
    var currentWordIndex: Int? = nil

    enum PreparationError: Error, LocalizedError {
        case invalidIdentity
        case invalidClock
        case oversizedPayload

        var errorDescription: String? {
            switch self {
            case .invalidIdentity: return "The current track has no valid activity identity."
            case .invalidClock: return "The current track has no usable playback clock."
            case .oversizedPayload: return "This lyric sample exceeds the Live Activity size limit."
            }
        }
    }

    /// Apple permits 4 KB for attributes and state combined. Keeping the entire
    /// sample below 3 KB leaves headroom for the attributes and encoded wrappers.
    static let maximumEncodedBytes = 3_000

    func prepared() throws -> Self {
        guard Self.validIdentity(sessionID), Self.validIdentity(trackID) else {
            throw PreparationError.invalidIdentity
        }
        guard sampledPosition.isFinite, duration.isFinite,
              sampledPosition >= 0, duration > 0,
              sampledPosition <= duration + 2 else {
            throw PreparationError.invalidClock
        }
        var result = self
        result.title = Self.displayText(title, maximumUTF8Bytes: 160)
        result.artist = Self.displayText(artist, maximumUTF8Bytes: 160)
        result.currentLine = Self.displayText(currentLine, maximumUTF8Bytes: 640)
        result.currentWord = currentWord.map { Self.displayText($0, maximumUTF8Bytes: 80) }
        result.nextLine = nextLine.map { Self.displayText($0, maximumUTF8Bytes: 320) }
        result.source = Self.displayText(source, maximumUTF8Bytes: 96)
        result.timing = Self.displayText(timing, maximumUTF8Bytes: 80)
        result.style = Self.displayText(style, maximumUTF8Bytes: 64)
        result.sampledPosition = min(sampledPosition, duration)
        if let words = wordTexts, !words.isEmpty, words.count <= 120 {
            let cleaned = words.map { Self.displayText($0, maximumUTF8Bytes: 80) }
            let hasTruncatedWord = zip(words, cleaned).contains { original, clean in
                Self.displayText(original, maximumUTF8Bytes: Int.max) != clean
            }
            if !hasTruncatedWord && !cleaned.contains(where: \.isEmpty) &&
                (currentWordIndex == nil || cleaned.indices.contains(currentWordIndex!)) {
                result.wordTexts = cleaned
            } else {
                result.wordTexts = nil
                result.currentWordIndex = nil
            }
        } else {
            result.wordTexts = nil
            result.currentWordIndex = nil
        }
        // Optional highlights must never crowd out the verified line, provider
        // label or clock. Omit the token array as a unit rather than retiming or
        // clipping it into a different word-index coordinate system.
        if try JSONEncoder().encode(result).count > Self.maximumEncodedBytes {
            result.wordTexts = nil
            result.currentWordIndex = nil
        }
        guard try JSONEncoder().encode(result).count <= Self.maximumEncodedBytes else {
            throw PreparationError.oversizedPayload
        }
        return result
    }

    var lyricModeURL: URL? {
        guard Self.validIdentity(sessionID), Self.validIdentity(trackID) else { return nil }
        var components = URLComponents()
        components.scheme = "macbeats"
        components.host = "lyrics"
        components.queryItems = [
            URLQueryItem(name: "track", value: trackID),
            URLQueryItem(name: "session", value: sessionID)
        ]
        return components.url
    }

    func visibleLine(isStale: Bool) -> String {
        if isStale { return "Open Mac Beats to refresh" }
        if !isPlaying { return "Playback paused" }
        return currentLine.isEmpty ? "Waiting for lyrics" : currentLine
    }

    func visibleNextLine(isStale: Bool) -> String? {
        guard !isStale, isPlaying, let nextLine, !nextLine.isEmpty else { return nil }
        return nextLine
    }

    /// Sequential literal mapping handles "go go go" by source token index.
    /// If the tokenization doesn't cover this exact displayed line, show the
    /// unhighlighted line rather than invent a first-string-match highlight.
    func highlightedWordRange(isStale: Bool = false) -> NSRange? {
        guard !isStale, isPlaying, let words = wordTexts,
              let index = currentWordIndex, words.indices.contains(index),
              currentWord == nil || currentWord == words[index] else { return nil }
        var cursor = currentLine.startIndex
        var chosen: Range<String.Index>?
        for (wordIndex, word) in words.enumerated() {
            guard !word.isEmpty,
                  let range = currentLine.range(of: word, options: .literal,
                                                range: cursor..<currentLine.endIndex),
                  currentLine[cursor..<range.lowerBound].allSatisfy(\.isWhitespace) else { return nil }
            if wordIndex == index { chosen = range }
            cursor = range.upperBound
        }
        guard currentLine[cursor...].allSatisfy(\.isWhitespace), let chosen else { return nil }
        return NSRange(chosen, in: currentLine)
    }

    /// A foreground app, or an app legitimately playing its own audio, may ask
    /// for best-effort source-word changes. ActivityKit still owns update cadence;
    /// this is not a heartbeat or a grant of background execution rights.
    func requiresPublication(after previous: Self, elapsed: TimeInterval,
                             maximumUnchangedInterval: TimeInterval? = nil,
                             includeWordChanges: Bool = false) -> Bool {
        if sessionID != previous.sessionID || trackID != previous.trackID ||
            title != previous.title || artist != previous.artist ||
            currentLine != previous.currentLine || nextLine != previous.nextLine ||
            source != previous.source || timing != previous.timing ||
            isPlaying != previous.isPlaying || style != previous.style ||
            abs(duration - previous.duration) > 0.5 {
            return true
        }
        if includeWordChanges, elapsed.isFinite, elapsed >= 0.18,
           currentWordIndex != previous.currentWordIndex || wordTexts != previous.wordTexts ||
            currentWord != previous.currentWord {
            return true
        }
        // The foreground host may renew a still-current long line before its
        // stale deadline. It must supply a newly verified source sample; this
        // does not schedule a timer or create any background execution rights.
        if let maximumUnchangedInterval, maximumUnchangedInterval.isFinite,
           maximumUnchangedInterval >= 15, elapsed.isFinite, elapsed >= maximumUnchangedInterval {
            return true
        }
        let safeElapsed = elapsed.isFinite ? max(0, elapsed) : 0
        let expected = previous.sampledPosition + (previous.isPlaying ? safeElapsed : 0)
        return abs(sampledPosition - expected) > 2
    }

    private static func validIdentity(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 160 &&
        value == value.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    private static func displayText(_ value: String, maximumUTF8Bytes: Int) -> String {
        // Preserve Japanese, combining marks and emoji graphemes while dropping
        // control characters and normalizing display-only whitespace.
        let scalars = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
        }
        let clean = String(String.UnicodeScalarView(scalars))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }.joined(separator: " ")
        var result = ""
        var count = 0
        for character in clean {
            let bytes = String(character).utf8.count
            guard count + bytes <= maximumUTF8Bytes else { break }
            result.append(character)
            count += bytes
        }
        return result
    }
}

/// Display preferences travel alongside, never inside, the verified source
/// snapshot. Changing the card layout must not manufacture a new playback sample.
struct MobileActivityPresentation: Codable, Hashable, Sendable {
    var snapshot: MobileActivitySnapshot
    var lyricMode: Bool

    init(snapshot: MobileActivitySnapshot, lyricMode: Bool = false) {
        self.snapshot = snapshot
        self.lyricMode = lyricMode
    }

    private enum CodingKeys: String, CodingKey { case snapshot, lyricMode }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = try values.decode(MobileActivitySnapshot.self, forKey: .snapshot)
        // Cards created before the display toggle remain readable after an update.
        lyricMode = try values.decodeIfPresent(Bool.self, forKey: .lyricMode) ?? false
    }

    /// Exact activity, recording and session identity prevent an old archived
    /// button from altering a new song. A display action cannot revive stale data.
    func changingLyricMode(to value: Bool, requestedActivityID: String,
                          activityID: String, sessionID: String, trackID: String,
                          staleDate: Date?, now: Date = Date()) -> Self? {
        guard !requestedActivityID.isEmpty, requestedActivityID == activityID,
              sessionID == snapshot.sessionID, trackID == snapshot.trackID,
              let staleDate, staleDate.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite, now < staleDate,
              (try? snapshot.prepared()) != nil else { return nil }
        return Self(snapshot: snapshot, lyricMode: value)
    }
}

/// A local authorization epoch prevents work queued before a connection stop
/// from renewing the card afterwards. Background resumption additionally needs
/// a fresh receiver observation strictly newer than that stop, not a saved flag.
struct MobileActivityPublicationGate {
    private(set) var revision: UInt64 = 0
    private(set) var isSuspended = false
    private(set) var stoppedAtUptime: TimeInterval?

    mutating func suspend(atUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        revision &+= 1
        isSuspended = true
        // A malformed monotonic stop time fails closed for supplied observations.
        stoppedAtUptime = atUptime.isFinite && atUptime >= 0 ? atUptime : .infinity
    }

    mutating func authorize(isForeground: Bool, allowsOwnedBackgroundPlayback: Bool,
                            sourceObservationUptime: TimeInterval? = nil,
                            nowUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> UInt64? {
        guard isForeground || allowsOwnedBackgroundPlayback,
              nowUptime.isFinite, nowUptime >= 0 else { return nil }
        if let observed = sourceObservationUptime {
            guard acceptsObservation(observed, at: nowUptime) else { return nil }
        } else if isSuspended && !isForeground {
            // Legacy foreground starts remain compatible; a captured permission
            // alone can never revive suspended background publication.
            return nil
        }
        isSuspended = false
        return revision
    }

    func accepts(_ token: UInt64, sourceObservationUptime: TimeInterval? = nil,
                 nowUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard !isSuspended, token == revision else { return false }
        return sourceObservationUptime.map { acceptsObservation($0, at: nowUptime) } ?? true
    }

    private func acceptsObservation(_ observed: TimeInterval, at now: TimeInterval) -> Bool {
        observed.isFinite && observed >= 0 && now.isFinite && now >= 0 &&
            observed <= now + 0.001 && now - observed < 4 &&
            (stoppedAtUptime.map { observed > $0 } ?? true)
    }
}
