import Foundation
import Testing
@testable import Calc3DShared

private struct Item: Codable, Equatable, Sendable { var name: String }
private typealias Env = SyncEnvelope<Item>

private func tempParent() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("synctest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func env(_ name: String?, ageDays: Double = 0, id: UUID = UUID()) -> Env {
    Env(id: id,
        stamp: SyncStamp(updatedAt: Date(timeIntervalSinceNow: -ageDays * 86400), deviceID: "A", deleted: name == nil),
        payload: name.map { Item(name: $0) })
}

private func names(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
}

private let notRoot = ConditionTrait.enabled(if: geteuid() != 0, "permissões POSIX não valem para root")

@Suite struct SyncFolderTests {
    @Test func writeThenReadRoundTrips() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        for kind in SyncKind.envelopeKinds {
            let live = env("a-\(kind.rawValue)"), dead = env(nil)
            try f.write(live, kind: kind)
            try f.write(dead, kind: kind)
            let r = f.readEnvelopes(kind, as: Item.self)
            #expect(r.skipped.isEmpty)
            #expect(Set(r.items.map(\.id)) == [live.id, dead.id])
            #expect(r.items.first { $0.id == live.id } == live)
            #expect(r.items.first { $0.id == dead.id }?.payload == nil)
        }
        let doc = try FieldDocument(Item(name: "x"), previous: nil, now: Date(timeIntervalSince1970: 100))
        try f.writeFields(doc, name: "settings")
        let r = f.readFields("settings")
        #expect(r.document == doc && r.skipped == nil)
        #expect(f.readFields("company").document == nil && f.readFields("company").skipped == nil)
        #expect(throws: SyncFolderError.self) { try f.writeFields(doc, name: "../x") }
    }

    @Test func corruptFileIsSkippedNotThrown() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let good = env("ok")
        try f.write(good, kind: .parts)
        let bad = f.root.appendingPathComponent("parts/\(UUID().uuidString).json")
        try Data("{\"id\": \"trunc".utf8).write(to: bad)
        let r = f.readEnvelopes(.parts, as: Item.self)
        #expect(r.items == [good])
        #expect(r.skipped == [SkippedFile(url: bad, reason: .corrupt)])
        #expect(FileManager.default.fileExists(atPath: bad.path))
    }

    @Test(notRoot) func atomicWriteLeavesNoPartialFile() throws {
        let p = try tempParent()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.appendingPathComponent("Calc3D-Sync/parts").path)
            try? FileManager.default.removeItem(at: p)
        }
        let f = try SyncFolder(root: p)
        let id = UUID()
        try f.write(env("v1", id: id), kind: .parts)
        try f.write(env("v2", id: id), kind: .parts)
        let dir = f.root.appendingPathComponent("parts")
        #expect(names(dir) == ["\(id.uuidString).json"])
        #expect(f.readEnvelopes(.parts, as: Item.self).items.first?.payload?.name == "v2")

        // Falha no meio: pasta somente leitura mantém o arquivo antigo e lança.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        #expect(throws: SyncFolderError.self) { try f.write(env("v3", id: id), kind: .parts) }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        #expect(names(dir) == ["\(id.uuidString).json"])
        #expect(f.readEnvelopes(.parts, as: Item.self).items.first?.payload?.name == "v2")
    }

    @Test func purgeRemovesOnlyOldTombstones() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let old = env(nil, ageDays: 91), recent = env(nil, ageDays: 10), live = env("vivo", ageDays: 200)
        for e in [old, recent, live] { try f.write(e, kind: .quotes) }
        let r = f.purgeTombstones(olderThan: Date(timeIntervalSinceNow: -90 * 86400), kinds: [.quotes])
        #expect(r.deleted == 1 && r.skipped.isEmpty)
        #expect(Set(f.readEnvelopes(.quotes, as: Item.self).items.map(\.id)) == [recent.id, live.id])
    }

    @Test func ignoresNonJSONFiles() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let dir = f.root.appendingPathComponent("filaments")
        try Data().write(to: dir.appendingPathComponent(".DS_Store"))
        try Data("x".utf8).write(to: dir.appendingPathComponent("notes.txt"))
        try Data("x".utf8).write(to: dir.appendingPathComponent(".tmp-\(UUID().uuidString)"))
        let odd = dir.appendingPathComponent("not-a-uuid.json")
        try Data("{}".utf8).write(to: odd)
        let r = f.readEnvelopes(.filaments, as: Item.self)
        #expect(r.items.isEmpty)
        #expect(r.skipped == [SkippedFile(url: odd, reason: .unreadable("nome inesperado"))])
    }

    @Test func placeholderIcloudFileIsSkippedAsNotDownloaded() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let dir = f.root.appendingPathComponent("parts")
        let ph = dir.appendingPathComponent(".abc.json.icloud")
        try Data("x".utf8).write(to: ph)
        let r = f.readEnvelopes(.parts, as: Item.self)
        #expect(r.items.isEmpty)
        #expect(r.skipped == [SkippedFile(url: dir.appendingPathComponent("abc.json"), reason: .notDownloaded)])
        #expect(FileManager.default.fileExists(atPath: ph.path))

        // Placeholder de imagem: readImage não falha nem apaga.
        let id = UUID()
        try Data("x".utf8).write(to: f.root.appendingPathComponent("images/.\(id.uuidString).img.icloud"))
        #expect(f.readImage(id) == .notDownloaded)
        #expect(f.imageIDs().skipped == [SkippedFile(url: f.root.appendingPathComponent("images/\(id.uuidString).img"), reason: .notDownloaded)])
        #expect(f.imageIDs().ids.isEmpty)
    }

    @Test func writesRefuseEvictedTargets() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let id = UUID()
        let rec = f.root.appendingPathComponent("parts/.\(id.uuidString).json.icloud")
        let img = f.root.appendingPathComponent("images/.\(id.uuidString).img.icloud")
        let set = f.root.appendingPathComponent(".settings.json.icloud")
        for u in [rec, img, set] { try Data("x".utf8).write(to: u) }
        #expect(throws: SyncFolderError.targetNotDownloaded("\(id.uuidString).json")) { try f.write(env("n", id: id), kind: .parts) }
        #expect(throws: SyncFolderError.targetNotDownloaded("\(id.uuidString).img")) { try f.writeImage(Data("i".utf8), id: id) }
        let doc = try FieldDocument(Item(name: "x"), previous: nil, now: Date(timeIntervalSince1970: 1))
        #expect(throws: SyncFolderError.targetNotDownloaded("settings.json")) { try f.writeFields(doc, name: "settings") }
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("parts/\(id.uuidString).json").path))
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("images/\(id.uuidString).img").path))
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("settings.json").path))
    }

    @Test func placeholderNameOnlyMatchesJSONAndImg() {
        #expect(SyncFolder.icloudPlaceholderName(".a.json.icloud") == "a.json")
        #expect(SyncFolder.icloudPlaceholderName(".a.img.icloud") == "a.img")
        #expect(SyncFolder.icloudPlaceholderName(".a.pdf.icloud") == nil)
    }

    @Test func envelopeIDMustMatchFilename() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let e = env("x")
        let wrong = f.root.appendingPathComponent("parts/\(UUID().uuidString).json")
        try JSONEncoder().encode(e).write(to: wrong)
        // arquivo em minúsculas com id correto é aceito
        let ok = env("y")
        try JSONEncoder().encode(ok).write(to: f.root.appendingPathComponent("parts/\(ok.id.uuidString.lowercased()).json"))
        let r = f.readEnvelopes(.parts, as: Item.self)
        #expect(r.items == [ok])
        #expect(r.skipped == [SkippedFile(url: wrong, reason: .unreadable("id diferente do nome"))])
    }

    @Test func purgeRechecksInsideDeleteSoReplacedLiveRecordSurvives() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let id = UUID()
        try f.write(env(nil, ageDays: 91, id: id), kind: .parts)
        let r = f.purgeTombstones(olderThan: Date(timeIntervalSinceNow: -90 * 86400), kinds: [.parts]) { url in
            // Outro aparelho ressuscita o registro entre a decisão e a exclusão.
            try? JSONEncoder().encode(env("ressuscitado", id: id)).write(to: url)
        }
        #expect(r.deleted == 0)
        let items = f.readEnvelopes(.parts, as: Item.self).items
        #expect(items.count == 1 && items[0].payload?.name == "ressuscitado")
    }

    @Test(notRoot) func initThrowsWhenRootMissing() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString)")
        #expect(throws: SyncFolderError.rootMissing(missing)) { try SyncFolder(root: missing) }
        let p = try tempParent()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p.path); try? FileManager.default.removeItem(at: p) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: p.path)
        #expect(throws: SyncFolderError.rootNotWritable(p)) { try SyncFolder(root: p) }
    }

    @Test func imagesAreImmutableAndListed() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let id = UUID(), other = UUID()
        #expect(f.readImage(id) == .missing && f.imageIDs().ids.isEmpty)
        try f.writeImage(Data("one".utf8), id: id)
        try f.writeImage(Data("two".utf8), id: id)
        try f.writeImage(Data("x".utf8), id: other)
        #expect(f.readImage(id) == .data(Data("one".utf8)))
        #expect(f.imageIDs().ids == [id, other] && f.imageIDs().skipped.isEmpty)
    }

    @Test func concurrentWritesToDifferentRecordsAllSurvive() throws {
        let p = try tempParent(); defer { try? FileManager.default.removeItem(at: p) }
        let f = try SyncFolder(root: p)
        let all = (0..<40).map { env("n\($0)") }
        DispatchQueue.concurrentPerform(iterations: all.count) { i in
            try? f.write(all[i], kind: .parts)
        }
        let r = f.readEnvelopes(.parts, as: Item.self)
        #expect(r.skipped.isEmpty)
        #expect(Set(r.items.map(\.id)) == Set(all.map(\.id)))
        #expect(names(f.root.appendingPathComponent("parts")).allSatisfy { $0.hasSuffix(".json") })
    }
}
