import Calc3DCore
import Calc3DShared
import Foundation
import Observation

/// Estado do app iPhone: os mesmos registros do Mac, gravados em arquivos JSON no
/// `Application Support` (e não em `UserDefaults`, por causa do tamanho).
@MainActor
@Observable
final class AppModel {
    private(set) var parts: [QuoteRecord]
    private(set) var proposals: [ProposalRecord]
    private(set) var filaments: [Filament]
    /// Parâmetros fixos e perfil da empresa: edite e chame `saveSettings()` / `saveCompany()`.
    var settings: ShopSettings
    var company: CompanyProfile

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: AppearanceMode.defaultsKey) }
    }

    let images: PhoneImageStore
    /// Pasta com os arquivos de dados (a sincronização lê e grava a partir daqui).
    let directory: URL

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let quotesStore: QuotesStore
    @ObservationIgnored private let proposalsStore: ProposalsStore
    @ObservationIgnored private let filamentsStore: FilamentsStore
    @ObservationIgnored private let parametersStore: ParametersStore

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "Calc3D", directoryHint: .isDirectory)
    }

    init(directory: URL = AppModel.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        quotesStore = QuotesStore(fileURL: directory.appending(path: "quotes.json"))
        proposalsStore = ProposalsStore(fileURL: directory.appending(path: "proposals.json"))
        filamentsStore = FilamentsStore(fileURL: directory.appending(path: "filaments.json"))
        parametersStore = ParametersStore(fileURL: directory.appending(path: "parameters.json"))
        images = PhoneImageStore(directory: directory.appending(path: "Images", directoryHint: .isDirectory))
        parts = quotesStore.load()
        proposals = proposalsStore.load()
        filaments = filamentsStore.load()
        settings = parametersStore.loadSettings()
        company = parametersStore.loadCompany()
        appearance = AppearanceMode(rawValue: defaults.string(forKey: AppearanceMode.defaultsKey) ?? "") ?? .system
    }

    // MARK: - Peças

    func savePart(_ part: QuoteRecord) {
        upsert(part, in: &parts)
        parts.sort { $0.savedAt > $1.savedAt }
        quotesStore.save(parts)
    }

    func deletePart(_ part: QuoteRecord) {
        parts.removeAll { $0.id == part.id }
        quotesStore.save(parts)
        pruneImages()
    }

    // MARK: - Orçamentos

    func saveProposal(_ proposal: ProposalRecord) {
        upsert(proposal, in: &proposals)
        proposalsStore.save(proposals)
    }

    func deleteProposal(_ proposal: ProposalRecord) {
        proposals.removeAll { $0.id == proposal.id }
        proposalsStore.save(proposals)
        pruneImages()
    }

    // MARK: - Filamentos

    func saveFilament(_ filament: Filament) {
        upsert(filament, in: &filaments)
        filamentsStore.save(filaments)
    }

    /// Peças e orçamentos guardam uma cópia dos valores usados: excluir o rolo não muda seus preços.
    func deleteFilament(_ filament: Filament) {
        filaments.removeAll { $0.id == filament.id }
        filamentsStore.save(filaments)
        if settings.defaultFilamentID == filament.id {
            settings.defaultFilamentID = nil
            saveSettings()
        }
    }

    // MARK: - Parâmetros e perfil

    func saveSettings() { parametersStore.save(settings) }

    func saveCompany() {
        parametersStore.save(company)
        pruneImages()
    }

    // MARK: - Imagens

    /// Mantém só as imagens usadas por peças, orçamentos e pelo logo.
    func pruneImages() {
        var ids = Set<UUID>()
        for proposal in proposals { ids.formUnion(proposal.items.compactMap(\.imageID)) }
        ids.formUnion(parts.compactMap(\.job.imageID))
        if let logo = company.logoImageID { ids.insert(logo) }
        images.prune(keeping: ids)
    }

    private func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
    }
}
