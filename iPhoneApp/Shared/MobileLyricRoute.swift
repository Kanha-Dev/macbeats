import Foundation

/// Optional app navigation only. A URL never changes the secure Lock Screen or
/// grants access to another music app. StandBy expansion is managed by iOS.
struct MobileLyricRoute: Equatable {
    let trackID: String
    let sessionID: UUID

    init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "macbeats", parts.host == "lyrics",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.path.isEmpty, parts.fragment == nil,
              let items = parts.queryItems, items.count == 2,
              items.filter({ $0.name == "track" }).count == 1,
              items.filter({ $0.name == "session" }).count == 1,
              let track = items.first(where: { $0.name == "track" })?.value,
              !track.isEmpty, track.utf8.count <= 160,
              track == track.trimmingCharacters(in: .whitespacesAndNewlines),
              !track.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              let value = items.first(where: { $0.name == "session" })?.value,
              let session = UUID(uuidString: value) else { return nil }
        trackID = track
        sessionID = session
    }

    func matches(track: MobileRouteIdentity) -> Bool {
        trackID == track.trackID && sessionID == track.sessionID
    }
}

struct MobileRouteIdentity {
    let trackID: String
    let sessionID: UUID
}
