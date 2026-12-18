import AppKit

/// Immersive lyrics reflow around the actual clock/player targets. Wallpaper
/// and backing drawables remain full-display; ordinary desktop/lock lyric
/// regions never enter this policy.
enum ImmersiveSceneLayout {
    static func lyricViewport(in bounds:NSRect,clockFrame:NSRect,playerFrame:NSRect?,horizontalGutter:CGFloat = 12)->NSRect {
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width>1,bounds.height>1 else {return bounds}
        let margin=min(CGFloat(24),min(bounds.width,bounds.height)*0.04)
        let gutter=horizontalGutter.isFinite ? min(bounds.width*0.2,max(12,horizontalGutter)):12
        // Ribbon's unchanged context words extend past their anchor canvas.
        // A horizontal-only gutter also protects the physical screen edges;
        // no vertical space, font metrics or text visibility is sacrificed.
        let available=bounds.insetBy(dx:max(margin,gutter),dy:margin)
        // Reserve the clock's short upward entrance too, so its movement never
        // requires a per-frame layout retarget or a second animation clock.
        let clock=clockFrame.union(clockFrame.offsetBy(dx:0,dy:16))
        let obstacles=[clock,playerFrame].compactMap{$0}.filter{!$0.isEmpty && !$0.isNull}
        var regions=[available]
        for obstacle in obstacles {
            regions=regions.flatMap { region -> [NSRect] in
                let cut=region.intersection(obstacle.insetBy(dx:-gutter,dy:-12))
                guard !cut.isNull,cut.width>0,cut.height>0 else{return[region]}
                return [NSRect(x:region.minX,y:region.minY,width:cut.minX-region.minX,height:region.height),
                        NSRect(x:cut.maxX,y:region.minY,width:region.maxX-cut.maxX,height:region.height),
                        NSRect(x:region.minX,y:region.minY,width:region.width,height:cut.minY-region.minY),
                        NSRect(x:region.minX,y:cut.maxY,width:region.width,height:region.maxY-cut.maxY)]
                    .filter{$0.width>1 && $0.height>1}
            }
        }
        // Area first, then a deterministic preference for the wider region.
        // No minimum font/scale policy or glyph clipping is introduced here.
        return regions.max { a,b in
            let delta=a.width*a.height-b.width*b.height
            return abs(delta)>0.001 ? delta<0 : a.width<b.width
        } ?? available
    }
}
