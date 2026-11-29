import Calc3DShared
import Foundation
import Observation

/// Liga o app iPhone ao `SyncEngine`: lembra a pasta (bookmark) e os metadados só neste aparelho,
/// sincroniza em segundo plano e grava o resultado de volta no `AppModel`.
@MainActor
@Observable
final class SyncController {
    /// Exclusão em massa barrada pelo motor, aguardando a decisão do usuário.
    struct PendingMassDeletion {
        let report: SyncReport
        let snapshot: LocalData
        let metadata: SyncMetadata
        let kinds: [String]
        let count: Int
    }

    static let enabledKey = "calc3d.sync.enabled"

    private(set) var status: SyncStatus = .off
    private(set) var warnings: [SyncWarning] = []
    private(set) var pendingMassDeletion: PendingMassDeletion?
    private(set) var folderName: String?
    /// Sincronizações concluídas (sucesso ou falha): usado para conferir o debounce.
    private(set) var completedRuns = 0
    private(set) var isEnabled: Bool

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let access: FolderAccess
    @ObservationIgnored private let debounceInterval: Duration
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var needsAnotherRun = false

    init(app: AppModel, defaults: UserDefaults = .standard,
         access: FolderAccess = FolderAccess(key: "calc3d.sync.bookmark"), debounce: Duration = .seconds(2)) {
        self.app = app
        self.defaults = defaults
        self.access = access
        self.debounceInterval = debounce
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        if isEnabled { status = metadata.lastSync.map { .ok($0) } ?? .off }
        app.onLocalDataChange = { [weak self] in self?.scheduleSync() }
    }

    // MARK: - Ligar e desligar

    /// Liga a sincronização na pasta escolhida (a PAI de `Calc3D-Sync/`) e faz a primeira rodada.
    func enable(folder: URL) {
        do {
            try access.save(folder)
        } catch {
            status = .failed("Não foi possível guardar a pasta: \(error.localizedDescription)")
            return
        }
        folderName = folder.lastPathComponent
        isEnabled = true
        defaults.set(true, forKey: Self.enabledKey)
        Task { await syncNow() }
    }

    /// Mostra o seletor de pastas e liga a sincronização nela.
    func chooseFolderAndEnable() async {
        guard let url = await access.choose() else { return }
        enable(folder: url)
    }

    func disable() {
        debounceTask?.cancel()
        isEnabled = false
        defaults.set(false, forKey: Self.enabledKey)
        pendingMassDeletion = nil
        status = .off
    }

    // MARK: - Metadados (só neste aparelho)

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

    private var backupDirectory: URL { app.directory.appending(path: "Backups", directoryHint: .isDirectory) }

    // MARK: - Sincronização

    /// Agenda uma rodada depois de uma pausa nas gravações (várias gravações seguidas viram uma só).
    func scheduleSync() {
        guard isEnabled else { return }
        debounceTask?.cancel()
        let interval = debounceInterval
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        guard isEnabled else { return }
        if isRunning { needsAnotherRun = true; return }
        guard let folder = access.resolve() else {
            status = .failed("A pasta de sincronização expirou ou não está disponível. Escolha-a de novo.")
            completedRuns += 1
            return
        }
        folderName = folder.lastPathComponent
        isRunning = true
        defer { isRunning = false }
        status = .syncing
        repeat {
            needsAnotherRun = false
            await run(parent: folder, allowMassDeletion: false, reuse: nil)
        } while needsAnotherRun && isEnabled
    }

    /// Uma passada: até 3 tentativas, descartando o resultado se os dados locais mudaram no meio.
    private func run(parent: URL, allowMassDeletion: Bool, reuse: (snapshot: LocalData, metadata: SyncMetadata)?) async {
        for _ in 0..<3 {
            let snapshot = reuse?.snapshot ?? app.syncLocalData
            let previous = reuse?.metadata ?? metadata
            let images = app.images.files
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
                completedRuns += 1
                return
            case .success(let r): report = r
            }

            // Dados mudaram durante a rodada: descarta o relatório e refaz com os metadados
            // ANTERIORES (contrato do motor). Numa confirmação, volta ao fluxo normal.
            guard app.syncLocalData == snapshot else {
                if reuse != nil { pendingMassDeletion = nil; scheduleSync(); return }
                continue
            }

            let suspects = report.warnings.compactMap { w -> (String, Int)? in
                if case .massDeletionSuspected(let kind, let count) = w { return (kind, count) }
                return nil
            }
            if !suspects.isEmpty, !allowMassDeletion {
                pendingMassDeletion = PendingMassDeletion(
                    report: report, snapshot: snapshot, metadata: previous,
                    kinds: suspects.map(\.0), count: suspects.reduce(0) { $0 + $1.1 })
                warnings = report.warnings
                status = .failed("Aguardando confirmação de exclusão em massa.")
                completedRuns += 1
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
        app.applySyncedData(report.data)
        metadata = report.metadata
        warnings = report.warnings
        pendingMassDeletion = nil
        status = .ok(report.metadata.lastSync ?? Date())
        completedRuns += 1
    }

    /// O usuário confirmou: refaz com os MESMOS dados e metadados de antes, permitindo as exclusões.
    func confirmMassDeletion() async {
        guard let pending = pendingMassDeletion, let folder = access.resolve(), !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        status = .syncing
        await run(parent: folder, allowMassDeletion: true, reuse: (pending.snapshot, pending.metadata))
    }

    /// O usuário não confirmou: os registros voltam da pasta.
    func keepRecords() {
        guard let pending = pendingMassDeletion else { return }
        if app.syncLocalData == pending.snapshot {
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
