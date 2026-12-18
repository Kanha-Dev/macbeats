import Foundation

struct ChromePlaybackSnapshot: Decodable, Sendable {
    let protocolVersion: Int
    let source: String
    let tabId: Int
    let mediaId: String?
    let title: String
    let artist: String
    let album: String?
    let artworkURL: String?
    let pageURL: String
    let duration: Double?
    let position: Double
    let playbackRate: Double
    let paused: Bool
    let buffering: Bool
    let isAdvertisement: Bool
    let observedAt: Double
    let receivedAt: Double?
    let sampledAt: Double?
    let sampleMonotonic: Double?
    let documentID: String?
    let clockRevision: Int?
    let receivedUptime: Double?
    let sampleAgeAtReceipt: Double?
    let sequence: Int
    let event: String
    let connected: Bool
    let nativeSessionID: String?
    let pausedLeasePublishedAt: Double?
    let pausedLeaseReceivedAt: Double?
    let pausedLeaseReceivedUptime: Double?
    let nativeConnectionClosed: Bool?
    var playbackStartedAt: Double? = nil

    var lastUpdate: Date {
        let age = sampleAge()
        return age.isFinite ? Date().addingTimeInterval(-age) : .distantPast
    }

    var trackIdentifier: String {
        mediaId ?? "\(title)\u{1F}\(artist)"
    }

    func sampleAge(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        let received = receivedAt ?? sampledAt ?? observedAt
        let wallAge = date.timeIntervalSince1970 - received
        // A persisted file from a previous boot must not briefly look fresh
        // when the new boot reaches the old process's uptime. Large wall-time
        // changes also fail closed until the next browser heartbeat.
        if receivedUptime != nil && abs(wallAge) > 60 { return .infinity }
        let sinceReceipt: Double
        if let receivedUptime {
            guard uptime >= receivedUptime else { return .infinity }
            sinceReceipt = uptime - receivedUptime
        } else {
            guard wallAge >= -1 else { return .infinity }
            sinceReceipt = max(0, wallAge)
        }
        let delay = sampleAgeAtReceipt ?? max(0, min(5, received - (sampledAt ?? observedAt)))
        return max(0, delay) + sinceReceipt
    }

    func isFresh(maxAge: TimeInterval = 4, at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        // systemUptime may stop during system sleep. A wall-time check is used
        // only as a freshness veto, never to advance the playback clock. After
        // a wall-clock adjustment or wake, the next source sample restores it.
        let sourceWallAge = date.timeIntervalSince1970 - (sampledAt ?? observedAt)
        return connected && sourceWallAge >= -1 && sourceWallAge < maxAge
            && sampleAge(at: date, uptime: uptime) < maxAge
    }

    /// A paused scene may remain available without claiming a fresh playback
    /// clock. Only a matching, recently received native-host lease permits it.
    func isAvailableForPresentation(maxAge: TimeInterval = 4, at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard nativeConnectionClosed != true else { return false }
        if isFresh(maxAge: maxAge, at: date, uptime: uptime) { return true }
        guard connected, paused, !buffering, !isAdvertisement, !title.isEmpty,
              let documentID, !documentID.isEmpty, let nativeSessionID, UUID(uuidString: nativeSessionID) != nil,
              let receivedAt, let receivedUptime, let delay = sampleAgeAtReceipt,
              let published = pausedLeasePublishedAt, let leaseWall = pausedLeaseReceivedAt,
              let leaseUptime = pausedLeaseReceivedUptime else { return false }
        let sourceWallAge = date.timeIntervalSince1970 - (sampledAt ?? observedAt)
        let nativeWallAge = date.timeIntervalSince1970 - receivedAt
        let nativeMonotonicAge = uptime - receivedUptime
        let publicationAge = date.timeIntervalSince1970 - published
        let leaseWallAge = date.timeIntervalSince1970 - leaseWall
        let leaseMonotonicAge = uptime - leaseUptime
        let leaseMaxAge = min(4, maxAge)
        return sourceWallAge >= -1 && sourceWallAge < 90
            && nativeWallAge >= -1 && nativeWallAge < 90
            && nativeMonotonicAge >= 0 && nativeMonotonicAge + max(0, delay) < 90
            && publicationAge >= -1 && publicationAge < leaseMaxAge
            && leaseWallAge >= -1 && leaseWallAge < leaseMaxAge
            && leaseMonotonicAge >= 0 && leaseMonotonicAge < leaseMaxAge
            && leaseUptime >= receivedUptime
    }

    func estimatedPosition(at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double {
        let age = sampleAge(at: date, uptime: uptime)
        let elapsed = age.isFinite ? min(4, max(0, age)) : 0
        let advance = !paused && !buffering && !isAdvertisement && connected ? elapsed * playbackRate : 0
        let result = max(0, position + advance)
        return duration.map { $0 > 0 ? min(result, $0) : result } ?? result
    }
}

enum ChromePlaybackReader {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/VerciClone/playback.json")

    private struct NativeLease: Decodable {
        let sessionID: String
        let tabId: Int
        let documentID: String?
        let sequence: Int
        let connected: Bool
        let publishedAt: Double
        let receivedAt: Double
        let receivedUptime: Double
    }

    static func readLatest(at url: URL = fileURL) throws -> ChromePlaybackSnapshot {
        let data = try Data(contentsOf: url)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        // Only the session-specific native sidecar can supply these values.
        // Page data, or an older lease embedded in playback.json, cannot renew it.
        for key in ["pausedLeasePublishedAt", "pausedLeaseReceivedAt", "pausedLeaseReceivedUptime", "nativeConnectionClosed"] { object.removeValue(forKey: key) }
        var snapshot = try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        if let sessionID = snapshot.nativeSessionID, UUID(uuidString: sessionID) != nil {
            let leaseURL = url.deletingLastPathComponent().appendingPathComponent("BridgeSessions", isDirectory: true).appendingPathComponent(sessionID + ".json")
            if let leaseData = try? Data(contentsOf: leaseURL), leaseData.count <= 2_048,
               let lease = try? JSONDecoder().decode(NativeLease.self, from: leaseData),
               lease.sessionID == sessionID, lease.tabId == snapshot.tabId,
               lease.documentID == snapshot.documentID, lease.sequence == snapshot.sequence,
               lease.publishedAt.isFinite, lease.receivedAt.isFinite, lease.receivedUptime.isFinite, lease.receivedUptime >= 0 {
                if lease.connected {
                    object["pausedLeasePublishedAt"] = lease.publishedAt
                    object["pausedLeaseReceivedAt"] = lease.receivedAt
                    object["pausedLeaseReceivedUptime"] = lease.receivedUptime
                } else { object["nativeConnectionClosed"] = true }
                snapshot = try JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
            }
        }
        guard snapshot.protocolVersion == 1,
              validWebSource(snapshot),
              snapshot.position.isFinite,
              snapshot.position >= 0,
              snapshot.playbackRate.isFinite,
              (0.1...16).contains(snapshot.playbackRate),
              snapshot.observedAt.isFinite,
              snapshot.receivedAt?.isFinite != false,
              snapshot.sampledAt?.isFinite != false,
              snapshot.sampleMonotonic.map({ $0.isFinite && $0 >= 0 }) != false,
              snapshot.receivedUptime.map({ $0.isFinite && $0 >= 0 }) != false,
              snapshot.sampleAgeAtReceipt.map({ $0.isFinite && (0...5).contains($0) }) != false,
              snapshot.clockRevision.map({ $0 >= 0 }) != false,
              snapshot.nativeSessionID.map({ UUID(uuidString: $0) != nil }) != false,
              snapshot.duration.map({ $0.isFinite && $0 >= 0 }) != false else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let started = snapshot.playbackStartedAt,
           !started.isFinite || started <= 0 || started > snapshot.observedAt + 1 { throw CocoaError(.fileReadCorruptFile) }
        return snapshot
    }

    private static func validWebSource(_ snapshot: ChromePlaybackSnapshot) -> Bool {
        let hosts = ["youtube-music-chrome": "music.youtube.com", "spotify-chrome": "open.spotify.com", "apple-music-chrome": "music.apple.com"]
        guard let host = hosts[snapshot.source], let url = URL(string: snapshot.pageURL) else { return false }
        return url.scheme == "https" && url.host == host && url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }
}
