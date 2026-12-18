import AppKit
import ImageIO

@main @MainActor enum WaveVariantTests {
    struct Profile {
        let name: String
        let mode: AmbientAnimationMode
        let version: LightMotionVersion
        var speed: Double {
            switch mode {case .wavePerimeter:return 0.14;case .cometTrail:return 0.19;case .plasmaStorm:return 0.12;case .emberWake:return 0.14;default:return 0.075}
        }
        func time(forHeadPhase target: Double) -> Double {
            guard mode == .wavePerimeter else { return target/speed }
            var low=0.0,high=1.0
            for _ in 0..<40 {let mid=(low+high)*0.5;if version.waveFlowPhase(mid)<target{low=mid}else{high=mid}}
            return (low+high)*0.5/speed
        }
    }
    static var checks = 0
    static func check(_ yes: Bool, _ note: String) { guard yes else { fputs("FAIL: \(note)\n",stderr); exit(1) }; checks += 1 }
    static func bytes(_ image: CGImage) -> Data { image.dataProvider!.data! as Data }
    static func save(_ image: CGImage, _ url: URL) {
        let target = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(target,image,nil); check(CGImageDestinationFinalize(target),"PNG export")
    }
    static func alpha(_ image: CGImage, _ x: Int, _ y: Int) -> Double { Double(bytes(image)[y*image.bytesPerRow+x*4+3])/255 }
    static func metrics(_ image: CGImage) -> [String: Double] {
        let data = bytes(image), w = image.width, h = image.height
        var total = 0.0, luminance = 0.0, pixels05 = 0.0, pixels50 = 0.0, depthSum = 0.0, middlePeak = 0.0, maxAlpha = 0.0
        for y in 0..<h { for x in 0..<w {
            let i = y*image.bytesPerRow+x*4, a = Double(data[i+3])/255
            total += a; maxAlpha = max(maxAlpha,a)
            // Actual GPU output is BGRA, premultiplied, little-endian.
            luminance += (Double(data[i+2])*0.2126+Double(data[i+1])*0.7152+Double(data[i])*0.0722)/255
            if a > 0.05 { pixels05 += 1 }; if a > 0.5 { pixels50 += 1 }
            depthSum += Double(min(x,w-1-x,y,h-1-y))*a
            if x > w*3/10 && x < w*7/10 && y > h*3/10 && y < h*7/10 { middlePeak = max(middlePeak,a) }
        } }
        return ["alphaMass":total,"premultipliedLuminanceMass":luminance,"coverageAbove05":pixels05/Double(w*h),"coverageAbove50":pixels50/Double(w*h),"meanInwardDepthPixels":depthSum/max(0.0001,total),"centerMaximumAlpha":middlePeak,"maximumAlpha":maxAlpha]
    }
    static func meanAlphaDifference(_ a: CGImage, _ b: CGImage) -> Double {
        let first = bytes(a), second = bytes(b); var total = 0.0
        for y in 0..<a.height { for x in 0..<a.width { let i = y*a.bytesPerRow+x*4+3; total += Double(abs(Int(first[i])-Int(second[i])))/255 } }
        return total/Double(a.width*a.height)
    }
    static func maximumAlphaDifference(_ a: CGImage, _ b: CGImage) -> Double {
        let first = bytes(a), second = bytes(b); var peak = 0
        for y in 0..<a.height { for x in 0..<a.width { let i = y*a.bytesPerRow+x*4+3; peak = max(peak,abs(Int(first[i])-Int(second[i]))) } }
        return Double(peak)/255
    }
    static func crestVariation(_ image: CGImage) -> [String:Double] {
        let data=bytes(image);var positions=[Double]()
        for x in stride(from:40,to:image.width-40,by:8) {
            var peak=0.0,total=0.0,weighted=0.0
            for y in 1..<100 {peak=max(peak,Double(data[y*image.bytesPerRow+x*4+3])/255)}
            guard peak>0.15 else{continue}
            for y in 1..<100 {let a=max(0,Double(data[y*image.bytesPerRow+x*4+3])/255-peak*0.6);total+=a;weighted+=Double(y)*a}
            if total>0 {positions.append(weighted/total)}
        }
        guard !positions.isEmpty else{return ["range":0,"standardDeviation":0]}
        let average=positions.reduce(0,+)/Double(positions.count),variance=positions.reduce(0){$0+pow($1-average,2)}/Double(positions.count)
        return ["range":positions.max()!-positions.min()!,"standardDeviation":sqrt(variance),"brightColumnSamples":Double(positions.count)]
    }
    static func filledCore(_ image:CGImage)->[String:Double] {
        let data=bytes(image);var bestMass = -1.0,result=[String:Double]()
        for x in stride(from:80,to:image.width-80,by:4) {
            var mass=0.0,run=0,longest=0,total=0,runs=0,start=0,bestStart=0
            for y in 1..<min(200,image.height) {
                let a=Double(data[y*image.bytesPerRow+x*4+3])/255;mass+=a
                if a>0.25 {if run==0{start=y;runs+=1};run+=1;total+=1;if run>longest{longest=run;bestStart=start}}else{run=0}
            }
            if mass>bestMass {bestMass=mass;result=["x":Double(x),"contiguousWidthPoints":Double(longest),"pixelsAbove25":Double(total),"componentsAbove25":Double(runs),"coreStartInsetPoints":Double(bestStart),"contiguousFraction":Double(longest)/Double(max(1,total))]}
        }
        return result
    }
    static func exportEarlyWaveReview(_ out:URL)throws->[[String:Any]] {
        let view=AmbientLightView(frame:.init(x:0,y:0,width:1600,height:1000))
        var state=AmbientRenderState(primary:NSColor(srgbRed:0.66,green:0.16,blue:1,alpha:1),secondary:NSColor(srgbRed:0.19,green:0.18,blue:1,alpha:1),intensity:0.5,bass:0.4,treble:0.3,beat:0.6,thickness:0.38,glow:0.72,mode:.wavePerimeter)
        var crests:[(String,CGImage)]=[],phases:[(String,CGImage)]=[],normal:[(String,CGImage)]=[],maximum:[(String,CGImage)]=[],rows=[[String:Any]]()
        for version in AmbientAnimationMode.wavePerimeter.availableVersions {
            let speed=0.14
            state.version=version;state.thickness=0.38;state.notchWidth=0;state.notchDepth=0;state.time=0.135/speed;view.update(state)
            let image=view.renderSnapshot(width:1600,height:1000)!,core=filledCore(image)
            check(core["contiguousWidthPoints"]!>=14 && core["contiguousFraction"]!>=0.85 && core["coreStartInsetPoints"]!<=4,"Each Wave is one broad filled core connected to the rim")
            crests.append((version.title(for:.wavePerimeter),image));rows.append(["version":version.rawValue,"filledCore":core])
            for phase in [0.135,0.40,0.72] {state.time=phase/speed;view.update(state);phases.append((version.title(for:.wavePerimeter)+" · phase "+String(phase),view.renderSnapshot(width:1600,height:1000)!))}
            for thickness in [0.38,1.0] {for head in [0.01,0.025,0.155] {
                state.thickness=thickness;state.time=Profile(name:"Surge",mode:.wavePerimeter,version:.one).time(forHeadPhase:head);state.notchWidth=head==0.155 ? 208:0;state.notchDepth=head==0.155 ? 32:0;view.update(state)
                let full=view.renderSnapshot(width:1600,height:1000)!,crop=full.cropping(to:.init(x:head==0.155 ? 560:0,y:0,width:480,height:280))!
                let title=version.title(for:.wavePerimeter)+" · "+(head==0.155 ? "notch":"corner "+String(head))
                if thickness==1 {maximum.append((title,crop))}else{normal.append((title,crop))}
                check(alpha(full,800,500)==0,"Water at maximum thickness preserves the clear center")
                if head==0.155 {check(alpha(full,800,10)==0,"Thick water preserves the physical notch cutout")}
            }}
        }
        edgeSheet(crests,url:out.appendingPathComponent("corrected-water-crests.png"));sheet(phases,url:out.appendingPathComponent("corrected-water-phase-filmstrip.png"));sheet(normal,url:out.appendingPathComponent("water-corners-normal.png"));sheet(maximum,url:out.appendingPathComponent("water-corners-maximum.png"))
        try JSONSerialization.data(withJSONObject:rows,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("early-filled-core-metrics.json"))
        return rows
    }
    static func edgePeaks(_ image: CGImage) -> [Double] {
        let data = bytes(image), w = image.width, h = image.height; var peaks = [Double](repeating:0,count:4)
        for x in stride(from:24,to:w-24,by:2) { for inset in 1..<70 {
            peaks[0] = max(peaks[0],Double(data[inset*image.bytesPerRow+x*4+3])/255)
            peaks[2] = max(peaks[2],Double(data[(h-1-inset)*image.bytesPerRow+x*4+3])/255)
        } }
        for y in stride(from:24,to:h-24,by:2) { for inset in 1..<70 {
            peaks[1] = max(peaks[1],Double(data[y*image.bytesPerRow+(w-1-inset)*4+3])/255)
            peaks[3] = max(peaks[3],Double(data[y*image.bytesPerRow+inset*4+3])/255)
        } }
        return peaks
    }
    static func sheet(_ items: [(String,CGImage)], columns: Int = 3, url: URL) {
        let tileW = 600, tileH = 410, rows = (items.count+columns-1)/columns
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:tileW*columns,pixelsHigh:tileH*rows,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor(srgbRed:0.045,green:0.047,blue:0.06,alpha:1).setFill(); NSRect(x:0,y:0,width:tileW*columns,height:tileH*rows).fill()
        for (i,item) in items.enumerated() {
            let x = CGFloat((i%columns)*tileW), y = CGFloat((rows-1-i/columns)*tileH)
            let rect = NSRect(x:x+8,y:y+9,width:584,height:365)
            NSColor.black.setFill(); rect.fill()
            NSImage(cgImage:item.1,size:.init(width:item.1.width,height:item.1.height)).draw(in:rect)
            (item.0 as NSString).draw(at:.init(x:x+13,y:y+382),withAttributes:[.font:NSFont.systemFont(ofSize:17,weight:.semibold),.foregroundColor:NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState(); save(bitmap.cgImage!,url)
    }
    static func edgeSheet(_ items: [(String,CGImage)], url: URL) {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1600,pixelsHigh:210*items.count,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSColor.black.setFill(); NSRect(x:0,y:0,width:1600,height:210*items.count).fill()
        for (i,item) in items.enumerated() {
            let y = CGFloat((items.count-1-i)*210)
            let crop = item.1.cropping(to:.init(x:0,y:0,width:1600,height:180))!
            NSImage(cgImage:crop,size:.init(width:1600,height:180)).draw(in:.init(x:0,y:y,width:1600,height:180))
            (item.0 as NSString).draw(at:.init(x:15,y:y+188),withAttributes:[.font:NSFont.systemFont(ofSize:17,weight:.semibold),.foregroundColor:NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState(); save(bitmap.cgImage!,url)
    }
    static func flowCurves(_ out: URL) throws -> [[String:Any]] {
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1800,pixelsHigh:1000,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)!
        NSColor(white:0.035,alpha:1).setFill();NSRect(x:0,y:0,width:1800,height:1000).fill()
        let plots=[NSRect(x:90,y:520,width:1450,height:340),NSRect(x:90,y:90,width:1450,height:300)]
        func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=16,_ color:NSColor = .white){(text as NSString).draw(at:.init(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:size),.foregroundColor:color])}
        label("Smooth packet pacing · one complete loop",90,935,27)
        label("Head progress · always forward",90,885,19);label("Relative travel speed · soft dwell and surge",90,415,19)
        for (i,rect) in plots.enumerated() {
            for j in 0...4 {
                let x=rect.minX+rect.width*CGFloat(j)/4,path=NSBezierPath();path.move(to:.init(x:x,y:rect.minY));path.line(to:.init(x:x,y:rect.maxY));NSColor(white:0.17,alpha:1).setStroke();path.stroke();label(String(format:"%.2f",Double(j)/4),x-15,rect.minY-28,13,.lightGray)
                let y=rect.minY+rect.height*CGFloat(j)/4,horizontal=NSBezierPath();horizontal.move(to:.init(x:rect.minX,y:y));horizontal.line(to:.init(x:rect.maxX,y:y));horizontal.stroke();label(String(format:"%.1f",Double(j)/4*(i==0 ? 1:2)),45,y-7,13,.lightGray)
            }
            label("Integrated travel phase",rect.midX-85,rect.minY-60,15,.lightGray)
        }
        let colors:[NSColor]=[.systemCyan,.systemYellow,.systemOrange,.systemPurple]
        var result=[[String:Any]](),csv="version,linearPhase,headPhase,relativeSpeed\n"
        for (index,version) in AmbientAnimationMode.wavePerimeter.availableVersions.enumerated() {
            let phases=(0...2048).map{Double($0)/2048},positions=phases.map{version.waveFlowPhase($0)},rates=phases.map{version.waveFlowRate($0)}
            check(zip(positions,positions.dropFirst()).allSatisfy{$0<$1},"Every Wave timing curve stays strictly forward")
            check(rates.min()!>0 && rates.max()!/rates.min()!>3,"Every Wave version has smooth dwell and surge without reversing")
            check(abs(positions.first!)<1e-12 && abs(positions.last!-1)<1e-12,"Wave phase maps both loop endpoints exactly")
            check(abs(version.waveFlowRate(0)-version.waveFlowRate(1))<1e-12,"Wave speed is continuous at the loop seam")
            for (plot,values) in [positions,rates].enumerated() {
                let rect=plots[plot],path=NSBezierPath()
                for (j,value) in values.enumerated(){let point=CGPoint(x:rect.minX+CGFloat(phases[j])*rect.width,y:rect.minY+CGFloat(value/(plot==0 ? 1:2))*rect.height);if j==0{path.move(to:point)}else{path.line(to:point)}}
                colors[index].setStroke();path.lineWidth=3;path.stroke()
            }
            label(version.title(for:.wavePerimeter),1580,840-CGFloat(index)*48,19,colors[index])
            for i in phases.indices{csv+="\(version.rawValue),\(phases[i]),\(positions[i]),\(rates[i])\n"}
            result.append(["version":version.rawValue,"title":version.title(for:.wavePerimeter),"minimumRelativeSpeed":rates.min()!,"maximumRelativeSpeed":rates.max()!,"maximumToMinimumSpeed":rates.max()!/rates.min()!])
        }
        NSGraphicsContext.restoreGraphicsState();save(bitmap.cgImage!,out.appendingPathComponent("wave-packet-timing-curves.png"));try csv.write(to:out.appendingPathComponent("wave-packet-timing-curves.csv"),atomically:true,encoding:.utf8)
        return result
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let out = URL(fileURLWithPath:CommandLine.arguments[1]); try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let modes: [AmbientAnimationMode] = [.wavePerimeter,.cometTrail,.plasmaStorm,.emberWake]
        let profiles = [Profile(name:"Perimeter Orbit",mode:.perimeter,version:.four)] + modes.flatMap {mode in mode.availableVersions.map { Profile(name:mode.rawValue+" · "+$0.title(for:mode),mode:mode,version:$0) }}
        check(LightMotionVersion.allCases == [.one,.two,.three,.four],"Legacy raw values remain decodable before canonical normalization")
        check(AmbientRenderState(primary:.white,secondary:.white).version == .four,"Legacy raw default stays decodable before family normalization")
        for value in LightMotionVersion.allCases { check(try JSONDecoder().decode(LightMotionVersion.self,from:JSONEncoder().encode(value)) == value,"Version setting round trip") }
        for mode in modes { check(mode.reactsToAudio && !mode.hasVersions && mode.fixedVersion != nil && mode.availableVersions.count==1,"Every fixed family responds to audio without alternate looks");for version in mode.availableVersions {check(!version.title(for:mode).isEmpty && !version.detail(for:mode).isEmpty,"Every option has a readable title and detail")} }
        for retired in ["Aurora Ribbon","Pulse Contour"] {check(try JSONDecoder().decode(AmbientAnimationMode.self,from:JSONEncoder().encode(retired)) == .perimeter,"Retired modes safely migrate to Orbit")}
        let timingCurves=try flowCurves(out)
        let earlyWaveReview=try exportEarlyWaveReview(out)
        for playing in [false,true] {
            let selection=AmbientLightView(frame:.init(x:0,y:0,width:1600,height:1000))
            var sample=AmbientRenderState(primary:.white,secondary:.blue,time:1.3,mode:.wavePerimeter,playing:playing,version:.one)
            selection.update(sample);let head=selection.qualityDiagnostics["integratedHeadPhase"] as! Double
            for version in [LightMotionVersion.two,.three,.four,.one] {sample.version=version;selection.update(sample);check(abs((selection.qualityDiagnostics["integratedHeadPhase"] as! Double)-head)<0.000001,"Legacy Wave inputs cannot change the canonical integrated head position")}
        }
        let view = AmbientLightView(frame:.init(x:0,y:0,width:1600,height:1000)); check(view.rendererAvailable,"Actual Metal pipeline compiles")
        let violet = NSColor(srgbRed:0.66,green:0.16,blue:1,alpha:1), blue = NSColor(srgbRed:0.19,green:0.18,blue:1,alpha:1)
        var state = AmbientRenderState(primary:violet,secondary:blue,intensity:0.5,bass:0.4,treble:0.3,beat:0.6,thickness:0.38,glow:0.72)
        var rows: [[String:Any]] = [], contact: [(String,CGImage)] = [], strength = [Double](), samples = [CGImage]()
        for profile in profiles {
            state.mode = profile.mode; state.version = profile.version; state.time = 0.135/profile.speed
            view.update(state); let current = view.renderSnapshot(width:1600,height:1000)!, currentMetrics = metrics(current)
            if let fixed=profile.mode.fixedVersion {
                for incoming in LightMotionVersion.allCases {
                    state.version=incoming;view.update(state)
                    check(view.qualityDiagnostics["version"] as? Int == fixed.rawValue && view.qualityDiagnostics["versionUniform"] as? Double == Double(fixed.rawValue-1),"Fixed looks normalize stored and shader versions")
                    check(bytes(view.renderSnapshot(width:1600,height:1000)!) == bytes(current),"Every incoming version produces the one retained fixed look")
                }
                state.version=profile.version;view.update(state)
            }
            check(currentMetrics["centerMaximumAlpha"] == 0,"\(profile.name) leaves the center entirely transparent")
            check(currentMetrics["coverageAbove05"]! < 0.13,"\(profile.name) remains an edge effect")
            if profile.mode == .wavePerimeter { check(view.qualityDiagnostics["versionUniform"] as? Double == Double(profile.version.rawValue-1),"Variant reaches the actual shader uniform"); strength.append(currentMetrics["alphaMass"]!) }
            let file = profile.name.lowercased().replacingOccurrences(of:" · ",with:"-").replacingOccurrences(of:" ",with:"-")
            save(current,out.appendingPathComponent("\(file)-transparent.png"))
            save(view.renderSnapshot(width:1600,height:1000,background:.black)!,out.appendingPathComponent("\(file)-on-black.png"))
            contact.append((profile.name,current)); samples.append(current)
            state.time += 1/120; view.update(state); let next = view.renderSnapshot(width:1600,height:1000)!
            let adjacentDifference = meanAlphaDifference(current,next)
            state.time = 0.135/profile.speed+1/60;view.update(state);let sixty = view.renderSnapshot(width:1600,height:1000)!
            let adjacent60 = meanAlphaDifference(current,sixty)
            check(adjacent60<0.014,"\(profile.name) remains continuous in a60Hz elapsed-time step")
            if profile.mode == .wavePerimeter {let peaks=edgePeaks(current);check(peaks.max()!>0.65 && peaks.min()!<0.012,"Wave keeps a bright active arc and an almost unlit inactive edge")}
            check(adjacentDifference > 0 && adjacentDifference < 0.008,"\(profile.name) advances continuously in a120Hz elapsed-time step")
            var travels: [[String:Any]] = []
            if profile.mode == .wavePerimeter { for (name,phase,expected) in [("top",0.12,0),("right",0.40,1),("bottom",0.62,2),("left",0.90,3)] {
                state.time = profile.time(forHeadPhase:phase); view.update(state); let edgeImage = view.renderSnapshot(width:640,height:400)!, peaks = edgePeaks(edgeImage)
                check(peaks[expected] >= peaks.max()!-0.04 && peaks.max()!/peaks.min()! > 2.0,"\(profile.name) moves its bright train to \(name), retaining dim opposite edges")
                check(alpha(edgeImage,320,200) == 0,"\(profile.name) keeps its center clear at the \(name) edge")
                travels.append(["edge":name,"phase":phase,"edgePeaks":peaks])
            } }
            state.time = 1/profile.speed-0.0001; view.update(state); let beforeWrap = view.renderSnapshot(width:640,height:400)!
            state.time = 1/profile.speed+0.0001; view.update(state); let afterWrap = view.renderSnapshot(width:640,height:400)!
            let wrap = maximumAlphaDifference(beforeWrap,afterWrap)
            check(wrap < 0.04,"\(profile.name) preserves light continuity across phase wrap")
            var longSeams: [[String:Any]] = []
            if profile.mode.hasVersions || profile.mode.fixedVersion != nil { for amount in [0.35,0.63,1.0] {
                state.animationIntensity = amount
                var prior: CGImage?, differences = [Double]()
                for tick in -3...3 {
                    state.time = 10000+Double(tick)/120; view.update(state); let sample = view.renderSnapshot(width:640,height:400)!
                    if let prior { differences.append(meanAlphaDifference(prior,sample)) }; prior = sample
                }
                let typical=differences.sorted()[differences.count/2],seamRatio=differences.max()!/max(0.0000001,typical)
                check(differences.max()! < 0.012 && seamRatio < 2.8,"\(profile.name) stays continuous at the10000-second seam at fractional motion\(amount)")
                longSeams.append(["motion":amount,"adjacent120HzMeanAlphaDeltas":differences,"maximumToMedianDeltaRatio":seamRatio])
            } }
            state.animationIntensity = 1
            state.time = 0.135/profile.speed; state.playing = false; view.update(state)
            let paused = bytes(view.renderSnapshot(width:640,height:400)!); state.time += 10; view.update(state)
            check(paused == bytes(view.renderSnapshot(width:640,height:400)!),"\(profile.name) freezes while paused")
            view.setRenderingEnabled(true); check(view.qualityDiagnostics["animationClockRunning"] as? Bool == false,"\(profile.name) stops the paused GPU clock")
            state.playing = true; state.time = 0.135/profile.speed; view.update(state)
            check(view.qualityDiagnostics["animationClockRunning"] as? Bool == true,"\(profile.name) resumes the existing clock")
            view.setRenderingEnabled(false); check(view.qualityDiagnostics["animationClockRunning"] as? Bool == false,"\(profile.name) stops when hidden")
            state.animationIntensity = 0; view.update(state); let reduced = bytes(view.renderSnapshot(width:640,height:400)!); state.time += 2; view.update(state)
            check(reduced == bytes(view.renderSnapshot(width:640,height:400)!),"\(profile.name) respects zero/reduced motion"); state.animationIntensity = 1
            state.time = 0.135/profile.speed; view.update(state); let miniature = view.renderSnapshot(width:192,height:108)!, miniatureMetrics = metrics(miniature)
            // Orbit's existing long halo is preserved byte-for-byte; the new
            // recipes additionally confine their glow on a small gallery tile.
            check((profile.mode == .perimeter || miniatureMetrics["centerMaximumAlpha"] == 0) && miniatureMetrics["maximumAlpha"]! > 0.15,"\(profile.name) preserves its visible crest and new-style confinement in a narrow gallery preview")
            state.time = profile.time(forHeadPhase:0.155); state.notchWidth = 180; state.notchDepth = 32; view.update(state)
            let notch = view.renderSnapshot(width:1600,height:1000)!
            check(alpha(notch,800,10) == 0 && (1..<100).map{alpha(notch,800,$0)}.max()! > 0.02,"\(profile.name) follows the real notch and clears its cutout")
            save(notch,out.appendingPathComponent("\(file)-notch.png")); state.notchWidth = 0; state.notchDepth = 0
            // Measure the same native logical canvas at1× and2×, without lowering density.
            view.frame.size = .init(width:1728,height:1117); view.layoutSubtreeIfNeeded(); view.setDisplayScale(1); view.update(state)
            let one = view.renderDisplaySnapshot()!; view.setDisplayScale(2); let retina = view.renderDisplaySnapshot()!
            check(retina.width == 3456 && retina.height == 2234,"\(profile.name) retains native Retina resolution")
            for y in [2,7,14,25,45] {
                let sample = (alpha(retina,600,y*2)+alpha(retina,601,y*2)+alpha(retina,600,y*2+1)+alpha(retina,601,y*2+1))*0.25
                check(abs(sample-alpha(one,300,y)) < 0.12,"\(profile.name) preserves logical light width on Retina")
            }
            var timings = [Double]()
            for _ in 0..<4 { _ = view.renderDisplaySnapshot(); timings.append(view.qualityDiagnostics["lastSnapshotGPUMs"] as! Double) }
            save(retina,out.appendingPathComponent("\(file)-retina.png"))
            rows.append(["name":profile.name,"metrics":currentMetrics,"adjacent120HzMeanAlphaDelta":adjacentDifference,"adjacent60HzMeanAlphaDelta":adjacent60,"topCrestVariation":crestVariation(current),"baseCyclesPerSecond":view.qualityDiagnostics["basePhaseSpeed"]!,"phaseWrapMaximumAlphaDelta":wrap,"nativeSnapshotGPUCommandMs":timings,"waveFourEdgeTravel":travels,"longClockSeams":longSeams,"edgePeaks":edgePeaks(current)])
            view.frame.size = .init(width:1600,height:1000); view.layoutSubtreeIfNeeded(); view.setDisplayScale(1)
        }
        for mode in modes {check(profiles.filter{$0.mode==mode}.count==1,"Each family renders its one retained look")}
        check(strength.count==1,"Wave exposes the retained Surge look only")
        let orbitMass = metrics(samples[0])["alphaMass"]!, surgeRatio = strength.last!/orbitMass
        check(surgeRatio > 0.8 && surgeRatio < 6.0,"Active Wave remains visible while the inactive light is reduced")
        for index in 2..<samples.count {check(meanAlphaDifference(samples[index-1],samples[index])>0.0001,"The four retained families have distinct rendered geometry")}
        sheet(contact,url:out.appendingPathComponent("light-styles-contact-sheet.png"))
        for mode in modes { let selected=contact.enumerated().filter{profiles[$0.offset].mode==mode}.map(\.element);edgeSheet(selected,url:out.appendingPathComponent(mode.rawValue.lowercased().replacingOccurrences(of:" ",with:"-")+"-full-size-crests.png")) }
        var phases: [(String,CGImage)] = []
        state.primary=violet;state.secondary=blue;state.intensity=0.5;state.bass=0.4;state.beat=0.6;state.playing=true;state.animationIntensity=1
        for mode in modes {
            let profile=profiles.first{$0.mode==mode && $0.version == (mode.fixedVersion ?? .four)}!
            state.mode=mode;state.version = profile.version
            for phase in [0.135,0.40,0.72] {
                state.time=phase/profile.speed;view.update(state);let image=view.renderSnapshot(width:1600,height:1000)!
                phases.append((profile.name+" · phase\(phase)",image))
            }
        }
        sheet(phases,url:out.appendingPathComponent("retained-family-phase-filmstrip.png"))
        var wavePhases:[(String,CGImage)]=[]
        for profile in profiles where profile.mode == .wavePerimeter {
            state.mode=profile.mode;state.version=profile.version
            for phase in [0.135,0.40,0.72] {state.time=phase/profile.speed;view.update(state);wavePhases.append((profile.name+" · phase "+String(phase),view.renderSnapshot(width:1600,height:1000)!))}
        }
        sheet(wavePhases,url:out.appendingPathComponent("surge-packet-phase-filmstrip.png"))

        edgeSheet(Array(contact.prefix(5)),url:out.appendingPathComponent("retained-family-top-edges.png"))
        var paletteRows: [[String:Any]] = [], colorContact: [(String,CGImage)] = []
        let palettes: [(String,NSColor,NSColor,Bool)] = [("White",.white,.white,false),("Amber",NSColor(srgbRed:1,green:0.55,blue:0.13,alpha:1),.white,false),("Cyan",NSColor(srgbRed:0.08,green:0.82,blue:1,alpha:1),NSColor(srgbRed:0.07,green:0.2,blue:0.9,alpha:1),true),("Dark violet",NSColor(srgbRed:0.24,green:0.03,blue:0.48,alpha:1),NSColor(srgbRed:0.06,green:0.03,blue:0.19,alpha:1),true)]
        for (palette,a,b,two) in palettes { for profile in profiles.dropFirst() {
            state.mode = profile.mode; state.version = profile.version; state.primary = a; state.secondary = b; state.twoColors = two; state.time = 0.40/profile.speed
            view.update(state); let image = view.renderSnapshot(width:640,height:400)!, m = metrics(image)
            check(m["centerMaximumAlpha"] == 0 && m["maximumAlpha"]! > 0.15,"\(profile.name) keeps a visible edge and clear center in \(palette)")
            let lightBackground = view.renderSnapshot(width:640,height:400,background:NSColor(srgbRed:0.85,green:0.86,blue:0.89,alpha:1))!
            check(alpha(lightBackground,320,200) == 1,"\(profile.name) composes over light wallpaper")
            paletteRows.append(["palette":palette,"name":profile.name,"twoColors":two,"metrics":m])
            if profile.version == (profile.mode.fixedVersion ?? .four) { colorContact.append(("\(profile.name) · \(palette)",image)); colorContact.append(("\(profile.name) · light",lightBackground)) }
        } }
        sheet(colorContact,columns:4,url:out.appendingPathComponent("palette-wallpaper-contact-sheet.png"))
        // Audio changes geometry/exposure, while source selection and the pause fade remain owned by the overlay.
        for profile in profiles.dropFirst() {
            state.mode = profile.mode; state.version = profile.version; state.time = 0.135/profile.speed; state.intensity = 0; state.bass = 0; state.beat = 0; view.update(state)
            let quiet = bytes(view.renderSnapshot(width:640,height:400)!); state.intensity = 1; state.bass = 1; state.beat = 1; view.update(state)
            check(quiet != bytes(view.renderSnapshot(width:640,height:400)!),"\(profile.name) responds to beat energy")
        }
        let result: [String:Any] = ["passed":true,"checks":checks,"scope":"Actual Metal snapshots: fixed Surge/Meteor Rush/Arc/Flare, legacy normalization, filled water, nonlinear pacing, notch, palettes, native Retina and scheduling. GPU command timings are offscreen snapshot costs, not physical compositor FPS.","profiles":rows,"paletteResults":paletteRows,"waveAlphaMasses":strength,"surgeToOrbitAlphaMass":surgeRatio,"waveTimingCurves":timingCurves,"filledWaveCores":earlyWaveReview,"refreshPolicy":view.qualityDiagnostics]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("verification.json"))
        print("PASS \(checks) Wave variants/new-light GPU, palette, Retina and scheduling checks; Surge/Orbit \(surgeRatio)")
    }
}
