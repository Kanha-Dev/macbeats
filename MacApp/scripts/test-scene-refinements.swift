import AppKit
import ImageIO
@main @MainActor struct SceneChecks {
 static func pump(_ s:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:s))}
 static func main()throws{
  _=NSApplication.shared
  let out=URL(fileURLWithPath:"build/scene-refinements-1.12/checks");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  var loops:[[String:Any]]=[],rapid:[[String:Any]]=[]
  for style in LyricVisualStyle.allCases{
   let scene=LyricMotifScene(),bounds=CGRect(x:0,y:0,width:1600,height:1000)
   var state=LyricRenderState(words:words,activeIndex:6,style:style,sceneRefinement:10)
   scene.update(state,bounds:bounds,time:1,displayScale:2);let a=scene.doodleDiagnostics
   scene.update(state,bounds:bounds,time:2,displayScale:2);let b=scene.doodleDiagnostics
   if style != .simple && style != .blueLock{guard b["visible"] as? Bool == true,(a["pathBuilds"] as! Int)==(b["pathBuilds"] as! Int),["x","y","rotationX","rotationY"].contains(where:{abs((a[$0] as? CGFloat ?? 0)-(b[$0] as? CGFloat ?? 0))>0.0001}) else{throw failure("Doodle does not loop with cached geometry: \(style)")}}
   var times:[Double]=[];for i in 0..<120{let start=ProcessInfo.processInfo.systemUptime;scene.update(state,bounds:bounds,time:Double(i)/60,displayScale:2);times.append((ProcessInfo.processInfo.systemUptime-start)*1000)}
   let p95=times.sorted()[113];guard p95<5 else{throw failure("Doodle/motif CPU budget: \(style) \(p95)")}
   state.words=[];state.activeIndex = -1;scene.update(state,bounds:bounds,time:2,displayScale:2);guard scene.doodleDiagnostics["visible"] as? Bool == false else{throw failure("Unavailable actor retained")}
   loops.append(["style":style.rawValue,"first":a,"second":b,"p95Ms":p95])
  }
  for style in [LyricVisualStyle.shinobi,.alchemy,.divideInk,.moonwalk,.sharks]{
   let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
   let win=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false);win.contentView=view;win.setFrameOrigin(NSPoint(x:-12000,y:-12000));win.orderBack(nil)
   let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
   var state=LyricRenderState(words:words,activeIndex:6,progress:0.2,style:style,playing:true,sceneRefinement:10,expandedContext:true)
   view.update(state);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
   var samples:[[String:Any]]=[]
   for active in 7...12{
    state.activeIndex=active;state.progress=0.2;state.playbackTime+=0.12;view.update(state);pump(0.12)
    let d=native.sceneDiagnostics,layers=d["wordLayers"] as! [[String:Any]]
    if style == .alchemy{let slots=d["blueHeroSlots"] as! [[String:Any]];guard slots.count==1,slots[0]["index"] as? Int==active,abs((slots[0]["y"] as! CGFloat)-500)<0.01,(slots[0]["opacity"] as! Float)>0.99 else{throw failure("FMA stable source hero did not retire after120ms")}}
    else{guard let current=layers.first(where:{$0["current"] as? Bool == true}),(current["opacity"] as! Float)>0.60,(current["z"] as! CGFloat)>=100 else{throw failure("Current source word lost foreground: \(style)")}}
    samples.append(["active":active,"text":words[active].text,"scene":d])
   }
   let before=native.sceneDiagnostics,glyph=before["glyphConfigurations"] as! Int,builds=((before["encore"] as! [String:Any])["pathBuilds"] as! Int)
   for i in 0..<20{state.playbackTime+=0.067;state.progress=Double(i)/20;view.update(state)}
   guard native.sceneDiagnostics["glyphConfigurations"] as? Int==glyph,((native.sceneDiagnostics["encore"] as! [String:Any])["pathBuilds"] as! Int)==builds else{throw failure("Clock sample rebuilds glyphs/stage paths")}
   state.playing=false;view.update(state);let held=view.qualityDiagnostics["doodle"] as! [String:Any];pump(0.10);let held2=view.qualityDiagnostics["doodle"] as! [String:Any];guard held["time"] as? Double==held2["time"] as? Double else{throw failure("Paused doodle clock moves")}
   let image=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;guard image.width==3200&&image.height==2000 else{throw failure("Retina resolution")};try save(image,out.appendingPathComponent("\(slug(style.rawValue))-rapid-final-2x.png"))
   state.animationIntensity=0;view.update(state);guard view.qualityDiagnostics["nativeClockRunning"] as? Bool == false,view.qualityDiagnostics["decorativeClockRunning"] as? Bool == false else{throw failure("Reduce Motion clock retained")}
   state.words=[];state.activeIndex = -1;view.update(state);view.setRenderingEnabled(false);guard (view.qualityDiagnostics["doodle"] as! [String:Any])["visible"] as? Bool == false else{throw failure("Unavailable scene retains doodle")}
   rapid.append(["style":style.rawValue,"samples":samples,"glyphConfigurations":glyph,"stageBuilds":builds]);win.contentView=nil;win.close();print("PASS \(style.rawValue):120ms source cues/current foreground/Retina/pause/cache/Reduce Motion/unavailable")
  }
  var spiders:[(String,CGImage)]=[]
  for time in [1.0,5.0]{let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2);view.update(LyricRenderState(words:words,activeIndex:6,style:.spiderVerse,playbackTime:time,animationIntensity:1,playing:false));let image=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;try save(image,out.appendingPathComponent("spider-loop-\(Int(time)).png"));spiders.append(("loop phase\(Int(time))",image));view.setRenderingEnabled(false)}
  try save(sheet(spiders,columns:2,tile:CGSize(width:800,height:500)),out.appendingPathComponent("spider-loop.png"))
  try JSONSerialization.data(withJSONObject:["loopActors":loops,"rapidSourceCues":rapid,"scope":"Actual native model/CPU/2x readback and120ms source cues. No presented-display FPS or sung-audio accuracy claim."],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS17 bounded loop actor recipes +5rapid source styles")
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
