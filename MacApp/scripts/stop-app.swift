import AppKit

MainActor.assumeIsolated {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "local.verciclone.app")
    for app in apps { app.terminate() }
    let deadline = Date().addingTimeInterval(3)
    while apps.contains(where: { !$0.isTerminated }) && Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    for app in apps where !app.isTerminated { app.forceTerminate() }
}
