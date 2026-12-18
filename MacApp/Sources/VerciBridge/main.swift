import Foundation

private enum BridgeError: Error {
    case truncatedMessage
    case invalidMessageSize
}

// Decode the same required contract as the app before persisting anything.
// JSONDecoder also distinguishes JSON booleans from numeric 0/1 values.
private struct BridgeSnapshot: Decodable {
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
    let sampledAt: Double?
    let playbackStartedAt: Double?
    let sampleMonotonic: Double?
    let documentID: String?
    let clockRevision: Int?
    let sequence: Int
    let event: String
    let connected: Bool

    var isValid: Bool {
        let hosts = ["youtube-music-chrome": "music.youtube.com", "spotify-chrome": "open.spotify.com", "apple-music-chrome": "music.apple.com"]
        guard protocolVersion == 1, let host = hosts[source],
              pageURL.count <= 4_096, let url = URL(string: pageURL), url.scheme == "https", url.host == host,
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              tabId >= 0, sequence >= 0,
              position.isFinite, position >= 0,
              playbackRate.isFinite, (0.1...16).contains(playbackRate),
              duration.map({ $0.isFinite && $0 >= 0 }) ?? true,
              observedAt.isFinite, observedAt >= 0,
              sampledAt.map({ $0.isFinite && $0 >= 0 }) ?? true,
              playbackStartedAt.map({ $0.isFinite && $0 > 0 && $0 <= Date().timeIntervalSince1970 + 1 }) ?? true,
              sampleMonotonic.map({ $0.isFinite && $0 >= 0 }) ?? true,
              clockRevision.map({ $0 >= 0 }) ?? true,
              documentID.map({ $0.count <= 128 }) ?? true,
              title.count <= 2_000, artist.count <= 2_000, event.count <= 128 else { return false }
        if let mediaId {
            guard mediaId.count <= 128 else { return false }
            if source == "spotify-chrome", mediaId.range(of: "^spotify:(?:track:[A-Za-z0-9]{1,64}|metadata:[a-f0-9]{8})$", options: .regularExpression) == nil { return false }
            if source == "apple-music-chrome", mediaId.range(of: "^apple-music:(?:song:[0-9]{1,32}|metadata:[a-f0-9]{8})$", options: .regularExpression) == nil { return false }
        }
        if let artworkURL {
            let artworkHosts = source == "spotify-chrome" ? ["scdn.co", "spotifycdn.com", "spotifycdn.net"]
                : source == "apple-music-chrome" ? ["mzstatic.com", "apple.com"] : ["googleusercontent.com", "ytimg.com", "ggpht.com"]
            guard artworkURL.count <= 4_096, let artwork = URL(string: artworkURL), artwork.scheme == "https",
                  artwork.user == nil, artwork.password == nil, artwork.port == nil || artwork.port == 443,
                  let artworkHost = artwork.host, artworkHosts.contains(where: { artworkHost == $0 || artworkHost.hasSuffix("." + $0) }) else { return false }
        }
        return true
    }
}

private struct PlaybackCommand: Decodable {
    let id: String
    let createdAt: Double
    let mediaId: String?
    let trackIdentifier: String?
    let source: String?
    let tabId: Int?
    let documentID: String?
    let action: String
    let value: Double?
    let nativeSessionID: String?

    func isValid(for snapshot: BridgeSnapshot, at now: Double, nativeSessionID sessionID: String) -> Bool {
        let identity = snapshot.mediaId ?? "\(snapshot.title)\u{1F}\(snapshot.artist)"
        guard !id.isEmpty, id.count <= 128, createdAt.isFinite,
              (-1...3).contains(now - createdAt), snapshot.connected, !snapshot.isAdvertisement,
              mediaId != nil || trackIdentifier != nil,
              mediaId.map({ $0 == snapshot.mediaId }) ?? true,
              trackIdentifier.map({ $0 == identity }) ?? true,
              source.map({ $0 == snapshot.source }) ?? true,
              tabId.map({ $0 == snapshot.tabId }) ?? true,
               documentID.map({ $0 == snapshot.documentID }) ?? true,
               nativeSessionID.map({ $0 == sessionID }) ?? true else { return false }
        switch action {
        case "playPause", "next", "previous": return value == nil
        case "seekOffset": return value.map { $0.isFinite && abs($0) <= 3_600 } ?? false
        case "seekTo": return value.map { $0.isFinite && (0...86_400).contains($0) } ?? false
        default: return false
        }
    }
}

private struct CommandResult: Decodable {
    let type: String
    let id: String
    let tabId: Int
    let documentID: String?
    let ok: Bool
    let delivered: Bool
    let error: String?
}

private struct IssuedCommand {
    let tabId: Int
    let documentID: String?
    let createdAt: Double
}

private struct PausedKeepalive: Decodable {
    let type: String
    let tabId: Int
    let documentID: String
    let sequence: Int
    let publishedAt: Double
}

private struct AcceptedSource {
    let snapshot: BridgeSnapshot
    let receivedUptime: Double
    let sampleAgeAtReceipt: Double
}

private struct NativeYouTubeLyrics: Codable {
    struct Cue: Codable { let text: String; let startMilliseconds: Int; let endMilliseconds: Int }
    let type: String
    let protocolVersion: Int
    let mediaId: String
    let tabId: Int
    let documentID: String
    let sourceSequence: Int
    let capturedAt: Double
    let publishedAt: Double
    let revision: String
    let status: String
    let source: String
    let lines: [Cue]
    let plainLines: [String]?
    let attribution: String?

    func isValid(for snapshot: BridgeSnapshot, minimumSequence: Int, now: Double) -> Bool {
        guard type == "nativeYouTubeLyrics", protocolVersion == 1, snapshot.source == "youtube-music-chrome", snapshot.connected, !snapshot.isAdvertisement,
              mediaId == snapshot.mediaId, !mediaId.isEmpty, mediaId.count <= 128,
              tabId == snapshot.tabId, documentID == snapshot.documentID, !documentID.isEmpty,
              sourceSequence >= minimumSequence, sourceSequence <= snapshot.sequence,
              capturedAt.isFinite, capturedAt > 0, capturedAt <= publishedAt + 1,
              publishedAt.isFinite, (-1..<5).contains(now - publishedAt),
              !revision.isEmpty, revision.count <= 128,
              revision.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).contains($0) }),
              ["timed", "untimed", "unavailable"].contains(status), source == "YouTube Music",
              lines.count <= 1_200, (status == "timed") == !lines.isEmpty,
              attribution.map({ $0.count <= 256 && !$0.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) }) ?? true,
              (plainLines?.count ?? 0) <= 1_200,
              status == "untimed" || (plainLines?.isEmpty ?? true),
              plainLines?.allSatisfy({ $0.count <= 2_000 && !$0.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 || $0.value == 127 }) }) ?? true else { return false }
        var previous = -1
        let limit = snapshot.duration.flatMap { $0 > 0 ? ($0 + 2) * 1_000 : nil } ?? 86_400_000
        for cue in lines {
            guard !cue.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, cue.text.count <= 2_000,
                  !cue.text.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 && $0.value != 10 }),
                  cue.startMilliseconds >= 0, cue.startMilliseconds >= previous,
                  cue.endMilliseconds > cue.startMilliseconds, Double(cue.endMilliseconds) <= min(86_400_000, limit) else { return false }
            previous = cue.startMilliseconds
        }
        return true
    }
}

private func canonicalBrowserLyricsStyle(_ value: String) -> String? {
    let migrated = ["Cutout": "Sunflower", "Neon Sign": "Spider-Verse", "Cinema": "Sharks", "Fisheye":"Visual", "Orbit":"Constellation", "Cascade":"Ribbon", "Ripple":"Ribbon", "Waveform":"Michael Jackson", "Stacked Type":"Punk Rocker", "After Hours":"Naruto", "JJK":"Visual"][value] ?? value
    return ["Simple", "Visual", "Ship", "Fisheye Visual", "Constellation", "Spotlight", "Ribbon", "Divide Ink", "Sunflower", "Spider-Verse", "Sharks", "Punk Rocker", "Michael Jackson", "Blue Lock", "Fullmetal Alchemist", "Naruto", "Haikyuu"].contains(migrated) ? migrated : nil
}

private struct BrowserLyricsPublication: Decodable {
    struct Word: Decodable { let text: String; let start: Double; let end: Double; let timing: String? }
    struct Line: Decodable { let text: String; let start: Double; let end: Double; let words: [Word] }
    let protocolVersion: Int
    let revision: String
    let mode: String
    let mediaId: String?
    let title: String
    let artist: String
    let status: String
    let message: String
    let source: String
    let timing: String
    let sourceWordCount: Int?
    let estimatedWordCount: Int?
    let designIteration: Int?
    let styleRefinement: Int?
    let sceneRefinement: Int?
    let wordArtRefinement: Int?
    let textMode: String?
    let readingOrigin: String?
    let readingStatus: String?
    let timingOffset: Double
    let style: String?
    let createdAt: Double
    let expiresAt: Double
    let lines: [Line]

    func isValid(at now: Double) -> Bool {
        guard protocolVersion == 1, ["default", "macBeats"].contains(mode),
              !revision.isEmpty, revision.count <= 128,
              createdAt.isFinite, expiresAt.isFinite, createdAt <= now + 1,
              expiresAt > now, expiresAt > createdAt, expiresAt - createdAt <= 12, now - createdAt <= 12,
              mediaId.map({ $0.count <= 256 }) ?? true,
              title.count <= 512, artist.count <= 512, message.count <= 512, source.count <= 256,
              style.map({ canonicalBrowserLyricsStyle($0) != nil }) ?? true,
              ["ready", "loading", "unavailable", "waiting"].contains(status),
              ["word", "mixed", "line", "estimated", "untimed", "none"].contains(timing),
              designIteration.map({ (1...5).contains($0) }) ?? true,
              styleRefinement.map({ (1...10).contains($0) }) ?? true,
              sceneRefinement.map({ (1...10).contains($0) }) ?? true,
              wordArtRefinement.map({ (1...10).contains($0) }) ?? true,
              textMode.map({ ["original", "romanized"].contains($0) }) ?? true,
              readingOrigin.map({ ["original", "source", "local"].contains($0) }) ?? true,
              readingStatus.map({ $0.count <= 512 }) ?? true,
              timingOffset.isFinite, abs(timingOffset) <= 600, lines.count <= 1_500,
              status != "ready" || !lines.isEmpty else { return false }
        var previous = -Double.infinity
        for line in lines {
            if timing == "untimed" && (line.start != 0 || line.end != 0 || !line.words.isEmpty) { return false }
            guard line.text.count <= 2_000, line.start.isFinite, line.end.isFinite,
                  line.start >= 0, line.start >= previous, line.end >= line.start,
                  line.end <= 86_400, line.words.count <= 160 else { return false }
            previous = line.start
            var previousWord = -Double.infinity
            for word in line.words {
                guard word.text.count <= 256, word.start.isFinite, word.end.isFinite,
                      word.start >= 0, word.start >= previousWord, word.end >= word.start,
                      word.end <= 86_400, word.timing.map({ ["sourceWord", "estimated"].contains($0) }) ?? true else { return false }
                if timing == "word" && word.timing == "estimated" { return false }
                if ["estimated", "line"].contains(timing) && word.timing == "sourceWord" { return false }
                previousWord = word.start
            }
        }
        if timing == "mixed" {
            let words = lines.flatMap(\.words)
            guard let sourceWordCount, let estimatedWordCount, sourceWordCount > 0, estimatedWordCount > 0,
                  sourceWordCount == words.filter({ $0.timing == "sourceWord" }).count,
                  estimatedWordCount == words.filter({ $0.timing == "estimated" }).count,
                  sourceWordCount + estimatedWordCount == words.count else { return false }
        }
        if timing == "untimed" && !lines.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return false }
        return true
    }
}

private struct BrowserLyricsPreference: Codable {
    let type: String
    let id: String
    let mode: String
    let style: String?
    let textMode: String?
    let createdAt: Double
    let mediaId: String?
    let tabId: Int

    var isValid: Bool {
        type == "lyricsPreference" && !id.isEmpty && id.count <= 128 && tabId >= 0
          && ["default", "macBeats"].contains(mode) && createdAt.isFinite
          && (style.map { canonicalBrowserLyricsStyle($0) != nil } ?? true)
          && (textMode.map { ["original", "romanized"].contains($0) } ?? true)
          && (-1...10).contains(Date().timeIntervalSince1970 - createdAt)
          && (mediaId.map({ $0.count <= 256 }) ?? true)
    }
}

// Chrome's native messaging protocol is a native-endian UInt32 followed by UTF-8 JSON.
let input = FileHandle.standardInput
let output = FileHandle.standardOutput
let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("VerciClone", isDirectory: true)
try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
let destination = support.appendingPathComponent("playback.json")
let commandURL = support.appendingPathComponent("playback-command.json")
let commandResultURL = support.appendingPathComponent("playback-command-result.json")
let browserLyricsURL = support.appendingPathComponent("browser-lyrics.json")
let browserLyricsPreferenceURL = support.appendingPathComponent("browser-lyrics-preference.json")
private let musicSourcePreferenceURL = support.appendingPathComponent("music-source-preference.json")
private let nativeLyricsURL = support.appendingPathComponent("native-youtube-lyrics.json")
private let nativeSessionID = UUID().uuidString
private let sessionsDirectory = support.appendingPathComponent("BridgeSessions", isDirectory: true)
private let sessionURL = sessionsDirectory.appendingPathComponent(nativeSessionID + ".json")
private var lastAcceptedSource: AcceptedSource?
private var trackStartSequence = 0
private var lastConnectionPublicationUptime = -Double.infinity
var acceptedSamples: [String: (sequence: Int, monotonic: Double?, revision: Int?)] = [:]
private var issuedCommands: [String: IssuedCommand] = [:]
private var lastLyricsMarker: String?

private func writeSessionLease(for snapshot: BridgeSnapshot, connected: Bool, publishedAt: Double, receivedAt: Double, receivedUptime: Double) throws {
    try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
    let lease: [String: Any] = ["sessionID": nativeSessionID, "tabId": snapshot.tabId,
        "documentID": snapshot.documentID ?? NSNull(), "sequence": snapshot.sequence, "connected": connected,
        "publishedAt": publishedAt, "receivedAt": receivedAt, "receivedUptime": receivedUptime]
    try JSONSerialization.data(withJSONObject: lease, options: [.sortedKeys]).write(to: sessionURL, options: [.atomic])
    lastConnectionPublicationUptime = connected ? receivedUptime : -.infinity
}

private func clearNativeLyricsForSession() {
    guard let data = try? Data(contentsOf: nativeLyricsURL), data.count <= 65_536,
          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          object["nativeSessionID"] as? String == nativeSessionID else { return }
    try? FileManager.default.removeItem(at: nativeLyricsURL)
}

private func acknowledgeNativeLyrics(_ value: NativeYouTubeLyrics) throws {
    let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
    guard let accepted = lastAcceptedSource,
          value.isValid(for: accepted.snapshot, minimumSequence: trackStartSequence, now: now) else {
        try reply(["ok": false, "error": "invalid-native-lyrics"]); return
    }
    let source = accepted.snapshot
    let wallAge = now - (source.sampledAt ?? source.observedAt)
    let monotonicAge = uptime - accepted.receivedUptime + accepted.sampleAgeAtReceipt
    let fresh = wallAge >= -1 && wallAge < 5 && monotonicAge >= 0 && monotonicAge < 5
    let heldPaused = source.paused && !source.buffering && !source.isAdvertisement
        && wallAge >= -1 && wallAge < 90 && monotonicAge >= 0 && monotonicAge < 90
        && uptime - lastConnectionPublicationUptime >= 0 && uptime - lastConnectionPublicationUptime < 4
    guard fresh || heldPaused else { try reply(["ok": false, "error": "stale-native-lyrics-source"]); return }
    // Encode only the fixed cue contract. No page field can forge a session or
    // alter playback/lease clocks; native receive fields come from this host.
    var object = (try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))) as! [String: Any]
    object["nativeSessionID"] = nativeSessionID
    object["receivedAt"] = now
    object["receivedUptime"] = uptime
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: nativeLyricsURL, options: [.atomic])
    try reply(["ok": true, "nativeLyricsRevision": value.revision, "nativeLyricsStatus": value.status,
               "mediaId": value.mediaId, "tabId": value.tabId, "documentID": value.documentID, "sourceSequence": value.sourceSequence])
}

private func closeSession() {
    guard let source = lastAcceptedSource else { return }
    try? writeSessionLease(for: source.snapshot, connected: false, publishedAt: Date().timeIntervalSince1970,
        receivedAt: Date().timeIntervalSince1970, receivedUptime: ProcessInfo.processInfo.systemUptime)
    // The session tombstone immediately vetoes this data in the app. Do not
    // delete the shared cue file on EOF: a newer native host may now own it.
}

private func acknowledgePausedKeepalive(_ message: PausedKeepalive) throws {
    let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
    guard message.type == "pausedKeepalive", !message.documentID.isEmpty, message.documentID.count <= 128,
          message.publishedAt.isFinite, now - message.publishedAt >= -1, now - message.publishedAt < 5,
          let source = lastAcceptedSource,
          source.snapshot.connected, source.snapshot.paused, !source.snapshot.buffering, !source.snapshot.isAdvertisement,
          source.snapshot.tabId == message.tabId, source.snapshot.documentID == message.documentID,
          source.snapshot.sequence == message.sequence,
          now - (source.snapshot.sampledAt ?? source.snapshot.observedAt) >= -1,
          now - (source.snapshot.sampledAt ?? source.snapshot.observedAt) < 90,
          uptime - source.receivedUptime >= 0,
          uptime - source.receivedUptime + source.sampleAgeAtReceipt < 90 else {
        try reply(["ok": false, "error": "invalid-paused-keepalive"])
        return
    }
    // A lease proves that this native transport is still connected. It never
    // refreshes a page sample, its source/receipt clocks, or its media position.
    try writeSessionLease(for: source.snapshot, connected: true, publishedAt: message.publishedAt,
        receivedAt: now, receivedUptime: uptime)
    var response: [String: Any] = ["ok": true, "pausedKeepaliveAcknowledged": message.sequence]
    if let command = pendingCommand(for: source.snapshot, now: now) { response["command"] = command }
    if let lyrics = browserLyrics() { response["lyricsPublication"] = lyrics }
    try reply(response)
}

// Piggyback publications on the existing heartbeat. The browser uses its own
// media element for frame-level timing; full timelines only cross when changed
// or renewed by the app's two-second keepalive.
private func browserLyrics(force: Bool = false) -> [String: Any]? {
    guard let snapshot = lastAcceptedSource?.snapshot, snapshot.source == "youtube-music-chrome", snapshot.connected, !snapshot.isAdvertisement,
          let data = try? Data(contentsOf: browserLyricsURL), data.count <= 500_000,
          let value = try? JSONDecoder().decode(BrowserLyricsPublication.self, from: data),
          value.isValid(at: Date().timeIntervalSince1970),
          value.mediaId == nil || value.mediaId == snapshot.mediaId,
          value.status != "ready" || value.mediaId == snapshot.mediaId else { return nil }
    let marker = "\(value.revision)|\(value.expiresAt)"
    guard force || marker != lastLyricsMarker,
          var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    if let style = value.style { object["style"] = canonicalBrowserLyricsStyle(style) }
    lastLyricsMarker = marker
    return object
}

private func pendingCommand(for snapshot: BridgeSnapshot, now: Double) -> [String: Any]? {
    guard let data = try? Data(contentsOf: commandURL), data.count <= 4_096,
          let command = try? JSONDecoder().decode(PlaybackCommand.self, from: data), command.isValid(for: snapshot, at: now, nativeSessionID: nativeSessionID),
          var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    issuedCommands = issuedCommands.filter { now - $0.value.createdAt < 10 }
    issuedCommands[command.id] = IssuedCommand(tabId: snapshot.tabId, documentID: snapshot.documentID, createdAt: command.createdAt)
    object["tabId"] = snapshot.tabId
    object["documentID"] = snapshot.documentID ?? NSNull()
    return object
}

private func acknowledgeCommand(_ result: CommandResult) throws {
    guard let issued = issuedCommands[result.id], result.tabId == issued.tabId,
          issued.documentID == result.documentID else {
        try reply(["ok": false, "error": "unknown-command-result"])
        return
    }
    // Failed delivery leaves the pending command available for retry until its
    // three-second deadline. Only an acknowledgment from the page consumes it.
    if result.delivered {
        if let data = try? Data(contentsOf: commandURL),
           let current = try? JSONDecoder().decode(PlaybackCommand.self, from: data), current.id == result.id {
            try? FileManager.default.removeItem(at: commandURL)
        }
        issuedCommands.removeValue(forKey: result.id)
    }
    var value: [String: Any] = ["id": result.id, "ok": result.ok, "delivered": result.delivered,
                                "receivedAt": Date().timeIntervalSince1970]
    if let error = result.error { value["error"] = String(error.prefix(256)) }
    try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]).write(to: commandResultURL, options: [.atomic])
    try reply(["ok": true, "commandAcknowledged": result.id])
}

func readExactly(_ count: Int) throws -> Data? {
    var result = Data()
    while result.count < count {
        guard let chunk = try input.read(upToCount: count - result.count), !chunk.isEmpty else {
            if result.isEmpty { return nil }
            throw BridgeError.truncatedMessage
        }
        result.append(chunk)
    }
    return result
}

private func playbackPreference() -> [String: String] {
    guard let data = try? Data(contentsOf: musicSourcePreferenceURL), data.count <= 4_096,
          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let preferred = object["preferredService"] as? String,
          ["automatic", "youtubeMusic", "spotify", "spotify-app", "spotify-chrome", "appleMusic", "apple-music-app", "apple-music-chrome"].contains(preferred) else { return ["preferredService": "automatic"] }
    return ["preferredService": preferred]
}

func reply(_ object: [String: Any]) throws {
    var response = object
    response["playbackPreference"] = playbackPreference()
    let data = try JSONSerialization.data(withJSONObject: response, options: [.sortedKeys])
    var length = UInt32(data.count)
    try output.write(contentsOf: withUnsafeBytes(of: &length) { Data($0) })
    try output.write(contentsOf: data)
}

// Bound Foundation's autoreleased JSON/Data/FileHandle temporaries to one frame.
// Retained transport state remains outside the pool and survives until EOF.
private func processNextMessage() throws -> Bool {
    guard let prefix = try readExactly(4) else { return false }
    let length = prefix.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
    guard length > 0, length <= 65_536 else { throw BridgeError.invalidMessageSize }
    guard let data = try readExactly(Int(length)) else { throw BridgeError.truncatedMessage }
    if let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], request["type"] as? String == "nativeYouTubeLyrics" {
        if let value = try? JSONDecoder().decode(NativeYouTubeLyrics.self, from: data) { try acknowledgeNativeLyrics(value) }
        else { try reply(["ok": false, "error": "invalid-native-lyrics"]) }
        return true
    }
    if let preference = try? JSONDecoder().decode(BrowserLyricsPreference.self, from: data), preference.isValid {
        var normalized = (try JSONSerialization.jsonObject(with: JSONEncoder().encode(preference))) as! [String: Any]
        if let style = preference.style { normalized["style"] = canonicalBrowserLyricsStyle(style) }
        try JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys]).write(to: browserLyricsPreferenceURL, options: [.atomic])
        var response: [String: Any] = ["ok": true, "lyricsPreferenceAcknowledged": preference.id]
        if let lyrics = browserLyrics(force: true) { response["lyricsPublication"] = lyrics }
        try reply(response)
        return true
    }
    if let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], request["type"] as? String == "lyricsStatus" {
        var response: [String: Any] = ["ok": true]
        if let lyrics = browserLyrics(force: true) { response["lyricsPublication"] = lyrics }
        try reply(response)
        return true
    }
    if let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], request["type"] as? String == "pausedKeepalive" {
        if let keepalive = try? JSONDecoder().decode(PausedKeepalive.self, from: data) {
            try acknowledgePausedKeepalive(keepalive)
        } else { try reply(["ok": false, "error": "invalid-paused-keepalive"]) }
        return true
    }
    if let result = try? JSONDecoder().decode(CommandResult.self, from: data), result.type == "commandResult" {
        try acknowledgeCommand(result)
        return true
    }
    guard let decoded = try? JSONDecoder().decode(BridgeSnapshot.self, from: data), decoded.isValid,
          var message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        try reply(["ok": false, "error": "invalid-playback-snapshot"])
        return true
    }
    let receivedAt = Date().timeIntervalSince1970
    let age = receivedAt - (decoded.sampledAt ?? decoded.observedAt)
    guard age <= 5, age >= -1 else {
        try reply(["ok": false, "error": "stale-playback-snapshot"])
        return true
    }
    if let documentID = decoded.documentID {
        let key = "\(decoded.tabId)|\(documentID)"
        if let previous = acceptedSamples[key] {
            let disconnect = !decoded.connected && decoded.event == "disconnected" && decoded.sequence == previous.sequence
            guard (decoded.sequence > previous.sequence || disconnect),
                  !(decoded.sampleMonotonic != nil && previous.monotonic != nil && decoded.sampleMonotonic! < previous.monotonic!),
                  !(decoded.clockRevision != nil && previous.revision != nil && decoded.clockRevision! < previous.revision!) else {
                try reply(["ok": false, "error": "out-of-order-playback-snapshot"])
                return true
            }
        }
        if acceptedSamples.count > 128 { acceptedSamples.removeAll(keepingCapacity: true) }
        acceptedSamples[key] = (decoded.sequence, decoded.sampleMonotonic, decoded.clockRevision)
    }
    for key in Array(message.keys) where key.lowercased().contains("lease") || key.lowercased().hasPrefix("pausedkeepalive") || key == "nativeConnectionClosed" {
        message.removeValue(forKey: key)
    }
    let receivedUptime = ProcessInfo.processInfo.systemUptime
    let old = lastAcceptedSource?.snapshot
    if old?.source != decoded.source || old?.mediaId != decoded.mediaId || old?.tabId != decoded.tabId || old?.documentID != decoded.documentID
        || old?.isAdvertisement != decoded.isAdvertisement || !decoded.connected {
        trackStartSequence = decoded.sequence
        lastLyricsMarker = nil
        clearNativeLyricsForSession()
    }
    message["nativeSessionID"] = nativeSessionID
    message["receivedAt"] = receivedAt
    message["receivedUptime"] = receivedUptime
    message["sampleAgeAtReceipt"] = max(0, age)
    lastAcceptedSource = AcceptedSource(snapshot: decoded, receivedUptime: receivedUptime, sampleAgeAtReceipt: max(0, age))
    let snapshot = try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])
    try snapshot.write(to: destination, options: [.atomic])
    try writeSessionLease(for: decoded, connected: decoded.connected, publishedAt: receivedAt,
        receivedAt: receivedAt, receivedUptime: receivedUptime)
    var response: [String: Any] = ["ok": true, "sequence": message["sequence"] ?? 0]
    if let command = pendingCommand(for: decoded, now: receivedAt) { response["command"] = command }
    if let lyrics = browserLyrics() { response["lyricsPublication"] = lyrics }
    try reply(response)
    return true
}

do {
    defer { closeSession() }
    while try autoreleasepool(invoking: processNextMessage) {}
} catch {
    FileHandle.standardError.write(Data("Verci bridge: \(error.localizedDescription)\n".utf8))
    exit(1)
}
