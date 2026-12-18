import AppKit

/// A presentation-only player status. Native access is requested explicitly
/// through Setup; observing a player never opens a macOS permission prompt.
struct MusicPlayerStatus: Equatable, Identifiable {
    var id: String
    var name: String
    var status: String
    var canRequestAccess: Bool
    var canOpen: Bool
    init(id: String, name: String, status: String, canRequestAccess: Bool = false, canOpen: Bool = false) {
        self.id = id; self.name = name; self.status = status; self.canRequestAccess = canRequestAccess; self.canOpen = canOpen
    }
}

struct LumnDashboardModel {
    var title: String
    var artist: String
    var album: String
    var artwork: NSImage?
    var position: Double
    var duration: Double
    var paused: Bool
    var lyricLine: String?
    var isConnected: Bool
    var lightsEnabled: Bool
    var sourceLabel: String
    var audioStatus: String
    var sampledUptime: TimeInterval
    var playbackRate: Double
    var trackIdentifier: String?
    var hasImportedLyrics: Bool
    var lyricSources: LyricSourceReport
    var lyricDisplaySources: LyricSourceReport?
    var lyricDisplayStatus: String
    var lyricDisplayTiming: String?
    var lyricReadingLanguage: String?
    var lyricReadingOrigin: String
    var musicSourceID: String?
    var musicSourceName: String
    var activeLyricModeDisplayIDs: Set<String> = []
    var musicPlayers: [MusicPlayerStatus]
    var lightColorStatus: String

    init(title: String, artist: String, album: String = "", artwork: NSImage? = nil,
         position: Double = 0, duration: Double = 0, paused: Bool = true,
         lyricLine: String? = nil, isConnected: Bool = true, lightsEnabled: Bool = true,
         sourceLabel: String = "YouTube Music in Chrome", audioStatus: String = "",
         sampledUptime: TimeInterval = ProcessInfo.processInfo.systemUptime, playbackRate: Double = 1, trackIdentifier: String? = nil, hasImportedLyrics: Bool = false,
         lyricSources: LyricSourceReport = .empty, lyricDisplaySources: LyricSourceReport? = nil, musicSourceID: String? = nil,
         musicSourceName: String = "YouTube Music", musicPlayers: [MusicPlayerStatus] = [],
         lyricDisplayStatus: String = "", lyricDisplayTiming: String? = nil,
         lyricReadingLanguage: String? = nil, lyricReadingOrigin: String = "original", lightColorStatus: String = "") {
        self.title = title; self.artist = artist; self.album = album; self.artwork = artwork
        self.position = position; self.duration = duration; self.paused = paused; self.lyricLine = lyricLine
        self.isConnected = isConnected; self.lightsEnabled = lightsEnabled
        self.sourceLabel = sourceLabel; self.audioStatus = audioStatus
        self.sampledUptime = sampledUptime; self.playbackRate = playbackRate
        self.trackIdentifier = trackIdentifier
        self.hasImportedLyrics = hasImportedLyrics
        self.lyricSources = lyricSources
        self.lyricDisplaySources = lyricDisplaySources
        self.lyricDisplayStatus = lyricDisplayStatus; self.lyricDisplayTiming = lyricDisplayTiming
        self.lyricReadingLanguage = lyricReadingLanguage
        self.lyricReadingOrigin = lyricReadingOrigin
        self.musicSourceID = musicSourceID; self.musicSourceName = musicSourceName
        self.musicPlayers = musicPlayers
        self.lightColorStatus = lightColorStatus
    }
}

// Shared playback presentation model. The retired Lumn windows and player card
// were replaced by MacBeatsWindow and MacBeatsLockControls.
