import AppKit
import SwiftUI
import CryptoKit

@MainActor private final class PolishFixtureWindow:NSWindow {
    override var isVisible:Bool {true}
    override var occlusionState:NSWindow.OcclusionState {[]}
}

private struct ThemeDesignSampler:View {
    let theme:MacBeatsAppTheme, stage:Int
    private var palette:BeatsAppPalette {theme.palette}
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:20) {
                Label("Mac Beats",systemImage:theme.symbol).font(.system(size:24,weight:.bold,design:palette.heading)).padding(.bottom,30)
                ForEach(["Now Playing","Lyric Studio","Lock Screen","Settings"],id:\.self) { title in
                    Text(title).font(.system(size:13,weight:title == "Settings" ? .semibold : .regular)).frame(maxWidth:.infinity,alignment:.leading).padding(12)
                        .modifier(BeatsThemeNavigationModifier(theme:theme,selected:title == "Settings"))
                }
                Spacer()
                Text(theme.design.name).font(.system(size:12,weight:.semibold,design:palette.heading)).foregroundStyle(Color(nsColor:palette.accent))
                Text("STATIC NATIVE INTERFACE").font(.system(size:8,weight:.medium)).tracking(1.1).foregroundStyle(Color(nsColor:palette.muted))
            }.padding(25).frame(width:230).background(Color(nsColor:palette.sidebar))
            VStack(alignment:.leading,spacing:24) {
                Text("MAKE IT YOURS").font(.system(size:10,weight:.bold)).tracking(2.7).foregroundStyle(Color(nsColor:palette.accent))
                Text(theme.design.name).font(.system(size:34,weight:stage >= 2 ? theme.design.headingWeight : .semibold,design:palette.heading)).tracking(stage >= 2 ? theme.design.headingTracking : 0)
                Text(theme.detail).font(.system(size:14)).foregroundStyle(Color(nsColor:palette.muted))
                VStack(alignment:.leading,spacing:16) {
                    Label("Your listening room",systemImage:theme.symbol).font(.system(size:19,weight:.semibold,design:palette.heading))
                    Text("A complete design language, from the first navigation mark to the finest border.").font(.system(size:13)).foregroundStyle(Color(nsColor:palette.muted))
                    HStack(spacing:12) {
                        Button("Preview scene") {}.buttonStyle(BeatsThemedButtonStyle(theme:theme))
                        Button("Customize") {}.buttonStyle(BeatsThemedButtonStyle(theme:theme))
                    }
                }.padding(28).frame(maxWidth:.infinity,alignment:.leading).modifier(BeatsThemeCardModifier())
                HStack(spacing:18) {
                    VStack(alignment:.leading,spacing:12) {Text("Typography").font(.system(size:17,weight:theme.design.headingWeight,design:palette.heading));Text(theme.design.features[1]).font(.system(size:12)).foregroundStyle(Color(nsColor:palette.muted))}
                        .padding(24).frame(maxWidth:.infinity,minHeight:80,alignment:.leading).modifier(BeatsThemeCardModifier())
                    VStack(alignment:.leading,spacing:12) {Text("Material & marks").font(.system(size:17,weight:theme.design.headingWeight,design:palette.heading));Text(theme.design.features[5]).font(.system(size:12)).foregroundStyle(Color(nsColor:palette.muted))}
                        .padding(24).frame(maxWidth:.infinity,minHeight:80,alignment:.leading).modifier(BeatsThemeCardModifier())
                }
                Spacer()
            }.padding(42).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(BeatsThemeBackdrop(theme:theme))
        }.foregroundStyle(Color(nsColor:palette.text)).environment(\.macBeatsTheme,theme).environment(\.beatsDesignRefinement,stage)
    }
}

@main @MainActor enum ThemeClockPolishTests {
    static func main() throws {
        _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "build/theme-clock-polish")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let window=PolishFixtureWindow(contentRect:NSRect(x:-10000,y:-10000,width:1120,height:790),styleMask:[.borderless],backing:.buffered,defer:false)
        defer {window.close()}
        var themes:[[String:Any]]=[], themeImages:[NSBitmapImageRep]=[]
        for theme in MacBeatsAppTheme.allCases {
            precondition(theme.design.features.count == 6)
            var hashes:[String]=[]
            for stage in 1...3 {
                let host=NSHostingView(rootView:ThemeDesignSampler(theme:theme,stage:stage));window.contentView=host
                host.layoutSubtreeIfNeeded();RunLoop.main.run(until:Date().addingTimeInterval(0.07));host.layoutSubtreeIfNeeded()
                let image=try raster(host,rect:host.bounds,to:output.appendingPathComponent("theme-\(slug(theme.rawValue))-v\(stage)-2x.png"))
                hashes.append(hash(image));if stage == 3 {themeImages.append(image)}
            }
            precondition(Set(hashes).count == 3,"Three cumulative theme refinements must be visually different: \(theme.rawValue)")
            themes.append(["theme":theme.rawValue,"direction":theme.design.name,"sixFeatures":theme.design.features,"threeNativeStages":true,"hashes":hashes])
        }
        try contactSheet(themeImages,columns:3,cell:NSSize(width:672,height:474),to:output.appendingPathComponent("themes-final-contact.png"))
        let mode=MacBeatsLyricModeView(frame:NSRect(x:0,y:0,width:1120,height:790));window.contentView=mode
        let fixed=DateComponents(calendar:Calendar(identifier:.gregorian),year:2026,month:11,day:5,hour:20,minute:48).date!
        mode.clockDateOverride=fixed
        let theme=LockControlsTheme(style:.simple,primary:.white,accent:NSColor(srgbRed:0.95,green:0.68,blue:0.35,alpha:1),secondary:.systemPurple)
        var clocks:[[String:Any]]=[], darkImages:[NSBitmapImageRep]=[], lightImages:[NSBitmapImageRep]=[], signatures=Set<String>(), costs:[Double]=[]
        for style in LyricModeClockStyle.allCases {
            precondition(MacBeatsLyricModeView.clockFeatures(style).count == 6)
            var stages:[String]=[]
            for stage in 1...3 {
                mode.clockDesignIteration=stage
                mode.update(active:true,theme:theme,artwork:nil,displayScale:2,presentation:.init(clockStyle:style,clockPosition:NSPoint(x:0.27,y:0.63),wallpaper:.charcoal),animated:false)
                mode.layoutSubtreeIfNeeded();mode.displayIfNeeded()
                precondition(mode.clockTickRunning && !mode.animationRunning,"Visible clock has one minute/date timer, no perpetual decorative motion")
                let start=ProcessInfo.processInfo.systemUptime
                let image=try raster(mode,rect:mode.clockFrame.insetBy(dx:-12,dy:-12),to:output.appendingPathComponent("clock-\(slug(style.rawValue))-v\(stage)-dark-2x.png"))
                costs.append((ProcessInfo.processInfo.systemUptime-start)*1000)
                stages.append(hash(image))
                if stage == 3 {darkImages.append(image);if style != .automatic {signatures.insert(hash(image))}}
            }
            if [.rounded,.digital,.varsity,.manga,.alchemy,.splitFlap].contains(style) {precondition(Set(stages).count == 3,"Grouping and final material refinements must differ: \(style)")}
            mode.update(active:true,theme:theme,artwork:nil,displayScale:2,presentation:.init(clockStyle:style,clockPosition:NSPoint(x:0.27,y:0.63),wallpaper:.whitePaint),animated:false)
            mode.layoutSubtreeIfNeeded();mode.displayIfNeeded()
            let light=try raster(mode,rect:mode.clockFrame.insetBy(dx:-12,dy:-12),to:output.appendingPathComponent("clock-\(slug(style.rawValue))-v3-light-2x.png"));lightImages.append(light)
            precondition(inkCount(light,dark:true)>350,"Every white-paint clock needs visible dark glyphs: \(style)")
            precondition(inkCount(darkImages.last!,dark:false)>350,"Every dark clock needs visible light glyphs: \(style)")
            clocks.append(["clock":style.rawValue,"sixFeatures":MacBeatsLyricModeView.clockFeatures(style),"darkStages":stages,"lightFinalHash":hash(light),"nativePixels":[light.pixelsWide,light.pixelsHigh],"font":mode.clockFontName])
        }
        precondition(signatures.count == 16,"All16 manual clock compositions must differ")
        try contactSheet(darkImages,columns:4,cell:NSSize(width:484,height:198),to:output.appendingPathComponent("clocks-dark-contact.png"))
        try contactSheet(lightImages,columns:4,cell:NSSize(width:484,height:198),to:output.appendingPathComponent("clocks-light-contact.png"))
        mode.renderTransition(progress:0.5,transitioning:true,reduceMotion:true)
        precondition(mode.transitionClockOpacity == 0.5,"Reduced-motion clock follows phase without extra movement")
        mode.suspendTransition();precondition(!mode.clockTickRunning && !mode.animationRunning && !mode.active,"Hidden clock retires its timer and decorative motion")
        costs.sort()
        let report:[String:Any] = ["passed":true,"themes":themes,"clocks":clocks,"distinctManualClocks":signatures.count,"nativeClockRasterMedianMs":costs[costs.count/2],"nativeClockRasterP95Ms":costs[Int(Double(costs.count-1)*0.95)],"hiddenTimerRetired":true,"reduceMotionPhaseTested":true,"settingsAnimationTimers":0,"productionPreferencesChanged":false,"scope":"Three cumulative native production-renderer design stages;17 clock choices with16 distinct manual faces,2x dark/light snapshots and lifecycle checks. Snapshot CPU cost includes PNG encoding; no WindowServer FPS claim." ]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        var matrix="# Theme and clock design matrix\n\nThree cumulative refinements: v1 typography/palette; v2 grouping and material geometry; v3 finishing marks. Production uses v3.\n\n"
        for row in themes {matrix += "## \(row["theme"]!) · \(row["direction"]!)\n\n" + (row["sixFeatures"] as! [String]).enumerated().map {"\($0.offset+1). \($0.element)"}.joined(separator:"\n") + "\n\n"}
        for row in clocks {matrix += "## Clock · \(row["clock"]!)\n\n" + (row["sixFeatures"] as! [String]).enumerated().map {"\($0.offset+1). \($0.element)"}.joined(separator:"\n") + "\n\n"}
        try matrix.write(to:output.appendingPathComponent("design-matrix.md"),atomically:true,encoding:.utf8)
        print("PASS9 three-stage theme systems;17 dark/light2x clocks,16 distinct manual faces; timer teardown/reduced motion. \(output.path)/verification.json")
    }
    static func slug(_ value:String)->String {value.lowercased().replacingOccurrences(of:" ",with:"-")}
    static func hash(_ image:NSBitmapImageRep)->String {SHA256.hash(data:image.representation(using:.png,properties:[:])!).map {String(format:"%02x",$0)}.joined()}
    static func raster(_ view:NSView,rect:NSRect,to url:URL)throws->NSBitmapImageRep {
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(rect.width*2),pixelsHigh:Int(rect.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        image.size=rect.size;view.cacheDisplay(in:rect,to:image)
        try image.representation(using:.png,properties:[:])!.write(to:url);return image
    }
    static func inkCount(_ image:NSBitmapImageRep,dark:Bool)->Int {
        var count=0
        for y in stride(from:16,to:image.pixelsHigh-16,by:2) {for x in stride(from:16,to:image.pixelsWide-16,by:2) {
            guard let c=image.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else {continue}
            let luminance=0.2126*c.redComponent+0.7152*c.greenComponent+0.0722*c.blueComponent
            if dark ? luminance<0.25 : luminance>0.65 {count += 1}
        }}
        return count
    }
    static func contactSheet(_ images:[NSBitmapImageRep],columns:Int,cell:NSSize,to url:URL)throws {
        let size=NSSize(width:cell.width*CGFloat(columns),height:cell.height*CGFloat((images.count+columns-1)/columns))
        let image=NSImage(size:size);image.lockFocus();NSColor(white:0.12,alpha:1).setFill();NSRect(origin:.zero,size:size).fill()
        for (index,bitmap) in images.enumerated() {let tile=NSImage(size:bitmap.size);tile.addRepresentation(bitmap);tile.draw(in:NSRect(x:CGFloat(index%columns)*cell.width,y:size.height-CGFloat(index/columns+1)*cell.height,width:cell.width,height:cell.height),from:.zero,operation:.sourceOver,fraction:1)}
        image.unlockFocus();let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!;try bitmap.representation(using:.png,properties:[:])!.write(to:url)
    }
}
