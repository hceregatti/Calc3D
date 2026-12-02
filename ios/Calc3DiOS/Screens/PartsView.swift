import Calc3DCore
import Calc3DShared
import SwiftUI

/// Histórico de peças: miniatura, busca e seleção de várias para gerar orçamento.
struct PartsView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var selection = Set<UUID>()
    @State private var selecting = false
    @State private var pendingDeletion: QuoteRecord?
    @State private var createdProposal: ProposalRecord?

    private var visible: [QuoteRecord] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.parts : model.parts.filter { $0.job.name.localizedCaseInsensitiveContains(q) }
    }

    private var selected: [QuoteRecord] { model.parts.filter { selection.contains($0.id) } }

    var body: some View {
        List {
            ForEach(visible) { part in
                if selecting {
                    // Modo "Selecionar": tocar marca/desmarca (seleção própria, sem conflito com a navegação).
                    Button {
                        if selection.contains(part.id) { selection.remove(part.id) } else { selection.insert(part.id) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: selection.contains(part.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selection.contains(part.id) ? Theme.accent : Theme.muted)
                            PartRow(part: part)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                } else {
                    NavigationLink { PartDetailView(partID: part.id) } label: { PartRow(part: part) }
                        .swipeActions {
                            Button("Excluir", role: .destructive) { pendingDeletion = part }
                        }
                        .contextMenu {
                            Button { model.editPart(part) } label: { Label("Editar", systemImage: "pencil") }
                            Button { model.useQuoteAsBase(part) } label: { Label("Usar como base", systemImage: "arrow.uturn.backward") }
                            AddPartsMenu(parts: [part]) { createdProposal = $0 }
                        }
                }
            }
        }
        .themedForm()
        .searchable(text: $search, prompt: "Buscar peça")
        .navigationTitle("Peças")
        .alert("Orçamento atualizado", isPresented: Binding(
            get: { createdProposal != nil }, set: { if !$0 { createdProposal = nil } }),
            presenting: createdProposal
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { proposal in
            Text("Nº \(proposal.formattedNumber ?? "—") agora tem \(proposal.items.count) item(ns). Abra a aba Orçamentos para ajustar.")
        }
        .overlay {
            if model.parts.isEmpty {
                ContentUnavailableView {
                    Label("Nenhuma peça salva", systemImage: "cube")
                } description: {
                    Text("Calcule uma peça e toque em “Salvar peça” para guardá-la aqui.")
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(selecting ? "Concluir" : "Selecionar") {
                    withAnimation {
                        selecting.toggle()
                        if !selecting { selection = [] }
                    }
                }
                .disabled(model.parts.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting { selectionBar }
        }
        .alert("Excluir peça?", isPresented: Binding(
            get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { part in
            Button("Cancelar", role: .cancel) {}
            Button("Excluir", role: .destructive) { model.deletePart(part); selection.remove(part.id) }
        } message: { part in
            let name = part.job.name.trimmingCharacters(in: .whitespacesAndNewlines)
            Text("\(name.isEmpty ? "Esta peça" : "“\(name)”") será removida do histórico. Orçamentos já criados não mudam.")
        }
    }

    private var selectionBar: some View {
        let priced = selected.filter(AppModel.canAddToProposal)
        return HStack(spacing: 10) {
            Button {
                createdProposal = model.addParts(selected, toProposal: nil)
                selecting = false; selection = []
            } label: { Label("Gerar orçamento (\(priced.count))", systemImage: "doc.badge.plus") }
                .buttonStyle(.primary)
                .disabled(priced.isEmpty)
            AddPartsMenu(parts: selected) { createdProposal = $0; selecting = false; selection = [] }
                .frame(minHeight: Theme.minTouch)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Menu para incluir peças em um orçamento existente (ou criar um novo).
struct AddPartsMenu: View {
    @Environment(AppModel.self) private var model
    let parts: [QuoteRecord]
    var onDone: (ProposalRecord?) -> Void = { _ in }

    var body: some View {
        let count = parts.filter(AppModel.canAddToProposal).count
        Menu {
            Button { onDone(model.addParts(parts, toProposal: nil)) } label: {
                Label("Novo orçamento", systemImage: "doc.badge.plus")
            }
            if !model.proposals.isEmpty {
                Section("Orçamentos existentes") {
                    ForEach(model.proposals) { proposal in
                        let title = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button(title.isEmpty ? "Orçamento sem título" : title) {
                            onDone(model.addParts(parts, toProposal: proposal.id))
                        }
                    }
                }
            }
        } label: {
            Label(count > 1 ? "Adicionar a orçamento" : "Adicionar a orçamento", systemImage: "text.badge.plus")
        }
        .disabled(count == 0)
    }
}

private struct PartRow: View {
    @Environment(AppModel.self) private var model
    let part: QuoteRecord

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let image = model.images.image(for: part.job.imageID) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "cube").foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 48, height: 48)
            .background(Theme.bg)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(part.job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Peça sem nome" : part.job.name)
                    .font(.headline).lineLimit(1)
                HStack {
                    Text(part.savedAt.formatted(date: .abbreviated, time: .shortened))
                    Spacer()
                    Text(part.result.suggestedPrice.map(Currency.format) ?? "Preço indisponível").monospacedDigit()
                }
                .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .frame(minHeight: Theme.minTouch)
    }
}
