import Foundation

/// Onde uma store guarda seus bytes: UserDefaults (Mac, chaves `calc3d.*.v1`) ou um arquivo JSON (iPhone).
///
/// No modo arquivo, as stores de um único valor gravam o próprio `Payload` no arquivo;
/// a `ParametersStore` (vários valores) grava um dicionário `chave -> JSON`.
enum StoreBackend: @unchecked Sendable {
    case defaults(UserDefaults)
    case file(URL)

    /// Lê o valor único da store (UserDefaults pela `key`, ou o arquivo inteiro).
    func read(_ key: String) -> Data? {
        switch self {
        case .defaults(let defaults):
            return defaults.data(forKey: key)
        case .file(let url):
            return try? Data(contentsOf: url)
        }
    }

    func write(_ data: Data, key: String) {
        switch self {
        case .defaults(let defaults):
            defaults.set(data, forKey: key)
        case .file(let url):
            Self.writeFile(data, to: url)
        }
    }

    /// Lê um valor dentro de um arquivo com vários valores.
    func readKeyed(_ key: String) -> Data? {
        switch self {
        case .defaults(let defaults):
            return defaults.data(forKey: key)
        case .file(let url):
            guard let data = try? Data(contentsOf: url),
                  let map = try? JSONDecoder().decode([String: Data].self, from: data)
            else { return nil }
            return map[key]
        }
    }

    func writeKeyed(_ data: Data, key: String) {
        switch self {
        case .defaults(let defaults):
            defaults.set(data, forKey: key)
        case .file(let url):
            var map: [String: Data] = [:]
            if let existing = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([String: Data].self, from: existing) {
                map = decoded
            }
            map[key] = data
            guard let encoded = try? JSONEncoder().encode(map) else { return }
            Self.writeFile(encoded, to: url)
        }
    }

    private static func writeFile(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}
