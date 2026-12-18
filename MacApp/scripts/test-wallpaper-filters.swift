import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
@MainActor private final class GalleryFixtureWindow:NSWindow {
    override var isVisible:Bool {true}
    override var occlusionState:NSWindow.OcclusionState {[]}
}
@MainActor private final class StudioFixtureModel: ObservableObject {
    @Published var revision = 0
    let settings: AppSettings
    let displayID: String?
    init(settings: AppSettings, displayID: String?) {
        self.settings = settings; self.displayID = displayID
        settings.setWallpaperSelection(.init(wallpaper:.sceneBlueLock,designVariant:2),for:.blueLock)
        settings.lyricModeWallpaper = .sceneNaruto; settings.lyricModeWallpaperDesignVariant = 1
        if let displayID {
            var profile = DisplayLyricModeProfile()
            profile.style = .blueLock; profile.wallpaper = .sceneFullmetal
            profile.wallpaperDesignVariant = 1; profile.wallpaperFollowsStyle = true
            settings.setDisplayLyricModeProfile(profile,for:displayID)
        } else { settings.lyricModeWallpaperFollowsStyle = true }
        settings.changed = { [weak self] in self?.revision += 1 }
    }
    var followsStyle: Bool {
        get { displayID.flatMap { settings.effectiveDisplayLyricModeProfile(forSavedID:$0)?.wallpaperFollowsStyle } ?? settings.lyricModeWallpaperFollowsStyle }
        set {
            if let displayID, var profile=settings.effectiveDisplayLyricModeProfile(forSavedID:displayID) {
                profile.wallpaperFollowsStyle = newValue; settings.setDisplayLyricModeProfile(profile,for:displayID)
            } else { settings.lyricModeWallpaperFollowsStyle = newValue }
        }
    }
    var manual: MacBeatsWallpaperSelectionAdapter {
        .init(scopeID:displayID ?? "global-fixture",read:{
            if let displayID=self.displayID, var profile=self.settings.effectiveDisplayLyricModeProfile(forSavedID:displayID) {
                let selected=profile.wallpaper; profile.wallpaper = .custom
                return (selected,profile.customImagePath,profile.wallpaperURL)
            }
            return (self.settings.lyricModeWallpaper,self.settings.lyricModeWallpaperPath,self.settings.lyricModeCustomImageURL)
        },selectWallpaper:{self.select($0,variant:0)},selectImage:{_ in},lyricStyle:{.blueLock},designVariant:{
            self.displayID.flatMap { self.settings.effectiveDisplayLyricModeProfile(forSavedID:$0)?.wallpaperDesignVariant } ?? self.settings.lyricModeWallpaperDesignVariant
        },selectDesign:{self.select($0,variant:$1)})
    }
    private func select(_ wallpaper:LyricModeWallpaper,variant:Int) {
        if let displayID, var profile=settings.effectiveDisplayLyricModeProfile(forSavedID:displayID) {
            profile.wallpaper=wallpaper;profile.wallpaperDesignVariant=variant;settings.setDisplayLyricModeProfile(profile,for:displayID)
        } else { settings.lyricModeWallpaper=wallpaper;settings.lyricModeWallpaperDesignVariant=variant }
    }
}
@MainActor private struct StudioFixture: View {
    @ObservedObject var model: StudioFixtureModel
    var body: some View {
        BeatsWallpaperStudio(settings:model.settings,artwork:nil,lyricStyle:.blueLock,
            followsStyle:Binding(get:{model.followsStyle},set:{model.followsStyle=$0}),manual:model.manual,onChange:{model.revision += 1})
            .padding(16).frame(width:640,height:640,alignment:.topLeading).environment(\.macBeatsTheme,.spiderman)
    }
}
@main @MainActor enum WallpaperFilterProof {
    static var checks=0
    static func expect(_ value:Bool,_ message:String)throws {checks+=1;if !value{throw NSError(domain:"WallpaperFilterProof",code:1,userInfo:[NSLocalizedDescriptionKey:message])}}
    static func main()async throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited);NSApp.appearance=NSAppearance(named:.darkAqua)
        let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:temp)}
        let defaults=UserDefaults(suiteName:UUID().uuidString)!,settings=AppSettings(defaults:defaults),worker=WallpaperLibraryWorker()
        var changes=0;settings.changed={changes+=1};settings.lockStyle = .spiderVerse
        let image=temp.appendingPathComponent("Imported.png");try makeImage(at:image,width:640,height:400,type:UTType.png.identifier)
        let window=GalleryFixtureWindow(contentRect:.init(x:-18000,y:-18000,width:640,height:470),styleMask:[.borderless],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false;defer{window.contentView=nil;window.close()}
        let gallery=MacBeatsWallpaperGalleryView(settings:settings,onChange:{},worker:worker,resourceDirectory:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Resources"))
        gallery.frame = .init(x:0,y:0,width:640,height:470);window.contentView=gallery;gallery.configure(artwork:nil,accent:.systemOrange);settle(gallery);gallery.updateActivity()
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        let categories=["all","scenes","media","imports"],titles=["Recommended","Style wallpapers","Album & solid","Imported folders"]
        let strip=find(gallery,id:"wallpaper-collection-choices") as! MacBeatsNativeChoiceGroup
        for (id,title) in zip(categories,titles) {let button=find(strip,id:"native-choice-"+id) as! NSButton;try expect(button.title==title,"Ordered category label");try expect(button.accessibilityPerformPress(),"Native category action")}
        try expect(findPopup(gallery)==nil,"No wallpaper collection popup")
        let startChanges=changes
        for (category,count) in [("all",6),("scenes",14),("media",2),("imports",0)] {
            let button=find(strip,id:"native-choice-"+category) as! NSButton;_ = button.accessibilityPerformPress();settle(gallery)
            try expect(gallery.galleryItemCount==count,"Correct category membership \(category)")
            try expect(Set(gallery.wallpaperChoiceIDs).count==count,"No duplicate stable record IDs")
            let saved=gallery.wallpaperChoiceIDs;_ = button.accessibilityPerformPress();try expect(saved==gallery.wallpaperChoiceIDs,"Repeated category is a no-op")
            try snapshot(gallery,to:out.appendingPathComponent("filter-"+category+"-2x.png"))
        }
        try expect(changes==startChanges,"Browsing filters does not change preferences")
        _ = (find(strip,id:"native-choice-scenes") as! NSButton).accessibilityPerformPress()
        let styleStrip = find(gallery,id:"wallpaper-style-category-choices") as! MacBeatsNativeChoiceGroup
        try expect(styleStrip.choiceIDs == ["original"] + LyricVisualStyle.allCases.map(\.rawValue), "Original is first inside Style wallpapers, followed by seventeen existing lyric categories")
        try expect(strip.choiceIDs == categories && !strip.choiceIDs.contains("original"), "Original is not a separate top-level collection")
        var expectedSceneIDs: [String] = []
        for style in LyricVisualStyle.allCases {
            _ = (find(styleStrip,id:"native-choice-"+style.rawValue) as! NSButton).accessibilityPerformPress(); settle(gallery)
            let ids = (0..<3).map { builtinID(.scene(for:style),$0) }
            try expect(gallery.wallpaperChoiceIDs == ids, "Each style category preserves its exact three design IDs")
            expectedSceneIDs += gallery.wallpaperChoiceIDs
        }
        try expect(expectedSceneIDs.count == 51 && Set(expectedSceneIDs).count == 51, "All fifty-one scene designs remain available once")
        _ = (find(styleStrip,id:"native-choice-"+LyricVisualStyle.blueLock.rawValue) as! NSButton).accessibilityPerformPress(); settle(gallery)
        let fixedTile=revealTile(gallery,id:"gallery-choice-builtin:Blue Lock · Ego chamber")!
        try expect(fixedTile.accessibilityLabel()=="Striker tunnel · Blue Lock · Built-in artwork","Fixed scene caption does not promise a wallpaper-selected clock")
        settings.setWallpaperSelection(.init(wallpaper:.sceneBlueLock,designVariant:2),for:.blueLock)
        let followedChoice = settings.wallpaperSelection(for:.blueLock)
        _ = (find(styleStrip,id:"native-choice-original") as! NSButton).accessibilityPerformPress(); settle(gallery)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        try expect(gallery.galleryItemCount == 14 && Set(gallery.wallpaperChoiceIDs) == Set(LyricModeWallpaper.allCases.filter{$0.resourceName != nil}.map{"builtin:"+$0.rawValue}), "Original contains exactly all fourteen preserved paints")
        try expect(allButtons(gallery).filter{["Choose image…","Add folder…"].contains($0.title)}.allSatisfy{ $0.isHiddenOrHasHiddenAncestor }, "Original is a paint collection; category imports remain elsewhere")
        for width: CGFloat in [640,472,320] {
            window.setContentSize(.init(width:width,height:530)); gallery.setFrameSize(.init(width:width,height:530)); settle(gallery)
            try expect(gallery.bounds.contains(styleStrip.convert(styleStrip.bounds,to:gallery)), "Nested eighteen-category strip stays within narrow gallery")
            try expect(styleStrip.choiceIDs.count == 18, "Narrow layouts retain every category in the native horizontal strip")
            try snapshot(gallery,to:out.appendingPathComponent("style-original-"+String(Int(width))+"-2x.png"))
        }
        guard let blue=revealTile(gallery,id:"gallery-choice-builtin:Blue paint") else {
            let debug: [String: Any] = ["records":gallery.wallpaperChoiceIDs,"scrolls":allScrollViews(gallery).map{["clip":NSStringFromRect($0.contentView.bounds),"document":NSStringFromRect($0.documentView?.bounds ?? .zero)]},"buttons":allButtons(gallery).map{["id":$0.identifier?.rawValue ?? "", "frame":NSStringFromRect($0.convert($0.bounds,to:gallery)),"visible":NSStringFromRect($0.visibleRect)]}]
            try JSONSerialization.data(withJSONObject:debug,options:.prettyPrinted).write(to:out.appendingPathComponent("selection-failure.json"))
            throw NSError(domain:"WallpaperFilterProof",code:2,userInfo:[NSLocalizedDescriptionKey:"Blue paint did not become visible"])
        }
        _ = blue.accessibilityPerformPress();try expect(settings.lyricModeWallpaper == .bluePaint,"Actual nested Original native tile selection persists")
        try expect(settings.wallpaperSelection(for:.blueLock) == followedChoice,"Original manual choice does not overwrite a followed style preference")
        _ = (find(strip,id:"native-choice-all") as! NSButton).accessibilityPerformPress();settle(gallery)
        let matchedTile=revealTile(gallery,id:"gallery-choice-builtin:Match lyric style")!
        try expect(matchedTile.accessibilityLabel()=="Match lyrics · Follow the current lyric-style category","Recommended Match tile explains automatic category matching")
        _ = (find(strip,id:"native-choice-imports") as! NSButton).accessibilityPerformPress();settle(gallery)
        try await gallery.importImage(image);try expect(gallery.wallpaperCollectionID=="imports","Standalone imports become reachable")
        let selected="file:"+image.standardizedFileURL.path;try expect(gallery.wallpaperChoiceIDs.contains(selected),"Imported selected file keeps stable ID")
        for category in categories { _ = (find(strip,id:"native-choice-"+category) as! NSButton).accessibilityPerformPress();gallery.configure(artwork:nil,accent:.systemOrange);try expect(settings.lyricModeWallpaper == .custom && settings.lyricModeCustomImageURL?.standardizedFileURL==image.standardizedFileURL,"Filtering preserves custom selection") }
        try gallery.importFolder(temp);try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        let folderID=settings.lyricModeImageFolders[0].id
        try expect(gallery.wallpaperCollectionID==folderID && strip.selectedChoiceID=="imports","Folder drilling preserves group and UUID")
        let folderStrip=find(gallery,id:"wallpaper-folder-choices") as! MacBeatsNativeChoiceGroup
        try expect(!folderStrip.isHidden && folderStrip.selectedChoiceID==folderID,"Native folder strip shows selected folder")
        try expect(gallery.wallpaperChoiceIDs==[selected],"Duplicate standalone/folder image has one record")
        for width:CGFloat in [640,472,320] {
            window.setContentSize(.init(width:width,height:530));gallery.setFrameSize(.init(width:width,height:530));settle(gallery)
            for button in allButtons(gallery) where ["Choose image…","Add folder…"].contains(button.title) {try expect(gallery.bounds.contains(button.convert(button.bounds,to:gallery)),"Import toolbar remains bounded");try expect(button.bounds.height>=28,"Native action retains hit area")}
            try snapshot(gallery,to:out.appendingPathComponent("imports-"+String(Int(width))+"-2x.png"))
        }
        let decodes=await worker.decodeCount,ids=gallery.wallpaperChoiceIDs
        for _ in 0..<50 {gallery.configure(artwork:nil,accent:.systemOrange)}
        let nextDecodes=await worker.decodeCount
        try expect(ids==gallery.wallpaperChoiceIDs && decodes==nextDecodes,"Ordinary playback samples keep gallery work bounded")
        let remove=allButtons(gallery).first{$0.accessibilityLabel()=="Remove folder from the library"}!;_ = remove.sendAction(remove.action!,to:remove.target)
        try expect(settings.lyricModeImageFolders.isEmpty && FileManager.default.fileExists(atPath:image.path),"Removing folder preserves original image")
        gallery.isHidden=true;gallery.updateActivity();try expect(gallery.pendingThumbnailCount==0,"Hidden gallery cancels thumbnails")
        // Use the actual category adapter and native tiles. Folder tags share a
        // library identity; removing one tag must never remove another category.
        let categoryGallery=MacBeatsWallpaperGalleryView(settings:settings,onChange:{},worker:worker,
            selectionAdapter:categoryAdapter(settings,.blueLock))
        categoryGallery.frame = .init(x:0,y:0,width:640,height:470)
        window.setContentSize(categoryGallery.frame.size);window.contentView=categoryGallery
        categoryGallery.configure(artwork:nil,accent:.systemBlue);settle(categoryGallery);categoryGallery.updateActivity()
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        let blueIDs=(0..<3).map{builtinID(.sceneBlueLock,$0)}
        try expect(categoryGallery.wallpaperChoiceIDs==blueIDs,"Blue Lock category has exactly three ordered design IDs")
        let thirdDesign=revealTile(categoryGallery,id:"gallery-choice-"+blueIDs[2])!
        try expect(thirdDesign.accessibilityPerformPress(),"Native category design tile action")
        categoryGallery.configure(artwork:nil,accent:.systemBlue)
        try expect(settings.wallpaperSelection(for:.blueLock)==StyleWallpaperSelection(wallpaper:.sceneBlueLock,designVariant:2),"Third design persists its exact category")
        let resolvedDesign=settings.resolveWallpaper(style:.blueLock,manual:.chocolate,manualURL:nil,follows:true)
        try expect(resolvedDesign.wallpaper == .sceneBlueLock && resolvedDesign.designVariant==2,"Automatic category resolve uses selected native design")
        try snapshot(categoryGallery,to:out.appendingPathComponent("category-blue-lock-design-3-2x.png"))
        try await categoryGallery.importImage(image)
        try expect(settings.wallpaperSelection(for:.blueLock).wallpaper == .custom,"Category custom image persists")
        try expect(settings.categorizedWallpaperImages.contains{$0.category==LyricVisualStyle.blueLock.rawValue && $0.path==image.path},"Custom image is tagged with its exact style")
        try expect(settings.resolveWallpaper(style:.blueLock,manual:.chocolate,manualURL:nil,follows:true).url?.standardizedFileURL==image.standardizedFileURL,"Automatic category custom image resolves")
        try categoryGallery.importFolder(temp)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        let sharedFolderID=settings.lyricModeImageFolders[0].id
        try expect(settings.lyricModeImageFolders[0].styleCategories==[LyricVisualStyle.blueLock.rawValue],"Adding category folder tags its existing library identity")
        try expect(categoryGallery.wallpaperChoiceIDs==blueIDs+[selected],"Category image and folder duplicate appears only once")
        categoryGallery.configureSelection(categoryAdapter(settings,.haikyuu));categoryGallery.configure(artwork:nil,accent:.systemOrange);settle(categoryGallery)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        let haikyuuIDs=(0..<3).map{builtinID(.sceneHaikyuu,$0)}
        try expect(categoryGallery.wallpaperChoiceIDs==haikyuuIDs,"Other category cannot see standalone image or untagged folder")
        try categoryGallery.importFolder(temp)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        try expect(settings.lyricModeImageFolders.count==1 && settings.lyricModeImageFolders[0].id==sharedFolderID,"Tagging existing folder never duplicates library identity")
        try expect(Set(settings.lyricModeImageFolders[0].styleCategories ?? [])==Set([LyricVisualStyle.blueLock.rawValue,LyricVisualStyle.haikyuu.rawValue]),"Shared folder retains both category tags")
        try expect(categoryGallery.wallpaperChoiceIDs==haikyuuIDs+[selected],"Second category sees its tagged folder")
        let removeHaikyuu=allButtons(categoryGallery).first{$0.accessibilityLabel()=="Remove folder from Haikyuu wallpapers"}!
        _ = removeHaikyuu.sendAction(removeHaikyuu.action!,to:removeHaikyuu.target)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        try expect(settings.lyricModeImageFolders.count==1 && settings.lyricModeImageFolders[0].styleCategories==[LyricVisualStyle.blueLock.rawValue],"Category removal only untags current category")
        try expect(categoryGallery.wallpaperChoiceIDs==haikyuuIDs,"Old scan cannot restore removed category membership")
        try snapshot(categoryGallery,to:out.appendingPathComponent("category-haikyuu-after-untag-2x.png"))
        categoryGallery.configureSelection(categoryAdapter(settings,.blueLock));categoryGallery.configure(artwork:nil,accent:.systemBlue);settle(categoryGallery)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        try expect(categoryGallery.wallpaperChoiceIDs==blueIDs+[selected],"Other category and custom selection survive removing shared tag")
        let blueFolderStrip=find(categoryGallery,id:"wallpaper-folder-choices") as! MacBeatsNativeChoiceGroup
        _ = (find(blueFolderStrip,id:"native-choice-"+sharedFolderID) as! NSButton).accessibilityPerformPress()
        let removeBlue=allButtons(categoryGallery).first{$0.accessibilityLabel()=="Remove folder from Blue Lock wallpapers"}!
        _ = removeBlue.sendAction(removeBlue.action!,to:removeBlue.target)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        try expect(settings.lyricModeImageFolders.count==1 && settings.lyricModeImageFolders[0].styleCategories==[],"Removing final category preserves global library folder")
        try expect(FileManager.default.fileExists(atPath:image.path),"Category removal preserves original image file")
        categoryGallery.configureSelection(nil);categoryGallery.configure(artwork:nil,accent:.systemOrange);settle(categoryGallery)
        try await waitUntil{categoryGallery.hasCompletedLibraryScan && categoryGallery.pendingThumbnailCount==0}
        let globalFolderStrip=find(categoryGallery,id:"wallpaper-folder-choices") as! MacBeatsNativeChoiceGroup
        _ = (find(globalFolderStrip,id:"native-choice-"+sharedFolderID) as! NSButton).accessibilityPerformPress()
        try expect(categoryGallery.wallpaperChoiceIDs==[selected],"Untagged shared folder remains usable in global library")
        try expect(allButtons(categoryGallery).contains{$0.accessibilityLabel()=="Remove folder from the library"},"Global removal label retains its distinct meaning")
        categoryGallery.isHidden=true;categoryGallery.updateActivity()
        try expect(categoryGallery.pendingThumbnailCount==0,"Hidden category gallery cancels thumbnails")
        // Exercise the new nested All wallpapers route independently of a fixed
        // category adapter. Its folder row must never escape into the global library.
        let unrelatedFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:unrelatedFolder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:unrelatedFolder) }
        let unrelatedImage = unrelatedFolder.appendingPathComponent("Unrelated.png")
        try makeImage(at:unrelatedImage,width:400,height:640,type:UTType.png.identifier)
        settings.lyricModeImageFolders += [.init(id:"unrelated-folder",name:"Unrelated",path:unrelatedFolder.path,bookmark:nil,styleCategories:nil)]
        window.contentView=gallery;gallery.isHidden=false;gallery.configure(artwork:nil,accent:.systemBlue);settle(gallery);gallery.updateActivity()
        _ = (find(strip,id:"native-choice-scenes") as! NSButton).accessibilityPerformPress()
        _ = (find(styleStrip,id:"native-choice-"+LyricVisualStyle.blueLock.rawValue) as! NSButton).accessibilityPerformPress();settle(gallery)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        try expect(gallery.wallpaperChoiceIDs==blueIDs+[selected],"Nested style route includes only that category's standalone custom image")
        try gallery.importFolder(temp)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        let nestedFolders=find(gallery,id:"wallpaper-folder-choices") as! MacBeatsNativeChoiceGroup
        try expect(nestedFolders.choiceIDs == ["all-folders",sharedFolderID],"Nested category folder list excludes unrelated global folders")
        _ = (find(nestedFolders,id:"native-choice-all-folders") as! NSButton).accessibilityPerformPress();settle(gallery)
        try expect(strip.selectedChoiceID=="scenes" && styleStrip.selectedChoiceID==LyricVisualStyle.blueLock.rawValue,"Inner All folders retains the Style wallpapers category")
        try expect(gallery.wallpaperChoiceIDs==blueIDs+[selected],"Inner All folders retains category designs and deduplicated custom membership")
        // The top-level Imported folders action has the same internal source ID
        // as the inner All folders choice, but must explicitly leave the category.
        _ = (find(strip,id:"native-choice-imports") as! NSButton).accessibilityPerformPress();settle(gallery)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        try expect(strip.selectedChoiceID=="imports" && styleStrip.isHidden,"Top-level Imported folders exits nested style scope even for the same source ID")
        try expect(nestedFolders.choiceIDs.contains("unrelated-folder") && gallery.wallpaperChoiceIDs.contains("file:"+unrelatedImage.standardizedFileURL.path),"Global imports remain reachable and include the unrelated folder")
        _ = (find(strip,id:"native-choice-scenes") as! NSButton).accessibilityPerformPress();settle(gallery)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        _ = (find(nestedFolders,id:"native-choice-"+sharedFolderID) as! NSButton).accessibilityPerformPress();settle(gallery)
        let scopedRemove=allButtons(gallery).first{$0.accessibilityLabel()=="Remove folder from Blue Lock wallpapers"}!
        _ = scopedRemove.sendAction(scopedRemove.action!,to:scopedRemove.target)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        try expect(settings.lyricModeImageFolders.count==2 && settings.lyricModeImageFolders.first{$0.id==sharedFolderID}?.styleCategories==[],"Nested removal untags the category without deleting the global folder")
        try expect(FileManager.default.fileExists(atPath:image.path) && FileManager.default.fileExists(atPath:unrelatedImage.path),"Nested removal preserves every original file")
        try snapshot(gallery,to:out.appendingPathComponent("nested-blue-lock-library-2x.png"))
        gallery.isHidden=true;gallery.updateActivity()
        try await studioSelectionProof(out:out)
        // Direct lifecycle proof: the run loop still holds this timer when
        // its unattached view owner releases, so only deinit can invalidate it.
        weak var releasedClock:MacBeatsClockGalleryView?
        var timerWasRegistered=false
        let retainedClockTimer:Timer=autoreleasepool {
            let clock=MacBeatsClockGalleryView(frame:.init(x:0,y:0,width:640,height:380))
            releasedClock=clock;clock.resume()
            let timer=Mirror(reflecting:clock).children.first{$0.label=="minuteTimer"}!.value as! Timer
            timerWasRegistered=timer.isValid;return timer
        }
        try await waitUntil{releasedClock==nil}
        try expect(timerWasRegistered,"Captured minute timer was actually registered")
        try expect(!retainedClockTimer.isValid,"Releasing clock gallery invalidates timer retained by run loop")
        let report:[String:Any]=["passed":true,"checks":checks,"categories":titles,"styleScenes":17,"styleDesigns":51,"categoryDesignChoices":3,"nestedOriginalPaints":14,"topLevelCollections":4,"styleCategoryCount":18,"nestedStyleFolderScopePreserved":true,"sameIDGlobalImportsExit":true,"nestedRemovalOnlyUntags":true,"exactCategoryDesignPersistence":true,"categoryImageAndFolderTagging":true,"crossCategoryRemovalPreservesSharedFolder":true,"nativePopups":0,"mainWidths":[640,472,320],"stableRecordIDs":true,"customSelectionPreserved":true,"folderDrilling":true,"releasedClockGalleryTimerInvalidated":true,"clockCaptionSemantics":true,"browseChangesPreferences":false,"windowsPresented":false,"productionPreferencesChanged":false]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"));print("PASS wallpaper filters: \(checks) checks")
    }
    static func builtinID(_ wallpaper:LyricModeWallpaper,_ variant:Int)->String {
        "builtin:"+wallpaper.rawValue+(variant==0 ? "":"|design:\(variant)")
    }
    static func studioSelectionProof(out:URL) async throws {
        for displayID in [nil,"fixture-display"] as [String?] {
            let suite="MacBeats.StudioFixture."+UUID().uuidString
            let defaults=UserDefaults(suiteName:suite)!,settings=AppSettings(defaults:defaults)
            defer { defaults.removePersistentDomain(forName:suite) }
            let model=StudioFixtureModel(settings:settings,displayID:displayID)
            let followed=settings.wallpaperSelection(for:.blueLock),globalWallpaper=settings.lyricModeWallpaper
            let window=GalleryFixtureWindow(contentRect:.init(x:-18000,y:-18000,width:640,height:640),styleMask:[.borderless],backing:.buffered,defer:false)
            window.isReleasedWhenClosed=false;defer {window.contentView=nil;window.close()}
            var host=NSHostingView(rootView:StudioFixture(model:model));window.contentView=host;settle(host)
            let categories=find(host,id:"wallpaper-style-categories") as! MacBeatsNativeChoiceGroup
            try expect(categories.choiceIDs.first=="original" && categories.selectedChoiceID==LyricVisualStyle.blueLock.rawValue,"Following opens the active lyric category with Original available first")
            try expect(find(host,id:"wallpaper-original-paints")==nil,"Studio has no separate Original paints action")
            _ = (find(categories,id:"native-choice-original") as! NSButton).accessibilityPerformPress();settle(host)
            let original=findType(host,MacBeatsWallpaperGalleryView.self)!
            try expect(original.galleryItemCount==14,"Hosted Original category exposes all fourteen native paint tiles")
            try await waitUntil { original.hasCompletedLibraryScan && original.pendingThumbnailCount==0 }
            let white=revealTile(original,id:"gallery-choice-builtin:White paint")!
            try expect(white.accessibilityPerformPress(),"Actual hosted paint tile accepts selection")
            settle(host)
            try expect(!model.followsStyle,"Original selection disables automatic wallpaper following")
            let chosen=displayID.flatMap {settings.effectiveDisplayLyricModeProfile(forSavedID:$0)?.wallpaper} ?? settings.lyricModeWallpaper
            try expect(chosen == .whitePaint,"Original selection updates the correct global or per-display manual adapter")
            try expect(settings.wallpaperSelection(for:.blueLock)==followed,"Original selection preserves the existing followed category preference")
            if displayID != nil { try expect(settings.lyricModeWallpaper==globalWallpaper,"Per-display Original selection leaves global wallpaper untouched") }
            let revision=model.revision
            _ = white.accessibilityPerformPress();settle(host)
            try expect(model.revision==revision,"Repeated selected paint is a no-op")
            try snapshot(host,to:out.appendingPathComponent(displayID == nil ? "studio-original-global-2x.png":"studio-original-display-2x.png"))
            window.contentView=nil
            host=NSHostingView(rootView:StudioFixture(model:model));window.contentView=host;settle(host)
            let reopened=find(host,id:"wallpaper-style-categories") as! MacBeatsNativeChoiceGroup
            try expect(reopened.selectedChoiceID=="original","Reopening a fixed paint starts in its Original category")
            _ = (find(reopened,id:"native-choice-"+LyricVisualStyle.blueLock.rawValue) as! NSButton).accessibilityPerformPress();settle(host)
            model.revision += 1;settle(host)
            try expect(reopened.selectedChoiceID==LyricVisualStyle.blueLock.rawValue,"An explicit category remains selected across model updates")
            window.contentView=nil
        }
    }
    static func findType<T:NSView>(_ view:NSView,_ type:T.Type)->T? {
        (view as? T) ?? view.subviews.lazy.compactMap {findType($0,type)}.first
    }
    static func categoryAdapter(_ settings:AppSettings,_ style:LyricVisualStyle)->MacBeatsWallpaperSelectionAdapter {
        .init(scopeID:"test-category|"+style.rawValue,read:{
            let selected=settings.wallpaperSelection(for:style)
            let resolved=settings.resolveWallpaper(style:style,manual:.chocolate,manualURL:nil,follows:true)
            return (selected.wallpaper,selected.imagePath,resolved.url)
        },selectWallpaper:{settings.setWallpaperSelection(.init(wallpaper:$0),for:style)},
        selectImage:{settings.selectCategoryImage($0,for:style)},lyricStyle:{style},
        designVariant:{settings.wallpaperSelection(for:style).designVariant},
        selectDesign:{settings.setWallpaperSelection(.init(wallpaper:$0,designVariant:$1),for:style)},category:{style})
    }
    static func waitUntil(_ predicate:@MainActor () -> Bool) async throws {
        for _ in 0..<200 {if predicate(){return};settle(NSView());try await Task.sleep(nanoseconds:10_000_000)}
        preconditionFailure("native gallery work did not complete")
    }
    static func settle(_ view:NSView){view.layoutSubtreeIfNeeded();RunLoop.main.run(until:Date().addingTimeInterval(0.015));view.layoutSubtreeIfNeeded()}
    static func find(_ view:NSView,id:String)->NSView?{if view.identifier?.rawValue==id{return view};return view.subviews.lazy.compactMap{find($0,id:id)}.first}
    static func allScrollViews(_ view:NSView)->[NSScrollView]{((view as? NSScrollView).map{[$0]} ?? [])+view.subviews.flatMap(allScrollViews)}
    static func allButtons(_ view:NSView)->[NSButton]{((view as? NSButton).map{[$0]} ?? [])+view.subviews.flatMap(allButtons)}
    static func findPopup(_ view:NSView)->NSPopUpButton?{if let value=view as? NSPopUpButton{return value};return view.subviews.lazy.compactMap{findPopup($0)}.first}
    static func revealTile(_ view:NSView,id:String)->NSButton? {
        guard let scroll=allScrollViews(view).first(where:{$0.documentView is NSCollectionView}) else{return nil}
        let maximum=max(0,(scroll.documentView?.bounds.height ?? 0)-scroll.contentView.bounds.height)
        let step=max(32,scroll.contentView.bounds.height*0.7)
        var y:CGFloat=0
        while y<=maximum+step {
            scroll.contentView.scroll(to:NSPoint(x:0,y:min(y,maximum)));scroll.reflectScrolledClipView(scroll.contentView);settle(view)
            // NSCollectionView retains offscreen reusable items after reflow.
            // Match the current visible tile rather than an older hidden twin.
            for button in allButtons(view) where button.identifier?.rawValue == id && !button.visibleRect.isEmpty {
                button.scrollToVisible(button.bounds);settle(view)
                let visible=button.visibleRect.intersection(button.bounds)
                if visible.width>24 && visible.height>24 {return button}
            }
            y+=step
        }
        return nil
    }
    static func tileImageHash(_ view:NSView,id:String)throws->SHA256.Digest {
        guard let tile=find(view,id:id),let picture=tile.subviews.compactMap({$0 as? NSImageView}).first,
              let image=picture.image?.cgImage(forProposedRect:nil,context:nil,hints:nil) else {fatalError("actual thumbnail pixels missing")}
        return SHA256.hash(data:NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!)
    }
    static func click(_ window:NSWindow,button:NSButton)throws {
        let rect=button.visibleRect.intersection(button.bounds);precondition(rect.width>30 && rect.height>30)
        let point=button.convert(NSPoint(x:rect.midX,y:rect.midY),to:nil),now=ProcessInfo.processInfo.systemUptime
        for kind:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
            let event=NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:now,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            window.sendEvent(event)
        }
    }
    static func arrowRight(_ window:NSWindow)throws {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:124)!
        window.sendEvent(event)
    }
    static func snapshot(_ view:NSView,to url:URL,scale:CGFloat=2,background:NSColor?=nil)throws {
        settle(view);let size=view.bounds.size
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        image.size=size;view.cacheDisplay(in:view.bounds,to:image)
        // The production gallery is transparent over the app theme. Composite
        // this standalone capture onto dark ink for faithful preview viewing.
        var backdrop=NSColor(white:0.045,alpha:1)
        if let background {view.effectiveAppearance.performAsCurrentDrawingAppearance{backdrop=background.usingColorSpace(.sRGB) ?? backdrop}}
        try NSBitmapImageRep(cgImage:opaque(image.cgImage!,background:backdrop)).representation(using:.png,properties:[:])!.write(to:url)
    }
    static func opaque(_ image:CGImage,background:NSColor=NSColor(white:0.045,alpha:1))->CGImage {
        let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(background.cgColor);context.fill(CGRect(x:0,y:0,width:image.width,height:image.height))
        context.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));return context.makeImage()!
    }
    static func makeImage(at url:URL,width:Int,height:Int,type:String,orientation:Int=1,base:NSColor = .systemBlue)throws {
        let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(base.cgColor);context.fill(CGRect(x:0,y:0,width:width,height:height))
        context.setFillColor(NSColor.systemOrange.cgColor);context.fill(CGRect(x:0,y:0,width:width/3,height:height))
        let destination=CGImageDestinationCreateWithURL(url as CFURL,type as CFString,1,nil)!
        CGImageDestinationAddImage(destination,context.makeImage()!,[kCGImagePropertyOrientation:orientation] as CFDictionary)
        precondition(CGImageDestinationFinalize(destination))
    }
}
