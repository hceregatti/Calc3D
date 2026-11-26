import Calc3DCore
import Foundation
import Observation

/// Estado e regras do cálculo de uma peça: dados da impressão, resultado e importação de arquivo.
/// Usado na tela "Calcular peça" e no cálculo de peças feito dentro de um orçamento.
@MainActor
@Observable
public final class PartCalculator {
    public var job: PrintJob {
        didSet {
            guard job != oldValue else { return }
            if job.partWeight != oldValue.partWeight { importedWeightNeedsInput = false; importedWeightIsEstimate = false }
            if job.printHours != oldValue.printHours || job.printMinutes != oldValue.printMinutes {
                importedTimeNeedsInput = false
            }
            if importFeedback?.hasPrefix("Arquivo importado;") == true || importFeedback?.hasPrefix("Dados do fatiador") == true {
                refreshImportFeedback()
            }
            onJobChange?(job)
            recalculate()
        }
    }

    public var settings: ShopSettings {
        didSet {
            guard settings != oldValue else { return }
            recalculate()
        }
    }

    public private(set) var result: CostResult
    public private(set) var importFeedback: String?
    public private(set) var isImportingModel = false
    public private(set) var importedWeightNeedsInput = false
    /// Peso preenchido por estimativa de volume (aproximação), não pelo fatiador.
    public private(set) var importedWeightIsEstimate = false
    public private(set) var importedTimeNeedsInput = false

    @ObservationIgnored public var onJobChange: ((PrintJob) -> Void)?

    public var canPrice: Bool {
        result.suggestedPrice.map { $0.isFinite && $0 >= 0 } ?? false
    }

    public var snapshot: QuoteRecord {
        QuoteRecord(job: job, settings: settings, result: result)
    }

    public init(job: PrintJob = .defaults, settings: ShopSettings) {
        self.job = job
        self.settings = settings
        self.result = CostCalculator.calculate(settings: settings, job: job)
    }

    /// Substitui os dados da peça e limpa o estado de importação.
    public func load(_ job: PrintJob) {
        clearImportState()
        self.job = job
    }

    public func clearImportState() {
        importFeedback = nil
        importedWeightNeedsInput = false
        importedWeightIsEstimate = false
        importedTimeNeedsInput = false
    }

    /// Lê o arquivo em segundo plano e aplica os dados à peça. A escolha do arquivo fica com a plataforma.
    public func importModel(from url: URL) {
        isImportingModel = true
        importFeedback = nil
        Task { @MainActor [weak self] in
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try ModelFileImporter.importFile(at: url)
                }.value
                guard let self else { return }
                self.isImportingModel = false
                self.applyImportedModel(data)
            } catch {
                guard let self else { return }
                self.isImportingModel = false
                self.importFeedback = error.localizedDescription
            }
        }
    }

    public func applyImportedModel(_ data: ImportedModelData) {
        importFeedback = nil
        var importedJob = job
        importedJob.name = data.name
        importedJob.partWeight = data.weightGrams ?? data.estimatedWeight.map { ($0.grams * 10).rounded() / 10 } ?? 0
        if let seconds = data.durationSeconds, seconds > 0 {
            let totalMinutes = seconds / 60
            importedJob.printHours = floor(totalMinutes / 60)
            importedJob.printMinutes = totalMinutes.truncatingRemainder(dividingBy: 60)
        } else {
            importedJob.printHours = 0
            importedJob.printMinutes = 0
        }
        job = importedJob
        let estimated = data.weightGrams == nil && data.estimatedWeight != nil
        importedWeightNeedsInput = data.weightGrams == nil && !estimated
        importedWeightIsEstimate = estimated
        importedTimeNeedsInput = data.durationSeconds == nil || data.durationSeconds == 0

        refreshImportFeedback()
    }

    private func refreshImportFeedback() {
        let missing = [
            importedWeightNeedsInput ? "peso" : nil,
            importedTimeNeedsInput ? "tempo de impressão" : nil,
        ].compactMap { $0 }
        let base = missing.isEmpty
            ? "Dados importados. Revise os valores antes de calcular."
            : "Arquivo importado; preencha: " + missing.joined(separator: " e ") + "."
        importFeedback = importedWeightIsEstimate
            ? base + " O peso é uma estimativa pelo volume do modelo; confira no fatiador."
            : base
    }

    private func recalculate() {
        result = CostCalculator.calculate(settings: settings, job: job)
    }
}
