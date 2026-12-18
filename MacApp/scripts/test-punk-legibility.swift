import AppKit
import ImageIO

@main @MainActor struct PunkLegibility {
    static func main() throws {
        _=NSApplication.shared
        let out=URL(fileURLWithPath:"build/punk-legibility-1.9");try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let words="let these little lights carry every feeling across the quiet city tonight and bring the morning home".split(separator:" ").enumerated().map{RenderedWord(text:String($0.element),lineID:$0.offset/4)}
        var reports:[[String:Any]]=[],shots:[(String,CGImage)]=[]
        for density:CGFloat in [1,2] {
            let view=LyricRendererView(frame:CGRect(x:0,y:0,width:1600,height:1000));view.setDisplayScale(density)
            let native=view.subviews.compactMap{$0 as? ConstellationRendererView}.first!
            var state=LyricRenderState(words:words,activeIndex:6,progress:0.18,style:.punkRocker,animationIntensity:1,playing:true,expandedContext:true)
            view.update(state);_=view.renderDisplaySnapshot();view.setRenderingEnabled(true)
            var samples:[[String:Any]]=[]
            for active in [7,8,9,10,11] {
                let before=layerMap(native.sceneDiagnostics)
                state.activeIndex=active;state.playbackTime+=0.12;view.update(state)
                let unchanged=layerMap(native.sceneDiagnostics)
                for (index,old) in before where unchanged[index] != nil {
                    let next=unchanged[index]!
                    guard abs(number(old,"x")-number(next,"x"))<0.01,abs(number(old,"y")-number(next,"y"))<0.01,abs(number(old,"opacity")-number(next,"opacity"))<0.001 else {throw failure("Cue packet jumped existing presentation")}
                }
                for sample in 1...4 {
                    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.03))
                    let info=native.sceneDiagnostics,layers=layerMap(info),current=layers[active]!
                    guard number(current,"z")>=100, layers.filter({$0.key != active}).allSatisfy({number($0.value,"z")<number(current,"z")}) else {throw failure("Context paper can obscure current word")}
                    guard number(current,"opacity") >= (sample==4 ? 0.90 : 0.10) else {throw failure("Current word is not readable at\(sample*30)ms: \(current)")}
                    if active>=9&&sample==4 {
                        let outgoing=layers[active-1]!
                        guard number(outgoing,"opacity")<0.60 else {throw failure("Outgoing paper retained too much opacity: \(outgoing)")}
                    }
                    var row=info;row["active"]=active;row["milliseconds"]=sample*30;samples.append(row)
                    if density==1&&(active==8||active==9)&&sample==4 {
                        let image=view.renderTransitionSnapshot()!;try save(image,out.appendingPathComponent("cue-\(active)-120ms.png"));shots.append(("\(words[active].text) ·120ms",image))
                    }
                }
            }
            guard native.maximumTextContentsScale>=density*2.4 else {throw failure("Punk glyph density regressed")}
            state.words=["青い風","Tokyo","明日へ","君と走ろう"].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/2)};state.activeIndex=2;view.update(state)
            let cjk=view.renderDisplaySnapshot(background:NSColor(white:0.025,alpha:1))!
            guard cjk.width==Int(1600*density) else{throw failure("Retina CJK dimensions")};try save(cjk,out.appendingPathComponent("japanese-\(Int(density))x.png"))
            state.animationIntensity=0;view.update(state);guard view.qualityDiagnostics["nativeClockRunning"] as? Bool == false else {throw failure("Reduced motion clock")}
            view.setRenderingEnabled(false);reports.append(["scale":density,"samples":samples,"scope":"Actual native retained layers sampled every30ms across120ms cues; no context layer above current word, continuous packet geometry/alpha, fast emphasis release"])
        }
        try save(sheet(shots,columns:2,tile:CGSize(width:640,height:400)),out.appendingPathComponent("rapid-cues.png"))
        try JSONSerialization.data(withJSONObject:reports,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS Punk120ms cue foreground/opacity release and packet C0 at1x/2x; CJK/Retina/Reduce Motion; samples and images saved")
    }
    static func layerMap(_ info:[String:Any])->[Int:[String:Any]]{Dictionary(uniqueKeysWithValues:(info["wordLayers"] as! [[String:Any]]).map{($0["index"] as! Int,$0)})}
    static func number(_ info:[String:Any],_ key:String)->Double{(info[key] as! NSNumber).doubleValue}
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

    static func failure(_ s:String)->NSError{NSError(domain:"PunkLegibility",code:1,userInfo:[NSLocalizedDescriptionKey:s])}
}
