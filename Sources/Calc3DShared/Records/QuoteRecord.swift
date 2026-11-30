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
