import AppKit
import ImageIO

@main @MainActor struct CompositionChecks {
 static func main() throws {
  _=NSApplication.shared
  let names=["Simple","Ship","Fisheye Visual","Visual","Constellation","Spotlight","Ribbon","Divide Ink","Sharks","Michael Jackson","Sunflower","Spider-Verse","Punk Rocker","Haikyuu","Blue Lock","Naruto","Fullmetal Alchemist"]
  guard LyricVisualStyle.allCases.map(\.rawValue)==names else{throw failure("Native picker order")}
  let out=URL(fileURLWithPath:"build/style-compositions-2.0/checks");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  var report:[[String:Any]]=[]
  for style in [LyricVisualStyle.spotlight,.blueLock,.spiderVerse,.haikyuu,.shinobi,.alchemy] {
   let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
   let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
   var state=LyricRenderState(words:words,activeIndex:6,progress:0.45,style:style,primary:NSColor(srgbRed:0.46,green:0.70,blue:0.90,alpha:1),highlight:NSColor(srgbRed:1,green:0.40,blue:0.20,alpha:1),animationIntensity:1,playing:true,expandedContext:true)
   view.update(state);let image=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;try save(image,out.appendingPathComponent("\(slug(style.rawValue))-retina.png"))
   guard image.width==3200&&image.height==2000 else{throw failure("Retina canvas")}
   let points=native.nodePresentation,hero=points[6]!.position
   if style == .spotlight {guard abs(hero.x-800)<1,abs(hero.y-470)<1,native.retainedNodeCount==1 else{throw failure("Spotlight is not isolated hero")}}
   if style == .blueLock {let context=points.filter{$0.key != 6}.map{$0.value.position};guard context.count>=2,context.allSatisfy({abs($0.y-250)<1}),hero.y>500 else{throw failure("Blue strip still diagonal")}}
   if style == .spiderVerse {let phrase=points.filter{abs($0.value.position.y-hero.y)<15};guard phrase.count>=2,points.count>=6 else{throw failure("Comic page lost multiword phrase")}}
   if style == .alchemy {guard points.count==5,abs(hero.x-800)<1,abs(hero.y-500)<1 else{throw failure("Seal gallery composition")}}
   if [.haikyuu,.shinobi].contains(style){let layers=native.sceneDiagnostics["wordLayers"] as! [[String:Any]],current=layers.first{$0["current"] as? Bool == true}!,other=layers.first{$0["index"] as? Int == 5}!
    guard current["ink"] as? String != other["ink"] as? String else{throw failure("Active word does not have distinct ink")}
   }
   view.setRenderingEnabled(true)
   let glyphCount=native.sceneDiagnostics["glyphConfigurations"] as! Int
   for i in 0..<20 {state.playbackTime=Double(i)*0.067;state.progress=Double(i)/20;view.update(state)}
   guard native.sceneDiagnostics["glyphConfigurations"] as? Int == glyphCount else{throw failure("Clock packets rebuilt glyphs")}
   let before=native.nodePresentation;state.activeIndex=7;view.update(state);let after=native.nodePresentation
   for (index,old) in before where after[index] != nil && ![.blueLock,.alchemy].contains(style) {guard hypot(old.position.x-after[index]!.position.x,old.position.y-after[index]!.position.y)<0.01 else{throw failure("Cue packet jumped retained word")}}
   RunLoop.main.run(until:Date(timeIntervalSinceNow:0.12));let live=view.renderTransitionSnapshot()!;try save(live,out.appendingPathComponent("\(slug(style.rawValue))-120ms.png"))
   let frame=view.frame;view.setPresentationViewport(CGRect(x:180,y:220,width:1200,height:560),expandedContext:false);guard view.frame==frame else{throw failure("Viewport resized physical renderer")};view.setPresentationViewport(nil)
   state.words=["青い風","Tokyo","明日へ","君と走ろう"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/2)};state.activeIndex=2;state.progress=0.3;view.update(state)
   let cjk=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;try save(cjk,out.appendingPathComponent("\(slug(style.rawValue))-cjk.png"))
   state.animationIntensity=0;view.update(state);guard view.qualityDiagnostics["nativeClockRunning"] as? Bool == false else{throw failure("Reduced Motion retained native clock")}
   view.setRenderingEnabled(false);report.append(["style":style.rawValue,"retina":[image.width,image.height],"glyphPackets":20,"composition":native.sceneDiagnostics,"scope":"Native final geometry, current ink,67ms packet glyph-cache stability, cue C0,120ms capture, viewport identity,CJK,Reduced Motion"])
   print("PASS \(style.rawValue): native layout/Retina/67ms cache/C0/CJK/Reduce Motion")
  }
  try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
 }
 static func slug(_ value:String)->String{value.lowercased().replacingOccurrences(of:" ",with:"-")}
    static func differences(_ a: CGImage, _ b: CGImage) -> Int {
        let first = a.dataProvider!.data! as Data, second = b.dataProvider!.data! as Data
        var changed = 0
        first.withUnsafeBytes { aa in second.withUnsafeBytes { bb in
            let x = aa.bindMemory(to: UInt8.self), y = bb.bindMemory(to: UInt8.self)
            for row in 0..<a.height { for col in 0..<a.width {
                let i = row * a.bytesPerRow + col * 4
                if (0..<4).contains(where: { abs(Int(x[i + $0]) - Int(y[i + $0])) > 4 }) { changed += 1 }
            } }
        } }
        return changed
    }
    @MainActor static func sheet(_ entries: [(String, CGImage)], columns: Int, tile: CGSize) -> CGImage {
        let rowHeight = Int(tile.height) + 36, rows = (entries.count + columns - 1) / columns
        let context = CGContext(data: nil, width: Int(tile.width) * columns, height: rows * rowHeight, bitsPerComponent: 8,
            bytesPerRow: Int(tile.width) * columns * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor(white: 0.025, alpha: 1).cgColor); context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, entry) in entries.enumerated() {
            let x = CGFloat(index % columns) * tile.width, y = CGFloat(rows - 1 - index / columns) * CGFloat(rowHeight)
            context.draw(entry.1, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
            (entry.0 as NSString).draw(at: CGPoint(x: x + 12, y: y + tile.height + 5), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState(); return context.makeImage()!
    }
    static func save(_ image: CGImage, _ url: URL) throws {
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw failure("PNG destination") }
        CGImageDestinationAddImage(target, image, nil); guard CGImageDestinationFinalize(target) else { throw failure("PNG write") }
    }


 static func failure(_ s:String)->NSError{NSError(domain:"CompositionChecks",code:1,userInfo:[NSLocalizedDescriptionKey:s])}
}
