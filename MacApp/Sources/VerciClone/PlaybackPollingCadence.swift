import Foundation

/// Keep word motion and retirement fades responsive, then stop waking the
/// playback coordinator at animation frequency when no music is advancing.
struct PlaybackPollingCadence {
    static let activeInterval: TimeInterval = 1.0 / 30.0
    static let idleInterval: TimeInterval = 0.5
    private var animationDeadline = -TimeInterval.infinity

    mutating func interval(isAnimating: Bool, uptime: TimeInterval) -> TimeInterval {
        guard uptime.isFinite else { return Self.idleInterval }
        if isAnimating { animationDeadline = uptime + 2 }
        return isAnimating || uptime < animationDeadline ? Self.activeInterval : Self.idleInterval
    }
}
