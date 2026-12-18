import AppKit
import WebKit
import ImageIO

@main @MainActor struct BrowserWordArtLoops113 {
 static var activeWeb:WKWebView?
 static func main() throws {
  _=NSApplication.shared
  let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath),out=root.appendingPathComponent("build/word-art-1.13/browser-loops")
  try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let config=WKWebViewConfiguration()
  config.userContentController.addUserScript(WKUserScript(source:"""
  window.fixtureVisible=true;window.fixtureReduced=false;window.rafCallbacks=0;
  Object.defineProperty(document,'visibilityState',{get:()=>fixtureVisible?'visible':'hidden'});
  const originalMatchMedia=window.matchMedia.bind(window);window.matchMedia=q=>q.includes('prefers-reduced-motion')?{get matches(){return fixtureReduced},addEventListener(){},removeEventListener(){}}:originalMatchMedia(q);
  let rafSerial=0;const rafQueue=new Map();window.requestAnimationFrame=fn=>{rafQueue.set(++rafSerial,fn);return rafSerial};window.cancelAnimationFrame=id=>rafQueue.delete(id);let previousDrain=performance.now();window.drainFixtureFrames=()=>{const now=performance.now(),delta=(now-previousDrain)/1000;previousDrain=now;window.advanceFixtureClock?.(delta);const batch=[...rafQueue.values()];rafQueue.clear();for(const fn of batch){window.rafCallbacks++;fn(performance.now())}};
  """,injectionTime:.atDocumentStart,forMainFrameOnly:true))
  let web=WKWebView(frame:NSRect(x:0,y:0,width:1100,height:1000),configuration:config),window=NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:1000),styleMask:.borderless,backing:.buffered,defer:false)
  activeWeb=web;window.contentView=web;window.setFrameOrigin(NSPoint(x:-12000,y:-12000));window.orderBack(nil)
  web.loadFileURL(root.appendingPathComponent("Extension/tests/browser-word-art-1.13.html"),allowingReadAccessTo:root.appendingPathComponent("Extension"))
  try waitFor(web,condition:"typeof macBeatsLyricsPanel !== 'undefined'")
  _=try js(web,"globalThis.fixtureManualClock=true;globalThis.advanceFixtureClock=delta=>{if(!paused)setPosition((video.currentTime+Math.min(.05,delta))%Math.max(1,lines.at(-1).end));};true")
  let styles=try js(web,"MacBeatsLyricsProtocol.styles") as! [String]
  let stateJS="""
  (()=>{const h=document.getElementById('mac-beats-lyrics-root'),s=h.shadowRoot,a=s.querySelector('.loop-art'),p=s.querySelector('.performance-art'),w=s.querySelector('.word-art'),stage=s.querySelector('.stage');return {wordPhase:Number(w.dataset.phase||0),wordBuilds:Number(w.dataset.builds||0),wordCache:Number(w.dataset.cache||0),wordNodes:w.children.length,wordActors:[...w.children].filter(x=>!x.hidden).map(x=>x.style.transform),semantic:w.dataset.semantic||'',style:h.dataset.style,phase:Number(a.dataset.phase||0),builds:Number(a.dataset.builds||0),cache:Number(a.dataset.cache||0),actorNodes:a.children.length,actors:[...a.children].filter(x=>!x.hidden).map(x=>x.style.transform),ball:p.children[0].style.transform,playing:h.dataset.playing,ready:h.hasAttribute('data-ready'),hidden:stage.hidden,callbacks:rafCallbacks,loopAnimationsRunning:s.getAnimations({subtree:true}).filter(a=>typeof CSSAnimation!=='undefined'&&a instanceof CSSAnimation&&a.playState==='running').length,sceneNodes:s.querySelectorAll('.scene-word').length,background:getComputedStyle(stage).backgroundColor};})()
  """
  var report:[[String:Any]]=[]
  for style in styles {
   let literal=String(data:try JSONSerialization.data(withJSONObject:style,options:.fragmentsAllowed),encoding:.utf8)!
   _=try js(web,"visualStyle=\(literal);sceneRefinement=10;wordArtRefinement=10;lines=samples.phrases;timing='word';paused=false;setSize(760,760);setPosition(3.2);refresh();true")
   pump(0.16);let first=try js(web,stateJS) as! [String:Any];pump(0.22);let second=try js(web,stateJS) as! [String:Any]
   guard first["background"] as? String == "rgba(0, 0, 0, 0)",second["ready"] as? Bool == true else {throw failure("Transparent ready loop missing \(style)")}
   if style=="Simple" {guard second["hidden"] as? Bool == true else {throw failure("Simple must retain plain lyric view")}}
   else if style=="Blue Lock" {guard first["ball"] as? String != second["ball"] as? String else {throw failure("Existing Blue ball is frozen")}}
   else {guard (second["phase"] as! Double)>(first["phase"] as! Double),String(describing:first["actors"]!) != String(describing:second["actors"]!) else {throw failure("Loop actor frozen: \(style) \(first) →\(second)")}}
   if ["Divide Ink","Punk Rocker","Sunflower"].contains(style) {
    guard (second["wordPhase"] as! Double)>(first["wordPhase"] as! Double),String(describing:first["wordActors"]!) != String(describing:second["wordActors"]!),first["wordBuilds"] as? Int == second["wordBuilds"] as? Int,(second["wordCache"] as! Int)<=128,(second["wordNodes"] as! Int)==10 else {throw failure("New word actor motion/cache failed \(style): \(first)→\(second)")}
   }
   guard first["builds"] as? Int == second["builds"] as? Int,(second["actorNodes"] as! Int)==9,(second["cache"] as! Int)<=64 else {throw failure("Per-frame actor/vector allocation \(style)")}
   if ["Spider-Verse","Fullmetal Alchemist","Divide Ink","Michael Jackson","Sharks","Naruto"].contains(style){
    let image=try snapshot(web,rect:CGRect(x:16,y:try number(web,"document.getElementById('viewport').getBoundingClientRect().top"),width:762,height:762));try save(image,to:out.appendingPathComponent(slug(style)+"-moving.png"))
   }
   _=try js(web,"paused=true;setPosition(video.currentTime);true");pump(0.10);let paused=try js(web,stateJS) as! [String:Any];pump(0.14);let held=try js(web,stateJS) as! [String:Any]
   guard paused["wordPhase"] as? Double == held["wordPhase"] as? Double,paused["phase"] as? Double == held["phase"] as? Double,paused["ball"] as? String == held["ball"] as? String,held["playing"] as? String == "false",held["loopAnimationsRunning"] as? Int == 0,(held["callbacks"] as! Int)-(paused["callbacks"] as! Int)<=1 else {throw failure("Paused loop/RAF advances \(style): \(paused)→\(held)")}
   _=try js(web,"paused=false;setPosition(video.currentTime);fixtureVisible=false;document.dispatchEvent(new Event('visibilitychange'));true");pump(0.08);let hidden=try js(web,stateJS) as! [String:Any];pump(0.12);let hiddenHeld=try js(web,stateJS) as! [String:Any]
   guard hidden["wordPhase"] as? Double == hiddenHeld["wordPhase"] as? Double,hidden["phase"] as? Double == hiddenHeld["phase"] as? Double else {throw failure("Hidden loop advances \(style)")}
   _=try js(web,"fixtureVisible=true;fixtureReduced=true;document.dispatchEvent(new Event('visibilitychange'));true");pump(0.10);let reduced=try js(web,stateJS) as! [String:Any];pump(0.12);let reducedHeld=try js(web,stateJS) as! [String:Any]
   guard reduced["wordPhase"] as? Double == reducedHeld["wordPhase"] as? Double,reduced["phase"] as? Double == reducedHeld["phase"] as? Double,reducedHeld["loopAnimationsRunning"] as? Int == 0 else {throw failure("Reduced motion advances \(style)")}
   _=try js(web,"fixtureReduced=false;paused=true;setPosition(video.currentTime);true")
   report.append(["style":style,"moving":second,"paused":held,"hidden":hiddenHeld,"reduced":reducedHeld])
  }
  // Short actual source cues must read promptly. The 650ms historical entry
  // cannot make a120ms word visible; test its actual Web Animation opacity.
  var rapid:[[String:Any]]=[]
  for style in ["Divide Ink","Punk Rocker","Sunflower"] {
   let literal=String(data:try JSONSerialization.data(withJSONObject:style,options:.fragmentsAllowed),encoding:.utf8)!
   _=try js(web,"visualStyle=\(literal);paused=true;lines=[{text:'love home road star fire dance time rain',start:0,end:.96,words:'love home road star fire dance time rain'.split(' ').map((text,i)=>({text,start:i*.12,end:(i+1)*.12}))}];setPosition(.01);refresh();true");pump(0.12)
   for cue in 0..<8 {
    _=try js(web,"setPosition(\(Double(cue)*0.12+0.015));true");pump(0.075)
    _=try js(web,"(()=>{const s=document.getElementById('mac-beats-lyrics-root').shadowRoot;for(const a of s.getAnimations({subtree:true})){if(a.effect?.target?.classList.contains('scene-word')){const duration=a.effect.getTiming().duration;if(Number.isFinite(duration))a.currentTime=Math.min(duration,75);}}return true})()")
    let metrics=try js(web,"(()=>{const s=document.getElementById('mac-beats-lyrics-root').shadowRoot,n=s.querySelector('.scene-word.current:not(.retired)'),a=s.querySelector('.stage').getBoundingClientRect(),b=n?.getBoundingClientRect();return {text:n?.textContent,alpha:Number(getComputedStyle(n).opacity),x:b.x-a.x,y:b.y-a.y,width:b.width,height:b.height,stageWidth:a.width,stageHeight:a.height,nodes:s.querySelectorAll('.scene-word').length}})()") as! [String:Any]
    guard (metrics["alpha"] as! Double) > 0.85,(metrics["nodes"] as! Int)<70 else {throw failure("Rapid word invisible/unbounded \(style) cue\(cue): \(metrics)")}
    let x=metrics["x"] as! Double,y=metrics["y"] as! Double,w=metrics["width"] as! Double,h=metrics["height"] as! Double
    guard x >= -1 && y >= -1 && x+w <= (metrics["stageWidth"] as! Double)+1 && y+h <= (metrics["stageHeight"] as! Double)+1 else {throw failure("Rapid word leaves viewport \(style): \(metrics)")}
    rapid.append(["style":style,"cue":cue,"metrics":metrics])
   }
  }
  _=try js(web,"visualStyle='Divide Ink';wordArtRefinement=10;paused=false;window.advanceFixtureClock=()=>{};lines=[{text:'love home rain',start:0,end:3,words:['love','home','rain'].map((text,i)=>({text,start:i,end:i+1}))}];setPosition(.01);refresh();true");pump(0.07)
  _=try js(web,"(()=>{const a=document.getElementById('mac-beats-lyrics-root').shadowRoot.querySelector('.word-art');window.retirementBaseline=Number(a.children[Number(a.dataset.slot)].style.opacity);setPosition(1.01);window.drainFixtureFrames();return true})()")
  let retirement=try js(web,"(()=>{const a=document.getElementById('mac-beats-lyrics-root').shadowRoot.querySelector('.word-art'),old=[...a.children].find(n=>!n.hidden&&n.dataset.retiring==='true');return {before:retirementBaseline,after:Number(old?.style.opacity||0),slots:a.children.length,category:a.dataset.semantic}})()") as! [String:Any]
  guard (retirement["after"] as! Double)<=(retirement["before"] as! Double)+0.001,retirement["category"] as? String == "home" else {throw failure("Semantic retirement brightens/jumps: \(retirement)")}
  var semantics:[[String:Any]]=[]
  for (word,category) in [("love","heart"),("castle","home"),("road","road"),("stars","sky"),("fire","fire"),("dance","music"),("tomorrow","time"),("rain","water"),("free","flight"),("sunflower","flower"),("xyz","abstract"),("愛","heart"),("風","flight")] {
   let literal=String(data:try JSONSerialization.data(withJSONObject:word,options:.fragmentsAllowed),encoding:.utf8)!
   _=try js(web,"visualStyle='Divide Ink';wordArtRefinement=10;paused=true;lines=[{text:\(literal),start:0,end:1,words:[{text:\(literal),start:0,end:1}]}];setPosition(.2);refresh();true");pump(0.08)
   let state=try js(web,stateJS) as! [String:Any]
   guard state["semantic"] as? String == category,(state["wordNodes"] as! Int)==10 else {throw failure("Semantic source word fails \(word)→\(category): \(state)")};semantics.append(["word":word,"category":category,"state":state])
  }
  // Lose the timeline, restore defaults, then remove/remount the Lyrics tab.
  _=try js(web,"globalThis.fixtureUnavailable={...publication(),revision:'unavailable',status:'unavailable',lines:[],createdAt:Date.now()/1000};globalThis.originalFixtureRuntime=chrome.runtime.sendMessage;chrome.runtime.sendMessage=async()=>({ok:true,publication:fixtureUnavailable});macBeatsLyricsPanel.updatePublication(fixtureUnavailable)");pump(0.08)
  guard try js(web,"document.querySelector('ytmusic-tab-renderer').getAttribute('data-mac-beats-mode')===null") as? Bool == true else {throw failure("Unavailable source does not restore native tab")}
  _=try js(web,"document.querySelector('ytmusic-tab-renderer').setAttribute('page-type','OTHER');true");pump(0.18)
  guard try js(web,"!document.getElementById('mac-beats-lyrics-root')") as? Bool == true else {throw failure("Unmount leaves actors")}
  _=try js(web,"chrome.runtime.sendMessage=originalFixtureRuntime;document.querySelector('ytmusic-tab-renderer').setAttribute('page-type','MUSIC_PAGE_TYPE_TRACK_LYRICS');lines=samples.phrases;paused=false;setPosition(3.4);refresh();true");pump(0.28)
  guard try js(web,"document.getElementById('mac-beats-lyrics-root').shadowRoot.querySelectorAll('.loop-art i').length===9") as? Bool == true else {throw failure("Remount actors missing/duplicated")}
  try JSONSerialization.data(withJSONObject:["styles":report,"rapid":rapid,"semantics":semantics,"semanticRetirement":retirement,"unavailableAndRemount":true,"scope":"Actual WebKit layout/paint/JS animation with offscreen bounded explicit media/RAF and75msWebAnimation test clocks, no live Chrome/audio/native permissions; not measured display FPS"],options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  web.stopLoading();window.contentView=nil;window.close();print("PASS real WebKit17style actor motion/pause/hidden/ReducedMotion/cache/transparent lifecycle;24rapid source cues; unavailable/default restore and remount")
 }
    static func pump(_ seconds:Double) { let end=Date(timeIntervalSinceNow:seconds);while Date()<end { RunLoop.main.run(until:min(end,Date(timeIntervalSinceNow:0.01)));activeWeb?.evaluateJavaScript("window.drainFixtureFrames?.()",completionHandler:nil) } }
    static func js(_ web:WKWebView,_ source:String) throws -> Any {
        var done=false,result:Any?,failureValue:Error?
        web.evaluateJavaScript(source) { value,error in result=value;failureValue=error;done=true }
        let end=Date(timeIntervalSinceNow:5);while !done&&Date()<end {pump(0.01)}
        if let failureValue {throw failureValue};guard done else {throw failure("JavaScript timeout")};return result ?? NSNull()
    }
    static func number(_ web:WKWebView,_ source:String) throws -> Double { (try js(web,source) as! NSNumber).doubleValue }
    static func waitFor(_ web:WKWebView,condition:String) throws { for _ in 0..<100 {pump(0.05);if (try? js(web,condition)) as? Bool == true{return}};throw failure("Page load timeout") }
    static func snapshot(_ web:WKWebView,rect:CGRect) throws -> CGImage {
        var done=false,result:NSImage?,errorValue:Error?;let config=WKSnapshotConfiguration();config.rect=rect
        web.takeSnapshot(with:config){image,error in result=image;errorValue=error;done=true}
        let end=Date(timeIntervalSinceNow:5);while !done&&Date()<end {pump(0.01)}
        if let errorValue{throw errorValue};guard let image=result?.cgImage(forProposedRect:nil,context:nil,hints:nil) else {throw failure("WebKit snapshot timeout")};return image
    }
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
    static func save(_ image:CGImage,to url:URL) throws {let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);guard CGImageDestinationFinalize(d) else{throw failure("PNG write")}}
    static func slug(_ s:String)->String{s.lowercased().replacingOccurrences(of:" ",with:"-")}
    static func failure(_ s:String)->NSError{NSError(domain:"BrowserScenes112",code:1,userInfo:[NSLocalizedDescriptionKey:s])}
}
