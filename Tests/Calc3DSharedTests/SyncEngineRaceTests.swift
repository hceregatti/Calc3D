import Calc3DCore
import Foundation
import Testing
@testable import Calc3DShared

/// Corrida que só um gancho interno reproduz: o placeholder do iCloud aparece entre a leitura e a gravação.
@Suite struct SyncEngineRaceTests {
    @Test func targetNotDownloadedOnWriteWarnsContinuesAndRetries() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("race-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let folder = try SyncFolder(root: base)
        let partsDir = folder.root.appendingPathComponent("parts")
        let x = UUID(), y = UUID()
        let placeholder = partsDir.appendingPathComponent(".\(x.uuidString).json.icloud")
        let fired = Flag()
        let engine = SyncEngine(
            folder: folder, images: ImageFiles(directory: base.appendingPathComponent("img")),
            clock: Date.init,
            beforeRecordWrite: { kind, id in
                if kind == .parts, id == x, fired.setOnce() { try? Data().write(to: placeholder) }
            })
        func part(_ id: UUID, _ name: String) -> QuoteRecord {
            var job = PrintJob()
            job.name = name
            return QuoteRecord(id: id, job: job, settings: .defaults, result: CostCalculator.calculate(settings: .defaults, job: job))
        }
        let data = LocalData(parts: [part(x, "X"), part(y, "Y")])
        let backup = base.appendingPathComponent("bk")
        let r = try engine.sync(local: data, metadata: SyncMetadata(deviceID: "mac"), backupDirectory: backup)
        #expect(r.warnings.contains { if case .skippedFile(let s) = $0 { s.contains(x.uuidString) } else { false } })
        #expect(!r.warnings.contains { if case .writeFailed = $0 { true } else { false } })
        #expect(r.data == data)
        #expect(r.metadata.records[x] == nil)  // ainda nunca mesclado
        #expect(r.metadata.records[y] != nil)
        #expect(FileManager.default.fileExists(atPath: partsDir.appendingPathComponent("\(y.uuidString).json").path))
        #expect(!FileManager.default.fileExists(atPath: partsDir.appendingPathComponent("\(x.uuidString).json").path))

        // O placeholder some (download concluído sem conteúdo): tenta de novo e publica.
        try FileManager.default.removeItem(at: placeholder)
        let r2 = try engine.sync(local: r.data, metadata: r.metadata, backupDirectory: backup)
        #expect(r2.warnings.isEmpty)
        #expect(FileManager.default.fileExists(atPath: partsDir.appendingPathComponent("\(x.uuidString).json").path))
        #expect(r2.metadata.records[x] != nil)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func setOnce() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
