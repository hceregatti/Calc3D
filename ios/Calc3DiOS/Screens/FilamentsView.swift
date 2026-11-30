import Calc3DCore
import Calc3DShared
import SwiftUI

func filamentColor(hex: String) -> Color {
    let value = UInt32(hex.dropFirst(), radix: 16) ?? 0x9A9994
    return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                 blue: Double(value & 0xFF) / 255)
}

/// Biblioteca de filamentos (Mais ▸ Filamentos).
struct FilamentsView: View {
    @Environment(AppModel.self) private var model
    @State private var pendingDeletion: Filament?
    @State private var path: [UUID] = []

    var body: some View {
        List {
            ForEach(model.filaments) { filament in
                NavigationLink(value: filament.id) {
                    HStack(spacing: 12) {
                        Circle().fill(filamentColor(hex: filament.colorHex))
                            .overlay(Circle().strokeBorder(Theme.border)).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(filament.displayName.isEmpty ? "Novo filamento" : filament.displayName).lineLimit(1)
                                if model.settings.defaultFilamentID == filament.id {
                                    Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.accent)
                                        .accessibilityLabel("Padrão")
                                }
                            }
                            HStack(spacing: 6) {
                                Text("\(Weight.format(grams: filament.remainingWeight, unit: model.settings.weightUnit)) restantes · \(Weight.pricePerBulkUnit(perGram: filament.pricePerGram, unit: model.settings.weightUnit))")
                                    .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                                if filament.isRunningLow {
                                    Text("Acabando").font(.caption2.weight(.semibold)).foregroundStyle(Theme.warn)
                                }
                            }
                        }
                    }
                    .frame(minHeight: Theme.minTouch)
                }
                .swipeActions {
                    Button("Excluir", role: .destructive) { pendingDeletion = filament }
                }
                .contextMenu {
                    Button { model.duplicateFilament(filament) } label: { Label("Duplicar", systemImage: "plus.square.on.square") }
                }
            }
        }
        .themedForm()
        .navigationTitle("Filamentos")
        .navigationDestination(for: UUID.self) { id in FilamentDetailView(filamentID: id) }
        .overlay {
            if model.filaments.isEmpty {
                ContentUnavailableView {
                    Label("Nenhum filamento", systemImage: "cylinder.split.1x2")
                } description: {
                    Text("Cadastre os rolos que você tem: marca, peso, valor e parâmetros de impressão.")
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.saveFilament(Filament(material: .pla)) } label: { Label("Novo filamento", systemImage: "plus") }
            }
        }
        .alert("Excluir filamento?", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { filament in
            Button("Cancelar", role: .cancel) {}
            Button("Excluir", role: .destructive) { model.deleteFilament(filament) }
        } message: { _ in Text("Peças já calculadas mantêm o preço usado na época.") }
    }
}
