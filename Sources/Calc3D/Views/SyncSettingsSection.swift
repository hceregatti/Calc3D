import Calc3DShared
import SwiftUI

/// Seção "Sincronização" em Parâmetros fixos: liga, escolhe a pasta, mostra estado e avisos.
struct SyncSettingsSection: View {
    @Environment(MacSyncController.self) private var sync

    var body: some View {
        @Bindable var sync = sync
        Section {
            Toggle("Sincronizar com o iPhone", isOn: $sync.isEnabled)
            LabeledContent("Pasta") {
                HStack {
                    Text(sync.folderURL?.path ?? "Nenhuma pasta escolhida")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Escolher pasta…") { sync.chooseFolder() }
                        .pointerCursor()
                }
            }
            LabeledContent("Estado") {
                HStack {
                    statusLabel
                    Button("Sincronizar agora") { Task { await sync.syncNow() } }
                        .disabled(!sync.isEnabled || sync.folderURL == nil)
                        .pointerCursor()
                }
            }
            if let pending = sync.pendingMassDeletion {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(pending.count) registro(s) sumiram de uma vez (\(pending.kinds.joined(separator: ", "))). Excluir também nos outros aparelhos?",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warn)
                    HStack {
                        Button("Manter os registros") { sync.keepRecords() }
                        Button("Confirmar exclusão", role: .destructive) { Task { await sync.confirmMassDeletion() } }
                    }
                    .pointerCursor()
                }
            }
            ForEach(Array(sync.warnings.enumerated()), id: \.offset) { _, warning in
                if !isMassDeletion(warning) {
                    Label(warning.message, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            BadgeLabel("Sincronização", systemImage: "arrow.triangle.2.circlepath", color: .blue)
        } footer: {
            Text("Use a mesma pasta do iCloud Drive nos dois aparelhos. Antes da primeira sincronização o app grava um backup dos dados deste Mac.")
                .foregroundStyle(.secondary)
        }
    }

    private func isMassDeletion(_ w: SyncWarning) -> Bool {
        if case .massDeletionSuspected = w { return true }
        return false
    }

    @ViewBuilder private var statusLabel: some View {
        switch sync.status {
        case .off:
            Text(sync.isEnabled ? "Ainda não sincronizado" : "Desligada").foregroundStyle(.secondary)
        case .syncing:
            HStack { ProgressView().controlSize(.small); Text("Sincronizando…") }.foregroundStyle(.secondary)
        case .ok(let date):
            Label("Última: \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.success)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(Theme.danger)
        }
    }
}
