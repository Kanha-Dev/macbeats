import Foundation

@main
enum ClockTests {
    static func main() throws {
        let wall = 1_000_000.0
        func snapshot(_ overrides: [String: Any] = [:]) throws -> ChromePlaybackSnapshot {
            var value: [String: Any] = [
                "protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7,
                "mediaId": "test", "title": "Song", "artist": "Artist", "pageURL": "https://music.youtube.com/watch?v=test",
                "duration": 200, "position": 40, "playbackRate": 1, "paused": false,
                "buffering": false, "isAdvertisement": false, "observedAt": wall - 0.2,
                "receivedAt": wall, "sequence": 4, "event": "heartbeat", "connected": true
            ]
            value.merge(overrides, uniquingKeysWith: { _, new in new })
            return try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: value))
        }
        func close(_ a: Double, _ b: Double) { precondition(abs(a - b) < 0.00001, "\(a) differs from \(b)") }
        let date = Date(timeIntervalSince1970: wall + 1)
        let legacy = try snapshot()
        close(legacy.estimatedPosition(at: date, uptime: 101), 41.2)
        precondition(legacy.isFresh(maxAge: 4, at: date, uptime: 101))

        let current = try snapshot(["sampledAt": wall - 0.2, "sampleAgeAtReceipt": 0.2, "receivedUptime": 100.0])
        close(current.estimatedPosition(at: date, uptime: 101), 41.2)
        // The source position is advanced through both transport delay and
        // native monotonic elapsed time, even if wall time adjusts locally.
        close(current.estimatedPosition(at: Date(timeIntervalSince1970: wall - 2), uptime: 101), 41.2)
        precondition(!current.isFresh(maxAge: 4, at: date, uptime: 104))
        precondition(!current.isFresh(maxAge: 4, at: date, uptime: 1))
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 3600), uptime: 101))
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 30), uptime: 101))

        let paused = try snapshot(["paused": true, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        close(paused.estimatedPosition(at: date, uptime: 101), 40)
        let buffering = try snapshot(["buffering": true, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        close(buffering.estimatedPosition(at: date, uptime: 101), 40)
        let ad = try snapshot(["isAdvertisement": true, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        close(ad.estimatedPosition(at: date, uptime: 101), 40)
        let seeked = try snapshot(["position": 90.0, "receivedUptime": 101.0, "sampleAgeAtReceipt": 0.01, "clockRevision": 4])
        close(seeked.estimatedPosition(at: date, uptime: 101), 90.01)
        let fast = try snapshot(["playbackRate": 1.5, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        close(fast.estimatedPosition(at: date, uptime: 101), 41.8)
        let end = try snapshot(["position": 199.8, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        close(end.estimatedPosition(at: date, uptime: 101), 200)
        print("Playback clock assertions passed (legacy decode, transport delay, monotonic age, pause, buffering, seek reset, rate, duration, stale boot).")
    }
}
