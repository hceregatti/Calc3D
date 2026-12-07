import Calc3DCore
import Calc3DShared
import Foundation
import Observation

/// Estado do app iPhone: os mesmos registros do Mac, gravados em arquivos JSON no
/// `Application Support` (e não em `UserDefaults`, por causa do tamanho).
enum ProposalAction: Equatable {
    case new
    case open(UUID)
}

/// Abas do app, na ordem da barra.
enum AppTab: Int {
    case home, calculate, parts, proposals, more
}

@MainActor
@Observable
final class AppModel {
    private(set) var parts: [QuoteRecord]
    /// Peça salva em edição na aba Calcular; nil = cálculo novo.
    private(set) var editingPartID: UUID?

    var editingPart: QuoteRecord? {
        editingPartID.flatMap { id in parts.first { $0.id == id } }
    }
    private(set) var proposals: [ProposalRecord]
    private(set) var filaments: [Filament]
    /// Parâmetros fixos e perfil da empresa: edite e chame `saveSettings()` / `saveCompany()`.
    var settings: ShopSettings {
        didSet { if settings != oldValue { calculator.settings = settings } }
    }
    var company: CompanyProfile
    /// Últimos valores gravados: a diferença para `settings`/`company` são edições ainda não salvas.
    private(set) var lastSavedSettings: ShopSettings
    private(set) var lastSavedCompany: CompanyProfile
    /// Cálculo da aba "Calcular" (a peça em edição fica salva entre aberturas do app).
    let calculator: PartCalculator

    var appearance: AppearanceMode {
        didSet { defaults.set(appearance.rawValue, forKey: AppearanceMode.defaultsKey) }
    }

    let images: PhoneImageStore
    /// Chamado depois de cada gravação de dados sincronizáveis; não dispara enquanto uma
    /// sincronização aplica seu resultado.
    @ObservationIgnored var onLocalDataChange: (() -> Void)?

    /// Pedido de outras telas (Início) para a aba Orçamentos: criar ou abrir um orçamento.
    var pendingProposalAction: ProposalAction?
    /// Aba aberta (índice de `AppTab`).
    var selectedTab: Int = UserDefaults.standard.integer(forKey: "calc3d.initialTab")
    /// Catálogo de modelos 3D da pasta compartilhada.
    @ObservationIgnored private(set) lazy var catalog = CatalogModel(app: self)
    /// Sincronização com o Mac pela pasta do iCloud Drive.
    @ObservationIgnored private(set) lazy var sync = SyncController(app: self)
    /// Cálculo de peça aberto dentro do editor de orçamento (suas imagens não podem ser limpas).
    var partDraft: PartCalculator?
    /// Imagens do orçamento em edição, ainda não salvo.
    var protectedImageIDs: Set<UUID> = []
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
        let loadedCompany = parametersStore.loadCompany()
        company = loadedCompany
        lastSavedSettings = loadedSettings
        lastSavedCompany = loadedCompany
        calculator = PartCalculator(job: parametersStore.loadJob(), settings: loadedSettings)
        appearance = AppearanceMode(rawValue: defaults.string(forKey: AppearanceMode.defaultsKey) ?? "") ?? .system
        let store = parametersStore
        calculator.onJobChange = { job in store.save(job) }
    }

    // MARK: - Peças

    func savePart(_ part: QuoteRecord) {
        upsert(part, in: &parts)
        parts.sort { $0.savedAt > $1.savedAt }
        quotesStore.save(parts); didChange()
    }

    /// Renomeia a peça salva (o nome fica no `job`, que é imutável no registro).
    func renamePart(_ part: QuoteRecord, to name: String) {
        var job = part.job
        job.name = name
        savePart(QuoteRecord(id: part.id, savedAt: part.savedAt, job: job, settings: part.settings, result: part.result))
    }

    func deletePart(_ part: QuoteRecord) {
        if editingPartID == part.id { editingPartID = nil }
        parts.removeAll { $0.id == part.id }
        quotesStore.save(parts); didChange()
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
        proposalsStore.save(proposals); didChange()
    }

    /// Reserva o próximo número sem gravar edições pendentes do perfil.
    private func takeNextProposalNumber() -> Int {
        let number = max(lastSavedCompany.nextProposalNumber, 1)
        let wasInSync = company.nextProposalNumber == lastSavedCompany.nextProposalNumber
        lastSavedCompany.nextProposalNumber = number + 1
        parametersStore.save(lastSavedCompany); didChange()
        if wasInSync { company.nextProposalNumber = number + 1 }
        return number
    }

    func deleteProposal(_ proposal: ProposalRecord) {
        proposals.removeAll { $0.id == proposal.id }
        proposalsStore.save(proposals); didChange()
        pruneImages()
    }

    // MARK: - Situação dos orçamentos

    /// Orçamentos salvos de uma situação, na ordem mais útil para cada uma.
    func proposals(in status: ProposalStatus, now: Date = .now) -> [ProposalRecord] {
        let list = proposals.filter { $0.status(now: now) == status }
        switch status {
        case .waiting: return list.sorted { ($0.validUntil ?? .distantFuture) < ($1.validUntil ?? .distantFuture) }
        case .expired: return list.sorted { ($0.validUntil ?? .distantPast) > ($1.validUntil ?? .distantPast) }
        case .sold: return list.sorted { ($0.saleConfirmedAt ?? .distantPast) > ($1.saleConfirmedAt ?? .distantPast) }
        }
    }

    func proposalsTotal(in status: ProposalStatus, now: Date = .now) -> Double {
        proposals(in: status, now: now).compactMap(\.total).reduce(0, +)
    }

    /// Orçamento novo com os padrões de "Personalizar orçamento" (o número vem ao salvar).
    func newProposalDraft() -> ProposalRecord { ProposalRecord(defaultsFrom: company) }

    private func saved(_ id: UUID) -> ProposalRecord? { proposals.first { $0.id == id } }

    /// Confirma a venda. Com `deductStock`, desconta o consumo dos rolos (uma única vez: se o
    /// orçamento já tem baixa, ela não se repete).
    @discardableResult
    func confirmSale(for proposal: ProposalRecord, deductStock: Bool) -> ProposalRecord? {
        var proposal = proposal
        if deductStock && !proposal.hasStockDeduction {
            let deductions = FilamentUsage.deduct(proposal.filamentRequirements, from: &filaments)
            if !deductions.isEmpty {
                filamentsStore.save(filaments); didChange()
                proposal.stockDeductions = deductions
            }
        }
        proposal.saleConfirmedAt = .now
        saveProposal(proposal)
        return saved(proposal.id)
    }

    /// Desfaz a venda (a baixa de estoque, se houver, continua até ser estornada).
    @discardableResult
    func reopenProposal(_ proposal: ProposalRecord) -> ProposalRecord? {
        var proposal = proposal
        proposal.saleConfirmedAt = nil
        saveProposal(proposal)
        return saved(proposal.id)
    }

    /// Renova a validade a partir de hoje (salvar reinicia a contagem).
    @discardableResult
    func renewProposal(_ proposal: ProposalRecord) -> ProposalRecord? {
        saveProposal(proposal)
        return saved(proposal.id)
    }

    @discardableResult
    func deductStock(for proposal: ProposalRecord) -> ProposalRecord? {
        guard !proposal.hasStockDeduction else { return saved(proposal.id) }
        var proposal = proposal
        let deductions = FilamentUsage.deduct(proposal.filamentRequirements, from: &filaments)
        guard !deductions.isEmpty else { return saved(proposal.id) }
        filamentsStore.save(filaments); didChange()
        proposal.stockDeductions = deductions
        saveProposal(proposal)
        return saved(proposal.id)
    }

    /// Devolve aos rolos o que o orçamento tinha baixado.
    @discardableResult
    func revertStock(for proposal: ProposalRecord) -> ProposalRecord? {
        guard proposal.hasStockDeduction else { return saved(proposal.id) }
        var proposal = proposal
        FilamentUsage.revert(proposal.stockDeductions, in: &filaments)
        filamentsStore.save(filaments); didChange()
        proposal.stockDeductions = []
        saveProposal(proposal)
        return saved(proposal.id)
    }

    // MARK: - PDF e resumo

    /// Gera o PDF do orçamento (com os dados da empresa salvos) num arquivo temporário.
    func exportProposalPDF(_ proposal: ProposalRecord) throws -> URL {
        try PDFShare.makePDF(proposal: proposal, company: company, images: images)
    }

    /// Texto para copiar e colar (WhatsApp, e-mail).
    static func proposalSummary(_ proposal: ProposalRecord, company: CompanyProfile) -> String {
        let title = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var head = "Orçamento" + (proposal.formattedNumber.map { " Nº \($0)" } ?? "")
        if !title.isEmpty { head += ": \(title)" }
        var lines = [head]
        let customer = proposal.customerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customer.isEmpty { lines.append("Cliente: \(customer)") }
        for item in proposal.items {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append("• \(item.quantity) × \(name.isEmpty ? "Item sem nome" : name): \(item.subtotal.map(Currency.format) ?? "—")")
        }
        if proposal.shipping > 0 { lines.append("Frete: \(Currency.format(proposal.shipping))") }
        if proposal.discount > 0 { lines.append("Desconto: − \(Currency.format(proposal.discount))") }
        lines.append("Total: \(proposal.total.map(Currency.format) ?? "—")")
        if let until = proposal.validUntil {
            lines.append("Válido até \(until.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Currency.locale)))")
        }
        let name = company.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { lines.append(name) }
        return lines.joined(separator: "\n")
    }

    // MARK: - Calcular peça

    /// Preço utilizável (finito e >= 0): só então a peça entra em orçamentos.
    static func canAddToProposal(_ quote: QuoteRecord) -> Bool {
        quote.result.suggestedPrice.map { $0.isFinite && $0 >= 0 } ?? false
    }

    func newJob() {
        editingPartID = nil
        calculator.load(.defaults)
    }

    /// Peça já salva idêntica à em cálculo (nome, preço e parâmetros); nil na edição ou se não houver.
    var duplicateOfCurrentPart: QuoteRecord? {
        editingPart == nil ? calculator.snapshot.duplicate(in: parts) : nil
    }

    /// Salva a peça em cálculo no histórico. Em edição ou se já houver uma idêntica salva
    /// (o app avisa antes), sobrescreve a existente em vez de criar outra.
    @discardableResult
    func saveCurrentPart() -> QuoteRecord {
        var part = calculator.snapshot
        if let original = editingPart ?? duplicateOfCurrentPart {
            // Edição: sobrescreve a mesma peça (mesmo id e data), sem tocar nos orçamentos já criados.
            part = QuoteRecord(id: original.id, savedAt: original.savedAt, job: part.job,
                               settings: part.settings, result: part.result)
        }
        savePart(part)
        return part
    }

    /// Salva a peça em cálculo no histórico e devolve o formulário ao padrão, pronto para a próxima.
    @discardableResult
    func saveCurrentPartAndReset() -> QuoteRecord {
        let part = saveCurrentPart()
        newJob()
        return part
    }

    func useFilament(_ filament: Filament?, in calc: PartCalculator? = nil) {
        let calc = calc ?? calculator
        calc.job.filamentID = filament?.id
        calc.job.filamentName = filament?.displayName
        calc.job.filamentPricePerGram = filament?.pricePerGram
    }

    func filament(withID id: UUID?) -> Filament? {
        id.flatMap { id in filaments.first { $0.id == id } }
    }

    func setPartPhoto(_ data: Data, in calc: PartCalculator? = nil) {
        guard let id = images.importImage(data: data, kind: .product) else { return }
        (calc ?? calculator).job.imageID = id
        pruneImages()
    }

    func removePartPhoto(in calc: PartCalculator? = nil) {
        (calc ?? calculator).job.imageID = nil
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
    func useQuoteAsBase(_ quote: QuoteRecord) {
        editingPartID = nil
        calculator.load(quote.job)
    }

    /// Abre a peça salva na aba Calcular; salvar sobrescreve a mesma peça.
    func editPart(_ part: QuoteRecord) {
        calculator.load(part.job)
        editingPartID = part.id
        selectedTab = AppTab.calculate.rawValue
    }

    // MARK: - Filamentos

    func saveFilament(_ filament: Filament) {
        upsert(filament, in: &filaments)
        filamentsStore.save(filaments); didChange()
        // Mantém a peça em cálculo e o filamento padrão alinhados ao rolo editado.
        if calculator.job.filamentID == filament.id { useFilament(filament) }
        if settings.defaultFilamentID == filament.id {
            settings.spoolPrice = filament.price
            settings.spoolWeight = filament.netWeight
            persistSettingsChange { $0.spoolPrice = filament.price; $0.spoolWeight = filament.netWeight }
        }
    }

    /// Grava uma alteração nos parâmetros já salvos sem salvar outras edições pendentes.
    private func persistSettingsChange(_ change: (inout ShopSettings) -> Void) {
        var saved = lastSavedSettings
        change(&saved)
        parametersStore.save(saved); didChange()
        lastSavedSettings = saved
    }

    /// Define o filamento padrão (nil = valores manuais, que ficam como estão).
    func setDefaultFilament(_ filament: Filament?) {
        settings.defaultFilamentID = filament?.id
        if let filament {
            settings.spoolPrice = filament.price
            settings.spoolWeight = filament.netWeight
        }
        persistSettingsChange {
            $0.defaultFilamentID = filament?.id
            if let filament { $0.spoolPrice = filament.price; $0.spoolWeight = filament.netWeight }
        }
    }

    @discardableResult
    func duplicateFilament(_ filament: Filament) -> Filament? {
        var copy = filament
        copy.id = UUID()
        copy.createdAt = .now
        copy.remainingWeight = copy.netWeight
        filaments.insert(copy, at: 0)
        filamentsStore.save(filaments); didChange()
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
        filamentsStore.save(filaments); didChange()
        if settings.defaultFilamentID == filament.id {
            settings.defaultFilamentID = nil
            persistSettingsChange { $0.defaultFilamentID = nil }
        }
    }

    // MARK: - Parâmetros e perfil

    var settingsHaveUnsavedChanges: Bool { settings != lastSavedSettings }
    var companyHasUnsavedChanges: Bool { company != lastSavedCompany }

    func saveSettings() {
        parametersStore.save(settings); didChange()
        lastSavedSettings = settings
    }

    /// Restaura tudo ao padrão: parâmetros (inclusive moeda e unidade de peso) e as preferências
    /// do aparelho (aparência e cor de destaque). Os parâmetros só valem depois de salvar.
    func resetSettings() {
        settings = ShopSettings.defaults
        appearance = .system
        AccentStore.shared.hex = nil
    }

    func saveCompany() {
        parametersStore.save(company); didChange()
        lastSavedCompany = company
        pruneImages()
    }

    /// Volta pagamento, prazo, validade, observações e rodapé aos textos sugeridos.
    func resetCompanyDefaults() {
        let defaults = CompanyProfile.defaults
        company.defaultValidityDays = defaults.defaultValidityDays
        company.defaultPaymentTerms = defaults.defaultPaymentTerms
        company.defaultDeliveryTime = defaults.defaultDeliveryTime
        company.defaultNotes = defaults.defaultNotes
        company.footerText = defaults.footerText
    }

    /// Aplica a cor do PDF se `text` for um `#RRGGBB` válido; devolve se foi aceita.
    @discardableResult
    func setAccentHex(_ text: String) -> Bool {
        guard let hex = AccentColor.normalized(text) else { return false }
        company.accentHex = hex
        return true
    }

    func setCompanyLogo(_ data: Data) {
        guard let id = images.importImage(data: data, kind: .logo) else { return }
        company.logoImageID = id
        pruneImages()
    }

    // MARK: - Sincronização

    private func didChange() { onLocalDataChange?() }

    /// Dados gravados (sem edições pendentes de parâmetros/perfil) que entram na sincronização.
    var syncLocalData: LocalData {
        LocalData(parts: parts, proposals: proposals, filaments: filaments,
                  settings: lastSavedSettings, company: lastSavedCompany)
    }

    /// Grava o resultado de uma sincronização e atualiza a tela. Edições pendentes de
    /// parâmetros/perfil são preservadas: só são substituídas se não houver alteração pendente.
    func applySyncedData(_ data: LocalData) {
        let hook = onLocalDataChange
        onLocalDataChange = nil
        defer { onLocalDataChange = hook }

        let newParts = data.parts.sorted { $0.savedAt > $1.savedAt }
        if newParts != parts {
            parts = newParts
            quotesStore.save(parts)
        }
        let newProposals = data.proposals.sorted { $0.updatedAt > $1.updatedAt }
        if newProposals != proposals {
            proposals = newProposals
            proposalsStore.save(proposals)
        }
        if data.filaments != filaments {
            filaments = data.filaments
            filamentsStore.save(filaments)
        }
        if data.settings != lastSavedSettings {
            let hadPending = settingsHaveUnsavedChanges
            parametersStore.save(data.settings)
            lastSavedSettings = data.settings
            if !hadPending { settings = data.settings }
        }
        if data.company != lastSavedCompany {
            let hadPending = companyHasUnsavedChanges
            parametersStore.save(data.company)
            lastSavedCompany = data.company
            if !hadPending { company = data.company }
        }
        pruneImages()
    }

    // MARK: - Imagens

    /// Mantém só as imagens usadas por peças, orçamentos, pela peça em cálculo e pelo logo.
    func pruneImages() {
        var ids = Set<UUID>()
        for proposal in proposals { ids.formUnion(proposal.items.compactMap(\.imageID)) }
        ids.formUnion(parts.compactMap(\.job.imageID))
        if let current = calculator.job.imageID { ids.insert(current) }
        if let draft = partDraft?.job.imageID { ids.insert(draft) }
        ids.formUnion(protectedImageIDs)
        if let logo = company.logoImageID { ids.insert(logo) }
        if let logo = lastSavedCompany.logoImageID { ids.insert(logo) }
        images.prune(keeping: ids)
    }

    private func upsert<T: Identifiable>(_ item: T, in list: inout [T]) {
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
    }
}
