import Foundation

@main
enum ClockTests {
    static func main() throws {
        let wall = 1_000_000.0
        func payload(_ overrides: [String: Any] = [:]) -> [String: Any] {
            var value: [String: Any] = [
                "protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 7,
                "mediaId": "test", "title": "Song", "artist": "Artist", "pageURL": "https://music.youtube.com/watch?v=test",
                "duration": 200, "position": 40, "playbackRate": 1, "paused": false,
                "buffering": false, "isAdvertisement": false, "observedAt": wall - 0.2,
                "receivedAt": wall, "sequence": 4, "event": "heartbeat", "connected": true
            ]
            value.merge(overrides, uniquingKeysWith: { _, new in new })
            return value
        }
        func snapshot(_ overrides: [String: Any] = [:]) throws -> ChromePlaybackSnapshot {
            try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: payload(overrides)))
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
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall - 2), uptime: 101))
        precondition(current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 3.7), uptime: 103.7))
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 3.801), uptime: 103.801))
        let boundary = try snapshot(["sampledAt": wall - 0.25, "sampleAgeAtReceipt": 0.25, "receivedUptime": 100.0])
        precondition(!boundary.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 3.75), uptime: 103.75))
        precondition(!current.isFresh(maxAge: 4, at: date, uptime: 104))
        precondition(!current.isFresh(maxAge: 4, at: date, uptime: 1))
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 3600), uptime: 101))
        precondition(!current.isFresh(maxAge: 4, at: Date(timeIntervalSince1970: wall + 30), uptime: 101))
        let next = try snapshot(["position": 40.5, "observedAt": wall + 0.3, "sampledAt": wall + 0.3,
                                 "receivedAt": wall + 0.7, "receivedUptime": 100.7, "sampleAgeAtReceipt": 0.4])
        // Different capture/receive delays do not reset the advancing clock.
        close(next.estimatedPosition(at: date, uptime: 101), current.estimatedPosition(at: date, uptime: 101))
        close(current.estimatedPosition(at: Date(timeIntervalSince1970: wall + 10), uptime: 110), 44)
        let disconnected = try snapshot(["connected": false, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.2])
        precondition(!disconnected.isFresh(maxAge: 4, at: date, uptime: 101))
        close(disconnected.estimatedPosition(at: date, uptime: 101), 40)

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

        let session = UUID().uuidString
        let pausedFields: [String: Any] = ["paused": true, "documentID": "paused-document", "nativeSessionID": session,
            "sampledAt": wall, "observedAt": wall, "receivedUptime": 100.0, "sampleAgeAtReceipt": 0.0,
            "pausedLeasePublishedAt": wall+60, "pausedLeaseReceivedAt": wall+60, "pausedLeaseReceivedUptime": 160.0]
        let retained = try snapshot(pausedFields)
        let sixty = Date(timeIntervalSince1970: wall+60)
        precondition(!retained.isFresh(at: sixty, uptime: 160))
        precondition(retained.isAvailableForPresentation(at: sixty, uptime: 160))
        close(retained.estimatedPosition(at: sixty, uptime: 160), 40)
        for overrides: [String: Any] in [["paused": false], ["buffering": true], ["isAdvertisement": true], ["connected": false],
                                        ["nativeSessionID": NSNull()], ["documentID": NSNull()],
                                        ["pausedLeaseReceivedAt": wall+56], ["pausedLeaseReceivedUptime": 156.0],
                                        ["pausedLeasePublishedAt": wall+62], ["pausedLeaseReceivedUptime": 161.0]] {
            var fields = pausedFields; fields.merge(overrides, uniquingKeysWith: { _, new in new })
            let excluded = try snapshot(fields)
            precondition(!excluded.isAvailableForPresentation(at: sixty, uptime: 160))
        }
        var expiredFields = pausedFields
        expiredFields.merge(["pausedLeasePublishedAt": wall+90, "pausedLeaseReceivedAt": wall+90, "pausedLeaseReceivedUptime": 190.0], uniquingKeysWith: { _, new in new })
        let expired = try snapshot(expiredFields)
        precondition(!expired.isAvailableForPresentation(at: Date(timeIntervalSince1970: wall+90), uptime: 190))
        var closedFields = pausedFields; closedFields["nativeConnectionClosed"] = true
        let closed = try snapshot(closedFields)
        precondition(closed.isFresh(at: date, uptime: 101))
        precondition(!closed.isAvailableForPresentation(at: date, uptime: 101))

        // Exercise the real file reader twice with an unchanged source sequence.
        // The coordinator adopts each read outside its source-key branch; lease
        // renewal must remain visible without recalibrating the source clock.
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mac-beats-paused-reader-"+UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("BridgeSessions"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("playback.json")
        let leaseURL = directory.appendingPathComponent("BridgeSessions").appendingPathComponent(session+".json")
        var source = payload(pausedFields)
        // These injected source fields are ignored: only the matching sidecar can
        // provide a lease or close marker.
        source["pausedLeasePublishedAt"] = wall+100; source["pausedLeaseReceivedAt"] = wall+100
        source["pausedLeaseReceivedUptime"] = 200.0; source["nativeConnectionClosed"] = false
        let originalSource = try JSONSerialization.data(withJSONObject: source, options: [.sortedKeys])
        try originalSource.write(to: sourceURL)
        let noLease = try ChromePlaybackReader.readLatest(at: sourceURL)
        precondition(!noLease.isAvailableForPresentation(at: sixty, uptime: 160))
        func lease(_ time: Double, overrides: [String: Any] = [:]) throws {
            var value: [String: Any] = ["sessionID": session, "tabId": 7, "documentID": "paused-document", "sequence": 4,
                "connected": true, "publishedAt": wall+time, "receivedAt": wall+time, "receivedUptime": 100+time]
            value.merge(overrides, uniquingKeysWith: { _, new in new })
            try JSONSerialization.data(withJSONObject: value).write(to: leaseURL, options: .atomic)
        }
        try lease(59)
        let firstLease = try ChromePlaybackReader.readLatest(at: sourceURL)
        precondition(firstLease.isAvailableForPresentation(at: sixty, uptime: 160))
        precondition(!firstLease.isAvailableForPresentation(at: Date(timeIntervalSince1970: wall+65), uptime: 165))
        try lease(65)
        let renewedLease = try ChromePlaybackReader.readLatest(at: sourceURL)
        precondition(renewedLease.sequence == firstLease.sequence && renewedLease.observedAt == firstLease.observedAt)
        precondition(renewedLease.receivedAt == firstLease.receivedAt && renewedLease.receivedUptime == firstLease.receivedUptime)
        precondition(renewedLease.isAvailableForPresentation(at: Date(timeIntervalSince1970: wall+65), uptime: 165))
        close(renewedLease.estimatedPosition(at: Date(timeIntervalSince1970: wall+65), uptime: 165), 40)
        let afterRenewalSource = try Data(contentsOf: sourceURL)
        precondition(afterRenewalSource == originalSource)
        for mismatch: [String: Any] in [["sessionID": UUID().uuidString], ["tabId": 8], ["documentID": "different-document"], ["sequence": 5]] {
            try lease(65, overrides: mismatch)
            let mismatched = try ChromePlaybackReader.readLatest(at: sourceURL)
            precondition(!mismatched.isAvailableForPresentation(at: Date(timeIntervalSince1970: wall+65), uptime: 165))
        }
        try lease(1, overrides: ["connected": false])
        let endedSession = try ChromePlaybackReader.readLatest(at: sourceURL)
        precondition(endedSession.isFresh(at: date, uptime: 101))
        precondition(!endedSession.isAvailableForPresentation(at: date, uptime: 101))
        print("Playback clock assertions passed, including 60s paused leases, same-sequence file adoption, exact 90s expiry, session/track binding, EOF/disconnect veto, and unchanged playing/seek/rate/wake rules.")
    }
}
