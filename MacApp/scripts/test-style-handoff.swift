import AppKit
import ImageIO

@main @MainActor struct HandoffChecks {
 static func pump(_ seconds:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
 static func main() throws {
  _=NSApplication.shared
  let destination=CommandLine.arguments.first{$0.hasPrefix("--output-directory=")}.map{String($0.dropFirst("--output-directory=".count))} ?? "build/style-directions-1.11/handoff"
  let out=URL(fileURLWithPath:destination);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
  let window=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false);window.contentView=view;window.setFrameOrigin(NSPoint(x:-12000,y:-12000));window.orderBack(nil)
  defer{window.contentView=nil;window.close()}
  let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
  var state=LyricRenderState(words:words,activeIndex:6,progress:0.18,style:.spiderVerse,animationIntensity:1,playing:false,expandedContext:true)
  view.update(state);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
  let before=view.renderTransitionSnapshot()!;state.style = .alchemy;view.update(state)
  let d0=view.qualityDiagnostics
  guard (d0["styleIncomingAlpha"] as! Double)<0.03,(d0["styleOutgoingAlpha"] as! Double)>0.97,(d0["styleBitmapCaptures"] as! Int)==0 else{throw failure("Native handoff starts with incoming pop or full Retina bitmap")}
  let start=view.renderTransitionSnapshot()!;let changed=differences(before,start)
  try save(before,out.appendingPathComponent("debug-before.png"));try save(start,out.appendingPathComponent("debug-start.png"));guard changed<12000 else{throw failure("Native t0 changes too many pixels: \(changed)")}
  var samples:[[String:Any]]=[],frames:[(String,CGImage)]=[("before",before),("0ms",start)]
  // Each sampled frame starts a fresh actual handoff. Large Retina readbacks
  // intentionally block this fixture's main thread; they must not relabel a
  // completed fade as a90ms sample or serve as presented-FPS evidence.
  for seconds in [0.09,0.19,0.43]{
   pump(0.44);state.style = .spiderVerse;view.update(state);pump(0.44);state.style = .alchemy;view.update(state);let origin=ProcessInfo.processInfo.systemUptime;pump(seconds)
   let d=view.qualityDiagnostics;samples.append(["requestedTime":seconds,"actualSampleTime":ProcessInfo.processInfo.systemUptime-origin,"incoming":d["styleIncomingAlpha"]!,"outgoing":d["styleOutgoingAlpha"]!,"active":d["styleHandoffActive"]!]);frames.append(("\(Int(seconds*1000))ms",view.renderTransitionSnapshot()!))
  }
  pump(0.02)
  guard view.qualityDiagnostics["styleHandoffActive"] as? Bool == false,view.qualityDiagnostics["decorativeClockRunning"] as? Bool == false else{throw failure("Paused native handoff does not retire clock: \(view.qualityDiagnostics)")}
  let baseline=view.qualityDiagnostics["styleHandoffCaptures"] as! Int
  let rapidBegan=ProcessInfo.processInfo.systemUptime
  for style in [LyricVisualStyle.blueLock,.moonwalk,.spiderVerse,.haikyuu,.alchemy,.blueLock]{state.style=style;view.update(state);pump(0.025)}
  let rapid=view.qualityDiagnostics
  guard (rapid["styleHandoffCaptures"] as! Int)==baseline+1,(rapid["styleHandoffReuses"] as! Int)>=5,(rapid["styleBitmapCaptures"] as! Int)==0 else{throw failure("Rapid native styles recapture or allocate bitmap")}
  pump(max(0.02,0.44-(ProcessInfo.processInfo.systemUptime-rapidBegan)))
  guard view.qualityDiagnostics["styleHandoffActive"] as? Bool == false else{throw failure("Rapid style chain extends old glyph deadline")}
  // A classic Metal scene necessarily reads back once. Subsequent rapid native
  // taps share that outgoing surface and cannot request further GPU readbacks.
  state.style = .ship;view.update(state);pump(0.44);let metalPrior=view.renderTransitionSnapshot()!;state.style = .spiderVerse;view.update(state)
  let metalBefore=view.renderTransitionSnapshot()!
  let metalChanged=differences(metalPrior,metalBefore);try save(metalPrior,out.appendingPathComponent("metal-before.png"));try save(metalBefore,out.appendingPathComponent("metal-start.png"));guard metalChanged<12000 else{throw failure("Metal t0 orientation/pixels changed: \(metalChanged)")}
  let metal=view.qualityDiagnostics
  guard (metal["styleBitmapCaptures"] as! Int)==1 else{throw failure("Metal departure must read back exactly once")}
  for style in [LyricVisualStyle.alchemy,.moonwalk,.blueLock]{state.style=style;view.update(state);pump(0.025)}
  guard (view.qualityDiagnostics["styleBitmapCaptures"] as! Int)==1 else{throw failure("Rapid taps repeated Metal readback")};pump(0.44)
  // A deliberately blocked callback cannot carry stale incoming alpha into
  // the next capture: beginStyleTransition advances the expired handoff first.
  state.style = .moonwalk;view.update(state);Thread.sleep(forTimeInterval:0.42);state.style = .alchemy;view.update(state);guard (view.qualityDiagnostics["styleIncomingAlpha"] as! Double)<0.03 else{throw failure("Expired callback did not normalize/start next chain")};pump(0.44)
  state.style = .ship;view.update(state);pump(0.08);let mixedBefore=view.qualityDiagnostics;state.style = .spiderVerse;view.update(state);let mixedAfter=view.qualityDiagnostics
  guard (mixedAfter["styleBitmapCaptures"] as! Int)==(mixedBefore["styleBitmapCaptures"] as! Int)+1,(mixedAfter["styleIncomingAlpha"] as! Double)<0.03,(mixedAfter["styleHandoffLayerCount"] as! Int)>20 else{throw failure("Partial Metal rebase omitted current frame")};pump(0.44)
  state.style = .blueLock;state.playing=true;state.progress=0.18;view.update(state);_=view.renderDisplaySnapshot()
  func actor()->[String:Any]{native.sceneDiagnostics["stagecraft"] as! [String:Any]}
  let a=actor(),glyph=native.sceneDiagnostics["glyphPathBuilds"] as! Int,path=a["pathBuilds"] as! Int
  state.activeIndex=7;view.update(state);let b=actor()
  guard abs((a["ballX"] as! CGFloat)-(b["ballX"] as! CGFloat))<0.01,abs((a["ballY"] as! CGFloat)-(b["ballY"] as! CGFloat))<0.01 else{throw failure("Word packet teleports football")}
  var movement:[[String:Any]]=[]
  for index in 0..<12 {state.progress=Double(index)/12;view.update(state);pump(0.016);movement.append(actor())}
  guard movement.contains(where:{abs(($0["ballX"] as! CGFloat)-(a["ballX"] as! CGFloat))>1}),(actor()["pathBuilds"] as! Int)==path else{throw failure("Football frozen or rebuilds static vectors")}
  // Shapes are cached across clock-only packets, no CoreText construction.
  let configurations=native.sceneDiagnostics["glyphConfigurations"] as! Int
  for index in 0..<20{state.playbackTime=Double(index)*0.067;state.progress=Double(index)/20;view.update(state)}
  guard (native.sceneDiagnostics["glyphConfigurations"] as! Int)==configurations,(native.sceneDiagnostics["glyphPathBuilds"] as! Int)==glyph else{throw failure("Clock packets shape glyphs")}
  state.playing=false;view.update(state);let paused=actor();pump(0.12);let held=actor()
  guard (paused["ballX"] as! CGFloat)==(held["ballX"] as! CGFloat),(paused["ballY"] as! CGFloat)==(held["ballY"] as! CGFloat) else{throw failure("Paused football moves")}
  view.setPresentationViewport(CGRect(x:180,y:220,width:1200,height:560),expandedContext:false);state.style = .spiderVerse;view.update(state);pump(0.44);let regionBefore=view.renderTransitionSnapshot()!;state.style = .alchemy;view.update(state);let regionAfter=view.renderTransitionSnapshot()!;let regionChanged=differences(regionBefore,regionAfter);guard regionChanged<12000 else{throw failure("Custom-region t0 pixels changed: \(regionChanged)")};pump(0.44);view.setPresentationViewport(nil)
  state.words=[];state.activeIndex = -1;view.update(state);view.setRenderingEnabled(false)
  let retired=view.qualityDiagnostics
  guard retired["styleHandoffActive"] as? Bool == false,retired["nativeClockRunning"] as? Bool == false,retired["metalClockRunning"] as? Bool == false,retired["decorativeClockRunning"] as? Bool == false else{throw failure("Retired renderer leaves outgoing words or clocks")}
  try save(sheet(frames,columns:3,tile:CGSize(width:640,height:400)),out.appendingPathComponent("native-handoff.png"))
  try JSONSerialization.data(withJSONObject:["nativeStart":d0,"nativeStartChangedPixels":changed,"customRegionStartChangedPixels":regionChanged,"nativeSamples":samples,"rapidNative":rapid,"metalDeparture":metal,"nativeMetalNative":mixedAfter,"metalStartChangedPixels":metalChanged,"ballSamples":movement,"pausedBall":held,"retired":retired,"scope":"Isolated CPU/readback/model-layer checks and current-presentation captures; not presented display FPS or subjective lock check"],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS native vector handoff/start/mid/end; bounded rapid chain; single Metal readback; football C0/motion/pause; glyph/static-path cache; all clock retirement")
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
