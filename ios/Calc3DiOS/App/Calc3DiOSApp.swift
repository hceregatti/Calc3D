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
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.sync.syncNow() } }
                }
        }
    }
}
