import Foundation

/// A sampled playback clock, not a timer that assumes another app keeps playing.
/// Advance uses receiver monotonic time; wall time only supplies initial transit
/// age and vetoes sleep/time-change/stale data until a fresh sample arrives.
public struct MobilePlaybackState: Codable, Equatable, Sendable {
    public let track: MobileTrack
    public let position: Double
    public let sampledAt: Date
    public let rate: Double
    public let isPlaying: Bool
    public let sessionID: UUID
    public let sequence: UInt64
    public let receivedAt: Date
    public let receivedUptime: TimeInterval

    public init(track: MobileTrack, position: Double, sampledAt: Date, rate: Double = 1,
                isPlaying: Bool, sessionID: UUID, sequence: UInt64 = 0,
                receivedAt: Date = Date(), receivedUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.track = track; self.position = position; self.sampledAt = sampledAt; self.rate = rate
        self.isPlaying = isPlaying; self.sessionID = sessionID; self.sequence = sequence
        self.receivedAt = receivedAt; self.receivedUptime = receivedUptime
    }

    public func isFresh(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
                        maxAge: TimeInterval = 4) -> Bool {
        sampleAge(at: date, uptime: uptime, maxAge: maxAge) != nil
    }

    /// Returns nil when freshness/shape cannot be verified. Paused samples never
    /// advance. A fresh seek arrives as a new sample/sequence, without smoothing
    /// across its discontinuity and briefly highlighting the wrong words.
    public func interpolatedPosition(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
                                     maxAge: TimeInterval = 4) -> Double? {
        guard let age = sampleAge(at: date, uptime: uptime, maxAge: maxAge) else { return nil }
        let value = max(0, position + (isPlaying ? age * rate : 0))
        return track.duration.map { min($0, value) } ?? value
    }

    private func sampleAge(at date: Date, uptime: TimeInterval, maxAge: TimeInterval) -> Double? {
        guard MobileLyricEngine.validTrack(track), position.isFinite, position >= 0,
              track.duration.map({ position <= $0 + 2 }) ?? true,
              rate.isFinite, (0.1...4).contains(rate),
              sampledAt.timeIntervalSince1970.isFinite, receivedAt.timeIntervalSince1970.isFinite,
              receivedUptime.isFinite, receivedUptime >= 0, uptime.isFinite, uptime >= receivedUptime,
              maxAge.isFinite, maxAge > 0, maxAge <= 30 else { return nil }
        let sourceWallAge = date.timeIntervalSince(sampledAt)
        let receiptWallAge = date.timeIntervalSince(receivedAt)
        let initialAge = receivedAt.timeIntervalSince(sampledAt)
        let monotonicAge = uptime - receivedUptime
        guard sourceWallAge.isFinite, sourceWallAge >= -1, sourceWallAge < maxAge,
              receiptWallAge.isFinite, receiptWallAge >= -1, receiptWallAge < maxAge,
              initialAge.isFinite, initialAge >= -1, initialAge < maxAge else { return nil }
        let age = max(0, initialAge) + monotonicAge
        return age < maxAge ? age : nil
    }
}

/// A caller-owned connection session. Async lyric completions cannot overwrite
/// a different track, source, or a newer connection. Sequence guards prevent
/// out-of-order transport packets from rewinding the clock after a seek.
public struct MobileLyricSession: Sendable {
    public private(set) var sessionID: UUID
    public private(set) var playback: MobilePlaybackState?
    public private(set) var timeline: MobileLyricsTimeline?

    public init(sessionID: UUID = UUID()) { self.sessionID = sessionID }

    public mutating func reset(sessionID: UUID = UUID()) {
        self.sessionID = sessionID; playback = nil; timeline = nil
    }

    @discardableResult
    public mutating func applyPlayback(_ sample: MobilePlaybackState, at date: Date = Date(),
                                       uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard sample.sessionID == sessionID, sample.isFresh(at: date, uptime: uptime),
              playback.map({ sample.sequence > $0.sequence }) ?? true else { return false }
        if playback.map({ !$0.track.matchesRecording(sample.track) }) ?? true { timeline = nil }
        playback = sample
        return true
    }

    @discardableResult
    public mutating func applyTimeline(_ lyrics: MobileLyricsTimeline, sessionID: UUID) -> Bool {
        guard sessionID == self.sessionID, let playback,
              playback.track.matchesRecording(lyrics.track), lyrics.isValid else { return false }
        timeline = lyrics
        return true
    }

    /// Lock/Live Activity adapters must additionally respect their own lifecycle
    /// and refresh budget. This returns no active lyrics when playback stops or
    /// the source clock expires; it does not create background execution rights.
    public func activeLine(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> MobileLyricLine? {
        guard let playback, playback.isPlaying, let timeline,
              let position = playback.interpolatedPosition(at: date, uptime: uptime),
              let index = timeline.activeLineIndex(at: position) else { return nil }
        return timeline.lines[index]
    }
}
