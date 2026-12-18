import Foundation

/// Public configuration only. An access token or client secret is never saved
/// in preferences or included in the transferable Xcode project.
enum MobileConnectionConfiguration {
    static let spotifyRedirectURL = URL(string: "macbeats-spotify://callback")!
    static let spotifyClientIDKey = "mobile.spotify.publicClientID"

    static func clientID(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^[A-Fa-f0-9]{32}$"#, options: .regularExpression) != nil else { return nil }
        return trimmed
    }

    static func isSpotifyCallback(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == spotifyRedirectURL.scheme, parts.host == spotifyRedirectURL.host,
              parts.path.isEmpty, parts.user == nil, parts.password == nil, parts.port == nil,
              !(parts.query != nil && parts.fragment != nil),
              let payload = parts.percentEncodedQuery ?? parts.percentEncodedFragment,
              !payload.isEmpty, payload.utf8.count <= 8_192,
              let parsed = URLComponents(string: "https://callback.invalid/?" + payload),
              let items = parsed.queryItems, !items.isEmpty, items.count <= 16 else { return false }
        // The SDK itself only promises a matching URI scheme. Reject duplicate
        // fields, URL authority tricks and malformed decoded values first.
        var names = Set<String>()
        for item in items {
            guard names.insert(item.name).inserted,
                  !item.name.isEmpty, item.name.count <= 100,
                  !item.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                  item.value.map({ !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) ?? true else { return false }
        }
        return names.contains("access_token") || names.contains("error") || names.contains("error_description")
    }
}

struct MobileSpotifyAuthorizationAttempt {
    let clientID: String
    let startedAt: Date
    let startedUptime: TimeInterval
    let lifetime: TimeInterval = 120

    func accepts(_ url: URL, configuredClientID: String, now: Date = Date(),
                 uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        let wallAge = now.timeIntervalSince(startedAt)
        let monotonicAge = uptime - startedUptime
        return MobileConnectionConfiguration.clientID(configuredClientID) == clientID
            && startedAt.timeIntervalSince1970.isFinite && startedUptime.isFinite
            && wallAge.isFinite && wallAge >= -1 && wallAge < lifetime
            && monotonicAge.isFinite && monotonicAge >= 0 && monotonicAge < lifetime
            && MobileConnectionConfiguration.isSpotifyCallback(url)
    }
}
