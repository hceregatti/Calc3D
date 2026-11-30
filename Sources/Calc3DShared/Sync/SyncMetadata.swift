import Calc3DCore
import CryptoKit
import Foundation

/// Hash do conteúdo de um registro, usado para detectar edição local sem depender de quem chama.
public enum SyncHash {
    /// SHA-256 (CryptoKit), em hexadecimal minúsculo, do JSON canônico do payload: `JSONEncoder`
    /// com `.sortedKeys` e as estratégias padrão (datas em segundos desde 2001, as mesmas usadas
    /// pela `SyncFolder` e pelas stores). `nil` (lápide) ⇒ `""`.
    ///
    /// O mesmo valor gera sempre os mesmos bytes, então "hash igual ⇒ carimbo igual" (sem churn).
    public static func payloadHash<P: Encodable>(_ payload: P?) -> String {
        guard let payload else { return "" }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(payload) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// O que este aparelho sabe de um registro sincronizado.
///
/// `stamp`/`payloadHash` descrevem a última versão que este aparelho publicou, recebeu ou editou.
/// Ter um `RecordMeta` é o que distingue "excluído aqui" (id no metadado, ausente nos dados) de
/// "nunca visto" (ausente nos dois). `kind` evita que um UUID de outro tipo dispare exclusão.
public struct RecordMeta: Codable, Equatable, Sendable {
    /// `SyncKind.rawValue` (`parts`, `quotes`, `filaments`).
    public var kind: String
    public var stamp: SyncStamp
    /// `SyncHash.payloadHash` do payload (`""` para lápide).
    public var payloadHash: String

    public init(kind: String, stamp: SyncStamp, payloadHash: String) {
        self.kind = kind
        self.stamp = stamp
        self.payloadHash = payloadHash
    }

    private enum CodingKeys: String, CodingKey { case kind, stamp, payloadHash }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Sem `kind` o metadado nunca casa com um tipo: o registro é tratado como "nunca visto",
        // o lado seguro (nunca gera lápide).
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        stamp = try c.decode(SyncStamp.self, forKey: .stamp)
        payloadHash = try c.decodeIfPresent(String.self, forKey: .payloadHash) ?? ""
    }
}

/// Estado local da sincronização, guardado pelo chamador (chave `storageKey`), nunca na pasta.
public struct SyncMetadata: Codable, Equatable, Sendable {
    public static let storageKey = "calc3d.sync.meta.v1"

    /// Identificador deste aparelho (fica só no aparelho).
    public var deviceID: String
    /// `nil` ⇒ ainda não sincronizou (o motor grava o backup antes da primeira vez).
    public var lastSync: Date?
    public var records: [UUID: RecordMeta]
    /// Últimos `FieldDocument` de parâmetros/empresa (carimbos por campo deste aparelho).
    public var settingsDocument: FieldDocument?
    public var companyDocument: FieldDocument?
    /// Foto do documento LOCAL (carimbos `distantPast`) tirada quando a primeira sincronização
    /// daquele documento foi pulada (arquivo remoto não baixado/corrompido) sem histórico. Na
    /// primeira mesclagem real, um campo diferente do baseline é edição feita depois do pulo e
    /// concorre com carimbo novo; igual ao baseline segue a regra "sem histórico, o remoto vence".
    /// Apagado depois da primeira mesclagem real. Ausente no JSON antigo ⇒ `nil`.
    public var settingsBaseline: FieldDocument?
    public var companyBaseline: FieldDocument?

    public init(
        deviceID: String = UUID().uuidString, lastSync: Date? = nil, records: [UUID: RecordMeta] = [:],
        settingsDocument: FieldDocument? = nil, companyDocument: FieldDocument? = nil,
        settingsBaseline: FieldDocument? = nil, companyBaseline: FieldDocument? = nil
    ) {
        self.deviceID = deviceID
        self.lastSync = lastSync
        self.records = records
        self.settingsDocument = settingsDocument
        self.companyDocument = companyDocument
        self.settingsBaseline = settingsBaseline
        self.companyBaseline = companyBaseline
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID, lastSync, records, settingsDocument, companyDocument, settingsBaseline, companyBaseline
    }

    /// `records` vira um objeto `{ "<UUID>": RecordMeta }` (o padrão do Codable para chave
    /// `UUID` seria um array alternado). Chaves que não são UUID são ignoradas.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        lastSync = try c.decodeIfPresent(Date.self, forKey: .lastSync)
        let raw = try c.decodeIfPresent([String: RecordMeta].self, forKey: .records) ?? [:]
        var recs: [UUID: RecordMeta] = [:]
        for (k, v) in raw { if let id = UUID(uuidString: k) { recs[id] = v } }
        records = recs
        settingsDocument = try c.decodeIfPresent(FieldDocument.self, forKey: .settingsDocument)
        companyDocument = try c.decodeIfPresent(FieldDocument.self, forKey: .companyDocument)
        settingsBaseline = try c.decodeIfPresent(FieldDocument.self, forKey: .settingsBaseline)
        companyBaseline = try c.decodeIfPresent(FieldDocument.self, forKey: .companyBaseline)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceID, forKey: .deviceID)
        try c.encodeIfPresent(lastSync, forKey: .lastSync)
        try c.encode(Dictionary(uniqueKeysWithValues: records.map { ($0.key.uuidString, $0.value) }), forKey: .records)
        try c.encodeIfPresent(settingsDocument, forKey: .settingsDocument)
        try c.encodeIfPresent(companyDocument, forKey: .companyDocument)
        try c.encodeIfPresent(settingsBaseline, forKey: .settingsBaseline)
        try c.encodeIfPresent(companyBaseline, forKey: .companyBaseline)
    }
}

/// Todos os dados sincronizados de um aparelho (também o formato do backup da primeira vez).
public struct LocalData: Codable, Equatable, Sendable {
    /// Peças salvas (`parts/`).
    public var parts: [QuoteRecord]
    /// Orçamentos (`quotes/`).
    public var proposals: [ProposalRecord]
    public var filaments: [Filament]
    public var settings: ShopSettings
    public var company: CompanyProfile

    public init(
        parts: [QuoteRecord] = [], proposals: [ProposalRecord] = [], filaments: [Filament] = [],
        settings: ShopSettings = .defaults, company: CompanyProfile = .defaults
    ) {
        self.parts = parts
        self.proposals = proposals
        self.filaments = filaments
        self.settings = settings
        self.company = company
    }
}

/// Avisos de uma sincronização: nada aqui é erro fatal; o resto da sincronização seguiu.
public enum SyncWarning: Hashable, Sendable {
    /// Arquivo da pasta não lido (corrompido, ainda não baixado, cópia de conflito da nuvem
    /// como `"<uuid> 2.json"`, nome inesperado). O registro correspondente não foi tocado.
    case skippedFile(String)
    /// O mesmo orçamento teve baixa de estoque em dois aparelhos: confira os rolos.
    case possibleStockDivergence(UUID)
    /// Backup local gravado antes da primeira sincronização.
    case firstSyncBackup(URL)
    /// Backup local (`backup-<data>-fields.json`) gravado antes de a primeira mesclagem de
    /// parâmetros/empresa descartar valores locais em favor do remoto.
    case firstMergeBackup(URL)
    /// Falha ao gravar na pasta; tenta de novo na próxima sincronização.
    case writeFailed(String)
    /// Cópias de conflito descartadas por colisão de id (não deveria acontecer).
    case droppedConflictCopies(Int)
    /// Muitos registros de um tipo sumiram dos dados locais de uma vez (ex.: a store não
    /// carregou). Nenhuma lápide foi criada; os registros voltaram da pasta em `report.data`.
    /// Para confirmar a exclusão: descarte este relatório e sincronize de novo com os mesmos dados
    /// locais e os mesmos metadados anteriores, com `allowMassDeletion: true`.
    case massDeletionSuspected(kind: String, count: Int)

    /// Texto para mostrar ao usuário.
    public var message: String {
        switch self {
        case .skippedFile(let s): "Arquivo ignorado na pasta de sincronização: \(s)"
        case .possibleStockDivergence: "O mesmo orçamento foi aprovado em dois aparelhos; confira o estoque dos filamentos."
        case .firstSyncBackup(let u): "Backup dos dados locais gravado em \(u.path)"
        case .firstMergeBackup(let u): "Valores locais substituídos pelos da pasta; backup em \(u.path)"
        case .writeFailed(let s): "Não foi possível gravar na pasta de sincronização: \(s)"
        case .droppedConflictCopies(let n): "\(n) cópia(s) de conflito não puderam ser criadas."
        case .massDeletionSuspected(let kind, let count):
            "\(count) registro(s) de \(kind) sumiram de uma vez; a exclusão não foi sincronizada. Confirme para excluir."
        }
    }
}

/// Resultado de `SyncEngine.sync`. `data` e `metadata` são um par: grave `data` ANTES de
/// `metadata`; se descartar o relatório (dados mudaram durante a sincronização), sincronize de
/// novo com os metadados ANTERIORES e os dados atuais, nunca com `metadata` deste relatório e
/// dados que não incluam `data` (registros adotados virariam exclusões).
///
/// Com `massDeletionSuspected` nos avisos, `data` traz de volta os registros barrados. Para
/// confirmar a exclusão, não grave este relatório: chame `sync` de novo com os mesmos dados
/// locais de antes e os mesmos metadados anteriores, com `allowMassDeletion: true`.
public struct SyncReport: Sendable {
    /// Dados locais após a mesclagem: o chamador grava nas stores.
    public var data: LocalData
    /// Metadados a guardar (`SyncMetadata.storageKey`).
    public var metadata: SyncMetadata
    /// Imagens copiadas da pasta para o `ImageFiles` local nesta sincronização.
    public var downloadedImages: Set<UUID>
    public var warnings: [SyncWarning]

    public init(data: LocalData, metadata: SyncMetadata, downloadedImages: Set<UUID>, warnings: [SyncWarning]) {
        self.data = data
        self.metadata = metadata
        self.downloadedImages = downloadedImages
        self.warnings = warnings
    }
}

/// Estado mostrado pelas telas (Mac e iPhone).
public enum SyncStatus: Equatable, Sendable {
    case off
    case syncing
    case ok(Date)
    case failed(String)
}

public enum SyncEngineError: Error, Equatable, Sendable {
    /// O backup da primeira sincronização não pôde ser gravado; nada foi sincronizado.
    case backupFailed(String)
}
