import Foundation

/// Mesclagem por registro, pura e determinística (`merge(a, b)` == `merge(b, a)`).
public enum SyncMerge {
    /// Resultado da mesclagem.
    ///
    /// - `merged`: estado final (inclui `copies`), ordenado pela string do `id`.
    /// - `copies`: cópias criadas por `makeCopy` na primeira sincronização.
    /// - `localChanged`: ids cuja versão final em `merged` difere da entrada `local`
    ///   (ausente ou diferente) e, portanto, devem ser gravados no lado local.
    /// - `remoteChanged`: idem para o lado `remote`.
    public struct Outcome<P: Codable & Equatable & Sendable>: Sendable {
        public var merged: [SyncEnvelope<P>]
        public var copies: [SyncEnvelope<P>]
        public var localChanged: Set<UUID>
        public var remoteChanged: Set<UUID>

        public init(
            merged: [SyncEnvelope<P>], copies: [SyncEnvelope<P>],
            localChanged: Set<UUID>, remoteChanged: Set<UUID>
        ) {
            self.merged = merged
            self.copies = copies
            self.localChanged = localChanged
            self.remoteChanged = remoteChanged
        }
    }

    /// Regras por id:
    /// - só em um lado: mantido (união);
    /// - vencedor = maior `updatedAt`; empate ⇒ maior `deviceID`; novo empate ⇒ lápide vence,
    ///   depois comparação dos bytes JSON do payload (garante comutatividade);
    ///   uma edição mais nova que a lápide ressuscita o registro;
    /// - ambos `legacy` com payloads diferentes (primeira sincronização): os dois são mantidos.
    ///   A versão de maior `deviceID` mantém o id original; a outra vira `makeCopy(perdedor)`.
    ///   `makeCopy` deve ser determinístico para os dispositivos convergirem.
    public static func merge<P: Codable & Equatable & Sendable>(
        local: [SyncEnvelope<P>],
        remote: [SyncEnvelope<P>],
        makeCopy: (SyncEnvelope<P>) -> SyncEnvelope<P>
    ) -> Outcome<P> {
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { pick($0, $1) })
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { pick($0, $1) })

        var merged: [SyncEnvelope<P>] = []
        var copies: [SyncEnvelope<P>] = []
        var localChanged = Set<UUID>()
        var remoteChanged = Set<UUID>()

        for id in Set(localByID.keys).union(remoteByID.keys) {
            let l = localByID[id]
            let r = remoteByID[id]
            let winner: SyncEnvelope<P>
            if let l, let r {
                if l.legacy, r.legacy, let lp = l.payload, let rp = r.payload, lp != rp {
                    let keeper = legacyKeeper(l, r)
                    let loser = keeper == l ? r : l
                    winner = keeper
                    let copy = makeCopy(loser)
                    copies.append(copy)
                    merged.append(copy)
                    localChanged.insert(copy.id)
                    remoteChanged.insert(copy.id)
                } else {
                    winner = pick(l, r)
                }
            } else {
                winner = (l ?? r)!
            }
            merged.append(winner)
            if l != winner { localChanged.insert(id) }
            if r != winner { remoteChanged.insert(id) }
        }

        merged.sort { $0.id.uuidString < $1.id.uuidString }
        copies.sort { $0.id.uuidString < $1.id.uuidString }
        return Outcome(merged: merged, copies: copies, localChanged: localChanged, remoteChanged: remoteChanged)
    }

    /// Vencedor geral entre duas versões do mesmo id (simétrico).
    private static func pick<P: Codable & Equatable & Sendable>(
        _ a: SyncEnvelope<P>, _ b: SyncEnvelope<P>
    ) -> SyncEnvelope<P> {
        a.stamp.updatedAt != b.stamp.updatedAt ? (a.stamp.updatedAt > b.stamp.updatedAt ? a : b)
            : tieBreak(a, b)
    }

    /// Mantém o id original no caso legado: maior `deviceID`, depois o desempate geral.
    private static func legacyKeeper<P: Codable & Equatable & Sendable>(
        _ a: SyncEnvelope<P>, _ b: SyncEnvelope<P>
    ) -> SyncEnvelope<P> {
        a.stamp.deviceID != b.stamp.deviceID
            ? (a.stamp.deviceID > b.stamp.deviceID ? a : b)
            : pick(a, b)
    }

    private static func tieBreak<P: Codable & Equatable & Sendable>(
        _ a: SyncEnvelope<P>, _ b: SyncEnvelope<P>
    ) -> SyncEnvelope<P> {
        if a.stamp.deviceID != b.stamp.deviceID { return a.stamp.deviceID > b.stamp.deviceID ? a : b }
        if a.stamp.deleted != b.stamp.deleted { return a.stamp.deleted ? a : b }
        if a == b { return a }
        if a.legacy != b.legacy { return a.legacy ? b : a }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let ab = (try? encoder.encode(a.payload)) ?? Data()
        let bb = (try? encoder.encode(b.payload)) ?? Data()
        return ab.lexicographicallyPrecedes(bb) ? b : a
    }
}
