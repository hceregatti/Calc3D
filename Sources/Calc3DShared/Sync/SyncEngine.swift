import Calc3DCore
import CryptoKit
import Foundation

/// Sincroniza os dados de um aparelho com a pasta `Calc3D-Sync/`.
///
/// ## Uso e threads
/// `sync` é síncrono e faz E/S coordenada (pode bloquear esperando o iCloud): chame fora da
/// main thread. A classe é `Sendable` sem estado mutável (só `let`); duas chamadas simultâneas
/// sobre a mesma pasta são seguras para os arquivos (o `NSFileCoordinator` serializa), mas o
/// chamador deve serializar as sincronizações de um mesmo aparelho.
///
/// ## Contrato do chamador (dados e metadados andam juntos)
/// `report.data` e `report.metadata` formam um par: os metadados dizem quais registros este
/// aparelho já conhece, e um id conhecido ausente dos dados é lido como EXCLUSÃO local.
/// 1. Grave `report.data` nas stores ANTES de gravar `report.metadata`. Se o app morrer entre os
///    dois, os metadados antigos com os dados novos só fazem registros parecerem novos (seguro);
///    o contrário faria registros adotados parecerem excluídos.
/// 2. Se os dados locais mudaram durante a sincronização e o relatório for descartado, sincronize
///    de novo com os metadados ANTERIORES (os que foram passados a esta chamada) e os dados
///    atuais. Nunca combine `report.metadata` com dados que não incluem `report.data`: os
///    registros adotados nesta rodada virariam lápides. (Uma rede de segurança,
///    `massDeletionSuspected`, barra os casos grandes, mas não os pequenos.)
///
/// ## Regras (por tipo de registro: `parts`, `quotes`, `filaments`)
/// - Envelope local: com `RecordMeta` e mesmo hash ⇒ carimbo do metadado (sem churn); hash
///   diferente ⇒ edição local, carimbo `max(agora, carimbo anterior + 1 ms)` (uma edição sempre
///   vence a versão em que se baseou, mesmo com relógio atrasado); sem `RecordMeta` ⇒ `legacy`
///   com `updatedAt` = agora (na primeira sincronização, a data dela). Se o remoto tem o mesmo
///   conteúdo de um registro `legacy`, o envelope remoto é adotado (nada a regravar).
/// - Distinção de três casos para um id:
///   1. **nunca visto**: ausente dos dados e do metadado, presente na pasta ⇒ adotado;
///   2. **excluído aqui**: no metadado (mesmo `kind`), ausente dos dados ⇒ lápide com carimbo
///      novo (ou a lápide já conhecida, sem churn);
///   3. **excluído no outro aparelho**: só uma lápide remota (`deleted: true`) que vence a
///      mesclagem remove o registro local. Arquivo ausente na pasta NUNCA é exclusão: o
///      registro local é republicado.
/// - Arquivos pulados pela pasta cujo nome é um UUID (corrompido, não baixado, ilegível)
///   "seguram" aquele id: não entra na mesclagem, o local fica intacto, nada é gravado por cima
///   e nenhuma lápide é criada; vira aviso e tenta de novo na próxima vez. Outros arquivos
///   pulados (ex.: cópia de conflito `"<uuid> 2.json"`) só viram aviso.
/// - Mesclagem por `SyncMerge.merge` (última edição vence; conflito da primeira vez mantém os
///   dois, com a cópia ganhando " (cópia)" no nome). Ids alterados do lado remoto são gravados;
///   falha de gravação vira aviso e o restante continua.
/// - Parâmetros e empresa: `FieldDocument` campo a campo. Na primeira vez, campos ainda com o
///   valor padrão do tipo recebem carimbo `distantPast`, para que um aparelho novo nunca
///   sobrescreva valores reais com padrões.
/// - Conflito "manter os dois": o envelope local legacy com conteúdo diferente do remoto recebe
///   carimbo estritamente mais novo que o remoto, para a resolução não depender dos relógios.
/// - Imagens: união das duas pastas, nas duas direções; nunca apaga.
/// - Lápides com mais de `tombstoneRetention` são removidas da pasta e do metadado.
/// - Exclusão em massa: se num tipo as novas lápides forem >= 5 e mais da metade dos registros
///   conhecidos, ou todos quando há >= 3 conhecidos, nenhuma é criada (aviso
///   `massDeletionSuspected`; os registros voltam da pasta em `report.data`). Fluxo de
///   confirmação: NÃO grave esse relatório (gravá-lo restaura os registros e encerra o pedido);
///   pergunte ao usuário e, se confirmar, chame `sync` de novo com os MESMOS dados locais de
///   antes (sem os registros) e os MESMOS metadados anteriores, com `allowMassDeletion: true`.
///   Se não confirmar, grave o primeiro relatório normalmente (os registros voltam).
/// - Parâmetros/empresa sem histórico neste aparelho (`previous == nil`): o remoto vence os campos
///   em conflito; campos só locais e iguais ao remoto ficam. Se algum valor local real for
///   descartado, antes grava `backup-<data>-fields.json` (aviso `firstMergeBackup`; reaproveita o
///   backup da primeira vez se foi gravado nesta mesma chamada); se o backup falhar, aquela
///   mesclagem é abortada com aviso. Se o arquivo remoto foi pulado, nada é gravado, o histórico
///   continua vazio e uma foto do documento local vira o baseline (`settingsBaseline`/
///   `companyBaseline`, só no primeiro pulo): na primeira mesclagem real, campos diferentes do
///   baseline são edições feitas depois do pulo e concorrem com carimbo `now`.
/// - Antes da primeira sincronização (`lastSync == nil`) grava `backup-<data>.json` com os
///   dados locais; se falhar, lança `SyncEngineError.backupFailed` sem tocar na pasta.
public final class SyncEngine: Sendable {
    public static let tombstoneRetention: TimeInterval = 90 * 86_400
    public static let copySuffix = " (cópia)"

    public let folder: SyncFolder
    public let images: ImageFiles
    private let clock: @Sendable () -> Date
    /// Só para testes: roda imediatamente antes de gravar cada registro na pasta.
    private let beforeRecordWrite: (@Sendable (SyncKind, UUID) -> Void)?

    public convenience init(folder: SyncFolder, images: ImageFiles, clock: @escaping @Sendable () -> Date = Date.init) {
        self.init(folder: folder, images: images, clock: clock, beforeRecordWrite: nil)
    }

    init(folder: SyncFolder, images: ImageFiles, clock: @escaping @Sendable () -> Date,
         beforeRecordWrite: (@Sendable (SyncKind, UUID) -> Void)?) {
        self.folder = folder
        self.images = images
        self.clock = clock
        self.beforeRecordWrite = beforeRecordWrite
    }

    public func sync(
        local: LocalData, metadata: SyncMetadata, backupDirectory: URL, allowMassDeletion: Bool = false
    ) throws -> SyncReport {
        let now = clock()
        var warnings = Warnings()
        var fieldsBackup = FieldsBackup(local: local, directory: backupDirectory, url: nil)
        if metadata.lastSync == nil {
            let url = try writeBackup(local, to: backupDirectory, now: now)
            warnings.add(.firstSyncBackup(url))
            fieldsBackup.url = url  // já contém os valores locais: reaproveitado
        }

        var meta = metadata
        var data = local
        data.parts = syncRecords(.parts, local.parts, meta: &meta, now: now, allowMassDeletion: allowMassDeletion,
                                 warnings: &warnings, makeCopy: Self.copyPart, check: nil)
        data.proposals = syncRecords(.quotes, local.proposals, meta: &meta, now: now, allowMassDeletion: allowMassDeletion,
                                     warnings: &warnings, makeCopy: Self.copyProposal, check: Self.stockDivergence)
        data.filaments = syncRecords(.filaments, local.filaments, meta: &meta, now: now, allowMassDeletion: allowMassDeletion,
                                     warnings: &warnings, makeCopy: Self.copyFilament, check: nil)

        (data.settings, meta.settingsDocument, meta.settingsBaseline) = syncFields(
            "settings", local: local.settings, defaults: ShopSettings.defaults, previous: metadata.settingsDocument,
            baseline: metadata.settingsBaseline, clearable: FieldDocument.settingsClearableKeys, now: now,
            backup: &fieldsBackup, warnings: &warnings)
        (data.company, meta.companyDocument, meta.companyBaseline) = syncFields(
            "company", local: local.company, defaults: CompanyProfile.defaults, previous: metadata.companyDocument,
            baseline: metadata.companyBaseline, clearable: FieldDocument.companyClearableKeys, now: now,
            backup: &fieldsBackup, warnings: &warnings)

        let downloaded = syncImages(warnings: &warnings)

        let horizon = now.addingTimeInterval(-Self.tombstoneRetention)
        for s in folder.purgeTombstones(olderThan: horizon).skipped { warnings.add(skipWarning(s)) }
        meta.records = meta.records.filter { !($0.value.stamp.deleted && $0.value.stamp.updatedAt < horizon) }

        meta.lastSync = now
        return SyncReport(data: data, metadata: meta, downloadedImages: downloaded, warnings: warnings.items)
    }

    // MARK: - Registros

    private func syncRecords<P: Codable & Equatable & Sendable & Identifiable>(
        _ kind: SyncKind,
        _ localRecords: [P],
        meta: inout SyncMetadata,
        now: Date,
        allowMassDeletion: Bool,
        warnings: inout Warnings,
        makeCopy: (P, UUID) -> P?,
        check: ((SyncEnvelope<P>, SyncEnvelope<P>, RecordMeta?) -> Bool)?
    ) -> [P] where P.ID == UUID {
        let k = kind.rawValue
        let deviceID = meta.deviceID
        let oldRecords = meta.records
        func known(_ id: UUID) -> RecordMeta? {
            guard let m = oldRecords[id], m.kind == k else { return nil }
            return m
        }

        // 1. Remoto. Ids pulados (corrompidos/não baixados/ilegíveis) ficam fora de tudo.
        let (remoteItems, skipped) = folder.readEnvelopes(kind, as: P.self)
        var heldBack = Set<UUID>()
        for s in skipped {
            warnings.add(skipWarning(s))
            if let id = Self.uuidStem(s.url) { heldBack.insert(id) }
        }
        var remote: [SyncEnvelope<P>] = []
        for e in remoteItems where !heldBack.contains(e.id) {
            if let p = e.payload, p.id != e.id {
                warnings.add(.skippedFile("\(k)/\(e.id.uuidString).json (id do conteúdo diferente)"))
                heldBack.insert(e.id)
                continue
            }
            remote.append(e)
        }
        remote.removeAll { heldBack.contains($0.id) }
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // 2. Envelopes locais.
        var localEnvs: [SyncEnvelope<P>] = []
        var localIDs = Set<UUID>()
        var heldMeta: [UUID: RecordMeta] = [:]
        for r in localRecords {
            let id = r.id
            guard localIDs.insert(id).inserted else { continue }  // id duplicado: só o primeiro sincroniza
            let hash = SyncHash.payloadHash(r)
            var env: SyncEnvelope<P>
            if let m = known(id) {
                let stamp = (!m.stamp.deleted && m.payloadHash == hash)
                    ? m.stamp
                    : SyncStamp(updatedAt: Self.after(now, m.stamp.updatedAt), deviceID: deviceID, deleted: false)
                env = SyncEnvelope(id: id, stamp: stamp, legacy: false, payload: r)
            } else {
                env = SyncEnvelope(id: id, stamp: SyncStamp(updatedAt: now, deviceID: deviceID, deleted: false),
                                   legacy: true, payload: r)
                if let re = remoteByID[id] {
                    if re.payload == r {
                        env = re  // mesmo conteúdo: adota o carimbo
                    } else {
                        // Conflito "manter os dois": o envelope local precisa ser estritamente mais novo
                        // que o remoto, senão, com o relógio deste aparelho atrasado, a versão que fica
                        // com o UUID perderia (sem cópia) para a versão antiga do outro aparelho depois.
                        env.stamp.updatedAt = Self.after(now, re.stamp.updatedAt)
                    }
                }
            }
            if heldBack.contains(id) {
                // Guarda a hora da edição para a próxima vez, mas nunca cria metadado para um
                // registro que ainda não foi mesclado (ele precisa continuar `legacy`).
                if known(id) != nil { heldMeta[id] = RecordMeta(kind: k, stamp: env.stamp, payloadHash: hash) }
                continue
            }
            localEnvs.append(env)
        }

        // 3. Exclusões locais: no metadado deste tipo, ausentes dos dados.
        var newTombstones: [SyncEnvelope<P>] = []
        for (id, m) in oldRecords where m.kind == k && !localIDs.contains(id) {
            let stamp = m.stamp.deleted
                ? m.stamp
                : SyncStamp(updatedAt: Self.after(now, m.stamp.updatedAt), deviceID: deviceID, deleted: true)
            if heldBack.contains(id) {
                heldMeta[id] = RecordMeta(kind: k, stamp: stamp, payloadHash: "")
                continue
            }
            let env = SyncEnvelope<P>(id: id, stamp: stamp, legacy: false, payload: nil)
            if m.stamp.deleted { localEnvs.append(env) } else { newTombstones.append(env) }
        }
        // Rede de segurança: sumiço em massa (store que não carregou, chamador que guardou os
        // metadados de um relatório descartado) não vira lápide. Sem a lápide, a mesclagem traz
        // as versões da pasta de volta para os dados locais e os metadados ficam como estavam.
        let knownLive = oldRecords.values.filter { $0.kind == k && !$0.stamp.deleted }.count
        let count = newTombstones.count
        let suspicious = (count >= 5 && count * 2 > knownLive) || (knownLive >= 3 && count == knownLive)
        if suspicious && !allowMassDeletion {
            warnings.add(.massDeletionSuspected(kind: k, count: count))
        } else {
            localEnvs += newTombstones
        }

        if let check {
            for l in localEnvs {
                if let r = remoteByID[l.id], check(l, r, known(l.id)) { warnings.add(.possibleStockDivergence(l.id)) }
            }
        }

        // 4. Mesclagem. O id da cópia depende só do perdedor (e da tentativa).
        var attempts: [UUID: Int] = [:]
        let outcome = SyncMerge.merge(local: localEnvs, remote: remote) { loser in
            let n = attempts[loser.id, default: 0]
            attempts[loser.id] = n + 1
            let newID = Self.copyID(loser, attempt: n)
            guard let payload = loser.payload, let copied = makeCopy(payload, newID) else {
                return loser  // id já tomado: o merge desiste e conta em droppedCopyCollisions
            }
            var c = loser
            c.id = newID
            c.payload = copied
            return c
        }
        if outcome.droppedCopyCollisions > 0 { warnings.add(.droppedConflictCopies(outcome.droppedCopyCollisions)) }

        // 5. Grava o que mudou do lado remoto.
        var notDownloadedTargets = Set<UUID>()
        for env in outcome.merged where outcome.remoteChanged.contains(env.id) {
            do {
                beforeRecordWrite?(kind, env.id)
                try folder.write(env, kind: kind)
            } catch SyncFolderError.targetNotDownloaded(let name) {
                warnings.add(.skippedFile("\(k)/\(name) (ainda não baixado)"))
                notDownloadedTargets.insert(env.id)
            } catch {
                // O metadado ainda é atualizado (passo 6): a mesclagem já viu a versão remota e
                // resolveu o conflito, então o registro não é mais "nunca mesclado". Com o hash
                // igual ao metadado, a próxima sincronização reenvia o mesmo envelope.
                warnings.add(.writeFailed("\(k)/\(env.id.uuidString).json: \(error)"))
            }
        }

        // 6. Metadados.
        for env in outcome.merged {
            // Destino que apareceu como placeholder depois da leitura: tratado como "segurado".
            if notDownloadedTargets.contains(env.id), known(env.id) == nil { continue }
            meta.records[env.id] = RecordMeta(kind: k, stamp: env.stamp, payloadHash: SyncHash.payloadHash(env.payload))
        }
        for (id, m) in heldMeta { meta.records[id] = m }

        // 7. Dados locais: ordem local preservada; registros novos no início (por id).
        let mergedByID = Dictionary(outcome.merged.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [P] = outcome.merged.compactMap { localIDs.contains($0.id) ? nil : $0.payload }
        var seen = Set<UUID>()
        for r in localRecords {
            guard seen.insert(r.id).inserted, !heldBack.contains(r.id), let e = mergedByID[r.id] else {
                out.append(r)  // duplicado, segurado: intacto
                continue
            }
            if let p = e.payload { out.append(p) }  // lápide vencedora: removido
        }
        return out
    }

    /// Uma edição local vence a versão em que se baseou, mesmo com relógio atrasado.
    private static func after(_ now: Date, _ base: Date) -> Date {
        max(now, base.addingTimeInterval(0.001))
    }

    /// Ambos com baixa de estoque, baixas diferentes, editados em aparelhos diferentes e os dois
    /// lados mudaram desde o último estado comum (o `RecordMeta`; sem ele, ambos contam).
    private static func stockDivergence(
        _ l: SyncEnvelope<ProposalRecord>, _ r: SyncEnvelope<ProposalRecord>, _ m: RecordMeta?
    ) -> Bool {
        guard let lp = l.payload, let rp = r.payload,
              !lp.stockDeductions.isEmpty, !rp.stockDeductions.isEmpty,
              lp.stockDeductions != rp.stockDeductions,
              l.stamp.deviceID != r.stamp.deviceID
        else { return false }
        let localChanged = m.map { l.stamp != $0.stamp } ?? true
        let remoteChanged = m.map { r.stamp != $0.stamp } ?? true
        return localChanged && remoteChanged
    }

    // MARK: - Cópias de conflito

    /// UUID v5-like de SHA-256(id, aparelho, carimbo, hash do conteúdo do perdedor, tentativa):
    /// os dois aparelhos que resolvem o mesmo conflito geram a mesma cópia.
    static func copyID<P: Codable & Equatable & Sendable>(_ loser: SyncEnvelope<P>, attempt: Int) -> UUID {
        let key = "calc3d-copy|\(loser.id.uuidString)|\(loser.stamp.deviceID)|\(loser.stamp.updatedAt.timeIntervalSinceReferenceDate)|\(SyncHash.payloadHash(loser.payload))|\(attempt)"
        var b = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    private static func copyFilament(_ f: Filament, _ id: UUID) -> Filament? {
        var c = f
        c.id = id
        c.name += copySuffix
        return c
    }

    /// `id` é `let` (e há `private(set)`): reconstruído pelo JSON, preservando todos os campos.
    private static func copyPart(_ q: QuoteRecord, _ id: UUID) -> QuoteRecord? {
        rewrite(q) { obj in
            obj["id"] = .string(id.uuidString)
            if case .object(var job)? = obj["job"] {
                let name: String = if case .string(let s)? = job["name"] { s } else { "" }
                job["name"] = .string(name + copySuffix)
                obj["job"] = .object(job)
            }
        }
    }

    private static func copyProposal(_ p: ProposalRecord, _ id: UUID) -> ProposalRecord? {
        rewrite(p) { obj in
            obj["id"] = .string(id.uuidString)
            let title: String = if case .string(let s)? = obj["title"] { s } else { "" }
            obj["title"] = .string(title + copySuffix)
        }
    }

    private static func rewrite<P: Codable>(_ value: P, _ edit: (inout [String: JSONValue]) -> Void) -> P? {
        guard let data = try? JSONEncoder().encode(value),
              case .object(var obj)? = try? JSONDecoder().decode(JSONValue.self, from: data)
        else { return nil }
        edit(&obj)
        guard let out = try? JSONEncoder().encode(JSONValue.object(obj)) else { return nil }
        return try? JSONDecoder().decode(P.self, from: out)
    }

    // MARK: - Parâmetros e empresa (campo a campo)

    /// Backup dos dados locais antes de descartar valores locais na primeira mesclagem de campos.
    private struct FieldsBackup {
        let local: LocalData
        let directory: URL
        /// Backup já gravado nesta sincronização (o da primeira vez é reaproveitado).
        var url: URL?
    }

    private func ensureFieldsBackup(_ b: inout FieldsBackup, now: Date, warnings: inout Warnings) -> Bool {
        if b.url != nil { return true }
        do {
            let url = try writeBackup(b.local, to: b.directory, now: now, suffix: "-fields")
            b.url = url
            warnings.add(.firstMergeBackup(url))
            return true
        } catch {
            warnings.add(.writeFailed("backup antes da mesclagem de campos: \(error)"))
            return false
        }
    }

    /// Devolve (valor local, histórico `previous` a guardar, baseline a guardar).
    private func syncFields<T: Codable & Equatable>(
        _ name: String, local: T, defaults: T, previous: FieldDocument?, baseline: FieldDocument?,
        clearable: Set<String>, now: Date, backup: inout FieldsBackup, warnings: inout Warnings
    ) -> (T, FieldDocument?, FieldDocument?) {
        guard var localDoc = try? FieldDocument(local, previous: previous, now: now, clearableKeys: clearable) else {
            warnings.add(.writeFailed("\(name).json: não foi possível codificar"))
            return (local, previous, baseline)
        }
        /// Campos editados depois de uma primeira sincronização pulada (diferentes do baseline).
        var edited = Set<String>()
        if let previous {
            // Campo editado cuja versão anterior tem carimbo no futuro: a edição ainda vence.
            for (key, stamp) in localDoc.stamps {
                if let old = previous.stamps[key], stamp != old, old >= stamp {
                    localDoc.stamps[key] = old.addingTimeInterval(0.001)
                }
            }
        } else {
            if let defaultDoc = try? FieldDocument(defaults, previous: nil, now: now, clearableKeys: clearable) {
                // Primeira vez: valor padrão nunca vence um valor real de outro aparelho.
                for (key, value) in localDoc.values where defaultDoc.values[key] == value {
                    localDoc.stamps[key] = .distantPast
                }
            }
            if let baseline {
                for (key, value) in localDoc.values where baseline.values[key] != value {
                    edited.insert(key)
                    localDoc.stamps[key] = now
                }
                // Opcional limpo depois do pulo: a limpeza também é edição.
                for (key, value) in baseline.values
                where clearable.contains(key) && localDoc.values[key] == nil && value != .null {
                    edited.insert(key)
                    localDoc.values[key] = .null
                    localDoc.stamps[key] = now
                }
            }
        }

        let (remoteDoc, skipped) = folder.readFields(name)
        if let skipped {
            // Não grava por cima e não guarda `localDoc` como histórico: sem ter visto o remoto,
            // os carimbos locais da primeira vez venceriam valores mais novos depois. Sem
            // histórico, guarda (só uma vez) a foto do local para reconhecer edições futuras.
            warnings.add(skipWarning(skipped))
            var newBaseline = baseline
            if previous == nil, baseline == nil {
                newBaseline = try? FieldDocument(local, previous: nil, now: .distantPast, clearableKeys: clearable)
            }
            return (local, previous, newBaseline)
        }
        var discardsLocal = false
        if previous == nil, let remoteDoc {
            // Sem histórico neste aparelho (primeira vez ou metadados perdidos), o remoto vence
            // os campos em conflito, exceto edições feitas depois de um pulo (`edited`, carimbo
            // `now`, concorrem normalmente). Valores locais descartados vão para o backup.
            for (key, value) in localDoc.values {
                guard let remoteValue = remoteDoc.values[key] else { continue }  // só local: mantém
                let remoteStamp = remoteDoc.stamps[key] ?? .distantPast
                if remoteValue == value {
                    localDoc.stamps[key] = remoteStamp  // igual: adota o carimbo (nada a regravar)
                } else if edited.contains(key) {
                    continue
                } else if remoteStamp > .distantPast {
                    // Só conta como perda um valor local real (padrões já têm `distantPast`).
                    if (localDoc.stamps[key] ?? .distantPast) > .distantPast { discardsLocal = true }
                    localDoc.stamps[key] = .distantPast  // abaixo de qualquer carimbo remoto real
                }
                // Remoto com `distantPast` = padrão nunca editado lá: o valor local real vence.
            }
        }
        let merged = remoteDoc.map { FieldDocument.merge(localDoc, $0) } ?? localDoc
        guard let value = try? merged.decode(T.self) else {
            warnings.add(.skippedFile("\(name).json (conteúdo incompatível)"))
            return (local, previous, baseline)
        }
        if discardsLocal, !ensureFieldsBackup(&backup, now: now, warnings: &warnings) {
            return (local, previous, baseline)  // sem backup não descarta nada; tenta de novo depois
        }
        if merged != remoteDoc {
            do { try folder.writeFields(merged, name: name) }
            catch { warnings.add(.writeFailed("\(name).json: \(error)")) }
        }
        return (value, merged, nil)
    }

    // MARK: - Imagens

    private func syncImages(warnings: inout Warnings) -> Set<UUID> {
        let localIDs = images.allIDs()
        let (remoteIDs, skipped) = folder.imageIDs()
        var pending = Set<UUID>()
        for s in skipped {
            warnings.add(skipWarning(s))
            if let id = Self.uuidStem(s.url) { pending.insert(id) }
        }
        for id in localIDs.subtracting(remoteIDs).subtracting(pending).sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let bytes = images.data(for: id) else {
                warnings.add(.writeFailed("images/\(id.uuidString).img: leitura local falhou"))
                continue
            }
            do { try folder.writeImage(bytes, id: id) }
            catch SyncFolderError.targetNotDownloaded(let n) { warnings.add(.skippedFile("images/\(n) (ainda não baixado)")) }
            catch { warnings.add(.writeFailed("images/\(id.uuidString).img: \(error)")) }
        }
        var downloaded = Set<UUID>()
        for id in remoteIDs.subtracting(localIDs).sorted(by: { $0.uuidString < $1.uuidString }) {
            let name = "images/\(id.uuidString).img"
            switch folder.readImage(id) {
            case .data(let bytes):
                images.write(bytes, id: id)
                if images.exists(id) { downloaded.insert(id) }
                else { warnings.add(.writeFailed("\(name): gravação local falhou")) }
            case .missing: break
            case .notDownloaded: warnings.add(.skippedFile("\(name) (ainda não baixado)"))
            case .unreadable(let m): warnings.add(.skippedFile("\(name) (\(m))"))
            }
        }
        return downloaded
    }

    // MARK: - Backup

    private func writeBackup(_ local: LocalData, to dir: URL, now: Date, suffix: String = "") throws -> URL {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let bytes = try enc.encode(local)
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            let stamp = iso.string(from: now).replacingOccurrences(of: ":", with: "-")
            var url = dir.appendingPathComponent("backup-\(stamp)\(suffix).json")
            var n = 2
            while fm.fileExists(atPath: url.path) {
                url = dir.appendingPathComponent("backup-\(stamp)\(suffix)-\(n).json")
                n += 1
            }
            try bytes.write(to: url, options: .withoutOverwriting)
            guard try Data(contentsOf: url) == bytes else {
                throw CocoaError(.fileWriteUnknown)
            }
            return url
        } catch {
            throw SyncEngineError.backupFailed(error.localizedDescription)
        }
    }

    // MARK: - Avisos

    private func skipWarning(_ s: SkippedFile) -> SyncWarning {
        let rootPath = folder.root.path.hasSuffix("/") ? folder.root.path : folder.root.path + "/"
        let rel = s.url.path.hasPrefix(rootPath) ? String(s.url.path.dropFirst(rootPath.count)) : s.url.lastPathComponent
        let reason = switch s.reason {
        case .corrupt: "corrompido"
        case .notDownloaded: "ainda não baixado"
        case .unreadable(let m): m
        }
        return .skippedFile("\(rel) (\(reason))")
    }

    private static func uuidStem(_ url: URL) -> UUID? {
        UUID(uuidString: url.deletingPathExtension().lastPathComponent)
    }
}

/// Lista de avisos sem repetição, na ordem em que aparecem.
private struct Warnings {
    private(set) var items: [SyncWarning] = []
    mutating func add(_ w: SyncWarning) {
        if !items.contains(w) { items.append(w) }
    }
}
