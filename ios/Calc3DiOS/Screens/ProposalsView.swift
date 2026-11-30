import Calc3DCore
import Calc3DShared
import SwiftUI

extension ProposalStatus {
    var title: String {
        switch self {
        case .waiting: "Aguardando"
        case .expired: "Vencidos"
        case .sold: "Vendas"
        }
    }

    var systemImage: String {
        switch self {
        case .waiting: "hourglass"
        case .expired: "clock.badge.xmark"
        case .sold: "checkmark.seal.fill"
        }
    }
}

/// Alvo do editor (novo ou existente) para apresentá-lo numa folha.
struct ProposalEditorTarget: Identifiable {
    let id = UUID()
    let proposal: ProposalRecord
}

/// Fila de orçamentos separada em aguardando, vencidos e vendas.
struct ProposalsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: ProposalStatus = .waiting
    @State private var editing: ProposalEditorTarget?

    var body: some View {
        let shown = model.proposals(in: filter)
        List {
            Section {
                Picker("Situação", selection: $filter) {
                    ForEach(ProposalStatus.allCases, id: \.self) { status in
                        Text("\(status.title) (\(model.proposals(in: status).count))").tag(status)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(shown) { proposal in
                    Button { editing = ProposalEditorTarget(proposal: proposal) } label: { ProposalRow(proposal: proposal) }
                        .buttonStyle(.plain)
                }
            } footer: {
                HStack {
                    Text(totalLabel)
                    Spacer()
                    Text(Currency.format(model.proposalsTotal(in: filter))).monospacedDigit()
                }
            }
        }
        .themedForm()
        .navigationTitle("Orçamentos")
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView {
                    Label(emptyTitle, systemImage: filter.systemImage)
                } description: { Text(emptyText) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = ProposalEditorTarget(proposal: model.newProposalDraft()) } label: {
                    Label("Novo orçamento", systemImage: "plus")
                }
            }
        }
        .onAppear(perform: consumePendingAction)
        .onChange(of: model.pendingProposalAction) { _, _ in consumePendingAction() }
        .fullScreenCover(item: $editing) { target in
            NavigationStack { ProposalEditorView(draft: ProposalDraft(proposal: target.proposal)) }
        }
    }

    /// Pedidos vindos do Início: criar um orçamento novo ou abrir um existente.
    private func consumePendingAction() {
        guard let action = model.pendingProposalAction else { return }
        model.pendingProposalAction = nil
        switch action {
        case .new:
            editing = ProposalEditorTarget(proposal: model.newProposalDraft())
        case .open(let id):
            if let proposal = model.proposals.first(where: { $0.id == id }) {
                filter = proposal.status()
                editing = ProposalEditorTarget(proposal: proposal)
            }
        }
    }

    private var emptyTitle: String {
        switch filter {
        case .waiting: "Nada aguardando"
        case .expired: "Nenhum vencido"
        case .sold: "Nenhuma venda"
        }
    }

    private var emptyText: String {
        switch filter {
        case .waiting: "Orçamentos salvos aguardam aqui até serem aprovados ou vencerem."
        case .expired: "Orçamentos que passam da validade sem aprovação saem da fila e vêm para cá."
        case .sold: "Confirme a venda de um orçamento para vê-lo aqui."
        }
    }

    private var totalLabel: String {
        switch filter {
        case .waiting: "Em aberto"
        case .expired: "Perdido por validade"
        case .sold: "Total vendido"
        }
    }
}

private struct ProposalRow: View {
    let proposal: ProposalRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(proposal.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Orçamento sem título" : proposal.title)
                .font(.headline).lineLimit(1).foregroundStyle(Theme.ink)
            HStack {
                Text("\(proposal.items.count) \(proposal.items.count == 1 ? "item" : "itens") · \(proposal.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                Spacer()
                Text(proposal.total.map(Currency.format) ?? "Total inválido").monospacedDigit()
            }
            .font(.caption).foregroundStyle(Theme.muted)
            Text(statusText).font(.caption2.weight(.semibold)).foregroundStyle(statusColor)
        }
        .frame(minHeight: Theme.minTouch, alignment: .leading)
        .contentShape(.rect)
    }

    private var statusText: String {
        switch proposal.status() {
        case .sold:
            return "Venda em " + (proposal.saleConfirmedAt ?? proposal.updatedAt).formatted(date: .abbreviated, time: .omitted)
        case .expired:
            let days = -(proposal.daysUntilExpiry() ?? 0)
            return days == 1 ? "Venceu ontem" : "Venceu há \(days) dias"
        case .waiting:
            guard let days = proposal.daysUntilExpiry() else { return "Sem validade" }
            return days == 0 ? "Vence hoje" : days == 1 ? "Vence amanhã" : "Vence em \(days) dias"
        }
    }

    private var statusColor: Color {
        switch proposal.status() {
        case .sold: Theme.success
        case .expired: Theme.danger
        case .waiting: (proposal.daysUntilExpiry() ?? 99) <= 2 ? Theme.warn : Theme.muted
        }
    }
}
