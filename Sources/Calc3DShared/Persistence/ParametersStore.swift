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

    public func loadSettings() -> ShopSettings { load(Self.settingsKey) ?? .defaults }
    public func loadJob() -> PrintJob { load(Self.jobKey) ?? .defaults }
    public func loadCompany() -> CompanyProfile { load(Self.companyKey) ?? .defaults }

    public func save(_ settings: ShopSettings) { save(settings, key: Self.settingsKey) }
    public func save(_ job: PrintJob) { save(job, key: Self.jobKey) }
    public func save(_ company: CompanyProfile) { save(company, key: Self.companyKey) }

    private func load<T: Decodable>(_ key: String) -> T? {
        guard let data = backend.readKeyed(key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        backend.writeKeyed(data, key: key)
    }
}
