import Foundation

/// Persiste propostas em JSON versionado (UserDefaults no Mac, arquivo no iPhone).
public struct ProposalsStore: Sendable {
    private let backend: StoreBackend

    public static let storageKey = "calc3d.proposals.v1"
    private static let currentVersion = 1

    public init(defaults: UserDefaults = .standard) {
        backend = .defaults(defaults)
    }

    public init(fileURL: URL) {
        backend = .file(fileURL)
    }

    public func load() -> [ProposalRecord] {
        guard
            let data = backend.read(Self.storageKey),
            let payload = try? JSONDecoder().decode(Payload.self, from: data),
            payload.version == Self.currentVersion
        else {
            return []
        }
        return payload.records.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func save(_ proposals: [ProposalRecord]) {
        let payload = Payload(version: Self.currentVersion, records: proposals)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        backend.write(data, key: Self.storageKey)
    }

    private struct Payload: Codable {
        var version: Int
        var records: [ProposalRecord]
    }
}
