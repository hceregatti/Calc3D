import Calc3DCore
import Calc3DShared
import Foundation
import Observation
import UIKit

/// O que foi possível ler de um modelo do catálogo.
enum CatalogFileInfo {
    case loaded(ImportedModelData)
    case failed(String)
}

/// Envio de arquivos 3MF/STL para a pasta do catálogo, sem sobrescrever nenhum existente.
enum CatalogUpload {
    static func upload(_ sources: [URL], to root: URL) -> (sent: [URL], failures: [String]) {
        let fm = FileManager.default
        var sent: [URL] = []
        var failures: [String] = []
        for source in sources {
            guard CatalogFile.supportedExtensions.contains(source.pathExtension.lowercased()) else {
                failures.append("\(source.lastPathComponent): use um arquivo 3MF ou STL")
                continue
            }
            var target = root.appendingPathComponent(source.lastPathComponent)
            var counter = 2
            while fm.fileExists(atPath: target.path) {
                let base = source.deletingPathExtension().lastPathComponent
                target = root.appendingPathComponent("\(base) \(counter).\(source.pathExtension)")
                counter += 1
            }
            do {
                try fm.copyItem(at: source, to: target)
                sent.append(target)
            } catch {
                failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (sent, failures)
    }
}

/// Catálogo no iPhone: pasta compartilhada com os modelos 3D já configurados.
@MainActor
@Observable
final class CatalogModel {
    private(set) var files: [CatalogFile] = []
    private(set) var folderURL: URL?
    private(set) var message: String?
    private(set) var isRefreshing = false
    private(set) var infos: [String: CatalogFileInfo] = [:]
    private(set) var thumbnails: [String: UIImage] = [:]
    var plateChoice: [String: Int] = [:]
    /// A pasta salva não abre mais (bookmark expirado): a tela pede nova escolha.
    private(set) var needsFolder = true

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored let access: FolderAccess
    @ObservationIgnored private var thumbnailRequests: Set<String> = []

    init(app: AppModel, access: FolderAccess = FolderAccess(key: "calc3d.catalog.bookmark")) {
        self.app = app
        self.access = access
    }

    var isConfigured: Bool { folderURL != nil }

    // MARK: - Pasta

    func chooseFolder() async {
        guard let url = await access.choose() else { return }
        folderURL = url
        needsFolder = false
        infos = [:]; thumbnails = [:]
        refresh()
    }

    func disconnect() {
        access.clear()
        folderURL = nil
        files = []; infos = [:]; thumbnails = [:]
        message = nil
        needsFolder = true
    }

    /// Reabre a pasta guardada; se o bookmark expirou, volta a pedir a pasta.
    func restoreFolder() {
        if let url = access.resolve() {
            folderURL = url
            needsFolder = false
        } else {
            folderURL = nil
            needsFolder = true
            if access.hasStoredBookmark == false, files.isEmpty == false { message = "A pasta do catálogo expirou. Escolha-a de novo." }
        }
    }

    static func pendingMessage(_ count: Int) -> String? {
        count > 0 ? "\(count) arquivo(s) ainda sendo baixado(s) da nuvem; atualize em instantes." : nil
    }

    func refresh() {
        guard let folderURL else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let listing = try FolderCatalogStore(root: folderURL).list()
            files = listing.files
            infos = infos.filter { key, _ in listing.files.contains { $0.id == key } }
            thumbnails = thumbnails.filter { key, _ in listing.files.contains { $0.id == key } }
            message = Self.pendingMessage(listing.pendingDownloads)
        } catch {
            message = "Não foi possível abrir a pasta do catálogo. Ela existe e está acessível?"
        }
    }

    // MARK: - Leitura dos arquivos

    func loadInfo(_ file: CatalogFile) {
        guard infos[file.id] == nil else { return }
        let url = file.url, id = file.id
        Task { [weak self] in
            let info: CatalogFileInfo
            do {
                info = .loaded(try await Task.detached(priority: .userInitiated) { try ModelFileImporter.importFile(at: url) }.value)
            } catch {
                info = .failed(error.localizedDescription)
            }
            self?.infos[id] = info
        }
    }

    func loadThumbnail(_ file: CatalogFile) {
        guard thumbnails[file.id] == nil, thumbnailRequests.insert(file.id).inserted else { return }
        let url = file.url, id = file.id
        Task { [weak self] in
            let image = await ThumbnailService.image(for: url)
            guard let self else { return }
            if let image { thumbnails[id] = image }
            thumbnailRequests.remove(id)
        }
    }

    /// Dados do arquivo já com a mesa escolhida (quando há várias).
    func data(for file: CatalogFile) -> ImportedModelData? {
        guard case .loaded(let data)? = infos[file.id] else { return nil }
        guard data.plates.count > 1 else { return data }
        let wanted = plateChoice[file.id] ?? data.plates[0].index
        return data.selecting(data.plates.first { $0.index == wanted } ?? data.plates[0])
    }

    /// Peça com os dados do arquivo; nil se faltar peso ou tempo (sem eles não há preço).
    static func job(from data: ImportedModelData, base: PrintJob) -> PrintJob? {
        guard let weight = data.weightGrams, let seconds = data.durationSeconds, seconds > 0 else { return nil }
        var job = base
        job.name = data.name
        job.partWeight = weight
        let totalMinutes = seconds / 60
        job.printHours = floor(totalMinutes / 60)
        job.printMinutes = totalMinutes.truncatingRemainder(dividingBy: 60)
        return job
    }

    func job(for file: CatalogFile) -> PrintJob? {
        data(for: file).flatMap { Self.job(from: $0, base: app.calculator.job) }
    }

    // MARK: - Ações

    /// Abre o modelo na aba Calcular com os parâmetros fixos do usuário.
    func openInCalculator(_ file: CatalogFile) {
        guard let data = data(for: file) else { return }
        app.calculator.load(app.calculator.job)
        app.calculator.applyImportedModel(data)
        app.selectedTab = AppTab.calculate.rawValue
    }

    func saveToHistory(_ file: CatalogFile) {
        guard let job = job(for: file) else { return }
        app.savePart(QuoteRecord(job: job, settings: app.settings,
                                 result: CostCalculator.calculate(settings: app.settings, job: job)))
        message = "Peça salva no seu histórico ✔"
    }

    func upload(_ urls: [URL]) {
        guard let folderURL else { return }
        let result = CatalogUpload.upload(urls, to: folderURL)
        refresh()
        var parts: [String] = []
        if !result.sent.isEmpty {
            parts.append(result.sent.count == 1 ? "1 arquivo enviado ao catálogo ✔" : "\(result.sent.count) arquivos enviados ao catálogo ✔")
        }
        if !result.failures.isEmpty { parts.append("Falhou: " + result.failures.joined(separator: "; ")) }
        message = parts.joined(separator: " ")
    }

    /// Apaga o arquivo (no iCloud Drive vai para "Apagados recentemente"). Some para todos que usam a pasta.
    func delete(_ file: CatalogFile) {
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: file.url, options: .forDeleting, error: &coordinationError) { url in
            do { try FileManager.default.removeItem(at: url) } catch { failure = error }
        }
        if let error = failure ?? coordinationError {
            message = "Não foi possível excluir \"\(file.name)\": \(error.localizedDescription)"
        } else {
            message = "\"\(file.url.lastPathComponent)\" excluído ✔"
        }
        infos[file.id] = nil
        thumbnails[file.id] = nil
        let kept = message
        refresh()
        if let kept { message = [kept, message].compactMap { $0 }.joined(separator: " ") }
    }

    /// Cópia temporária do arquivo, para Compartilhar/abrir no fatiador sem mexer no catálogo.
    func temporaryCopy(of file: CatalogFile) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appending(path: "Calc3D-Fatiador/\(UUID().uuidString)", directoryHint: .isDirectory)
        let copy = dir.appending(path: file.url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file.url, to: copy)
            return copy
        } catch {
            message = "Não foi possível preparar \"\(file.name)\": \(error.localizedDescription)"
            return nil
        }
    }
}
