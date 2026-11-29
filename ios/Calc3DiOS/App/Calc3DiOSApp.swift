import SwiftUI

@main
struct Calc3DiOSApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .tint(Theme.accent)
        }
    }
}
