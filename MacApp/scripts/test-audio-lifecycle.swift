import Foundation

private enum FakeError: LocalizedError {
    case failed
    var errorDescription: String? { "Fake audio setup failed" }
}

private final class BlockingHardware: ChromeAudioTapHardware {
    let entered = DispatchSemaphore(value: 0)
    let stopEntered = DispatchSemaphore(value: 0)
    let releaseStart = DispatchSemaphore(value: 0)
    let releaseStop = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var count = 0
    let blockStart: Bool, blockStop: Bool, fail: Bool
    init(blockStart: Bool = false, blockStop: Bool = false, fail: Bool = false) {
        self.blockStart = blockStart; self.blockStop = blockStop; self.fail = fail
    }
    var starts: Int { lock.lock(); defer { lock.unlock() }; return count }
    func start(shouldContinue: @escaping () -> Bool, publish: @escaping (AudioEnergy) -> Void,
               restart: @escaping () -> Void) throws {
        precondition(!Thread.isMainThread, "Hardware setup ran on main")
        lock.lock(); count += 1; lock.unlock()
        entered.signal()
        if blockStart { precondition(releaseStart.wait(timeout: .now() + 5) == .success) }
        if fail { throw FakeError.failed }
        if shouldContinue() { publish(AudioEnergy(level: 0.7, timestamp: ProcessInfo.processInfo.systemUptime)) }
    }
    func stop() {
        precondition(!Thread.isMainThread, "Hardware teardown ran on main")
        stopEntered.signal()
        if blockStop { precondition(releaseStop.wait(timeout: .now() + 5) == .success) }
    }
}

@main
enum AudioLifecycleTests {
    static func wait(_ predicate: () -> Bool) {
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        while !predicate() && ProcessInfo.processInfo.systemUptime < deadline { Thread.sleep(forTimeInterval: 0.002) }
        precondition(predicate(), "Lifecycle state did not settle")
    }
    static func fast(_ work: () -> Void) {
        let start = ProcessInfo.processInfo.systemUptime
        work()
        precondition(ProcessInfo.processInfo.systemUptime - start < 0.25, "Public lifecycle method blocked")
    }
    static func main() {
        let blocked = BlockingHardware(blockStart: true)
        let pending = ChromeAudioTap(hardware: blocked)
        fast { pending.requestRunning(true) }
        precondition(blocked.entered.wait(timeout: .now() + 2) == .success)
        fast {
            for _ in 0..<1000 {
                pending.requestRunning(true)
                precondition(!pending.running)
                precondition(pending.status == "Audio setup pending")
                _ = pending.latest
            }
        }
        fast { for index in 0..<1000 { pending.requestRunning(index.isMultiple(of: 2)) }; pending.stop() }
        precondition(pending.status == "Audio stop pending")
        blocked.releaseStart.signal()
        precondition(blocked.stopEntered.wait(timeout: .now() + 2) == .success)
        wait { !pending.running && pending.status == "Music Sync is off" }
        precondition(blocked.starts == 1, "Desired-state changes queued repeated starts")

        let slowStop = BlockingHardware(blockStop: true)
        let active = ChromeAudioTap(hardware: slowStop)
        active.requestRunning(true)
        wait { active.running }
        precondition(active.latest.level == 0.7)
        fast { active.stop() }
        precondition(slowStop.stopEntered.wait(timeout: .now() + 2) == .success)
        fast {
            for _ in 0..<1000 { active.requestRunning(false); _ = active.status; _ = active.latest }
        }
        precondition(active.running && active.status == "Audio stop pending")
        precondition(active.latest.level == 0, "Disabled analysis still exposed energy")
        slowStop.releaseStop.signal()
        wait { !active.running }

        let failing = BlockingHardware(fail: true)
        let failed = ChromeAudioTap(hardware: failing)
        failed.requestRunning(true)
        wait { failed.status == "Fake audio setup failed" }
        for _ in 0..<1000 { failed.requestRunning(true) }
        precondition(failing.starts == 1, "Failed setup was retried every frame")
        fast { failed.retry() }
        wait { failing.starts == 2 && failed.status == "Fake audio setup failed" }
        failed.stop()
        wait { failed.status == "Music Sync is off" }
        print("Audio lifecycle assertions passed: blocked setup/teardown never block callers, state changes coalesce, setup failures require an explicit retry. Fake backend only; no audio devices opened.")
    }
}
