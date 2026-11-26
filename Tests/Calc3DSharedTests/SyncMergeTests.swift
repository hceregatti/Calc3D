import Foundation
import Testing
import Calc3DShared

private struct Item: Codable, Equatable, Sendable {
    var name: String
}

private typealias Env = SyncEnvelope<Item>

private func id(_ n: UInt8) -> UUID {
    UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, n))
}

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: s) }

private func env(_ n: UInt8, _ name: String?, at: Double, device: String = "A", legacy: Bool = false) -> Env {
    SyncEnvelope(
        id: id(n),
        stamp: SyncStamp(updatedAt: t(at), deviceID: device, deleted: name == nil),
        legacy: legacy,
        payload: name.map { Item(name: $0) }
    )
}

private func normalized(_ e: Env) -> Env {
    var c = e
    c.legacy = false
    return c
}

private let copyID = UUID(uuidString: "00000000-0000-0000-0000-0000000000FF")!

private func makeCopy(_ e: Env) -> Env {
    var c = e
    c.id = copyID
    c.payload = e.payload.map { Item(name: $0.name + " (cópia)") }
    return c
}

private func merge(_ l: [Env], _ r: [Env]) -> SyncMerge.Outcome<Item> {
    SyncMerge.merge(local: l, remote: r, makeCopy: makeCopy)
}

@Test func newerUpdatedAtWins() {
    let l = env(1, "old", at: 1)
    let r = env(1, "new", at: 2, device: "B")
    let o = merge([l], [r])
    #expect(o.merged == [r])
    #expect(o.localChanged == [id(1)])
    #expect(o.remoteChanged.isEmpty)
    #expect(o.copies.isEmpty)
}

@Test func tieBreaksByDeviceID() {
    let a = env(1, "fromA", at: 5, device: "A")
    let b = env(1, "fromB", at: 5, device: "B")
    let ab = merge([a], [b])
    let ba = merge([b], [a])
    #expect(ab.merged == [b])
    #expect(ab.merged == ba.merged)
    #expect(ab.localChanged == [id(1)] && ab.remoteChanged.isEmpty)
    #expect(ba.localChanged.isEmpty && ba.remoteChanged == [id(1)])
}

@Test func recordOnlyOnOneSideIsKept() {
    let l = env(1, "l", at: 1)
    let r = env(2, "r", at: 1)
    let o = merge([l], [r])
    #expect(o.merged == [l, r])
    #expect(o.localChanged == [id(2)])
    #expect(o.remoteChanged == [id(1)])
}

@Test func tombstoneWinsWhenNewer() {
    let l = env(1, "alive", at: 1)
    let r = env(1, nil, at: 2, device: "B")
    let o = merge([l], [r])
    #expect(o.merged == [r])
    #expect(o.merged[0].payload == nil)
    #expect(o.merged[0].stamp.deleted)
    #expect(o.localChanged == [id(1)])
}

@Test func editAfterTombstoneResurrects() {
    let l = env(1, nil, at: 1)
    let r = env(1, "back", at: 2, device: "B")
    let o = merge([l], [r])
    #expect(o.merged == [r])
    #expect(o.merged[0].payload == Item(name: "back"))
    #expect(o.localChanged == [id(1)])
    #expect(o.remoteChanged.isEmpty)
}

@Test func legacyDifferentContentKeepsBoth() {
    let l = env(1, "mac", at: 1, device: "A", legacy: true)
    let r = env(1, "phone", at: 1, device: "B", legacy: true)
    let o = merge([l], [r])
    #expect(o.merged.count == 2)
    #expect(o.copies.count == 1)
    #expect(o.copies[0].id == copyID)
    // maior deviceID mantém o id original; o outro vira cópia
    #expect(o.merged.first { $0.id == id(1) }?.payload == Item(name: "phone"))
    #expect(o.copies[0].payload == Item(name: "mac (cópia)"))
    #expect(o.localChanged == [id(1), copyID])
    #expect(o.remoteChanged == [id(1), copyID])
}

@Test func legacyConvergesRegardlessOfArgumentOrder() {
    let l = env(1, "mac", at: 9, device: "A", legacy: true)
    let r = env(1, "phone", at: 1, device: "B", legacy: true)
    let ab = merge([l], [r])
    let ba = merge([r], [l])
    #expect(ab.merged == ba.merged)
    #expect(ab.copies == ba.copies)
}

@Test func legacyIdenticalContentDoesNotDuplicate() {
    let l = env(1, "same", at: 1, device: "A", legacy: true)
    let r = env(1, "same", at: 2, device: "B", legacy: true)
    let o = merge([l], [r])
    #expect(o.merged == [normalized(r)])
    #expect(o.copies.isEmpty)
}

@Test func mergeIsIdempotent() {
    let l = [env(1, "a", at: 1), env(2, nil, at: 3), env(3, "x", at: 1, device: "A", legacy: true)]
    let r = [env(1, "b", at: 2, device: "B"), env(2, "z", at: 2), env(3, "y", at: 1, device: "B", legacy: true)]
    let o = merge(l, r)
    let again = merge(o.merged, o.merged)
    #expect(again.merged == o.merged)
    #expect(again.copies.isEmpty)
    #expect(again.localChanged.isEmpty && again.remoteChanged.isEmpty)
}

@Test func outputIsSortedByID() {
    let o = merge([env(3, "c", at: 1), env(1, "a", at: 1)], [env(2, "b", at: 1)])
    #expect(o.merged.map(\.id) == [id(1), id(2), id(3)])
}

@Test func envelopeCodableRoundTripAndTolerantLegacy() throws {
    let items = [env(1, "x", at: 1, legacy: true), env(2, nil, at: 2, device: "B")]
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .iso8601
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .iso8601
    let back = try dec.decode([Env].self, from: enc.encode(items))
    #expect(back == items)
    #expect(back[1].payload == nil && back[1].stamp.deleted)

    let json = """
    {"id":"00000000-0000-0000-0000-000000000001",
     "stamp":{"updatedAt":"1970-01-01T00:00:01Z","deviceID":"A","deleted":false},
     "payload":{"name":"n"}}
    """
    let old = try dec.decode(Env.self, from: Data(json.utf8))
    #expect(old.legacy == false)
}

private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Test func conflictThenEditThenSyncDoesNotSpawnCopies() {
    let l = env(1, "mac", at: 1, device: "A", legacy: true)
    let r = env(1, "phone", at: 1, device: "B", legacy: true)
    let first = merge([l], [r])
    #expect(first.copies.count == 1)
    // ambas as réplicas adotam o resultado; A edita o mantido (id 1, de B) depois
    var edited = first.merged.first { $0.id == id(1) }!
    edited.payload = Item(name: "editado")
    edited.stamp = SyncStamp(updatedAt: t(10), deviceID: "A", deleted: false)
    let rest = first.merged.filter { $0.id != id(1) }
    for (x, y) in [([edited] + rest, first.merged), (first.merged, [edited] + rest)] {
        let o = merge(x, y)
        #expect(o.copies.isEmpty)
        #expect(o.merged.count == 2)
        #expect(o.merged.first { $0.id == id(1) } == edited)
        #expect(o.merged.contains { $0.id == copyID })
    }
}

@Test func legacyVsNonLegacyDifferentContentKeepsBoth() {
    let l = env(1, "mac", at: 1, device: "A", legacy: true)
    let r = env(1, "phone", at: 5, device: "B", legacy: false)
    let ab = merge([l], [r])
    let ba = merge([r], [l])
    #expect(ab.merged.count == 2 && ab.copies.count == 1)
    #expect(ab.merged == ba.merged && ab.copies == ba.copies)
}

@Test func nonLegacyVsNonLegacyUsesPick() {
    let l = env(1, "old", at: 1, device: "B")
    let r = env(1, "new", at: 2, device: "A")
    let o = merge([l], [r])
    #expect(o.merged == [r])
    #expect(o.copies.isEmpty)
}

@Test func mergedOutputIsAlwaysNonLegacy() {
    let l = [env(1, "a", at: 1, legacy: true), env(2, "x", at: 1, device: "A", legacy: true), env(3, "only", at: 1, legacy: true)]
    let r = [env(1, "a", at: 1, legacy: true), env(2, "y", at: 1, device: "B", legacy: true)]
    let o = merge(l, r)
    #expect(o.merged.count == 4)
    #expect(o.merged.allSatisfy { !$0.legacy })
    #expect(o.copies.allSatisfy { !$0.legacy })
}

@Test func fullTieTombstoneVsLivePrefersLive() {
    let live = env(1, "alive", at: 3, device: "A")
    let dead = env(1, nil, at: 3, device: "A")
    #expect(merge([live], [dead]).merged == [live])
    #expect(merge([dead], [live]).merged == [live])
}

@Test func makeCopyIdCollisionIsGuarded() {
    let l = env(1, "mac", at: 1, device: "A", legacy: true)
    let r = env(1, "phone", at: 1, device: "B", legacy: true)
    let other = env(2, "other", at: 1)
    // makeCopy devolve o id de um registro existente
    let o = SyncMerge.merge(local: [l, other], remote: [r, other]) { e in
        var c = e
        c.id = id(2)
        return c
    }
    #expect(o.droppedCopyCollisions == 1)
    #expect(o.copies.isEmpty)
    #expect(o.merged.count == 2)
    #expect(o.merged.first { $0.id == id(2) } == other)
}

private func derivedCopy(_ e: Env) -> Env {
    var c = e
    var u = e.id.uuid
    u.0 = 0xC0
    c.id = UUID(uuid: u)
    c.legacy = true // merge deve forçar false
    c.payload = e.payload.map { Item(name: $0.name + "*") }
    return c
}

@Test func randomEditsConverge() {
    var rng = SeededRNG(state: 42)
    func m(_ x: [UUID: Env], _ y: [UUID: Env]) -> SyncMerge.Outcome<Item> {
        SyncMerge.merge(local: Array(x.values), remote: Array(y.values), makeCopy: derivedCopy)
    }
    for _ in 0..<300 {
        var a: [UUID: Env] = [:]
        var b: [UUID: Env] = [:]
        // estado inicial legacy, com mesmos ids e conteúdos às vezes diferentes
        for n in UInt8(1)...5 {
            if Bool.random(using: &rng) {
                let e = env(n, "L\(Int.random(in: 0..<2, using: &rng))", at: 0, device: "A", legacy: true)
                a[e.id] = e
            }
            if Bool.random(using: &rng) {
                let e = env(n, "L\(Int.random(in: 0..<2, using: &rng))", at: 0, device: "B", legacy: true)
                b[e.id] = e
            }
        }
        var clock = 0.0
        for _ in 0..<Int.random(in: 1...30, using: &rng) {
            clock += Double(Int.random(in: 0...2, using: &rng)) // permite empates
            let n = UInt8.random(in: 1...5, using: &rng)
            let onA = Bool.random(using: &rng)
            let name: String? = Int.random(in: 0..<4, using: &rng) == 0 ? nil : "v\(Int.random(in: 0..<1000, using: &rng))"
            let e = env(n, name, at: clock, device: onA ? "A" : "B")
            if onA { a[e.id] = e } else { b[e.id] = e }
            if Int.random(in: 0..<5, using: &rng) == 0 {
                let o = m(a, b)
                a = Dictionary(uniqueKeysWithValues: o.merged.map { ($0.id, $0) })
                b = a
            }
        }
        let o = m(a, b)
        let o2 = m(b, a)
        #expect(o.merged == o2.merged)
        #expect(o.copies == o2.copies)
        #expect(o.remoteChanged == o2.localChanged)
        #expect(o.localChanged == o2.remoteChanged)
        #expect(o.merged.allSatisfy { !$0.legacy })
        let fa = m(Dictionary(uniqueKeysWithValues: o.merged.map { ($0.id, $0) }),
                   Dictionary(uniqueKeysWithValues: o.merged.map { ($0.id, $0) }))
        #expect(fa.merged == o.merged && fa.localChanged.isEmpty && fa.remoteChanged.isEmpty && fa.copies.isEmpty)
        for e in o.merged {
            #expect((a[e.id] != e) == o.localChanged.contains(e.id))
            #expect((b[e.id] != e) == o.remoteChanged.contains(e.id))
        }
    }
}
