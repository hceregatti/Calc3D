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
        /// Cópias descartadas porque `makeCopy` devolveu um id já existente (mesmo após novas
        /// tentativas). Normalmente 0; se > 0 o perdedor do conflito não foi preservado.
        public var droppedCopyCollisions: Int

        public init(
            merged: [SyncEnvelope<P>], copies: [SyncEnvelope<P>],
            localChanged: Set<UUID>, remoteChanged: Set<UUID>,
            droppedCopyCollisions: Int = 0
        ) {
            self.merged = merged
            self.copies = copies
            self.localChanged = localChanged
            self.remoteChanged = remoteChanged
            self.droppedCopyCollisions = droppedCopyCollisions
        }
    }

    /// Contrato de `legacy`: `true` = "este dispositivo nunca publicou/mesclou este registro"
    /// (o motor marca assim os dados locais pré-existentes na primeira sincronização e usa
    /// `legacy: false` em toda edição local e em todo registro que publica).
    /// `merge` SEMPRE devolve envelopes com `legacy: false` (vencedor, mantido e cópia): após a
    /// mesclagem o registro tem histórico, então uma edição posterior é só "mais novo vence".
    ///
    /// Regras por id:
    /// - só em um lado: mantido (união);
    /// - vencedor = maior `updatedAt`; empate ⇒ maior `deviceID`; novo empate ⇒ registro vivo
    ///   vence a lápide (nunca perder dado), depois não-legacy, depois bytes JSON do payload
    ///   (garante comutatividade). Edição mais nova que a lápide ressuscita o registro;
    /// - conflito (mantém os dois): payloads não nulos e diferentes e PELO MENOS UM lado `legacy`
    ///   (mesmo UUID em dispositivos que nunca sincronizaram: backup restaurado/dados copiados).
    ///   A versão de maior `deviceID` mantém o id original; a outra vira `makeCopy(perdedor)`.
    ///   Ambos não-legacy ⇒ vencedor normal; lápide contra qualquer coisa ⇒ vencedor normal;
    ///   payloads idênticos ⇒ sem duplicata;
    /// - `makeCopy` deve ser determinístico e devolver id NOVO; `merge` força `legacy: false`.
    ///   Se o id já existir (ou colidir com outra cópia), tenta de novo até 3 vezes e, se
    ///   persistir, descarta a cópia e incrementa `droppedCopyCollisions`;
    /// - se uma entrada tiver ids duplicados, resolve com o vencedor normal (maior `updatedAt`).
    public static func merge<P: Codable & Equatable & Sendable>(
        local: [SyncEnvelope<P>],
        remote: [SyncEnvelope<P>],
        makeCopy: (SyncEnvelope<P>) -> SyncEnvelope<P>
    ) -> Outcome<P> {
        let localByID = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { pick($0, $1) })
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { pick($0, $1) })
        let ids = Set(localByID.keys).union(remoteByID.keys)

        var taken = ids
        var merged: [SyncEnvelope<P>] = []
        var copies: [SyncEnvelope<P>] = []
        var localChanged = Set<UUID>()
        var remoteChanged = Set<UUID>()
        var dropped = 0

        // Ordem fixa para que colisões de ids de cópia sejam resolvidas deterministicamente.
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
            let l = localByID[id]
            let r = remoteByID[id]
            var winner: SyncEnvelope<P>
            if let l, let r {
                if (l.legacy || r.legacy), let lp = l.payload, let rp = r.payload, lp != rp {
                    let keeper = legacyKeeper(l, r)
                    let loser = keeper == l ? r : l
                    winner = keeper
                    var copy: SyncEnvelope<P>?
                    for _ in 0..<3 {
                        var c = makeCopy(loser)
                        c.legacy = false
                        if !taken.contains(c.id) { copy = c; break }
                    }
                    if let copy {
                        taken.insert(copy.id)
                        copies.append(copy)
                        merged.append(copy)
                        localChanged.insert(copy.id)
                        remoteChanged.insert(copy.id)
                    } else {
                        dropped += 1
                    }
                } else {
                    winner = pick(l, r)
                }
            } else {
                winner = (l ?? r)!
            }
            winner.legacy = false
            merged.append(winner)
            if l != winner { localChanged.insert(id) }
            if r != winner { remoteChanged.insert(id) }
        }

        merged.sort { $0.id.uuidString < $1.id.uuidString }
        copies.sort { $0.id.uuidString < $1.id.uuidString }
        return Outcome(
            merged: merged, copies: copies, localChanged: localChanged,
            remoteChanged: remoteChanged, droppedCopyCollisions: dropped)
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
        if a.stamp.deleted != b.stamp.deleted { return a.stamp.deleted ? b : a }
        if a == b { return a }
        if a.legacy != b.legacy { return a.legacy ? b : a }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let ab = (try? encoder.encode(a.payload)) ?? Data()
        let bb = (try? encoder.encode(b.payload)) ?? Data()
        return ab.lexicographicallyPrecedes(bb) ? b : a
    }
}
