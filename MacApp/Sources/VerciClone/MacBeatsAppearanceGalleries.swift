import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Browsing categories are independent of the seventeen lyric styles.
enum MacBeatsWallpaperCategory: Equatable {
    case original
    case style(LyricVisualStyle)

    static var all: [Self] { [.original] + LyricVisualStyle.allCases.map(Self.style) }
    static var originalWallpapers: [LyricModeWallpaper] {
        [.chocolate, .blackPaint, .charcoalPaint, .whitePaint, .bluePaint, .redPaint,
         .obsidianPaint, .graphitePaint, .ashPaint, .supermanPaint, .spidermanPaint,
         .spiderNoirPaint, .blueLockNoirPaint, .haikyuuNoirPaint]
    }
    var id: String {
        switch self { case .original: return "original"; case .style(let style): return style.rawValue }
    }
    var title: String {
        switch self { case .original: return "Original"; case .style(let style): return style.rawValue }
    }
    var style: LyricVisualStyle? {
        guard case .style(let style) = self else { return nil }
        return style
    }
    static var choices: [MacBeatsNativeChoice] {
        all.map { .init(id: $0.id, title: $0.title, symbol: $0 == .original ? "paintpalette" : "paintbrush.pointed") }
    }
    init?(id: String) {
        if id == "original" { self = .original }
        else if let style = LyricVisualStyle(rawValue: id) { self = .style(style) }
        else { return nil }
    }
}

/// The library is shared; the selected canvas belongs to the caller's profile.
/// Omitting this adapter retains the existing lock-screen selection behavior.
struct MacBeatsWallpaperSelectionAdapter {
    let scopeID: String
    let read: () -> (wallpaper: LyricModeWallpaper, path: String, customURL: URL?)
    let selectWallpaper: (LyricModeWallpaper) -> Void
    let selectImage: (URL) -> Void
    var lyricStyle: (() -> LyricVisualStyle)? = nil
    var designVariant: (() -> Int)? = nil
    var selectDesign: ((LyricModeWallpaper, Int) -> Void)? = nil
    var category: (() -> LyricVisualStyle?)? = nil
    var initialCollection: String? = nil
    var originalCategory = false
}

struct BeatsWallpaperGallery: NSViewRepresentable {
    let settings: AppSettings
    let artwork: NSImage?
    var onChange: () -> Void
    var selectionAdapter: MacBeatsWallpaperSelectionAdapter? = nil
    @Environment(\.macBeatsTheme) private var appTheme
    func makeNSView(context:Context)->MacBeatsWallpaperGalleryView { .init(settings:settings,onChange:onChange,selectionAdapter:selectionAdapter) }
    func updateNSView(_ view:MacBeatsWallpaperGalleryView,context:Context) {
        view.onChange=onChange;view.configureSelection(selectionAdapter);view.configure(artwork:artwork,accent:appTheme.palette.accent)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:MacBeatsWallpaperGalleryView,context:Context)->CGSize? {CGSize(width:proposal.width ?? 480,height:proposal.height ?? 400)}
    static func dismantleNSView(_ view:MacBeatsWallpaperGalleryView,coordinator:()) { view.suspend() }
}

struct BeatsClockGallery: NSViewRepresentable {
    @Binding var selection: LyricModeClockStyle
    let lyricTheme: LockControlsTheme
    @Environment(\.macBeatsTheme) private var appTheme
    func makeNSView(context:Context)->MacBeatsClockGalleryView { .init() }
    func updateNSView(_ view:MacBeatsClockGalleryView,context:Context) {
        view.onSelect={selection=$0}
        view.configure(selection:selection,theme:lyricTheme,accent:appTheme.palette.accent)
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:MacBeatsClockGalleryView,context:Context)->CGSize? {CGSize(width:proposal.width ?? 480,height:proposal.height ?? 330)}
    static func dismantleNSView(_ view:MacBeatsClockGalleryView,coordinator:()) { view.suspend() }
}

private struct GalleryRecord {
    var id:String,title:String,detail:String,symbol:String
    var url:URL?=nil,wallpaper:LyricModeWallpaper?=nil,clock:LyricModeClockStyle?=nil
    var designVariant:Int=0
}

private enum GalleryLayout {
    static let tileInset: CGFloat = 8
    static let gap: CGFloat = 12
    static let toolbarHeight: CGFloat = 32
    static let minimumTileWidth: CGFloat = 160
}

/// Visible native choices use the same card anatomy as the appearance galleries.
/// Source filters scroll horizontally; setup styles use a bounded card grid.
struct MacBeatsNativeChoice: Equatable {
    let id: String
    let title: String
    let symbol: String
}

@MainActor final class MacBeatsNativeChoiceGroup: NSView {
    enum Layout: Equatable { case row, grid }
    private let mode: Layout
    private let scroll = NSScrollView()
    private let document = NativeChoiceDocument()
    private var buttons: [NativeChoiceButton] = []
    private var options: [MacBeatsNativeChoice] = []
    private var selectedID = ""
    private var accent = NSColor.controlAccentColor
    private var columns = 1
    private var revealSelected = true
    var onSelect: (String) -> Void = { _ in }
    var choiceIDs: [String] { options.map(\.id) }
    var selectedChoiceID: String { selectedID }

    init(layout: Layout) {
        mode = layout
        super.init(frame: .zero)
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = layout == .row
        scroll.hasVerticalScroller = layout == .grid
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = document
        addSubview(scroll)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func configure(options: [MacBeatsNativeChoice], selected: String, accent: NSColor) {
        self.accent = accent
        if self.options != options {
            self.options = options
            buttons.forEach { $0.removeFromSuperview() }
            buttons = options.map { option in
                let button = NativeChoiceButton(option: option, multiline: mode == .grid)
                button.onPress = { [weak self] in
                    guard let self, let current = self.options.firstIndex(where: { $0.id == option.id }) else { return }
                    self.choose(current)
                }
                button.onNavigate = { [weak self] offset in
                    guard let self, let current = self.options.firstIndex(where: { $0.id == option.id }) else { return }
                    self.move(from: current, offset: offset)
                }
                document.addSubview(button)
                return button
            }
            needsLayout = true
        }
        let next = options.contains(where: { $0.id == selected }) ? selected : options.first?.id ?? ""
        if next != selectedID { revealSelected = true }
        selectedID = next
        syncSelection()
    }
    override func layout() {
        super.layout()
        scroll.frame = bounds
        let gap: CGFloat = 8
        let width = max(1, scroll.contentSize.width)
        switch mode {
        case .row:
            columns = max(1, buttons.count)
            var x: CGFloat = 0
            for button in buttons {
                let desired = min(188, max(110, button.labelWidth + 62))
                button.frame = NSRect(x: x, y: 0, width: desired, height: 32)
                x += desired + gap
            }
            document.frame = NSRect(x: 0, y: 0, width: max(width, x - gap), height: 32)
        case .grid:
            columns = max(1, Int((width + gap) / (116 + gap)))
            let itemWidth = floor((width - CGFloat(columns - 1) * gap) / CGFloat(columns))
            let rows = Int(ceil(Double(buttons.count) / Double(columns)))
            for (index, button) in buttons.enumerated() {
                button.frame = NSRect(x: CGFloat(index % columns) * (itemWidth + gap),
                    y: CGFloat(index / columns) * 60, width: itemWidth, height: 52)
            }
            document.frame = NSRect(x: 0, y: 0, width: width, height: max(bounds.height, CGFloat(rows) * 60 - gap))
        }
        if revealSelected, let index = options.firstIndex(where: { $0.id == selectedID }), buttons[index].bounds.width > 0 {
            buttons[index].scrollToVisible(buttons[index].bounds)
            revealSelected = false
        }
    }
    private func syncSelection() {
        for (index, button) in buttons.enumerated() {
            button.configure(selected: options[index].id == selectedID, accent: accent)
        }
    }
    private func choose(_ index: Int) {
        guard options.indices.contains(index) else { return }
        let id = options[index].id
        guard id != selectedID else { return }
        selectedID = id
        syncSelection()
        buttons[index].scrollToVisible(buttons[index].bounds)
        onSelect(id)
    }
    private func move(from index: Int, offset: Int) {
        let distance = abs(offset) == 2 ? (offset < 0 ? -columns : columns) : offset
        let next = min(buttons.count - 1, max(0, index + distance))
        guard buttons.indices.contains(next) else { return }
        choose(next)
        buttons[next].scrollToVisible(buttons[next].bounds)
        window?.makeFirstResponder(buttons[next])
    }
}

@MainActor private final class NativeChoiceDocument: NSView {
    override var isFlipped: Bool { true }
}

@MainActor private final class NativeChoiceButton: NSButton {
    private let option: MacBeatsNativeChoice
    private let multiline: Bool
    private var selected = false
    private var accent = NSColor.controlAccentColor
    private var icon: NSImage?
    private var hovered = false
    private var tracking: NSTrackingArea?
    var onPress: () -> Void = {}
    var onNavigate: (Int) -> Void = { _ in }
    var labelWidth: CGFloat { (option.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)]).width }
    init(option: MacBeatsNativeChoice, multiline: Bool) {
        self.option = option; self.multiline = multiline
        super.init(frame: .zero)
        title = option.title; isBordered = false; focusRingType = .exterior
        wantsLayer = true
        target = self; action = #selector(pressed)
        identifier = .init("native-choice-" + option.id)
        setAccessibilityLabel(option.title); toolTip = option.title
        configure(selected: false, accent: accent)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds.insetBy(dx: 2, dy: 2) }
    override func drawFocusRingMask() { NSColor.black.setFill(); NSBezierPath(roundedRect: focusRingMaskBounds, xRadius: 9, yRadius: 9).fill() }
    func configure(selected: Bool, accent: NSColor) {
        let changed = self.selected != selected || !self.accent.isEqual(accent) || icon == nil
        self.selected = selected; self.accent = accent; state = selected ? .on : .off
        setAccessibilityValue(selected ? "Selected" : "Not selected")
        guard changed else { return }
        let color = selected ? accent : NSColor.secondaryLabelColor
        icon = NSImage(systemSymbolName: option.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [color])))
        icon?.isTemplate = false
        needsDisplay = true
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            icon = nil; configure(selected: selected, accent: accent)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 10, yRadius: 10)
        (selected ? accent.withAlphaComponent(hovered ? 0.21 : 0.14) : NSColor.labelColor.withAlphaComponent(hovered ? 0.075 : 0.025)).setFill(); shape.fill()
        (selected ? accent.withAlphaComponent(0.9) : NSColor.separatorColor).setStroke(); shape.lineWidth = selected ? 1.5 : 0.75; shape.stroke()
        let slot = NSRect(x: 10, y: bounds.midY - 8, width: 16, height: 16)
        if let icon, icon.size.width > 0, icon.size.height > 0 {
            let scale = min(slot.width/icon.size.width, slot.height/icon.size.height)
            let size = NSSize(width: icon.size.width*scale, height: icon.size.height*scale)
            icon.draw(in: NSRect(x: slot.midX-size.width/2, y: slot.midY-size.height/2, width: size.width, height: size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = multiline ? .byWordWrapping : .byTruncatingTail
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let attributes: [NSAttributedString.Key:Any] = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
        let labelWidth = max(1, bounds.width-60)
        let measured = (option.title as NSString).boundingRect(with: NSSize(width: labelWidth, height: 30), options: [.usesLineFragmentOrigin,.usesFontLeading], attributes: attributes).height
        let height = min(30, ceil(measured))
        (option.title as NSString).draw(in: NSRect(x: 34, y: bounds.midY-height/2, width: labelWidth, height: height), withAttributes: attributes)
        let mark = NSRect(x: bounds.width-22, y: bounds.midY-6, width: 12, height: 12)
        if selected {
            accent.setFill(); NSBezierPath(ovalIn: mark).fill()
            let check = NSBezierPath(); check.move(to: NSPoint(x: mark.minX+3, y: mark.midY)); check.line(to: NSPoint(x: mark.minX+5, y: mark.midY+2)); check.line(to: NSPoint(x: mark.maxX-3, y: mark.minY+3))
            mbChoiceForeground(on: accent).setStroke(); check.lineWidth = 1.2; check.lineCapStyle = .round; check.lineJoinStyle = .round; check.stroke()
        } else { NSColor.tertiaryLabelColor.setStroke(); let ring = NSBezierPath(ovalIn: mark.insetBy(dx: 1, dy: 1)); ring.lineWidth = 0.8; ring.stroke() }
    }
    override func mouseDown(with event: NSEvent) { guard isEnabled else { return }; window?.makeFirstResponder(self); performClick(nil) }
    override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; performClick(nil); return true }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: onNavigate(-1)
        case 124: onNavigate(1)
        case 125: onNavigate(2)
        case 126: onNavigate(-2)
        default: super.keyDown(with: event)
        }
    }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        tracking = area; addTrackingArea(area); super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    @objc private func pressed() { onPress() }
}

/// Called from the button's draw pass, where semantic accents resolve in the
/// actual window appearance rather than whichever window was opened first.
@MainActor private func mbChoiceForeground(on accent: NSColor) -> NSColor {
    guard let rgb = accent.usingColorSpace(.sRGB) else { return .white }
    func linear(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    let luminance = linear(rgb.redComponent) * 0.2126 + linear(rgb.greenComponent) * 0.7152 + linear(rgb.blueComponent) * 0.0722
    return luminance > 0.179 ? .black : .white
}

private final class GalleryTileButton:NSButton {
    let picture=NSImageView(),nameLabel=NSTextField(labelWithString:""),detailLabel=NSTextField(labelWithString:"")
    private let check=NSImageView()
    var onPress:(()->Void)?
    var selected=false {didSet{if oldValue != selected {refreshSelection()}}}
    var accent=NSColor.controlAccentColor {didSet{if !oldValue.isEqual(accent) {refreshSelection()}}}
    override init(frame:NSRect) {
        super.init(frame:frame);title="";isBordered=false;bezelStyle = .regularSquare
        target=self;action=#selector(pressed);wantsLayer=true
        layer?.cornerRadius=12;layer?.borderWidth=1;focusRingType = .exterior
        picture.wantsLayer=true;picture.layer?.cornerRadius=8;picture.layer?.masksToBounds=true
        picture.layer?.backgroundColor=NSColor(white:0.045,alpha:1).cgColor
        picture.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.font = .systemFont(ofSize:11,weight:.semibold);nameLabel.textColor = .labelColor
        detailLabel.font = .systemFont(ofSize:9);detailLabel.textColor = BeatsAppPalette.system.muted
        [nameLabel,detailLabel].forEach{$0.lineBreakMode = .byTruncatingTail;$0.maximumNumberOfLines=1}
        check.image=NSImage(systemSymbolName:"checkmark.circle.fill",accessibilityDescription:nil)
        check.symbolConfiguration = .init(pointSize:16,weight:.semibold)
        check.wantsLayer=true;check.layer?.backgroundColor=NSColor.black.withAlphaComponent(0.6).cgColor
        check.layer?.cornerRadius=9
        [picture,nameLabel,detailLabel,check].forEach{addSubview($0);$0.setAccessibilityElement(false)}
        refreshSelection()
    }
    required init?(coder:NSCoder){nil}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();refreshSelection()}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();refreshSelection()}
    override var isFlipped:Bool {false}
    override func draw(_ dirtyRect:NSRect) {}
    override var acceptsFirstResponder:Bool {true}
    override var focusRingMaskBounds:NSRect {bounds.insetBy(dx:1,dy:1)}
    override func drawFocusRingMask(){NSColor.black.setFill();NSBezierPath(roundedRect:focusRingMaskBounds,xRadius:12,yRadius:12).fill()}
    override func resetCursorRects(){if isEnabled {addCursorRect(bounds,cursor:.pointingHand)}}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {bounds.contains(convert(point,from:superview)) ? self : nil}
    override func mouseDown(with event:NSEvent){guard isEnabled else{return};window?.makeFirstResponder(self);performClick(nil)}
    override func accessibilityPerformPress()->Bool {guard isEnabled else{return false};performClick(nil);return true}
    override func keyDown(with event:NSEvent) {
        if [123,124,125,126].contains(event.keyCode),let collection=enclosingCollection {collection.keyDown(with:event)}
        else {super.keyDown(with:event)}
    }
    private var enclosingCollection:GalleryCollectionView? {var parent=superview;while let view=parent {if let value=view as? GalleryCollectionView{return value};parent=view.superview};return nil}
    override func layout(){
        super.layout();let inset=GalleryLayout.tileInset,bottom:CGFloat=40
        picture.frame=NSRect(x:inset,y:bottom,width:max(1,bounds.width-2*inset),height:max(1,bounds.height-bottom-inset))
        nameLabel.frame=NSRect(x:inset,y:22,width:max(1,bounds.width-2*inset),height:14)
        detailLabel.frame=NSRect(x:inset,y:7,width:max(1,bounds.width-2*inset),height:12)
        check.frame=NSRect(x:bounds.width-inset-18,y:bounds.height-inset-18,width:18,height:18)
    }
    private func refreshSelection(){
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor=(selected ? accent.withAlphaComponent(0.12):NSColor.labelColor.withAlphaComponent(0.025)).cgColor
            layer?.borderColor=(selected ? accent:NSColor.separatorColor).cgColor
        }
        layer?.borderWidth=selected ? 2:0.7;check.isHidden = !selected;check.contentTintColor=accent
        setAccessibilityValue(selected ? "Selected":"Not selected")
    }
    @objc private func pressed(){onPress?()}
}

private final class GalleryItem:NSCollectionViewItem {
    override func loadView(){view=GalleryTileButton(frame:.zero)}
    var tile:GalleryTileButton {view as! GalleryTileButton}
}

private final class GalleryCollectionView:NSCollectionView {
    var choose:((Int)->Void)?
    var columns=3
    override var acceptsFirstResponder:Bool {true}
    override func setFrameSize(_ newSize:NSSize) {
        // A hosting resize reaches the document before its parent's layout.
        // Keep the retiring item width valid until the new column count lands.
        if newSize.width>1,let layout=collectionViewLayout as? NSCollectionViewFlowLayout {
            let available=max(1,newSize.width-layout.sectionInset.left-layout.sectionInset.right)
            if layout.itemSize.width>available {layout.itemSize=NSSize(width:available,height:layout.itemSize.height)}
        }
        super.setFrameSize(newSize)
    }
    override func keyDown(with event:NSEvent){
        let count=dataSource?.collectionView(self,numberOfItemsInSection:0) ?? 0
        guard count>0 else{return}
        let current=selectionIndexPaths.first?.item ?? 0
        let offset:Int
        switch event.keyCode {case 123:offset = -1;case 124:offset=1;case 125:offset=columns;case 126:offset = -columns
        case 36,49:choose?(current);return
        default:super.keyDown(with:event);return}
        let next=min(count-1,max(0,current+offset))
        selectItems(at:[IndexPath(item:next,section:0)],scrollPosition:.nearestVerticalEdge)
        choose?(next);window?.makeFirstResponder(self)
    }
}

@MainActor class MacBeatsNativeGalleryView:NSView,NSCollectionViewDataSource,NSCollectionViewDelegate {
    fileprivate let collection=GalleryCollectionView(),scroll=NSScrollView(),toolbar=NSStackView()
    fileprivate let note=NSTextField(labelWithString:"")
    fileprivate var toolbarHeight:NSLayoutConstraint!
    fileprivate var records:[GalleryRecord]=[]
    fileprivate var selectedID="",accent=NSColor.controlAccentColor
    fileprivate let images=NSCache<NSString,NSImage>()
    private weak var outerClip:NSClipView?
    private var reloadPending=false
    fileprivate var activity=false
    var galleryItemCount:Int {records.count}
    var selectedAccessibilityLabel:String? {records.first{$0.id==selectedID}.map{$0.title}}
    override init(frame:NSRect){
        super.init(frame:frame);wantsLayer=true
        images.countLimit=64;images.totalCostLimit=32*1024*1024
        toolbar.orientation = .horizontal;toolbar.alignment = .centerY;toolbar.spacing=GalleryLayout.gap
        note.font = .systemFont(ofSize:10);note.textColor = .secondaryLabelColor
        note.lineBreakMode = .byTruncatingTail
        let layout=NSCollectionViewFlowLayout();layout.minimumInteritemSpacing=GalleryLayout.gap;layout.minimumLineSpacing=GalleryLayout.gap
        layout.sectionInset=NSEdgeInsets(top:8,left:0,bottom:8,right:0)
        collection.collectionViewLayout=layout;collection.dataSource=self;collection.delegate=self
        collection.isSelectable=true;collection.allowsMultipleSelection=false;collection.backgroundColors=[.clear]
        collection.autoresizingMask=[.width]
        collection.register(GalleryItem.self,forItemWithIdentifier:.init("appearance-tile"))
        collection.choose={[weak self]in self?.select(index:$0)}
        scroll.documentView=collection;scroll.hasVerticalScroller=true;scroll.drawsBackground=false
        [toolbar,note,scroll].forEach{$0.translatesAutoresizingMaskIntoConstraints=false;addSubview($0)}
        toolbarHeight=toolbar.heightAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight)
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo:topAnchor),toolbar.leadingAnchor.constraint(equalTo:leadingAnchor),toolbar.trailingAnchor.constraint(equalTo:trailingAnchor),toolbarHeight,
            note.topAnchor.constraint(equalTo:toolbar.bottomAnchor,constant:8),note.leadingAnchor.constraint(equalTo:leadingAnchor),note.trailingAnchor.constraint(equalTo:trailingAnchor),note.heightAnchor.constraint(equalToConstant:16),
            scroll.topAnchor.constraint(equalTo:note.bottomAnchor,constant:8),scroll.leadingAnchor.constraint(equalTo:leadingAnchor),scroll.trailingAnchor.constraint(equalTo:trailingAnchor),scroll.bottomAnchor.constraint(equalTo:bottomAnchor)])
        NotificationCenter.default.addObserver(self,selector:#selector(visibilityChanged),name:NSWindow.didChangeOcclusionStateNotification,object:nil)
    }
    required init?(coder:NSCoder){nil}
    deinit {NotificationCenter.default.removeObserver(self)}
    override var isFlipped:Bool {true}
    override func layout(){
        super.layout()
        let width=scroll.contentSize.width
        guard width>1 else {updateActivity();return}
        if abs(collection.frame.width-width)>0.5 {collection.setFrameSize(NSSize(width:width,height:collection.frame.height))}
        let columns=max(1,Int((width+GalleryLayout.gap)/(GalleryLayout.minimumTileWidth+GalleryLayout.gap)))
        collection.columns=columns
        (collection.collectionViewLayout as? NSCollectionViewFlowLayout)?.itemSize=NSSize(width:floor((width-CGFloat(columns-1)*GalleryLayout.gap)/CGFloat(columns)),height:tileHeight)
        if reloadPending {reloadPending=false;collection.reloadData();syncSelection()}
        updateActivity()
    }
    var tileHeight:CGFloat {152}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();bindClip();updateActivity()}
    override func viewDidMoveToSuperview(){super.viewDidMoveToSuperview();bindClip();updateActivity()}
    override func viewDidHide(){super.viewDidHide();updateActivity()}
    override func viewDidUnhide(){super.viewDidUnhide();updateActivity()}
    private func bindClip(){
        guard outerClip !== enclosingScrollView?.contentView else{return}
        if let outerClip {NotificationCenter.default.removeObserver(self,name:NSView.boundsDidChangeNotification,object:outerClip)}
        outerClip=enclosingScrollView?.contentView
        if let outerClip {outerClip.postsBoundsChangedNotifications=true;NotificationCenter.default.addObserver(self,selector:#selector(visibilityChanged),name:NSView.boundsDidChangeNotification,object:outerClip)}
    }
    @objc private func visibilityChanged(){updateActivity()}
    func updateActivity(){
        let next=window?.isVisible == true && !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
        guard next != activity else{return};activity=next
        if next {resume()} else {suspend()}
    }
    func resume(){}
    func suspend(){}
    fileprivate func reload(){reloadPending=true;needsLayout=true;layoutSubtreeIfNeeded();syncSelection()}
    fileprivate func syncSelection(){
        collection.selectionIndexPaths=Set(records.enumerated().filter{$0.element.id==selectedID}.map{IndexPath(item:$0.offset,section:0)})
        for item in collection.visibleItems() {if let item=item as? GalleryItem,let path=collection.indexPath(for:item),records.indices.contains(path.item){item.tile.selected=records[path.item].id==selectedID;item.tile.accent=accent}}
    }
    fileprivate func select(index:Int){}
    fileprivate func image(for record:GalleryRecord)->NSImage? {images.object(forKey:record.id as NSString)}
    fileprivate func requestImage(for record:GalleryRecord){}
    fileprivate func publish(_ image:NSImage,id:String,cost:Int){
        images.setObject(image,forKey:id as NSString,cost:cost)
        guard let index=records.firstIndex(where:{$0.id==id}),let item=collection.item(at:IndexPath(item:index,section:0)) as? GalleryItem else{return}
        item.tile.picture.image=image
    }
    func numberOfSections(in collectionView:NSCollectionView)->Int {1}
    func collectionView(_ collectionView:NSCollectionView,numberOfItemsInSection section:Int)->Int {records.count}
    func collectionView(_ collectionView:NSCollectionView,itemForRepresentedObjectAt indexPath:IndexPath)->NSCollectionViewItem {
        let item=collectionView.makeItem(withIdentifier:.init("appearance-tile"),for:indexPath) as! GalleryItem
        let record=records[indexPath.item],tile=item.tile
        tile.nameLabel.stringValue=record.title;tile.detailLabel.stringValue=record.detail;tile.accent=accent
        tile.picture.image=image(for:record) ?? NSImage(systemSymbolName:record.symbol,accessibilityDescription:nil)
        tile.identifier = .init("gallery-choice-\(record.id)");tile.setAccessibilityLabel(record.title+" · "+record.detail)
        tile.toolTip=record.title+"\n"+record.detail;tile.selected=record.id==selectedID
        tile.onPress={[weak self]in guard let self,let index=self.records.firstIndex(where:{$0.id==record.id})else{return};self.select(index:index)}
        requestImage(for:record)
        return item
    }
    func collectionView(_ collectionView:NSCollectionView,didSelectItemsAt indexPaths:Set<IndexPath>){if let index=indexPaths.first?.item {select(index:index)}}
    fileprivate func button(_ title:String,action:Selector)->NSButton {
        let button=NSButton(title:title,target:self,action:action);button.bezelStyle = .rounded;button.controlSize = .regular
        button.font = .systemFont(ofSize:12,weight:.medium)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant:GalleryLayout.toolbarHeight).isActive=true
        if title.isEmpty {button.widthAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight).isActive=true}
        return button
    }
}

@MainActor final class MacBeatsWallpaperGalleryView:MacBeatsNativeGalleryView {
    private let settings:AppSettings,worker:WallpaperLibraryWorker
    private let resources:URL?
    var onChange:()->Void
    private var artwork:NSImage?,folderSnapshot:[LyricWallpaperFolder]=[],scans:[WallpaperFolderScan]=[]
    private var scanTask:Task<Void,Never>?,thumbnailTasks:[String:Task<Void,Never>]=[:]
    private var generation=UUID(),hasScanned=false
    private var selectionGeneration=UUID()
    private var selectionAdapter: MacBeatsWallpaperSelectionAdapter?
    private var currentSelection: (wallpaper: LyricModeWallpaper, path: String, customURL: URL?) {
        selectionAdapter?.read() ?? (settings.lyricModeWallpaper, settings.lyricModeWallpaperPath, settings.lyricModeCustomImageURL)
    }
    private var adapterCategory: LyricVisualStyle? { selectionAdapter?.category?() }
    private var categoryStyle: LyricVisualStyle? {
        adapterCategory ?? (browsingStyleCollection ? selectedStyleCategory.style : nil)
    }
    private var hasFixedCategory: Bool { adapterCategory != nil || selectionAdapter?.originalCategory == true }
    private var selectedDesign:Int {currentSelection.wallpaper.sceneStyle == nil ? 0:min(2,max(0,selectionAdapter?.designVariant?() ?? settings.lyricModeWallpaperDesignVariant))}
    private func builtinID(_ wallpaper:LyricModeWallpaper,_ variant:Int)->String {"builtin:"+wallpaper.rawValue+(variant==0 ? "":"|design:\(variant)")}
    private var categoryImagesSnapshot:[CategorizedWallpaperImage]=[]
    private var failedThumbnails=Set<String>()
    private let sources=MacBeatsNativeChoiceGroup(layout:.row),styleSources=MacBeatsNativeChoiceGroup(layout:.row),folderSources=MacBeatsNativeChoiceGroup(layout:.row),remove=NSButton()
    private let actions=NSStackView(),imports=NSStackView(),tools=NSStackView()
    private var selectedSource="all"
    private var browsingStyleCollection = false
    private var selectedStyleCategory = MacBeatsWallpaperCategory.original
    private var browsingOriginal: Bool {
        selectionAdapter?.originalCategory == true ||
            (adapterCategory == nil && browsingStyleCollection && selectedStyleCategory == .original)
    }
    private var lastSceneLyricStyle: LyricVisualStyle?
    var pendingThumbnailCount:Int {thumbnailTasks.count}
    var wallpaperChoiceIDs:[String] {records.map(\.id)}
    var wallpaperCollectionID:String {selectedSource}
    var hasCompletedLibraryScan:Bool {hasScanned}
    init(settings:AppSettings,onChange:@escaping()->Void,worker:WallpaperLibraryWorker = .shared,resourceDirectory:URL?=Bundle.main.resourceURL,selectionAdapter:MacBeatsWallpaperSelectionAdapter?=nil){
        self.settings=settings;self.onChange=onChange;self.worker=worker;resources=resourceDirectory;self.selectionAdapter=selectionAdapter
        super.init(frame:.zero)
        sources.setAccessibilityLabel("Wallpaper collection")
        sources.identifier = .init("wallpaper-collection-choices")
        sources.onSelect={[weak self]in self?.sourceChanged($0)}
        sources.heightAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight).isActive=true
        toolbar.orientation = .vertical;toolbar.alignment = .leading
        toolbar.addArrangedSubview(sources)
        sources.widthAnchor.constraint(equalTo:toolbar.widthAnchor).isActive=true
        styleSources.setAccessibilityLabel("Style wallpaper categories")
        styleSources.identifier = .init("wallpaper-style-category-choices")
        styleSources.onSelect = { [weak self] id in
            guard let self, let category = MacBeatsWallpaperCategory(id: id), category != self.selectedStyleCategory else { return }
            self.selectionGeneration = UUID()
            self.selectedStyleCategory = category
            self.selectedSource = "scenes"
            self.hasScanned = false
            self.rebuildSources()
            if self.activity { self.startScan() }
            self.rebuildRecords()
        }
        styleSources.heightAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight).isActive=true
        toolbar.addArrangedSubview(styleSources)
        styleSources.widthAnchor.constraint(equalTo:toolbar.widthAnchor).isActive=true
        folderSources.setAccessibilityLabel("Wallpaper folders");folderSources.identifier = .init("wallpaper-folder-choices")
        folderSources.onSelect={[weak self] in self?.sourceChanged($0 == "all-folders" ? "imports":$0, fromFolderRow: true)}
        folderSources.heightAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight).isActive=true
        toolbar.addArrangedSubview(folderSources);folderSources.widthAnchor.constraint(equalTo:toolbar.widthAnchor).isActive=true
        actions.orientation = .horizontal;actions.alignment = .centerY;actions.spacing=8
        toolbar.addArrangedSubview(actions)
        for group in [imports,tools] {group.orientation = .horizontal;group.alignment = .centerY;group.spacing=8;actions.addArrangedSubview(group)}
        imports.addArrangedSubview(button("Choose image…",action:#selector(chooseImage)))
        imports.addArrangedSubview(button("Add folder…",action:#selector(addFolder)))
        let refreshButton=button("",action:#selector(refresh));refreshButton.image=NSImage(systemSymbolName:"arrow.clockwise",accessibilityDescription:nil)
        refreshButton.toolTip="Refresh wallpaper folders";refreshButton.setAccessibilityLabel("Refresh wallpaper folders");tools.addArrangedSubview(refreshButton)
        remove.title="";remove.image=NSImage(systemSymbolName:"trash",accessibilityDescription:nil);remove.toolTip="Remove folder from the library";remove.setAccessibilityLabel("Remove folder from the library")
        remove.target=self;remove.action=#selector(removeFolder);remove.bezelStyle = .rounded;remove.controlSize = .regular
        remove.widthAnchor.constraint(equalToConstant:GalleryLayout.toolbarHeight).isActive=true
        remove.heightAnchor.constraint(greaterThanOrEqualToConstant:GalleryLayout.toolbarHeight).isActive=true
        tools.addArrangedSubview(remove)
        selectedSource = selectionAdapter?.initialCollection ?? "all"
        browsingStyleCollection = selectedSource == "scenes"
        if let style = currentSelection.wallpaper.sceneStyle { selectedStyleCategory = .style(style) }
        else if currentSelection.wallpaper.resourceName == nil { selectedStyleCategory = .style(selectionAdapter?.lyricStyle?() ?? settings.lockStyle) }
        rebuildSources();rebuildRecords()
    }
    required init?(coder:NSCoder){nil}
    func configureSelection(_ adapter: MacBeatsWallpaperSelectionAdapter?) {
        let changed = selectionAdapter?.scopeID != adapter?.scopeID
        selectionAdapter = adapter
        if changed {
            selectionGeneration = UUID(); selectedSource = adapter?.initialCollection ?? "all"
            browsingStyleCollection = selectedSource == "scenes"
            if adapter?.originalCategory == true || currentSelection.wallpaper.resourceName != nil { selectedStyleCategory = .original }
            else { selectedStyleCategory = .style(currentSelection.wallpaper.sceneStyle ?? adapter?.lyricStyle?() ?? settings.lockStyle) }
            hasScanned=false;rebuildSources();rebuildRecords();if activity{startScan()}
        }
    }
    override func layout(){
        let requiredWidth=imports.fittingSize.width+actions.spacing+tools.fittingSize.width
        let narrow=bounds.width<requiredWidth
        if actions.orientation != (narrow ? .vertical:.horizontal) {
            actions.orientation=narrow ? .vertical:.horizontal;actions.alignment=narrow ? .leading:.centerY
        }
        var rowHeights: [CGFloat] = []
        for row in [sources, styleSources, folderSources] where !row.isHidden { rowHeights.append(GalleryLayout.toolbarHeight) }
        if !actions.isHidden { rowHeights.append(narrow ? GalleryLayout.toolbarHeight*2+8 : GalleryLayout.toolbarHeight) }
        toolbarHeight.constant = rowHeights.reduce(0, +) + CGFloat(max(0, rowHeights.count - 1)) * GalleryLayout.gap
        super.layout()
    }
    func configure(artwork:NSImage?,accent:NSColor){
        let sceneStyle = selectionAdapter?.lyricStyle?() ?? settings.lockStyle
        if lastSceneLyricStyle != sceneStyle {
            lastSceneLyricStyle = sceneStyle
            images.removeObject(forKey:"builtin:Match lyric style")
            reload()
        }
        if self.artwork !== artwork {self.artwork=artwork;images.removeObject(forKey:"builtin:Album artwork");reload()}
        let colorChanged = !self.accent.isEqual(accent);self.accent=accent
        let folders=settings.lyricModeImageFolders
        let categorized=settings.categorizedWallpaperImages
        if categoryImagesSnapshot != categorized {categoryImagesSnapshot=categorized;rebuildRecords()}
        if folderSnapshot != folders {folderSnapshot=folders;rebuildSources();hasScanned=false;if activity{startScan()}}
        else if colorChanged {rebuildSources()}
        let selection = currentSelection
        selectedID=selection.wallpaper == .custom ? "file:\(selection.customURL?.standardizedFileURL.path ?? selection.path)":builtinID(selection.wallpaper,selectedDesign)
        // A newly imported standalone image must appear without rebuilding on
        // every ordinary playback sample or selected-state update.
        if (categoryStyle != nil || selectedSource=="all" || selectedSource=="imports"), !records.contains(where:{$0.id==selectedID}), selection.wallpaper == .custom,(!selection.path.isEmpty || selection.customURL != nil) {rebuildRecords()}
        syncSelection()
    }
    override func resume(){if !hasScanned {startScan()};reload()}
    override func suspend(){selectionGeneration=UUID();scanTask?.cancel();scanTask=nil;thumbnailTasks.values.forEach{$0.cancel()};thumbnailTasks.removeAll();hasScanned=false}
    private func rebuildSources(){
        let choices:[MacBeatsNativeChoice]=[
            .init(id:"all",title:"Recommended",symbol:"sparkles"),
            .init(id:"scenes",title:"Style wallpapers",symbol:"paintbrush.pointed"),
            .init(id:"media",title:"Album & solid",symbol:"opticaldisc"),
            .init(id:"imports",title:"Imported folders",symbol:"folder")]
        let matchingFolders=settings.lyricModeImageFolders.filter { folder in categoryStyle.map { folder.styleCategories?.contains($0.rawValue) == true } ?? true }
        let folderIDs=Set(matchingFolders.map(\.id))
        if !choices.contains(where:{$0.id==selectedSource}) && !folderIDs.contains(selectedSource) {selectedSource="all"}
        let browsingFolders=categoryStyle != nil || selectedSource=="imports" || folderIDs.contains(selectedSource)
        sources.isHidden = hasFixedCategory
        sources.configure(options:choices,selected:browsingStyleCollection ? "scenes" : browsingFolders ? "imports":selectedSource,accent:accent)
        styleSources.configure(options:MacBeatsWallpaperCategory.choices,selected:selectedStyleCategory.id,accent:accent)
        styleSources.isHidden = hasFixedCategory || !browsingStyleCollection
        let folders=[MacBeatsNativeChoice(id:"all-folders",title:"All folders",symbol:"rectangle.stack")]+matchingFolders.map{.init(id:$0.id,title:$0.name,symbol:"folder")}
        folderSources.configure(options:folders,selected:selectedSource=="imports" || selectedSource=="all" ? "all-folders":selectedSource,accent:accent)
        folderSources.isHidden = browsingOriginal || !browsingFolders || (categoryStyle != nil && matchingFolders.isEmpty)
        actions.isHidden = browsingOriginal
        remove.isHidden = !folderIDs.contains(selectedSource)
        let removeLabel = categoryStyle.map { "Remove folder from " + $0.rawValue + " wallpapers" } ?? "Remove folder from the library"
        remove.toolTip = removeLabel
        remove.setAccessibilityLabel(removeLabel)
        needsLayout=true
    }
    private func startScan(){
        scanTask?.cancel();thumbnailTasks.values.forEach{$0.cancel()};thumbnailTasks.removeAll();failedThumbnails.removeAll()
        images.removeAllObjects();hasScanned=false
        generation=UUID();let expected=generation,folders=settings.lyricModeImageFolders.filter {folder in categoryStyle.map{folder.styleCategories?.contains($0.rawValue)==true} ?? true}
        note.stringValue="Loading your wallpaper library…"
        scanTask=Task{[weak self]in
            guard let self else{return};var loaded:[WallpaperFolderScan]=[]
            for folder in folders {guard !Task.isCancelled else{return};loaded.append(await worker.scan(folder))}
            guard !Task.isCancelled,generation==expected else{return}
            scans=loaded;hasScanned=true;rebuildRecords();scanTask=nil
        }
    }
    private func rebuildRecords(){
        let source=selectedSource
        if let style=categoryStyle { rebuildCategoryRecords(style);return }
        let selection=currentSelection
        var wallpapers:[LyricModeWallpaper]
        switch source {
        case _ where browsingOriginal:
            wallpapers = MacBeatsWallpaperCategory.originalWallpapers
        case "all":
            wallpapers=[.matchLyrics,.blackPaint,.chocolate,.charcoalPaint,.albumArt,.charcoal]
            if selection.wallpaper != .custom && !wallpapers.contains(selection.wallpaper) {wallpapers.append(selection.wallpaper)}
        case "scenes":wallpapers=selectedStyleCategory.style.map { [.scene(for: $0)] } ?? []
        case "media":wallpapers=[.albumArt,.charcoal]
        default:wallpapers=[]
        }
        var entries:[GalleryRecord]=wallpapers.flatMap {wallpaper -> [GalleryRecord] in
            if wallpaper.sceneStyle != nil {
                return (0..<3).map{sceneRecord(wallpaper,style:wallpaper.sceneStyle!,variant:$0)}
            }
            let url=wallpaper.resourceName.flatMap{resources?.appendingPathComponent($0+".png")}
            let title=wallpaper == .matchLyrics ? "Match lyrics":wallpaper.rawValue.components(separatedBy:" · ")[0]
            let detail=wallpaper == .matchLyrics ? "Follow the current lyric-style category":wallpaper == .albumArt ? "Follows the current song":wallpaper == .charcoal ? "Quiet, solid backdrop":"Painted canvas"
            return [.init(id:builtinID(wallpaper,0),title:title,detail:detail,symbol:wallpaper == .albumArt ? "opticaldisc":"photo",url:url,wallpaper:wallpaper)]
        }
        if (source=="all" || source=="imports"),!selection.path.isEmpty {
            let url=selection.customURL ?? URL(fileURLWithPath:selection.path)
            entries.append(.init(id:"file:\(url.standardizedFileURL.path)",title:url.deletingPathExtension().lastPathComponent,detail:"Your image",symbol:"photo",url:url,wallpaper:.custom))
        }
        for scan in scans where source=="imports" || source==scan.folder.id {
            for image in scan.images where !entries.contains(where:{$0.id=="file:\(image.id)"}) {
                entries.append(.init(id:"file:\(image.id)",title:image.name,detail:image.resolution,symbol:"photo",url:image.url,wallpaper:.custom))
            }
        }
        records=Array(entries.prefix(1000));reload()
        if let scan=scans.first(where:{$0.folder.id==source}) {note.stringValue=scan.message}
        else if browsingOriginal {note.stringValue="14 original paint wallpapers · choose a fixed canvas"}
        else if source=="scenes" {note.stringValue=selectedStyleCategory.title + " · 3 complementary wallpapers"}
        else if source=="imports" {note.stringValue=records.isEmpty ? "Add a folder or choose an image to begin":"\(records.count) images · originals stay in your folders"}
        else {note.stringValue=source=="all" ? "Matched style first · your selected wallpaper stays here":"\(records.count) wallpapers · choose a canvas"}
    }
    private func sceneRecord(_ wallpaper:LyricModeWallpaper,style:LyricVisualStyle,variant:Int)->GalleryRecord {
        .init(id:builtinID(wallpaper,variant),title:LyricSceneWallpaper.variantName(for:style,designVariant:variant),
            detail:style.rawValue+" · Built-in artwork",symbol:"paintbrush.pointed",wallpaper:wallpaper,designVariant:variant)
    }
    private func rebuildCategoryRecords(_ style:LyricVisualStyle) {
        var entries=(0..<3).map{sceneRecord(.scene(for:style),style:style,variant:$0)}
        for image in settings.categorizedWallpaperImages where image.category==style.rawValue {
            guard let url=image.url else{continue}
            entries.append(.init(id:"file:"+url.standardizedFileURL.path,title:url.deletingPathExtension().lastPathComponent,detail:"Your "+style.rawValue+" wallpaper",symbol:"photo",url:url,wallpaper:.custom))
        }
        let selection=currentSelection
        if adapterCategory != nil,selection.wallpaper == .custom,let url=selection.customURL ?? (selection.path.isEmpty ? nil:URL(fileURLWithPath:selection.path)),!entries.contains(where:{$0.id=="file:"+url.standardizedFileURL.path}) {
            entries.append(.init(id:"file:"+url.standardizedFileURL.path,title:url.deletingPathExtension().lastPathComponent,detail:"Selected image",symbol:"photo",url:url,wallpaper:.custom))
        }
        for scan in scans where scan.folder.styleCategories?.contains(style.rawValue)==true && (selectedSource=="all" || selectedSource=="scenes" || selectedSource=="imports" || selectedSource==scan.folder.id) {
            for image in scan.images where !entries.contains(where:{$0.id=="file:"+image.id}) {
                entries.append(.init(id:"file:"+image.id,title:image.name,detail:image.resolution,symbol:"photo",url:image.url,wallpaper:.custom))
            }
        }
        records=Array(entries.prefix(1000));reload()
        note.stringValue="\(style.rawValue) · 3 built-in scenes + your images. Choose one for automatic matching."
    }
    override fileprivate func image(for record:GalleryRecord)->NSImage? {
        if let wallpaper=record.wallpaper,wallpaper.isStyleScene {
            if let image=super.image(for:record){return image}
            let style=wallpaper.resolvedSceneStyle(lyrics:selectionAdapter?.lyricStyle?() ?? settings.lockStyle) ?? .simple
            if let native=LyricSceneWallpaper.thumbnail(style:style,designVariant:record.designVariant) {let image=NSImage(cgImage:native,size:NSSize(width:480,height:270));images.setObject(image,forKey:record.id as NSString,cost:native.bytesPerRow*native.height);return image}
        }
        if record.wallpaper == .albumArt {return artwork}
        if record.wallpaper == .charcoal {
            if let image=super.image(for:record){return image}
            let image=NSImage(size:NSSize(width:160,height:90));image.lockFocus();NSColor(white:0.025,alpha:1).setFill();NSRect(x:0,y:0,width:160,height:90).fill();image.unlockFocus()
            images.setObject(image,forKey:record.id as NSString,cost:160*90*4);return image
        }
        return super.image(for:record)
    }
    override fileprivate func requestImage(for record:GalleryRecord){
        guard activity,record.wallpaper != .albumArt,record.wallpaper != .charcoal,
              !failedThumbnails.contains(record.id),images.object(forKey:record.id as NSString)==nil,thumbnailTasks[record.id]==nil,let url=record.url else{return}
        let expected=generation
        thumbnailTasks[record.id]=Task{[weak self]in
            guard let self else{return}
            let result=await worker.thumbnailURL(url)
            guard !Task.isCancelled,generation==expected else{return}
            thumbnailTasks.removeValue(forKey:record.id)
            if let result {let image=NSImage(cgImage:result.image,size:.zero);publish(image,id:record.id,cost:result.image.bytesPerRow*result.image.height)}
            else {
                failedThumbnails.insert(record.id)
                if let index=records.firstIndex(where:{$0.id==record.id}) {
                    records[index].detail="Image unavailable"
                    if let item=collection.item(at:IndexPath(item:index,section:0)) as? GalleryItem {item.tile.detailLabel.stringValue="Image unavailable";item.tile.setAccessibilityLabel(record.title+" · Image unavailable")}
                }
            }
        }
    }
    override fileprivate func select(index:Int){
        guard records.indices.contains(index) else{return};let record=records[index]
        if record.wallpaper == .custom,let url=record.url {
            guard selectedID != record.id else{return}
            selectionGeneration=UUID();let expected=selectionGeneration
            Task{[weak self]in
                guard let self else{return}
                let valid=await worker.validImage(url)
                guard selectionGeneration==expected else{return}
                guard valid else {showError(WallpaperLibraryError.missing);return}
                chooseImageSelection(url);selectedID=record.id;syncSelection();onChange()
            }
        } else if let wallpaper=record.wallpaper {
            guard currentSelection.wallpaper != wallpaper || selectedDesign != record.designVariant else{return}
            selectionGeneration=UUID()
            if let select=selectionAdapter?.selectDesign {select(wallpaper,record.designVariant)} else {chooseWallpaperSelection(wallpaper);settings.lyricModeWallpaperDesignVariant=record.designVariant}
            selectedID=record.id;syncSelection();onChange()
        }
    }
    /// Explicit import entry points also support isolated native fixtures.
    func importFolder(_ url:URL) throws {
        guard url.isFileURL,(try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true else {throw WallpaperLibraryError.missing}
        var folders=settings.lyricModeImageFolders
        if let index=folders.firstIndex(where:{$0.resolvedURL?.standardizedFileURL.path == url.standardizedFileURL.path}) {
            if let style=categoryStyle {var categories=Set(folders[index].styleCategories ?? []);categories.insert(style.rawValue);folders[index].styleCategories=categories.sorted();settings.lyricModeImageFolders=folders;folderSnapshot=folders;hasScanned=false}
            selectedSource=folders[index].id;rebuildSources();startScan();onChange();return
        }
        guard folders.count<32 else{throw WallpaperLibraryError.folderLimit}
        let folder=LyricWallpaperFolder(id:UUID().uuidString,name:url.lastPathComponent,path:url.path,bookmark:WallpaperLibraryFiles.bookmark(url),styleCategories:categoryStyle.map{[$0.rawValue]})
        folders.append(folder);settings.lyricModeImageFolders=folders;folderSnapshot=folders;selectedSource=folder.id;rebuildSources()
        startScan();onChange()
    }
    func importImage(_ url:URL) async throws {
        let expected = selectionGeneration
        guard await worker.validImage(url) else {throw WallpaperLibraryError.unsupported}
        guard selectionGeneration == expected else { return }
        chooseImageSelection(url)
        selectedID="file:\(url.standardizedFileURL.path)";selectedSource="imports";rebuildSources();rebuildRecords();onChange()
    }
    private func chooseWallpaperSelection(_ wallpaper: LyricModeWallpaper) {
        if let selectionAdapter { selectionAdapter.selectWallpaper(wallpaper) }
        else { settings.lyricModeWallpaper = wallpaper }
    }
    private func chooseImageSelection(_ url: URL) {
        if adapterCategory == nil, let style = categoryStyle { settings.selectCategoryImage(url, for: style) }
        if let selectionAdapter { selectionAdapter.selectImage(url) }
        else { settings.selectLyricModeImage(url,bookmark:WallpaperLibraryFiles.bookmark(url)) }
    }
    @objc private func chooseImage(){
        let panel=NSOpenPanel();panel.title="Choose a Lyric Mode image";panel.prompt="Use image";panel.canChooseDirectories=false;panel.allowsMultipleSelection=false;panel.allowedContentTypes=[.image]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        Task{do {try await importImage(url)}catch{showError(error)}}
    }
    @objc private func addFolder(){
        let panel=NSOpenPanel();panel.title="Add a wallpaper folder";panel.prompt="Add folder";panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try importFolder(url)}catch{showError(error)}
    }
    private func sourceChanged(_ id:String, fromFolderRow: Bool = false) {
        let isCollection = ["all", "scenes", "media", "imports"].contains(id)
        let nextStyleCollection = !fromFolderRow && isCollection ? id == "scenes" : browsingStyleCollection
        guard selectedSource != id || nextStyleCollection != browsingStyleCollection else { return }
        let previousCategory = categoryStyle
        selectedSource = id
        browsingStyleCollection = nextStyleCollection
        rebuildSources(); rebuildRecords(); needsLayout = true
        if previousCategory != categoryStyle {
            selectionGeneration = UUID(); hasScanned = false
            if activity { startScan() }
        }
    }
    @objc private func refresh(){startScan()}
    @objc private func removeFolder(){
        let id=selectedSource
        var folders=settings.lyricModeImageFolders
        guard let index=folders.firstIndex(where:{$0.id==id}) else{return}
        if let category=categoryStyle {
            // A category is a tag on a shared folder. Removing that tag must
            // preserve its other categories and the global wallpaper library.
            guard folders[index].styleCategories?.contains(category.rawValue)==true else{return}
            folders[index].styleCategories=folders[index].styleCategories?.filter{$0 != category.rawValue}
        } else {folders.remove(at:index)}
        settings.lyricModeImageFolders=folders;folderSnapshot=folders
        // A scan started before this change cannot publish the old membership.
        generation=UUID();scanTask?.cancel();scanTask=nil;hasScanned=false
        scans.removeAll{$0.folder.id==id};rebuildSources();rebuildRecords()
        if activity {startScan()}
        onChange()
    }
    private func showError(_ error:Error){let alert=NSAlert();alert.messageText="Wallpaper unavailable";alert.informativeText=error.localizedDescription;alert.runModal()}
}

@MainActor final class MacBeatsClockGalleryView:MacBeatsNativeGalleryView {
    var onSelect:(LyricModeClockStyle)->Void={_ in}
    private let sampler=MacBeatsLyricModeView(frame:NSRect(x:0,y:0,width:1120,height:790))
    private var theme:LockControlsTheme?,lastMinute:Int = -1,renderTask:Task<Void,Never>?
    nonisolated(unsafe) private var minuteTimer:Timer?
    deinit {minuteTimer?.invalidate()}
    var previewImageCount:Int {rendered.count}
    var previewTimerRunning:Bool {minuteTimer?.isValid==true}
    var hiddenSamplerClockRunning:Bool {sampler.clockTickRunning || sampler.animationRunning}
    private var rendered=Set<String>()
    private var renderGeneration=UUID()
    override var tileHeight:CGFloat {120}
    override init(frame:NSRect){
        super.init(frame:frame)
        let label=NSTextField(labelWithString:"Clock faces");label.font = .systemFont(ofSize:12,weight:.semibold);toolbar.addArrangedSubview(label)
        note.stringValue="Live time · Match style follows the lyric style"
        records=LyricModeClockStyle.allCases.map{.init(id:"clock:\($0.rawValue)",title:$0.rawValue,detail:$0 == .automatic ? "Follows the lyric style":"Native clock face",symbol:"clock",clock:$0)}
        reload()
    }
    convenience init(){self.init(frame:.zero)}
    required init?(coder:NSCoder){nil}
    func configure(selection:LyricModeClockStyle,theme:LockControlsTheme,accent:NSColor){
        let changed=self.theme?.matches(theme) != true
        self.theme=theme;self.accent=accent;selectedID="clock:\(selection.rawValue)"
        if changed {invalidatePreviews()}
        syncSelection();if activity {schedulePreviews()}
    }
    override func resume(){schedulePreviews();minuteTimer?.invalidate()
        let next=Date(timeIntervalSince1970:(floor(Date().timeIntervalSince1970/60)+1)*60)
        let timer=Timer(fire:next,interval:60,repeats:true){[weak self]timer in
            guard let self else {timer.invalidate();return}
            MainActor.assumeIsolated {self.schedulePreviews()}
        }
        timer.tolerance=0.5;RunLoop.main.add(timer,forMode:.common);minuteTimer=timer
    }
    override func suspend(){minuteTimer?.invalidate();minuteTimer=nil;renderGeneration=UUID();renderTask?.cancel();renderTask=nil;sampler.suspendTransition()}
    private func invalidatePreviews(){renderGeneration=UUID();renderTask?.cancel();renderTask=nil;rendered.removeAll();images.removeAllObjects();reload()}
    private func schedulePreviews(){
        guard activity,let theme,renderTask==nil else{return}
        let minute=Int(Date().timeIntervalSince1970/60)
        if minute != lastMinute {lastMinute=minute;rendered.removeAll();images.removeAllObjects()}
        let now=Date(),expected=renderGeneration
        renderTask=Task{[weak self]in
            guard let self else{return}
            for record in records {
                guard !Task.isCancelled,activity,renderGeneration==expected else{break}
                if !rendered.contains(record.id),let style=record.clock,
                   let image=sampler.clockGalleryImage(style:style,theme:theme,date:now),
                   let context=CGContext(data:nil,width:512,height:194,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue){
                    context.interpolationQuality = .high;context.draw(image,in:CGRect(x:0,y:0,width:512,height:194))
                    if let thumbnail=context.makeImage(){publish(NSImage(cgImage:thumbnail,size:.zero),id:record.id,cost:512*194*4);rendered.insert(record.id)}
                }
                try? await Task.sleep(nanoseconds:8_000_000)
            }
            if renderGeneration==expected {renderTask=nil}
        }
    }
    override fileprivate func select(index:Int){guard records.indices.contains(index),let style=records[index].clock else{return};guard selectedID != records[index].id else{return};selectedID=records[index].id;syncSelection();onSelect(style)}
}

extension WallpaperLibraryWorker {
    func thumbnailURL(_ url:URL)->WallpaperThumbnail? {guard let image=try? WallpaperLibraryFiles.inspect(url)else{return nil};return thumbnail(image)}
    func validImage(_ url:URL)->Bool {WallpaperLibraryFiles.decode(url,maximumPixelSize:64) != nil}
}
