import Calc3DCore
import Calc3DShared
import Foundation
import Testing
@testable import Calc3DiOS

@MainActor
struct SyncControllerTests {
    struct Rig {
        let model: AppModel
        let sync: SyncController
        let parent: URL
        let defaults: UserDefaults
    }

    private func tempDir(_ tag: String) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "\(tag)-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    private func makeRig(debounce: Duration = .milliseconds(150)) throws -> Rig {
        let defaults = UserDefaults(suiteName: "sync-\(UUID().uuidString)")!
        let model = AppModel(directory: tempDir("phone"), defaults: defaults)
        let parent = tempDir("icloud")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let sync = SyncController(app: model, defaults: defaults,
                                  access: FolderAccess(defaults: defaults, key: "sync.bookmark"), debounce: debounce)
        return Rig(model: model, sync: sync, parent: parent, defaults: defaults)
    }

    /// Motor de "outro aparelho" (o Mac) sobre a mesma pasta.
    private func macEngine(_ parent: URL) throws -> SyncEngine {
        SyncEngine(folder: try SyncFolder(root: parent), images: ImageFiles(directory: tempDir("mac-images")))
    }

    private func part(_ name: String) -> QuoteRecord {
        var job = PrintJob.defaults
        job.name = name
        return QuoteRecord(job: job, settings: .defaults, result: CostCalculator.calculate(settings: .defaults, job: job))
    }

    @Test func editOnPhoneReachesMacEngine() async throws {
        let rig = try makeRig()
        rig.sync.enable(folder: rig.parent)
        await rig.sync.syncNow()
        rig.model.savePart(part("Do iPhone"))
        await rig.sync.syncNow()
        guard case .ok = rig.sync.status else { Issue.record("status \(rig.sync.status)"); return }
        let report = try macEngine(rig.parent).sync(local: LocalData(), metadata: SyncMetadata(),
                                                    backupDirectory: tempDir("mac-backup"))
        #expect(report.data.parts.map(\.job.name) == ["Do iPhone"])
    }

    @Test func editFromMacReachesPhoneModel() async throws {
        let rig = try makeRig()
        rig.sync.enable(folder: rig.parent)
        await rig.sync.syncNow()
        var proposal = ProposalRecord(number: 5, title: "Do Mac", customerName: "Ana",
                                      items: [ProposalItem(name: "Item", unitPrice: 20)])
        proposal.updatedAt = .now
        let macData = LocalData(proposals: [proposal])
        _ = try macEngine(rig.parent).sync(local: macData, metadata: SyncMetadata(), backupDirectory: tempDir("mac-backup"))
        await rig.sync.syncNow()
        #expect(rig.model.proposals.map(\.title) == ["Do Mac"])
        // O dado também foi gravado em disco no iPhone.
        let reopened = AppModel(directory: rig.model.directory, defaults: rig.defaults)
        #expect(reopened.proposals.map(\.title) == ["Do Mac"])
    }

    @Test func deletionOnPhonePropagates() async throws {
        let rig = try makeRig()
        rig.sync.enable(folder: rig.parent)
        let p = part("Apagar")
        rig.model.savePart(p)
        await rig.sync.syncNow()
        let mac = try macEngine(rig.parent)
        var macMeta = SyncMetadata()
        let first = try mac.sync(local: LocalData(), metadata: macMeta, backupDirectory: tempDir("mb"))
        macMeta = first.metadata
        #expect(first.data.parts.count == 1)
        rig.model.deletePart(p)
        await rig.sync.syncNow()
        let second = try mac.sync(local: first.data, metadata: macMeta, backupDirectory: tempDir("mb"))
        #expect(second.data.parts.isEmpty)
    }

    @Test func syncFailureKeepsLocalData() async throws {
        let rig = try makeRig()
        rig.model.savePart(part("Preciosa"))
        rig.sync.enable(folder: rig.parent)
        try FileManager.default.removeItem(at: rig.parent)
        await rig.sync.syncNow()
        guard case .failed = rig.sync.status else { Issue.record("status \(rig.sync.status)"); return }
        #expect(rig.model.parts.map(\.job.name) == ["Preciosa"])
        let reopened = AppModel(directory: rig.model.directory, defaults: rig.defaults)
        #expect(reopened.parts.map(\.job.name) == ["Preciosa"])
    }

    @Test func expiredBookmarkSetsFailedStatus() async throws {
        let rig = try makeRig()
        rig.sync.enable(folder: rig.parent)
        rig.defaults.set(Data("lixo".utf8), forKey: "sync.bookmark")
        await rig.sync.syncNow()
        guard case .failed(let message) = rig.sync.status else { Issue.record("status \(rig.sync.status)"); return }
        #expect(message.localizedCaseInsensitiveContains("pasta"))
    }

    @Test func debounceCoalescesRapidSaves() async throws {
        let rig = try makeRig(debounce: .milliseconds(200))
        rig.sync.enable(folder: rig.parent)
        await rig.sync.syncNow()
        let before = rig.sync.completedRuns
        for i in 0..<5 { rig.model.savePart(part("Rápida \(i)")) }
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(rig.sync.completedRuns == before + 1)
        #expect(rig.model.parts.count == 5)
    }

    @Test func disableStopsSyncing() async throws {
        let rig = try makeRig(debounce: .milliseconds(100))
        rig.sync.enable(folder: rig.parent)
        await rig.sync.syncNow()
        rig.sync.disable()
        #expect(rig.sync.status == .off)
        let runs = rig.sync.completedRuns
        rig.model.savePart(part("Depois"))
        try await Task.sleep(for: .milliseconds(600))
        #expect(rig.sync.completedRuns == runs)
    }

    @Test func settingsFromMacApplyWhenNoPendingEdits() async throws {
        let rig = try makeRig()
        rig.sync.enable(folder: rig.parent)
        await rig.sync.syncNow()
        var macSettings = ShopSettings.defaults
        macSettings.laborRate = 88
        let macEngine = try macEngine(rig.parent)
        _ = try macEngine.sync(local: LocalData(settings: macSettings), metadata: SyncMetadata(), backupDirectory: tempDir("mb"))
        await rig.sync.syncNow()
        #expect(rig.model.settings.laborRate == 88)
        #expect(!rig.model.settingsHaveUnsavedChanges)
    }
}
