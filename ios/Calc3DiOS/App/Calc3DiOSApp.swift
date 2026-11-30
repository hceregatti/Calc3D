import SwiftUI

@main
struct Calc3DiOSApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .tint(Theme.accent)
                .task { await model.sync.syncNow() }
                #if DEBUG
                .task {
                    // Só em desenvolvimento: `-calc3d.debugOpenProposal` abre o primeiro orçamento (para capturas do simulador).
                    if CommandLine.arguments.contains("-calc3d.debugOpenProposal"), let first = model.proposals.first {
                        model.selectedTab = AppTab.proposals.rawValue
                        model.pendingProposalAction = .open(first.id)
                    }
                }
                #endif
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.sync.syncNow() } }
                }
        }
    }
}
