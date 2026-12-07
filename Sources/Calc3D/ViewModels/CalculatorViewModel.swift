import AppKit
import Calc3DCore
import Calc3DShared
import Observation
import SwiftUI

/// Telas disponíveis na barra lateral.
enum Screen: String, CaseIterable, Identifiable {
    case home
    case printJob
    case parts
    case filaments
    case catalog
    case proposals
    case settings
    case company

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Início"
        case .printJob: "Calcular peça"
        case .parts: "Peças"
        case .filaments: "Filamentos"
        case .catalog: "Catálogo"
        case .proposals: "Orçamentos"
        case .settings: "Parâmetros fixos"
        case .company: "Personalizar orçamento"
        }
    }

    var subtitle: String {
        switch self {
        case .home: "Visão geral e atalhos"
        case .printJob: "Dados da impressão e preço"
        case .parts: "Histórico de cálculos de peças"
        case .filaments: "Biblioteca de rolos e preços"
        case .catalog: "Modelos compartilhados"
        case .proposals: "Orçamentos com várias peças"
        case .settings: "Máquina, energia, custos e taxas"
        case .company: "Logo, empresa e condições"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .printJob: "cube.fill"
        case .parts: "square.stack.3d.up.fill"
        case .filaments: "cylinder.split.1x2.fill"
        case .catalog: "books.vertical.fill"
        case .proposals: "doc.text.fill"
        case .settings: "gearshape.fill"
        case .company: "paintbrush.fill"
        }
    }

    var color: Color {
        switch self {
        case .home: .blue
        case .printJob: .orange
        case .parts: .purple
        case .filaments: .indigo
        case .catalog: .cyan
        case .proposals: .green
        case .settings: .gray
        case .company: .teal
        }
    }
}

private enum ProposalDraftAction {
    case create
    case open(UUID)
    case addCalculations([QuoteRecord], proposalID: UUID?)
}

@MainActor
@Observable
final class CalculatorViewModel {

    /// Tela selecionada na barra lateral.
    var screen: Screen? = .home

    /// Peças selecionadas no histórico (permite seleção múltipla).
    var selectedQuoteIDs: Set<UUID> = []
    var quotePendingDeletionID: UUID?
    /// Peça já salva idêntica à que o usuário tentou salvar; aguarda decisão de substituir.
    private(set) var duplicateQuoteID: UUID?
    var quoteNameDraftID: UUID?
    var quoteNameDraft = ""

    /// Orçamento selecionado na tela de orçamentos.
    var selectedProposalID: UUID?
    /// Aba da lista de orçamentos: aguardando aprovação, vencidos ou vendas.
    var proposalFilter: ProposalStatus = .waiting
    var proposalDraft: ProposalRecord?
    var proposalPendingDeletionID: UUID?
    var isConfirmingProposalDiscard = false

    /// Seletor de peças do histórico no editor de orçamento.
    var isPickingParts = false {
        didSet {
            guard isPickingParts != oldValue else { return }
            partsPickerSelection = []
            partsPickerSearch = ""
        }
    }
    var partsPickerSelection: Set<UUID> = []
    var partsPickerSearch = ""
    private var pendingProposalDraftAction: ProposalDraftAction?

    /// Parâmetros fixos, compartilhados entre todas as impressões.
    var settings: ShopSettings {
        didSet {
            guard settings != oldValue else { return }
            DisplayPreferences.apply(settings)
            settingsFeedback = nil
            calculator.settings = settings
            partDraft?.settings = settings
        }
    }

    private(set) var lastSavedSettings: ShopSettings

    /// Dados da empresa e padrões dos orçamentos (editados com salvar explícito).
    var companyProfile: CompanyProfile {
        didSet { if companyProfile != oldValue { companyFeedback = nil } }
    }
    private(set) var lastSavedCompanyProfile: CompanyProfile
    private(set) var companyFeedback: String?
    var companyHasUnsavedChanges: Bool { companyProfile != lastSavedCompanyProfile }
    var settingsHaveUnsavedChanges: Bool { settings != lastSavedSettings }
    var proposalHasUnsavedChanges: Bool {
        guard let proposalDraft else { return false }
        guard let saved = proposals.first(where: { $0.id == proposalDraft.id }) else { return true }
        return proposalDraft != saved
    }

    /// Cálculo da tela "Calcular peça" (persistido entre aberturas do app).
    let calculator: PartCalculator

    /// Cálculo de peça aberto dentro do editor de orçamento.
    var partDraft: PartCalculator?
    var partDraftSavesToHistory = true

    var job: PrintJob {
        get { calculator.job }
        set { calculator.job = newValue }
    }

    var result: CostResult { calculator.result }

    private(set) var copyFeedback: String?
    private(set) var quoteFeedback: String?
    private(set) var proposalPDFFeedback: String?
    private(set) var quotes: [QuoteRecord]
    /// Peça salva em edição na calculadora; nil = cálculo novo.
    private(set) var editingQuoteID: UUID?

    var editingQuote: QuoteRecord? {
        editingQuoteID.flatMap { id in quotes.first { $0.id == id } }
    }
    private(set) var proposals: [ProposalRecord]
    /// Biblioteca de filamentos (salva automaticamente a cada alteração).
    var filaments: [Filament] {
        didSet {
            guard filaments != oldValue else { return }
            filamentsStore.save(filaments); onLocalDataChange?()
            syncJobFilament()
            syncDefaultFilament()
        }
    }
    var selectedFilamentID: UUID?

    /// Modo claro/escuro escolhido pelo usuário (padrão: acompanha o sistema).
    var appearance: AppearanceMode {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: AppearanceMode.defaultsKey) }
    }

    // Catálogo compartilhado (pasta sincronizada com outras pessoas).
    var catalogFiles: [CatalogFile] = []
    var selectedCatalogFileID: String?
    var catalogSearch = ""
    var catalogFolderPath: String? {
        didSet { catalogSettings.folderPath = catalogFolderPath }
    }
    var catalogMessage: String?
    var isRefreshingCatalog = false
    /// Dados lidos de cada arquivo já aberto (nil enquanto lê; erro vira mensagem).
    var catalogFileInfo: [String: CatalogFileInfo] = [:]
    /// Mesa escolhida em arquivos com mais de uma mesa fatiada.
    var catalogPlateChoice: [String: Int] = [:]
    /// Pré-visualização de cada arquivo já carregada.
    var catalogThumbnails: [String: NSImage] = [:]
    @ObservationIgnored var catalogThumbnailRequests: Set<String> = []
    /// Arquivo aguardando a confirmação para ser excluído da pasta do catálogo.
    var catalogFilePendingDeletionID: String?
    @ObservationIgnored let catalogSettings = CatalogSettingsStore()
    var filamentPendingDeletionID: UUID?
    private(set) var settingsFeedback: String?

    @ObservationIgnored private let store: ParametersStore
    @ObservationIgnored private let quotesStore: QuotesStore
    @ObservationIgnored private let proposalsStore: ProposalsStore
    @ObservationIgnored private let filamentsStore: FilamentsStore
    @ObservationIgnored let imageStore: ImageStore

    init(
        store: ParametersStore = ParametersStore(),
        quotesStore: QuotesStore = QuotesStore(),
        proposalsStore: ProposalsStore = ProposalsStore(),
        filamentsStore: FilamentsStore = FilamentsStore(),
        imageStore: ImageStore = ImageStore()
    ) {
        self.store = store
        self.quotesStore = quotesStore
        self.proposalsStore = proposalsStore
        self.filamentsStore = filamentsStore
        let catalogPrefs = CatalogSettingsStore()
        self.catalogFolderPath = catalogPrefs.folderPath
        self.filaments = filamentsStore.load()
        self.appearance = AppearanceMode(rawValue: UserDefaults.standard.string(forKey: AppearanceMode.defaultsKey) ?? "") ?? .system
        self.imageStore = imageStore
        let company = store.loadCompany()
        self.companyProfile = company
        self.lastSavedCompanyProfile = company
        let settings = store.loadSettings()
        let job = store.loadJob()
        DisplayPreferences.apply(settings)
        self.settings = settings
        self.lastSavedSettings = settings
        self.calculator = PartCalculator(job: job, settings: settings)
        self.quotes = quotesStore.load()
        self.proposals = proposalsStore.load()
        calculator.onJobChange = { job in store.save(job) }
        pruneImages()
    }

    // MARK: - Sincronização

    /// Chamado depois de cada gravação de dados sincronizáveis (peças, orçamentos, filamentos,
    /// parâmetros, perfil). Não dispara enquanto uma sincronização aplica seu resultado.
    @ObservationIgnored var onLocalDataChange: (() -> Void)?

    /// Dados gravados (sem edições pendentes de parâmetros/perfil) que entram na sincronização.
    var syncLocalData: LocalData {
        LocalData(parts: quotes, proposals: proposals, filaments: filaments,
                  settings: lastSavedSettings, company: lastSavedCompanyProfile)
    }

    /// Grava o resultado de uma sincronização nas stores e atualiza a tela. Edições pendentes de
    /// parâmetros/perfil (ainda não salvas) são preservadas quando o campo sincronizado não mudou.
    func applySyncedData(_ data: LocalData) {
        let previousChange = onLocalDataChange
        onLocalDataChange = nil
        defer { onLocalDataChange = previousChange }

        if data.parts != quotes {
            quotes = data.parts
            quotesStore.save(quotes)
        }
        if data.proposals != proposals {
            proposals = data.proposals
            proposalsStore.save(proposals)
        }
        if data.filaments != filaments { filaments = data.filaments }
        if data.settings != lastSavedSettings {
            let hadPending = settingsHaveUnsavedChanges
            store.save(data.settings)
            lastSavedSettings = data.settings
            if !hadPending { settings = data.settings }
        }
        if data.company != lastSavedCompanyProfile {
            let hadPending = companyHasUnsavedChanges
            store.save(data.company)
            lastSavedCompanyProfile = data.company
            if !hadPending { companyProfile = data.company }
        }
        pruneImages()
    }

    /// Começa uma nova impressão com os valores padrão, mantendo os parâmetros fixos.
    func newJob() {
        editingQuoteID = nil
        calculator.load(.defaults)
        screen = .printJob
    }

    /// Restaura tudo ao padrão: parâmetros (inclusive moeda e unidade de peso) e as
    /// preferências do aparelho (aparência e cor de destaque).
    func resetSettings() {
        settings = ShopSettings.defaults
        appearance = .system
        AccentStore.shared.hex = nil
    }

    /// Define o filamento padrão a partir da biblioteca (nil = valores manuais, que ficam como estão).
    func setDefaultFilament(_ filament: Filament?) {
        settings.defaultFilamentID = filament?.id
        if let filament {
            settings.spoolPrice = filament.price
            settings.spoolWeight = filament.netWeight
        }
    }

    /// Mantém o filamento padrão alinhado à biblioteca quando o rolo é editado ou excluído.
    /// A alteração também vai para os parâmetros já salvos, sem salvar outras edições pendentes.
    func syncDefaultFilament() {
        guard let id = settings.defaultFilamentID else { return }
        let source = filaments.first { $0.id == id }
        func apply(_ s: inout ShopSettings) {
            guard let source else { s.defaultFilamentID = nil; return }
            s.spoolPrice = source.price
            s.spoolWeight = source.netWeight
        }
        var saved = lastSavedSettings
        apply(&saved)
        if saved != lastSavedSettings {
            store.save(saved); onLocalDataChange?()
            lastSavedSettings = saved
        }
        var current = settings
        apply(&current)
        settings = current
    }

    func saveSettings() {
        guard settingsHaveUnsavedChanges else { return }
        store.save(settings); onLocalDataChange?()
        lastSavedSettings = settings
        settingsFeedback = "Parâmetros salvos ✔"
    }

    func saveCompanyProfile() {
        guard companyHasUnsavedChanges else { return }
        store.save(companyProfile); onLocalDataChange?()
        lastSavedCompanyProfile = companyProfile
        companyFeedback = "Dados salvos ✔"
        pruneImages()
    }

    /// Zera todos os campos da empresa (o número do próximo orçamento é mantido).
    /// Fica como rascunho até o usuário salvar.
    func clearCompanyProfile() {
        var cleared = CompanyProfile.defaults
        cleared.nextProposalNumber = companyProfile.nextProposalNumber
        companyProfile = cleared
    }

    func clearProposalDraftFields() {
        let profile = lastSavedCompanyProfile
        updateProposalDraft { $0.clearFields(defaultsFrom: profile) }
    }

    func resetCompanyDefaults() {
        let defaults = CompanyProfile.defaults
        companyProfile.defaultValidityDays = defaults.defaultValidityDays
        companyProfile.defaultPaymentTerms = defaults.defaultPaymentTerms
        companyProfile.defaultDeliveryTime = defaults.defaultDeliveryTime
        companyProfile.defaultNotes = defaults.defaultNotes
        companyProfile.footerText = defaults.footerText
    }

    func chooseCompanyLogo() {
        guard let id = imageStore.chooseImage(kind: .logo, title: "Escolher logo da empresa") else { return }
        companyProfile.logoImageID = id
    }

    func setCompanyLogo(from url: URL) -> Bool {
        guard let id = imageStore.importImage(from: url, kind: .logo) else { return false }
        companyProfile.logoImageID = id
        return true
    }

    /// Foto da peça em cálculo (a mesma vale no histórico e, ao adicionar, no orçamento).
    func choosePartPhoto(for calculator: PartCalculator) {
        guard let id = imageStore.chooseImage(kind: .product, title: "Escolher foto da peça") else { return }
        calculator.job.imageID = id
        pruneImages()
    }

    func setPartPhoto(from url: URL, for calculator: PartCalculator) -> Bool {
        guard let id = imageStore.importImage(from: url, kind: .product) else { return false }
        calculator.job.imageID = id
        pruneImages()
        return true
    }

    func removePartPhoto(for calculator: PartCalculator) {
        calculator.job.imageID = nil
        pruneImages()
    }

    func chooseProductPhoto(for itemID: UUID) {
        guard let id = imageStore.chooseImage(kind: .product, title: "Escolher foto do produto") else { return }
        updateProposalItem(itemID) { $0.imageID = id }
    }

    func setProductPhoto(for itemID: UUID, from url: URL) -> Bool {
        guard let id = imageStore.importImage(from: url, kind: .product) else { return false }
        updateProposalItem(itemID) { $0.imageID = id }
        return true
    }

    /// Gera um PDF de exemplo com os dados atuais (mesmo não salvos) e abre no Preview.
    func previewSampleProposalPDF() {
        var sample = ProposalRecord(defaultsFrom: companyProfile, title: "Orçamento de exemplo")
        sample.number = companyProfile.nextProposalNumber
        sample.customerName = "Cliente Exemplo"
        sample.customerContact = "(11) 90000-0000 · cliente@exemplo.com"
        sample.items = [
            ProposalItem(name: "Suporte articulado", details: "PLA preto, acabamento fosco", quantity: 2, unitPrice: 45.9),
            ProposalItem(name: "Miniatura personalizada", details: "Resina, pintada à mão", quantity: 1, unitPrice: 120),
        ]
        sample.shipping = 25
        let url = FileManager.default.temporaryDirectory.appending(path: "Calc3D-exemplo.pdf")
        do {
            try ProposalPDFExporter.write(sample, profile: companyProfile, images: imageStore, to: url)
            NSWorkspace.shared.open(url)
            companyFeedback = nil
        } catch {
            companyFeedback = error.localizedDescription
        }
    }

    /// Mantém só as imagens referenciadas por orçamentos salvos, o rascunho e o perfil.
    private func pruneImages() {
        var ids = Set<UUID>()
        for proposal in proposals + [proposalDraft].compactMap({ $0 }) {
            ids.formUnion(proposal.items.compactMap(\.imageID))
        }
        ids.formUnion(quotes.compactMap(\.job.imageID))
        if let id = calculator.job.imageID { ids.insert(id) }
        if let id = partDraft?.job.imageID { ids.insert(id) }
        if let logo = companyProfile.logoImageID { ids.insert(logo) }
        if let logo = lastSavedCompanyProfile.logoImageID { ids.insert(logo) }
        imageStore.prune(keeping: ids)
    }

    func saveQuote() {
        if let original = editingQuote, let index = quotes.firstIndex(where: { $0.id == original.id }) {
            // Edição: sobrescreve a mesma peça (mesmo id e data), sem tocar nos orçamentos já criados.
            quotes[index] = QuoteRecord(id: original.id, savedAt: original.savedAt, job: job, settings: settings, result: result)
            quotesStore.save(quotes); onLocalDataChange?()
            selectedQuoteIDs = [original.id]
            editingQuoteID = nil
            pruneImages()
            showQuoteFeedback("Peça atualizada ✔")
            return
        }
        let quote = QuoteRecord(job: job, settings: settings, result: result)
        if let existing = quote.duplicate(in: quotes) {
            duplicateQuoteID = existing.id
            return
        }
        quotes.insert(quote, at: 0)
        quotesStore.save(quotes); onLocalDataChange?()
        selectedQuoteIDs = [quote.id]
        showQuoteFeedback("Peça salva no histórico ✔")
    }

    var duplicateQuote: QuoteRecord? {
        duplicateQuoteID.flatMap { id in quotes.first { $0.id == id } }
    }

    /// Resolve o aviso de peça repetida: substitui a já salva ou descarta o novo salvamento.
    func resolveDuplicateQuote(replace: Bool) {
        defer { duplicateQuoteID = nil }
        guard replace, let existing = duplicateQuote,
              let index = quotes.firstIndex(where: { $0.id == existing.id }) else { return }
        quotes[index] = QuoteRecord(id: existing.id, savedAt: existing.savedAt, job: job, settings: settings, result: result)
        quotesStore.save(quotes); onLocalDataChange?()
        selectedQuoteIDs = [existing.id]
        pruneImages()
        showQuoteFeedback("Peça substituída ✔")
    }

    func deleteQuote(_ quote: QuoteRecord) {
        quotes.removeAll { $0.id == quote.id }
        if editingQuoteID == quote.id { editingQuoteID = nil }
        quotesStore.save(quotes); onLocalDataChange?()
        selectedQuoteIDs.remove(quote.id)
        pruneImages()
    }

    func updateQuoteNameDraft(_ name: String, for quoteID: UUID) {
        quoteNameDraftID = quoteID
        quoteNameDraft = name
    }

    func quoteNameHasUnsavedChanges(for quote: QuoteRecord) -> Bool {
        guard quoteNameDraftID == quote.id else { return false }
        let name = quoteNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != quote.job.name
    }

    func saveQuoteName(for quote: QuoteRecord) {
        let name = quoteNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let index = quotes.firstIndex(where: { $0.id == quote.id })
        else { return }

        var renamedJob = quote.job
        renamedJob.name = name
        quotes[index] = QuoteRecord(
            id: quote.id,
            savedAt: quote.savedAt,
            job: renamedJob,
            settings: quote.settings,
            result: quote.result
        )
        quotesStore.save(quotes); onLocalDataChange?()
        quoteNameDraftID = quote.id
        quoteNameDraft = name
    }

    func saveProposal(_ proposal: ProposalRecord) {
        var proposal = proposal
        proposal.updatedAt = .now
        if proposal.number == nil {
            proposal.number = takeNextProposalNumber()
        }
        if let index = proposals.firstIndex(where: { $0.id == proposal.id }) {
            proposals[index] = proposal
        } else {
            proposals.insert(proposal, at: 0)
        }
        proposals.sort { $0.updatedAt > $1.updatedAt }
        proposalsStore.save(proposals); onLocalDataChange?()
        selectedProposalID = proposal.id
        proposalFilter = proposal.status()
    }

    /// Reserva o próximo número sequencial sem descartar edições pendentes do perfil.
    private func takeNextProposalNumber() -> Int {
        let number = max(lastSavedCompanyProfile.nextProposalNumber, 1)
        let wasInSync = companyProfile.nextProposalNumber == lastSavedCompanyProfile.nextProposalNumber
        lastSavedCompanyProfile.nextProposalNumber = number + 1
        store.save(lastSavedCompanyProfile); onLocalDataChange?()
        if wasInSync {
            companyProfile.nextProposalNumber = number + 1
        }
        return number
    }

    func requestNewProposalDraft() {
        guard proposalHasUnsavedChanges else {
            createProposalDraft()
            return
        }
        pendingProposalDraftAction = .create
        isConfirmingProposalDiscard = true
    }

    func requestOpenProposal(_ id: UUID) {
        guard proposalDraft?.id != id else { return }
        guard proposalHasUnsavedChanges else {
            openProposalDraft(id)
            return
        }
        pendingProposalDraftAction = .open(id)
        isConfirmingProposalDiscard = true
        selectedProposalID = proposalDraft?.id
    }

    func confirmDiscardProposalDraft() {
        isConfirmingProposalDiscard = false
        guard let action = pendingProposalDraftAction else { return }
        pendingProposalDraftAction = nil
        switch action {
        case .create:
            createProposalDraft()
        case .open(let id):
            openProposalDraft(id)
        case .addCalculations(let calculations, let proposalID):
            appendCalculationsToProposal(calculations, proposalID: proposalID)
        }
    }

    func cancelDiscardProposalDraft() {
        isConfirmingProposalDiscard = false
        pendingProposalDraftAction = nil
        selectedProposalID = proposalDraft?.id
    }

    func createProposalDraft() {
        let proposal = ProposalRecord(defaultsFrom: lastSavedCompanyProfile)
        proposalDraft = proposal
        selectedProposalID = proposal.id
    }

    func updateProposalDraft(_ update: (inout ProposalRecord) -> Void) {
        guard var proposal = proposalDraft else { return }
        update(&proposal)
        proposalDraft = proposal
    }

    /// Adiciona peças do histórico ao orçamento em edição.
    func addQuotesToDraft(_ quotes: [QuoteRecord]) {
        let items = quotes.compactMap(proposalItem(for:))
        guard !items.isEmpty else { return }
        updateProposalDraft { $0.items.append(contentsOf: items) }
    }

    /// Peças do histórico, na ordem da lista, que podem entrar em um orçamento.
    func quotes(withIDs ids: Set<UUID>) -> [QuoteRecord] {
        quotes.filter { ids.contains($0.id) }
    }

    static func canAddToProposal(_ quote: QuoteRecord) -> Bool {
        quote.result.suggestedPrice.map { $0.isFinite && $0 >= 0 } ?? false
    }

    /// Cria um orçamento novo (proposalID nil) ou adiciona a um existente.
    func addQuotesToProposal(_ quotes: [QuoteRecord], proposalID: UUID?) {
        let calculations = quotes.filter(Self.canAddToProposal)
        guard !calculations.isEmpty else { return }
        guard proposalHasUnsavedChanges else {
            appendCalculationsToProposal(calculations, proposalID: proposalID)
            return
        }
        pendingProposalDraftAction = .addCalculations(calculations, proposalID: proposalID)
        isConfirmingProposalDiscard = true
    }

    func addCurrentCalculationToProposal(_ proposalID: UUID?) {
        // Cálculo avulso: não fica vinculado a um registro do histórico.
        let calculation = QuoteRecord(job: job, settings: settings, result: result)
        addQuotesToProposal([calculation], proposalID: proposalID)
    }

    private func proposalItem(for quote: QuoteRecord) -> ProposalItem? {
        guard Self.canAddToProposal(quote), let price = quote.result.suggestedPrice else { return nil }
        let name = quote.job.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProposalItem(
            name: name.isEmpty ? "Peça sem nome" : name,
            unitPrice: price,
            sourceQuoteID: quotes.contains { $0.id == quote.id } ? quote.id : nil,
            imageID: quote.job.imageID,
            filamentID: quote.job.filamentID,
            filamentName: quote.job.filamentName,
            gramsPerUnit: FilamentUsage.gramsPerUnit(job: quote.job)
        )
    }

    private func appendCalculationsToProposal(_ calculations: [QuoteRecord], proposalID: UUID?) {
        var proposal: ProposalRecord
        if let proposalID {
            guard let saved = proposals.first(where: { $0.id == proposalID }) else { return }
            proposal = saved
        } else {
            proposal = ProposalRecord(defaultsFrom: lastSavedCompanyProfile)
        }

        let items = calculations.compactMap(proposalItem(for:))
        guard !items.isEmpty else { return }
        proposal.items.append(contentsOf: items)
        saveProposal(proposal)
        proposalDraft = proposals.first(where: { $0.id == proposal.id })
        screen = .proposals
    }

    /// Abre o cálculo completo de uma peça para incluir no orçamento em edição.
    func startPartDraft() {
        guard proposalDraft != nil else { return }
        partDraftSavesToHistory = true
        partDraft = PartCalculator(settings: settings)
    }

    func cancelPartDraft() {
        partDraft = nil
    }

    /// Adiciona a peça calculada ao orçamento e, se escolhido, ao histórico de peças.
    func commitPartDraft() {
        guard let partDraft, partDraft.canPrice else { return }
        let quote = partDraft.snapshot
        if partDraftSavesToHistory {
            quotes.insert(quote, at: 0)
            quotesStore.save(quotes); onLocalDataChange?()
        }
        addQuotesToDraft([quote])
        self.partDraft = nil
    }

    /// Navega até um orçamento salvo, pedindo confirmação se houver edição pendente.
    func showProposal(_ id: UUID) {
        screen = .proposals
        requestOpenProposal(id)
    }

    func startNewProposal() {
        screen = .proposals
        requestNewProposalDraft()
    }

    func showPart(_ id: UUID) {
        selectedQuoteIDs = [id]
        screen = .parts
    }

    func updateProposalItem(_ id: UUID, update: (inout ProposalItem) -> Void) {
        updateProposalDraft { proposal in
            guard let index = proposal.items.firstIndex(where: { $0.id == id }) else { return }
            update(&proposal.items[index])
            proposal.items[index].quantity = min(max(1, proposal.items[index].quantity), ProposalItem.maxQuantity)
        }
    }

    func deleteProposalItem(_ id: UUID) {
        updateProposalDraft { $0.items.removeAll { $0.id == id } }
    }

    func exportProposalPDF(_ proposal: ProposalRecord) {
        let panel = NSSavePanel()
        panel.title = "Exportar orçamento em PDF"
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        let baseName = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = proposal.formattedNumber.map { "Orcamento \($0) - " } ?? ""
        panel.nameFieldStringValue = prefix + (baseName.isEmpty ? "Orcamento" : baseName) + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try ProposalPDFExporter.write(proposal, profile: lastSavedCompanyProfile, images: imageStore, to: url)
            proposalPDFFeedback = "PDF salvo: \(url.lastPathComponent)"
        } catch {
            proposalPDFFeedback = error.localizedDescription
        }
    }

    func saveProposalDraft() {
        guard let proposalDraft else { return }
        saveProposal(proposalDraft)
        self.proposalDraft = proposals.first(where: { $0.id == proposalDraft.id })
        pruneImages()
    }

    private func openProposalDraft(_ id: UUID) {
        guard let proposal = proposals.first(where: { $0.id == id }) else { return }
        proposalDraft = proposal
        selectedProposalID = proposal.id
        proposalFilter = proposal.status()
    }

    func deleteProposal(_ proposal: ProposalRecord) {
        proposals.removeAll { $0.id == proposal.id }
        proposalsStore.save(proposals); onLocalDataChange?()
        if selectedProposalID == proposal.id {
            selectedProposalID = proposals.first?.id
        }
        if proposalDraft?.id == proposal.id {
            proposalDraft = nil
            partDraft = nil
        }
        pruneImages()
    }

    /// Reutiliza os dados da peça, sem substituir os parâmetros fixos atuais.
    /// Guarda uma cópia de peça (ex.: vinda do catálogo) no histórico.
    func addQuoteToHistory(_ quote: QuoteRecord) {
        quotes.insert(quote, at: 0)
        quotesStore.save(quotes); onLocalDataChange?()
        selectedQuoteIDs = [quote.id]
    }

    func useQuoteAsBase(_ quote: QuoteRecord) {
        editingQuoteID = nil
        calculator.load(quote.job)
        screen = .printJob
    }

    /// Abre a peça salva na calculadora; "Salvar alterações" sobrescreve a mesma peça.
    func editQuote(_ quote: QuoteRecord) {
        calculator.load(quote.job)
        editingQuoteID = quote.id
        screen = .printJob
    }

    /// Sai do modo edição sem alterar a peça salva e volta ao cálculo em branco.
    func cancelQuoteEdit() {
        newJob()
    }

    func copySummary() {
        let text = QuoteSummary.text(for: result, job: job)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        showCopyFeedback("Orçamento copiado ✔")
    }

    private func showCopyFeedback(_ message: String) {
        copyFeedback = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            self?.copyFeedback = nil
        }
    }

    func showQuoteFeedback(_ message: String) {
        quoteFeedback = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            self?.quoteFeedback = nil
        }
    }
}
