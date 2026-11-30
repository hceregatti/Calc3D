import Calc3DCore
import Foundation

/// Salva e carrega os parâmetros do usuário em JSON (UserDefaults no Mac, arquivo no iPhone).
public struct ParametersStore: Sendable {
    private let backend: StoreBackend

    public static let settingsKey = "calc3d.settings.v1"
    public static let jobKey = "calc3d.job.v1"
    public static let companyKey = "calc3d.company.v1"

    public init(defaults: UserDefaults = .standard) {
        backend = .defaults(defaults)
    }

    public init(fileURL: URL) {
        backend = .file(fileURL)
    }

    public func loadSettings() -> ShopSettings { load(Self.settingsKey, \.settings) ?? .defaults }
    public func loadJob() -> PrintJob { load(Self.jobKey, \.job) ?? .defaults }
    public func loadCompany() -> CompanyProfile { load(Self.companyKey, \.company) ?? .defaults }

    public func save(_ settings: ShopSettings) { save(settings, key: Self.settingsKey, \.settings) }
    public func save(_ job: PrintJob) { save(job, key: Self.jobKey, \.job) }
    public func save(_ company: CompanyProfile) { save(company, key: Self.companyKey, \.company) }

    private func load<T: Codable>(_ key: String, _ path: KeyPath<FileEnvelope, T?>) -> T? {
        switch backend {
        case .defaults(let defaults):
            guard let data = defaults.data(forKey: key) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        case .file(let url):
            Self.fileLock.lock()
            defer { Self.fileLock.unlock() }
            if case .ok(let envelope) = Self.readEnvelope(url) { return envelope[keyPath: path] }
            return nil
        }
    }

    private func save<T: Codable>(_ value: T, key: String, _ path: WritableKeyPath<FileEnvelope, T?>) {
        switch backend {
        case .defaults(let defaults):
            guard let data = try? JSONEncoder().encode(value) else { return }
            defaults.set(data, forKey: key)
        case .file(let url):
            // Lock global: serializa o ler-modificar-gravar para não perder atualizações entre saves concorrentes.
            Self.fileLock.lock()
            defer { Self.fileLock.unlock() }
            var envelope = FileEnvelope()
            switch Self.readEnvelope(url) {
            case .ok(let current): envelope = current
            case .missing: break
            case .corrupt:
                // Preserva o arquivo ilegível ao lado, sem sobrescrever os outros valores em silêncio.
                let aside = url.appendingPathExtension("corrupt")
                try? FileManager.default.removeItem(at: aside)
                try? FileManager.default.moveItem(at: url, to: aside)
            }
            envelope[keyPath: path] = value
            guard let data = try? JSONEncoder().encode(envelope) else { return }
            StoreBackend.writeFile(data, to: url)
        }
    }

    private static let fileLock = NSLock()

    /// Formato em arquivo: `{ "version": 1, "settings": {...}, "job": {...}, "company": {...} }`.
    struct FileEnvelope: Codable {
        var version = 1
        var settings: ShopSettings?
        var job: PrintJob?
        var company: CompanyProfile?
    }

    private enum EnvelopeState {
        case missing
        case corrupt
        case ok(FileEnvelope)
    }

    private static func readEnvelope(_ url: URL) -> EnvelopeState {
        guard let data = try? Data(contentsOf: url) else {
            return FileManager.default.fileExists(atPath: url.path) ? .corrupt : .missing
        }
        guard let envelope = try? JSONDecoder().decode(FileEnvelope.self, from: data), envelope.version == 1
        else { return .corrupt }
        return .ok(envelope)
    }
}
