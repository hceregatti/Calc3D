import Calc3DCore
import Foundation
import Testing
@testable import Calc3DShared

struct QuoteDuplicateTests {
    private func quote(name: String = "Vaso", weight: Double = 100, id: UUID = UUID()) -> QuoteRecord {
        var job = PrintJob.defaults
        job.name = name
        job.partWeight = weight
        let settings = ShopSettings.defaults
        return QuoteRecord(id: id, job: job, settings: settings, result: CostCalculator.calculate(settings: settings, job: job))
    }

    @Test func sameNamePriceAndParametersIsDuplicate() {
        #expect(quote().isDuplicate(of: quote(name: "  vaso ")))
    }

    @Test func differentNameOrParametersIsNotDuplicate() {
        #expect(!quote().isDuplicate(of: quote(name: "Copo")))
        #expect(!quote().isDuplicate(of: quote(weight: 250)))
        var other = quote()
        other = QuoteRecord(job: other.job, settings: { var s = other.settings; s.spoolPrice += 10; return s }(), result: other.result)
        #expect(!quote().isDuplicate(of: other))
    }

    @Test func duplicateLookupIgnoresItself() {
        let a = quote()
        #expect(a.duplicate(in: [a]) == nil)
        #expect(quote().duplicate(in: [a])?.id == a.id)
    }
}
