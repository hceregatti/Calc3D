import Calc3DCore
import Foundation
import Testing
import Calc3DShared

struct StoresTests {
    private func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "calc3d-tests-\(UUID().uuidString)/store.json")
    }

    private func fixture(_ name: String) throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test func storesRoundTripThroughFile() throws {
        let url = tempFile()
        let proposal = try JSONDecoder().decode(ProposalRecord.self, from: fixture("proposal-v1"))
        ProposalsStore(fileURL: url).save([proposal])
        #expect(ProposalsStore(fileURL: url).load() == [proposal])

        let quote = try JSONDecoder().decode(QuoteRecord.self, from: fixture("quote-v1"))
        let qurl = tempFile()
        QuotesStore(fileURL: qurl).save([quote])
        #expect(QuotesStore(fileURL: qurl).load() == [quote])

        let purl = tempFile()
        var company = CompanyProfile.defaults
        company.companyName = "Oficina X"
        ParametersStore(fileURL: purl).save(company)
        #expect(ParametersStore(fileURL: purl).loadCompany() == company)
        #expect(ParametersStore(fileURL: purl).loadSettings() == ShopSettings.defaults)
    }

    @Test func storesKeepVersionGuard() throws {
        let url = tempFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":99,"records":[]}"#.utf8).write(to: url)
        #expect(ProposalsStore(fileURL: url).load().isEmpty)
        #expect(QuotesStore(fileURL: url).load().isEmpty)
        #expect(FilamentsStore(fileURL: url).load().isEmpty)
    }

    @Test func userDefaultsKeysAndFormatUnchanged() throws {
        #expect(ProposalsStore.storageKey == "calc3d.proposals.v1")
        #expect(QuotesStore.storageKey == "calc3d.quotes.v1")
        #expect(FilamentsStore.storageKey == "calc3d.filaments.v1")
        #expect(ParametersStore.settingsKey == "calc3d.settings.v1")
        #expect(ParametersStore.jobKey == "calc3d.job.v1")
        #expect(ParametersStore.companyKey == "calc3d.company.v1")

        let suite = "calc3d-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let proposal = try JSONDecoder().decode(ProposalRecord.self, from: fixture("proposal-v1"))
        ProposalsStore(defaults: defaults).save([proposal])
        let raw = try #require(defaults.data(forKey: "calc3d.proposals.v1"))
        let json = try #require(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        #expect(json["version"] as? Int == 1)
        #expect((json["records"] as? [Any])?.count == 1)
        #expect(ProposalsStore(defaults: defaults).load() == [proposal])
    }

    @Test func parametersFileRoundTripsAllThreeValues() throws {
        let url = tempFile()
        var settings = ShopSettings.defaults
        settings.spoolPrice = 1.23
        var job = PrintJob.defaults
        job.name = "Peça"
        var company = CompanyProfile.defaults
        company.companyName = "Oficina X"
        let store = ParametersStore(fileURL: url)
        store.save(settings)
        store.save(job)
        store.save(company)
        let reloaded = ParametersStore(fileURL: url)
        #expect(reloaded.loadSettings() == settings)
        #expect(reloaded.loadJob() == job)
        #expect(reloaded.loadCompany() == company)
        // Formato em disco: objetos JSON reais, não base64.
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(json["version"] as? Int == 1)
        #expect(json["settings"] is [String: Any])
        #expect(json["job"] is [String: Any])
        #expect(json["company"] is [String: Any])
    }

    @Test func corruptParametersFileIsKeptAsideAndOtherSavesStillWork() throws {
        let url = tempFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let garbage = Data("{ not json".utf8)
        try garbage.write(to: url)
        let store = ParametersStore(fileURL: url)
        #expect(store.loadCompany() == CompanyProfile.defaults)
        #expect(try Data(contentsOf: url) == garbage) // leitura não mexe no arquivo
        var company = CompanyProfile.defaults
        company.companyName = "Nova"
        store.save(company)
        #expect(try Data(contentsOf: url.appendingPathExtension("corrupt")) == garbage)
        #expect(store.loadCompany() == company)
        #expect(store.loadSettings() == ShopSettings.defaults)
    }

    @Test func concurrentSavesDoNotLoseUpdates() throws {
        let url = tempFile()
        var settings = ShopSettings.defaults
        settings.spoolPrice = 9.99
        var job = PrintJob.defaults
        job.name = "Concorrente"
        var company = CompanyProfile.defaults
        company.companyName = "Concorrente SA"
        let (s, j, c) = (settings, job, company)
        DispatchQueue.concurrentPerform(iterations: 60) { i in
            let store = ParametersStore(fileURL: url)
            switch i % 3 {
            case 0: store.save(s)
            case 1: store.save(j)
            default: store.save(c)
            }
        }
        let store = ParametersStore(fileURL: url)
        #expect(store.loadSettings() == settings)
        #expect(store.loadJob() == job)
        #expect(store.loadCompany() == company)
    }
}
