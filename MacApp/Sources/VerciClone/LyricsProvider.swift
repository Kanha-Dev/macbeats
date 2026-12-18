import CommonCrypto
import CryptoKit
import Foundation

private enum LyricLookupContext {
    @TaskLocal static var identifier: UUID?
    @TaskLocal static var readingDeadline: Date?
}

/// Fetches lyrics only on track changes. It never downloads or records the audio.
actor LyricsProvider {
    private struct CacheEntry: Codable {
        let version: Int
        let policy: LyricSourcePolicy?
        let savedAt: Date
        let lyrics: TimedLyrics
        let request: LyricsTrackRequest
        let matchedRequest: LyricsTrackRequest?
    }
    private struct OverrideEntry: Codable {
        let version: Int
        let lyrics: TimedLyrics
    }

    private struct NetEaseSearch: Decodable {
        struct Result: Decodable { let songs: [NetEaseSong]? }
        let result: Result?
    }

    private struct NetEaseSong: Decodable, Sendable {
        struct Artist: Decodable, Sendable { let name: String }
        struct Album: Decodable, Sendable { let name: String? }
        let id: Int64
        let name: String
        let artists: [Artist]?
        let ar: [Artist]?
        let duration: Double?
        let dt: Double?
        let album: Album?
        let al: Album?
        let alias: [String]?
        let alia: [String]?

        var artist: String { (artists ?? ar ?? []).map(\.name).joined(separator: " & ") }
        var seconds: Double? { (duration ?? dt).map { $0 / 1000 } }
    }

    private struct NetEaseResponse: Decodable {
        struct Lyric: Decodable { let lyric: String? }
        let yrc: Lyric?
        let lrc: Lyric?
        let romalrc: Lyric?
        let yromalrc: Lyric?
    }

    private struct LRCLIBRecord: Decodable {
        let id: Int64?
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let syncedLyrics: String?
        let hasWordSync: Bool?
        let lyricsfile: String?
    }

    private struct YouTubeOEmbed: Decodable { let title: String }

    private let session: URLSession
    private let cacheDirectory: URL
    private var overrideDirectory: URL { cacheDirectory.deletingLastPathComponent().appendingPathComponent("Overrides", isDirectory: true) }
    private var memory: [String: CacheEntry] = [:]
    private var misses: [String: Date] = [:]
    private static let memoryLimit = 16
    private static let missLimit = 128
    private var retryAfterByHost: [String: Date] = [:]
    private var lastRequestByHost: [String: Date] = [:]
    private struct CandidateCache {
        let savedAt: Date
        let candidates: [LyricsCandidate]
        let checked: Set<LyricCatalogSource>
        let incomplete: Set<LyricCatalogSource>
    }
    private var candidateMemory: [String: CandidateCache] = [:]
    private struct LookupWork {
        let providers: Set<LyricCatalogSource>
        var incomplete = Set<LyricCatalogSource>()
    }
    private var lookupWork: [UUID: LookupWork] = [:]
    private let decoder = JSONDecoder()
    private struct ReadingPair: Sendable { let primary: LyricsCandidate; let reading: TimedLyrics }
    private struct ReadingLookupCache { let savedAt: Date; let result: SuppliedLyricReading? }
    private var readingPairs: [String: [ReadingPair]] = [:]
    private var readingLookupCache: [String: ReadingLookupCache] = [:]
    private var readingPartials: [UUID: SuppliedLyricReading] = [:]


    init(cacheDirectory: URL? = nil, session: URLSession? = nil) {
        self.cacheDirectory = cacheDirectory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VerciLocal/Lyrics", isDirectory: true)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 18
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        self.session = session ?? URLSession(configuration: configuration)
    }

    func lyrics(for request: LyricsTrackRequest, forceRefresh: Bool = false, nativeLyrics: TimedLyrics? = nil,
                policy: LyricSourcePolicy = .bestAutomatic) async throws -> TimedLyrics? {
        try Task.checkCancellation()
        trimMemoryCaches()
        let request = sanitized(request)
        if let imported = readOverride(for: request) { return imported }
        let key = policyCacheKey(request, policy: policy), missKey = key
        if forceRefresh {
            memory.removeValue(forKey: key); misses.removeValue(forKey: missKey)
            candidateMemory.removeAll(keepingCapacity: true)
            try? FileManager.default.removeItem(at: cacheDirectory.appendingPathComponent(key + ".json"))
        }
        if policy.allowsNative, let nativeLyrics,
           LyricsTimingQuality.isUsableUntimed(nativeLyrics) || LyricsTimingQuality.isUsable(nativeLyrics, duration: request.duration) {
            if nativeLyrics.isWordSynced && LyricsTimingQuality.hasWordGranularity(nativeLyrics.lines) { return nativeLyrics }
            if !policy.requiresWordTiming && policy != .bestAutomatic { return LyricsParser.estimatedNativeLines(nativeLyrics) ?? nativeLyrics }
        }
        guard validMetadata(request) else {
            // Catalogs cannot verify missing artist/title metadata, but an
            // already validated exact-video native response remains usable.
            if policy.allowsNative, !policy.requiresWordTiming, let nativeLyrics,
               LyricsTimingQuality.isUsableUntimed(nativeLyrics) || LyricsTimingQuality.isUsable(nativeLyrics, duration: request.duration) {
                return LyricsParser.estimatedNativeLines(nativeLyrics) ?? nativeLyrics
            }
            return nil
        }
        // Exact native text/revisions and line-clock calibration must never be
        // reused as a generic catalog match, including strict word-only mode.
        if nativeLyrics == nil {
            if let cached = memory[key] {
                if cacheIsUsable(cached, for: request, policy: policy) { return cached.lyrics }
                memory.removeValue(forKey: key)
            }
            if let cached = readCache(key, for: request, policy: policy) { remember(cached, key: key); return cached.lyrics }
            if let missedAt = misses[missKey], Date().timeIntervalSince(missedAt) < 300 { return nil }
        }
        let candidates = try await sourceCandidates(for: request, policy: policy, nativeLyrics: nativeLyrics, rankedAutomatic: policy == .bestAutomatic)
        let primary = LyricPolicySelection.select(for: request, native: nativeLyrics, candidates: candidates, policy: policy)
        if policy == .bestAutomatic {
            let choice = try await automaticAlternative(for: request, nativeLyrics: nativeLyrics, primary: primary)
            if let result = choice.lyrics, !result.isUntimed {
                if let imported = readOverride(for: request) { return imported }
                if nativeLyrics != nil { return result }
                return try save(result, for: request, matchedRequest: choice.matchedRequest, policy: policy)
            }
            try Task.checkCancellation()
            if nativeLyrics == nil { rememberMiss(missKey) }
            return choice.lyrics
        }
        if let result = primary, !result.isUntimed {
            if let imported = readOverride(for: request) { return imported }
            if nativeLyrics != nil { return result }
            return try save(result, for: request, policy: policy)
        }
        if let alternate = try await videoRequest(for: request) {
            let candidates = try await sourceCandidates(for: alternate, policy: policy, nativeLyrics: nativeLyrics, rankedAutomatic: policy == .bestAutomatic)
            if let result = LyricPolicySelection.select(for: alternate, native: nativeLyrics, candidates: candidates, policy: policy), !result.isUntimed {
                if let imported = readOverride(for: request) { return imported }
                let verified = TimedLyrics(lines: result.lines, source: result.source + " · video edit", isWordSynced: result.isWordSynced, provenance: result.provenance)
                if nativeLyrics != nil { return verified }
                return try save(verified, for: request, matchedRequest: alternate, policy: policy)
            }
        }
        try Task.checkCancellation()
        if nativeLyrics == nil { rememberMiss(missKey) }
        return policy.allowsNative && !policy.requiresWordTiming ? nativeLyrics : nil
    }

    /// A fallback from the displayed metadata cannot hide authored words found
    /// under an already permitted, independently read video-title variant. This
    /// extra lookup runs only after the primary exact tier misses. Keep the
    /// primary on equal/worse results or transport failure; never swallow cancel.
    private func automaticAlternative(for request: LyricsTrackRequest, nativeLyrics: TimedLyrics?,
                                      primary: TimedLyrics?) async throws -> (lyrics: TimedLyrics?, matchedRequest: LyricsTrackRequest?) {
        guard primary?.isWordSynced != true else { return (primary, nil) }
        do {
            guard let alternate = try await videoRequest(for: request) else { return (primary, nil) }
            let candidates = try await sourceCandidates(for: alternate, policy: .bestAutomatic,
                                                       nativeLyrics: nativeLyrics, rankedAutomatic: true)
            let alternative = LyricPolicySelection.select(for: alternate, native: nativeLyrics,
                                                          candidates: candidates, policy: .bestAutomatic)
            guard Self.automaticQuality(alternative) > Self.automaticQuality(primary), let alternative else { return (primary, nil) }
            let selected = TimedLyrics(lines: alternative.lines, source: alternative.source + " · video edit",
                                      isWordSynced: alternative.isWordSynced, isUntimed: alternative.isUntimed,
                                      provenance: alternative.provenance)
            return (selected, alternate)
        } catch {
            try Task.checkCancellation()
            return (primary, nil)
        }
    }

    private static func automaticQuality(_ lyrics: TimedLyrics?) -> Int {
        guard let lyrics else { return 0 }
        if lyrics.isUntimed { return 1 }
        if lyrics.isWordSynced { return 4 }
        return lyrics.timingProvider == .nativeYouTube ? 2 : 3
    }

    /// Second phase only for an immediately presented native non-word result.
    /// Real word candidates can replace native LINE cues as well as plain text.
    func preferredTimedLyrics(for request: LyricsTrackRequest, nativeLyrics: TimedLyrics,
                              policy: LyricSourcePolicy = .bestAutomatic) async throws -> TimedLyrics? {
        try Task.checkCancellation()
        let request = sanitized(request)
        if let imported = readOverride(for: request) { return imported }
        guard validMetadata(request) else { return nil }
        if nativeLyrics.isWordSynced { return policy.allowsNative ? nativeLyrics : nil }
        if policy == .nativeYouTube { return LyricsParser.estimatedNativeLines(nativeLyrics) ?? nativeLyrics }
        var result = LyricPolicySelection.select(for: request, native: nativeLyrics,
                                                candidates: try await sourceCandidates(for: request, policy: policy, nativeLyrics: nativeLyrics, rankedAutomatic: policy == .bestAutomatic), policy: policy)
        if policy == .bestAutomatic {
            result = try await automaticAlternative(for: request, nativeLyrics: nativeLyrics, primary: result).lyrics
        } else if result == nil || result?.isUntimed == true || result?.provenance?.format == "native-line-estimate", let alternate = try await videoRequest(for: request) {
            result = LyricPolicySelection.select(for: alternate, native: nativeLyrics,
                                                 candidates: try await sourceCandidates(for: alternate, policy: policy, nativeLyrics: nativeLyrics, rankedAutomatic: policy == .bestAutomatic), policy: policy)
        }
        try Task.checkCancellation()
        if let imported = readOverride(for: request) { return imported }
        return result
    }

    func assistedNativeLyrics(for request: LyricsTrackRequest, nativeLyrics: TimedLyrics) async throws -> TimedLyrics? {
        let result = try await preferredTimedLyrics(for: request, nativeLyrics: nativeLyrics)
        return result?.isUntimed == false ? result : nil
    }

    /// Local recording imports must not wait for the native/network debounce.
    /// This reads only the same validated override used by the normal lookup.
    func importedLyrics(for request: LyricsTrackRequest) throws -> TimedLyrics? {
        try Task.checkCancellation()
        return readOverride(for: sanitized(request))
    }

    /// Reads only the bounded candidates already observed by this exact request
    /// and preference. It never starts work for Settings or an unqueried row.
    func sourceReport(for request: LyricsTrackRequest, nativeLyrics: TimedLyrics?, nativeObserved: Bool,
                      policy: LyricSourcePolicy, selected: TimedLyrics?) -> LyricSourceReport {
        let request = sanitized(request)
        let key = hash(requestKey(request) + "|" + policy.rawValue)
        let cached = candidateMemory[key].flatMap { Date().timeIntervalSince($0.savedAt) < 120 ? $0 : nil }
        let report = LyricSourceReport.make(for: request, policy: policy, native: nativeLyrics, nativeObserved: nativeObserved,
                     candidates: cached?.candidates ?? [], checkedProviders: cached?.checked ?? [],
                     phase: .complete, selected: selected)
        return report.markingIncomplete(cached?.incomplete ?? [])
    }

    /// Separate display lookup: source-declared Latin readings are paired with
    /// their independently verified original recording. The original lyric
    /// cache/report/import is never replaced by this display preference.
    func suppliedRomanizedLyrics(for request: LyricsTrackRequest, original: TimedLyrics,
                                 nativeLyrics: TimedLyrics? = nil, forceRefresh: Bool = false) async throws -> SuppliedLyricReading? {
        let workID = UUID()
        defer { readingPartials.removeValue(forKey: workID) }
        do {
            return try await LyricLookupContext.$readingDeadline.withValue(Date().addingTimeInterval(8)) {
                try await withThrowingTaskGroup(of: SuppliedLyricReading?.self) { group in
                    group.addTask { try await self.performSuppliedRomanizedLookup(for: request, original: original, nativeLyrics: nativeLyrics, forceRefresh: forceRefresh, workID: workID) }
                    group.addTask {
                        try await Task.sleep(for: .seconds(9))
                        throw SuppliedReadingLookupError.incomplete
                    }
                    defer { group.cancelAll() }
                    return try await group.next() ?? nil
                }
            }
        } catch SuppliedReadingLookupError.incomplete {
            try Task.checkCancellation()
            if let partial = readingPartials[workID] {
                return .init(lyrics: partial.lyrics, status: partial.status + " · some source checks unavailable")
            }
            throw SuppliedReadingLookupError.incomplete
        }
    }

    private func performSuppliedRomanizedLookup(for request: LyricsTrackRequest, original: TimedLyrics,
                                                nativeLyrics: TimedLyrics?, forceRefresh: Bool, workID: UUID) async throws -> SuppliedLyricReading? {
        try Task.checkCancellation()
        guard original.provenance?.provider != .imported, !original.source.hasPrefix("Imported") else { return nil }
        let request = sanitized(request)
        guard validMetadata(request), request.duration != nil else { return nil }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let signature = try encoder.encode(original)
        let nativeSignature = try nativeLyrics.map { try encoder.encode($0) } ?? Data()
        let cacheKey = hash(requestKey(request) + "|" + String(decoding: signature, as: UTF8.self)
                            + "|" + String(decoding: nativeSignature, as: UTF8.self))
        let pairKey = requestKey(request)
        if forceRefresh { readingLookupCache.removeValue(forKey: cacheKey); readingPairs.removeValue(forKey: pairKey) }
        if let memo = readingLookupCache[cacheKey], Date().timeIntervalSince(memo.savedAt) < 120 { return memo.result }
        let candidateKey = hash(pairKey + "|" + LyricSourcePolicy.bestAutomatic.rawValue)
        let cached = forceRefresh ? nil : candidateMemory[candidateKey].flatMap { Date().timeIntervalSince($0.savedAt) < 120 ? $0 : nil }
        var gathered = cached?.candidates ?? []
        var recordingMatches: [(song: NetEaseSong, score: Double)]?
        let lookupID = UUID()
        lookupWork[lookupID] = .init(providers: LyricSourcePolicy.bestAutomatic.checkedCatalogProviders,
                                   incomplete: cached?.incomplete ?? [])
        defer { lookupWork.removeValue(forKey: lookupID) }
        var processed = Set<LyricCatalogSource>()
        func readings(_ candidates: [LyricsCandidate]) -> [(provider: LyricCatalogSource, lyrics: TimedLyrics)] {
            var result: [(LyricCatalogSource, TimedLyrics)] = []
            for pair in readingPairs[pairKey] ?? [] {
                let proof = pair.primary.lyrics.provenance
                var possible = candidates.filter {
                    $0.lyrics.provenance?.provider == proof?.provider && $0.lyrics.provenance?.recordID == proof?.recordID
                }
                if possible.isEmpty { possible = [pair.primary] }
                for candidate in possible {
                    guard let admitted = LyricPolicySelection.select(for: request, native: nativeLyrics,
                        candidates: [candidate], policy: .bestAutomatic, includeNativeFallback: false,
                        independentReferences: candidates),
                          let reading = SuppliedLyricReadings.calibrated(pair.reading, primary: pair.primary.lyrics, admitted: admitted, duration: request.duration),
                          let provider = proof?.provider else { continue }
                    result.append((provider, reading)); break
                }
            }
            return result
        }
        var selected: TimedLyrics?
        try await LyricLookupContext.$identifier.withValue(lookupID) {
            // Sources without a declared romanization capability (LRCLIB/QQ)
            // cannot produce a reading by returning arbitrary Latin text.
            // LRCLIB is still eligible as independent Better-TTML evidence.
            for provider in LyricSourcePolicy.automaticExactOrder {
                try Task.checkCancellation()
                let values: [LyricsCandidate]
                let reusable = cached?.checked.contains(provider) == true
                if reusable { values = gathered.filter { $0.lyrics.provenance?.provider == provider } }
                else {
                    switch provider {
                    case .netEase, .communityTTML:
                        if recordingMatches == nil { recordingMatches = try await netEaseCandidates(request, maximumDurationDifference: 1) }
                        if provider == .netEase { values = try await netEaseLookup(request, ranked: recordingMatches ?? []) }
                        else { values = try await communityLookup(request, ranked: recordingMatches ?? []) }
                    case .lrclib: values = try await lrclibLookup(request, maximumDurationDifference: 1, searchAlternatives: true)
                    case .betterLyricsTTML: values = try await publicTTMLLookup(request)
                    default: values = []
                    }
                }
                gathered = calibratedCandidates(gathered + values, for: request)
                processed.insert(provider)
                // Rank the supplied reading's actual cues, never the primary's
                // word flag. Estimates wait until every exact tier was checked.
                let available = readings(gathered)
                for ranked in LyricSourcePolicy.automaticExactOrder where processed.contains(ranked) {
                    if let known = available.first(where: { $0.provider == ranked && !$0.lyrics.isUntimed })?.lyrics {
                        readingPartials[workID] = .init(lyrics: known, status: "Source-supplied romanization · " + known.timingProvider.displayName)
                        break
                    }
                }
                for ranked in LyricSourcePolicy.automaticExactOrder where processed.contains(ranked) {
                    if let exact = available.first(where: { $0.provider == ranked && $0.lyrics.isWordSynced })?.lyrics {
                        selected = exact; break
                    }
                }
                if selected != nil { break }
            }
        }
        try Task.checkCancellation()
        if selected == nil {
            let available = readings(gathered)
            for provider in LyricSourcePolicy.automaticEstimatedOrder {
                if let estimate = available.first(where: { $0.provider == provider && !$0.lyrics.isUntimed })?.lyrics { selected = estimate; break }
            }
            if selected == nil {
                for provider in LyricSourcePolicy.automaticExactOrder {
                    if let text = available.first(where: { $0.provider == provider && $0.lyrics.isUntimed })?.lyrics { selected = text; break }
                }
            }
        }
        let incomplete = !(lookupWork[lookupID]?.incomplete.isEmpty ?? true)
        if selected == nil && incomplete { throw SuppliedReadingLookupError.incomplete }
        let result = selected.map { SuppliedLyricReading(lyrics: $0,
            status: "Source-supplied romanization · " + $0.timingProvider.displayName + (incomplete ? " · some source checks unavailable" : "")) }
        try Task.checkCancellation()
        if readingLookupCache.count >= 8 { readingLookupCache.removeAll(keepingCapacity: true) }
        readingLookupCache[cacheKey] = .init(savedAt: Date(), result: result)
        return result
    }

    private func rememberReading(_ reading: TimedLyrics?, primary: LyricsCandidate, for request: LyricsTrackRequest) {
        guard let reading else { return }
        let key = requestKey(request)
        if readingPairs[key] == nil, readingPairs.count >= 8 { readingPairs.removeAll(keepingCapacity: true) }
        var pairs = readingPairs[key] ?? []
        pairs.removeAll { $0.primary.lyrics.provenance?.provider == primary.lyrics.provenance?.provider
            && $0.primary.lyrics.provenance?.recordID == primary.lyrics.provenance?.recordID
            && $0.reading.isWordSynced == reading.isWordSynced }
        if pairs.count < 24 { pairs.append(.init(primary: primary, reading: reading)) }
        readingPairs[key] = pairs
    }

    enum SuppliedReadingLookupError: Error { case incomplete }

    private func sanitized(_ request: LyricsTrackRequest) -> LyricsTrackRequest {
        LyricsTrackRequest(title: request.title, artist: request.artist, album: request.album,
                           duration: request.duration.flatMap { $0.isFinite && $0 > 0 && $0 < 86_400 ? $0 : nil }, mediaID: request.mediaID)
    }
    private func validMetadata(_ request: LyricsTrackRequest) -> Bool {
        !request.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !request.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func importLyrics(data: Data, format: String, for request: LyricsTrackRequest) async throws -> TimedLyrics {
        try Task.checkCancellation()
        guard data.count <= 4_000_000, let text = String(data: data, encoding: .utf8) else { throw ImportError.unreadableText }
        let format = format.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". \n\r\t"))
        let parsed: TimedLyrics?
        switch format {
        case "qrc": parsed = QRCLyricsParser.parse(text, source: "Imported QRC · word timing")?.lyrics
        case "ttml": parsed = TTMLLyricsParser.parse(text, source: "Imported TTML · word/syllable timing")?.lyrics
        case "yrc": parsed = LyricsParser.yrc(text, source: "Imported YRC · word timing")
        case "lrc": parsed = LyricsParser.lrc(text, duration: request.duration, source: "Imported LRC")
        case "lyricsfile", "yaml", "yml": parsed = LyricsParser.lyricsfile(text, source: "Imported Lyricsfile")
        default: throw ImportError.unsupportedFormat
        }
        guard let parsed, LyricsTimingQuality.isUsable(parsed, duration: request.duration) else { throw ImportError.invalidTiming }
        let imported = parsed.withProvenance(.init(provider: .imported, format: format, verification: .importedRecording))
        let file = try overrideFile(for: request)
        let data = try JSONEncoder().encode(OverrideEntry(version: 1, lyrics: imported))
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: overrideDirectory, withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        return imported
    }

    func removeOverride(for request: LyricsTrackRequest) async throws {
        try Task.checkCancellation()
        let file = try overrideFile(for: request)
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        for policy in LyricSourcePolicy.allCases { misses.removeValue(forKey: policyCacheKey(request, policy: policy)) }
        candidateMemory.removeAll(keepingCapacity: true)
    }

    private func readOverride(for request: LyricsTrackRequest) -> TimedLyrics? {
        guard let file = try? overrideFile(for: request), let data = try? Data(contentsOf: file),
              let entry = try? decoder.decode(OverrideEntry.self, from: data), entry.version == 1,
              LyricsTimingQuality.isUsable(entry.lyrics, duration: request.duration) else { return nil }
        if entry.lyrics.isWordSynced && !LyricsTimingQuality.hasWordGranularity(entry.lyrics.lines) {
            return TimedLyrics(lines: LyricsParser.expandPhraseCues(entry.lyrics.lines),
                               source: entry.lyrics.source + " · estimated words from phrase timing", isWordSynced: false,
                               provenance: .init(provider: .imported, format: "legacy phrase cues", verification: .importedRecording))
        }
        return entry.lyrics
    }

    private func overrideFile(for request: LyricsTrackRequest) throws -> URL {
        let identity: String
        if let id = request.mediaID, id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil {
            identity = "youtube:" + id
        } else {
            let title = LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album)
            let artist = LyricsMatch.normalize(LyricsMatch.cleanArtist(request.artist))
            guard !title.base.isEmpty, !artist.isEmpty else { throw ImportError.missingTrack }
            identity = ([title.base, artist] + title.versions).joined(separator: "\u{1f}")
        }
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return overrideDirectory.appendingPathComponent(key + ".json")
    }

    private enum ImportError: LocalizedError {
        case unreadableText, unsupportedFormat, invalidTiming, missingTrack
        var errorDescription: String? {
            switch self {
            case .unreadableText: return "Choose a UTF-8 lyrics file smaller than 4 MB."
            case .unsupportedFormat: return "Choose an LRC, YRC, QRC, TTML, or Lyricsfile YAML file."
            case .invalidTiming: return "The file has no valid timed lyrics for this track, contains timings beyond its duration, or uses unsupported YAML formatting."
            case .missingTrack: return "Connect a track with a video ID, or a song title and artist, before importing lyrics."
            }
        }
    }

    /// Bounded real candidates, also used by the offline policy replay benchmark.
    /// Each source is fetched once per corpus entry, never once per strategy.
    func sourceCandidates(for request: LyricsTrackRequest, policy: LyricSourcePolicy = .bestAutomatic,
                          nativeLyrics: TimedLyrics? = nil, rankedAutomatic: Bool = false) async throws -> [LyricsCandidate] {
        let request = sanitized(request)
        guard validMetadata(request) else { return [] }
        let candidateKey = hash(requestKey(request) + "|" + policy.rawValue)
        if rankedAutomatic && policy == .bestAutomatic {
            return try await automaticCandidates(for: request, nativeLyrics: nativeLyrics, key: candidateKey)
        }
        if let cached = candidateMemory[candidateKey], Date().timeIntervalSince(cached.savedAt) < 120,
           cached.checked.isSuperset(of: policy.checkedCatalogProviders) { return cached.candidates }
        let lookupID = UUID()
        lookupWork[lookupID] = .init(providers: policy.checkedCatalogProviders)
        defer { lookupWork.removeValue(forKey: lookupID) }
        var gathered = try await LyricLookupContext.$identifier.withValue(lookupID) {
          try await withThrowingTaskGroup(of: [LyricsCandidate].self) { group in
            if policy.allowsNetEase || policy.allowsCommunityTTML {
                group.addTask {
                    let ranked = try await self.netEaseCandidates(request, maximumDurationDifference: 1)
                    var results: [LyricsCandidate] = []
                    if policy.allowsNetEase { results += try await self.netEaseLookup(request, ranked: ranked) }
                    if policy.allowsCommunityTTML { results += try await self.communityLookup(request, ranked: ranked) }
                    return results
                }
            }
            // Explicit public TTML may still need independent recording anchors;
            // these reference lyrics are not selectable under that policy.
            if policy.checkedCatalogProviders.contains(.lrclib) { group.addTask { try await self.lrclibLookup(request, maximumDurationDifference: 1, searchAlternatives: true) } }
            if policy.allowsQQ { group.addTask { try await self.qqLookup(request) } }
            if policy.allowsBetterLyricsTTML { group.addTask { try await self.publicTTMLLookup(request) } }
            var result: [LyricsCandidate] = []
            for try await values in group { result.append(contentsOf: values) }
            return result
          }
        }
        gathered = calibratedCandidates(gathered, for: request)
        try Task.checkCancellation()
        if candidateMemory.count >= 8 { candidateMemory.removeAll(keepingCapacity: true) }
        candidateMemory[candidateKey] = .init(savedAt: Date(), candidates: gathered, checked: policy.checkedCatalogProviders,
                                             incomplete: lookupWork[lookupID]?.incomplete ?? [])
        return gathered
    }

    /// Automatic has a real exact-word phase: estimates collected incidentally
    /// remain unselected until every lower-ranked exact provider has been tried.
    /// A native-text revision revalidates cached raw cues and resumes unchecked
    /// providers; it cannot turn an early result into a cross-revision shortcut.
    private func automaticCandidates(for request: LyricsTrackRequest, nativeLyrics: TimedLyrics?, key: String) async throws -> [LyricsCandidate] {
        let cached = candidateMemory[key].flatMap { Date().timeIntervalSince($0.savedAt) < 120 ? $0 : nil }
        var gathered = cached?.candidates ?? []
        var checked = cached?.checked ?? []
        let lookupID = UUID()
        lookupWork[lookupID] = .init(providers: LyricSourcePolicy.bestAutomatic.checkedCatalogProviders,
                                   incomplete: cached?.incomplete ?? [])
        defer { lookupWork.removeValue(forKey: lookupID) }
        func hasEligibleExact() -> Bool {
            LyricPolicySelection.select(for: request, native: nativeLyrics, candidates: gathered, policy: .bestAutomatic)?.isWordSynced == true
        }
        if hasEligibleExact() { try Task.checkCancellation(); return gathered }
        var netEaseRecordingMatches: [(song: NetEaseSong, score: Double)]?
        try await LyricLookupContext.$identifier.withValue(lookupID) {
            for provider in LyricSourcePolicy.automaticExactOrder where !checked.contains(provider) {
                try Task.checkCancellation()
                let values: [LyricsCandidate]
                switch provider {
                case .netEase, .communityTTML:
                    if netEaseRecordingMatches == nil { netEaseRecordingMatches = try await netEaseCandidates(request, maximumDurationDifference: 1) }
                    if provider == .netEase { values = try await netEaseLookup(request, ranked: netEaseRecordingMatches ?? []) }
                    else { values = try await communityLookup(request, ranked: netEaseRecordingMatches ?? []) }
                case .lrclib: values = try await lrclibLookup(request, maximumDurationDifference: 1, searchAlternatives: true)
                case .betterLyricsTTML: values = try await publicTTMLLookup(request)
                case .qq: values = try await qqLookup(request)
                default: values = []
                }
                try Task.checkCancellation()
                checked.insert(provider)
                gathered = calibratedCandidates(gathered + values, for: request)
                // Only authored word timestamps can end this phase early.
                if hasEligibleExact() { break }
            }
        }
        try Task.checkCancellation()
        if candidateMemory.count >= 8 { candidateMemory.removeAll(keepingCapacity: true) }
        candidateMemory[key] = .init(savedAt: Date(), candidates: gathered, checked: checked,
                                     incomplete: lookupWork[lookupID]?.incomplete.intersection(checked) ?? [])
        return gathered
    }

    private func calibratedCandidates(_ candidates: [LyricsCandidate], for request: LyricsTrackRequest) -> [LyricsCandidate] {
        // Rebuild only derived anchor proofs; raw provider results stay bounded
        // when a native revision resumes an earlier, short-circuited search.
        var gathered = candidates.filter { $0.lyrics.provenance?.verification != .crossSourceAnchors }
        let references = gathered.filter {
            [.netEase, .lrclib, .communityTTML].contains($0.lyrics.provenance?.provider ?? .unknown)
                && [.catalogMetadata, .linkedRecordingID].contains($0.lyrics.provenance?.verification ?? .unverified)
        }
        for raw in gathered.filter({ $0.lyrics.provenance?.provider == .qq }) {
            for reference in references {
                if let proof = LyricAnchorVerification.calibrate(raw.lyrics, against: reference, for: request) {
                    gathered.append(LyricsCandidate(lyrics: proof.lyrics, matchScore: reference.matchScore,
                                                   recordedDuration: reference.recordedDuration, recordingArtist: request.artist,
                                                   recordingTitle: request.title, recordingAlbum: request.album))
                    break
                }
            }
        }
        // Some public TTML files omit performer names. The search parameters
        // cannot fill that gap. Require an independent catalog recording AND
        // spread temporal anchors before native text is checked at selection.
        for raw in gathered.filter({ $0.lyrics.provenance?.provider == .betterLyricsTTML && $0.recordingArtist == nil }) {
            for reference in references where [.netEase, .lrclib, .communityTTML].contains(reference.lyrics.provenance?.provider ?? .unknown) {
                if let proof = LyricAnchorVerification.calibrate(raw.lyrics, against: reference, for: request, declaredDuration: raw.recordedDuration) {
                    gathered.append(.init(lyrics: proof.lyrics, matchScore: reference.matchScore,
                        recordedDuration: raw.recordedDuration, recordingArtist: reference.recordingArtist,
                        recordingTitle: raw.recordingTitle ?? reference.recordingTitle, recordingAlbum: reference.recordingAlbum))
                    break
                }
            }
        }
        return gathered
    }

    private func netEaseLookup(_ request: LyricsTrackRequest, ranked: [(song: NetEaseSong, score: Double)]) async throws -> [LyricsCandidate] {
        var results: [LyricsCandidate] = []
        for ranked in ranked.prefix(3) {
            try Task.checkCancellation()
            let candidate = ranked.song
            guard let response = try await netEaseLyrics(candidate.id) else { continue }
            if let yrc = response.yrc?.lyric, let parsed = LyricsParser.yrc(yrc),
               LyricsTimingQuality.isUsable(parsed, duration: request.duration), NativeLyricsTimingAssist.hasCoherentSourceCues(parsed) {
                let proof = LyricTimestampProvenance(provider: .netEase, format: parsed.isWordSynced ? "YRC/enhanced LRC" : "LRC line estimate", recordID: String(candidate.id), sourceURL: "https://music.163.com/#/song?id=\(candidate.id)", verification: .catalogMetadata)
                let primary = LyricsCandidate(lyrics: parsed.withProvenance(proof), matchScore: ranked.score, recordedDuration: candidate.seconds, recordingArtist: candidate.artist, recordingTitle: candidate.name, recordingAlbum: candidate.album?.name ?? candidate.al?.name)
                results.append(primary)
                for text in [response.yromalrc?.lyric, response.romalrc?.lyric].compactMap({ $0 }) {
                    rememberReading(SuppliedLyricReadings.netEase(text, original: primary.lyrics, duration: request.duration), primary: primary, for: request)
                }
                continue
            }
            if let lrc = response.lrc?.lyric,
               let parsed = LyricsParser.lrc(lrc, duration: request.duration, source: "NetEase"),
               LyricsTimingQuality.isUsable(parsed, duration: request.duration) {
                let proof = LyricTimestampProvenance(provider: .netEase, format: parsed.isWordSynced ? "YRC/enhanced LRC" : "LRC line estimate", recordID: String(candidate.id), sourceURL: "https://music.163.com/#/song?id=\(candidate.id)", verification: .catalogMetadata)
                let primary = LyricsCandidate(lyrics: parsed.withProvenance(proof), matchScore: ranked.score, recordedDuration: candidate.seconds, recordingArtist: candidate.artist, recordingTitle: candidate.name, recordingAlbum: candidate.album?.name ?? candidate.al?.name)
                results.append(primary)
                for text in [response.yromalrc?.lyric, response.romalrc?.lyric].compactMap({ $0 }) {
                    rememberReading(SuppliedLyricReadings.netEase(text, original: primary.lyrics, duration: request.duration), primary: primary, for: request)
                }
            }
        }
        return results
    }

    private func lrclibLookup(_ request: LyricsTrackRequest, maximumDurationDifference: Double?, searchAlternatives: Bool = false) async throws -> [LyricsCandidate] {
        var results: [LyricsCandidate] = []
        for ranked in try await lrclibRecords(request, maximumDurationDifference: maximumDurationDifference, searchAlternatives: searchAlternatives) {
            let record = ranked.record
            var parsed: TimedLyrics?
            if record.hasWordSync == true, let yaml = record.lyricsfile {
                parsed = LyricsParser.lyricsfile(yaml)
            }
            if parsed?.isWordSynced != true, let lrc = record.syncedLyrics {
                parsed = LyricsParser.lrc(lrc, duration: request.duration ?? record.duration)
            }
            if let parsed, LyricsTimingQuality.isUsable(parsed, duration: request.duration) {
                let proof = LyricTimestampProvenance(provider: .lrclib, format: parsed.isWordSynced ? "Lyricsfile/enhanced LRC" : "LRC line estimate", recordID: record.id.map(String.init), sourceURL: record.id.map { "https://lrclib.net/api/get/\($0)" }, verification: .catalogMetadata)
                results.append(.init(lyrics: parsed.withProvenance(proof), matchScore: ranked.score, recordedDuration: record.duration, recordingArtist: record.artistName, recordingTitle: record.trackName, recordingAlbum: record.albumName))
            }
        }
        return results
    }

    private func communityLookup(_ request: LyricsTrackRequest, ranked: [(song: NetEaseSong, score: Double)]) async throws -> [LyricsCandidate] {
        var result: [LyricsCandidate] = []
        for ranked in ranked.prefix(3) {
            let song = ranked.song, url = URL(string: "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/ncm-lyrics/\(song.id).ttml")!
            guard let data = try await fetch(URLRequest(url: url)), let text = String(data: data, encoding: .utf8),
                  let document = TTMLLyricsParser.parse(text),
                  document.metadata["ncmMusicId"]?.contains(String(song.id)) == true,
                  let title = document.metadata["musicName"]?.first,
                  let artist = document.metadata["artists"]?.joined(separator: " & "),
                  LyricsMatch.samePrimaryArtist(request.artist, artist),
                  LyricsMatch.score(request: request, title: title, artist: artist, duration: song.seconds,
                                    maximumDurationDifference: 1) != nil,
                  LyricsTimingQuality.isUsable(document.lyrics, duration: request.duration) else { continue }
            let provenance = LyricTimestampProvenance(provider: .communityTTML, format: "TTML", recordID: String(song.id),
                                                      sourceURL: url.absoluteString, verification: .linkedRecordingID)
            let primary = LyricsCandidate(lyrics: document.lyrics.withProvenance(provenance), matchScore: ranked.score,
                                recordedDuration: song.seconds, recordingArtist: artist, recordingTitle: title,
                                recordingAlbum: song.album?.name ?? song.al?.name)
            result.append(primary)
            rememberReading(SuppliedLyricReadings.ttml(text, original: primary.lyrics, source: "Community TTML"), primary: primary, for: request)
        }
        return result
    }

    private func publicTTMLLookup(_ request: LyricsTrackRequest) async throws -> [LyricsCandidate] {
        struct Response: Decodable { let ttml: String? }
        var items: [URLQueryItem] = [
            .init(name: "s", value: request.title), .init(name: "a", value: LyricsMatch.searchArtist(request.artist)),
            .init(name: "al", value: request.album ?? ""),
            .init(name: "d", value: request.duration.map { String(Int($0.rounded())) } ?? "")
        ]
        // This endpoint's videoId is a YouTube identifier, not a generic
        // recording key. Other players still search by recording metadata.
        if let id = request.mediaID, id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil {
            items.append(.init(name: "videoId", value: id))
        }
        let url = makeURL("https://api.betterlyrics.org/getLyrics", items)
        guard let data = try await fetch(URLRequest(url: url)), let response = try? decoder.decode(Response.self, from: data),
              let text = response.ttml, let document = TTMLLyricsParser.parse(text, source: "Better Lyrics TTML · source word cues"),
              let duration = document.recordedDuration,
              let expected = request.duration, abs(duration - expected) <= 1,
              document.lyrics.timingQualityRank > 0 else { return [] }
        let artist = document.metadata["artists"]?.joined(separator: " & ")
        if let artist, !LyricsMatch.samePrimaryArtist(request.artist, artist) { return [] }
        let provenance = LyricTimestampProvenance(provider: .betterLyricsTTML, format: "TTML",
            recordID: hash(text), sourceURL: url.absoluteString, verification: .unverified)
        // No recording title is fabricated from the requested search string.
        // Selection still requires native content and source-duration evidence.
        let primary = LyricsCandidate(lyrics: document.lyrics.withProvenance(provenance), matchScore: 0,
            recordedDuration: duration, recordingArtist: artist, recordingTitle: document.metadata["musicName"]?.first)
        rememberReading(SuppliedLyricReadings.ttml(text, original: primary.lyrics, source: "Better Lyrics TTML"), primary: primary, for: request)
        return [primary]
    }

    private func qqLookup(_ request: LyricsTrackRequest) async throws -> [LyricsCandidate] {
        struct Response: Decodable { let lyrics: String?; let provider: String? }
        let url = makeURL("https://api.betterlyrics.org/qq/getLyrics", [
            .init(name: "s", value: LyricsMatch.searchTitles(for: request).first ?? request.title),
            .init(name: "a", value: LyricsMatch.searchArtist(request.artist)),
            .init(name: "al", value: request.album ?? ""),
            .init(name: "d", value: request.duration.map { String(Int($0.rounded())) } ?? "")
        ])
        guard let data = try await fetch(URLRequest(url: url)), let response = try? decoder.decode(Response.self, from: data),
              response.provider == "qq", let text = response.lyrics, let document = QRCLyricsParser.parse(text),
              let title = document.metadata["ti"], let artist = document.metadata["ar"],
              LyricsMatch.samePrimaryArtist(request.artist, artist),
              LyricsTimingQuality.isUsable(document.lyrics, duration: request.duration) else { return [] }
        let wanted = LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album)
        let header = LyricsMatch.titleIdentity(title, artist: artist)
        let credit = LyricsMatch.titleIdentity(document.metadata["credittitle"] ?? title, artist: artist)
        // Remaster evidence is retained for independent anchor verification;
        // remix/live/cover/speed differences never enter that exception.
        let versions = Set(header.versions + credit.versions)
        guard wanted.base == header.base,
              versions.symmetricDifference(Set(wanted.versions)).allSatisfy({ $0.contains("remaster") }) else { return [] }
        let provenance = LyricTimestampProvenance(provider: .qq, format: "QRC", sourceURL: url.absoluteString, verification: .unverified)
        let lyrics = TimedLyrics(lines: document.lyrics.lines, source: "QQ · word timing · recording duration unverified",
                                 isWordSynced: document.lyrics.isWordSynced, provenance: provenance)
        return [.init(lyrics: lyrics, matchScore: 8, recordedDuration: nil, recordingArtist: artist,
                      recordingTitle: title, recordingAlbum: nil)]
    }

    private func netEaseCandidates(_ request: LyricsTrackRequest, maximumDurationDifference: Double? = nil) async throws -> [(song: NetEaseSong, score: Double)] {
        let titles = LyricsMatch.searchTitles(for: request)
        let artist = LyricsMatch.searchArtist(request.artist)
        var ranked: [Int64: (NetEaseSong, Double)] = [:]
        var seen = Set<String>()
        let queries = titles.map { $0 + " " + artist }.filter { seen.insert(LyricsMatch.normalize($0)).inserted }
        for query in queries.prefix(3) {
            let url = makeURL("https://music.163.com/api/search/get", [
                .init(name: "s", value: query), .init(name: "type", value: "1"),
                .init(name: "offset", value: "0"), .init(name: "limit", value: "100")
            ])
            guard let data = try await fetch(URLRequest(url: url)),
                  let response = try? decoder.decode(NetEaseSearch.self, from: data) else { continue }
            for candidate in (response.result?.songs ?? []).prefix(100) {
                let titles = [candidate.name] + (candidate.alias ?? candidate.alia ?? []).map { candidate.name + " (" + $0 + ")" }
                let score = titles.compactMap {
                    LyricsMatch.score(request: request, title: $0, artist: candidate.artist,
                                      duration: candidate.seconds, album: candidate.album?.name ?? candidate.al?.name, maximumDurationDifference: maximumDurationDifference)
                }.max()
                if let score, score > (ranked[candidate.id]?.1 ?? -.infinity) { ranked[candidate.id] = (candidate, score) }
            }
            if ranked.count >= 3 { break }
        }
        return ranked.values.sorted {
            if abs($0.1 - $1.1) > 0.0001 { return $0.1 > $1.1 }
            let left = abs(($0.0.seconds ?? .infinity) - (request.duration ?? 0))
            let right = abs(($1.0.seconds ?? .infinity) - (request.duration ?? 0))
            if left != right { return left < right }
            return $0.0.id < $1.0.id
        }
    }

    private func netEaseLyrics(_ id: Int64) async throws -> NetEaseResponse? {
        // The public lyric endpoint can return the same authored YRC without
        // an eapi envelope. Prefer it; an encrypted-only response previously
        // hid available word data on otherwise valid matching recordings.
        let publicURL = makeURL("https://music.163.com/api/song/lyric/v1", [
            .init(name: "id", value: String(id)), .init(name: "cp", value: "false"),
            .init(name: "lv", value: "-1"), .init(name: "rv", value: "-1"), .init(name: "kv", value: "-1"), .init(name: "tv", value: "-1"),
            .init(name: "yv", value: "-1"), .init(name: "ytv", value: "-1"), .init(name: "yrv", value: "-1")
        ])
        if let data = try await fetch(URLRequest(url: publicURL)), let result = try? decoder.decode(NetEaseResponse.self, from: data),
           result.yrc?.lyric != nil || result.lrc?.lyric != nil { return result }
        // The YRC endpoint uses NetEase's eapi request envelope. This is public
        // protocol compatibility, with no user cookies or account credentials.
        let path = "/api/song/lyric/v1"
        let payload: [String: Any] = ["id": id, "cp": false, "tv": 0, "lv": 0, "rv": 0,
                                      "kv": 0, "yv": 0, "ytv": 0, "yrv": 0]
        let form = try Self.eapiForm(path: path, payload: payload)
        var request = URLRequest(url: URL(string: "https://interface3.music.163.com/eapi/song/lyric/v1")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(form.utf8)
        if let data = try await fetch(request), let result = try? decoder.decode(NetEaseResponse.self, from: data) {
            return result
        }
        return nil
    }

    private func lrclibRecords(_ request: LyricsTrackRequest, maximumDurationDifference: Double? = nil, searchAlternatives: Bool = false) async throws -> [(record: LRCLIBRecord, score: Double)] {
        let titles = LyricsMatch.searchTitles(for: request)
        guard let title = titles.first else { return [] }
        var exactItems: [URLQueryItem] = [
            .init(name: "track_name", value: title),
            .init(name: "artist_name", value: LyricsMatch.cleanArtist(request.artist))
        ]
        if let album = request.album, !album.isEmpty { exactItems.append(.init(name: "album_name", value: album)) }
        if let duration = request.duration, duration >= 1, duration <= 3600 {
            exactItems.append(.init(name: "duration", value: String(Int(duration.rounded()))))
        }
        var ranked: [String: (LRCLIBRecord, Double)] = [:]
        func include(_ records: [LRCLIBRecord]) {
            for record in records {
                guard record.instrumental != true, record.syncedLyrics != nil || record.hasWordSync == true,
                      let score = LyricsMatch.score(request: request, title: record.trackName, artist: record.artistName,
                                                    duration: record.duration, album: record.albumName, maximumDurationDifference: maximumDurationDifference) else { continue }
                let key = record.id.map(String.init) ?? [record.trackName, record.artistName, record.albumName ?? "", String(record.duration ?? 0)].joined(separator: "|")
                ranked[key] = (record, score)
            }
        }
        if let data = try await fetch(URLRequest(url: makeURL("https://lrclib.net/api/get", exactItems))),
           let record = try? decoder.decode(LRCLIBRecord.self, from: data) {
            include([record])
            if record.hasWordSync == true, let yaml = record.lyricsfile,
               let parsed = LyricsParser.lyricsfile(yaml), parsed.isWordSynced, LyricsTimingQuality.isUsable(parsed, duration: request.duration),
               !ranked.isEmpty, !searchAlternatives { return Array(ranked.values) }
        }
        if !searchAlternatives && ranked.values.contains(where: { item in
            guard let lrc = item.0.syncedLyrics, let parsed = LyricsParser.lrc(lrc, duration: request.duration), parsed.isWordSynced else { return false }
            return LyricsTimingQuality.isUsable(parsed, duration: request.duration)
        }) { return Array(ranked.values) }
        let artist = LyricsMatch.searchArtist(request.artist)
        // Different catalogues spell edition delimiters and credits differently.
        // Searching the base title increases recall without relaxing validation.
        for title in titles.prefix(3) {
            let items = [URLQueryItem(name: "track_name", value: title), .init(name: "artist_name", value: artist)]
            guard let data = try await fetch(URLRequest(url: makeURL("https://lrclib.net/api/search", items))),
                  let records = try? decoder.decode([LRCLIBRecord].self, from: data) else { continue }
            include(records)
            if !searchAlternatives && ranked.values.contains(where: { item in
                guard item.0.hasWordSync == true, let yaml = item.0.lyricsfile,
                      let parsed = LyricsParser.lyricsfile(yaml), parsed.isWordSynced else { return false }
                return LyricsTimingQuality.isUsable(parsed, duration: request.duration)
            }) { break }
        }
        // The search payload is already bounded, but assistance inspects more
        // than one result. Bound CPU parsing too; no per-record network fetch.
        return Array(ranked.values.sorted { $0.1 > $1.1 }.prefix(24))
    }

    private func videoRequest(for request: LyricsTrackRequest) async throws -> LyricsTrackRequest? {
        guard let id = request.mediaID, id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil,
              let duration = request.duration, duration.isFinite, duration > 0 else { return nil }
        let url = makeURL("https://www.youtube.com/oembed", [
            .init(name: "url", value: "https://www.youtube.com/watch?v=" + id), .init(name: "format", value: "json")
        ])
        guard let data = try await fetch(URLRequest(url: url)),
              let response = try? decoder.decode(YouTubeOEmbed.self, from: data),
              let title = LyricsMatch.videoTitleCandidate(response.title, request: request) else { return nil }
        let actual = LyricsMatch.titleIdentity(title, artist: request.artist)
        let original = LyricsMatch.titleIdentity(request.title, artist: request.artist, album: request.album)
        guard actual != original else { return nil }
        return LyricsTrackRequest(title: title, artist: request.artist, duration: duration, mediaID: id)
    }

    private func fetch(_ original: URLRequest) async throws -> Data? {
        try Task.checkCancellation()
        let host = original.url?.host ?? ""
        if let until = retryAfterByHost[host], until > Date() { noteIncomplete(original); return nil }
        if let last = lastRequestByHost[host] {
            let delay = 0.3 - Date().timeIntervalSince(last)
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        }
        var request = original
        if let deadline = LyricLookupContext.readingDeadline {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { noteIncomplete(original); return nil }
            request.timeoutInterval = min(request.timeoutInterval, remaining)
        }
        request.setValue("MacBeats/1.9 (personal macOS lyrics application)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if host.hasSuffix("music.163.com") {
            request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        }
        lastRequestByHost[host] = Date()
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { try Task.checkCancellation(); noteIncomplete(original); return nil }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { noteIncomplete(original); return nil }
        if http.statusCode == 429 || http.statusCode == 503 {
            let seconds = Self.retryDelay(http.value(forHTTPHeaderField: "Retry-After"))
            retryAfterByHost[host] = Date().addingTimeInterval(seconds * Double.random(in: 1...1.3))
            noteIncomplete(original)
            return nil
        }
        if http.statusCode >= 500 { noteIncomplete(original); return nil }
        guard (200..<300).contains(http.statusCode) else { return nil }
        guard data.count <= 4_000_000 else { noteIncomplete(original); return nil }
        return data
    }

    /// Task-local identity follows child catalog tasks across actor suspension.
    /// Canceled/overlapping requests cannot add failures to another song's report.
    private func noteIncomplete(_ request: URLRequest) {
        guard let id = LyricLookupContext.identifier, var work = lookupWork[id], let url = request.url else { return }
        let targets: Set<LyricCatalogSource>
        switch url.host ?? "" {
        case "music.163.com", "interface3.music.163.com":
            targets = url.path.contains("search") ? [.netEase, .communityTTML] : [.netEase]
        case "lrclib.net": targets = [.lrclib]
        case "raw.githubusercontent.com": targets = [.communityTTML]
        case "api.betterlyrics.org": targets = url.path.hasPrefix("/qq/") ? [.qq] : [.betterLyricsTTML]
        default: targets = []
        }
        work.incomplete.formUnion(targets.intersection(work.providers))
        lookupWork[id] = work
    }

    private static func retryDelay(_ value: String?) -> TimeInterval {
        guard let value else { return 60 }
        if let seconds = Double(value), seconds.isFinite { return max(1, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value).map { max(1, $0.timeIntervalSinceNow) } ?? 60
    }

    private func makeURL(_ base: String, _ items: [URLQueryItem]) -> URL {
        var components = URLComponents(string: base)!
        components.queryItems = items
        return components.url!
    }

    private func policyCacheKey(_ request: LyricsTrackRequest, policy: LyricSourcePolicy) -> String { hash(cacheKey(request) + "|" + policy.rawValue) }

    private func cacheKey(_ request: LyricsTrackRequest) -> String {
        if let id = request.mediaID, id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil {
            return hash("youtube:" + id)
        }
        return requestKey(request)
    }

    private func requestKey(_ request: LyricsTrackRequest) -> String {
        let signature = [LyricsMatch.normalize(LyricsMatch.cleanTitle(request.title)),
                         LyricsMatch.normalize(LyricsMatch.cleanArtist(request.artist)),
                         LyricsMatch.normalize(request.album ?? ""),
                         request.duration.flatMap { $0.isFinite && $0 > 0 && $0 < 86_400 ? String(Int($0.rounded())) : nil } ?? "", request.mediaID ?? ""].joined(separator: "\u{1f}")
        return hash(signature)
    }

    private func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func cacheLifetime(_ entry: CacheEntry) -> TimeInterval {
        entry.policy == .bestAutomatic && !entry.lyrics.isWordSynced ? 120 : 14 * 24 * 3600
    }

    /// Track changes are infrequent, so a bounded scan avoids another timer or
    /// retained recency index. Eviction only drops RAM; disk proofs are rechecked.
    func trimMemoryCaches(at now: Date = Date()) {
        memory = memory.filter { now.timeIntervalSince($0.value.savedAt) < cacheLifetime($0.value) }
        misses = misses.filter { now.timeIntervalSince($0.value) < 300 }
        for key in memory.sorted(by: { $0.value.savedAt < $1.value.savedAt }).prefix(max(0, memory.count - Self.memoryLimit)).map(\.key) {
            memory.removeValue(forKey: key)
        }
        for key in misses.sorted(by: { $0.value < $1.value }).prefix(max(0, misses.count - Self.missLimit)).map(\.key) {
            misses.removeValue(forKey: key)
        }
    }

    var memoryCacheCounts: (timelines: Int, misses: Int) { (memory.count, misses.count) }

    private func remember(_ entry: CacheEntry, key: String) {
        memory[key] = entry
        misses.removeValue(forKey: key)
        trimMemoryCaches()
    }

    private func rememberMiss(_ key: String) {
        misses[key] = Date()
        trimMemoryCaches()
    }

    private func cacheIsUsable(_ entry: CacheEntry, for request: LyricsTrackRequest, policy: LyricSourcePolicy) -> Bool {
        // Automatic's ranked-search contract has its own schema. Older
        // fallback caches cannot certify that exact providers ran first.
        let expectedVersion = policy == .bestAutomatic ? 8 : 5
        let lifetime = cacheLifetime(entry)
        guard entry.version == expectedVersion, entry.policy == policy, Date().timeIntervalSince(entry.savedAt) < lifetime,
              LyricsTimingQuality.isUsable(entry.lyrics, duration: request.duration),
              !entry.lyrics.isWordSynced || LyricsTimingQuality.hasWordGranularity(entry.lyrics.lines) else { return false }
        return LyricsCacheIdentity.canReuse(stored: entry.request, for: request)
            || entry.matchedRequest.map { LyricsCacheIdentity.canReuse(stored: $0, for: request) } == true
    }

    private func readCache(_ key: String, for request: LyricsTrackRequest, policy: LyricSourcePolicy) -> CacheEntry? {
        let file = cacheDirectory.appendingPathComponent(key + ".json")
        guard let data = try? Data(contentsOf: file),
              let entry = try? decoder.decode(CacheEntry.self, from: data), cacheIsUsable(entry, for: request, policy: policy) else { return nil }
        return entry
    }

    private func save(_ lyrics: TimedLyrics, for request: LyricsTrackRequest, matchedRequest: LyricsTrackRequest? = nil, policy: LyricSourcePolicy) throws -> TimedLyrics {
        try Task.checkCancellation()
        let key = policyCacheKey(request, policy: policy)
        let entry = CacheEntry(version: policy == .bestAutomatic ? 8 : 5, policy: policy, savedAt: Date(), lyrics: lyrics, request: request, matchedRequest: matchedRequest)
        remember(entry, key: key)
        // A full disk or unavailable cache folder must not prevent live lyrics.
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(entry).write(to: cacheDirectory.appendingPathComponent(key + ".json"), options: .atomic)
        } catch { }
        return lyrics
    }

    /// NetEase eapi envelope: MD5 framing followed by AES-128-ECB/PKCS#7.
    /// MD5 is mandated by this wire protocol; it is not used for authentication.
    static func eapiForm(path: String, payload: [String: Any]) throws -> String {
        let jsonData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
        let json = String(decoding: jsonData, as: UTF8.self)
        let digest = Insecure.MD5.hash(data: Data(("nobody" + path + "use" + json + "md5forencrypt").utf8))
            .map { String(format: "%02x", $0) }.joined()
        let separator = "-36cd479b6b5-"
        let input = Data((path + separator + json + separator + digest).utf8)
        let key = Data("e82ckenh8dichen8".utf8)
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var count = 0
        let outputCapacity = output.count
        let status = output.withUnsafeMutableBytes { outputBytes in
            input.withUnsafeBytes { inputBytes in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, kCCKeySizeAES128, nil,
                            inputBytes.baseAddress, input.count, outputBytes.baseAddress, outputCapacity, &count)
                }
            }
        }
        guard status == kCCSuccess else { throw ProviderError.encryptionFailed }
        output.count = count
        return "params=" + output.map { String(format: "%02X", $0) }.joined()
    }

    private enum ProviderError: Error { case encryptionFailed }
}
