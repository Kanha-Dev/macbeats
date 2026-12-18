import Foundation

@main
@MainActor
struct MobileConnectionChecks {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool, _ label: String) {
        precondition(condition(), label)
        checks += 1
    }

    static func main() {
        let id = "0123456789abcdef0123456789abcdef"
        check(MobileConnectionConfiguration.clientID(id) == id, "Public Client ID accepted")
        check(MobileConnectionConfiguration.clientID(" \n" + id + "\t") == id, "Paste whitespace trimmed")
        check(MobileConnectionConfiguration.clientID(id.uppercased()) == id.uppercased(), "Client ID spelling preserved")
        for bad in ["", "your-client-id", String(repeating: "x", count: 32), String(repeating: "1", count: 31),
                    String(repeating: "2", count: 33), id + "\nsecret", String(repeating: "Ｆ", count: 32)] {
            check(MobileConnectionConfiguration.clientID(bad) == nil, "Invalid configuration rejected")
        }
        let query = URL(string: "macbeats-spotify://callback?access_token=not-a-real-token-for-tests&expires_in=3600")!
        let fragment = URL(string: "macbeats-spotify://callback#access_token=not-a-real-token-for-tests&expires_in=3600")!
        check(MobileConnectionConfiguration.isSpotifyCallback(query), "Query callback accepted")
        check(MobileConnectionConfiguration.isSpotifyCallback(fragment), "Fragment callback accepted")
        check(MobileConnectionConfiguration.isSpotifyCallback(URL(string: "macbeats-spotify://callback?error=access_denied")!), "Cancelled authorization handled")
        for bad in [
            "https://callback?access_token=test",
            "macbeats://callback?access_token=test",
            "macbeats-spotify://callback.evil?access_token=test",
            "macbeats-spotify://evil?access_token=test",
            "macbeats-spotify://user@callback?access_token=test",
            "macbeats-spotify://callback:443?access_token=test",
            "macbeats-spotify://callback/path?access_token=test",
            "macbeats-spotify://callback/?access_token=test",
            "macbeats-spotify://callback?access_token=a&access_token=b",
            "macbeats-spotify://callback?access_token=a&expires_in=1&expires_in=2",
            "macbeats-spotify://callback?access_token=a#access_token=b",
            "macbeats-spotify://callback?access_token=%0Asecret",
            "macbeats-spotify://callback?%0Aaccess_token=a",
            "macbeats-spotify://callback?unrelated=hello",
            "macbeats-spotify://callback",
            "macbeats-spotify://callback?access_token=" + String(repeating: "x", count: 8_200)
        ] {
            check(!MobileConnectionConfiguration.isSpotifyCallback(URL(string: bad)!), "Callback shape constrained")
        }
        let epoch = Date(timeIntervalSince1970: 1_800_000_000)
        let attempt = MobileSpotifyAuthorizationAttempt(clientID: id, startedAt: epoch, startedUptime: 1_000)
        check(attempt.accepts(query, configuredClientID: id, now: epoch, uptime: 1_000), "Explicit current attempt accepted")
        check(attempt.accepts(fragment, configuredClientID: id, now: epoch.addingTimeInterval(119), uptime: 1_119), "Within auth deadline")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch.addingTimeInterval(120), uptime: 1_120), "Expired authorization rejected")
        check(!attempt.accepts(query, configuredClientID: String(repeating: "a", count: 32), now: epoch, uptime: 1_000), "Changed Client ID rejected")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch.addingTimeInterval(-2), uptime: 1_000), "Wall-clock rollback rejected")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch.addingTimeInterval(10), uptime: 999), "Prior-boot uptime rejected")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch.addingTimeInterval(121), uptime: 1_010), "Sleep/wall-age veto")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch.addingTimeInterval(10), uptime: 1_121), "Monotonic age veto")
        check(!attempt.accepts(query, configuredClientID: id, now: epoch, uptime: .nan), "Non-finite receiver uptime rejected")
        check(!attempt.accepts(URL(string: "macbeats://lyrics?track=test")!, configuredClientID: id, now: epoch, uptime: 1_000), "Lyric route is not Spotify authorization")
        print("Mobile connections: \(checks) public configuration/callback/deadline checks passed; no Spotify login or iOS SDK")
    }
}
