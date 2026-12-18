import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

@MainActor private final class GalleryFixtureWindow:NSWindow {
    override var isVisible:Bool {true}
    override var occlusionState:NSWindow.OcclusionState {[]}
}
private struct NestedNativeGallery: NSViewRepresentable {
    let view:MacBeatsNativeGalleryView
    func makeNSView(context:Context)->MacBeatsNativeGalleryView {view}
    func updateNSView(_ view:MacBeatsNativeGalleryView,context:Context){}
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:MacBeatsNativeGalleryView,context:Context)->CGSize? {CGSize(width:proposal.width ?? 480,height:proposal.height ?? 400)}
}

@main @MainActor enum AppearanceGalleryTests {
    static func main() async throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/appearance-galleries-1.12")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent("Mac Beats gallery fixture \(UUID())")
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:temp)}
        let suite="MacBeatsGallery.\(UUID())",defaults=UserDefaults(suiteName:suite)!
        defer{defaults.removePersistentDomain(forName:suite)}
        let settings=AppSettings(defaults:defaults),worker=WallpaperLibraryWorker()
        var callbacks=0;settings.changed={callbacks+=1}
        precondition(settings.settingsPreviewEnabled && settings.lyricModeImageFolders.isEmpty && settings.presentationRevision==0)
        settings.settingsPreviewEnabled=false
        precondition(!settings.settingsPreviewEnabled && callbacks==0 && settings.presentationRevision==0)
        settings.lockStyle = .spiderVerse;settings.style = .simple
        precondition(callbacks==2 && settings.presentationRevision==2)
        let image=temp.appendingPathComponent("Wallpaper with spaces.png")
        try makeImage(at:image,width:640,height:400,type:UTType.png.identifier)
        let oriented=temp.appendingPathComponent("Rotated.jpg")
        try makeImage(at:oriented,width:80,height:120,type:UTType.jpeg.identifier,orientation:6)
        let originalHashes=[image,oriented].map{SHA256.hash(data:try! Data(contentsOf:$0))}
        let corrupt=temp.appendingPathComponent("Broken.png");try Data("not an image".utf8).write(to:corrupt)
        let large=temp.appendingPathComponent("Too big.png");FileManager.default.createFile(atPath:large.path,contents:nil)
        let handle=try FileHandle(forWritingTo:large);try handle.truncate(atOffset:UInt64(WallpaperLibraryFiles.maximumBytes+1));try handle.close()
        precondition((try? WallpaperLibraryFiles.inspect(corrupt))==nil && (try? WallpaperLibraryFiles.inspect(large))==nil)
        let orientation=try WallpaperLibraryFiles.inspect(oriented)
        precondition(orientation.width==120 && orientation.height==80)
        let rotated=WallpaperLibraryFiles.decode(oriented,maximumPixelSize:512)!
        precondition(rotated.width>rotated.height,"ImageIO must apply the stored orientation")
        settings.selectLyricModeImage(image,bookmark:WallpaperLibraryFiles.bookmark(image))
        precondition(settings.lyricModeWallpaper == .custom && settings.lyricModeWallpaperPath==image.path)
        let restored=AppSettings(defaults:defaults)
        precondition(restored.lyricModeWallpaperURL?.standardizedFileURL==image.standardizedFileURL)
        settings.lyricModeWallpaper = .chocolate
        precondition(settings.lyricModeCustomImageURL?.standardizedFileURL==image.standardizedFileURL,"choosing a builtin must preserve the separate imported image reference")
        let folder=LyricWallpaperFolder(id:"fixture",name:"Fixture library",path:temp.path,bookmark:WallpaperLibraryFiles.bookmark(temp))
        settings.lyricModeImageFolders=[folder]
        precondition(AppSettings(defaults:defaults).lyricModeImageFolders==[folder])
        let scan=await worker.scan(folder)
        precondition(scan.images.count==2,"corrupt/oversized files must not enter the library")
        let missing=await worker.scan(.init(id:"missing",name:"Missing drive",path:temp.appendingPathComponent("gone").path,bookmark:nil))
        precondition(missing.images.isEmpty && missing.message.contains("unavailable"))
        let initial=try WallpaperLibraryFiles.inspect(image)
        _=await worker.thumbnail(initial);let firstDecode=await worker.decodeCount
        _=await worker.thumbnail(initial);let repeatedDecode=await worker.decodeCount
        precondition(repeatedDecode==firstDecode,"repeated thumbnails use the bounded cache")
        let many=temp.appendingPathComponent("Many");try FileManager.default.createDirectory(at:many,withIntermediateDirectories:true)
        for index in 0..<305 {try FileManager.default.linkItem(at:image,to:many.appendingPathComponent("Wall \(index).png"))}
        let limited=await worker.scan(.init(id:"bounded",name:"Bounded",path:many.path,bookmark:nil))
        precondition(limited.images.count==300 && limited.message.contains("300"))
        for file in limited.images.prefix(85) {_=await worker.thumbnail(file)}
        let cacheCount=await worker.cacheCount,cacheBytes=await worker.cacheBytes
        precondition(cacheCount<=64 && cacheBytes<=32*1024*1024)

        let window=GalleryFixtureWindow(contentRect:NSRect(x:-10000,y:-10000,width:640,height:430),styleMask:[.borderless],backing:.buffered,defer:false)
        window.appearance=NSAppearance(named:.darkAqua);window.orderFront(nil);window.makeKey();defer{window.close()}
        let gallery=MacBeatsWallpaperGalleryView(settings:settings,onChange:{},worker:worker,resourceDirectory:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Resources"))
        gallery.frame=NSRect(x:0,y:0,width:640,height:430);window.contentView=gallery
        let artwork=NSImage(contentsOf:image)
        gallery.configure(artwork:artwork,accent:.systemRed);settle(gallery);gallery.updateActivity()
        try await waitUntil{gallery.galleryItemCount>=6}
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        let idleDecodes=await worker.decodeCount
        for _ in 0..<50 {gallery.configure(artwork:artwork,accent:.systemRed)}
        let repeatedDecodes=await worker.decodeCount
        precondition(idleDecodes==repeatedDecodes,"unrelated native updates cannot restart thumbnail work")
        try snapshot(gallery,to:output.appendingPathComponent("wallpaper-gallery-2x.png"))
        try snapshot(gallery,to:output.appendingPathComponent("wallpaper-gallery-1x.png"),scale:1)
        _ = (find(gallery,id:"native-choice-scenes") as! NSButton).accessibilityPerformPress();settle(gallery)
        guard let plain=find(find(gallery,id:"wallpaper-style-category-choices")!,id:"native-choice-original") as? NSButton else{fatalError("Original style category missing")}
        precondition(plain.accessibilityPerformPress());settle(gallery)
        guard let blue=revealTile(gallery,id:"gallery-choice-builtin:Blue paint") else{fatalError("actual native wallpaper tile is missing")}
        precondition(blue.acceptsFirstMouse(for:nil) && blue.accessibilityPerformPress())
        precondition(settings.lyricModeWallpaper == .bluePaint)
        let fresh=AppSettings(defaults:defaults);precondition(fresh.lyricModeWallpaper == .bluePaint && fresh.lockStyle == .spiderVerse && fresh.style == .simple)
        _ = (find(gallery,id:"native-choice-imports") as! NSButton).accessibilityPerformPress();settle(gallery)
        try await gallery.importImage(oriented)
        precondition(settings.lyricModeWallpaper == .custom && settings.lyricModeCustomImageURL?.standardizedFileURL==oriented.standardizedFileURL)
        try gallery.importFolder(temp);precondition(settings.lyricModeImageFolders.count==1,"same folder must not duplicate")
        precondition(findPopup(gallery)==nil,"Wallpaper collections use visible choices, not a popup")
        guard let sources=find(gallery,id:"wallpaper-collection-choices") as? MacBeatsNativeChoiceGroup,
              let all=find(gallery,id:"native-choice-all") as? NSButton else {fatalError("Visible collection selector is missing")}
        precondition(sources.selectedChoiceID=="imports" && (find(gallery,id:"wallpaper-folder-choices") as? MacBeatsNativeChoiceGroup)?.selectedChoiceID=="fixture","Existing folder import keeps its folder selected beneath Imported folders")
        precondition(all.accessibilityPerformPress() && sources.selectedChoiceID=="all","All wallpapers is a reachable visible native choice")
        let beforeNoop=gallery.galleryItemCount
        precondition(all.accessibilityPerformPress() && gallery.galleryItemCount==beforeNoop,"Selecting the current collection is stable")
        window.setContentSize(NSSize(width:472,height:500))
        let nested=NSHostingView(rootView:ScrollView{NestedNativeGallery(view:gallery).frame(height:400).padding(8)}.preferredColorScheme(.dark))
        window.contentView=nested;settle(nested);gallery.updateActivity()
        if let scroll=allScrollViews(gallery).first(where:{$0.documentView is NSCollectionView}) {scroll.contentView.scroll(to:.zero);scroll.reflectScrolledClipView(scroll.contentView)}
        settle(nested)
        guard let black=revealTile(gallery,id:"gallery-choice-builtin:Black paint") else{
            try snapshot(nested,to:output.appendingPathComponent("wallpaper-reveal-failure-2x.png"))
            try JSONSerialization.data(withJSONObject:revealDiagnostics(nested,id:"gallery-choice-builtin:Black paint"),options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("wallpaper-reveal-failure.json"))
            fatalError("narrow nested wallpaper tile is missing or cannot be revealed")
        }
        try click(window,button:black)
        precondition(settings.lyricModeWallpaper == .blackPaint,"native mouse action must survive SwiftUI scroll hosting")
        try arrowRight(window);precondition(settings.lyricModeWallpaper == .chocolate,"keyboard arrow must select the next recommended wallpaper")
        try snapshot(nested,to:output.appendingPathComponent("wallpaper-gallery-narrow-nested-2x.png"))
        window.setContentSize(NSSize(width:320,height:520));settle(nested)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        for button in allButtons(gallery) where ["Choose image…","Add folder…"].contains(button.title) {
            precondition(gallery.bounds.contains(button.convert(button.bounds,to:gallery)),"minimum-width actions must stay inside the gallery")
            precondition(button.bounds.height >= 28,"Gallery actions must retain comfortable native hit areas when stacked")
        }
        try snapshot(nested,to:output.appendingPathComponent("wallpaper-gallery-minimum-nested-2x.png"))
        let editedFolder=temp.appendingPathComponent("Editable collection")
        try FileManager.default.createDirectory(at:editedFolder,withIntermediateDirectories:true)
        let edited=editedFolder.appendingPathComponent("Editable.png");try FileManager.default.copyItem(at:image,to:edited)
        try gallery.importFolder(editedFolder)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0 && gallery.galleryItemCount==1}
        let beforeRefresh=try tileImageHash(gallery,id:"gallery-choice-file:\(edited.standardizedFileURL.path)")
        try makeImage(at:edited,width:640,height:400,type:UTType.png.identifier,base:.systemGreen)
        try FileManager.default.setAttributes([.modificationDate:Date().addingTimeInterval(2)],ofItemAtPath:edited.path)
        guard let refresh=allButtons(gallery).first(where:{$0.accessibilityLabel()=="Refresh wallpaper folders"}),let action=refresh.action else {fatalError("refresh action missing")}
        _ = refresh.sendAction(action,to:refresh.target)
        try await waitUntil{gallery.hasCompletedLibraryScan && gallery.pendingThumbnailCount==0}
        let afterRefresh=try tileImageHash(gallery,id:"gallery-choice-file:\(edited.standardizedFileURL.path)")
        precondition(beforeRefresh != afterRefresh,"Refresh must replace pixels of an image edited at the same path")
        guard let remove=allButtons(gallery).first(where:{$0.accessibilityLabel()=="Remove folder from the library"}),let removeAction=remove.action else {fatalError("Remove-folder reference action missing")}
        _ = remove.sendAction(removeAction,to:remove.target)
        precondition(settings.lyricModeImageFolders.count==1 && sources.selectedChoiceID=="all" && FileManager.default.fileExists(atPath:edited.path),"Removing a collection restores All and never deletes original images")
        gallery.isHidden=true;gallery.updateActivity()

        window.setContentSize(NSSize(width:320,height:40))
        let sourceStrip=MacBeatsNativeChoiceGroup(layout:.row);sourceStrip.frame=NSRect(x:0,y:0,width:320,height:32);window.contentView=sourceStrip
        var sourceChanges=0
        sourceStrip.onSelect={_ in sourceChanges+=1}
        let sourceChoices=(0..<14).map{MacBeatsNativeChoice(id:"fixture-source-\($0)",title:$0==13 ? "A very long imported wallpaper collection name":"Collection \($0)",symbol:"folder")}
        sourceStrip.configure(options:sourceChoices,selected:"fixture-source-13",accent:.systemRed);settle(sourceStrip)
        guard let lastSource=find(sourceStrip,id:"native-choice-fixture-source-13") as? NSButton else {fatalError("Last collection chip missing")}
        let visibleSource=lastSource.visibleRect.intersection(lastSource.bounds)
        precondition(visibleSource.width>100 && visibleSource.height==32,"A selected collection scrolls into the visible strip")
        precondition(lastSource.toolTip==sourceChoices[13].title,"Long collection names retain their complete native help")
        for index in 0..<14 {
            guard let choice=find(sourceStrip,id:"native-choice-fixture-source-\(index)") as? NSButton else {fatalError("Collection chip missing")}
            precondition(choice.accessibilityPerformPress() && sourceStrip.selectedChoiceID=="fixture-source-\(index)","Every visible collection choice remains reachable")
        }
        precondition(sourceChanges==14)
        window.makeFirstResponder(lastSource)
        let left=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:123)!
        window.sendEvent(left)
        precondition(sourceStrip.selectedChoiceID=="fixture-source-12","Collection chips support native keyboard navigation")
        try snapshot(sourceStrip,to:output.appendingPathComponent("collection-choices-overflow-2x.png"))
        try snapshot(sourceStrip,to:output.appendingPathComponent("collection-choices-overflow-1x.png"),scale:1)
        let staleChoice=find(sourceStrip,id:"native-choice-fixture-source-0") as! NSButton
        let changedSources=[MacBeatsNativeChoice(id:"replacement-source",title:"Replacement collection",symbol:"folder")]+Array(sourceChoices.dropFirst())
        let beforeStalePress=sourceChanges
        sourceStrip.configure(options:changedSources,selected:"fixture-source-12",accent:.systemRed);settle(sourceStrip)
        precondition(staleChoice.accessibilityPerformPress() && sourceStrip.selectedChoiceID=="fixture-source-12" && sourceChanges==beforeStalePress,"An obsolete accessible choice cannot select a new collection occupying its former index")

        window.setContentSize(NSSize(width:640,height:430))
        let clock=MacBeatsClockGalleryView(frame:NSRect(x:0,y:0,width:640,height:380));window.contentView=clock
        var clockChoice=LyricModeClockStyle.automatic
        clock.onSelect={clockChoice=$0}
        let theme=LockControlsTheme(style:.spiderVerse,primary:.white,accent:.systemRed,secondary:.systemBlue)
        clock.configure(selection:.automatic,theme:theme,accent:.systemRed);settle(clock);clock.updateActivity()
        try await waitUntil{clock.previewImageCount==17}
        precondition(clock.galleryItemCount==17 && clock.previewTimerRunning && !clock.hiddenSamplerClockRunning)
        guard let retainedTile=find(clock,id:"gallery-choice-clock:Minimal") as? NSButton else{fatalError("Native tile appearance target missing")}
        var nativeTileSamples:[[CGFloat]]=[]
        for appearance in [NSAppearance.Name.aqua,.darkAqua,.aqua] {
            window.appearance=NSAppearance(named:appearance);settle(clock)
            let color=NSColor(cgColor:retainedTile.layer!.backgroundColor!)!.usingColorSpace(.sRGB)!
            nativeTileSamples.append([color.redComponent,color.greenComponent,color.blueComponent,color.alphaComponent])
            let labels=retainedTile.subviews.compactMap{$0 as? NSTextField}
            precondition(labels.count==2 && labels.allSatisfy{$0.textColor != nil},"Native tile keeps its labels across appearance changes")
            try snapshot(clock,to:output.appendingPathComponent("clock-gallery-native-\(appearance == .aqua ? "light":"dark")-2x.png"),background:.windowBackgroundColor)
        }
        precondition(abs(nativeTileSamples[0][0]-nativeTileSamples[1][0])>0.8,"Retained tile layers must resolve native black/white appearances")
        precondition(zip(nativeTileSamples[0],nativeTileSamples[2]).allSatisfy{abs($0-$1)<0.01},"Retained tile restores its initial Aqua appearance")
        window.appearance=NSAppearance(named:.darkAqua);settle(clock)
        try snapshot(clock,to:output.appendingPathComponent("clock-gallery-2x.png"))
        guard let digital=find(clock,id:"gallery-choice-clock:Digital") as? NSButton else{fatalError("actual native clock tile is missing")}
        precondition(digital.accessibilityPerformPress() && clockChoice == .digital)
        window.setContentSize(NSSize(width:472,height:440))
        let nestedClock=NSHostingView(rootView:ScrollView{NestedNativeGallery(view:clock).frame(height:360).padding(8)}.preferredColorScheme(.dark))
        window.contentView=nestedClock;settle(nestedClock);clock.updateActivity()
        guard let rounded=revealTile(clock,id:"gallery-choice-clock:Rounded") else{fatalError("nested clock tile is missing or cannot be revealed")}
        try click(window,button:rounded);precondition(clockChoice == .rounded)
        try arrowRight(window);precondition(clockChoice == .editorial)
        try snapshot(nestedClock,to:output.appendingPathComponent("clock-gallery-narrow-nested-2x.png"))
        clock.isHidden=true;clock.updateActivity()
        precondition(!clock.previewTimerRunning && !clock.hiddenSamplerClockRunning)
        let sampler=MacBeatsLyricModeView(frame:NSRect(x:0,y:0,width:1120,height:790))
        let date=DateComponents(calendar:Calendar(identifier:.gregorian),year:2026,month:11,day:6,hour:20,minute:48).date!
        var clockHashes=Set<String>()
        for style in LyricModeClockStyle.allCases {
            let image=sampler.clockGalleryImage(style:style,theme:theme,date:date)!
            let bitmap=NSBitmapImageRep(cgImage:opaque(image)),data=bitmap.representation(using:.png,properties:[:])!
            precondition(bitmap.pixelsWide>=900 && bitmap.pixelsHigh>=340)
            if style != .automatic {clockHashes.insert(SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined())}
            try data.write(to:output.appendingPathComponent("clock-face-\(style.rawValue.replacingOccurrences(of:" ",with:"-"))-2x.png"))
            precondition(!sampler.clockTickRunning && !sampler.animationRunning)
        }
        precondition(clockHashes.count==16,"all manual actual clock faces must differ")
        precondition([image,oriented].map{SHA256.hash(data:try! Data(contentsOf:$0))}==originalHashes,"imports and gallery choices must not modify original image bytes")
        let report:[String:Any]=["passed":true,"clockChoices":17,"distinctManualFaces":16,"wallpaperCategories":6,"styleScenes":17,"boundedFolderImages":300,"thumbnailCacheMaximumEntries":64,"thumbnailCacheMaximumBytes":32*1024*1024,"thumbnailOrientationApplied":true,"nativeWallpaperAndClockActions":true,"visibleCollectionChoices":true,"nativePopups":0,"collectionSelectionAndRepeatNoop":true,"overflowCollectionChoices":14,"collectionKeyboardNavigation":true,"staleChoiceAfterCollectionRebuildIgnored":true,"removeCollectionKeepsOriginalImages":true,"nestedSwiftUIScrollWidth":472,"minimumToolbarWidth":320,"nativeMouseActions":2,"nativeKeyboardActions":3,"nativeTileAppearanceReversal":nativeTileSamples,"unrelatedUpdatesRestartDecodes":false,"editedImageRefreshUpdatesPixels":true,"hiddenClockTimersStopped":true,"folderReferencesPersist":true,"originalsModified":false,"productionPreferencesChanged":false,"scope":"Actual native galleries/settings/complete clock renderer; exact shared model declarations extracted read-only. No full app build, installed UI, chooser interaction or permission request." ]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS wallpaper folder/reference/orientation/cache bounds; native wallpaper+clock actions;17 actual2x clock faces and hidden teardown")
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
            if let button=find(view,id:id) as? NSButton {
                // Collection reflow may preserve its selected-image anchor
                // after the first raw clip scroll. Ask the real item to reveal
                // itself, then inspect its actual clipped hit area.
                button.scrollToVisible(button.bounds);settle(view)
                let visible=button.visibleRect.intersection(button.bounds)
                if visible.width>30 && visible.height>30 {return button}
            }
            y+=step
        }
        return nil
    }
    static func revealDiagnostics(_ view:NSView,id:String)->[String:Any] {
        ["rootBounds":NSStringFromRect(view.bounds),
         "target":find(view,id:id).map{["bounds":NSStringFromRect($0.bounds),"visible":NSStringFromRect($0.visibleRect),"rootFrame":NSStringFromRect($0.convert($0.bounds,to:view))]} ?? [:],
         "scrolls":allScrollViews(view).map{scroll in ["frame":NSStringFromRect(scroll.convert(scroll.bounds,to:view)),"clip":NSStringFromRect(scroll.contentView.bounds),"document":NSStringFromRect(scroll.documentView?.bounds ?? .zero),"horizontal":scroll.hasHorizontalScroller,"vertical":scroll.hasVerticalScroller]},
         "buttons":allButtons(view).compactMap{button -> [String:String]? in guard button.identifier?.rawValue.hasPrefix("gallery-choice-")==true else{return nil};return ["id":button.identifier!.rawValue,"frame":NSStringFromRect(button.convert(button.bounds,to:view)),"visible":NSStringFromRect(button.visibleRect)]}]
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
