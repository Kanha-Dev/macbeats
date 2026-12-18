import AppKit
import ImageIO
@main @MainActor enum BlueCueLegibilityTests {
 static func field(_ x:Any,_ n:String)->Any?{Mirror(reflecting:x).children.first{$0.label==n}?.value}
 static func entries(_ x:Any)->[(Int,Any)]{Mirror(reflecting:x).children.compactMap{e in let a=Array(Mirror(reflecting:e.value).children);guard a.count==2,let n=a[0].value as? Int else{return nil};return(n,a[1].value)}}
 static func png(_ image:CGImage,_ url:URL){let d=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!;CGImageDestinationAddImage(d,image,nil);precondition(CGImageDestinationFinalize(d))}
 static func footer(_ view:ConstellationRendererView,_ size:CGSize,_ selected:Set<Int>,background:Bool)->CGImage {
  let owner=field(view,"editorial")!,r=CALayer();r.frame=CGRect(origin:.zero,size:size)
  for (i,node) in entries(field(owner,"nodes")!) where selected.contains(i){r.addSublayer(ConstellationRendererView.copyPresentation(field(node,"root") as! CALayer))}
  let c=CGContext(data:nil,width:Int(size.width*2),height:Int(size.height*2),bitsPerComponent:8,bytesPerRow:Int(size.width*2)*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  if background{c.setFillColor(NSColor(white:0.025,alpha:1).cgColor);c.fill(CGRect(x:0,y:0,width:c.width,height:c.height))}
  c.scaleBy(x:2,y:2);r.render(in:c);return c.makeImage()!
 }
 static func stats(_ image:CGImage)->[String:Double] {
  let data=image.dataProvider!.data! as Data;var count=0,sum=0.0,maxA=0.0,minX=image.width,minY=image.height,maxX = -1,maxY = -1
  data.withUnsafeBytes{raw in let b=raw.bindMemory(to:UInt8.self);for y in 0..<image.height{for x in 0..<image.width{let n=y*image.bytesPerRow+x*4,a=Double(b[n+3])/255
   if a>0.03{count+=1;sum+=a;maxA=max(maxA,a);minX=min(minX,x);minY=min(minY,y);maxX=max(maxX,x);maxY=max(maxY,y)}
  }}}
  return ["pixels":Double(count),"meanAlpha":sum/Double(max(1,count)),"maxAlpha":maxA,"inkWidth":Double(max(0,maxX-minX+1))/2,"inkHeight":Double(max(0,maxY-minY+1))/2,"minX":Double(minX)/2,"maxX":Double(maxX+1)/2,"minY":Double(minY)/2,"maxY":Double(maxY+1)/2]
 }
 static func main()throws{
  NSApplication.shared.setActivationPolicy(.prohibited)
  var checks=0
  func check(_ condition:Bool,_ note:String){checks+=1;if !condition{fputs("FAIL: \(note)\\n",stderr);exit(1)}}
  let fma=ProcessInfo.processInfo.environment["BLUE_FMA_CONTROL"]=="1"
  let out=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let words=["We keep our dreams alive beyond the quiet city lights and the morning holds another promise".split(separator:" ").map(String.init),["君","and","僕","keep","夢","alive","tonight","二人","一緒","に","go","home","when","the","sun","rises"]]
  var all:[[String:Any]]=[]
  for mode in 0..<4 {for mixed in [false,true] {
   let canvas=mode==3 ? CGRect(x:0,y:0,width:3440,height:1440):CGRect(x:0,y:0,width:1728,height:1117)
   let ordinary=CGRect(x:172.8,y:154.956,width:1382.4,height:944.464)
   let viewport=mode==0 ? ordinary:mode==1 ? CGRect(x:24,y:24,width:1680,height:703):mode==2 ? CGRect(x:24,y:24,width:1000,height:435):CGRect(x:24,y:24,width:3000,height:300)
   let view=ConstellationRendererView(frame:canvas);view.setDisplayScale(2);view.setExternalFrameDriving(true);view.setRenderingEnabled(true)
   view.setPresentationViewport(viewport,focusReference:mode==0 ? nil:LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:viewport,progress:1))
   let tokens=words[mixed ? 1:0].enumerated().map{RenderedWord(text:$0.element,lineID:$0.offset/16)}
   var state=LyricRenderState(words:tokens,activeIndex:7,progress:0.99,style:fma ? .alchemy:.blueLock,primary:.white,highlight:.systemCyan,playing:true,typographyReferenceSize:canvas.size,expandedContext:mode>0)
   view.update(state);view.sampleFixtureFrame(delta:0,settled:true,time:0)
   state.activeIndex=8;state.progress=0;view.update(state)
   let root=field(field(view,"editorial")!,"root") as! CALayer
   var previous=0.0,samples:[[String:Any]]=[]
   for t in [1/120.0,1/60.0,0.035,0.05,0.07,0.1,0.115,0.18]{
    state.progress=min(1,t/0.115);view.updatePlaybackSample(state);view.sampleFixtureFrame(delta:t-previous,settled:false,time:t);previous=t
    let d=view.sceneDiagnostics,h=d["blueHeroSlots"] as! [[String:Any]],current=h.first{$0["role"] as! String=="current"}!,old=h.first{$0["role"] as! String=="outgoing"}
    let ca=(current["opacity"] as! NSNumber).doubleValue,oa=(old?["opacity"] as? NSNumber)?.doubleValue ?? 0
    let selected=Set(d["selectedIndexes"] as! [Int])
    let image=footer(view,viewport.size,selected,background:false),ink=stats(image)
    let nodes=(d["wordLayers"] as! [[String:Any]]).filter{selected.contains($0["index"] as! Int)}
    let scales=nodes.map{($0["scale"] as! NSNumber).doubleValue}
    check(current["index"] as? Int==8,"Presented hero follows the source cue index")
    if !fma {
     check(ca/max(0.00001,ca+oa)>=0.899,"Current source cue is dominant from its first display frame")
     check(ink["maxAlpha"]!>=0.85 && ink["pixels"]!>50,"Actual current footer glyphs are readable immediately, without delayed page entry")
     let boxes=nodes.filter{($0["opacity"] as! NSNumber).doubleValue>0.01}.map{CGRect(x:($0["x"] as! NSNumber).doubleValue,y:($0["y"] as! NSNumber).doubleValue,width:($0["width"] as! NSNumber).doubleValue,height:($0["height"] as! NSNumber).doubleValue)}
     check(boxes.count==selected.count,"Every incoming footer word remains visible")
     for box in boxes {check(viewport.size.width+0.5>=box.maxX && viewport.size.height+0.5>=box.maxY && box.minX>=0 && box.minY>=0 && box.height>=20,"Actual footer ink stays inside its safe viewport at readable size")}
     for (i,a) in boxes.enumerated(){for b in boxes.dropFirst(i+1){check(a.intersection(b).isNull,"Measured footer words do not overlap")}}
    }
    samples.append(["time":t,"heroIndex":current["index"]!,"heroOpacity":ca,"oldHeroOpacity":oa,"cueDominance":ca/max(0.00001,ca+oa),"footer":ink,"footerScaleMin":scales.min() ?? 0,"finalRootAlpha":root.opacity])
    if abs(t-0.1)<0.0001 {png(footer(view,viewport.size,selected,background:true),out.appendingPathComponent("footer-\(mode)-\(mixed).png"));png(view.renderPresentationSnapshot(width:3456,height:2234,background:.black)!,out.appendingPathComponent("scene-\(mode)-\(mixed).png"))}
   }
   // Real115/180ms cue runs: every frame uses its supplied source progress,
   // while a new current word must dominate immediately at the cue boundary.
   var clock=0.18
   for cue in 9..<tokens.count {
    state.activeIndex=cue;state.progress=0;state.playbackTime=clock;view.update(state)
    let duration=cue%2==0 ? 0.115:0.18
    for step in 1...Int(ceil(duration*120)) {
     let progress=min(1,Double(step)/(duration*120))
     state.progress=progress;state.playbackTime=clock+Double(step)/120
     view.updatePlaybackSample(state);view.sampleFixtureFrame(delta:1/120,settled:false,time:state.playbackTime)
     let h=view.sceneDiagnostics["blueHeroSlots"] as! [[String:Any]],current=h.first{$0["role"] as! String=="current"}!
     check(current["index"] as? Int==cue,"Fast source cues retain the exact current word")
     if !fma {
      let ca=(current["opacity"] as! NSNumber).doubleValue,old=h.first{$0["role"] as! String=="outgoing"},oa=(old?["opacity"] as? NSNumber)?.doubleValue ?? 0
      check(ca/max(0.00001,ca+oa)>=0.899,"Fast cues never wait behind an outgoing word")
      let owner=field(view,"editorial")!,wrapped=field(owner,"blueHero")!,hero=Mirror(reflecting:wrapped).children.first!.value
      check(abs((field(hero,"cueProgress") as! Double)-progress)<1e-6,"Visible hero motion phase follows exact supplied source progress")
     }
    }
    clock+=duration
   }
   if !fma {
    // A long musical gap must not leave the first new source cue behind the
    // inactive-sentence interpolation envelope.
    state.isLyricRest=true;view.update(state);view.sampleFixtureFrame(delta:0,settled:true,time:clock)
    let quietOwner=field(view,"editorial")!,quietSelected=Set(view.sceneDiagnostics["selectedIndexes"] as! [Int])
    for (index,node) in entries(field(quietOwner,"nodes")!) where quietSelected.contains(index) {check((field(node,"root") as! CALayer).opacity>=0.60,"The complete inactive sentence remains readable in its footer lane")}
    state.isLyricRest=false;state.activeIndex=8;state.progress=0.01;view.update(state)
    view.sampleFixtureFrame(delta:1/120,settled:false,time:clock+1/120)
    let resumed=(view.sceneDiagnostics["blueHeroSlots"] as! [[String:Any]]).first{$0["role"] as! String=="current"}!
    check(resumed["index"] as? Int==8 && (resumed["opacity"] as! NSNumber).doubleValue>=0.90,"The first source cue after a musical gap is readable on its first frame")
    let resumeOwner=field(view,"editorial")!,resumeRoot=field(resumeOwner,"root") as! CALayer
    let hero=Mirror(reflecting:field(resumeOwner,"blueHero")!).children.first!.value,heroInk=field(hero,"outline") as! CAShapeLayer
    let heroBox=heroInk.convert(heroInk.path!.boundingBoxOfPath,to:resumeRoot)
    for (_,node) in entries(field(resumeOwner,"nodes")!) {
     let nodeRoot=field(node,"root") as! CALayer
     guard nodeRoot.opacity>0.015,let ink=field(node,"outline") as? CAShapeLayer,let path=ink.path else{continue}
     check(ink.convert(path.boundingBoxOfPath,to:resumeRoot).intersection(heroBox).isNull,"Inactive sentence glyphs never cross the new current hero on gap resumption")
    }
    png(view.renderPresentationSnapshot(width:3456,height:2234,background:.black)!,out.appendingPathComponent("gap-resume-\(mode)-\(mixed).png"))
    view.sampleFixtureFrame(delta:0,settled:true,time:clock+0.1)
    // The whole moving sphere, foot and its visible trajectory stay clear of
    // actual footer glyphs across many kick phases, including narrow areas.
    let owner=field(view,"editorial")!,editorRoot=field(owner,"root") as! CALayer,stage=field(owner,"stagecraft")!
    let pieces=field(stage,"pieces") as! [CAShapeLayer]
    for frame in 0..<240 {
     let cue=8+(frame/14)%8
     state.activeIndex=cue;state.progress=Double(frame%14)/14;state.playbackTime=clock+Double(frame)/120
     view.update(state);view.updatePlaybackSample(state);view.sampleFixtureFrame(delta:1/120,settled:false,time:state.playbackTime)
     func inkBox(_ layer:CAShapeLayer)->CGRect {
      guard let path=layer.path else{return .null}
      let o=layer.convert(CGPoint.zero,to:editorRoot),x=layer.convert(CGPoint(x:1,y:0),to:editorRoot),y=layer.convert(CGPoint(x:0,y:1),to:editorRoot)
      var transform=CGAffineTransform(a:x.x-o.x,b:x.y-o.y,c:y.x-o.x,d:y.y-o.y,tx:o.x,ty:o.y)
      let box=path.copy(using:&transform)!.boundingBoxOfPath,pad=layer.lineWidth*hypot(transform.a,transform.b)/2
      return box.insetBy(dx:-pad,dy:-pad)
     }
     let actors=[pieces[0],pieces[1],pieces[2],pieces[8]].map{inkBox($0)}
     let boxes=entries(field(owner,"nodes")!).compactMap{_,node->CGRect? in
      let r=field(node,"root") as! CALayer
      guard r.opacity>0.015,let ink=field(node,"outline") as? CAShapeLayer,let path=ink.path else{return nil}
      return ink.convert(path.boundingBoxOfPath,to:editorRoot)
     }
     for actor in actors {
      check(actor.minX>=0 && actor.minY>=0 && actor.maxX<=viewport.width && actor.maxY<=viewport.height,"Complete kick artwork stays inside shallow/wide viewports")
      for glyph in boxes {check(actor.intersection(glyph).isNull,"Ball, foot, trajectory and shadow stay out of actual footer glyph ink")}
     }
     if [40,120,200].contains(frame){png(view.renderPresentationSnapshot(width:3456,height:2234,background:.black)!,out.appendingPathComponent("kick-\(mode)-\(mixed)-\(frame).png"))}
    }
    var changed=viewport;changed.size.width-=0.25
    view.setPresentationViewport(changed,focusReference:mode==0 ? nil:LyricFocusReference(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:changed,progress:1))
    for (_,node) in entries(field(field(view,"editorial")!,"nodes")!) {
     check((field(node,"glow") as! CALayer).isHidden && (field(node,"echo") as! CALayer).isHidden,"Footer reconfiguration cannot expose offset glyph duplicates between display frames")
    }
   }
   all.append(["mode":mode,"mixed":mixed,"samples":samples]);view.setRenderingEnabled(false)
  }}
  let report:[String:Any]=["passed":true,"checks":checks,"fmaControl":fma,"cases":all,"scope":"Actual native120Hz integration, dominant hero at source cue, actual incoming-footer glyph pixels at2x. No provider/prefs/UI changes or compositor FPS claim."]
  try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
  print("PASS Blue Lock source cue dominance and footer legibility: \(checks) checks")
 }
}
