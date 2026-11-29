import Calc3DShared
import SwiftUI

/// Aba "Mais": configurações, aparência e diagnóstico.
struct MoreView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            Section("Em breve") {
                Label("Filamentos", systemImage: "circle.hexagongrid")
                Label("Catálogo", systemImage: "books.vertical")
                Label("Parâmetros fixos", systemImage: "slider.horizontal.3")
                Label("Personalizar orçamento", systemImage: "paintbrush")
                Label("Sincronização", systemImage: "arrow.triangle.2.circlepath")
            }
            .foregroundStyle(Theme.muted)

            Section("Aparência") {
                Picker("Tema", selection: $model.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Section("Diagnóstico") {
                NavigationLink("Teste do iCloud Drive") { SpikeView() }
            }
        }
        .themedForm()
        .navigationTitle("Mais")
    }
}
