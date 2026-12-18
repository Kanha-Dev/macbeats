import AppKit
import ImageIO
@main @MainActor struct WordArtChecks {
 static func pump(_ s:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:s))}
 static func main()throws{
  _=NSApplication.shared
  let out=URL(fileURLWithPath:"build/word-art-refinements-1.13/checks");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  var rapid:[[String:Any]]=[]
  for style in [LyricVisualStyle.divideInk,.punkRocker,.sunflower]{
   let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
   let win=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false);win.contentView=view;win.setFrameOrigin(NSPoint(x:-12000,y:-12000));win.orderBack(nil)
   let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
   var state=LyricRenderState(words:words,activeIndex:6,progress:0.2,style:style,playing:true,sceneRefinement:10,expandedContext:true)
   view.update(state);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
   var samples:[[String:Any]]=[]
   for active in 7...12{
    state.activeIndex=active;state.progress=0.2;state.playbackTime+=0.12;view.update(state);pump(0.12)
    let d=native.sceneDiagnostics,layers=d["wordLayers"] as! [[String:Any]]
    guard let current=layers.first(where:{$0["current"] as? Bool == true}),(current["opacity"] as! Float)>0.60,(current["z"] as! CGFloat)>=100 else{throw failure("Current source word lost foreground: \(style)")}
    samples.append(["active":active,"text":words[active].text,"scene":d])
   }
   let before=native.sceneDiagnostics,glyph=before["glyphConfigurations"] as! Int,builds=((before["encore"] as! [String:Any])["pathBuilds"] as! Int)
   let wordArtBefore=before["wordArt"] as! [String:Any]
   for i in 0..<20{state.playbackTime+=0.067;state.progress=Double(i)/20;view.update(state)}
   guard native.sceneDiagnostics["glyphConfigurations"] as? Int==glyph,((native.sceneDiagnostics["encore"] as! [String:Any])["pathBuilds"] as! Int)==builds else{throw failure("Clock sample rebuilds glyphs/stage paths")}
   let wordArtAfter=native.sceneDiagnostics["wordArt"] as! [String:Any]
   for key in ["associationLookups","pathBuilds","geometryBuilds"]{guard wordArtBefore[key] as? Int==wordArtAfter[key] as? Int else{throw failure("Clock sample rebuilds word art: \(key)")}}
   state.playing=false;view.update(state);let held=native.sceneDiagnostics["wordArt"] as! [String:Any];pump(0.10);let held2=native.sceneDiagnostics["wordArt"] as! [String:Any];guard String(describing:held["actorPositions"]!)==String(describing:held2["actorPositions"]!) else{throw failure("Paused doodle clock moves")}
   let image=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;guard image.width==3200&&image.height==2000 else{throw failure("Retina resolution")};try save(image,out.appendingPathComponent("\(slug(style.rawValue))-rapid-final-2x.png"))
   state.animationIntensity=0;view.update(state);guard view.qualityDiagnostics["nativeClockRunning"] as? Bool == false,view.qualityDiagnostics["decorativeClockRunning"] as? Bool == false else{throw failure("Reduce Motion clock retained")}
   state.words=[];state.activeIndex = -1;view.update(state);view.setRenderingEnabled(false);guard (native.sceneDiagnostics["wordArt"] as! [String:Any])["visible"] as? Bool == false else{throw failure("Unavailable scene retains doodle")}
   rapid.append(["style":style.rawValue,"samples":samples,"glyphConfigurations":glyph,"stageBuilds":builds,"wordArt":native.sceneDiagnostics["wordArt"] ?? [:]]);win.contentView=nil;win.close();print("PASS \(style.rawValue):120ms source cues/current foreground/Retina/pause/cache/Reduce Motion/unavailable")
  }
  var semantic:[[String:Any]]=[]
  let semanticView=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));semanticView.setDisplayScale(1)
  let native=semanticView.subviews.compactMap{$0 as? ConstellationRendererView}.first!
  for (text,expected) in [("love","heart"),("castle","home"),("road","journey"),("stars","sky"),("fire","fire"),("music","music"),("remember","time"),("rain","water"),("freedom","flight"),("flower","flower"),("青い空","sky"),("心","heart"),("प्यार","heart"),("qzxw","abstract")] {
   semanticView.update(LyricRenderState(words:[RenderedWord(text:text,lineID:0)],activeIndex:0,progress:0.4,style:.divideInk,highlight:.systemOrange,playing:false))
   _=semanticView.renderDisplaySnapshot()
   let art=native.sceneDiagnostics["wordArt"] as! [String:Any]
   guard art["category"] as? String==expected else{throw failure("Word association \(text) expected \(expected): \(art)")}
   semantic.append(["word":text,"expected":expected,"actual":art])
   if ["love","castle","rain","青い空"].contains(text){try save(semanticView.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!,out.appendingPathComponent("semantic-\(expected)-\(semantic.count).png"))}
  }
  semanticView.update(LyricRenderState(words:[RenderedWord(text:"we",lineID:0),RenderedWord(text:"love",lineID:0)],activeIndex:0,style:.divideInk,playing:false));_=semanticView.renderDisplaySnapshot()
  let context=native.sceneDiagnostics["wordArt"] as! [String:Any]
  guard context["category"] as? String=="heart",context["association"] as? String=="line context" else{throw failure("Phrase-context association failed")}
  for accent in [NSColor.white,NSColor.black,NSColor.systemOrange,NSColor.systemBlue] {
   semanticView.update(LyricRenderState(words:[RenderedWord(text:"paint",lineID:0)],activeIndex:0,style:.divideInk,highlight:accent,playing:false));_=semanticView.renderDisplaySnapshot()
   let active=(native.sceneDiagnostics["wordLayers"] as! [[String:Any]]).first!
   guard (active["paintHeight"] as! CGFloat)>70,(active["paintWidth"] as! CGFloat)>70,(active["paintStroke"] as! [CGFloat]).isEmpty,(active["paintOpacity"] as! Float)>0.99 else{throw failure("Accent paint is not a filled word-height bed")}
   let fill=active["paintFill"] as! [CGFloat],ink=active["letterInk"] as! [CGFloat]
   guard contrast(fill,ink)>4.5 else{throw failure("Brush ink contrast below4.5: \(contrast(fill,ink))")}
  }
  semanticView.setRenderingEnabled(false)
  var spiders:[(String,CGImage)]=[]
  for time in [1.0,5.0]{let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2);view.update(LyricRenderState(words:words,activeIndex:6,style:.spiderVerse,playbackTime:time,animationIntensity:1,playing:false));let image=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!;try save(image,out.appendingPathComponent("spider-loop-\(Int(time)).png"));spiders.append(("loop phase\(Int(time))",image));view.setRenderingEnabled(false)}
  try save(sheet(spiders,columns:2,tile:CGSize(width:800,height:500)),out.appendingPathComponent("spider-loop.png"))
  try JSONSerialization.data(withJSONObject:["semanticWordAssociations":semantic,"phraseAssociation":context,"rapidSourceCues":rapid,"scope":"Actual native model/CPU/2x readback and120ms source cues. No presented-display FPS or sung-audio accuracy claim."],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS14 lexical associations +phrasecontext +4accentcontrast +3rapid source styles")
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


 static func contrast(_ a:[CGFloat],_ b:[CGFloat])->CGFloat{
  func luminance(_ c:[CGFloat])->CGFloat{let rgb=c.count>=3 ? Array(c.prefix(3)):[c.first ?? 0,c.first ?? 0,c.first ?? 0];let values=rgb.map{$0<=0.04045 ? $0/12.92:pow(($0+0.055)/1.055,2.4)};return values[0]*0.2126+values[1]*0.7152+values[2]*0.0722}
  let x=luminance(a),y=luminance(b);return(max(x,y)+0.05)/(min(x,y)+0.05)
 }
 static func failure(_ s:String)->NSError{NSError(domain:"CompositionChecks",code:1,userInfo:[NSLocalizedDescriptionKey:s])}
}
