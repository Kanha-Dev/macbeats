import AppKit
import ImageIO
@main @MainActor struct WordArtHandoffChecks {
 static func pump(_ seconds:Double){RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds))}
 static func main() throws {
  _=NSApplication.shared
  let out=URL(fileURLWithPath:"build/word-art-refinements-1.13/word-art-handoff");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words="let our hearts carry every little dream home across the bright city tonight".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
  let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(2)
  let window=NSWindow(contentRect:view.frame,styleMask:[.borderless],backing:.buffered,defer:false);window.contentView=view;window.setFrameOrigin(NSPoint(x:-12000,y:-12000));window.orderBack(nil)
  defer{window.contentView=nil;window.close()}
  var state=LyricRenderState(words:words,activeIndex:6,progress:0.6,style:.divideInk,highlight:.systemOrange,animationIntensity:1,playing:false,expandedContext:true)
  var reports:[[String:Any]]=[]
  let pairs:[(LyricVisualStyle,LyricVisualStyle)]=[(.divideInk,.punkRocker),(.punkRocker,.sunflower),(.sunflower,.divideInk)]
  for (beforeStyle,afterStyle) in pairs {
   state.style=beforeStyle;view.update(state);pump(0.45);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
   // CATextLayer can rasterize a freshly retained vector copy with different
   // antialiasing at glyph edges. Verify the actual geometry/composition and
   // record that readback difference rather than claiming pixel-identical text.
   CATransaction.flush();pump(0.04)
   let before=view.renderTransitionSnapshot()!
   state.style=afterStyle;view.update(state)
   let diagnostic=view.qualityDiagnostics
   guard (diagnostic["styleIncomingAlpha"] as! Double)<0.03,(diagnostic["styleOutgoingAlpha"] as! Double)>0.97,(diagnostic["styleBitmapCaptures"] as! Int)==0 else{throw failure("Word-art handoff captured a bitmap or popped incoming")}
   let start=view.renderTransitionSnapshot()!,changed=differences(before,start)
   try save(before,out.appendingPathComponent("\(slug(beforeStyle.rawValue))-before.png"));try save(start,out.appendingPathComponent("\(slug(beforeStyle.rawValue))-start.png"))
   let edge=interiorDifferences(before,start)
   guard edge.interior==0 else{throw failure("\(beforeStyle)→\(afterStyle) t0 changed\(edge.interior) non-edge pixels")}

   pump(0.45);guard view.qualityDiagnostics["styleHandoffActive"] as? Bool == false else{throw failure("Word-art handoff does not retire")}
   reports.append(["from":beforeStyle.rawValue,"to":afterStyle.rawValue,"changedPixels":changed,"antialiasEdgePixels":edge.edges,"changedInteriorPixels":edge.interior,"nativeBitmapCaptures":diagnostic["styleBitmapCaptures"]!])
  }
  view.setRenderingEnabled(false)
  try JSONSerialization.data(withJSONObject:["pairs":reports,"scope":"Actual current-layer/native-vector handoff at2x for allthree revised source styles. Freshly copied CATextLayers may differ at antialiased edges; this checks unchanged non-edge pixels, entry alpha,0bitmapcaptures and bounded fade retirement. It does not claim pixel-identical glyph rasterization or presented FPS."],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS3 revised native style handoffs:2x,0changedinteriorpixels,edge-readbackdeltasrecorded,0bitmapcaptures,boundedretirement")
 }
 static func interiorDifferences(_ a:CGImage,_ b:CGImage)->(edges:Int,interior:Int){
  let aa=a.dataProvider!.data! as Data,bb=b.dataProvider!.data! as Data
  var edgeCount=0,interiorCount=0
  aa.withUnsafeBytes{ap in bb.withUnsafeBytes{bp in let x=ap.bindMemory(to:UInt8.self),y=bp.bindMemory(to:UInt8.self)
   for row in 0..<a.height{for col in 0..<a.width{
    let index=row*a.bytesPerRow+col*4
    guard (0..<4).contains(where:{abs(Int(x[index+$0])-Int(y[index+$0]))>4}) else{continue}
    var edge=false
    outer:for dy in -2...2{for dx in -2...2{let r=row+dy,c=col+dx;guard r>=0,r<a.height,c>=0,c<a.width else{continue};let j=r*a.bytesPerRow+c*4
     for k in 0..<4{if abs(Int(x[index+k])-Int(x[j+k]))>12 || abs(Int(y[index+k])-Int(y[j+k]))>12{edge=true;break outer}}
    }}
    if edge{edgeCount+=1}else{interiorCount+=1}
   }}
  }}
  return(edgeCount,interiorCount)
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
