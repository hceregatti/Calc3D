import AppKit
import Calc3DShared
import Foundation

/// Liga o app do Mac ao `SyncEngine`: guarda a pasta e os metadados, sincroniza em segundo plano
/// e grava o resultado de volta nas stores do `CalculatorViewModel`.
@MainActor
@Observable
final class MacSyncController {
    /// Exclusão em massa barrada pelo motor, aguardando a decisão do usuário.
    struct PendingMassDeletion {
        let report: SyncReport
        let snapshot: LocalData
        let metadata: SyncMetadata
        let kinds: [String]
        let count: Int
    }

    static let enabledKey = "calc3d.sync.enabled"
    static let folderKey = "calc3d.sync.folder"

    private(set) var status: SyncStatus
    private(set) var warnings: [SyncWarning] = []
    private(set) var pendingMassDeletion: PendingMassDeletion?

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                Task { await syncNow() }
            } else {
                debounce?.cancel()
                status = .off
            }
        }
    }

    /// Pasta PAI de `Calc3D-Sync/`. Padrão: a pasta do Catálogo, se houver.
    private(set) var folderURL: URL?

    @ObservationIgnored private let model: CalculatorViewModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var needsAnotherRun = false

    init(model: CalculatorViewModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
        let path = defaults.string(forKey: Self.folderKey) ?? model.catalogFolderPath
        folderURL = path.map { URL(fileURLWithPath: $0, isDirectory: true) }
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        status = .off
        if isEnabled, folderURL != nil {
            status = metadata.lastSync.map { .ok($0) } ?? .off
        }
        model.onLocalDataChange = { [weak self] in self?.scheduleSync() }
    }

    // MARK: - Pasta

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Escolher a pasta de sincronização"
        panel.message = "Use a mesma pasta do iCloud Drive nos dois aparelhos. O app cria a pasta “\(SyncFolder.folderName)” dentro dela."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Usar esta pasta"
        if let folderURL { panel.directoryURL = folderURL }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folderURL = url
        defaults.set(url.path, forKey: Self.folderKey)
        if isEnabled { Task { await syncNow() } }
    }

    // MARK: - Metadados

    private var metadata: SyncMetadata {
        get {
            if let data = defaults.data(forKey: SyncMetadata.storageKey),
               let meta = try? JSONDecoder().decode(SyncMetadata.self, from: data) { return meta }
            return SyncMetadata()
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: SyncMetadata.storageKey) }
        }
    }

    private var backupDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "Calc3D/Backups", directoryHint: .isDirectory)
    }

    // MARK: - Sincronização

    /// Agenda uma sincronização 2 s depois da última gravação.
    func scheduleSync() {
        guard isEnabled, folderURL != nil else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard isEnabled else { return }
        guard let folderURL else {
            status = .failed("Escolha a pasta de sincronização.")
            return
        }
        if isRunning { needsAnotherRun = true; return }
        isRunning = true
        defer { isRunning = false }
        status = .syncing
        repeat {
            needsAnotherRun = false
            await run(parent: folderURL, allowMassDeletion: false, reuse: nil)
        } while needsAnotherRun && isEnabled
    }

    /// Uma passada: até 3 tentativas, descartando o resultado se os dados locais mudaram no meio.
    private func run(parent: URL, allowMassDeletion: Bool, reuse: (snapshot: LocalData, metadata: SyncMetadata)?) async {
        let fixed = reuse
        for _ in 0..<3 {
            let snapshot = fixed?.snapshot ?? model.syncLocalData
            let previous = fixed?.metadata ?? metadata
            let images = model.imageStore.files
            let backups = backupDirectory
            let result: Result<SyncReport, Error> = await Task.detached(priority: .utility) {
                do {
                    let folder = try SyncFolder(root: parent)
                    let engine = SyncEngine(folder: folder, images: images)
                    return .success(try engine.sync(local: snapshot, metadata: previous, backupDirectory: backups,
                                                    allowMassDeletion: allowMassDeletion))
                } catch { return .failure(error) }
            }.value

            let report: SyncReport
            switch result {
            case .failure(let error):
                status = .failed(Self.describe(error))
                return
            case .success(let r): report = r
            }

            // Dados mudaram durante a sincronização: descarta o relatório e refaz com os
            // metadados ANTERIORES (contrato do motor). Numa confirmação (dados fixos) não há
            // como reaproveitar a decisão: volta ao fluxo normal.
            guard model.syncLocalData == snapshot else {
                if fixed != nil { pendingMassDeletion = nil; scheduleSync(); return }
                continue
            }

            let suspects = report.warnings.compactMap { w -> (String, Int)? in
                if case .massDeletionSuspected(let kind, let count) = w { return (kind, count) }
                return nil
            }
            if !suspects.isEmpty, !allowMassDeletion {
                // Não grava: pergunta ao usuário (confirmar = sincronizar de novo com permissão).
                pendingMassDeletion = PendingMassDeletion(
                    report: report, snapshot: snapshot, metadata: previous,
                    kinds: suspects.map(\.0), count: suspects.reduce(0) { $0 + $1.1 })
                warnings = report.warnings
                status = .failed("Aguardando confirmação de exclusão em massa.")
                return
            }
            commit(report)
            return
        }
        // Os dados continuaram mudando: tenta de novo em instantes.
        status = .syncing
        scheduleSync()
    }

    /// Grava os dados ANTES dos metadados (contrato do motor).
    private func commit(_ report: SyncReport) {
        model.applySyncedData(report.data)
        metadata = report.metadata
        warnings = report.warnings
        pendingMassDeletion = nil
        status = .ok(report.metadata.lastSync ?? Date())
    }

    /// O usuário confirmou: refaz a sincronização com os MESMOS dados e metadados de antes.
    func confirmMassDeletion() async {
        guard let pending = pendingMassDeletion, let folderURL, !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        status = .syncing
        await run(parent: folderURL, allowMassDeletion: true, reuse: (pending.snapshot, pending.metadata))
    }

    /// O usuário não confirmou: os registros voltam da pasta.
    func keepRecords() {
        guard let pending = pendingMassDeletion else { return }
        if model.syncLocalData == pending.snapshot {
            commit(pending.report)
        } else {
            pendingMassDeletion = nil
            Task { await syncNow() }
        }
    }

    private static func describe(_ error: Error) -> String {
        if case SyncEngineError.backupFailed(let why) = error {
            return "Não foi possível gravar o backup antes da primeira sincronização (\(why)). Nada foi sincronizado."
        }
        if case SyncFolderError.rootMissing = error { return "A pasta de sincronização não existe mais. Escolha outra." }
        if case SyncFolderError.rootNotWritable = error { return "Sem permissão para gravar na pasta de sincronização." }
        return error.localizedDescription
    }
}
