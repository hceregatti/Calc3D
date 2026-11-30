import Foundation

/// Subpastas de registros dentro de `Calc3D-Sync/`.
public enum SyncKind: String, Sendable, CaseIterable {
    case parts, quotes, filaments, images

    /// Tipos cujos arquivos são `SyncEnvelope` em JSON (`images` guarda bytes brutos).
    public static let envelopeKinds: [SyncKind] = [.parts, .quotes, .filaments]
}

/// Por que um arquivo da pasta não foi lido.
public enum SkipReason: Error, Equatable, Sendable {
    /// JSON truncado/inválido (ex.: a nuvem ainda está gravando). O arquivo não é tocado.
    case corrupt
    /// Ainda não baixado do iCloud (placeholder `.nome.icloud` ou status != current).
    case notDownloaded
    /// Qualquer outra falha (nome inesperado, erro de E/S...).
    case unreadable(String)
}

public struct SkippedFile: Equatable, Sendable {
    public var url: URL
    public var reason: SkipReason
    public init(url: URL, reason: SkipReason) {
        self.url = url
        self.reason = reason
    }
}

public enum SyncFolderError: Error, Equatable, Sendable {
    case rootMissing(URL)
    case rootNotWritable(URL)
    case cannotCreate(URL, String)
    case invalidName(String)
    case notEnvelopeKind(SyncKind)
    case writeFailed(URL, String)
    /// O destino existe só como placeholder do iCloud (ainda não baixado): gravar criaria uma
    /// cópia paralela e perderia o conteúdo remoto. O download foi iniciado; tente depois.
    case targetNotDownloaded(String)
}

/// Resultado de `readImage`: ausente, não baixada e ilegível nunca se confundem.
public enum ImageReadResult: Equatable, Sendable {
    case data(Data)
    case missing
    case notDownloaded
    case unreadable(String)
}

/// Acesso seguro à pasta `Calc3D-Sync/` dentro da pasta compartilhada escolhida.
///
/// Layout: `parts|quotes|filaments/<uuid>.json` (um `SyncEnvelope` por arquivo),
/// `images/<uuid>.img`, `settings.json` e `company.json` (`FieldDocument`).
///
/// O chamador é dono do acesso security-scoped (iOS): a pasta passada ao `init` já deve estar acessível.
///
/// Thread-safety: a única propriedade é o `let root`, então a classe é `Sendable` sem
/// `@unchecked`. Todo acesso passa por `NSFileCoordinator`, que serializa leituras/gravações
/// concorrentes (inclusive de outros processos e do daemon do iCloud). Gravações usam arquivo
/// temporário na mesma pasta + `replaceItemAt` (troca atômica no mesmo volume; um leitor nunca
/// vê arquivo pela metade, e falha no meio deixa o arquivo antigo intacto), escolhido em vez de
/// `Data.write(.atomic)` por permitir limpar o temporário e relatar o erro com precisão.
public final class SyncFolder: Sendable {
    public static let folderName = "Calc3D-Sync"
    /// A pasta `Calc3D-Sync/` em si.
    public let root: URL

    public init(root parent: URL) throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
            throw SyncFolderError.rootMissing(parent)
        }
        guard fm.isWritableFile(atPath: parent.path) else {
            throw SyncFolderError.rootNotWritable(parent)
        }
        let base = parent.appendingPathComponent(Self.folderName, isDirectory: true)
        var dirs = [base]
        for k in SyncKind.allCases { dirs.append(base.appendingPathComponent(k.rawValue, isDirectory: true)) }
        for dir in dirs {
            var failure: Error?
            var coordError: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: dir, options: [], error: &coordError) { url in
                do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
                catch { failure = error }
            }
            if let e = failure ?? coordError {
                throw SyncFolderError.cannotCreate(dir, e.localizedDescription)
            }
        }
        self.root = base
    }

    // MARK: - Envelopes

    private func directory(_ kind: SyncKind) -> URL {
        root.appendingPathComponent(kind.rawValue, isDirectory: true)
    }

    private func recordURL(_ kind: SyncKind, _ id: UUID) -> URL {
        directory(kind).appendingPathComponent("\(id.uuidString).json")
    }

    public func readEnvelopes<P: Codable & Equatable & Sendable>(
        _ kind: SyncKind, as: P.Type
    ) -> (items: [SyncEnvelope<P>], skipped: [SkippedFile]) {
        var items: [SyncEnvelope<P>] = []
        var skipped: [SkippedFile] = []
        guard SyncKind.envelopeKinds.contains(kind) else {
            return ([], [SkippedFile(url: directory(kind), reason: .unreadable("tipo sem envelopes"))])
        }
        let (entries, listSkips) = listFiles(kind, ext: "json")
        skipped += listSkips
        for url in entries {
            switch readData(url) {
            case .failure(let reason): skipped.append(SkippedFile(url: url, reason: reason))
            case .success(nil): continue  // sumiu entre a listagem e a leitura
            case .success(let data?):
                do {
                    let e = try JSONDecoder().decode(SyncEnvelope<P>.self, from: data)
                    if UUID(uuidString: url.deletingPathExtension().lastPathComponent) != e.id {
                        skipped.append(SkippedFile(url: url, reason: .unreadable("id diferente do nome")))
                    } else { items.append(e) }
                } catch { skipped.append(SkippedFile(url: url, reason: .corrupt)) }
            }
        }
        return (items, skipped)
    }

    public func write<P: Codable & Equatable & Sendable>(_ e: SyncEnvelope<P>, kind: SyncKind) throws {
        guard SyncKind.envelopeKinds.contains(kind) else { throw SyncFolderError.notEnvelopeKind(kind) }
        try atomicWrite(try Self.encode(e), to: recordURL(kind, e.id))
    }

    // MARK: - FieldDocument

    /// `document == nil && skipped == nil` ⇒ o arquivo ainda não existe.
    public func readFields(_ name: String) -> (document: FieldDocument?, skipped: SkippedFile?) {
        let url = root.appendingPathComponent("\(name).json")
        guard Self.isValidFieldName(name) else {
            return (nil, SkippedFile(url: url, reason: .unreadable("nome inválido")))
        }
        switch readData(url) {
        case .failure(let reason): return (nil, SkippedFile(url: url, reason: reason))
        case .success(nil): return (nil, nil)
        case .success(let data?):
            do { return (try JSONDecoder().decode(FieldDocument.self, from: data), nil) }
            catch { return (nil, SkippedFile(url: url, reason: .corrupt)) }
        }
    }

    public func writeFields(_ doc: FieldDocument, name: String) throws {
        guard Self.isValidFieldName(name) else { throw SyncFolderError.invalidName(name) }
        try atomicWrite(try Self.encode(doc), to: root.appendingPathComponent("\(name).json"))
    }

    private static func isValidFieldName(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    // MARK: - Imagens (imutáveis: o nome é o UUID)

    private func imageURL(_ id: UUID) -> URL {
        directory(.images).appendingPathComponent("\(id.uuidString).img")
    }

    public func readImage(_ id: UUID) -> ImageReadResult {
        switch readData(imageURL(id)) {
        case .success(let d?): return .data(d)
        case .success(nil): return .missing
        case .failure(.notDownloaded): return .notDownloaded
        case .failure(.corrupt): return .unreadable("corrompido")
        case .failure(.unreadable(let m)): return .unreadable(m)
        }
    }

    /// Falha com `targetNotDownloaded` se a imagem existe só como placeholder do iCloud.
    public func writeImage(_ data: Data, id: UUID) throws {
        let url = imageURL(id)
        if FileManager.default.fileExists(atPath: url.path) { return }
        try atomicWrite(data, to: url)
    }

    /// `ids`: imagens presentes. Placeholders não baixados vão em `skipped` (`.notDownloaded`,
    /// com o nome real): quem chama nunca deve tratá-los como ausentes.
    public func imageIDs() -> (ids: Set<UUID>, skipped: [SkippedFile]) {
        let (files, skipped) = listFiles(.images, ext: "img")
        let ids = Set(files.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
        return (ids, skipped)
    }

    // MARK: - Lápides

    private struct Header: Decodable { var stamp: SyncStamp }

    /// Remove só lápides com `stamp.updatedAt < olderThan`; nunca registros vivos.
    /// Falhas por arquivo vão em `skipped`.
    @discardableResult
    public func purgeTombstones(
        olderThan: Date, kinds: [SyncKind] = SyncKind.envelopeKinds
    ) -> (deleted: Int, skipped: [SkippedFile]) {
        purgeTombstones(olderThan: olderThan, kinds: kinds, beforeDelete: nil)
    }

    /// Lápide ainda elegível? Reavaliada dentro da seção coordenada de exclusão.
    static func isPurgeable(_ data: Data, olderThan: Date) -> Bool {
        guard let h = try? JSONDecoder().decode(Header.self, from: data) else { return false }
        return h.stamp.deleted && h.stamp.updatedAt < olderThan
    }

    /// `beforeDelete` existe só para testes: roda entre a decisão e a exclusão coordenada.
    func purgeTombstones(
        olderThan: Date, kinds: [SyncKind], beforeDelete: ((URL) -> Void)?
    ) -> (deleted: Int, skipped: [SkippedFile]) {
        var deleted = 0
        var skipped: [SkippedFile] = []
        for kind in kinds where SyncKind.envelopeKinds.contains(kind) {
            let (files, listSkips) = listFiles(kind, ext: "json")
            skipped += listSkips
            for url in files {
                switch readData(url) {
                case .failure(let r): skipped.append(SkippedFile(url: url, reason: r))
                case .success(nil): continue
                case .success(let data?):
                    guard let h = try? JSONDecoder().decode(Header.self, from: data) else {
                        skipped.append(SkippedFile(url: url, reason: .corrupt)); continue
                    }
                    guard h.stamp.deleted, h.stamp.updatedAt < olderThan else { continue }
                    beforeDelete?(url)
                    var removed = false
                    var failure: Error?
                    var coordError: NSError?
                    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &coordError) { u in
                        do {
                            // Reavalia com o conteúdo atual: o arquivo pode ter virado registro vivo.
                            guard let now = try? Data(contentsOf: u), Self.isPurgeable(now, olderThan: olderThan) else { return }
                            try FileManager.default.removeItem(at: u)
                            removed = true
                        } catch { failure = error }
                    }
                    if let e = failure ?? coordError {
                        skipped.append(SkippedFile(url: url, reason: .unreadable(e.localizedDescription)))
                    } else if removed { deleted += 1 }
                }
            }
        }
        return (deleted, skipped)
    }

    // MARK: - Listagem e placeholders

    /// Nome real de um placeholder do iCloud (`.abc.json.icloud` → `abc.json`), ou `nil`.
    static func icloudPlaceholderName(_ filename: String) -> String? {
        let suffix = ".icloud"
        guard filename.hasPrefix("."), filename.hasSuffix(suffix), filename.count > suffix.count + 1 else { return nil }
        let real = String(filename.dropFirst().dropLast(suffix.count))
        guard real.hasSuffix(".json") || real.hasSuffix(".img") else { return nil }
        return real
    }

    private func listFiles(_ kind: SyncKind, ext: String) -> (files: [URL], skipped: [SkippedFile]) {
        let dir = directory(kind)
        var files: [URL] = []
        var skipped: [SkippedFile] = []
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: dir.path) }
        catch {
            return ([], [SkippedFile(url: dir, reason: .unreadable(error.localizedDescription))])
        }
        for filename in names.sorted() {
            if let real = Self.icloudPlaceholderName(filename) {
                // Se o arquivo real já existe, ele é listado por si; o placeholder é só resíduo.
                if names.contains(real) { continue }
                let realURL = dir.appendingPathComponent(real)
                try? FileManager.default.startDownloadingUbiquitousItem(at: realURL)
                skipped.append(SkippedFile(url: realURL, reason: .notDownloaded))
                continue
            }
            guard filename.hasSuffix("." + ext) else { continue }  // .DS_Store, temporários, outros
            let url = dir.appendingPathComponent(filename)
            let stem = String(filename.dropLast(ext.count + 1))
            guard UUID(uuidString: stem) != nil else {
                skipped.append(SkippedFile(url: url, reason: .unreadable("nome inesperado")))
                continue
            }
            files.append(url)
        }
        return (files, skipped)
    }

    // MARK: - E/S coordenada

    /// `.success(nil)` = o arquivo não existe.
    private func readData(_ url: URL) -> Result<Data?, SkipReason> {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
                return .failure(.notDownloaded)
            }
            return .success(nil)
        }
        if let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
           status != .current {
            try? fm.startDownloadingUbiquitousItem(at: url)
            return .failure(.notDownloaded)
        }
        var result: Result<Data?, SkipReason> = .success(nil)
        var coordError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            do { result = .success(try Data(contentsOf: u)) }
            catch let e as NSError where e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError {
                result = .success(nil)
            } catch { result = .failure(.unreadable(error.localizedDescription)) }
        }
        if let coordError { return .failure(.unreadable(coordError.localizedDescription)) }
        return result
    }

    private func atomicWrite(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        var evicted = fm.fileExists(atPath: placeholder.path) && !fm.fileExists(atPath: url.path)
        if !evicted, let st = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus, st != .current {
            evicted = true
        }
        if evicted {
            try? fm.startDownloadingUbiquitousItem(at: url)
            throw SyncFolderError.targetNotDownloaded(url.lastPathComponent)
        }
        var failure: Error?
        var coordError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { dest in
            let fm = FileManager.default
            // Nome sem extensão `.json`/`.img`: leitores o ignoram.
            let tmp = dest.deletingLastPathComponent().appendingPathComponent(".tmp-\(UUID().uuidString)")
            do {
                try data.write(to: tmp)
                if fm.fileExists(atPath: dest.path) {
                    _ = try fm.replaceItemAt(dest, withItemAt: tmp)
                } else {
                    try fm.moveItem(at: tmp, to: dest)
                }
            } catch {
                try? fm.removeItem(at: tmp)
                failure = error
            }
        }
        if let e = failure ?? coordError { throw SyncFolderError.writeFailed(url, e.localizedDescription) }
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(value)
    }
}
