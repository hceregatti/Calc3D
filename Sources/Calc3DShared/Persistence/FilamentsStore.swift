import Calc3DCore
import Foundation

/// Persiste a biblioteca de filamentos em JSON versionado (UserDefaults no Mac, arquivo no iPhone).
public struct FilamentsStore: Sendable {
    private let backend: StoreBackend

    public static let storageKey = "calc3d.filaments.v1"
    private static let currentVersion = 1

    public init(defaults: UserDefaults = .standard) {
        backend = .defaults(defaults)
    }

    public init(fileURL: URL) {
        backend = .file(fileURL)
    }

    public func load() -> [Filament] {
        guard
            let data = backend.read(Self.storageKey),
            let payload = try? JSONDecoder().decode(Payload.self, from: data),
            payload.version == Self.currentVersion
        else {
            return []
        }
        return payload.records
    }

    public func save(_ filaments: [Filament]) {
        let payload = Payload(version: Self.currentVersion, records: filaments)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        backend.write(data, key: Self.storageKey)
    }

    private struct Payload: Codable {
        var version: Int
        var records: [Filament]
    }
}
