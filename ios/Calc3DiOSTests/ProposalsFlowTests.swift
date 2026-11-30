import Calc3DCore
import Calc3DShared
import Foundation
import PDFKit
import Testing
@testable import Calc3DiOS

@MainActor
struct ProposalsFlowTests {
    private func makeModel() -> AppModel {
        AppModel(directory: FileManager.default.temporaryDirectory.appending(path: "pr-\(UUID().uuidString)"),
                 defaults: UserDefaults(suiteName: "pr-\(UUID().uuidString)")!)
    }

    private func proposal(_ model: AppModel, title: String = "Pedido", validity: Int = 10,
                          filament: Filament? = nil, grams: Double? = nil, quantity: Int = 1) -> ProposalRecord {
        var p = model.newProposalDraft()
        p.title = title
        p.validityDays = validity
        p.items = [ProposalItem(name: "Item", quantity: quantity, unitPrice: 50,
                                filamentID: filament?.id, filamentName: filament?.displayName, gramsPerUnit: grams)]
        model.saveProposal(p)
        return model.proposals.first { $0.title == title }!
    }

    @Test func newProposalUsesCompanyDefaultsAndNextNumber() {
        let model = makeModel()
        model.company.defaultValidityDays = 7
        model.company.defaultPaymentTerms = "À vista"
        model.company.nextProposalNumber = 42
        model.saveCompany()  // a numeração segue o perfil salvo, como no Mac
        let draft = model.newProposalDraft()
        #expect(draft.validityDays == 7)
        #expect(draft.paymentTerms == "À vista")
        #expect(draft.number == nil)
        model.saveProposal(draft)
        #expect(model.proposals.first?.number == 42)
        #expect(model.company.nextProposalNumber == 43)
        let second = model.newProposalDraft()
        model.saveProposal(second)
        #expect(Set(model.proposals.compactMap(\.number)) == [42, 43])
    }

    @Test func confirmSaleDeductsFilamentStockOnce() throws {
        let model = makeModel()
        var filament = Filament(); filament.netWeight = 1000; filament.remainingWeight = 1000
        model.saveFilament(filament)
        let saved = proposal(model, filament: filament, grams: 100, quantity: 2)
        let sold = model.confirmSale(for: saved, deductStock: true)
        #expect(sold?.saleConfirmedAt != nil)
        #expect(model.filaments.first?.remainingWeight == 800)
        #expect(sold?.hasStockDeduction == true)
        // Desfaz a venda e confirma de novo: a baixa já existe e não se repete.
        let soldRecord = try #require(sold)
        let reopened = try #require(model.reopenProposal(soldRecord))
        #expect(reopened.saleConfirmedAt == nil)
        _ = model.confirmSale(for: reopened, deductStock: true)
        #expect(model.filaments.first?.remainingWeight == 800)
        // Estorno devolve o filamento.
        let current = try #require(model.proposals.first)
        _ = model.revertStock(for: current)
        #expect(model.filaments.first?.remainingWeight == 1000)
    }

    @Test func confirmSaleWithoutDeductionLeavesStock() {
        let model = makeModel()
        var filament = Filament(); filament.remainingWeight = 1000
        model.saveFilament(filament)
        let saved = proposal(model, filament: filament, grams: 100)
        _ = model.confirmSale(for: saved, deductStock: false)
        #expect(model.filaments.first?.remainingWeight == 1000)
        #expect(model.proposals.first?.hasStockDeduction == false)
    }

    @Test func statusBucketsMatchMac() {
        let model = makeModel()
        _ = proposal(model, title: "Curto", validity: 2)
        _ = proposal(model, title: "Longo", validity: 30)
        _ = proposal(model, title: "SemValidade", validity: 0)
        let sold = proposal(model, title: "Vendido", validity: 1)
        _ = model.confirmSale(for: sold, deductStock: false)
        let now = Date()
        func titles(_ s: ProposalStatus, at date: Date) -> [String] { model.proposals(in: s, now: date).map(\.title) }
        // Aguardando: vencem primeiro no topo, sem validade no fim.
        #expect(titles(.waiting, at: now) == ["Curto", "Longo", "SemValidade"])
        #expect(titles(.sold, at: now) == ["Vendido"])
        let later = Calendar.current.date(byAdding: .day, value: 10, to: now)!
        #expect(titles(.expired, at: later) == ["Curto"])
        #expect(titles(.waiting, at: later) == ["Longo", "SemValidade"])
        #expect(titles(.sold, at: later) == ["Vendido"])
        #expect(model.proposalsTotal(in: .sold, now: now) == 50)
    }

    @Test func renewRestartsValidity() throws {
        let model = makeModel()
        let p = proposal(model, title: "Velho", validity: 1)
        let later = Calendar.current.date(byAdding: .day, value: 10, to: .now)!
        #expect(model.proposals(in: .expired, now: later).count == 1)
        let renewed = try #require(model.renewProposal(p))
        #expect(renewed.status() == .waiting)
    }

    @Test func exportedPDFContainsCompanyName() throws {
        let model = makeModel()
        model.company.companyName = "Oficina Aurora"
        model.saveCompany()
        let saved = proposal(model)
        let url = try model.exportProposalPDF(saved)
        #expect(url.pathExtension == "pdf")
        let text = try #require(PDFDocument(url: url)?.string)
        #expect(text.contains("Oficina Aurora"))
        #expect(url.lastPathComponent.hasPrefix("Orcamento"))
    }

    @Test func exportRejectsEmptyProposal() {
        let model = makeModel()
        #expect(throws: ProposalPDFError.self) { try model.exportProposalPDF(model.newProposalDraft()) }
    }

    @Test func unsavedDraftAsksBeforeDiscard() {
        let model = makeModel()
        let draft = ProposalDraft(proposal: model.newProposalDraft())
        #expect(!draft.hasUnsavedChanges)
        #expect(!draft.needsDiscardConfirmation)
        draft.proposal.customerName = "Cliente"
        #expect(draft.hasUnsavedChanges)
        #expect(draft.needsDiscardConfirmation)
        draft.markSaved(draft.proposal)
        #expect(!draft.needsDiscardConfirmation)
    }

    @Test func summaryListsItemsAndTotal() {
        let model = makeModel()
        var p = model.newProposalDraft()
        p.title = "Vasos"
        p.items = [ProposalItem(name: "Vaso", quantity: 2, unitPrice: 30)]
        let text = AppModel.proposalSummary(p, company: model.company)
        #expect(text.contains("Vasos"))
        #expect(text.contains("2 × Vaso"))
        #expect(text.contains(Currency.format(60)))
    }
}
