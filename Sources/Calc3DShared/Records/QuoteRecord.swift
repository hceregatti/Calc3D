import Calc3DCore
import Foundation

/// Immutable snapshot of a quote, including the settings used at calculation time.
public struct QuoteRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let savedAt: Date
    public let job: PrintJob
    public let settings: ShopSettings
    public let result: CostResult

    public init(
        id: UUID = UUID(),
        savedAt: Date = .now,
        job: PrintJob,
        settings: ShopSettings,
        result: CostResult
    ) {
        self.id = id
        self.savedAt = savedAt
        self.job = job
        self.settings = settings
        self.result = result
    }
}

extension QuoteRecord {
    /// Uma peça é duplicata de outra quando nome, preço sugerido e todos os parâmetros
    /// (da peça e fixos) coincidem. O nome ignora maiúsculas e espaços nas pontas.
    public func isDuplicate(of other: QuoteRecord) -> Bool {
        func key(_ name: String) -> String {
            name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard key(job.name) == key(other.job.name),
              result.suggestedPrice == other.result.suggestedPrice,
              settings == other.settings else { return false }
        var a = job, b = other.job
        a.name = key(a.name); b.name = key(b.name)
        return a == b
    }

    /// Primeira peça salva que é duplicata desta (ignorando a própria, por id).
    public func duplicate(in saved: [QuoteRecord]) -> QuoteRecord? {
        saved.first { $0.id != id && isDuplicate(of: $0) }
    }
}
