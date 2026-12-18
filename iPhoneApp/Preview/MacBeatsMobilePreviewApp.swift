#if os(macOS)
import SwiftUI

@main
struct MacBeatsMobilePreviewApp: App {
    @StateObject private var model = MobileAppModel()
    var body: some Scene {
        WindowGroup("Mac Beats Mobile Preview") {
            MobileAppView(model: model)
                .frame(minWidth: 360, minHeight: 500)
        }
        .defaultSize(width: 1180, height: 860)
        .windowResizability(.contentMinSize)
    }
}
#endif
