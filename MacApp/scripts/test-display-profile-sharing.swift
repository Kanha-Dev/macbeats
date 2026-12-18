import AppKit

@main enum DisplayProfileSharingTests {
    @MainActor static func main() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let suite = "MacBeatsDisplaySharing.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        testRetiredArtworkCleanup(defaults)
        let settings = AppSettings(defaults: defaults)
        let a = DisplayDescriptor(id: "uuid:a", legacyID: "1", name: "Built-in", frame: .init(x: 0, y: 0, width: 1728, height: 1117), scale: 2, isPrimary: true, isBuiltIn: true)
        let b = DisplayDescriptor(id: "uuid:b", legacyID: "2", name: "Studio", frame: .init(x: -1920, y: 0, width: 1920, height: 1080), scale: 1)
        let future = DisplayDescriptor(id: "uuid:future", legacyID: "3", name: "Future portrait", frame: .init(x: 1728, y: 0, width: 900, height: 1600), scale: 2)
        settings.lockStyle = .divideInk; settings.lyricModeWallpaper = .redPaint; settings.lockFontScale = 1.2
        var first = settings.displayLyricModeProfile(for: a)
        first.style = .visual; first.clockStyle = .minimal; first.wallpaper = .blackPaint; first.fontScale = 0.9
        var second = settings.displayLyricModeProfile(for: b)
        second.style = .blueLock; second.clockStyle = .digital; second.wallpaper = .bluePaint; second.fontScale = 1.1
        second.autoSync = false; second.highlight = .init(NSColor(srgbRed: 0.2, green: 0.8, blue: 1, alpha: 1)); second.showLights = false
        settings.setDisplayLyricModeProfile(first, for: a.id); settings.setDisplayLyricModeProfile(second, for: b.id)
        let independent = settings.displayLyricModeProfiles
        var oldJSON = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as! [String: Any]
        oldJSON["artworkVariants"] = ["Blue Lock": "ink", "Punk Rocker": "kinetic"]
        let oldProfile = try! JSONDecoder().decode(DisplayLyricModeProfile.self, from: JSONSerialization.data(withJSONObject: oldJSON))
        precondition(oldProfile == first, "Retired 1.37 artwork choices must be ignored without changing the saved display appearance")
        let beforeInvalidEnable = settings.presentationRevision
        settings.setDisplaySettingsLinked(true)
        precondition(!settings.displaySettingsLinked && settings.presentationRevision == beforeInvalidEnable, "Sharing requires an explicit seed display")

        settings.setDisplaySettingsLinked(true, from: b)
        precondition(settings.displaySettingsLinked)
        sameAppearance(settings.displayLyricModeProfile(for: a), second)
        sameAppearance(settings.displayLyricModeProfile(for: b), second)
        precondition(settings.displayLyricModeProfile(for: a).displayName == a.name && settings.displayLyricModeProfile(for: b).displayName == b.name)
        precondition(settings.displayLyricModeProfiles == independent, "Enabling sharing must preserve every independent appearance")
        var shared = settings.displayLyricModeProfile(for: a)
        shared.style = .shinobi; shared.wallpaper = .custom; shared.customImagePath = "/fixture/shared-canvas.png"
        shared.customImageBookmark = Data("saved-shared-bookmark".utf8)
        shared.clockStyle = .manga; shared.clockPosition = .init(x: 0.7, y: 0.2); shared.fontScale = 1.4
        shared.controlsCollapsed = true; shared.showLights = true
        settings.setDisplayLyricModeProfile(shared, for: a.id)
        sameAppearance(settings.displayLyricModeProfile(for: b), shared)
        sameAppearance(settings.effectiveDisplayLyricModeProfile(forSavedID: b.id)!, shared)
        precondition(settings.effectiveDisplayLyricModeProfile(forSavedID: b.id)?.displayName == b.name)
        precondition(settings.effectiveDisplayLyricModeProfile(forSavedID: "unknown") == nil)
        precondition(settings.displayLyricModeProfiles == independent, "A shared edit must not overwrite saved per-monitor data")
        let reopened = AppSettings(defaults: defaults)
        precondition(reopened.displaySettingsLinked); sameAppearance(reopened.displayLyricModeProfile(for: a), shared)

        let revision = settings.presentationRevision
        settings.setDisplaySettingsLinked(true, from: a)
        settings.setDisplayLyricModeProfile(settings.displayLyricModeProfile(for: b), for: b.id)
        settings.ensureDisplayLyricModeProfile(for: a)
        settings.setDisplayLyricModeProfile(first, for: "")
        precondition(settings.presentationRevision == revision, "Repeated state/selection and invalid IDs must not write or reseed")

        // A new display receives the shared scene immediately. Registration
        // remembers its first scene once; later shared edits do not erase it.
        sameAppearance(settings.displayLyricModeProfile(for: future), shared)
        precondition(settings.displayLyricModeProfiles[future.id] == nil, "Reading a future display is not an implicit preferences write")
        settings.ensureDisplayLyricModeProfile(for: future)
        let registered = settings.displayLyricModeProfiles[future.id]!
        sameAppearance(registered, shared)
        precondition(settings.displayLyricModeProfiles[a.id] == independent[a.id] && settings.displayLyricModeProfiles[b.id] == independent[b.id])
        var offlineEdit = settings.effectiveDisplayLyricModeProfile(forSavedID: b.id)!
        offlineEdit.style = .alchemy; offlineEdit.clockStyle = .alchemy; offlineEdit.fontScale = 1.55
        settings.setDisplayLyricModeProfile(offlineEdit, for: b.id)
        sameAppearance(settings.displayLyricModeProfile(for: future), offlineEdit)
        let noOpRevision = settings.presentationRevision
        settings.ensureDisplayLyricModeProfile(for: future)
        precondition(settings.presentationRevision == noOpRevision && settings.displayLyricModeProfiles[future.id] == registered)
        precondition(reopened.effectiveDisplayLyricModeProfile(forSavedID: b.id)?.style == .alchemy, "An existing settings reader must refresh its shared-data cache")

        settings.setDisplaySettingsLinked(false)
        precondition(!settings.displaySettingsLinked)
        precondition(settings.displayLyricModeProfile(for: a) == independent[a.id] && settings.displayLyricModeProfile(for: b) == independent[b.id])
        precondition(settings.effectiveDisplayLyricModeProfile(forSavedID: b.id) == independent[b.id])
        precondition(settings.displayLyricModeProfile(for: future) == registered)
        precondition(settings.lockStyle == .divideInk && settings.lyricModeWallpaper == .redPaint && settings.lockFontScale == 1.2,
            "Monitor sharing must not edit normal lock-screen preferences")
        let disabledRevision = settings.presentationRevision; settings.setDisplaySettingsLinked(false)
        precondition(settings.presentationRevision == disabledRevision)
        settings.setDisplaySettingsLinked(true, from: a)
        sameAppearance(settings.displayLyricModeProfile(for: b), first)
        precondition(settings.displayLyricModeProfiles[future.id] == registered && settings.displayLyricModeProfiles[b.id] == independent[b.id])
        precondition(NSApp.windows.allSatisfy { !$0.isVisible })
        print("PASS display sharing: chosen-display seed, shared edits, independent restoration, disconnected/future names and appearance, one-time registration, saved-data cache refresh, no-op writes and lock-screen isolation; no windows or production preferences")
    }
    @MainActor static func testRetiredArtworkCleanup(_ defaults: UserDefaults) {
        let independentKey = "displayLyricModeProfiles", sharedKey = "sharedDisplayLyricModeProfile"
        let raw: [String: Any] = ["artworkVariants": ["Blue Lock": "ink"],
            "customImageBookmark": "unchanged-bookmark", "customImagePath": "/my/canvas.png",
            "future": ["nested": ["artworkVariants": "preserve nested names"], "nullable": NSNull()], "fontScale": 1.25]
        defaults.set(try! JSONSerialization.data(withJSONObject: ["uuid:old": raw]), forKey: independentKey)
        defaults.set(try! JSONSerialization.data(withJSONObject: raw), forKey: sharedKey)
        defaults.set(["Punk Rocker": "kinetic"], forKey: "lyricBackdropVariants")
        let settings = AppSettings(defaults: defaults)
        precondition(settings.presentationRevision == 0 && defaults.object(forKey: "lyricBackdropVariants") == nil)
        let profiles = try! JSONSerialization.jsonObject(with: defaults.data(forKey: independentKey)!) as! [String: [String: Any]]
        let shared = try! JSONSerialization.jsonObject(with: defaults.data(forKey: sharedKey)!) as! [String: Any]
        var expected = raw; expected.removeValue(forKey: "artworkVariants")
        precondition(NSDictionary(dictionary: profiles["uuid:old"]!).isEqual(to: expected))
        precondition(NSDictionary(dictionary: shared).isEqual(to: expected))
        let once = defaults.data(forKey: independentKey)!, sharedOnce = defaults.data(forKey: sharedKey)!
        _ = AppSettings(defaults: defaults)
        precondition(defaults.data(forKey: independentKey) == once && defaults.data(forKey: sharedKey) == sharedOnce)
        let malformed: [Data] = [Data("not json".utf8), Data("[]".utf8), Data("{\"\":{\"artworkVariants\":{}}}".utf8),
            Data("{\"uuid:bad\":2}".utf8), try! JSONSerialization.data(withJSONObject: Dictionary(uniqueKeysWithValues: (0..<65).map { ("uuid:\($0)", raw) })),
            Data(repeating: 32, count: 2_097_153)]
        for data in malformed {
            defaults.set(data, forKey: independentKey); _ = AppSettings(defaults: defaults)
            precondition(defaults.data(forKey: independentKey) == data, "Malformed/oversize profile collections must remain untouched")
        }
        for data in [Data("not json".utf8), Data("[]".utf8), Data(repeating: 32, count: 524_289)] {
            defaults.set(data, forKey: sharedKey); _ = AppSettings(defaults: defaults)
            precondition(defaults.data(forKey: sharedKey) == data)
        }
        defaults.removeObject(forKey: independentKey); defaults.removeObject(forKey: sharedKey)
    }
    static func sameAppearance(_ lhs: DisplayLyricModeProfile, _ rhs: DisplayLyricModeProfile) {
        var left = lhs, right = rhs; left.displayName = ""; right.displayName = ""
        precondition(left == right.sanitized, "Display appearance differs: \(left) vs \(right)")
    }
}
