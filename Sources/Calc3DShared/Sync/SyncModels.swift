import Foundation

/// Carimbo de edição de um registro sincronizado.
public struct SyncStamp: Codable, Equatable, Sendable {
    public var updatedAt: Date
    public var deviceID: String
    /// `true` quando o registro é uma lápide (exclusão).
    public var deleted: Bool

    public init(updatedAt: Date, deviceID: String, deleted: Bool) {
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        self.deleted = deleted
    }
}

/// Registro com metadados de sincronização. `payload == nil` ⇒ lápide.
public struct SyncEnvelope<P: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var id: UUID
    public var stamp: SyncStamp
    /// `true` = "este dispositivo nunca publicou/mesclou este registro" (dados locais
    /// pré-existentes na primeira sincronização). O motor usa `false` em toda edição local e em
    /// todo registro publicado; `SyncMerge.merge` sempre devolve `false`. Ausente no JSON ⇒ `false`.
    public var legacy: Bool
    public var payload: P?

    public init(id: UUID, stamp: SyncStamp, legacy: Bool = false, payload: P?) {
        self.id = id
        self.stamp = stamp
        self.legacy = legacy
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey { case id, stamp, legacy, payload }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        stamp = try c.decode(SyncStamp.self, forKey: .stamp)
        legacy = try c.decodeIfPresent(Bool.self, forKey: .legacy) ?? false
        payload = try c.decodeIfPresent(P.self, forKey: .payload)
    }
}
