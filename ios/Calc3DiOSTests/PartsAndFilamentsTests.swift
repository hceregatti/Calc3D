import Calc3DCore
import Calc3DShared
import Foundation
import Testing
@testable import Calc3DiOS

@MainActor
struct PartsAndFilamentsTests {
    private func makeModel() -> AppModel {
        AppModel(directory: FileManager.default.temporaryDirectory.appending(path: "pf-\(UUID().uuidString)"),
                 defaults: UserDefaults(suiteName: "pf-\(UUID().uuidString)")!)
    }

    private func savedPart(_ model: AppModel, name: String, weight: Double = 40, filament: Filament? = nil,
                           photo: UUID? = nil) -> QuoteRecord {
        model.newJob()
        model.calculator.job.name = name
        model.calculator.job.partWeight = weight
        model.useFilament(filament)
        model.calculator.job.imageID = photo
        return model.saveCurrentPart()
    }

    @Test func generateProposalFromSelectedPartsCreatesItemsWithPhotoAndFilament() throws {
        let model = makeModel()
        var filament = Filament(); filament.brand = "Bambu"; filament.price = 100
        model.saveFilament(filament)
        let photo = UUID()
        let a = savedPart(model, name: "A", filament: filament, photo: photo)
        let b = savedPart(model, name: "B")
        let proposal = try #require(model.addParts([a, b], toProposal: nil))
        #expect(proposal.items.count == 2)
        let first = try #require(proposal.items.first { $0.name == "A" })
        #expect(first.sourceQuoteID == a.id)
        #expect(first.imageID == photo)
        #expect(first.filamentID == filament.id)
        #expect(first.gramsPerUnit != nil)
        #expect(first.unitPrice == a.result.suggestedPrice.map { ProposalItem(name: "", unitPrice: $0).unitPrice })
        #expect(model.proposals.count == 1 && proposal.number == 1)
    }

    @Test func addPartsToExistingProposal() throws {
        let model = makeModel()
        let a = savedPart(model, name: "A"), b = savedPart(model, name: "B")
        let proposal = try #require(model.addParts([a], toProposal: nil))
        let updated = try #require(model.addParts([b], toProposal: proposal.id))
        #expect(updated.id == proposal.id)
        #expect(updated.items.map(\.name) == ["A", "B"])
        #expect(model.proposals.count == 1)
    }

    @Test func partsWithoutPriceAreSkipped() {
        let model = makeModel()
        model.newJob()
        model.calculator.settings.taxPercent = 60
        model.calculator.settings.marketplaceFeePercent = 60
        let broken = model.saveCurrentPart()
        #expect(!AppModel.canAddToProposal(broken))
        #expect(model.addParts([broken], toProposal: nil) == nil)
        #expect(model.proposals.isEmpty)
    }

    @Test func deleteFilamentKeepsExistingParts() {
        let model = makeModel()
        var filament = Filament(); filament.price = 90
        model.saveFilament(filament)
        let part = savedPart(model, name: "Peça", filament: filament)
        model.deleteFilament(filament)
        #expect(model.parts.first?.result == part.result)
        #expect(model.parts.first?.job.filamentID == filament.id)
    }

    @Test func defaultFilamentSyncsSettings() {
        let model = makeModel()
        var filament = Filament(); filament.price = 150; filament.netWeight = 750
        model.saveFilament(filament)
        model.setDefaultFilament(filament)
        #expect(model.settings.defaultFilamentID == filament.id)
        #expect(model.settings.spoolPrice == 150 && model.settings.spoolWeight == 750)
        filament.price = 200
        model.saveFilament(filament)
        #expect(model.settings.spoolPrice == 200)
        model.setDefaultFilament(nil)
        #expect(model.settings.defaultFilamentID == nil)
    }

    @Test func duplicateFilamentResetsRemainingWeight() throws {
        let model = makeModel()
        var filament = Filament(); filament.remainingWeight = 100
        model.saveFilament(filament)
        let copy = try #require(model.duplicateFilament(filament))
        #expect(copy.id != filament.id)
        #expect(copy.remainingWeight == copy.netWeight)
        #expect(model.filaments.count == 2)
    }

    @Test func useQuoteAsBaseLoadsJobIntoCalculator() {
        let model = makeModel()
        let part = savedPart(model, name: "Base", weight: 321)
        model.newJob()
        model.useQuoteAsBase(part)
        #expect(model.calculator.job.name == "Base")
        #expect(model.calculator.job.partWeight == 321)
    }

    @Test func editPartOverwritesSamePartAndKeepsProposals() {
        let model = makeModel()
        let part = savedPart(model, name: "Original", weight: 100)
        model.newJob()
        model.editPart(part)
        #expect(model.editingPartID == part.id)
        #expect(model.selectedTab == AppTab.calculate.rawValue)
        #expect(model.calculator.job.partWeight == 100)
        model.calculator.job.name = "Corrigida"
        model.calculator.job.partWeight = 250
        model.saveCurrentPartAndReset()
        #expect(model.parts.count == 1)
        #expect(model.parts.first?.id == part.id)
        #expect(model.parts.first?.savedAt == part.savedAt)
        #expect(model.parts.first?.job.name == "Corrigida")
        #expect(model.parts.first?.job.partWeight == 250)
        #expect(model.editingPartID == nil)
    }

    @Test func useAsBaseAfterEditSavesNewPart() {
        let model = makeModel()
        let part = savedPart(model, name: "A", weight: 10)
        model.editPart(part)
        model.useQuoteAsBase(part)
        model.saveCurrentPart()
        #expect(model.parts.count == 2)
    }
}
