#if os(iOS)
import SwiftUI

@main
struct MacBeatsMobileApp: App {
    @StateObject private var model = MobileAppModel()
    var body: some Scene {
        WindowGroup { MobileAppView(model: model) }
    }
}
#endif
