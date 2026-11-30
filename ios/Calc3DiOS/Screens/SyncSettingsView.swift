import Calc3DShared
import SwiftUI

/// Mais ▸ Sincronização: liga a sincronização com o Mac pela pasta do iCloud Drive.
struct SyncSettingsView: View {
    @Environment(AppModel.self) private var model

    private var sync: SyncController { model.sync }

    var body: some View {
        List {
            Section {
                Toggle("Sincronizar com o Mac", isOn: Binding(
                    get: { sync.isEnabled },
                    set: { on in
                        if on { Task { await sync.chooseFolderAndEnable() } } else { sync.disable() }
                    }))
                    .frame(minHeight: Theme.minTouch)
                if sync.isEnabled {
                    LabeledContent("Pasta", value: sync.folderName ?? "—")
                    LabeledContent("Estado") { statusLabel }
                    Button { Task { await sync.syncNow() } } label: {
                        Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath")
                            .frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    Button { Task { await sync.chooseFolderAndEnable() } } label: {
                        Label("Trocar pasta…", systemImage: "folder").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                }
            } footer: {
                Text("Escolha a MESMA pasta do iCloud Drive que o app do Mac usa. O app cria a pasta “\(SyncFolder.folderName)” dentro dela. Antes da primeira sincronização é gravado um backup dos dados deste aparelho.")
            }

            if let pending = sync.pendingMassDeletion {
                Section {
                    Label("\(pending.count) registro(s) sumiram de uma vez (\(pending.kinds.joined(separator: ", "))). Excluir também nos outros aparelhos?",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn)
                    Button("Manter os registros") { sync.keepRecords() }.frame(minHeight: Theme.minTouch)
                    Button("Confirmar exclusão", role: .destructive) { Task { await sync.confirmMassDeletion() } }
                        .frame(minHeight: Theme.minTouch)
                }
            }

            let visible = sync.warnings.filter { if case .massDeletionSuspected = $0 { return false } else { return true } }
            if !visible.isEmpty {
                Section("Avisos") {
                    ForEach(Array(visible.enumerated()), id: \.offset) { _, warning in
                        Label(warning.message, systemImage: "info.circle").font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .themedForm()
        .navigationTitle("Sincronização")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var statusLabel: some View {
        switch sync.status {
        case .off:
            Text("Ainda não sincronizado").foregroundStyle(Theme.muted)
        case .syncing:
            HStack { ProgressView(); Text("Sincronizando…") }.foregroundStyle(Theme.muted)
        case .ok(let date):
            Label("Última: \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.success)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(Theme.danger).multilineTextAlignment(.trailing)
        }
    }
}
