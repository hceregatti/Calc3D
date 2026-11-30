import Calc3DCore
import Foundation
import Testing
@testable import Calc3DShared
@testable import Calc3DiOS

@MainActor
struct CatalogTests {
    private func makeFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "catalog-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ name: String, in dir: URL, _ text: String = "x") throws -> URL {
        let url = dir.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func uploadNeverOverwritesAndNumbersDuplicates() throws {
        let root = try makeFolder()
        let source = try makeFolder()
        let a = try write("vaso.3mf", in: source, "novo")
        _ = try write("vaso.3mf", in: root, "original")
        let first = CatalogUpload.upload([a], to: root)
        #expect(first.failures.isEmpty)
        #expect(first.sent.map(\.lastPathComponent) == ["vaso 2.3mf"])
        let second = CatalogUpload.upload([a], to: root)
        #expect(second.sent.map(\.lastPathComponent) == ["vaso 3.3mf"])
        #expect(try String(contentsOf: root.appending(path: "vaso.3mf"), encoding: .utf8) == "original")
        #expect(try String(contentsOf: root.appending(path: "vaso 2.3mf"), encoding: .utf8) == "novo")
    }

    @Test func uploadRejectsUnsupportedExtensions() throws {
        let root = try makeFolder(), source = try makeFolder()
        let txt = try write("nota.txt", in: source)
        let result = CatalogUpload.upload([txt], to: root)
        #expect(result.sent.isEmpty)
        #expect(result.failures.count == 1)
    }

    @Test func listIgnoresSyncFolder() throws {
        let root = try makeFolder()
        _ = try write("peca.stl", in: root)
        _ = try write("Calc3D-Sync/parts/escondida.stl", in: root)
        let listing = try FolderCatalogStore(root: root).list()
        #expect(listing.files.map(\.name) == ["peca"])
    }

    @Test func notDownloadedFileIsListedWithWarning() throws {
        let root = try makeFolder()
        _ = try write(".modelo.3mf.icloud", in: root)
        _ = try write("pronto.stl", in: root)
        let listing = try FolderCatalogStore(root: root).list()
        #expect(listing.files.map(\.name) == ["pronto"])
        #expect(listing.pendingDownloads == 1)
        #expect(CatalogModel.pendingMessage(listing.pendingDownloads)?.contains("1") == true)
        #expect(CatalogModel.pendingMessage(0) == nil)
    }

    @Test func expiredBookmarkAsksForFolderAgain() {
        let defaults = UserDefaults(suiteName: "folder-\(UUID().uuidString)")!
        let access = FolderAccess(defaults: defaults, key: "catalog.bookmark")
        #expect(access.resolve() == nil)
        // Bookmark ilegível/expirado: devolve nil, esquece o valor e pede nova escolha.
        defaults.set(Data("lixo".utf8), forKey: "catalog.bookmark")
        #expect(access.hasStoredBookmark)
        #expect(access.resolve() == nil)
        #expect(!access.hasStoredBookmark)
    }

    @Test func bookmarkRoundTripResolvesFolder() throws {
        let defaults = UserDefaults(suiteName: "folder-\(UUID().uuidString)")!
        let access = FolderAccess(defaults: defaults, key: "catalog.bookmark")
        let dir = try makeFolder()
        try access.save(dir)
        #expect(access.resolve()?.standardizedFileURL.path == dir.standardizedFileURL.path)
        access.clear()
        #expect(access.resolve() == nil)
    }

    private func data(weight: Double?, seconds: Double?) -> ImportedModelData {
        ImportedModelData(name: "Modelo", weightGrams: weight, durationSeconds: seconds)
    }

    @Test func detailShowsPriceOnlyWhenWeightAndTimeKnown() {
        let base = PrintJob.defaults
        #expect(CatalogModel.job(from: data(weight: nil, seconds: 3600), base: base) == nil)
        #expect(CatalogModel.job(from: data(weight: 50, seconds: nil), base: base) == nil)
        #expect(CatalogModel.job(from: data(weight: 50, seconds: 0), base: base) == nil)
        let job = CatalogModel.job(from: data(weight: 50, seconds: 5400), base: base)
        #expect(job?.name == "Modelo")
        #expect(job?.partWeight == 50)
        #expect(job?.printHours == 1 && job?.printMinutes == 30)
    }

    @Test func embeddedThumbnailIsNilForStl() throws {
        let root = try makeFolder()
        let stl = try write("a.stl", in: root)
        #expect(CatalogThumbnailData.embeddedImageData(in: stl) == nil)
    }
}
