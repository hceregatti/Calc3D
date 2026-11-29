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
    var settings: ShopSettings {
        didSet { if settings != oldValue { calculator.settings = settings } }
    }
    var company: CompanyProfile
    /// Cálculo da aba "Calcular" (a peça em edição fica salva entre aberturas do app).
    let calculator: PartCalculator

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
        let loadedSettings = parametersStore.loadSettings()
        settings = loadedSettings
        company = parametersStore.loadCompany()
        calculator = PartCalculator(job: parametersStore.loadJob(), settings: loadedSettings)
        appearance = AppearanceMode(rawValue: defaults.string(forKey: AppearanceMode.defaultsKey) ?? "") ?? .system
        let store = parametersStore
        calculator.onJobChange = { job in store.save(job) }
    }

    // MARK: - Peças

    func savePart(_ part: QuoteRecord) {
        upsert(part, in: &parts)
        parts.sort { $0.savedAt > $1.savedAt }
        quotesStore.save(parts)
    }

    /// Renomeia a peça salva (o nome fica no `job`, que é imutável no registro).
    func renamePart(_ part: QuoteRecord, to name: String) {
        var job = part.job
        job.name = name
        savePart(QuoteRecord(id: part.id, savedAt: part.savedAt, job: job, settings: part.settings, result: part.result))
    }

    func deletePart(_ part: QuoteRecord) {
        parts.removeAll { $0.id == part.id }
        quotesStore.save(parts)
        pruneImages()
    }

    // MARK: - Orçamentos

    /// Grava o orçamento: atualiza a data e dá o próximo número sequencial na primeira vez.
    func saveProposal(_ proposal: ProposalRecord) {
        var proposal = proposal
        proposal.updatedAt = .now
        if proposal.number == nil { proposal.number = takeNextProposalNumber() }
        upsert(proposal, in: &proposals)
        proposals.sort { $0.updatedAt > $1.updatedAt }
        proposalsStore.save(proposals)
    }

    private func takeNextProposalNumber() -> Int {
        let number = max(company.nextProposalNumber, 1)
        company.nextProposalNumber = number + 1
        saveCompany()
        return number
    }

    func deleteProposal(_ proposal: ProposalRecord) {
        proposals.removeAll { $0.id == proposal.id }
        proposalsStore.save(proposals)
        pruneImages()
    }

    // MARK: - Calcular peça

    /// Preço utilizável (finito e >= 0): só então a peça entra em orçamentos.
    static func canAddToProposal(_ quote: QuoteRecord) -> Bool {
        quote.result.suggestedPrice.map { $0.isFinite && $0 >= 0 } ?? false
    }

    func newJob() { calculator.load(.defaults) }

    /// Salva a peça em cálculo no histórico (como o Mac: sempre uma peça nova).
    @discardableResult
    func saveCurrentPart() -> QuoteRecord {
        let part = calculator.snapshot
        savePart(part)
        return part
    }

    func useFilament(_ filament: Filament?) {
        calculator.job.filamentID = filament?.id
        calculator.job.filamentName = filament?.displayName
        calculator.job.filamentPricePerGram = filament?.pricePerGram
    }

    func filament(withID id: UUID?) -> Filament? {
        id.flatMap { id in filaments.first { $0.id == id } }
    }

    func setPartPhoto(_ data: Data) {
        guard let id = images.importImage(data: data, kind: .product) else { return }
        calculator.job.imageID = id
        pruneImages()
    }

    func removePartPhoto() {
        calculator.job.imageID = nil
        pruneImages()
    }

    /// Item de orçamento para uma peça calculada (mesmas regras do Mac).
    func proposalItem(for quote: QuoteRecord) -> ProposalItem? {
        guard Self.canAddToProposal(quote), let price = quote.result.suggestedPrice else { return nil }
        let name = quote.job.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProposalItem(
            name: name.isEmpty ? "Peça sem nome" : name, unitPrice: price,
            sourceQuoteID: parts.contains { $0.id == quote.id } ? quote.id : nil,
            imageID: quote.job.imageID, filamentID: quote.job.filamentID, filamentName: quote.job.filamentName,
            gramsPerUnit: FilamentUsage.gramsPerUnit(job: quote.job))
    }

    /// Adiciona peças (uma unidade de cada, as sem preço são ignoradas) a um orçamento novo
    /// (`proposalID` nil) ou existente. Devolve o orçamento gravado, ou nil se nada entrou.
    @discardableResult
    func addParts(_ quotes: [QuoteRecord], toProposal proposalID: UUID?) -> ProposalRecord? {
        let items = quotes.compactMap(proposalItem(for:))
        guard !items.isEmpty else { return nil }
        var proposal: ProposalRecord
        if let proposalID {
            guard let saved = proposals.first(where: { $0.id == proposalID }) else { return nil }
            proposal = saved
        } else {
            proposal = ProposalRecord(defaultsFrom: company)
        }
        proposal.items.append(contentsOf: items)
        saveProposal(proposal)
        return proposals.first { $0.id == proposal.id }
    }

    /// Adiciona a peça em cálculo a um orçamento, sem salvá-la no histórico de peças.
    @discardableResult
    func addCurrentCalculation(toProposal proposalID: UUID?) -> ProposalRecord? {
        // Cálculo avulso: não fica vinculado a um registro do histórico.
        addParts([QuoteRecord(job: calculator.job, settings: settings, result: calculator.result)], toProposal: proposalID)
    }

    /// Carrega a peça salva no cálculo atual.
    func useQuoteAsBase(_ quote: QuoteRecord) { calculator.load(quote.job) }

    // MARK: - Filamentos

    func saveFilament(_ filament: Filament) {
        upsert(filament, in: &filaments)
        filamentsStore.save(filaments)
        // Mantém a peça em cálculo e o filamento padrão alinhados ao rolo editado.
        if calculator.job.filamentID == filament.id { useFilament(filament) }
        if settings.defaultFilamentID == filament.id {
            settings.spoolPrice = filament.price
            settings.spoolWeight = filament.netWeight
            saveSettings()
        }
    }

    /// Define o filamento padrão (nil = valores manuais, que ficam como estão).
    func setDefaultFilament(_ filament: Filament?) {
        settings.defaultFilamentID = filament?.id
        if let filament {
            settings.spoolPrice = filament.price
            settings.spoolWeight = filament.netWeight
        }
        saveSettings()
    }

    @discardableResult
    func duplicateFilament(_ filament: Filament) -> Filament? {
        var copy = filament
        copy.id = UUID()
        copy.createdAt = .now
        copy.remainingWeight = copy.netWeight
        filaments.insert(copy, at: 0)
        filamentsStore.save(filaments)
        return copy
    }

    /// Baixas já feitas em um rolo, das mais recentes para as mais antigas.
    func stockHistory(for filamentID: UUID) -> [(proposal: ProposalRecord, deduction: StockDeduction)] {
        proposals.flatMap { p in p.stockDeductions.filter { $0.filamentID == filamentID }.map { (p, $0) } }
            .sorted { $0.deduction.date > $1.deduction.date }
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

    /// Mantém só as imagens usadas por peças, orçamentos, pela peça em cálculo e pelo logo.
    func pruneImages() {
        var ids = Set<UUID>()
        for proposal in proposals { ids.formUnion(proposal.items.compactMap(\.imageID)) }
        ids.formUnion(parts.compactMap(\.job.imageID))
        if let current = calculator.job.imageID { ids.insert(current) }
        if let logo = company.logoImageID { ids.insert(logo) }
        images.prune(keeping: ids)
    }

    private func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
    }
}
