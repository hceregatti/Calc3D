import Calc3DShared
import Foundation
import Observation

/// Orçamento em edição: só vai para o armazenamento quando o usuário salva.
@MainActor
@Observable
final class ProposalDraft {
    var proposal: ProposalRecord
    private var baseline: ProposalRecord

    init(proposal: ProposalRecord) {
        self.proposal = proposal
        baseline = proposal
    }

    var hasUnsavedChanges: Bool { proposal != baseline }
    /// Descartar perderia alterações: a tela deve perguntar antes.
    var needsDiscardConfirmation: Bool { hasUnsavedChanges }

    /// Depois de gravar: o registro salvo (com número e data) passa a ser a referência.
    func markSaved(_ saved: ProposalRecord) {
        proposal = saved
        baseline = saved
    }

    func update(_ change: (inout ProposalRecord) -> Void) { change(&proposal) }

    func updateItem(_ id: UUID, _ change: (inout ProposalItem) -> Void) {
        guard let index = proposal.items.firstIndex(where: { $0.id == id }) else { return }
        change(&proposal.items[index])
        proposal.items[index].quantity = min(max(1, proposal.items[index].quantity), ProposalItem.maxQuantity)
    }
}
