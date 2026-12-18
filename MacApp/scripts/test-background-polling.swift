import Foundation

@main struct BackgroundPollingChecks {
    static func main() {
        var cadence = PlaybackPollingCadence()
        precondition(cadence.interval(isAnimating: false, uptime: 10) == 0.5)
        precondition(cadence.interval(isAnimating: true, uptime: 11) == 1.0 / 30)
        precondition(cadence.interval(isAnimating: false, uptime: 12.999) == 1.0 / 30)
        precondition(cadence.interval(isAnimating: false, uptime: 13) == 0.5)
        precondition(cadence.interval(isAnimating: true, uptime: 14) == 1.0 / 30)
        precondition(cadence.interval(isAnimating: true, uptime: 15) == 1.0 / 30)
        precondition(cadence.interval(isAnimating: false, uptime: 16.5) == 1.0 / 30)
        precondition(cadence.interval(isAnimating: false, uptime: 17) == 0.5)
        precondition(cadence.interval(isAnimating: false, uptime: .nan) == 0.5)
        precondition(cadence.interval(isAnimating: false, uptime: .infinity) == 0.5)
        print("Background polling: 10 idle, playback, fade-grace and invalid-clock checks passed")
    }
}
