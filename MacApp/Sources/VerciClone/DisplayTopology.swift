import AppKit
import CoreGraphics

struct DisplayDescriptor: Equatable, Sendable {
    let id: String
    let legacyID: String
    let name: String
    let frame: NSRect
    let scale: CGFloat
    var isPrimary = false
    var isBuiltIn = false
    var mirrorSourceID: String? = nil
    var safeAreaTop: CGFloat = 0
    var notchWidth: CGFloat = 0
    var identityIsPersistent = true
}

struct DisplayResolution: Equatable, Sendable {
    let ids: Set<String>
    let missingIDs: Set<String>
    let usedFallback: Bool
}

/// Geometry is in global AppKit points, including negative origins. Each
/// renderer receives its own descriptor scale rather than the main display's.
struct DisplayTopology: Equatable, Sendable {
    let displays: [DisplayDescriptor]

    init(displays: [DisplayDescriptor]) {
        var seen = Set<String>()
        self.displays = displays.filter {
            !$0.id.isEmpty && $0.scale.isFinite && $0.scale > 0 &&
            [$0.frame.minX,$0.frame.minY,$0.frame.width,$0.frame.height].allSatisfy(\.isFinite) && $0.frame.width > 0 && $0.frame.height > 0 && seen.insert($0.id).inserted
        }
    }
    var legacyToStableIDs: [String: String] {
        Dictionary(displays.map { ($0.legacyID,$0.id) }, uniquingKeysWith: { first,_ in first })
    }
    private func descriptor(_ id: String) -> DisplayDescriptor? {
        displays.first { $0.id == id || $0.legacyID == id }
    }
    func canonicalID(_ id: String) -> String? {
        guard var current = descriptor(id) else { return nil }
        var visited = Set<String>()
        while let next = current.mirrorSourceID, let source = descriptor(next) {
            guard visited.insert(current.id).inserted else { return visited.sorted().first }
            current = source
        }
        return current.id
    }
    var renderDisplays: [DisplayDescriptor] {
        var seen = Set<String>(), result: [DisplayDescriptor] = []
        for display in displays.sorted(by: { $0.isPrimary && !$1.isPrimary }) {
            guard let id = canonicalID(display.id), seen.insert(id).inserted else { continue }
            result.append(descriptor(id) ?? display)
        }
        return result
    }
    var primary: DisplayDescriptor? {
        displays.first(where: \.isPrimary).flatMap { canonicalID($0.id) }.flatMap(descriptor) ?? renderDisplays.first
    }
    func resolve(_ selection: DisplaySelection) -> DisplayResolution {
        let ids: Set<String>
        var missing = Set<String>(), fallback = false
        switch selection.mode {
        case .all:
            let excluded = Set(selection.excludedIDs.compactMap(canonicalID))
            ids = Set(renderDisplays.map(\.id)).subtracting(excluded)
        case .primary: ids = Set(primary.map { [$0.id] } ?? [])
        case .selected:
            missing = selection.selectedIDs.filter { descriptor($0) == nil }
            let selected = Set(selection.selectedIDs.compactMap(canonicalID))
            if selected.isEmpty, selection.fallbackToPrimary, let primary {
                ids = [primary.id]; fallback = true
            } else { ids = selected }
        }
        return DisplayResolution(ids:ids,missingIDs:missing,usedFallback:fallback)
    }

    @MainActor static func current() -> DisplayTopology { DisplayTopologyCache.snapshot().topology }
    @MainActor static func invalidate() { DisplayTopologyCache.invalidate() }
    @MainActor static func screen(for id: String) -> NSScreen? { DisplayTopologyCache.snapshot().screens[id] }
    @MainActor static func stableID(for screen: NSScreen) -> String {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number.map { stableID(for: $0.uint32Value).id } ?? "screen:" + screen.localizedName
    }
    private static func stableID(for id: CGDirectDisplayID) -> (id: String, persistent: Bool) {
        if let value = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() {
            return ("uuid:" + (CFUUIDCreateString(nil,value) as String).lowercased(), true)
        }
        // This exceptional fallback is explicitly reported in diagnostics.
        return ("cg:\(id)", false)
    }

    @MainActor fileprivate static func capture() -> (topology: DisplayTopology, screens: [String:NSScreen]) {
        let screens = NSScreen.screens
        let primary = CGMainDisplayID()
        var descriptors: [DisplayDescriptor] = [], native: [String:NSScreen] = [:]
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let numberID = number.uint32Value, identity = stableID(for:numberID)
            let mirrored = CGDisplayMirrorsDisplay(numberID)
            let source = mirrored == kCGNullDirectDisplay ? nil : stableID(for:mirrored).id
            let left = screen.auxiliaryTopLeftArea?.width ?? screen.frame.width / 2
            let right = screen.auxiliaryTopRightArea?.width ?? screen.frame.width / 2
            descriptors.append(.init(id:identity.id,legacyID:number.stringValue,name:screen.localizedName,frame:screen.frame,
                scale:screen.backingScaleFactor,isPrimary:numberID == primary,isBuiltIn:CGDisplayIsBuiltin(numberID) != 0,
                mirrorSourceID:source,safeAreaTop:screen.safeAreaInsets.top,notchWidth:max(0,screen.frame.width-left-right),identityIsPersistent:identity.persistent))
            native[identity.id] = screen
        }
        // NSScreen can expose only the mirror master. Retain active aliases for
        // saved physical selections, but create one canvas per mirror group.
        var count: UInt32 = 0
        if CGGetActiveDisplayList(0,nil,&count) == .success, count > 0, count <= 256 {
            var active = [CGDirectDisplayID](repeating:0,count:Int(count))
            if CGGetActiveDisplayList(count,&active,&count) == .success {
                for id in active.prefix(Int(count)) {
                    let identity = stableID(for:id)
                    guard !descriptors.contains(where: { $0.id == identity.id }) else { continue }
                    let master = CGDisplayMirrorsDisplay(id)
                    guard master != kCGNullDirectDisplay, let source = descriptors.first(where: { $0.id == stableID(for:master).id }) else { continue }
                    descriptors.append(.init(id:identity.id,legacyID:String(id),name:"Mirrored display · \(CGDisplayPixelsWide(id)) × \(CGDisplayPixelsHigh(id))",
                        frame:source.frame,scale:source.scale,isPrimary:id == primary,isBuiltIn:CGDisplayIsBuiltin(id) != 0,
                        mirrorSourceID:source.id,identityIsPersistent:identity.persistent))
                }
            }
        }
        return (DisplayTopology(displays:descriptors),native)
    }
}

@MainActor private enum DisplayTopologyCache {
    private static var cached: (topology:DisplayTopology,screens:[String:NSScreen])?
    private static var observer: NSObjectProtocol?
    static func snapshot() -> (topology:DisplayTopology,screens:[String:NSScreen]) {
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main) { _ in
                MainActor.assumeIsolated { invalidate() }
            }
        }
        if let cached { return cached }
        let value = DisplayTopology.capture(); cached = value; return value
    }
    static func invalidate() { cached = nil }
}
