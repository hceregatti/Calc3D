import Foundation
import Testing
import Calc3DCore
import Calc3DShared

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }

private func company() -> CompanyProfile {
    var c = CompanyProfile()
    c.companyName = "Oficina 3D"
    c.phone = "1111"
    c.accentHex = "#FF8800"
    c.logoImageID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")
    c.nextProposalNumber = 42
    return c
}

@Suite struct FieldDocumentTests {
    @Test func unchangedFieldsKeepOldStamp() throws {
        let c = company()
        let first = try FieldDocument(c, previous: nil, now: t(100))
        #expect(first.stamps.values.allSatisfy { $0 == t(100) })
        var edited = c
        edited.phone = "2222"
        let second = try FieldDocument(edited, previous: first, now: t(200))
        #expect(second.stamps["phone"] == t(200))
        #expect(second.stamps["companyName"] == t(100))
        #expect(second.stamps["nextProposalNumber"] == t(100))
    }

    @Test func mergeTakesNewestPerField() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        var a = company(); a.companyName = "Nova Empresa"
        var b = company(); b.phone = "9999"
        let da = try FieldDocument(a, previous: base, now: t(200))
        let db = try FieldDocument(b, previous: base, now: t(300))
        let merged = try FieldDocument.merge(da, db).decode(CompanyProfile.self)
        #expect(merged.companyName == "Nova Empresa")
        #expect(merged.phone == "9999")
        #expect(merged.accentHex == "#FF8800")
    }

    @Test func roundTripsShopSettings() throws {
        var s = ShopSettings()
        s.spoolPrice = 0.1
        s.powerWatts = 1e-7
        s.spoolWeight = 123456789012
        s.defaultFilamentID = UUID()
        let doc = try FieldDocument(s, previous: nil, now: t(1))
        #expect(try doc.decode(ShopSettings.self) == s)
        let data = try JSONEncoder().encode(doc)
        #expect(try JSONDecoder().decode(FieldDocument.self, from: data) == doc)
    }

    @Test func roundTripsCompanyProfile() throws {
        let c = company()
        let doc = try FieldDocument(c, previous: nil, now: t(1))
        let back = try doc.decode(CompanyProfile.self)
        #expect(back == c)
        #expect(back.accentHex == "#FF8800")
        #expect(back.logoImageID == c.logoImageID)
        #expect(back.nextProposalNumber == 42)
    }

    @Test func mergeIsCommutative() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        var a = company(); a.companyName = "A"; a.email = "a@x"
        var b = company(); b.phone = "B"; b.email = "b@x"
        let da = try FieldDocument(a, previous: base, now: t(200))
        let db = try FieldDocument(b, previous: base, now: t(300))
        #expect(FieldDocument.merge(da, db) == FieldDocument.merge(db, da))
    }

    @Test func mergeIsIdempotent() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        var a = company(); a.companyName = "A"
        let da = try FieldDocument(a, previous: base, now: t(200))
        let m = FieldDocument.merge(da, base)
        #expect(FieldDocument.merge(m, m) == m)
        #expect(FieldDocument.merge(m, da) == m)
        #expect(FieldDocument.merge(da, da) == da)
    }

    @Test func numberPrecisionRoundTrip() throws {
        struct N: Codable, Equatable { var i: Int; var big: Int64; var d: Double; var tiny: Double; var one: Double }
        let n = N(i: 1, big: 9_007_199_254_740_992, d: 0.1, tiny: 1e-7, one: 1.0)
        let doc = try FieldDocument(n, previous: nil, now: t(1))
        #expect(try doc.decode(N.self) == n)
        let data = try JSONEncoder().encode(doc)
        let again = try JSONDecoder().decode(FieldDocument.self, from: data)
        #expect(again == doc)
        #expect(try again.decode(N.self) == n)
        // Reaplicar o mesmo valor sobre o documento decodificado não gera diferença.
        let reapplied = try FieldDocument(n, previous: again, now: t(2))
        #expect(reapplied.stamps == again.stamps)
    }

    @Test func decodeToleratesMissingKeys() throws {
        var doc = try FieldDocument(company(), previous: nil, now: t(1))
        doc.values["footerText"] = nil
        doc.stamps["footerText"] = nil
        let merged = FieldDocument.merge(doc, doc)
        let c = try merged.decode(CompanyProfile.self)
        #expect(c.footerText == CompanyProfile.defaults.footerText)
        #expect(c.companyName == "Oficina 3D")
    }

    @Test func tieOnEqualStampsIsSymmetric() throws {
        var a = company(); a.companyName = "Alpha"
        var b = company(); b.companyName = "Beta"
        let da = try FieldDocument(a, previous: nil, now: t(100))
        let db = try FieldDocument(b, previous: nil, now: t(100))
        let ab = FieldDocument.merge(da, db)
        #expect(ab == FieldDocument.merge(db, da))
        #expect(try ab.decode(CompanyProfile.self).companyName == "Beta")
    }

    @Test func clearedOptionalFieldPropagates() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        var cleared = company(); cleared.logoImageID = nil
        let dc = try FieldDocument(cleared, previous: base, now: t(200))
        let merged = FieldDocument.merge(base, dc)
        #expect(try merged.decode(CompanyProfile.self).logoImageID == nil)
    }
}
