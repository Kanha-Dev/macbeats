import Foundation

/// Chooses an endpoint, not just a service. Heartbeats refresh its clock but do
/// not make it more important than another player which just began playback.
struct MusicPlaybackRouter {
    private struct Entry {
        var wasPlaying: Bool
        var started: TimeInterval
        var seen: TimeInterval
        var sourceStart: Double?
    }
    private var entries: [String: Entry] = [:]
    private(set) var selectedEndpoint: String?

    static func endpoint(_ snapshot: ChromePlaybackSnapshot) -> String {
        "\(snapshot.source)|\(snapshot.nativeSessionID ?? "legacy")|\(snapshot.documentID ?? "legacy")|\(snapshot.tabId)"
    }

    static func service(_ source: String) -> String? {
        switch source {
        case "youtube-music-chrome", "youtube-music-safari": return "youtubeMusic"
        case "spotify-app", "spotify-chrome", "spotify-safari": return "spotify"
        case "apple-music-app", "apple-music-chrome", "apple-music-safari": return "appleMusic"
        default: return nil
        }
    }

    /// New preferences identify a particular player. Older saved preferences
    /// still apply to either endpoint of their service. If the preferred
    /// endpoint is unavailable, selection follows Automatic rather than
    /// silently preferring another endpoint of the same service.
    static func matchesPreference(source: String, preference: String) -> Bool {
        switch preference {
        case "youtube-music-chrome", "youtube-music-safari", "spotify-app", "spotify-chrome", "spotify-safari", "apple-music-app", "apple-music-chrome", "apple-music-safari":
            return source == preference
        case "youtubeMusic", "spotify", "appleMusic":
            return service(source) == preference
        default:
            return false
        }
    }

    mutating func select(_ candidates: [ChromePlaybackSnapshot], preferredService: String,
                         at date: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> ChromePlaybackSnapshot? {
        let available = candidates.filter {
            Self.service($0.source) != nil && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.isAvailableForPresentation(at: date, uptime: uptime)
        }
        for candidate in available {
            let key = Self.endpoint(candidate)
            let playing = !candidate.paused && !candidate.isAdvertisement
            let old = entries[key]
            let sourceStart = candidate.playbackStartedAt.flatMap { $0.isFinite && $0 > 0 && $0 <= date.timeIntervalSince1970 + 1 ? $0 : nil }
            // The browser arbitrates several tabs before publishing one. Its
            // stable playback-start epoch prevents a hidden, continuously
            // playing tab from looking newly started when it reappears.
            let started: TimeInterval
            if let sourceStart, sourceStart != old?.sourceStart {
                started = uptime - max(0, date.timeIntervalSince1970 - sourceStart)
            } else if sourceStart != nil { started = old?.started ?? uptime }
            else { started = playing && old?.wasPlaying != true ? uptime : old?.started ?? -Double.infinity }
            entries[key] = Entry(wasPlaying: playing,
                                 started: started, seen: uptime, sourceStart: sourceStart)
        }
        let seen = Set(available.map(Self.endpoint))
        for key in entries.keys where !seen.contains(key) {
            // Absence marks a stop. Reconnection is a fresh playback start.
            entries[key]?.wasPlaying = false
        }
        entries = entries.filter { uptime >= $0.value.seen && uptime - $0.value.seen < 120 }
        var active = available.filter { !$0.paused && !$0.buffering && !$0.isAdvertisement }
        if preferredService != "automatic" {
            let favorite = active.filter { Self.matchesPreference(source: $0.source, preference: preferredService) }
            if !favorite.isEmpty { active = favorite }
        }
        let paused = available.filter { $0.paused && !$0.buffering && !$0.isAdvertisement }
        let choices = active.isEmpty ? (paused.isEmpty ? available : paused) : active
        let selected = choices.sorted { lhs, rhs in
            let left = Self.endpoint(lhs), right = Self.endpoint(rhs)
            let l = entries[left]?.started ?? -Double.infinity, r = entries[right]?.started ?? -Double.infinity
            if !active.isEmpty && l != r { return l > r }
            if (left == selectedEndpoint) != (right == selectedEndpoint) { return left == selectedEndpoint }
            if active.isEmpty && l != r { return l > r }
            // A stable native endpoint wins only an otherwise equal first poll.
            let ln = lhs.source.hasSuffix("-app"), rn = rhs.source.hasSuffix("-app")
            if ln != rn { return ln }
            return left < right
        }.first
        selectedEndpoint = selected.map(Self.endpoint)
        return selected
    }

    mutating func reset() { entries.removeAll(); selectedEndpoint = nil }
}
