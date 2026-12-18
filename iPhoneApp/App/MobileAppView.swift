import SwiftUI

struct MobileAppView: View {
    @ObservedObject var model: MobileAppModel
    @Environment(\.scenePhase) private var phase

    var body: some View {
        MobileStudioView(state: model.state, actions: model.actions)
            .sheet(isPresented: $model.showConnections) { MobileConnectionsView(model: model) }
            .onAppear { model.setForeground(phase == .active) }
            .onDisappear { model.setForeground(false) }
            .onChange(of: phase) { _, value in model.setForeground(value == .active) }
            .onOpenURL { model.open(url: $0) }
    }
}
