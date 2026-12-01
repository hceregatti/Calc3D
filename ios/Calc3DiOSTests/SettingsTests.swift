import Calc3DCore
import Calc3DShared
import Foundation
import Testing
@testable import Calc3DiOS

@MainActor
struct SettingsTests {
    private func makeModel(_ dir: URL? = nil, defaults: UserDefaults? = nil) -> AppModel {
        AppModel(directory: dir ?? FileManager.default.temporaryDirectory.appending(path: "set-\(UUID().uuidString)"),
                 defaults: defaults ?? UserDefaults(suiteName: "set-\(UUID().uuidString)")!)
    }

    @Test func settingsChangeRequiresExplicitSave() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "set-\(UUID().uuidString)")
        let d = UserDefaults(suiteName: "set-\(UUID().uuidString)")!
        let model = makeModel(dir, defaults: d)
        #expect(!model.settingsHaveUnsavedChanges)
        model.settings.laborRate = 99
        #expect(model.settingsHaveUnsavedChanges)
        // Sem salvar, uma nova abertura do app não vê a alteração.
        #expect(makeModel(dir, defaults: d).settings.laborRate != 99)
        model.saveSettings()
        #expect(!model.settingsHaveUnsavedChanges)
        #expect(makeModel(dir, defaults: d).settings.laborRate == 99)
    }

    @Test func resetSettingsRestoresEveryChoice() {
        let model = makeModel()
        model.settings.currency = .usd
        model.settings.weightUnit = .pound
        model.settings.laborRate = 777
        model.appearance = .dark
        AccentStore.shared.hex = "#2563EB"
        model.resetSettings()
        #expect(model.settings.laborRate == ShopSettings.defaults.laborRate)
        #expect(model.settings.currency == ShopSettings.defaults.currency)
        #expect(model.settings.weightUnit == ShopSettings.defaults.weightUnit)
        #expect(model.appearance == .system)
        #expect(AccentStore.shared.hex == nil)
        #expect(model.settingsHaveUnsavedChanges)
    }

    @Test func machineHourCostMatchesMac() {
        let s = ShopSettings.defaults
        // Energia 150 W × R$ 1,05; depreciação (3500 − 700) / 5000 h; manutenção 400 / 1500 h; fixos 150 / 125 h.
        let expected = 0.15 * 1.05 + (3500.0 - 700.0) / 5000 + 400.0 / 1500 + 150.0 / 125
        #expect(abs(s.machineCostPerHour - expected) < 1e-9)
        #expect(abs(s.machineCostPerHour
                    - (s.energyCostPerHour + s.depreciationPerHour + s.maintenancePerHour + s.overheadPerHour)) < 1e-9)
    }

    @Test func companyColorRejectsInvalidHex() {
        #expect(AccentColor.normalized("#c2410c") == "#C2410C")
        #expect(AccentColor.normalized("1E6FD9") == "#1E6FD9")
        #expect(AccentColor.normalized("  #1e6fd9 ") == "#1E6FD9")
        for bad in ["", "#12345", "#GGGGGG", "azul", "#1234567", "#12 456"] {
            #expect(AccentColor.normalized(bad) == nil, "\(bad)")
        }
        let model = makeModel()
        let before = model.company.accentHex
        #expect(!model.setAccentHex("nope"))
        #expect(model.company.accentHex == before)
        #expect(model.setAccentHex("#00ff00"))
        #expect(model.company.accentHex == "#00FF00")
    }

    @Test func nextProposalNumberIncrements() {
        let model = makeModel()
        model.company.nextProposalNumber = 10
        model.saveCompany()
        model.saveProposal(model.newProposalDraft())
        model.saveProposal(model.newProposalDraft())
        #expect(Set(model.proposals.compactMap(\.number)) == [10, 11])
        #expect(model.company.nextProposalNumber == 12)
        #expect(!model.companyHasUnsavedChanges)
    }

    @Test func takingNumberKeepsPendingCompanyEdits() {
        let model = makeModel()
        model.company.companyName = "Em edição"
        #expect(model.companyHasUnsavedChanges)
        model.saveProposal(model.newProposalDraft())
        #expect(model.company.companyName == "Em edição")
        #expect(model.company.nextProposalNumber == 2)
        #expect(model.companyHasUnsavedChanges)
        model.saveCompany()
        #expect(!model.companyHasUnsavedChanges)
    }

    @Test func resetCompanyDefaultsOnlyTouchesConditions() {
        let model = makeModel()
        model.company.companyName = "Minha Oficina"
        model.company.defaultValidityDays = 99
        model.company.defaultNotes = "x"
        model.resetCompanyDefaults()
        #expect(model.company.companyName == "Minha Oficina")
        #expect(model.company.defaultValidityDays == CompanyProfile.defaults.defaultValidityDays)
        #expect(model.company.defaultNotes == CompanyProfile.defaults.defaultNotes)
    }
}
