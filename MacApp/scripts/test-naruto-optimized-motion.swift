import AppKit
import QuartzCore

@main @MainActor enum OptimizedNarutoTests {
    static var checks=0
    static func check(_ value:Bool,_ note:String){checks+=1;precondition(value,note)}
    static let canvas=CGRect(x:0,y:0,width:1728,height:1117),ordinary=CGRect(x:172.8,y:154.956,width:1382.4,height:944.464),safe=CGRect(x:24,y:24,width:1680,height:703)
    static func field(_ value:Any,_ name:String)->Any?{Mirror(reflecting:value).children.first{$0.label==name}?.value}
    static func nodes(_ scene:ConstellationRendererView)->[Int:Any]{
        let owner=field(scene,"editorial")!,value=field(owner,"nodes")!
        return Dictionary(uniqueKeysWithValues:Mirror(reflecting:value).children.map{item in let x=Array(Mirror(reflecting:item.value).children);return(x[0].value as! Int,x[1].value)})
    }
    static func scene(_ mode:Bool)->ConstellationRendererView{
        let v=ConstellationRendererView(frame:canvas);v.setDisplayScale(2);v.setExternalFrameDriving(true);v.setRenderingEnabled(true)
        v.setPresentationViewport(mode ? safe:ordinary,focusReference:mode ? .init(canvas:canvas,ordinary:ordinary,preferred:ordinary,safe:safe,progress:1):nil);return v
    }
    static func raster(_ root:CALayer)->CGImage{
        let c=CGContext(data:nil,width:3456,height:2234,bitsPerComponent:8,bytesPerRow:3456*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x:2,y:2);root.render(in:c);return c.makeImage()!
    }
    static func difference(_ a:CGImage,_ b:CGImage)->Int{
        let x=a.dataProvider!.data! as Data,y=b.dataProvider!.data! as Data
        return x.withUnsafeBytes{aa in y.withUnsafeBytes{bb in
            let a=aa.bindMemory(to:UInt8.self),b=bb.bindMemory(to:UInt8.self)
            var delta=0
            for i in 0..<min(a.count,b.count){delta=max(delta,abs(Int(a[i])-Int(b[i])))}
            return delta
        }}
    }
    static func main() throws{
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let words=["we go on","we carry hope","our light returns"].enumerated().flatMap{row,line in line.split(separator:" ").map{RenderedWord(text:String($0),lineID:row)}}
        var reports:[[String:Any]]=[]
        for mode in [false,true]{
            let v=scene(mode)
            var s=LyricRenderState(words:words,activeIndex:0,progress:0.9,style:.shinobi,primary:.white,highlight:.systemOrange,playing:true,typographyReferenceSize:canvas.size,expandedContext:mode)
            v.update(s);v.sampleFixtureFrame(delta:0,settled:true,time:0)
            let before=v.nodePresentation
            s.activeIndex=1;s.progress=0.01;v.update(s)
            var maximumNeighborTravel=0.0
            for frame in 1...36{
                v.sampleFixtureFrame(delta:1/120,settled:false,time:Double(frame)/120)
                for index in [0,2]{if let old=before[index],let new=v.nodePresentation[index]{maximumNeighborTravel=max(maximumNeighborTravel,hypot(old.position.x-new.position.x,old.position.y-new.position.y))}}
            }
            check(maximumNeighborTravel<0.001,"An active word cannot repack or drift its same-row neighbors")
            let snapshot=nodes(v)
            for node in snapshot.values{
                let root=field(node,"root") as! CALayer
                check(root.bounds.width>0 && root.bounds.height>0,"Naruto word groups have explicit tight bounds")
                check(abs(root.bounds.midX)<1e-8 && abs(root.bounds.midY)<1e-8,"Tight bounds preserve local0 as the original anchor")
                let origin=root.convert(CGPoint.zero,to:root.superlayer)
                check(hypot(origin.x-root.position.x,origin.y-root.position.y)<0.001,"Tight bounds cannot offset the original glyph coordinates")
                let outline=field(node,"outline") as! CAShapeLayer,glow=field(node,"glow") as! CAShapeLayer,echo=field(node,"echo") as! CAShapeLayer
                check(!outline.isHidden && glow.isHidden && echo.isHidden,"Exactly one original glyph fill is visible")
                check(outline.path != nil && root.bounds.contains(outline.path!.boundingBoxOfPath),"The full original font path fits its retained backing bounds")
            }
            s.progress=0.42;v.update(s);v.sampleFixtureFrame(delta:0,settled:true,time:0.4)
            let owner=field(v,"editorial")!,encore=field(owner,"encore")!,art=field(encore,"root") as! CALayer
            let baked=ConstellationRendererView.copyPresentation(art),old=ConstellationRendererView.copyPresentation(art)
            for layer in old.sublayers ?? []{
                guard let shape=layer as? CAShapeLayer,!shape.isHidden,let color=shape.strokeColor else{continue}
                shape.opacity=Float(color.alpha);shape.strokeColor=color.copy(alpha:1)
            }
            for layer in baked.sublayers ?? [] where !layer.isHidden{
                if layer is CAShapeLayer{check(layer.opacity==1,"Encore retains stroke alpha without per-piece transparency groups")}
            }
            let colorDelta=difference(raster(baked),raster(old))
            check(colorDelta<=4,"Baking each stroke-only shape's alpha preserves actual Retina artwork")
            // Pause/rest still retains the complete sentence and original glyphs.
            s.isLyricRest=true;v.update(s);v.sampleFixtureFrame(delta:0,settled:true,time:0.5)
            check(!v.nodePresentation.isEmpty,"An inactive musical rest retains its sentence")
            v.setRenderingEnabled(false)
            check(v.sceneDiagnostics["ownedClockRunning"] as? Bool==false,"Optimized motion owns no extra clock after retirement")
            reports.append(["expanded":mode,"maximumSameRowNeighborTravelPoints":maximumNeighborTravel,"encoreMaximumChannelDelta":colorDelta,"retainedNodes":snapshot.count])
        }
        try JSONSerialization.data(withJSONObject:["passed":true,"checks":checks,"rows":reports,"windowsPresented":false,"preferencesChanged":false,"scope":"Actual retained geometry and Retina artwork pixels. Existing Naruto line-motion regression separately covers60/120Hz row continuity and reversal. No compositorFPS claim."],options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("verification.json"))
        print("PASS optimized Naruto: \(checks) geometry/retained-fill/Retina-art/lifecycle checks")
    }
}
