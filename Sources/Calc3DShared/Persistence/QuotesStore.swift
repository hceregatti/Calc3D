import Foundation

/// Persists quote snapshots in versioned JSON (UserDefaults on Mac, a file on iPhone).
public struct QuotesStore: Sendable {
    private let backend: StoreBackend

    public static let storageKey = "calc3d.quotes.v1"
    private static let currentVersion = 1

    public init(defaults: UserDefaults = .standard) {
        backend = .defaults(defaults)
    }

    public init(fileURL: URL) {
        backend = .file(fileURL)
    }

    public func load() -> [QuoteRecord] {
        guard
            let data = backend.read(Self.storageKey),
            let payload = try? JSONDecoder().decode(Payload.self, from: data),
            payload.version == Self.currentVersion
        else {
            return []
        }
        return payload.records.sorted { $0.savedAt > $1.savedAt }
    }

    public func save(_ records: [QuoteRecord]) {
        let payload = Payload(version: Self.currentVersion, records: records)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        backend.write(data, key: Self.storageKey)
    }

    private struct Payload: Codable {
        var version: Int
        var records: [QuoteRecord]
    }
}
