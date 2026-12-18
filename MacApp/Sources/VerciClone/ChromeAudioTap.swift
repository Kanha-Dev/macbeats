import Foundation
import CoreAudio

/// Injectable so a stuck hardware call can be tested without starting capture.
protocol ChromeAudioTapHardware: AnyObject {
    func selectProcess(bundleIdentifier: String)
    func start(shouldContinue: @escaping () -> Bool, publish: @escaping (AudioEnergy) -> Void,
               restart: @escaping () -> Void) throws
    func stop()
}
extension ChromeAudioTapHardware {
    func selectProcess(bundleIdentifier: String) {}
}

private enum AudioTapLifecycleError: LocalizedError {
    case cancelled
    var errorDescription: String? { "Audio setup cancelled" }
}

/// Every hardware operation, including cleanup, stays off the caller's thread.
/// CoreAudio IPC has no public cancellation API: a stuck driver leaves setup
/// pending while UI, lyrics and shutdown requests remain responsive.
final class ChromeAudioTap {
    private struct State {
        var desired = false, scheduled = false, running = false
        var generation = 0
        var retryable = false
        var status = "Music Sync needs audio access"
        var bundleIdentifier = "com.google.Chrome"
    }
    private let control = DispatchQueue(label: "local.verci.audio-control", qos: .userInitiated)
    private let stateLock = NSLock(), energyLock = NSLock()
    private var state = State()
    private var energy = AudioEnergy()
    private let hardware: ChromeAudioTapHardware
    private var hardwareRunning = false // control queue only
    private var hardwareBundleIdentifier = "com.google.Chrome" // control queue only
    private var hardwareGeneration = -1 // control queue only
    private var restartNeeded = false // control queue only

    init(hardware: ChromeAudioTapHardware? = nil) {
        self.hardware = hardware ?? CoreAudioChromeTap(control: control)
    }
    var running: Bool { stateLock.lock(); defer { stateLock.unlock() }; return state.running }
    var status: String { stateLock.lock(); defer { stateLock.unlock() }; return state.status }
    var latest: AudioEnergy {
        guard desiredRunning else { return AudioEnergy() }
        energyLock.lock(); defer { energyLock.unlock() }; return energy
    }
    /// Playback arbitration chooses the owning process. Switching clears the
    /// previous app's beat immediately; teardown/setup remain asynchronous.
    func selectProcess(bundleIdentifier: String) {
        guard ["com.google.Chrome", "com.apple.Safari", "com.spotify.client", "com.apple.Music"].contains(bundleIdentifier) else { return }
        stateLock.lock()
        guard state.bundleIdentifier != bundleIdentifier else { stateLock.unlock(); return }
        state.bundleIdentifier = bundleIdentifier
        state.generation &+= 1; state.retryable = false
        state.status = state.desired ? "Audio source changing" : "Music Sync is off"
        let enqueue = !state.scheduled
        if enqueue { state.scheduled = true }
        stateLock.unlock()
        clearEnergy()
        if enqueue { control.async { [self] in reconcile() } }
    }
    func requestRunning(_ enabled: Bool) {
        stateLock.lock()
        guard state.desired != enabled else { stateLock.unlock(); return }
        state.desired = enabled
        state.retryable = false
        state.generation &+= 1
        state.status = enabled ? "Audio setup pending" : (state.running || state.scheduled ? "Audio stop pending" : "Music Sync is off")
        let enqueue = !state.scheduled
        if enqueue { state.scheduled = true }
        stateLock.unlock()
        if enqueue { control.async { [self] in reconcile() } }
    }
    // Compatibility: these entry points are now asynchronous too.
    func start() throws { requestRunning(true) }
    func stop() { requestRunning(false) }
    /// Only an explicit setup action retries a completed failure; frame ticks do not.
    func retry() {
        stateLock.lock()
        guard state.desired && !state.running && state.retryable else { stateLock.unlock(); return }
        let enqueue = !state.scheduled
        state.generation &+= 1; state.scheduled = true; state.retryable = false; state.status = "Audio setup pending"
        stateLock.unlock()
        if enqueue { control.async { [self] in reconcile() } }
    }

    private var desiredRunning: Bool { stateLock.lock(); defer { stateLock.unlock() }; return state.desired }
    private func publishState(_ running: Bool, _ status: String, retryable: Bool = false) {
        stateLock.lock(); state.running = running; state.status = status; state.retryable = retryable; stateLock.unlock()
    }
    private func clearEnergy() { energyLock.lock(); energy = AudioEnergy(); energyLock.unlock() }
    private func publishEnergy(_ value: AudioEnergy, generation: Int) {
        stateLock.lock()
        defer { stateLock.unlock() }
        let accepts = state.desired && state.generation == generation
        guard accepts else { return }
        if energyLock.try() { energy = value; energyLock.unlock() }
    }
    private func reconcile() {
        dispatchPrecondition(condition: .onQueue(control))
        while true {
            stateLock.lock(); let wanted = state.desired; let generation = state.generation
            let bundleIdentifier = state.bundleIdentifier; stateLock.unlock()
            if wanted && (restartNeeded || hardwareBundleIdentifier != bundleIdentifier || hardwareGeneration != generation) && hardwareRunning {
                publishState(true, "Audio restart pending")
                hardware.stop(); hardwareRunning = false; clearEnergy()
            }
            restartNeeded = false
            if wanted && !hardwareRunning {
                publishState(false, "Audio setup pending")
                do {
                    hardware.selectProcess(bundleIdentifier: bundleIdentifier)
                    hardwareBundleIdentifier = bundleIdentifier
                    hardwareGeneration = generation
                    try hardware.start(shouldContinue: { [weak self] in
                        guard let self else { return false }
                        self.stateLock.lock(); defer { self.stateLock.unlock() }
                        return self.state.desired && self.state.generation == generation
                    },
                                       publish: { [weak self] in self?.publishEnergy($0, generation: generation) },
                                       restart: { [weak self] in self?.requestHardwareRestart() })
                    hardwareRunning = true
                    let name = bundleIdentifier == "com.spotify.client" ? "Spotify" : bundleIdentifier == "com.apple.Music" ? "Apple Music" : bundleIdentifier == "com.apple.Safari" ? "Safari" : "Chrome"
                    publishState(true, desiredRunning ? "\(name) audio · processed locally" : "Audio stop pending")
                } catch {
                    publishState(false, desiredRunning ? "Audio cleanup pending" : "Audio stop pending")
                    hardware.stop(); hardwareRunning = false; clearEnergy()
                    publishState(false, desiredRunning ? error.localizedDescription : "Music Sync is off", retryable: desiredRunning)
                }
            } else if !wanted {
                if hardwareRunning {
                    publishState(true, "Audio stop pending")
                    hardware.stop(); hardwareRunning = false
                }
                clearEnergy(); publishState(false, "Music Sync is off")
            }
            stateLock.lock()
            if state.generation != generation { stateLock.unlock(); continue }
            state.scheduled = false
            stateLock.unlock()
            return
        }
    }
    private func requestHardwareRestart() {
        control.async { [weak self] in
            guard let self, self.desiredRunning, self.hardwareRunning else { return }
            self.restartNeeded = true
            self.stateLock.lock()
            let enqueue = !self.state.scheduled
            if enqueue { self.state.scheduled = true }
            self.stateLock.unlock()
            if enqueue { self.reconcile() }
        }
    }
}

/// Private tap-only aggregate: no microphone or physical device is added.
/// It never changes the default output or mutes the Chrome process.
private final class CoreAudioChromeTap: ChromeAudioTapHardware {
    private var selectedBundleIdentifier = "com.google.Chrome"
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "local.verci.audio-analysis", qos: .userInteractive)
    private let control: DispatchQueue
    private let notifications = DispatchQueue(label: "local.verci.audio-notifications", qos: .utility)
    private var analyzer = StereoAudioEnergyAnalyzer()
    private let lock = NSLock()
    private var energy = AudioEnergy()
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var restartWork: DispatchWorkItem?
    private(set) var running = false
    private(set) var status = "Music Sync needs audio access"

    var latest: AudioEnergy {
        lock.lock(); defer { lock.unlock() }
        return energy
    }

    init(control: DispatchQueue) { self.control = control }

    func selectProcess(bundleIdentifier: String) {
        dispatchPrecondition(condition: .onQueue(control))
        selectedBundleIdentifier = bundleIdentifier
    }

    func start(shouldContinue: @escaping () -> Bool, publish: @escaping (AudioEnergy) -> Void,
               restart: @escaping () -> Void) throws {
        dispatchPrecondition(condition: .onQueue(control))
        guard !running else { return }
        try ensureWanted(shouldContinue)
        let processes = Self.musicProcesses(selectedBundleIdentifier)
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Mac Beats · selected music app analysis"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        if #available(macOS 26.0, *) {
            // Bundle targeting follows Chrome audio helpers as they are replaced.
            description.bundleIDs = Array(Set(processes.compactMap(Self.bundleID) + [selectedBundleIdentifier, selectedBundleIdentifier + ".helper"]))
            description.isProcessRestoreEnabled = true
        } else if processes.isEmpty {
            throw TapError.message("Play music in the selected app, then enable Music Sync again")
        }
        do {
            try check(AudioHardwareCreateProcessTap(description, &tapID), "Create music audio tap")
            try ensureWanted(shouldContinue)
            let tapUID = try Self.stringProperty(tapID, selector: kAudioTapPropertyUID)
            let deviceDescription: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Verci + Lumn private analysis",
                kAudioAggregateDeviceUIDKey: "local.verci.audio.\(UUID().uuidString)",
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true
                ]]
            ]
            try check(AudioHardwareCreateAggregateDevice(deviceDescription as CFDictionary, &deviceID), "Create private audio device")
            let format = try waitUntilReady(shouldContinue)
            try ensureWanted(shouldContinue)
            analyzer = StereoAudioEnergyAnalyzer()
            let sampleRate = format.mSampleRate
            let bitDepth = format.mBitsPerChannel
            try check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, deviceID, queue) { [weak self] _, input, _, _, _ in
                guard let self else { return }
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                guard let first = buffers.first, first.mNumberChannels > 0 else { return }
                let frames = Int(first.mDataByteSize) / Int(bitDepth / 8) / Int(first.mNumberChannels)
                let now = ProcessInfo.processInfo.systemUptime
                var newest: AudioEnergy?
                for frame in 0..<frames {
                    var left: Float?, right: Float?
                    for buffer in buffers {
                        guard let data = buffer.mData else { continue }
                        let count = Int(buffer.mNumberChannels)
                        let available = Int(buffer.mDataByteSize) / Int(bitDepth / 8)
                        for channel in 0..<count {
                            let offset = frame * count + channel
                            guard offset < available else { continue }
                            let sample = bitDepth == 32 ? data.assumingMemoryBound(to: Float.self)[offset] : Float(data.assumingMemoryBound(to: Double.self)[offset])
                            if left == nil { left = sample } else if right == nil { right = sample }
                        }
                    }
                    if let left, let value = self.analyzer.consume(left: left, right: right ?? left, sampleRate: sampleRate, time: now) { newest = value }
                }
                if let newest { publish(newest) }
            }, "Connect audio analysis")
            try ensureWanted(shouldContinue)
            try check(AudioDeviceStart(deviceID, ioProc), "Start music audio analysis")
            try ensureWanted(shouldContinue)
            running = true
            status = "Selected app audio · processed locally"
            watch(AudioObjectID(kAudioObjectSystemObject), selector: kAudioHardwarePropertyDefaultOutputDevice, restart: restart)
            watch(tapID, selector: kAudioTapPropertyFormat, restart: restart)
            watch(deviceID, selector: kAudioDevicePropertyDeviceIsAlive, restart: restart)
            if #unavailable(macOS 26.0) {
                watch(AudioObjectID(kAudioObjectSystemObject), selector: kAudioHardwarePropertyProcessObjectList, restart: restart)
            }
        } catch {
            stop()
            status = error.localizedDescription
            throw error
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(control))
        restartWork?.cancel(); restartWork = nil
        for (object, var address, block) in listeners {
            AudioObjectRemovePropertyListenerBlock(object, &address, notifications, block)
        }
        listeners.removeAll()
        if deviceID != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(deviceID, ioProc)
                AudioDeviceDestroyIOProcID(deviceID, ioProc)
            }
            // Drain analysis before releasing its buffers and tap.
            queue.sync {}
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        ioProc = nil; deviceID = kAudioObjectUnknown; tapID = kAudioObjectUnknown
        running = false
        lock.lock(); energy = AudioEnergy(); lock.unlock()
        status = "Music Sync is off"
    }

    private func watch(_ object: AudioObjectID, selector: AudioObjectPropertySelector, restart: @escaping () -> Void) {
        var address = Self.address(selector)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            // Never run lifecycle/removal on the notification delivery queue:
            // CoreAudio may wait for a listener callback during removal.
            self?.control.async { [weak self] in
                guard let self, self.running else { return }
                self.restartWork?.cancel()
                let work = DispatchWorkItem(block: restart)
                self.restartWork = work
                self.control.asyncAfter(deadline: .now() + 0.25, execute: work)
            }
        }
        if AudioObjectAddPropertyListenerBlock(object, &address, notifications, block) == noErr {
            listeners.append((object, address, block))
        }
    }

    private func ensureWanted(_ shouldContinue: () -> Bool) throws {
        if !shouldContinue() { throw AudioTapLifecycleError.cancelled }
    }
    private func waitUntilReady(_ shouldContinue: () -> Bool) throws -> AudioStreamBasicDescription {
        // Aggregate creation is asynchronous. Check public readiness/format
        // properties twice before registering IO. Only this background queue
        // waits; a single blocked CoreAudio IPC cannot itself be time-limited.
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        var stable = 0
        while ProcessInfo.processInfo.systemUptime < deadline {
            try ensureWanted(shouldContinue)
            var alive: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            var aliveAddress = Self.address(kAudioDevicePropertyDeviceIsAlive)
            let aliveStatus = AudioObjectGetPropertyData(deviceID, &aliveAddress, 0, nil, &size, &alive)
            var streams = Self.address(kAudioDevicePropertyStreams)
            streams.mScope = kAudioDevicePropertyScopeInput
            var streamBytes: UInt32 = 0
            let streamStatus = AudioObjectGetPropertyDataSize(deviceID, &streams, 0, nil, &streamBytes)
            var format = AudioStreamBasicDescription()
            var formatAddress = Self.address(kAudioTapPropertyFormat)
            size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            let formatStatus = AudioObjectGetPropertyData(tapID, &formatAddress, 0, nil, &size, &format)
            let valid = format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
                && [32, 64].contains(format.mBitsPerChannel) && format.mSampleRate > 0 && format.mChannelsPerFrame > 0
            if aliveStatus == noErr && alive != 0 && streamStatus == noErr && streamBytes >= MemoryLayout<AudioStreamID>.size
                && formatStatus == noErr && valid {
                stable += 1
                if stable >= 2 { return format }
            } else { stable = 0 }
            Thread.sleep(forTimeInterval: 0.05)
        }
        throw TapError.message("Music audio device did not become ready. Toggle Music Sync to retry.")
    }

    private func check(_ code: OSStatus, _ operation: String) throws {
        if code != noErr { throw TapError.message("\(operation) failed (\(code)). Check System Settings → Privacy & Security → Audio Recording.") }
    }
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private static func processObjects() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioObjectID>.size else { return [] }
        var values = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let result = values.withUnsafeMutableBytes { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!) }
        return result == noErr ? values : []
    }
    private static func bundleID(_ object: AudioObjectID) -> String? {
        try? stringProperty(object, selector: kAudioProcessPropertyBundleID)
    }
    private static func stringProperty(_ object: AudioObjectID, selector: AudioObjectPropertySelector) throws -> String {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let result = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        guard result == noErr, let value else { throw TapError.message("Read music audio property failed (\(result))") }
        return value.takeRetainedValue() as String
    }
    private static func musicProcesses(_ selected: String) -> [AudioObjectID] {
        processObjects().filter { bundleID($0).map { $0 == selected || $0.hasPrefix(selected + ".") } ?? false }
    }
    enum TapError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
    }
}
