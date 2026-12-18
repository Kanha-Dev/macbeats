import AppKit
import Darwin

@MainActor protocol LockScreenSpaceManaging: AnyObject {
    var available: Bool { get }
    func attach(_ panel: NSWindow) -> Bool
    func detach(_ panel: NSWindow)
    func reset()
}

/// Optional private WindowServer integration. Normal windows remain usable if unavailable.
@MainActor
final class LockScreenSpace: LockScreenSpaceManaging {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
    private typealias Show = @convention(c) (Int32, CFArray) -> Void
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    private let library: UnsafeMutableRawPointer?
    private var spaces: [ObjectIdentifier: (Int32, UInt64)] = [:]
    private(set) var available = false

    init() {
        library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_LAZY)
    }
    private func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let pointer = dlsym(library, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
    @discardableResult
    func attach(_ panel: NSWindow) -> Bool {
        if spaces[ObjectIdentifier(panel)] != nil { return true }
        guard let connection = symbol("SLSMainConnectionID", Connection.self),
              let create = symbol("SLSSpaceCreate", Create.self),
              let setLevel = symbol("SLSSpaceSetAbsoluteLevel", SetLevel.self),
              let add = symbol("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self),
              let show = symbol("SLSShowSpaces", Show.self) else { return false }
        let cid = connection()
        let sid = create(cid, 1, nil)
        guard sid != 0 else { return false }
        // Read the exported lock-screen level instead of relying on an OS-specific number.
        let level: Int32
        if let library, let value = dlsym(library, "kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock") {
            level = value.assumingMemoryBound(to: Int32.self).pointee
        } else {
            if let destroy = symbol("SLSSpaceDestroy", Destroy.self) { destroy(cid, sid) }
            return false
        }
        setLevel(cid, sid, level)
        add(cid, sid, [UInt64(panel.windowNumber)] as CFArray, 7)
        show(cid, [sid] as CFArray)
        spaces[ObjectIdentifier(panel)] = (cid,sid)
        available = true
        return true
    }
    func detach(_ panel: NSWindow) {
        guard let (cid,sid) = spaces.removeValue(forKey:ObjectIdentifier(panel)) else { return }
        if let destroy = symbol("SLSSpaceDestroy",Destroy.self) { destroy(cid,sid) }
        available = !spaces.isEmpty
    }
    func reset() {
        if let destroy = symbol("SLSSpaceDestroy", Destroy.self) {
            for (cid, sid) in spaces.values { destroy(cid, sid) }
        }
        spaces.removeAll()
        available = false
    }
}
