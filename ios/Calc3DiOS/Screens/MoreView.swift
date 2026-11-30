import Calc3DShared
import SwiftUI

/// Aba "Mais": configurações, aparência e diagnóstico.
struct MoreView: View {
    @Environment(AppModel.self) private var model

    private var syncSummary: String {
        guard model.sync.isEnabled else { return "Desligada" }
        switch model.sync.status {
        case .off: return "Ligada"
        case .syncing: return "Sincronizando…"
        case .ok(let date): return date.formatted(date: .omitted, time: .shortened)
        case .failed: return "Com problema"
        }
    }

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                NavigationLink { FilamentsView() } label: { Label("Filamentos", systemImage: "cylinder.split.1x2") }
                NavigationLink { CatalogView() } label: { Label("Catálogo", systemImage: "books.vertical") }
                NavigationLink { SettingsView() } label: { Label("Parâmetros fixos", systemImage: "slider.horizontal.3") }
                NavigationLink { CompanyView() } label: { Label("Personalizar orçamento", systemImage: "paintbrush") }
                NavigationLink { SyncSettingsView() } label: {
                    LabeledContent {
                        Text(syncSummary).font(.footnote).foregroundStyle(Theme.muted)
                    } label: { Label("Sincronização", systemImage: "arrow.triangle.2.circlepath") }
                }
            }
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
