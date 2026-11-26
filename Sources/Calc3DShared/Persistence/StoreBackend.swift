import Foundation

/// Onde uma store guarda seus bytes: UserDefaults (Mac, chaves `calc3d.*.v1`) ou um arquivo JSON (iPhone).
///
/// No modo arquivo, as stores de um único valor gravam o próprio `Payload` no arquivo;
/// a `ParametersStore` (vários valores) usa um envelope próprio (ver `ParametersStore`).
// `@unchecked`: UserDefaults não é Sendable no SDK, mas é documentado como thread-safe; `URL` é valor.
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

    static func writeFile(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}
