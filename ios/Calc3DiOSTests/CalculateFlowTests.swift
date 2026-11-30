import Calc3DCore
import Calc3DShared
import Foundation
import Testing
import UIKit
@testable import Calc3DiOS

@MainActor
struct CalculateFlowTests {
    private func makeModel() -> AppModel {
        AppModel(directory: FileManager.default.temporaryDirectory.appending(path: "calc-flow-\(UUID().uuidString)"),
                 defaults: UserDefaults(suiteName: "calc-flow-\(UUID().uuidString)")!)
    }

    private func png() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).pngData { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
    }

    /// Mesmo `PrintJob`/`ShopSettings` do Mac: o preço vem de `CostCalculator`, o mesmo código do app do Mac.
    @Test func calculatorMatchesMacFormulaForSampleJob() {
        let model = makeModel()
        var job = PrintJob.defaults
        job.partWeight = 120; job.printHours = 5; job.printMinutes = 30; job.partsPerPlate = 2; job.marginPercent = 40
        model.calculator.load(job)
        let expected = CostCalculator.calculate(settings: model.settings, job: job)
        #expect(model.calculator.result == expected)
        #expect(model.calculator.result.suggestedPrice != nil)
        // O preço é custo ÷ (1 − margem): 40% => custo / 0,60 antes de impostos e taxas.
        #expect(model.calculator.result.unitCost > 0)
    }

    @Test func savePartAddsToHistoryWithPhoto() {
        let model = makeModel()
        model.calculator.job.name = "Suporte"
        model.calculator.job.partWeight = 50
        model.setPartPhoto(png())
        let photo = model.calculator.job.imageID
        #expect(photo != nil)
        let saved = model.saveCurrentPart()
        #expect(model.parts.first?.id == saved.id)
        #expect(model.parts.first?.job.imageID == photo)
        #expect(model.images.image(for: photo) != nil)
        model.saveCurrentPart()
        #expect(model.parts.count == 2)
    }

    @Test func invalidImportShowsMessageAndKeepsForm() async throws {
        let model = makeModel()
        model.calculator.job.name = "Mantida"
        model.calculator.job.partWeight = 77
        let bad = FileManager.default.temporaryDirectory.appending(path: "ruim-\(UUID().uuidString).stl")
        try Data("isto não é um modelo".utf8).write(to: bad)
        model.calculator.importModel(from: bad)
        for _ in 0..<100 where model.calculator.isImportingModel || model.calculator.importFeedback == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.calculator.importFeedback?.isEmpty == false)
        #expect(model.calculator.job.name == "Mantida")
        #expect(model.calculator.job.partWeight == 77)
    }

    @Test func addingCalculationToProposalNumbersItAndSkipsHistory() {
        let model = makeModel()
        model.calculator.job.name = "Vaso"
        model.calculator.job.partWeight = 30
        let proposal = model.addCurrentCalculation(toProposal: nil)
        #expect(proposal?.number == 1)
        #expect(proposal?.items.first?.name == "Vaso")
        #expect(model.parts.isEmpty)
        let again = model.addCurrentCalculation(toProposal: proposal?.id)
        #expect(again?.items.count == 2)
        #expect(model.proposals.count == 1)
    }

    @Test func savingPartResetsTheFormToDefaults() {
        let model = makeModel()
        model.calculator.job.name = "Suporte"
        model.calculator.job.partWeight = 321
        model.calculator.job.marginPercent = 55
        let saved = model.saveCurrentPartAndReset()
        // A peça salva guarda os valores digitados...
        #expect(model.parts.first?.id == saved.id)
        #expect(model.parts.first?.job.name == "Suporte")
        #expect(model.parts.first?.job.partWeight == 321)
        // ...e o formulário volta ao padrão para a próxima peça.
        #expect(model.calculator.job == PrintJob.defaults)
        #expect(model.calculator.job.name.isEmpty)
        #expect(model.parts.count == 1)
    }

    @Test func jobSurvivesRelaunch() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "calc-flow-\(UUID().uuidString)")
        let d = UserDefaults(suiteName: "calc-flow-\(UUID().uuidString)")!
        let first = AppModel(directory: dir, defaults: d)
        first.calculator.job.name = "Em edição"
        #expect(AppModel(directory: dir, defaults: d).calculator.job.name == "Em edição")
    }
}
