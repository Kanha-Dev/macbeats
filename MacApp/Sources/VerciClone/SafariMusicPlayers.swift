import AppKit
import Carbon

struct SafariMusicPlayerStatus: Sendable, Equatable {
    var isInstalled = false
    var isRunning = false
    var access: NativeMusicAccess = .unavailable
    var isResponding = false
    var needsJavaScript = false
    var message = "Open Safari to connect"
    var isConnected: Bool { isRunning && access == .allowed && isResponding && !needsJavaScript }
    var needsAccess: Bool { isRunning && (access == .needsPermission || access == .denied) }
}

struct SafariMusicTab: Sendable, Equatable {
    let windowID: Int
    let index: Int
    let url: String
    var id: Int { windowID * 1_024 + index }
    static func source(for value: String) -> String? {
        guard let url = URL(string: value), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        switch url.host {
        case "music.youtube.com": return "youtube-music-safari"
        case "open.spotify.com": return "spotify-safari"
        case "music.apple.com": return "apple-music-safari"
        default: return nil
        }
    }
}

enum SafariMusicError: LocalizedError {
    case unavailable, permission, javascriptDisabled, stale, invalid, event(Int32, String)
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Open Safari first"
        case .permission: return "Allow Safari access in Mac Beats Setup"
        case .javascriptDisabled: return "In Safari Settings → Advanced, show developer features; then Developer → Allow JavaScript from Apple Events"
        case .stale: return "The Safari tab or song changed; try again"
        case .invalid: return "No current, controllable music clock in this Safari tab"
        case .event(let code, let message): return message.isEmpty ? "Safari did not respond (\(code))" : message
        }
    }
}

/// Injected in fixtures. Production uses only PID-addressed public Safari events;
/// it never opens Safari, changes its tabs, or requests consent while polling.
protocol SafariMusicPlayerBackend: AnyObject {
    func isInstalled() -> Bool
    func process() -> NativePlayerProcess?
    func access(process: NativePlayerProcess, request: Bool) -> NativeMusicAccess
    func tabs(process: NativePlayerProcess) throws -> [SafariMusicTab]
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess) throws -> String
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess, timeout: TimeInterval) throws -> String
}
extension SafariMusicPlayerBackend {
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess, timeout: TimeInterval) throws -> String { try evaluate(script, tab: tab, process: process) }
}

private struct SafariMusicAdmission {
    var snapshot: ChromePlaybackSnapshot
    let tab: SafariMusicTab
    let process: NativePlayerProcess
    var started: Double?
}

/// All AppleEvents, JSON and file loading stay on the adapter's serial worker.
final class SafariMusicPlayerEngine: @unchecked Sendable {
    private let backend: SafariMusicPlayerBackend
    private let scripts: [String: String]
    private let clock: () -> (wall: Double, uptime: Double)
    private var processIdentity: NativePlayerProcess?
    private var session = UUID().uuidString
    private var admissions: [Int: SafariMusicAdmission] = [:]
    private(set) var nativeLyrics: [String: Data] = [:]
    private(set) var preferences: [Data] = []
    var publication: Data?
    var selected: ChromePlaybackSnapshot?

    init(backend: SafariMusicPlayerBackend, scripts: [String: String],
         clock: @escaping () -> (wall: Double, uptime: Double) = { (Date().timeIntervalSince1970, ProcessInfo.processInfo.systemUptime) }) {
        self.backend = backend; self.scripts = scripts; self.clock = clock
    }

    func requestAccess() -> NativeMusicAccess {
        guard let process = backend.process() else { return .unavailable }
        return backend.access(process: process, request: true)
    }

    func clear() { admissions.removeAll(); nativeLyrics.removeAll(); preferences.removeAll(); processIdentity = nil; session = UUID().uuidString; selected = nil }

    func poll() -> ([ChromePlaybackSnapshot], SafariMusicPlayerStatus) {
        var status = SafariMusicPlayerStatus(); status.isInstalled = backend.isInstalled()
        guard let process = backend.process() else { clear(); return ([], status) }
        status.isInstalled = true; status.isRunning = true
        if processIdentity != process { clear(); processIdentity = process }
        status.access = backend.access(process: process, request: false)
        guard status.access == .allowed else {
            admissions.removeAll(); nativeLyrics.removeAll()
            status.message = status.access == .denied ? "Safari Automation access is denied" : "Allow Safari access in Setup"
            return ([], status)
        }
        var next: [Int: SafariMusicAdmission] = [:]
        do {
            let tabs = try backend.tabs(process: process).filter { SafariMusicTab.source(for: $0.url) != nil }.prefix(12)
            for tab in tabs {
                guard (1...Int(Int32.max)).contains(tab.windowID), (1...64).contains(tab.index) else { continue }
                var raw = try backend.evaluate(SafariPageBridge.read(publication: publication, expectedURL: tab.url), tab: tab, process: process)
                if raw == "macbeats-safari-install" {
                    guard let bootstrap = SafariPageBridge.install(for: tab.url, scripts: scripts) else { continue }
                    _ = try backend.evaluate(bootstrap, tab: tab, process: process)
                    raw = try backend.evaluate(SafariPageBridge.read(publication: publication, expectedURL: tab.url), tab: tab, process: process)
                }
                guard backend.process() == process else { throw SafariMusicError.stale }
                guard raw.utf8.count <= 220_000,
                      let data = raw.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let page = object["snapshot"] as? [String: Any], let snapshot = admit(page, tab: tab) else { continue }
                let previous = admissions[tab.id].flatMap { $0.snapshot.documentID == snapshot.documentID && $0.snapshot.source == snapshot.source ? $0 : nil }
                    ?? admissions.values.first { $0.snapshot.documentID == snapshot.documentID && $0.snapshot.source == snapshot.source }
                let sameDocument = previous?.snapshot.documentID == snapshot.documentID
                let same = sameDocument && previous?.snapshot.mediaId == snapshot.mediaId
                if let previous, same, snapshot.sequence <= previous.snapshot.sequence {
                    if snapshot.sequence == previous.snapshot.sequence {
                        if previous.tab.id == tab.id { next[tab.id] = previous }
                        else { var moved = snapshot; moved.playbackStartedAt = previous.started; next[tab.id] = SafariMusicAdmission(snapshot: moved, tab: tab, process: process, started: previous.started) }
                        collectNativeLyrics(object["nativeLyrics"], for: next[tab.id]!.snapshot)
                        collectPreferences(object["preferences"], for: next[tab.id]!.snapshot)
                    }
                    continue
                }
                // Natural queue advances do not become a new user playback run
                // and must not steal Automatic selection from another service.
                var started = sameDocument ? previous?.started : nil
                if !snapshot.paused && !snapshot.buffering && !snapshot.isAdvertisement && (started == nil || previous?.snapshot.paused == true) {
                    started = snapshot.sampledAt ?? snapshot.observedAt
                }
                var admitted = snapshot; admitted.playbackStartedAt = started
                next[tab.id] = SafariMusicAdmission(snapshot: admitted, tab: tab, process: process, started: started)
                collectNativeLyrics(object["nativeLyrics"], for: admitted)
                collectPreferences(object["preferences"], for: admitted)
            }
            admissions = next
            let validKeys = Set(next.values.compactMap { $0.snapshot.documentID })
            nativeLyrics = nativeLyrics.filter { validKeys.contains($0.key) }
            status.isResponding = true
            let snapshots = next.values.map(\.snapshot).sorted { $0.tabId < $1.tabId }
            status.message = snapshots.isEmpty ? (tabs.isEmpty ? "Open a YouTube Music, Spotify or Apple Music tab in Safari" : "No readable music clock yet. If music is already playing, refresh its Safari tab once.") : snapshots.contains { !$0.paused && !$0.buffering } ? "Connected · playing" : "Connected · paused"
            return (snapshots, status)
        } catch {
            admissions.removeAll(); nativeLyrics.removeAll()
            if case SafariMusicError.javascriptDisabled = error { status.needsJavaScript = true }
            if case SafariMusicError.permission = error { status.access = .denied }
            status.message = error.localizedDescription
            return ([], status)
        }
    }

    func takePreferences() -> [Data] { let result = preferences; preferences.removeAll(keepingCapacity: true); return result }

    private func admit(_ input: [String: Any], tab: SafariMusicTab) -> ChromePlaybackSnapshot? {
        let now = clock()
        guard let source = SafariMusicTab.source(for: tab.url),
              let pageURL = input["pageURL"] as? String, SafariMusicTab.source(for: pageURL) == source,
              let title = input["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, Self.metadataText(title),
              let artist = input["artist"] as? String, Self.metadataText(artist),
              let mediaID = input["mediaId"] as? String, !mediaID.isEmpty, mediaID.count <= 256,
              let document = input["documentID"] as? String, !document.isEmpty, document.count <= 128,
              let sequence = input["sequence"] as? Int, sequence > 0,
              let duration = input["duration"] as? Double, duration.isFinite, duration > 0, duration <= 86_400,
              let position = input["position"] as? Double, position.isFinite, position >= 0, position <= 86_400,
              let rate = input["playbackRate"] as? Double, rate.isFinite, (0.1...16).contains(rate),
              let sampled = input["sampledAt"] as? Double, sampled.isFinite, (-1..<4).contains(now.wall - sampled),
              let monotonic = input["sampleMonotonic"] as? Double, monotonic.isFinite, monotonic >= 0,
              let revision = input["clockRevision"] as? Int, revision >= 0,
              input["paused"] is Bool, input["buffering"] is Bool, input["isAdvertisement"] is Bool,
              input["connected"] as? Bool == true else { return nil }
        let identityPattern = source == "youtube-music-safari" ? "^[A-Za-z0-9_-]{1,128}$" : source == "spotify-safari" ? "^spotify:(?:track:[A-Za-z0-9]{1,64}|metadata:[a-f0-9]{8})$" : "^apple-music:(?:song:[0-9]{1,32}|metadata:[a-f0-9]{8})$"
        guard mediaID.range(of: identityPattern, options: .regularExpression) != nil else { return nil }
        if let prior = admissions.values.first(where: { $0.snapshot.documentID == document && $0.snapshot.source == source })?.snapshot,
           sequence < prior.sequence || (sequence == prior.sequence && mediaID != prior.mediaId)
            || monotonic < (prior.sampleMonotonic ?? 0) || revision < (prior.clockRevision ?? 0) { return nil }
        var object = input
        for key in Array(object.keys) where key.lowercased().contains("lease") || key == "nativeConnectionClosed" { object.removeValue(forKey: key) }
        object["protocolVersion"] = 1; object["source"] = source; object["tabId"] = tab.id
        object["nativeSessionID"] = session; object["receivedAt"] = now.wall; object["receivedUptime"] = now.uptime
        object["sampleAgeAtReceipt"] = max(0, now.wall - sampled); object["observedAt"] = sampled
        if let album = object["album"] as? String, !Self.metadataText(album) { object["album"] = NSNull() }
        if let artwork = object["artworkURL"] as? String {
            let hosts = source == "spotify-safari" ? ["scdn.co", "spotifycdn.com", "spotifycdn.net"] : source == "apple-music-safari" ? ["mzstatic.com", "apple.com"] : ["googleusercontent.com", "ytimg.com", "ggpht.com"]
            guard let image = URL(string: artwork), image.scheme == "https", let host = image.host, image.user == nil, image.password == nil,
                  image.port == nil || image.port == 443, artwork.utf8.count <= 2_048,
                  hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { object["artworkURL"] = NSNull(); return decode(object) }
        }
        return decode(object)
    }

    private static func metadataText(_ value: String) -> Bool { value.count <= 512 && value.utf8.count <= 4_096 && !value.unicodeScalars.contains { $0.value < 32 || $0.value == 127 } }
    private func decode(_ object: [String: Any]) -> ChromePlaybackSnapshot? {
        return (try? JSONSerialization.data(withJSONObject: object)).flatMap { try? JSONDecoder().decode(ChromePlaybackSnapshot.self, from: $0) }
    }

    func send(action: String, snapshot: ChromePlaybackSnapshot, position: Double?) throws {
        guard ["playPause", "next", "previous", "seekTo", "seekOffset"].contains(action),
              !["seekTo", "seekOffset"].contains(action) || (position?.isFinite == true && abs(position!) <= (action == "seekOffset" ? 3_600 : 86_400)),
              action != "seekTo" || (position ?? -1) >= 0 else { throw SafariMusicError.invalid }
        let now = clock()
        guard snapshot.isFresh(at: Date(timeIntervalSince1970: now.wall), uptime: now.uptime), !snapshot.isAdvertisement,
              snapshot.nativeSessionID == session, let entry = admissions[snapshot.tabId], entry.snapshot.documentID == snapshot.documentID,
              entry.snapshot.mediaId == snapshot.mediaId, backend.process() == entry.process,
              backend.access(process: entry.process, request: false) == .allowed else { throw SafariMusicError.stale }
        let id = UUID().uuidString
        var command: [String: Any] = ["id": id, "action": action, "createdAt": now.wall,
            "mediaId": snapshot.mediaId as Any, "trackIdentifier": snapshot.trackIdentifier]
        if let position { command["value"] = position }
        let script = SafariPageBridge.command(command, document: snapshot.documentID!, source: snapshot.source)
        guard try backend.evaluate(script, tab: entry.tab, process: entry.process) == "queued" else { throw SafariMusicError.stale }
        let deadline = ProcessInfo.processInfo.systemUptime + 1.4
        while ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: min(0.025, max(0, deadline - ProcessInfo.processInfo.systemUptime)))
            guard backend.process() == entry.process else { throw SafariMusicError.stale }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { break }
            let response = try backend.evaluate(SafariPageBridge.commandResult(id: id), tab: entry.tab, process: entry.process, timeout: remaining)
            if response == "pending" { continue }
            guard let data = response.data(using: .utf8), let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  result["id"] as? String == id, result["ok"] as? Bool == true else { throw SafariMusicError.invalid }
            return
        }
        throw SafariMusicError.event(-1712, "Safari did not confirm the playback control")
    }

    private func collectNativeLyrics(_ value: Any?, for snapshot: ChromePlaybackSnapshot) {
        guard snapshot.source == "youtube-music-safari", !snapshot.isAdvertisement, let doc = snapshot.documentID,
              var record = value as? [String: Any], record["mediaId"] as? String == snapshot.mediaId,
              record["documentID"] as? String == doc, let sequence = record["sourceSequence"] as? Int,
              sequence >= 0, sequence <= snapshot.sequence, record["protocolVersion"] as? Int == 1,
              record["source"] as? String == "YouTube Music", let status = record["status"] as? String,
              ["timed", "untimed", "unavailable"].contains(status), let revision = record["revision"] as? String,
              !revision.isEmpty, revision.count <= 128, revision.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-")).contains($0) }),
              let captured = record["capturedAt"] as? Double, captured.isFinite, captured > 0, captured <= clock().wall + 1,
              let lines = record["lines"] as? [[String: Any]], lines.count <= 1_200,
              (status == "timed") == !lines.isEmpty else { return }
        var previous = -1
        let durationLimit = min(86_400_000, Int(((snapshot.duration ?? 86_400) + 2) * 1_000))
        for cue in lines {
            guard let text = cue["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 2_000,
                  let start = cue["startMilliseconds"] as? Int, let end = cue["endMilliseconds"] as? Int,
                  start >= 0, start >= previous, end > start, end <= durationLimit else { return }
            previous = start
        }
        if let plain = record["plainLines"] as? [String] {
            guard plain.count <= 1_200, (status == "untimed" || plain.isEmpty), plain.allSatisfy({ $0.count <= 2_000 && !$0.unicodeScalars.contains { $0.value < 32 && $0.value != 9 || $0.value == 127 } }) else { return }
        } else if record["plainLines"] != nil { return }
        if let attribution = record["attribution"] as? String, !Self.metadataText(attribution) || attribution.count > 256 { return }
        if let data = nativeLyrics[doc], let previous = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           previous["revision"] as? String == revision, previous["mediaId"] as? String == snapshot.mediaId,
           previous["tabId"] as? Int == snapshot.tabId { return }
        let now = clock()
        record["tabId"] = snapshot.tabId; record["nativeSessionID"] = session
        record["publishedAt"] = now.wall; record["receivedAt"] = now.wall; record["receivedUptime"] = now.uptime
        guard let data = try? JSONSerialization.data(withJSONObject: record), data.count <= 65_536 else { return }
        nativeLyrics[doc] = data
    }

    private func collectPreferences(_ value: Any?, for snapshot: ChromePlaybackSnapshot) {
        guard snapshot.source == "youtube-music-safari", !snapshot.isAdvertisement, let list = value as? [[String: Any]] else { return }
        for var item in list.prefix(8) {
            guard let mode = item["mode"] as? String, ["default", "macBeats"].contains(mode),
                  let requestedAt = item["createdAt"] as? Double, requestedAt.isFinite,
                  (-1..<4).contains(clock().wall - requestedAt),
                  item["style"].map({ SafariPageBridge.styles.contains($0 as? String ?? "") }) ?? true,
                  item["textMode"].map({ ["original", "romanized"].contains($0 as? String ?? "") }) ?? true else { continue }
            item["id"] = UUID().uuidString
            item["mediaId"] = snapshot.mediaId; item["tabId"] = snapshot.tabId
            if let data = try? JSONSerialization.data(withJSONObject: item), data.count <= 2_048 {
                preferences.append(data); if preferences.count > 32 { preferences.removeFirst(preferences.count - 32) }
            }
        }
    }
}

enum SafariPageBridge {
    static let styles: Set<String> = ["Simple", "Ship", "Fisheye Visual", "Visual", "Constellation", "Spotlight", "Ribbon", "Divide Ink", "Sharks", "Michael Jackson", "Sunflower", "Spider-Verse", "Punk Rocker", "Haikyuu", "Blue Lock", "Naruto", "Fullmetal Alchemist"]
    private static func json(_ value: Any) -> String { String(data: try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]), encoding: .utf8)! }
    static func install(for url: String, scripts: [String: String]) -> String? {
        guard let source = SafariMusicTab.source(for: url), let probe = scripts[source == "youtube-music-safari" ? "probe.js" : "web-probe.js"] else { return nil }
        let youtube = source == "youtube-music-safari"
        let runtime = """
        (()=>{if(!['https://music.youtube.com','https://open.spotify.com','https://music.apple.com'].includes(location.origin))return 'invalid';
        if(window.__macBeatsSafariBridgeV1)return 'installed';
        const results=new Map();const b={snapshot:null,nativeLyrics:null,preferences:[],publication:null,hostBeat:Date.now()/1000,results};
        b.transport={sendMessage:async m=>{
          if(Date.now()/1000-b.hostBeat>=4||Date.now()/1000-b.hostBeat< -1)return {ok:false,error:'Open Mac Beats to reconnect Safari',publication:null};
          if(m?.type==='lyricsStatus')return {ok:true,publication:b.publication};
          if(m?.type==='lyricsPreference'){if(b.preferences.length>=32)return {ok:false,error:'Mac Beats is busy; try again'};b.preferences.push({mode:m.mode,style:m.style,textMode:m.textMode,createdAt:Date.now()/1000});return {ok:true};}return {ok:false};}};
        b.publish=p=>{if(p&&p.expiresAt>Date.now()/1000&&p.mediaId===b.snapshot?.mediaId){b.publication=p;globalThis.macBeatsLyricsPanel?.updatePublication(p);}};
        window.addEventListener('message',e=>{if(e.source!==window||e.origin!==location.origin||e.data?.channel!=='verciclone-playback-v1')return;
          if(e.data.snapshot){b.snapshot=e.data.snapshot;globalThis.macBeatsLyricsPanel?.updatePlayback(e.data.snapshot);}if(e.data.nativeLyrics)b.nativeLyrics=e.data.nativeLyrics;
          if(e.data.commandResult){results.set(e.data.commandResult.id,e.data.commandResult);if(results.size>32)results.delete(results.keys().next().value);}});
        window.__macBeatsSafariBridgeV1=b;globalThis.macBeatsSafariTransport=b.transport;return 'installed';})();
        """
        let origin = "https://" + URL(string: url)!.host!
        var result = "(()=>{if(location.origin!==\(json(origin)))return 'invalid';if(window.__macBeatsSafariBridgeV1)return 'installed';\n" + runtime
        if let controls = scripts["page-controls.js"] { result += "\n" + controls }
        if youtube, let lyrics = scripts["native-lyrics.js"] { result += "\n" + lyrics }
        result += "\n" + probe
        if youtube, let protocolScript = scripts["lyrics-protocol.js"], let panel = scripts["lyrics-panel.js"] {
            result += "\n" + protocolScript + "\n" + panel
        }
        result += "\nreturn 'installed';})()"
        return result
    }
    static func read(publication: Data?, expectedURL: String? = nil) -> String {
        let value: String
        if let publication, publication.count <= 500_000, (try? JSONSerialization.jsonObject(with: publication)) != nil { value = String(data: publication, encoding: .utf8) ?? "null" }
        else { value = "null" }
        let originGuard = expectedURL.flatMap { URL(string: $0)?.host }.map { "location.origin!==\(json("https://" + $0))" } ?? "!['https://music.youtube.com','https://open.spotify.com','https://music.apple.com'].includes(location.origin)"
        return "(()=>{if(\(originGuard))return 'invalid';const b=window.__macBeatsSafariBridgeV1;if(!b)return 'macbeats-safari-install';b.hostBeat=Date.now()/1000;b.publish(\(value));return JSON.stringify({snapshot:b.snapshot,nativeLyrics:b.nativeLyrics,preferences:b.preferences.splice(0,8)});})()"
    }
    static func command(_ command: [String: Any], document: String, source: String) -> String {
        let host = source == "youtube-music-safari" ? "music.youtube.com" : source == "spotify-safari" ? "open.spotify.com" : "music.apple.com"
        return "(()=>{const b=window.__macBeatsSafariBridgeV1,c=\(json(command));if(location.origin!==\(json("https://" + host))||!b||b.snapshot?.documentID!==\(json(document))||b.snapshot?.mediaId!==c.mediaId||b.snapshot?.isAdvertisement)return 'stale';window.postMessage({channel:'verciclone-command-v1',command:c},location.origin);return 'queued';})()"
    }
    static func commandResult(id: String) -> String { "(()=>{const b=window.__macBeatsSafariBridgeV1,r=b?.results.get(\(json(id)));if(!r)return 'pending';b.results.delete(\(json(id)));return JSON.stringify(r);})()" }
}

private final class SafariMusicWorkGate: @unchecked Sendable {
    private let lock = NSLock(); private var generation = 0
    func advance() { lock.lock(); generation &+= 1; lock.unlock() }
    var token: Int { lock.lock(); defer { lock.unlock() }; return generation }
    func accepts(_ token: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return token == generation }
}

@MainActor final class SafariMusicPlayers {
    private(set) var snapshots: [ChromePlaybackSnapshot] = []
    private(set) var status = SafariMusicPlayerStatus()
    private var nativeRecords: [String: Data] = [:]
    private var preferenceRequests: [Data] = []
    private let worker = DispatchQueue(label: "local.macbeats.safari-players", qos: .userInitiated)
    private let engine: SafariMusicPlayerEngine
    private let gate = SafariMusicWorkGate()
    let nativeLyricsURL: URL
    let preferenceURL: URL
    private let publicationURL: URL
    private var selectedIdentity = ""
    private var timer: Timer?; private var inFlight = false; private var generation = 0
    private var running = false
    init(backend: SafariMusicPlayerBackend? = nil, scripts: [String: String]? = nil,
         supportDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/VerciClone", isDirectory: true),
         resourceDirectory: URL? = nil) {
        nativeLyricsURL = supportDirectory.appendingPathComponent("native-youtube-lyrics-safari.json")
        preferenceURL = supportDirectory.appendingPathComponent("browser-lyrics-preference-safari.json")
        publicationURL = supportDirectory.appendingPathComponent("browser-lyrics.json")
        let resources = scripts ?? Self.packagedScripts(at: resourceDirectory)
        engine = SafariMusicPlayerEngine(backend: backend ?? SafariAppleEventBackend(), scripts: resources)
    }
    private static func packagedScripts(at directory: URL?) -> [String: String] {
        let base = directory ?? Bundle.main.resourceURL?.appendingPathComponent("ChromeExtension", isDirectory: true)
        var files: [String: String] = [:]
        for name in ["page-controls.js", "probe.js", "web-probe.js", "native-lyrics.js", "lyrics-protocol.js", "lyrics-panel.js"] {
            if let url = base?.appendingPathComponent(name), let data = try? Data(contentsOf: url), data.count <= 2_000_000,
               let script = String(data: data, encoding: .utf8) { files[name] = script }
        }
        return files
    }
    func start() {
        guard timer == nil else { return }; running = true; generation &+= 1; gate.advance(); poll()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }
    func stop() {
        running = false; timer?.invalidate(); timer = nil; generation &+= 1; gate.advance(); snapshots = []; nativeRecords = [:]; preferenceRequests = []
        worker.async { [engine, nativeLyricsURL] in engine.clear(); engine.publication = nil; try? FileManager.default.removeItem(at: nativeLyricsURL) }
    }
    func requestAccess() {
        let token = gate.token
        worker.async { [engine, gate, weak self] in
            guard gate.accepts(token) else { return }; _ = engine.requestAccess()
            DispatchQueue.main.async { self?.poll() }
        }
    }
    func nativeLyricsData(for snapshot: ChromePlaybackSnapshot) -> Data? {
        guard snapshot.source == "youtube-music-safari", snapshots.contains(where: { $0.nativeSessionID == snapshot.nativeSessionID && $0.documentID == snapshot.documentID && $0.mediaId == snapshot.mediaId }), let document = snapshot.documentID else { return nil }
        return nativeRecords[document]
    }
    func takeBrowserLyricsPreferences() -> [Data] { let result = preferenceRequests; preferenceRequests.removeAll(keepingCapacity: true); return result }
    func select(_ snapshot: ChromePlaybackSnapshot?) {
        let valid = snapshot.flatMap { $0.source == "youtube-music-safari" ? $0 : nil }
        let key = valid.map { "\($0.nativeSessionID ?? "")|\($0.tabId)|\($0.documentID ?? "")|\($0.mediaId ?? "")" } ?? ""
        guard key != selectedIdentity else { return }; selectedIdentity = key
        worker.async { [engine, nativeLyricsURL] in
            engine.selected = valid
            if let valid, let document = valid.documentID, let data = engine.nativeLyrics[document] {
                Self.writeChanged(data, at: nativeLyricsURL)
            } else { try? FileManager.default.removeItem(at: nativeLyricsURL) }
        }
    }
    func send(action: String, snapshot: ChromePlaybackSnapshot, position: Double? = nil,
              completion: @escaping @MainActor (Result<Void, Error>) -> Void) {
        let token = gate.token
        worker.async { [engine, gate, weak self] in
            let result = Result { guard gate.accepts(token) else { throw SafariMusicError.stale }; try engine.send(action: action, snapshot: snapshot, position: position) }
            DispatchQueue.main.async { completion(result); self?.poll() }
        }
    }
    private func poll() {
        guard running, !inFlight else { return }; inFlight = true; let current = generation
        let token = gate.token
        worker.async { [engine, gate, publicationURL, nativeLyricsURL, preferenceURL, weak self] in
            guard gate.accepts(token) else { DispatchQueue.main.async { self?.inFlight = false }; return }
            if let attributes = try? FileManager.default.attributesOfItem(atPath: publicationURL.path), let size = attributes[.size] as? NSNumber, size.intValue <= 450_000 {
                engine.publication = try? Data(contentsOf: publicationURL)
            } else { engine.publication = nil }
            let value = engine.poll(); let records = engine.nativeLyrics; let preferences = engine.takePreferences()
            if let selected = engine.selected, let document = selected.documentID,
               value.0.contains(where: { $0.nativeSessionID == selected.nativeSessionID && $0.tabId == selected.tabId && $0.documentID == document && $0.mediaId == selected.mediaId }), let data = records[document] {
                Self.writeChanged(data, at: nativeLyricsURL)
            } else { try? FileManager.default.removeItem(at: nativeLyricsURL) }
            if let data = preferences.last { Self.writeChanged(data, at: preferenceURL) }
            DispatchQueue.main.async {
                guard let self else { return }; self.inFlight = false; guard self.generation == current else { return }
                self.snapshots = value.0; self.status = value.1; self.nativeRecords = records
                self.preferenceRequests.append(contentsOf: preferences); if self.preferenceRequests.count > 32 { self.preferenceRequests.removeFirst(self.preferenceRequests.count - 32) }
            }
        }
    }
    nonisolated private static func writeChanged(_ data: Data, at url: URL) {
        guard (try? Data(contentsOf: url)) != data else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

final class SafariAppleEventBackend: SafariMusicPlayerBackend {
    func isInstalled() -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") != nil }
    func process() -> NativePlayerProcess? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first(where: { !$0.isTerminated }), let stamp = app.launchDate else { return nil }
        return NativePlayerProcess(pid: app.processIdentifier, launchStamp: stamp.timeIntervalSince1970)
    }
    func access(process: NativePlayerProcess, request: Bool) -> NativeMusicAccess {
        let target = NSAppleEventDescriptor(processIdentifier: process.pid)
        switch AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), request) {
        case noErr: return .allowed
        case OSStatus(errAEEventWouldRequireUserConsent): return .needsPermission
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .unavailable
        }
    }
    func tabs(process: NativePlayerProcess) throws -> [SafariMusicTab] {
        let all = try Self.allOrdinal()
        let windows = try get(AppleEventMusicBackend.property("ID  ", container: Self.object("cwin", selector: all)), process: process)
        var tabs: [SafariMusicTab] = []
        for i in 1...max(1, min(8, windows.numberOfItems)) {
            guard let id = windows.atIndex(i)?.int32Value, id > 0 else { continue }
            let window = Self.object("cwin", selector: NSAppleEventDescriptor(int32: id), form: "ID  ")
            let urls = try get(AppleEventMusicBackend.property("pURL", container: Self.object("bTab", selector: all, container: window)), process: process)
            for index in 1...max(1, min(64, urls.numberOfItems)) {
                guard let url = urls.atIndex(index)?.stringValue, SafariMusicTab.source(for: url) != nil else { continue }
                tabs.append(SafariMusicTab(windowID: Int(id), index: index, url: url))
            }
        }
        return tabs
    }
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess) throws -> String {
        try evaluate(script, tab: tab, process: process, timeout: 0.6)
    }
    func evaluate(_ script: String, tab: SafariMusicTab, process: NativePlayerProcess, timeout: TimeInterval) throws -> String {
        guard SafariMusicTab.source(for: tab.url) != nil, script.utf8.count <= 2_000_000 else { throw SafariMusicError.invalid }
        let window = Self.object("cwin", selector: NSAppleEventDescriptor(int32: Int32(tab.windowID)), form: "ID  ")
        let targetTab = Self.object("bTab", selector: NSAppleEventDescriptor(int32: Int32(tab.index)), container: window)
        let event = AppleEventMusicBackend.event("sfri", "dojs", process: process)
        event.setParam(NSAppleEventDescriptor(string: script), forKeyword: Self.code("----")); event.setParam(targetTab, forKeyword: Self.code("dcnm"))
        return try send(event, timeout: min(0.6, max(0.001, timeout))).stringValue ?? ""
    }
    private func get(_ descriptor: NSAppleEventDescriptor, process: NativePlayerProcess) throws -> NSAppleEventDescriptor {
        let event = AppleEventMusicBackend.event("core", "getd", process: process); event.setParam(descriptor, forKeyword: Self.code("----")); return try send(event)
    }
    private func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval = 0.6) throws -> NSAppleEventDescriptor {
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
            if let error = reply.paramDescriptor(forKeyword: Self.code("errn")), error.int32Value != 0 {
                let message = reply.paramDescriptor(forKeyword: Self.code("errs"))?.stringValue ?? ""
                if message.localizedCaseInsensitiveContains("JavaScript from Apple Events") { throw SafariMusicError.javascriptDisabled }
                if error.int32Value == errAEEventNotPermitted { throw SafariMusicError.permission }
                throw SafariMusicError.event(error.int32Value, String(message.prefix(256)))
            }
            return reply.paramDescriptor(forKeyword: Self.code("----")) ?? .null()
        } catch let error as SafariMusicError { throw error }
        catch {
            let error = error as NSError
            if error.localizedDescription.localizedCaseInsensitiveContains("JavaScript from Apple Events") { throw SafariMusicError.javascriptDisabled }
            if error.code == errAEEventNotPermitted { throw SafariMusicError.permission }
            throw SafariMusicError.event(Int32(error.code), String(error.localizedDescription.prefix(256)))
        }
    }
    static func code(_ value: String) -> OSType { AppleEventMusicBackend.code(value) }
    static func allOrdinal() throws -> NSAppleEventDescriptor {
        guard let value = NSAppleEventDescriptor(descriptorType: typeAbsoluteOrdinal, data: NSAppleEventDescriptor(enumCode: code("all ")).data) else { throw SafariMusicError.invalid }
        return value
    }
    static func object(_ desired: String, selector: NSAppleEventDescriptor, form: String = "indx", container: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor {
        let object = NSAppleEventDescriptor.record()
        object.setDescriptor(NSAppleEventDescriptor(typeCode: code(desired)), forKeyword: code("want")); object.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        object.setDescriptor(selector, forKeyword: code("seld")); object.setDescriptor(container ?? .null(), forKeyword: code("from"))
        return object.coerce(toDescriptorType: code("obj "))!
    }
}
