import AppKit
import ImageIO
@main @MainActor struct BlueMotionChecks {
 static func pump(_ seconds:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
 static func main()throws{
  _=NSApplication.shared
  let destination=CommandLine.arguments.first{$0.hasPrefix("--output-directory=")}.map{String($0.dropFirst("--output-directory=".count))} ?? "build/style-directions-1.11/blue-motion"
  let out=URL(fileURLWithPath:destination);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
  let window=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false);window.contentView=view;window.setFrameOrigin(NSPoint(x:-12000,y:-12000));window.orderBack(nil);defer{window.contentView=nil;window.close()}
  let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
  var state=LyricRenderState(words:words,activeIndex:6,progress:0.2,style:.blueLock,animationIntensity:1,playing:true,expandedContext:true)
  view.update(state);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
  var reports:[[String:Any]]=[]
  for active in 7...14{
   state.activeIndex=active;state.progress=0.2;state.playbackTime+=0.12;view.update(state)
   let immediate=native.sceneDiagnostics["blueHeroSlots"] as! [[String:Any]]
   guard immediate.count<=2,immediate.allSatisfy({abs(($0["y"] as! CGFloat)-550)<0.01}) else{throw failure("Hero changed role/travelled to strip: \(immediate)")}
   pump(0.12)
   let d=native.sceneDiagnostics,heroes=d["blueHeroSlots"] as! [[String:Any]],context=d["wordLayers"] as! [[String:Any]]
   guard heroes.count==1,heroes[0]["index"] as? Int==active,(heroes[0]["opacity"] as! Float)>0.99 else{throw failure("120ms cue retained overlapping old heroes")}
   let visible=context.filter{($0["opacity"] as! Float)>0.01}
   for node in visible {let b=CGRect(x:node["x"] as! CGFloat,y:node["y"] as! CGFloat,width:node["width"] as! CGFloat,height:node["height"] as! CGFloat);guard b.maxY<350 else{throw failure("Context travelled through hero")}}
   for (slot,a)in visible.enumerated(){for b in visible.dropFirst(slot+1){let aa=CGRect(x:a["x"] as! CGFloat,y:a["y"] as! CGFloat,width:a["width"] as! CGFloat,height:a["height"] as! CGFloat),bb=CGRect(x:b["x"] as! CGFloat,y:b["y"] as! CGFloat,width:b["width"] as! CGFloat,height:b["height"] as! CGFloat);guard aa.intersection(bb).isNull else{throw failure("Strip words overlap after120ms: \(a) \(b)")}}}
   reports.append(["active":active,"source":words[active].text,"hero":heroes,"visibleContext":visible])
  }
  var frames:[(String,CGImage)]=[]
  for (slot,active) in [7,8,9,10].enumerated(){state.activeIndex=active;state.progress=0.18;state.playbackTime+=0.12;view.update(state);pump(0.12);let image=view.renderTransitionSnapshot()!;try save(image,out.appendingPathComponent("120ms-\(slot).png"));frames.append((words[active].text+" ·120ms",image))}
  try save(sheet(frames,columns:2,tile:CGSize(width:800,height:500)),out.appendingPathComponent("120ms-cues.png"))
  state.playing=false;view.update(state);view.setRenderingEnabled(false)
  try JSONSerialization.data(withJSONObject:["samples":reports,"cueInterval":0.12,"maximumHeroSlots":2,"heroFadeSeconds":0.05,"currentCueOpacityFloor":0.90,"contextExitSeconds":0.04,"contextEntrySeconds":0.05,"currentContextOpacityFloor":0.88,"scope":"Actual native retained slots at120ms cues, including two source-line boundaries. All heroes fixed in separate band; old hero retired; visible strip rectangles nonoverlapping. Offscreen readback captures are not presented-FPS evidence."],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS Blue120ms source words and line boundaries: stable hero/context roles, old hero retired, no strip intersections;4 current-presentation frames")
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
