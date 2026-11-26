import Calc3DCore
import Foundation
import Testing
@testable import Calc3DShared

/// Garante que os registros movidos para o Calc3DShared continuam lendo o JSON salvo pelo app do Mac.
struct RecordCompatibilityTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    @Test func decodesMacProposalJSON() throws {
        let p = try JSONDecoder().decode(ProposalRecord.self, from: fixture("proposal-v1"))
        #expect(p.number == 7)
        #expect(p.items.count == 2)
        #expect(p.discount == 10)
        #expect(p.shipping == 12.5)
        #expect(p.items[0].unitPrice == 25.5)
        #expect(p.itemsTotalCents == Int64(12_550))
        #expect(p.totalCents == Int64(12_800))
        #expect(p.saleConfirmedAt != nil)
        #expect(p.formattedNumber == "0007")
        #expect(try roundTrip(p) == p)
    }

    @Test func decodesMacQuoteJSON() throws {
        let q = try JSONDecoder().decode(QuoteRecord.self, from: fixture("quote-v1"))
        #expect(q.job.name == "Suporte de fone")
        #expect(q.job.partsPerPlate == 1)
        #expect(q.settings == ShopSettings())
        #expect(q.result.suggestedPrice != nil)
        #expect(try roundTrip(q) == q)
    }

    @Test func decodesMacCompanyJSON() throws {
        let c = try JSONDecoder().decode(CompanyProfile.self, from: fixture("company-v1"))
        #expect(c.companyName == "Empresa Exemplo")
        #expect(c.nextProposalNumber == 8)
        #expect(c.footerText == CompanyProfile.defaults.footerText)
        #expect(try roundTrip(c) == c)
    }
}
