import Foundation

@main
enum MusicPlaybackRouterTests {
    static var count = 0
    static let sources = ["youtube-music-chrome", "youtube-music-safari", "spotify-chrome", "spotify-safari", "apple-music-chrome", "apple-music-safari", "spotify-app", "apple-music-app"]
    static let wall = 1_800_000_000.0
    static let boot = 1_000.0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) { count += 1; precondition(condition(), message) }
    static func sample(_ source: String, time: Double = 0, paused: Bool = false, buffering: Bool = false,
                       ad: Bool = false, connected: Bool = true, title: String = "Song", media: String = "recording",
                       generation: Int = 0, tab: Int? = nil, lease: Bool = false, closed: Bool = false, startedAt: Double? = nil, sessionOverride: String? = nil) -> ChromePlaybackSnapshot {
        let index = sources.firstIndex(of: source) ?? 9
        let session = String(format: "00000000-0000-4000-8000-%012d", index + generation * 10)
        var data: [String: Any] = ["protocolVersion": 1, "source": source, "tabId": tab ?? (source.hasSuffix("-app") ? -(index + 1) : index + 1),
                                  "mediaId": media, "title": title, "artist": "Artist", "pageURL": "", "position": 10 + time,
                                  "duration": 200, "playbackRate": 1, "paused": paused, "buffering": buffering, "isAdvertisement": ad,
                                  "observedAt": wall + time, "sampledAt": wall + time, "receivedAt": wall + time,
                                  "receivedUptime": boot + time, "sampleAgeAtReceipt": 0, "documentID": "doc-\(generation)",
                                  "sequence": 1, "clockRevision": 1, "event": "test", "connected": connected, "nativeSessionID": sessionOverride ?? session,
                                  "nativeConnectionClosed": closed]
        if let startedAt { data["playbackStartedAt"] = startedAt }
        if lease {
            data["pausedLeasePublishedAt"] = wall + 10
            data["pausedLeaseReceivedAt"] = wall + 10
            data["pausedLeaseReceivedUptime"] = boot + 10
        }
        return try! JSONDecoder().decode(ChromePlaybackSnapshot.self, from: JSONSerialization.data(withJSONObject: data))
    }
    static func select(_ router: inout MusicPlaybackRouter, _ candidates: [ChromePlaybackSnapshot], preference: String = "automatic", time: Double = 0) -> ChromePlaybackSnapshot? {
        router.select(candidates, preferredService: preference, at: Date(timeIntervalSince1970: wall + time), uptime: boot + time)
    }
    static func main() {
        var router = MusicPlaybackRouter()
        let all = sources.map { sample($0) }
        for (preference, expected) in [("youtubeMusic", "youtube-music-chrome"), ("spotify", "spotify-app"), ("appleMusic", "apple-music-app")] {
            router.reset()
            check(select(&router, all, preference: preference)?.source == expected, "Favorite wins among actual playing sources")
            for _ in 0..<100 { check(select(&router, all.reversed(), preference: preference)?.source == expected, "Stable ties ignore candidate order") }
        }
        check(MusicPlaybackRouter.service("unknown") == nil, "Unknown service excluded")
        for source in sources { check(MusicPlaybackRouter.service(source) != nil, "All eight endpoints mapped") }
        router.reset()
        let pausedFavorite = [sample("spotify-app", paused: true), sample("youtube-music-chrome")]
        check(select(&router, pausedFavorite, preference: "spotify")?.source == "youtube-music-chrome", "A paused favorite never steals playback")
        router.reset()
        let playingFavorite = [sample("spotify-app"), sample("youtube-music-chrome")]
        check(select(&router, playingFavorite, preference: "youtubeMusic")?.source == "youtube-music-chrome", "YouTube preference")
        check(select(&router, playingFavorite, preference: "spotify")?.source == "spotify-app", "Changing preference applies without restart")
        check(select(&router, playingFavorite, preference: "automatic")?.source == "spotify-app", "Automatic keeps an equal current endpoint")
        router.reset()
        check(select(&router, sources.map { sample($0, paused: $0 != "youtube-music-chrome") })?.source == "youtube-music-chrome", "Initial active player")
        check(select(&router, sources.map { sample($0, time: 1, paused: !["youtube-music-chrome", "spotify-chrome"].contains($0)) }, time: 1)?.source == "spotify-chrome", "Most recent start wins automatic")
        check(select(&router, sources.map { sample($0, time: 2, paused: !["youtube-music-chrome", "spotify-chrome"].contains($0)) }, time: 2)?.source == "spotify-chrome", "Clock heartbeats do not steal selection")
        check(select(&router, sources.map { sample($0, time: 3, paused: !["youtube-music-chrome", "spotify-chrome", "apple-music-app"].contains($0)) }, time: 3)?.source == "apple-music-app", "A later native start takes over")
        check(select(&router, [sample("youtube-music-chrome", time: 4, media: "next recording"), sample("spotify-chrome", time: 4), sample("apple-music-app", time: 4)], time: 4)?.source == "apple-music-app", "A track heartbeat is not a playback start")
        check(select(&router, [sample("youtube-music-chrome", time: 5), sample("apple-music-app", time: 5)], time: 5)?.source == "apple-music-app", "Absent source retired")
        check(select(&router, [sample("youtube-music-chrome", time: 6), sample("spotify-chrome", time: 6), sample("apple-music-app", time: 6)], time: 6)?.source == "spotify-chrome", "Reconnect counts as a new start")
        router.reset()
        check(select(&router, [sample("spotify-app", paused: true, media: "spotify:track:same"), sample("spotify-chrome", media: "spotify:track:same")])?.source == "spotify-chrome", "Same Spotify recording browser playing")
        let nativeSwitch = select(&router, [sample("spotify-app", time: 1, media: "spotify:track:same"), sample("spotify-chrome", time: 1, paused: true, media: "spotify:track:same")], time: 1)!
        check(nativeSwitch.source == "spotify-app", "Same recording switches command endpoint")
        check(router.selectedEndpoint == MusicPlaybackRouter.endpoint(nativeSwitch), "Selected endpoint carries native session identity")
        check(MusicPlaybackRouter.endpoint(sample("spotify-app")) != MusicPlaybackRouter.endpoint(sample("spotify-chrome")), "App and browser endpoint isolation")
        check(MusicPlaybackRouter.endpoint(sample("spotify-app")) != MusicPlaybackRouter.endpoint(sample("spotify-app", generation: 1)), "Relaunch endpoint isolation")
        check(MusicPlaybackRouter.endpoint(sample("youtube-music-chrome", tab: 1)) != MusicPlaybackRouter.endpoint(sample("youtube-music-chrome", tab: 2)), "Browser-tab endpoint isolation")
        router.reset()
        check(select(&router, [sample("spotify-app", connected: false), sample("youtube-music-chrome")], preference: "spotify")?.source == "youtube-music-chrome", "Disconnected favorite ignored")
        check(select(&router, [sample("spotify-app", closed: true), sample("youtube-music-chrome")], preference: "spotify")?.source == "youtube-music-chrome", "Closed native session ignored")
        check(select(&router, [sample("spotify-app", title: " \n "), sample("youtube-music-chrome")], preference: "spotify")?.source == "youtube-music-chrome", "Empty metadata ignored")
        check(select(&router, [sample("spotify-app"), sample("youtube-music-chrome", time: 5)], preference: "spotify", time: 5)?.source == "youtube-music-chrome", "Stale favorite ignored")
        check(select(&router, [sample("spotify-app", ad: true), sample("youtube-music-chrome")], preference: "spotify")?.source == "youtube-music-chrome", "An ad never outranks music")
        check(select(&router, [sample("spotify-app", buffering: true), sample("youtube-music-chrome")], preference: "spotify")?.source == "youtube-music-chrome", "Buffering favorite never outranks advancing music")
        check(select(&router, [sample("spotify-app", ad: true), sample("youtube-music-chrome", paused: true)], preference: "spotify")?.source == "youtube-music-chrome", "Clean paused song precedes ad fallback")
        check(select(&router, [sample("spotify-app", buffering: true), sample("youtube-music-chrome", paused: true)], preference: "spotify")?.source == "youtube-music-chrome", "Clean paused song precedes buffering fallback")
        check(select(&router, [sample("unknown"), sample("youtube-music-chrome")])?.source == "youtube-music-chrome", "Unknown source ignored even if fresh")
        check(select(&router, [sample("unknown")]) == nil && router.selectedEndpoint == nil, "Unknown source alone clears selection")
        check(select(&router, []) == nil, "Empty input clears selection")
        check(select(&router, [sample("spotify-app", paused: true)])?.paused == true, "A fresh paused player remains controllable")
        check(select(&router, [sample("youtube-music-chrome", paused: true, lease: true)], time: 10)?.paused == true, "Authenticated browser paused lease remains available")
        check(select(&router, [sample("youtube-music-chrome", paused: true, lease: true)], time: 15) == nil, "Expired paused lease disappears")
        router.reset()
        let initial = select(&router, all)!
        check(initial.source == "apple-music-app", "Equal first-poll starts use deterministic native tie break")
        check(select(&router, all.reversed())?.source == initial.source, "Chosen tie stable")
        check(select(&router, all, preference: "unsupported")?.source == initial.source, "Unknown preference safely uses automatic")
        router.reset()
        check(router.selectedEndpoint == nil, "Reset clears all endpoint memory")
        // The native-host first arbitrates several browser tabs. A hidden tab
        // returning to that single web slot must keep its real start epoch.
        router.reset()
        let nativeStart = wall + 10, oldWebStart = wall + 5
        check(select(&router, [sample("spotify-app", time: 10, startedAt: nativeStart), sample("youtube-music-chrome", time: 10, startedAt: oldWebStart)], time: 10)?.source == "spotify-app", "Native1010 outranks browser1005")
        check(select(&router, [sample("spotify-app", time: 11, startedAt: nativeStart), sample("apple-music-chrome", time: 11, startedAt: wall + 3)], time: 11)?.source == "spotify-app", "An older replacement webtab does not steal native playback")
        check(select(&router, [sample("spotify-app", time: 12, startedAt: nativeStart), sample("youtube-music-chrome", time: 12, startedAt: oldWebStart)], time: 12)?.source == "spotify-app", "Reappearing browser1005 remains older than native1010")
        check(select(&router, [sample("spotify-app", time: 13, startedAt: nativeStart), sample("youtube-music-chrome", time: 13, startedAt: wall + 13)], time: 13)?.source == "youtube-music-chrome", "A genuine browser resume supplies a new epoch")
        check(select(&router, [sample("spotify-app", time: 14, startedAt: wall + 14), sample("youtube-music-chrome", time: 14, buffering: true, startedAt: wall + 13)], time: 14)?.source == "spotify-app", "Newer native start wins during web buffering")
        check(select(&router, [sample("spotify-app", time: 15, startedAt: wall + 14), sample("youtube-music-chrome", time: 15, startedAt: wall + 13)], time: 15)?.source == "spotify-app", "Buffer recovery preserves earlier epoch")
        check(select(&router, [sample("spotify-app", time: 16, media: "next", startedAt: wall + 14), sample("youtube-music-chrome", time: 16, startedAt: wall + 13)], time: 16)?.source == "spotify-app", "Continuous next-track metadata preserves playback start")
        router.reset()
        check(select(&router, [sample("spotify-app", time: 20, startedAt: wall + 10), sample("spotify-chrome", time: 20, startedAt: wall + 5)], preference: "spotify", time: 20)?.source == "spotify-app", "Same service endpoints rank by actual run start")
        let exactPreferences = sources
        for preference in exactPreferences {
            router.reset()
            let competing = sources.map { sample($0, time: 30, startedAt: wall + ($0 == preference ? 5 : 20)) }
            check(select(&router, competing, preference: preference, time: 30)?.source == preference,
                  "Exact \(preference) preference wins despite newer simultaneous endpoints")
            for order in [competing, Array(competing.reversed())] {
                check(select(&router, order, preference: preference, time: 30)?.source == preference,
                      "Exact \(preference) remains stable through reordered heartbeats")
            }
            for source in sources {
                check(MusicPlaybackRouter.matchesPreference(source: source, preference: preference) == (source == preference),
                      "Exact \(preference) never aliases \(source)")
            }
            let service = MusicPlaybackRouter.service(preference)!
            let alternate = sources.first { $0 != preference && MusicPlaybackRouter.service($0) == service }!
            let unrelated = service == "youtubeMusic" ? "spotify-app" : "youtube-music-chrome"
            let fallbacks = [sample(alternate, time: 30, startedAt: wall + 5),
                             sample(unrelated, time: 30, startedAt: wall + 20)]
            router.reset()
            check(select(&router, fallbacks, preference: preference, time: 30)?.source == unrelated,
                  "Absent \(preference) uses Automatic, not its service counterpart")
            for (unavailable, label) in [
                (sample(preference, time: 30, paused: true, startedAt: wall + 25), "paused"),
                (sample(preference, time: 30, buffering: true, startedAt: wall + 25), "buffering"),
                (sample(preference, time: 30, ad: true, startedAt: wall + 25), "advertising"),
                (sample(preference, time: 30, connected: false, startedAt: wall + 25), "disconnected"),
                (sample(preference, time: 20, startedAt: wall + 15), "stale")
            ] {
                router.reset()
                check(select(&router, fallbacks + [unavailable], preference: preference, time: 30)?.source == unrelated,
                      "\(label) \(preference) never overrides advancing playback")
            }
        }
        for service in ["spotify", "appleMusic"] {
            let app = service == "spotify" ? "spotify-app" : "apple-music-app"
            let web = service == "spotify" ? "spotify-chrome" : "apple-music-chrome"
            let sameRecording = service == "spotify" ? "spotify:track:same" : "apple-music:song:same"
            router.reset()
            let mirrored = [sample(app, time: 40, media: sameRecording, startedAt: wall + 10),
                            sample(web, time: 40, media: sameRecording, startedAt: wall + 20)]
            check(select(&router, mirrored, preference: app, time: 40)?.source == app,
                  "Matching \(service) recording does not merge the preferred app endpoint")
            check(select(&router, mirrored, preference: web, time: 40)?.source == web,
                  "Switching preference chooses the matching \(service) web endpoint")
            check(select(&router, mirrored, preference: app, time: 40)?.source == app,
                  "Switching back chooses the matching \(service) app endpoint")
            check(select(&router, mirrored, preference: "automatic", time: 40)?.source == web,
                  "Preference changes do not rewrite \(service) playback-start epochs")
            check(select(&router, mirrored, preference: service, time: 40)?.source == web,
                  "Legacy \(service) preference still follows the newer service endpoint")
            check(select(&router, mirrored + [sample("youtube-music-chrome", time: 40, startedAt: wall + 30)], preference: service, time: 40)?.source == web,
                  "Legacy \(service) preference still outranks a newer unrelated service")
        }
        // Safari, Chrome and native players can expose the same media/session
        // values. The exact route must still own its controls and clock.
        let sharedIdentity = "00000000-0000-4000-8000-000000000999"
        let collisions = sources.map { sample($0, time: 50, media: "same-recording", tab: 7, startedAt: wall + 40, sessionOverride: sharedIdentity) }
        check(Set(collisions.map(MusicPlaybackRouter.endpoint)).count == 8, "Eight routes remain isolated with identical tab/session/document/media metadata")
        for source in sources {
            router.reset()
            check(select(&router, collisions, preference: source, time: 50)?.source == source, "Exact \(source) selects its own colliding endpoint")
            let paused = collisions.map { item in sample(item.source, time: 51, paused: item.source == source, media: "same-recording", tab: 7, startedAt: wall + 40, sessionOverride: sharedIdentity) }
            let selected = select(&router, paused, preference: source, time: 51)
            check(selected?.source != source && selected?.paused == false, "Paused \(source) falls back to advancing playback without aliasing")
        }
        for service in ["youtubeMusic", "spotify", "appleMusic"] {
            let endpoints = sources.filter { MusicPlaybackRouter.service($0) == service }
            check(endpoints.count == (service == "youtubeMusic" ? 2 : 3), "\(service) exposes only its supported routes")
            for favorite in endpoints {
                router.reset()
                let competing = endpoints.map { sample($0, time: 60, media: "same-recording", startedAt: wall + ($0 == favorite ? 55 : 10)) }
                check(select(&router, competing, preference: service, time: 60)?.source == favorite, "Legacy \(service) follows actual latest \(favorite) start across Safari/Chrome/app")
                check(select(&router, competing.reversed(), preference: service, time: 60)?.source == favorite, "Legacy \(service) remains stable through route reorder")
            }
        }
        // Reappearing Safari tabs carry their true start epoch; a route's
        // temporary absence must not promote an old run over a new native one.
        router.reset()
        check(select(&router,[sample("spotify-app",time:70,startedAt:wall+65),sample("youtube-music-safari",time:70,startedAt:wall+60)],time:70)?.source == "spotify-app","Native new start outranks old Safari run")
        check(select(&router,[sample("spotify-app",time:71,startedAt:wall+65),sample("spotify-safari",time:71,startedAt:wall+58)],time:71)?.source == "spotify-app","Replacement older Safari tab cannot steal native playback")
        check(select(&router,[sample("spotify-app",time:72,startedAt:wall+65),sample("youtube-music-safari",time:72,startedAt:wall+60)],time:72)?.source == "spotify-app","Returning Safari tab preserves its earlier start")
        check(select(&router,[sample("spotify-app",time:73,startedAt:wall+65),sample("youtube-music-safari",time:73,startedAt:wall+73)],time:73)?.source == "youtube-music-safari","A genuine Safari resume may become Automatic's current endpoint")
        check(!MusicPlaybackRouter.matchesPreference(source: "unknown", preference: "unknown"), "Unknown endpoint preferences never match unknown sources")
        print("Playback router passed \(count) checks across all eight sources: exact app/web and legacy service preferences, simultaneous/absent/paused/buffering, stable start epochs, ties, metadata/freshness/leases, ads, reconnect and same-recording endpoint handoff.")
    }
}
