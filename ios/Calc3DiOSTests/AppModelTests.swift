import Calc3DCore
import Calc3DShared
import Foundation
import Testing
@testable import Calc3DiOS

@MainActor
struct AppModelTests {
    private func makeDir() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "appmodel-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "appmodel-tests-\(UUID().uuidString)")!
    }

    private func part(_ name: String, filament: UUID? = nil) -> QuoteRecord {
        var job = PrintJob.defaults
        job.name = name
        job.filamentID = filament
        let settings = ShopSettings.defaults
        return QuoteRecord(job: job, settings: settings, result: CostCalculator.calculate(settings: settings, job: job))
    }

    @Test func savedPartSurvivesRelaunch() {
        let dir = makeDir(), d = defaults()
        let first = AppModel(directory: dir, defaults: d)
        let saved = part("Vaso")
        first.savePart(saved)
        let second = AppModel(directory: dir, defaults: d)
        #expect(second.parts.map(\.id) == [saved.id])
        #expect(second.parts.first?.job.name == "Vaso")
    }

    @Test func savingSamePartTwiceReplacesIt() {
        let model = AppModel(directory: makeDir(), defaults: defaults())
        let p = part("A")
        model.savePart(p)
        model.savePart(p)
        #expect(model.parts.count == 1)
        model.deletePart(p)
        #expect(model.parts.isEmpty)
    }

    @Test func proposalsAndFilamentsRoundTrip() {
        let dir = makeDir(), d = defaults()
        let model = AppModel(directory: dir, defaults: d)
        let proposal = ProposalRecord(number: 1, title: "Orçamento", customerName: "Ana",
                                      items: [ProposalItem(name: "Item", unitPrice: 10)])
        model.saveProposal(proposal)
        var filament = Filament()
        filament.brand = "Bambu"
        model.saveFilament(filament)
        let reloaded = AppModel(directory: dir, defaults: d)
        #expect(reloaded.proposals.map(\.id) == [proposal.id])
        #expect(reloaded.filaments.map(\.id) == [filament.id])
        reloaded.deleteProposal(proposal)
        #expect(AppModel(directory: dir, defaults: d).proposals.isEmpty)
    }

    @Test func deletingFilamentKeepsPartPrices() {
        let dir = makeDir(), d = defaults()
        let model = AppModel(directory: dir, defaults: d)
        var filament = Filament()
        filament.price = 120
        model.saveFilament(filament)
        let p = part("Peça", filament: filament.id)
        model.savePart(p)
        model.deleteFilament(filament)
        let reloaded = AppModel(directory: dir, defaults: d)
        #expect(reloaded.filaments.isEmpty)
        #expect(reloaded.parts.first?.result == p.result)
        #expect(reloaded.parts.first?.settings == p.settings)
    }

    @Test func deletingDefaultFilamentClearsTheSetting() {
        let dir = makeDir(), d = defaults()
        let model = AppModel(directory: dir, defaults: d)
        let filament = Filament()
        model.saveFilament(filament)
        model.settings.defaultFilamentID = filament.id
        model.saveSettings()
        model.deleteFilament(filament)
        #expect(model.settings.defaultFilamentID == nil)
        #expect(AppModel(directory: dir, defaults: d).settings.defaultFilamentID == nil)
    }

    @Test func settingsAndCompanyPersist() {
        let dir = makeDir(), d = defaults()
        let model = AppModel(directory: dir, defaults: d)
        model.settings.hoursPerMonth = 123
        model.saveSettings()
        model.company.companyName = "Oficina"
        model.saveCompany()
        let reloaded = AppModel(directory: dir, defaults: d)
        #expect(reloaded.settings.hoursPerMonth == 123)
        #expect(reloaded.company.companyName == "Oficina")
    }

    @Test func appearancePersists() {
        let dir = makeDir(), d = defaults()
        let model = AppModel(directory: dir, defaults: d)
        #expect(model.appearance == .system)
        model.appearance = .dark
        #expect(AppModel(directory: dir, defaults: d).appearance == .dark)
    }
}
