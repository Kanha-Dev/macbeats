import AppKit

@main struct WallpaperCategoryTests {
    @MainActor static func main() throws {
        let suite = "MacBeats.CategoryFixture." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let s = AppSettings(defaults: defaults)
        var checks = 0
        func expect(_ value: @autoclosure () -> Bool, _ message: String) { precondition(value(), message); checks += 1 }
        expect(!s.lyricModeWallpaperFollowsStyle, "Existing manual wallpaper remains fixed")
        s.lyricModeWallpaper = .matchLyrics
        expect(s.lyricModeWallpaperFollowsStyle, "Legacy Match lyrics migrates to following")
        s.lyricModeWallpaperFollowsStyle = false
        expect(!s.lyricModeWallpaperFollowsStyle, "Explicit fixed overrides legacy inference")
        for style in LyricVisualStyle.allCases {
            let resolved = s.resolveWallpaper(style: style, manual: .blackPaint, manualURL: nil, follows: true)
            expect(resolved.wallpaper.sceneStyle == style, "Each style gets its own default scene")
            expect(resolved.designVariant == 0, "Initial design is original")
            for variant in 0..<3 {
                s.setWallpaperSelection(.init(wallpaper: .scene(for: style), designVariant: variant), for: style)
                let result = s.resolveWallpaper(style: style, manual: .blackPaint, manualURL: nil, follows: true)
                expect(result.wallpaper.sceneStyle == style && result.designVariant == variant, "Per-category scene choice preserved")
                let fixed = s.resolveWallpaper(style: style, manual: .sceneVisual, manualURL: nil, manualVariant: 2, follows: false)
                expect(fixed.wallpaper == .sceneVisual && fixed.designVariant == 2, "Fixed appearance unaffected by active style")
            }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for index in 0..<14 {
            let image = folder.appendingPathComponent("image-\(index).png")
            try Data([0,1,2]).write(to: image)
            s.selectCategoryImage(image, for: .blueLock)
        }
        expect(s.categorizedWallpaperImages.count == 12, "Standalone category images bounded")
        let selected = s.resolveWallpaper(style: .blueLock, manual: .chocolate, manualURL: nil, follows: true)
        expect(selected.wallpaper == .custom && selected.url?.lastPathComponent == "image-13.png", "Latest custom selection resolves")
        let other = s.resolveWallpaper(style: .punkRocker, manual: .chocolate, manualURL: nil, follows: true)
        expect(other.wallpaper == .scenePunk, "Custom image stays in its category")
        let last = folder.appendingPathComponent("image-13.png")
        s.selectCategoryImage(last, for: .blueLock)
        expect(s.categorizedWallpaperImages.count == 12, "Repeated selection deduplicates")
        s.selectCategoryImage(last, for: .punkRocker)
        expect(s.categorizedWallpaperImages.count == 13, "Same image can belong to another category")
        let reload = AppSettings(defaults: defaults)
        expect(reload.resolveWallpaper(style: .punkRocker, manual: .blackPaint, manualURL: nil, follows: true).url?.resolvingSymlinksInPath() == last.resolvingSymlinksInPath(), "Category image persists across launch")
        var p = DisplayLyricModeProfile()
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String:Any]
        old.removeValue(forKey: "artworkChoices"); old.removeValue(forKey: "wallpaperFollowsStyle"); old.removeValue(forKey: "wallpaperDesignVariant")
        let previous = try JSONDecoder().decode(DisplayLyricModeProfile.self, from: JSONSerialization.data(withJSONObject: old))
        expect(previous.style == p.style && previous.wallpaperFollowsStyle == nil, "1.38 profiles decode unchanged")
        p.style = .blueLock
        p.wallpaperFollowsStyle = true; p.wallpaperDesignVariant = 50
        let sanitized = p.sanitized
        expect(sanitized.wallpaperDesignVariant == 2, "Profile fields sanitized")
        defaults.set(["lock|Blue Lock":"original"], forKey:"lyricArtworkSelectionsV139")
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sanitized)) as! [String:Any]
        legacy["artworkChoices"] = ["Blue Lock":"kinetic", "Punk Rocker":"cinematic"]
        legacy["futureField"] = ["keep":"unchanged"]
        defaults.set(try JSONSerialization.data(withJSONObject:["screen":legacy]),forKey:"displayLyricModeProfiles")
        defaults.set(try JSONSerialization.data(withJSONObject:legacy),forKey:"sharedDisplayLyricModeProfile")
        let revisionBefore = s.presentationRevision
        _ = AppSettings(defaults:defaults)
        expect(defaults.object(forKey:"lyricArtworkSelectionsV139") == nil,"Retired global art choices removed")
        let cleanedCollection = try JSONSerialization.jsonObject(with:defaults.data(forKey:"displayLyricModeProfiles")!) as! [String:[String:Any]]
        let cleaned = cleanedCollection["screen"]!
        expect(cleaned["artworkChoices"] == nil && (cleaned["futureField"] as? [String:String])?["keep"] == "unchanged","Retirement preserves unrelated nested fields")
        expect(cleaned["wallpaperDesignVariant"] as? Int == 2 && cleaned["wallpaperFollowsStyle"] as? Bool == true,"Wallpaper choices survive artwork retirement")
        let cleanedShared = try JSONSerialization.jsonObject(with:defaults.data(forKey:"sharedDisplayLyricModeProfile")!) as! [String:Any]
        expect(cleanedShared["artworkChoices"] == nil && cleanedShared["futureField"] != nil,"Shared display migration is narrow")
        expect(s.presentationRevision == revisionBefore,"Migration does not publish settings changes")
        let roundtrip = try JSONDecoder().decode(DisplayLyricModeProfile.self, from: JSONEncoder().encode(sanitized))
        expect(roundtrip == sanitized, "Display sync profile retains all new fields")
        s.styleWallpaperSelections = ["unknown":.init(wallpaper:.sceneBlueLock), "Blue Lock":.init(wallpaper:.sceneBlueLock,designVariant:-9)]
        expect(s.styleWallpaperSelections.count == 1 && s.wallpaperSelection(for:.blueLock).designVariant == 0, "Unknown categories rejected and design bounded")
        s.lyricModeImageFolders = (0..<40).map { LyricWallpaperFolder(id: "\($0)", name: "Folder", path: folder.path, bookmark: nil, styleCategories: ["Blue Lock","Punk Rocker"]) }
        expect(s.lyricModeImageFolders.count == 32 && s.lyricModeImageFolders[0].styleCategories?.count == 2, "Category folders persist and are bounded")
        print("PASS \(checks) wallpaper category, legacy migration, art preference and display profile checks")
    }
}
