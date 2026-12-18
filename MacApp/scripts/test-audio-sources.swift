import Foundation

private final class FakeProcessAudioHardware: ChromeAudioTapHardware {
    private let lock = NSLock()
    private var target = "com.google.Chrome"
    private var targets: [String] = []
    private var outputs: [(AudioEnergy) -> Void] = []
    private var stopCount = 0
    let enteredStop = DispatchSemaphore(value: 0)
    let releaseStop = DispatchSemaphore(value: 0)
    var selected: [String] { lock.lock(); defer { lock.unlock() }; return targets }
    func selectProcess(bundleIdentifier: String) { precondition(!Thread.isMainThread); lock.lock(); target = bundleIdentifier; lock.unlock() }
    func start(shouldContinue: @escaping () -> Bool, publish: @escaping (AudioEnergy) -> Void, restart: @escaping () -> Void) throws {
        precondition(!Thread.isMainThread)
        guard shouldContinue() else { throw CocoaError(.userCancelled) }
        lock.lock(); let current = target; targets.append(current); outputs.append(publish); lock.unlock()
        publish(AudioEnergy(level: current == "com.google.Chrome" ? 0.2 : current == "com.spotify.client" ? 0.5 : current == "com.apple.Safari" ? 0.7 : 0.9, timestamp: ProcessInfo.processInfo.systemUptime))
    }
    func stop() {
        precondition(!Thread.isMainThread)
        lock.lock(); stopCount += 1; let number = stopCount; lock.unlock()
        if number == 1 { enteredStop.signal(); precondition(releaseStop.wait(timeout: .now() + 3) == .success) }
    }
    func emitOld() { lock.lock(); let output = outputs.first; lock.unlock(); output?(AudioEnergy(level: 1, timestamp: ProcessInfo.processInfo.systemUptime)) }
}

@main
enum AudioSourceTests {
    static func wait(_ condition: () -> Bool) {
        let limit = ProcessInfo.processInfo.systemUptime + 2
        while !condition() && ProcessInfo.processInfo.systemUptime < limit { Thread.sleep(forTimeInterval: 0.002) }
        precondition(condition())
    }
    static func main() {
        let hardware = FakeProcessAudioHardware(), tap = ChromeAudioTap(hardware: nil)
        // Merely choosing a source never opens hardware or starts playback.
        tap.selectProcess(bundleIdentifier: "com.spotify.client")
        precondition(!tap.running && tap.latest.level == 0)
        tap.stop()
        let active = ChromeAudioTap(hardware: hardware)
        active.requestRunning(true)
        wait { active.running && active.latest.level == 0.2 }
        let start = ProcessInfo.processInfo.systemUptime
        active.selectProcess(bundleIdentifier: "com.spotify.client")
        precondition(ProcessInfo.processInfo.systemUptime - start < 0.1)
        precondition(hardware.enteredStop.wait(timeout: .now() + 1) == .success)
        precondition(active.latest.level == 0, "Old app energy must clear before teardown completes")
        hardware.emitOld()
        precondition(active.latest.level == 0, "An old callback cannot restore retired energy")
        for _ in 0..<1_000 { active.selectProcess(bundleIdentifier: "com.apple.Music") }
        hardware.releaseStop.signal()
        wait { active.running && active.latest.level == 0.9 && active.status == "Apple Music audio · processed locally" }
        hardware.emitOld()
        precondition(active.latest.level == 0.9, "Old capture generation must not contaminate new app")
        precondition(hardware.selected.first == "com.google.Chrome" && hardware.selected.last == "com.apple.Music")
        let starts = hardware.selected.count
        for _ in 0..<1_000 { active.selectProcess(bundleIdentifier: "com.apple.Music"); active.selectProcess(bundleIdentifier: "com.untrusted.random") }
        Thread.sleep(forTimeInterval: 0.05)
        precondition(hardware.selected.count == starts, "Repeated/unsupported selections must not restart capture")
        active.selectProcess(bundleIdentifier: "com.apple.Safari")
        wait { active.running && active.latest.level == 0.7 && active.status == "Safari audio · processed locally" }
        precondition(hardware.selected.last == "com.apple.Safari", "Safari routes only to its own process selection")
        active.stop()
        wait { !active.running && active.latest.level == 0 }
        print("Selected-process audio checks passed: default Chrome, source switch/rapid coalescing, immediate energy clearing, retired callbacks, no startup on selection, no-op/invalid target retirement. Injected hardware only; no live audio capture or permissions.")
    }
}
