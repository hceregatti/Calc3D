import Calc3DCore
import CryptoKit
import Foundation
import Testing
import Calc3DShared

// MARK: - Infraestrutura: dois "aparelhos" (Mac e iPhone) com dados locais próprios e uma pasta compartilhada.

/// Relógio monotônico compartilhado pelos aparelhos do teste (cada leitura avança 1 s).
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t: TimeInterval
    init(start: TimeInterval = 800_000_000) { t = start }
    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        t += 1
        return Date(timeIntervalSinceReferenceDate: t)
    }
    func advance(_ seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        t += seconds
    }
}

private struct Device {
    let id: String
    let engine: SyncEngine
    let images: ImageFiles
    let backup: URL
    var data: LocalData
    var meta: SyncMetadata

    @discardableResult
    mutating func sync(allowMassDeletion: Bool = false) throws -> SyncReport {
        let r = try engine.sync(local: data, metadata: meta, backupDirectory: backup, allowMassDeletion: allowMassDeletion)
        data = r.data
        meta = r.metadata
        return r
    }
}

private struct World {
    let base: URL
    let shared: URL
    let clock = TestClock()

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)", isDirectory: true)
        shared = base.appendingPathComponent("shared", isDirectory: true)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
    }

    var syncRoot: URL { shared.appendingPathComponent(SyncFolder.folderName, isDirectory: true) }

    func device(_ id: String, data: LocalData = LocalData(), clock: (@Sendable () -> Date)? = nil) throws -> Device {
        let dir = base.appendingPathComponent("dev-\(id)", isDirectory: true)
        let images = ImageFiles(directory: dir.appendingPathComponent("Images", isDirectory: true))
        let c = self.clock
        let engine = SyncEngine(folder: try SyncFolder(root: shared), images: images, clock: clock ?? { c.now() })
        return Device(id: id, engine: engine, images: images, backup: dir.appendingPathComponent("Backups", isDirectory: true),
                      data: data, meta: SyncMetadata(deviceID: id))
    }

    func cleanup() {
        // Restaura permissões que algum teste possa ter tirado antes de apagar.
        if let e = FileManager.default.enumerator(atPath: base.path) {
            for case let p as String in e {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: base.appendingPathComponent(p).path)
            }
        }
        try? FileManager.default.removeItem(at: base)
    }

    /// Conteúdo de todos os arquivos de `Calc3D-Sync/` (caminho relativo → bytes).
    func snapshot() -> [String: Data] {
        var out: [String: Data] = [:]
        guard let e = FileManager.default.enumerator(atPath: syncRoot.path) else { return out }
        for case let p as String in e {
            let url = syncRoot.appendingPathComponent(p)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                out[p] = try? Data(contentsOf: url)
            }
        }
        return out
    }

    func modificationDates() -> [String: Date] {
        var out: [String: Date] = [:]
        guard let e = FileManager.default.enumerator(atPath: syncRoot.path) else { return out }
        for case let p as String in e {
            let attrs = try? FileManager.default.attributesOfItem(atPath: syncRoot.appendingPathComponent(p).path)
            out[p] = attrs?[.modificationDate] as? Date
        }
        return out
    }

    func file(_ kind: String, _ id: UUID) -> URL {
        syncRoot.appendingPathComponent(kind).appendingPathComponent("\(id.uuidString).json")
    }

    func folder() throws -> SyncFolder { try SyncFolder(root: shared) }
}

private let notRoot = ConditionTrait.enabled(if: geteuid() != 0, "permissões POSIX não valem para root")

// MARK: - Fábricas de registros

private func part(_ name: String, id: UUID = UUID(), weight: Double = 85) -> QuoteRecord {
    var job = PrintJob()
    job.name = name
    job.partWeight = weight
    let settings = ShopSettings()
    return QuoteRecord(id: id, savedAt: Date(timeIntervalSinceReferenceDate: 790_000_000),
                       job: job, settings: settings, result: CostCalculator.calculate(settings: settings, job: job))
}

private func renamed(_ q: QuoteRecord, _ name: String) -> QuoteRecord {
    var job = q.job
    job.name = name
    return QuoteRecord(id: q.id, savedAt: q.savedAt, job: job, settings: q.settings, result: q.result)
}

private func proposal(_ title: String, id: UUID = UUID()) -> ProposalRecord {
    var p = ProposalRecord(id: id, number: 3, title: title,
                           createdAt: Date(timeIntervalSinceReferenceDate: 790_000_000.123_456),
                           updatedAt: Date(timeIntervalSinceReferenceDate: 790_000_100),
                           customerName: "Cliente", items: [ProposalItem(name: "Item", quantity: 2, unitPrice: 12.5)],
                           validityDays: 15, paymentTerms: "Pix")
    p.discount = 3
    p.shipping = 7.25
    return p
}

private func filament(_ name: String, id: UUID = UUID(), remaining: Double = 1000) -> Filament {
    var f = Filament(material: .petg)
    f.id = id
    f.name = name
    f.brand = "Marca"
    f.remainingWeight = remaining
    f.createdAt = Date(timeIntervalSinceReferenceDate: 790_000_000)
    return f
}

private func sample() -> LocalData {
    var d = LocalData()
    d.parts = [part("Suporte")]
    d.proposals = [proposal("Pedido")]
    d.filaments = [filament("PETG Preto")]
    d.settings.powerWatts = 200
    d.company.companyName = "Oficina"
    return d
}

/// Mesmo conteúdo, ordem canônica (por id), para comparar aparelhos.
private func normalized(_ d: LocalData) -> LocalData {
    var n = d
    n.parts.sort { $0.id.uuidString < $1.id.uuidString }
    n.proposals.sort { $0.id.uuidString < $1.id.uuidString }
    n.filaments.sort { $0.id.uuidString < $1.id.uuidString }
    return n
}

private func skippedMessages(_ r: SyncReport) -> [String] {
    r.warnings.compactMap { if case .skippedFile(let s) = $0 { s } else { nil } }
}

// MARK: - Testes

@Suite struct SyncEngineTests {
    @Test func firstSyncPublishesLocalData() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        let original = mac.data
        let r = try mac.sync()

        #expect(r.data == original)
        #expect(r.metadata.lastSync != nil)
        #expect(r.metadata.records.count == 3)
        let f = try w.folder()
        let parts = f.readEnvelopes(.parts, as: QuoteRecord.self)
        #expect(parts.skipped.isEmpty)
        #expect(parts.items.map(\.payload) == [original.parts[0]])
        #expect(parts.items.allSatisfy { $0.legacy == false && $0.stamp.deviceID == "mac" && !$0.stamp.deleted })
        #expect(f.readEnvelopes(.quotes, as: ProposalRecord.self).items.map(\.payload) == [original.proposals[0]])
        #expect(f.readEnvelopes(.filaments, as: Filament.self).items.map(\.payload) == [original.filaments[0]])
        let settings = try #require(f.readFields("settings").document)
        #expect(try settings.decode(ShopSettings.self) == original.settings)
        let company = try #require(f.readFields("company").document)
        #expect(try company.decode(CompanyProfile.self) == original.company)
        // A pasta não ganhou nada além do layout esperado.
        #expect(Set(w.snapshot().keys) == [
            "parts/\(original.parts[0].id.uuidString).json",
            "quotes/\(original.proposals[0].id.uuidString).json",
            "filaments/\(original.filaments[0].id.uuidString).json",
            "settings.json", "company.json",
        ])
    }

    @Test func secondDeviceReceivesRecords() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync()
        let r = try phone.sync()
        #expect(normalized(r.data) == normalized(mac.data))
        #expect(phone.data.settings.powerWatts == 200)
        #expect(phone.data.company.companyName == "Oficina")
        // Os padrões do iPhone novo não sobrescrevem os valores do Mac.
        let before = mac.data
        try mac.sync()
        #expect(mac.data == before)
    }

    @Test func defaultsFromFreshDeviceNeverOverwriteRealSettings() throws {
        // iPhone novo sincroniza primeiro (só padrões); depois o Mac, com dados reais, entra.
        let w = try World(); defer { w.cleanup() }
        var phone = try w.device("iphone")
        try phone.sync()
        var mac = try w.device("mac", data: sample())
        try mac.sync()
        #expect(mac.data.settings.powerWatts == 200)
        #expect(mac.data.company.companyName == "Oficina")
        try phone.sync()
        #expect(phone.data.settings.powerWatts == 200)
        #expect(phone.data.company.companyName == "Oficina")
        #expect(normalized(phone.data) == normalized(mac.data))
    }

    @Test func editOnOneDeviceReachesTheOther() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()

        phone.data.filaments[0].remainingWeight = 640
        phone.data.proposals[0].title = "Pedido revisado"
        phone.data.parts[0] = renamed(phone.data.parts[0], "Suporte v2")
        try phone.sync()
        try mac.sync()
        #expect(mac.data.filaments[0].remainingWeight == 640)
        #expect(mac.data.proposals[0].title == "Pedido revisado")
        #expect(mac.data.parts[0].job.name == "Suporte v2")
        #expect(normalized(mac.data) == normalized(phone.data))
        #expect(mac.data.parts.count == 1 && mac.data.proposals.count == 1 && mac.data.filaments.count == 1)
    }

    @Test func deleteOnOneDeviceReachesTheOther() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts.append(part("Chaveiro"))
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let gone = mac.data.parts[0].id
        let goneFilament = mac.data.filaments[0].id

        mac.data.parts.removeAll { $0.id == gone }
        mac.data.filaments.removeAll()
        try mac.sync()
        let tomb = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.first { $0.id == gone }
        #expect(tomb?.stamp.deleted == true && tomb?.payload == nil)

        try phone.sync()
        #expect(!phone.data.parts.contains { $0.id == gone })
        #expect(!phone.data.filaments.contains { $0.id == goneFilament })
        #expect(phone.data.parts.count == 1)
        // Sem ressurreição em novas rodadas.
        try phone.sync(); try mac.sync(); try phone.sync()
        #expect(!mac.data.parts.contains { $0.id == gone })
        #expect(!phone.data.parts.contains { $0.id == gone })
        #expect(normalized(mac.data) == normalized(phone.data))
    }

    @Test func editsToDifferentRecordsDoNotConflict() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts.append(part("Outra"))
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let a = mac.data.parts[0].id, b = mac.data.parts[1].id

        mac.data.parts[0] = renamed(mac.data.parts[0], "Editada no Mac")
        let i = try #require(phone.data.parts.firstIndex { $0.id == b })
        phone.data.parts[i] = renamed(phone.data.parts[i], "Editada no iPhone")
        try mac.sync(); try phone.sync(); try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.parts.count == 2)
            #expect(d.data.parts.first { $0.id == a }?.job.name == "Editada no Mac")
            #expect(d.data.parts.first { $0.id == b }?.job.name == "Editada no iPhone")
        }
    }

    @Test func sameRecordEditedOnBothNewestWinsWithoutCopy() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        mac.data.proposals[0].title = "Mac"
        phone.data.proposals[0].title = "iPhone"
        try mac.sync()   // carimbo t1
        try phone.sync() // carimbo t2 > t1: vence
        try mac.sync()
        #expect(mac.data.proposals.map(\.title) == ["iPhone"])
        #expect(phone.data.proposals.map(\.title) == ["iPhone"])
    }

    @Test func editedCompanyAndSettingsOnDifferentDevicesMergePerField() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()

        mac.data.company.companyName = "Oficina 3D"
        mac.data.settings.powerWatts = 320
        phone.data.company.phone = "(11) 99999-0000"
        phone.data.settings.laborRate = 55
        try mac.sync(); try phone.sync(); try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.company.companyName == "Oficina 3D")
            #expect(d.data.company.phone == "(11) 99999-0000")
            #expect(d.data.settings.powerWatts == 320)
            #expect(d.data.settings.laborRate == 55)
        }
    }

    @Test func clearedLogoPropagatesAndDoesNotResurrect() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        let logo = UUID()
        mac.images.write(Data("logo".utf8), id: logo)
        mac.data.company.logoImageID = logo
        mac.data.settings.defaultFilamentID = mac.data.filaments[0].id
        try mac.sync()
        let pr = try phone.sync()
        #expect(phone.data.company.logoImageID == logo)
        #expect(phone.data.settings.defaultFilamentID == mac.data.filaments[0].id)
        #expect(pr.downloadedImages == [logo])

        mac.data.company.logoImageID = nil
        mac.data.settings.defaultFilamentID = nil
        try mac.sync(); try phone.sync()
        #expect(phone.data.company.logoImageID == nil)
        #expect(phone.data.settings.defaultFilamentID == nil)
        try phone.sync(); try mac.sync(); try phone.sync()
        #expect(mac.data.company.logoImageID == nil && phone.data.company.logoImageID == nil)
        #expect(mac.data.settings.defaultFilamentID == nil && phone.data.settings.defaultFilamentID == nil)
        // A imagem nunca é apagada.
        #expect(phone.images.exists(logo) && mac.images.exists(logo))
        #expect(try w.folder().imageIDs().ids.contains(logo))
    }

    @Test func firstSyncDifferentContentSameUUIDKeepsBothAndNamesCopy() throws {
        let w = try World(); defer { w.cleanup() }
        let pid = UUID(), qid = UUID(), fid = UUID()
        var macData = LocalData()
        macData.parts = [part("Peça do Mac", id: pid, weight: 10)]
        macData.proposals = [proposal("Orçamento do Mac", id: qid)]
        macData.filaments = [filament("Rolo do Mac", id: fid, remaining: 100)]
        var phoneData = LocalData()
        phoneData.parts = [part("Peça do iPhone", id: pid, weight: 20)]
        phoneData.proposals = [proposal("Orçamento do iPhone", id: qid)]
        phoneData.filaments = [filament("Rolo do iPhone", id: fid, remaining: 200)]
        var mac = try w.device("mac", data: macData)
        var phone = try w.device("iphone", data: phoneData)

        try mac.sync()
        try phone.sync()
        try mac.sync()
        #expect(normalized(mac.data) == normalized(phone.data))

        // "mac" > "iphone": a versão do Mac fica com o UUID original; a do iPhone vira cópia.
        let parts = mac.data.parts
        #expect(parts.count == 2)
        #expect(parts.first { $0.id == pid } == macData.parts[0])
        let partCopy = try #require(parts.first { $0.id != pid })
        #expect(partCopy.job.name == "Peça do iPhone (cópia)")
        #expect(partCopy.job.partWeight == 20)
        #expect(partCopy.result == phoneData.parts[0].result && partCopy.savedAt == phoneData.parts[0].savedAt)

        let props = mac.data.proposals
        #expect(props.count == 2)
        #expect(props.first { $0.id == qid } == macData.proposals[0])
        let propCopy = try #require(props.first { $0.id != qid })
        #expect(propCopy.title == "Orçamento do iPhone (cópia)")
        #expect(propCopy.title.hasSuffix(" (cópia)"))
        #expect(propCopy.discountCents == phoneData.proposals[0].discountCents)
        #expect(propCopy.shippingCents == phoneData.proposals[0].shippingCents)
        #expect(propCopy.items == phoneData.proposals[0].items)
        #expect(propCopy.createdAt == phoneData.proposals[0].createdAt)

        let fils = mac.data.filaments
        #expect(fils.count == 2)
        #expect(fils.first { $0.id == fid } == macData.filaments[0])
        let filCopy = try #require(fils.first { $0.id != fid })
        #expect(filCopy.name == "Rolo do iPhone (cópia)")
        #expect(filCopy.remainingWeight == 200)

        // Estável: mais rodadas não criam novas cópias.
        try phone.sync(); try mac.sync(); try phone.sync()
        #expect(mac.data.parts.count == 2 && phone.data.parts.count == 2)
        #expect(mac.data.proposals.count == 2 && mac.data.filaments.count == 2)
    }

    @Test func firstSyncIdenticalContentSameUUIDDoesNotDuplicate() throws {
        let w = try World(); defer { w.cleanup() }
        let data = sample()
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone", data: data)
        try mac.sync()
        let before = w.snapshot()
        try phone.sync()
        #expect(normalized(phone.data) == normalized(data))
        // Conteúdo idêntico: o iPhone adota o carimbo existente e não regrava nada.
        #expect(w.snapshot() == before)
    }

    @Test func firstSyncWritesBackupFile() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        let original = mac.data
        let r = try mac.sync()
        let urls = r.warnings.compactMap { if case .firstSyncBackup(let u) = $0 { u } else { nil } }
        #expect(urls.count == 1)
        let url = try #require(urls.first)
        #expect(url.deletingLastPathComponent().standardizedFileURL == mac.backup.standardizedFileURL)
        #expect(url.lastPathComponent.hasPrefix("backup-") && url.pathExtension == "json")
        let restored = try JSONDecoder().decode(LocalData.self, from: Data(contentsOf: url))
        #expect(restored == original)
        // Só na primeira sincronização.
        let r2 = try mac.sync()
        #expect(!r2.warnings.contains { if case .firstSyncBackup = $0 { true } else { false } })
        #expect(try FileManager.default.contentsOfDirectory(atPath: mac.backup.path).count == 1)
    }

    @Test func backupFailureAbortsSync() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        // O diretório de backup é um arquivo: não dá para gravar o backup.
        try FileManager.default.createDirectory(at: mac.backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: mac.backup)
        #expect(throws: SyncEngineError.self) { try mac.sync() }
        #expect(mac.meta.lastSync == nil)
        #expect(w.snapshot().isEmpty)
    }

    @Test func corruptRemoteFileKeepsLocalAndWarns() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let id = mac.data.parts[0].id
        let url = w.file("parts", id)
        let garbage = Data("{\"id\": \"trunc".utf8)
        try garbage.write(to: url)
        let stranger = w.file("parts", UUID())
        try garbage.write(to: stranger)

        phone.data.parts[0] = renamed(phone.data.parts[0], "Editada")
        let r = try phone.sync()
        #expect(phone.data.parts.map(\.job.name) == ["Editada"])
        #expect(skippedMessages(r).contains { $0.contains(id.uuidString) })
        #expect(skippedMessages(r).contains { $0.contains(stranger.lastPathComponent) })
        // O arquivo corrompido (talvez ainda sendo gravado pela nuvem) não é sobrescrito.
        #expect(try Data(contentsOf: url) == garbage)
        #expect(try Data(contentsOf: stranger) == garbage)
        // O Mac também mantém o seu.
        try mac.sync()
        #expect(mac.data.parts.map(\.job.name) == ["Suporte"])
    }

    @Test func notDownloadedRemoteRecordIsNeverDeletedLocallyNorTombstoned() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts.append(part("Segunda"))
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        let real = w.file("parts", x)
        let placeholder = real.deletingLastPathComponent().appendingPathComponent(".\(real.lastPathComponent).icloud")
        let original = try Data(contentsOf: real)
        try FileManager.default.moveItem(at: real, to: placeholder)

        // 1. O registro só "sumiu" porque não foi baixado: nada muda localmente.
        var r = try phone.sync()
        #expect(phone.data.parts.contains { $0.id == x })
        #expect(phone.data.parts.count == 2)
        #expect(skippedMessages(r).contains { $0.contains(x.uuidString) })
        #expect(!FileManager.default.fileExists(atPath: real.path))
        #expect(FileManager.default.fileExists(atPath: placeholder.path))

        // 2. Edição local enquanto o remoto não baixou: não grava por cima do placeholder.
        let j = try #require(phone.data.parts.firstIndex { $0.id == x })
        phone.data.parts[j] = renamed(phone.data.parts[j], "Editada offline")
        r = try phone.sync()
        #expect(phone.data.parts.first { $0.id == x }?.job.name == "Editada offline")
        #expect(!FileManager.default.fileExists(atPath: real.path))
        #expect(r.warnings.allSatisfy { if case .writeFailed = $0 { false } else { true } })

        // 3. O Mac (que também não vê o arquivo) nunca cria lápide para ele.
        try FileManager.default.moveItem(at: placeholder, to: real)
        try FileManager.default.moveItem(at: real, to: placeholder)
        try mac.sync()
        #expect(mac.data.parts.contains { $0.id == x })
        #expect(!FileManager.default.fileExists(atPath: real.path))

        // 4. Quando o arquivo chega, a edição do iPhone (mais nova) segue normalmente.
        try FileManager.default.moveItem(at: placeholder, to: real)
        #expect(try Data(contentsOf: real) == original)
        try phone.sync(); try mac.sync()
        #expect(mac.data.parts.first { $0.id == x }?.job.name == "Editada offline")
        #expect(normalized(mac.data) == normalized(phone.data))
    }

    @Test func localDeleteWhileRemoteNotDownloadedIsPublishedLater() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        let real = w.file("parts", x)
        let placeholder = real.deletingLastPathComponent().appendingPathComponent(".\(real.lastPathComponent).icloud")
        try FileManager.default.moveItem(at: real, to: placeholder)

        phone.data.parts.removeAll()
        try phone.sync()
        #expect(phone.data.parts.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: real.path))

        try FileManager.default.moveItem(at: placeholder, to: real)
        try phone.sync()
        let tomb = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.first { $0.id == x }
        #expect(tomb?.stamp.deleted == true)
        try mac.sync()
        #expect(mac.data.parts.isEmpty)
    }

    @Test func missingRemoteFileIsRepublishedNotDeleted() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        try FileManager.default.removeItem(at: w.file("parts", x))
        try phone.sync()
        #expect(phone.data.parts.map(\.id) == [x])
        #expect(FileManager.default.fileExists(atPath: w.file("parts", x).path))
        try mac.sync()
        #expect(mac.data.parts.map(\.id) == [x])
    }

    @Test func imagesAreUnionedAndNeverDeleted() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac")
        var phone = try w.device("iphone")
        let i1 = UUID(), i2 = UUID(), i3 = UUID()
        mac.images.write(Data("um".utf8), id: i1)
        phone.images.write(Data("dois".utf8), id: i2)

        let r1 = try mac.sync()
        #expect(r1.downloadedImages.isEmpty)
        let r2 = try phone.sync()
        #expect(r2.downloadedImages == [i1])
        let r3 = try mac.sync()
        #expect(r3.downloadedImages == [i2])
        #expect(mac.images.allIDs() == [i1, i2] && phone.images.allIDs() == [i1, i2])
        #expect(mac.images.data(for: i2) == Data("dois".utf8))
        #expect(try w.folder().imageIDs().ids == [i1, i2])

        // Apagar localmente não apaga na pasta.
        mac.images.prune(keeping: [i2])
        try mac.sync()
        #expect(try w.folder().imageIDs().ids == [i1, i2])

        // Imagem remota ainda não baixada: aviso, nada gravado por cima.
        let ph = w.syncRoot.appendingPathComponent("images/.\(i3.uuidString).img.icloud")
        try Data().write(to: ph)
        let r4 = try phone.sync()
        #expect(skippedMessages(r4).contains { $0.contains(i3.uuidString) })
        #expect(!phone.images.exists(i3))
        #expect(!FileManager.default.fileExists(atPath: w.syncRoot.appendingPathComponent("images/\(i3.uuidString).img").path))
        #expect(FileManager.default.fileExists(atPath: ph.path))

        // O Mac tem a mesma imagem localmente: não envia por cima do placeholder.
        mac.images.write(Data("tres".utf8), id: i3)
        let r5 = try mac.sync()
        #expect(!FileManager.default.fileExists(atPath: w.syncRoot.appendingPathComponent("images/\(i3.uuidString).img").path))
        #expect(r5.warnings.allSatisfy { if case .writeFailed = $0 { false } else { true } })
        #expect(mac.images.exists(i3))
    }

    @Test func notDownloadedOnFirstSyncStillKeepsBothWhenItArrives() throws {
        // O iPhone tem dados antigos com o mesmo UUID; o arquivo do Mac ainda não baixou na primeira vez.
        let w = try World(); defer { w.cleanup() }
        let x = UUID()
        var mac = try w.device("mac", data: LocalData(parts: [part("Do Mac", id: x)]))
        var phone = try w.device("iphone", data: LocalData(parts: [part("Do iPhone", id: x)]))
        try mac.sync()
        let real = w.file("parts", x)
        let placeholder = real.deletingLastPathComponent().appendingPathComponent(".\(real.lastPathComponent).icloud")
        try FileManager.default.moveItem(at: real, to: placeholder)
        try phone.sync()
        #expect(phone.meta.records[x] == nil)  // continua "nunca mesclado"
        #expect(phone.data.parts.map(\.job.name) == ["Do iPhone"])
        try FileManager.default.moveItem(at: placeholder, to: real)
        try phone.sync(); try mac.sync()
        for d in [mac, phone] {
            #expect(Set(d.data.parts.map(\.job.name)) == ["Do Mac", "Do iPhone (cópia)"])
        }
    }

    @Test func bothApprovedSameProposalWarnsStockDivergence() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let pid = mac.data.proposals[0].id
        let fid = mac.data.filaments[0].id
        mac.data.proposals[0].stockDeductions = [StockDeduction(filamentID: fid, filamentName: "PETG", requestedGrams: 40, grams: 40, date: Date(timeIntervalSinceReferenceDate: 800_000_100))]
        phone.data.proposals[0].stockDeductions = [StockDeduction(filamentID: fid, filamentName: "PETG", requestedGrams: 40, grams: 40, date: Date(timeIntervalSinceReferenceDate: 800_000_200))]
        let rm = try mac.sync()
        #expect(!rm.warnings.contains(.possibleStockDivergence(pid)))
        let rp = try phone.sync()
        #expect(rp.warnings.contains(.possibleStockDivergence(pid)))
        // Uma vez resolvido, não avisa de novo.
        let again = try mac.sync()
        #expect(!again.warnings.contains(.possibleStockDivergence(pid)))
        #expect(!(try phone.sync()).warnings.contains(.possibleStockDivergence(pid)))
    }

    @Test func editsAfterSharedApprovalDoNotWarnStockDivergence() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        let fid = mac.data.filaments[0].id
        mac.data.proposals[0].stockDeductions = [StockDeduction(filamentID: fid, filamentName: "PETG", requestedGrams: 40, grams: 40)]
        try mac.sync(); try phone.sync()
        let pid = mac.data.proposals[0].id
        // Os dois editam o orçamento já aprovado (mesmas baixas): não é divergência de estoque.
        mac.data.proposals[0].notes = "Mac"
        phone.data.proposals[0].title = "iPhone"
        try mac.sync()
        let r = try phone.sync()
        #expect(!r.warnings.contains(.possibleStockDivergence(pid)))
    }

    @Test func syncTwiceChangesNothing() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        let img = UUID()
        data.company.logoImageID = img
        var mac = try w.device("mac", data: data)
        mac.images.write(Data("logo".utf8), id: img)
        var phone = try w.device("iphone", data: LocalData(parts: [part("Do iPhone")]))
        try mac.sync(); try phone.sync(); try mac.sync(); try phone.sync()

        let files = w.snapshot(), dates = w.modificationDates()
        let macData = mac.data, phoneData = phone.data
        let macRecords = mac.meta.records, phoneRecords = phone.meta.records
        let macDocs = (mac.meta.settingsDocument, mac.meta.companyDocument)
        Thread.sleep(forTimeInterval: 0.05)
        let r1 = try mac.sync()
        let r2 = try phone.sync()
        #expect(w.snapshot() == files)
        #expect(w.modificationDates() == dates)
        #expect(mac.data == macData && phone.data == phoneData)
        #expect(mac.meta.records == macRecords && phone.meta.records == phoneRecords)
        #expect(mac.meta.settingsDocument == macDocs.0 && mac.meta.companyDocument == macDocs.1)
        #expect(r1.warnings.isEmpty && r2.warnings.isEmpty)
        #expect(r1.downloadedImages.isEmpty && r2.downloadedImages.isEmpty)
    }

    @Test func localDeleteThenRemoteEditResurrectsWhenNewer() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        mac.data.parts.removeAll()
        try mac.sync()                    // lápide em t1
        phone.data.parts[0] = renamed(phone.data.parts[0], "Editada depois")
        try phone.sync()                  // edição em t2 > t1: ressuscita
        #expect(phone.data.parts.map(\.id) == [x])
        try mac.sync()
        #expect(mac.data.parts.map(\.job.name) == ["Editada depois"])
        let env = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.first { $0.id == x }
        #expect(env?.stamp.deleted == false)
    }

    @Test func remoteDeleteThenLocalEditResurrectsWhenNewer() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        phone.data.parts.removeAll()
        try phone.sync()                  // lápide remota em t1
        mac.data.parts[0] = renamed(mac.data.parts[0], "Mac editou")
        try mac.sync()                    // edição local em t2: o Mac não perde a edição
        #expect(mac.data.parts.map(\.job.name) == ["Mac editou"])
        try phone.sync()
        #expect(phone.data.parts.map(\.id) == [x])
        #expect(phone.data.parts.map(\.job.name) == ["Mac editou"])
    }

    @Test func olderEditLosesToNewerDelete() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        phone.data.parts[0] = renamed(phone.data.parts[0], "Editada antes")
        try phone.sync()                  // edição em t1
        mac.data.parts.removeAll()
        try mac.sync()                    // o Mac não tinha a edição; exclusão em t2 > t1
        try phone.sync()
        #expect(phone.data.parts.isEmpty && mac.data.parts.isEmpty)
    }

    @Test func localEditBeatsBaseVersionEvenWithClockSkew() throws {
        let w = try World(); defer { w.cleanup() }
        let future = TestClock(start: 900_000_000) // relógio do iPhone ~3 anos adiantado
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone", clock: { future.now() })
        try mac.sync(); try phone.sync()
        phone.data.parts[0] = renamed(phone.data.parts[0], "iPhone")
        phone.data.company.phone = "1"
        try phone.sync()
        try mac.sync()
        #expect(mac.data.parts[0].job.name == "iPhone")
        // O Mac edita a versão que recebeu: a edição local vence a base, mesmo com relógio atrasado.
        mac.data.parts[0] = renamed(mac.data.parts[0], "Mac")
        mac.data.company.phone = "2"
        try mac.sync()
        try phone.sync()
        #expect(phone.data.parts[0].job.name == "Mac")
        #expect(phone.data.company.phone == "2")
        #expect(mac.data.parts[0].job.name == "Mac")
    }

    @Test func conflictCopyFilesFromCloudAreReportedNotMerged() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync()
        // Cópia de conflito do iCloud com outro registro válido dentro.
        let other = part("Intrusa")
        let env = SyncEnvelope(id: other.id, stamp: SyncStamp(updatedAt: Date(), deviceID: "x", deleted: false), payload: other)
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let name = "\(mac.data.parts[0].id.uuidString) 2.json"
        let url = w.syncRoot.appendingPathComponent("parts").appendingPathComponent(name)
        let bytes = try enc.encode(env)
        try bytes.write(to: url)
        let r = try phone.sync()
        #expect(skippedMessages(r).contains { $0.contains(name) })
        #expect(!phone.data.parts.contains { $0.id == other.id })
        #expect(phone.data.parts.map(\.id) == mac.data.parts.map(\.id))
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test(notRoot) func writeFailureIsWarningAndOtherKindsContinue() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        let partsDir = w.syncRoot.appendingPathComponent("parts")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: partsDir.path)
        let original = mac.data
        let r = try mac.sync()
        #expect(r.warnings.contains { if case .writeFailed = $0 { true } else { false } })
        #expect(r.data == original)
        #expect(try w.folder().readEnvelopes(.filaments, as: Filament.self).items.count == 1)
        #expect(try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: partsDir.path)
        let r2 = try mac.sync()
        #expect(r2.warnings.isEmpty)
        #expect(try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.map(\.payload) == mac.data.parts)
    }

    @Test func oldTombstonesArePurged() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let x = mac.data.parts[0].id
        mac.data.parts.removeAll()
        try mac.sync(); try phone.sync()
        #expect(FileManager.default.fileExists(atPath: w.file("parts", x).path))
        w.clock.advance(91 * 86_400)
        try mac.sync()
        #expect(!FileManager.default.fileExists(atPath: w.file("parts", x).path))
        #expect(mac.meta.records[x] == nil)
        try phone.sync()
        #expect(phone.meta.records[x] == nil)
        #expect(phone.data.parts.isEmpty && mac.data.parts.isEmpty)
    }

    @Test func legacyDataFromMacWithoutMetadataOpensWithoutLoss() throws {
        func fixture(_ name: String) throws -> Data {
            let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
            return try Data(contentsOf: url)
        }
        let dec = JSONDecoder()
        var data = LocalData()
        data.parts = [try dec.decode(QuoteRecord.self, from: fixture("quote-v1"))]
        data.proposals = [try dec.decode(ProposalRecord.self, from: fixture("proposal-v1"))]
        data.company = try dec.decode(CompanyProfile.self, from: fixture("company-v1"))

        // Formatos antigos (v1.0.0 do Mac): sem os campos que vieram depois.
        let oldProposal = try dec.decode(ProposalRecord.self, from: Data("""
        {"id":"77777777-7777-7777-7777-777777777777","createdAt":780000000,"updatedAt":780000500,
         "customerName":"Antigo","customerContact":"","items":[{"id":"88888888-8888-8888-8888-888888888888",
         "name":"Vaso","details":"","quantity":2,"unitPriceCents":1500}]}
        """.utf8))
        #expect(oldProposal.title == "" && oldProposal.number == nil)
        #expect(oldProposal.stockDeductions.isEmpty && oldProposal.saleConfirmedAt == nil)
        #expect(oldProposal.discountCents == 0 && oldProposal.validityDays == 0 && oldProposal.notes == "")
        #expect(oldProposal.items[0].filamentID == nil && oldProposal.items[0].imageID == nil)
        #expect(oldProposal.totalCents == 3000)

        let oldQuote = try dec.decode(QuoteRecord.self, from: Data("""
        {"id":"99999999-9999-9999-9999-999999999999","savedAt":780000000,
         "job":{"name":"Antiga","partWeight":10,"wastePercent":5,"printHours":1,"printMinutes":0,"partsPerPlate":1,
                "setupMinutes":0,"postProcessingMinutes":0,"consumablesPerPlate":0,"marginPercent":30},
         "settings":{"spoolPrice":100,"spoolWeight":1000},
         "result":{"items":[],"partsPerPlate":1,"printHours":1,"marginPercent":30,"suggestedPrice":12.5}}
        """.utf8))
        #expect(oldQuote.job.filamentID == nil && oldQuote.job.imageID == nil)
        #expect(oldQuote.settings.spoolPrice == 100 && oldQuote.settings.currency == ShopSettings.defaults.currency)
        #expect(oldQuote.result.suggestedPrice == 12.5)

        let oldFilament = try dec.decode(Filament.self, from: Data("""
        {"id":"AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA","name":"PLA velho","remainingWeight":300}
        """.utf8))
        #expect(oldFilament.name == "PLA velho" && oldFilament.remainingWeight == 300 && oldFilament.material == .pla)

        let oldSettings = try dec.decode(ShopSettings.self, from: Data(#"{"spoolPrice":99,"laborRate":20}"#.utf8))
        #expect(oldSettings.spoolPrice == 99 && oldSettings.laborRate == 20 && oldSettings.defaultFilamentID == nil)
        let oldCompany = try dec.decode(CompanyProfile.self, from: Data(#"{"companyName":"Velha"}"#.utf8))
        #expect(oldCompany.companyName == "Velha" && oldCompany.footerText == CompanyProfile.defaults.footerText)

        data.parts.append(oldQuote)
        data.proposals.append(oldProposal)
        data.filaments = [oldFilament]
        data.settings = oldSettings

        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        let r = try mac.sync()
        #expect(r.data == data)
        try phone.sync()
        #expect(normalized(phone.data) == normalized(data))
        try mac.sync()
        #expect(mac.data == data)
    }

    @Test func aSecondFolderWithNoSyncDirIsCreatedWithoutTouchingOtherFiles() throws {
        let w = try World(); defer { w.cleanup() }
        let fm = FileManager.default
        let catalog = w.shared.appendingPathComponent("Catálogo", isDirectory: true)
        try fm.createDirectory(at: catalog, withIntermediateDirectories: true)
        let stl = catalog.appendingPathComponent("peça.stl")
        let notes = w.shared.appendingPathComponent("notas.txt")
        try Data("solid x".utf8).write(to: stl)
        try Data("nota".utf8).write(to: notes)
        let before = try fm.contentsOfDirectory(atPath: w.shared.path).sorted()
        #expect(!fm.fileExists(atPath: w.syncRoot.path))

        var mac = try w.device("mac", data: sample())
        try mac.sync()
        #expect(fm.fileExists(atPath: w.syncRoot.path))
        #expect(try fm.contentsOfDirectory(atPath: w.shared.path).sorted() == (before + [SyncFolder.folderName]).sorted())
        #expect(try fm.contentsOfDirectory(atPath: catalog.path) == ["peça.stl"])
        #expect(try Data(contentsOf: stl) == Data("solid x".utf8))
        #expect(try Data(contentsOf: notes) == Data("nota".utf8))
    }

    @Test func metadataRoundTripsThroughJSON() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        try mac.sync()
        let data = try JSONEncoder().encode(mac.meta)
        let back = try JSONDecoder().decode(SyncMetadata.self, from: data)
        #expect(back == mac.meta)
        // Continuar com os metadados restaurados não muda nada.
        let files = w.snapshot()
        mac.meta = back
        try mac.sync()
        #expect(w.snapshot() == files)
    }

    @Test func payloadHashIsSHA256OfCanonicalJSON() throws {
        let f = filament("X")
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        let expected = SHA256.hash(data: try enc.encode(f)).map { String(format: "%02x", $0) }.joined()
        #expect(SyncHash.payloadHash(f) == expected)
        #expect(expected.count == 64)
        #expect(SyncHash.payloadHash(Optional<Filament>.none) == "")
    }

    // MARK: - Fix round 1

    // I-1: sem histórico local (primeira vez, metadados apagados), o remoto vence campos em conflito.

    @Test func firstSyncSettingsConflictRemoteWinsAndBackupKeepsLocal() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        try mac.sync()
        var local = LocalData()
        local.settings.powerWatts = 333
        local.company.companyName = "Outra"
        var phone = try w.device("iphone", data: local)
        let r = try phone.sync()
        #expect(phone.data.settings.powerWatts == 200)
        #expect(phone.data.company.companyName == "Oficina")
        let folderSettings = try #require(try w.folder().readFields("settings").document)
        #expect(try folderSettings.decode(ShopSettings.self).powerWatts == 200)
        let folderCompany = try #require(try w.folder().readFields("company").document)
        #expect(try folderCompany.decode(CompanyProfile.self).companyName == "Oficina")
        // Os valores locais que perderam estão no backup da primeira vez.
        let url = try #require(r.warnings.compactMap { if case .firstSyncBackup(let u) = $0 { u } else { nil } }.first)
        let backup = try JSONDecoder().decode(LocalData.self, from: Data(contentsOf: url))
        #expect(backup.settings.powerWatts == 333)
        #expect(backup.company.companyName == "Outra")
        try mac.sync()
        #expect(mac.data.settings.powerWatts == 200 && mac.data.company.companyName == "Oficina")
    }

    @Test func metadataWipedStaleSettingsDoNotOverwriteNewerRemote() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.settings.laborRate = 40
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        phone.data.settings.laborRate = 77
        phone.data.company.phone = "novo"
        try phone.sync()
        // O Mac perde os metadados e ainda tem os valores antigos.
        mac.meta = SyncMetadata(deviceID: "mac")
        try mac.sync()
        #expect(mac.data.settings.laborRate == 77)
        #expect(mac.data.company.phone == "novo")
        try phone.sync()
        #expect(phone.data.settings.laborRate == 77)
        #expect(normalized(mac.data) == normalized(phone.data))
    }

    @Test func settingsPlaceholderOnFirstSyncDoesNotPublishLocalAsHistory() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        try mac.sync()
        let real = w.syncRoot.appendingPathComponent("settings.json")
        let placeholder = w.syncRoot.appendingPathComponent(".settings.json.icloud")
        try FileManager.default.moveItem(at: real, to: placeholder)
        var local = LocalData()
        local.settings.powerWatts = 333
        var phone = try w.device("iphone", data: local)
        let r = try phone.sync()
        #expect(skippedMessages(r).contains { $0.contains("settings.json") })
        #expect(phone.meta.settingsDocument == nil)
        #expect(phone.data.settings.powerWatts == 333)
        #expect(!FileManager.default.fileExists(atPath: real.path))
        #expect(FileManager.default.fileExists(atPath: placeholder.path))
        try FileManager.default.moveItem(at: placeholder, to: real)
        try phone.sync()
        #expect(phone.data.settings.powerWatts == 200)
        try mac.sync()
        #expect(mac.data.settings.powerWatts == 200)
    }

    @Test func companyLocalOnlyFieldIsKept() throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: sample())
        try mac.sync()
        // Documento remoto sem "website" (ex.: gravado por uma versão que não tinha o campo).
        let f = try w.folder()
        var doc = try #require(f.readFields("company").document)
        doc.values["website"] = nil
        doc.stamps["website"] = nil
        try f.writeFields(doc, name: "company")
        var local = LocalData()
        local.company.website = "site.com"
        local.company.companyName = "Oficina"
        var phone = try w.device("iphone", data: local)
        try phone.sync()
        #expect(phone.data.company.website == "site.com")
        #expect(phone.data.company.companyName == "Oficina")
        try mac.sync()
        #expect(mac.data.company.website == "site.com")
    }

    // I-2: relógios por aparelho; quem fica com o UUID está um dia atrasado.

    @Test func keepBothConflictSurvivesClockSkew() throws {
        let w = try World(); defer { w.cleanup() }
        let phoneClock = TestClock(start: 800_000_000)
        let macClock = TestClock(start: 800_000_000 - 86_400)
        let x = UUID()
        var phone = try w.device("iphone", data: LocalData(parts: [part("Do iPhone", id: x)]), clock: { phoneClock.now() })
        var mac = try w.device("mac", data: LocalData(parts: [part("Do Mac", id: x)]), clock: { macClock.now() })
        try phone.sync()
        try mac.sync()  // "mac" > "iphone": o Mac fica com o UUID
        try phone.sync()
        try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.parts.count == 2)
            #expect(d.data.parts.first { $0.id == x }?.job.name == "Do Mac")
            #expect(d.data.parts.first { $0.id != x }?.job.name == "Do iPhone (cópia)")
        }
        let files = w.snapshot()
        let (m, p) = (mac.data, phone.data)
        try phone.sync(); try mac.sync()
        #expect(w.snapshot() == files)
        #expect(mac.data == m && phone.data == p)
    }

    // I-3: rede de segurança contra exclusão em massa.

    @Test func emptyLocalDataDoesNotTombstoneEverything() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts = (0..<6).map { part("P\($0)") }
        var mac = try w.device("mac", data: data)
        try mac.sync()
        let full = mac.data
        let metaBefore = mac.meta.records
        mac.data.parts = []  // a store de peças não carregou
        let r = try mac.sync()
        #expect(r.warnings.contains(.massDeletionSuspected(kind: "parts", count: 6)))
        let envs = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items
        #expect(envs.count == 6 && envs.allSatisfy { !$0.stamp.deleted })
        // Nada perdido: os registros voltam da pasta e os metadados não mudam.
        #expect(normalized(mac.data).parts == normalized(full).parts)
        #expect(mac.meta.records == metaBefore)
    }

    @Test func reSyncWithReportMetadataAndFreshDataDoesNotTombstoneAdoptedRecords() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts = (0..<3).map { part("P\($0)") }
        var mac = try w.device("mac", data: data)
        try mac.sync()
        let phone = try w.device("iphone")
        let fresh = phone.data
        let report = try phone.engine.sync(local: fresh, metadata: phone.meta, backupDirectory: phone.backup)
        #expect(report.data.parts.count == 3)
        // Erro do chamador: descarta report.data, guarda report.metadata e sincroniza os dados antigos.
        let r2 = try phone.engine.sync(local: fresh, metadata: report.metadata, backupDirectory: phone.backup)
        #expect(r2.warnings.contains(.massDeletionSuspected(kind: "parts", count: 3)))
        let envs = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items
        #expect(envs.count == 3 && envs.allSatisfy { !$0.stamp.deleted })
        #expect(r2.data.parts.count == 3)
        try mac.sync()
        #expect(mac.data.parts.count == 3)
    }

    @Test func smallLegitimateDeletionsStillPropagate() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts = (0..<10).map { part("P\($0)") }
        data.filaments = [filament("A"), filament("B")]
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        let goneParts = Set(mac.data.parts.prefix(2).map(\.id))
        mac.data.parts.removeFirst(2)
        let goneFilament = mac.data.filaments[0].id
        mac.data.filaments.removeFirst()  // 1 de 2
        let r = try mac.sync()
        #expect(!r.warnings.contains { if case .massDeletionSuspected = $0 { true } else { false } })
        try phone.sync()
        #expect(phone.data.parts.count == 8 && phone.data.parts.allSatisfy { !goneParts.contains($0.id) })
        #expect(phone.data.filaments.count == 1 && !phone.data.filaments.contains { $0.id == goneFilament })
    }

    @Test func allowMassDeletionTrueApplies() throws {
        let w = try World(); defer { w.cleanup() }
        var data = sample()
        data.parts = (0..<6).map { part("P\($0)") }
        var mac = try w.device("mac", data: data)
        var phone = try w.device("iphone")
        try mac.sync(); try phone.sync()
        mac.data.parts = []
        let r = try mac.sync(allowMassDeletion: true)
        #expect(!r.warnings.contains { if case .massDeletionSuspected = $0 { true } else { false } })
        #expect(mac.data.parts.isEmpty)
        let envs = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items
        #expect(envs.count == 6 && envs.allSatisfy { $0.stamp.deleted })
        try phone.sync()
        #expect(phone.data.parts.isEmpty)
    }

    // MARK: - Fix round 2: baseline após primeira sincronização de campos pulada

    /// Mac publica (laborRate 40, powerWatts 200, company.phone "mac"); o iPhone sincroniza pela
    /// primeira vez com settings.json e company.json como placeholders. Relógios por aparelho.
    private func skippedFirstFieldsSync(
        _ w: World, phoneData: LocalData = LocalData()
    ) throws -> (mac: Device, phone: Device, restore: () throws -> Void) {
        let macClock = TestClock(start: 800_000_000)
        let phoneClock = TestClock(start: 800_000_500)
        var data = sample()
        data.settings.laborRate = 40
        data.company.phone = "mac"
        var mac = try w.device("mac", data: data, clock: { macClock.now() })
        try mac.sync()
        let fm = FileManager.default
        let names = ["settings.json", "company.json"]
        for n in names {
            try fm.moveItem(at: w.syncRoot.appendingPathComponent(n), to: w.syncRoot.appendingPathComponent(".\(n).icloud"))
        }
        var phone = try w.device("iphone", data: phoneData, clock: { phoneClock.now() })
        let r = try phone.sync()
        #expect(skippedMessages(r).contains { $0.contains("settings.json") })
        #expect(phone.meta.settingsDocument == nil && phone.meta.companyDocument == nil)
        #expect(phone.meta.settingsBaseline != nil && phone.meta.companyBaseline != nil)
        let root = w.syncRoot
        return (mac, phone, {
            for n in names {
                try fm.moveItem(at: root.appendingPathComponent(".\(n).icloud"), to: root.appendingPathComponent(n))
            }
        })
    }

    @Test func editAfterSkippedFirstSyncWins() throws {
        let w = try World(); defer { w.cleanup() }
        var (mac, phone, restore) = try skippedFirstFieldsSync(w)
        phone.data.settings.laborRate = 55
        phone.data.company.phone = "iphone"
        try restore()
        try phone.sync()
        try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.settings.laborRate == 55)
            #expect(d.data.company.phone == "iphone")
            #expect(d.data.settings.powerWatts == 200)        // campo do Mac não tocado
            #expect(d.data.company.companyName == "Oficina")
        }
    }

    @Test func untouchedFieldsAfterSkippedFirstSyncLetRemoteWin() throws {
        let w = try World(); defer { w.cleanup() }
        var local = LocalData()
        local.settings.powerWatts = 333
        local.company.companyName = "Outra"
        var (mac, phone, restore) = try skippedFirstFieldsSync(w, phoneData: local)
        try restore()
        try phone.sync()
        try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.settings.powerWatts == 200)
            #expect(d.data.company.companyName == "Oficina")
            #expect(d.data.settings.laborRate == 40)
        }
    }

    @Test func baselineIsClearedAfterRealMerge() throws {
        let w = try World(); defer { w.cleanup() }
        var (_, phone, restore) = try skippedFirstFieldsSync(w)
        try restore()
        try phone.sync()
        #expect(phone.meta.settingsBaseline == nil && phone.meta.companyBaseline == nil)
        #expect(phone.meta.settingsDocument != nil && phone.meta.companyDocument != nil)
    }

    @Test func secondSkipKeepsOriginalBaseline() throws {
        let w = try World(); defer { w.cleanup() }
        var local = LocalData()
        local.settings.powerWatts = 333
        var (mac, phone, restore) = try skippedFirstFieldsSync(w, phoneData: local)
        let baseline = phone.meta.settingsBaseline
        phone.data.settings.laborRate = 55
        phone.data.company.phone = "iphone"
        try phone.sync()  // ainda placeholder
        #expect(phone.meta.settingsBaseline == baseline)
        try restore()
        try phone.sync(); try mac.sync()
        for d in [mac, phone] {
            #expect(d.data.settings.laborRate == 55)       // edição depois do primeiro pulo
            #expect(d.data.company.phone == "iphone")
            #expect(d.data.settings.powerWatts == 200)     // valor do baseline: o remoto vence
        }
    }

    @Test func backupContainsLosingLocalValuesWhenRemoteWins() throws {
        let w = try World(); defer { w.cleanup() }
        var local = LocalData()
        local.settings.powerWatts = 333
        local.company.companyName = "Outra"
        var (_, phone, restore) = try skippedFirstFieldsSync(w, phoneData: local)
        try restore()
        let r = try phone.sync()
        let urls = r.warnings.compactMap { if case .firstMergeBackup(let u) = $0 { u } else { nil } }
        #expect(urls.count == 1)
        let url = try #require(urls.first)
        #expect(url.lastPathComponent.hasSuffix("-fields.json"))
        let backup = try JSONDecoder().decode(LocalData.self, from: Data(contentsOf: url))
        #expect(backup.settings.powerWatts == 333 && backup.company.companyName == "Outra")
        #expect(phone.data.settings.powerWatts == 200)
        // Sem perda de valor local, sem backup extra.
        #expect(!(try phone.sync()).warnings.contains { if case .firstMergeBackup = $0 { true } else { false } })
    }

    @Test func backupFailureAbortsFieldsMerge() throws {
        let w = try World(); defer { w.cleanup() }
        var local = LocalData()
        local.settings.powerWatts = 333
        var (_, phone, restore) = try skippedFirstFieldsSync(w, phoneData: local)
        try restore()
        let folderBefore = w.snapshot()
        let backups = phone.backup
        let aside = backups.deletingLastPathComponent().appendingPathComponent("Backups-aside")
        try FileManager.default.moveItem(at: backups, to: aside)
        try Data("x".utf8).write(to: backups)  // diretório de backup inutilizável
        let r = try phone.sync()
        #expect(r.warnings.contains { if case .writeFailed(let s) = $0 { s.contains("backup") } else { false } })
        #expect(phone.data.settings.powerWatts == 333)  // nada adotado
        #expect(phone.meta.settingsDocument == nil && phone.meta.settingsBaseline != nil)
        #expect(w.snapshot() == folderBefore)           // nada publicado
        try FileManager.default.removeItem(at: backups)
        try FileManager.default.moveItem(at: aside, to: backups)
        let r2 = try phone.sync()
        #expect(r2.warnings.contains { if case .firstMergeBackup = $0 { true } else { false } })
        #expect(phone.data.settings.powerWatts == 200)
    }

    @Test func oldMetadataWithoutBaselineDecodes() throws {
        let json = #"{"deviceID":"mac","lastSync":800000000,"records":{}}"#
        let m = try JSONDecoder().decode(SyncMetadata.self, from: Data(json.utf8))
        #expect(m.deviceID == "mac" && m.settingsBaseline == nil && m.companyBaseline == nil)
        #expect(m.settingsDocument == nil && m.lastSync != nil)
        var full = m
        full.settingsBaseline = try FieldDocument(ShopSettings.defaults, previous: nil, now: .distantPast)
        let back = try JSONDecoder().decode(SyncMetadata.self, from: JSONEncoder().encode(full))
        #expect(back == full)
    }

    @Test(arguments: [(2, 2, false), (3, 3, true), (4, 2, false), (10, 5, false), (10, 6, true), (5, 5, true), (5, 4, false)])
    func massDeletionThresholds(known: Int, deleted: Int, blocked: Bool) throws {
        let w = try World(); defer { w.cleanup() }
        var mac = try w.device("mac", data: LocalData(parts: (0..<known).map { part("P\($0)") }))
        try mac.sync()
        mac.data.parts.removeFirst(deleted)
        let r = try mac.sync()
        #expect(r.warnings.contains(.massDeletionSuspected(kind: "parts", count: deleted)) == blocked)
        let tombs = try w.folder().readEnvelopes(.parts, as: QuoteRecord.self).items.filter(\.stamp.deleted).count
        #expect(tombs == (blocked ? 0 : deleted))
        #expect(mac.data.parts.count == (blocked ? known : known - deleted))
    }

    @Test(arguments: [1, 2, 3, 4, 5, 6] as [UInt64])
    func randomisedTwoDeviceConvergence(seed: UInt64) throws {
        let w = try World(); defer { w.cleanup() }
        var rng = SplitMix64(seed: seed)
        // Começa com um UUID em comum e conteúdo diferente (primeira mesclagem com cópia).
        let shared = UUID()
        var mac = try w.device("mac", data: LocalData(parts: [part("m", id: shared)], filaments: [filament("fm")]))
        var phone = try w.device("iphone", data: LocalData(parts: [part("p", id: shared)], proposals: [proposal("pp")]))
        var created: Set<UUID> = [shared]
        var deleted: Set<UUID> = []
        for d in [mac, phone] {
            created.formUnion(d.data.parts.map(\.id) + d.data.proposals.map(\.id) + d.data.filaments.map(\.id))
        }

        for step in 0..<160 {
            let onMac = rng.next() % 2 == 0
            var d = onMac ? mac : phone
            let tag = "\(d.id)-\(step)"
            switch rng.next() % 12 {
            case 0: let p = part(tag); created.insert(p.id); d.data.parts.insert(p, at: 0)
            case 1: if !d.data.parts.isEmpty { let i = Int(rng.next() % UInt64(d.data.parts.count)); d.data.parts[i] = renamed(d.data.parts[i], tag) }
            case 2: if !d.data.parts.isEmpty { let i = Int(rng.next() % UInt64(d.data.parts.count)); deleted.insert(d.data.parts.remove(at: i).id) }
            case 3: let p = proposal(tag); created.insert(p.id); d.data.proposals.insert(p, at: 0)
            case 4: if !d.data.proposals.isEmpty { let i = Int(rng.next() % UInt64(d.data.proposals.count)); d.data.proposals[i].title = tag }
            case 5: if !d.data.proposals.isEmpty { let i = Int(rng.next() % UInt64(d.data.proposals.count)); deleted.insert(d.data.proposals.remove(at: i).id) }
            case 6: let f = filament(tag); created.insert(f.id); d.data.filaments.insert(f, at: 0)
            case 7: if !d.data.filaments.isEmpty { let i = Int(rng.next() % UInt64(d.data.filaments.count)); d.data.filaments[i].remainingWeight = Double(rng.next() % 1000) }
            case 8: if !d.data.filaments.isEmpty { let i = Int(rng.next() % UInt64(d.data.filaments.count)); deleted.insert(d.data.filaments.remove(at: i).id) }
            case 9: d.data.settings.laborRate = Double(rng.next() % 100); d.data.company.phone = tag
            case 10: d.data.company.logoImageID = rng.next() % 2 == 0 ? nil : UUID(); d.data.settings.powerWatts = Double(rng.next() % 500)
            default: try d.sync()
            }
            if onMac { mac = d } else { phone = d }
        }
        try mac.sync(); try phone.sync(); try mac.sync(); try phone.sync()
        #expect(normalized(mac.data) == normalized(phone.data))

        // Nenhum registro some sem que alguém o tenha excluído.
        let final = Set(mac.data.parts.map(\.id) + mac.data.proposals.map(\.id) + mac.data.filaments.map(\.id))
        #expect(created.subtracting(deleted).isSubset(of: final))

        // A pasta fica estável e os dados não mudam em rodadas extras.
        let files = w.snapshot()
        let (m, p) = (mac.data, phone.data)
        try mac.sync(); try phone.sync()
        #expect(w.snapshot() == files)
        #expect(mac.data == m && phone.data == p)
    }
}

private struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
