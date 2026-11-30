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
        let dc = try FieldDocument(cleared, previous: base, now: t(200), clearableKeys: FieldDocument.companyClearableKeys)
        let merged = FieldDocument.merge(base, dc)
        #expect(try merged.decode(CompanyProfile.self).logoImageID == nil)
    }

    private func clear(_ base: FieldDocument, at: Double) throws -> FieldDocument {
        var c = company(); c.logoImageID = nil
        return try FieldDocument(c, previous: base, now: t(at), clearableKeys: FieldDocument.companyClearableKeys)
    }
    private func setLogo(_ base: FieldDocument, at: Double) throws -> FieldDocument {
        var c = company(); c.logoImageID = UUID(uuidString: "AAAAAAAA-2222-3333-4444-555555555555")
        return try FieldDocument(c, previous: base, now: t(at), clearableKeys: FieldDocument.companyClearableKeys)
    }
    private func logo(_ d: FieldDocument) throws -> UUID? { try d.decode(CompanyProfile.self).logoImageID }

    @Test func staleValueVsNewerClearBothOrders() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        let cleared = try clear(base, at: 300)
        #expect(try logo(FieldDocument.merge(base, cleared)) == nil)
        #expect(try logo(FieldDocument.merge(cleared, base)) == nil)
    }

    @Test func newerSetVsOlderClear() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        let cleared = try clear(base, at: 200)
        let set = try setLogo(base, at: 300)
        #expect(try logo(FieldDocument.merge(cleared, set)) != nil)
        #expect(try logo(FieldDocument.merge(set, cleared)) != nil)
    }

    @Test func setClearSetAgain() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        let cleared = try clear(base, at: 200)
        let again = try setLogo(cleared, at: 300)
        #expect(again.stamps["logoImageID"] == t(300))
        #expect(try logo(FieldDocument.merge(base, FieldDocument.merge(cleared, again))) == logo(again))
    }

    @Test func clearOnOneDeviceAndEditOfAnotherFieldOnTheOther() throws {
        let base = try FieldDocument(company(), previous: nil, now: t(100))
        let cleared = try clear(base, at: 200)
        var e = company(); e.phone = "7777"
        let edited = try FieldDocument(e, previous: base, now: t(150), clearableKeys: FieldDocument.companyClearableKeys)
        let m = try FieldDocument.merge(cleared, edited).decode(CompanyProfile.self)
        #expect(m.logoImageID == nil)
        #expect(m.phone == "7777")
    }

    @Test func unknownKeysAreKeptUntouched() throws {
        var prev = try FieldDocument(company(), previous: nil, now: t(100))
        prev.values["futureField"] = .string("x")
        prev.stamps["futureField"] = t(50)
        let next = try FieldDocument(company(), previous: prev, now: t(200), clearableKeys: FieldDocument.companyClearableKeys)
        #expect(next.values["futureField"] == .string("x"))
        #expect(next.stamps["futureField"] == t(50))
        // Chave não listada em clearableKeys também não é tombstoned.
        var c = company(); c.logoImageID = nil
        let n2 = try FieldDocument(c, previous: prev, now: t(200))
        #expect(n2.values["logoImageID"] == prev.values["logoImageID"])
    }

    @Test func zeroOneIntsAndRealBooleansRoundTrip() throws {
        var c = company()
        c.nextProposalNumber = 1
        c.defaultValidityDays = 0
        c.showProductPhotos = true
        let doc = try FieldDocument(c, previous: nil, now: t(1))
        #expect(doc.values["nextProposalNumber"] == .number(1))
        #expect(doc.values["defaultValidityDays"] == .number(0))
        #expect(doc.values["showProductPhotos"] == .bool(true))
        let data = try JSONEncoder().encode(doc)
        let back = try JSONDecoder().decode(FieldDocument.self, from: data)
        #expect(back.values["nextProposalNumber"] == .number(1))
        #expect(back.values["showProductPhotos"] == .bool(true))
        #expect(try back.decode(CompanyProfile.self) == c)
        c.showProductPhotos = false
        let d2 = try FieldDocument(c, previous: nil, now: t(1))
        #expect(d2.values["showProductPhotos"] == .bool(false))
        #expect(try d2.decode(CompanyProfile.self) == c)
    }

    private func optionalKeys<T>(_ v: T) -> Set<String> {
        Set(Mirror(reflecting: v).children.compactMap { child in
            guard let label = child.label, Mirror(reflecting: child.value).displayStyle == .optional else { return nil }
            return label
        })
    }

    @Test func clearableKeysListEveryOptionalProperty() {
        // Mirror enxerga o tipo Optional mesmo quando nil; o default do tipo tem opcionais nil.
        #expect(optionalKeys(ShopSettings()) == FieldDocument.settingsClearableKeys)
        #expect(optionalKeys(CompanyProfile()) == FieldDocument.companyClearableKeys)
    }
}
