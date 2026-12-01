import Calc3DCore
import Calc3DShared
import PhotosUI
import SwiftUI

/// Editor de orçamento (cliente, itens, ajustes, condições, estoque, situação, PDF).
/// Apresentado em tela cheia: Cancelar pergunta antes de descartar alterações.
struct ProposalEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: ProposalDraft
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var confirmSaleDialog = false
    @State private var showPartPicker = false
    @State private var showNewPart = false
    @State private var shareURL: URL?
    @State private var feedback: String?
    @State private var failure: String?

    private var proposal: ProposalRecord { draft.proposal }
    private var savedRecord: ProposalRecord? { model.proposals.first { $0.id == proposal.id } }
    private var isSaved: Bool { savedRecord != nil }

    var body: some View {
        Form {
            Section("Orçamento") {
                LabeledContent("Número", value: proposal.formattedNumber.map { "Nº \($0)" } ?? "Definido ao salvar")
                TextField("Título do orçamento", text: text(\.title)).frame(minHeight: Theme.minTouch)
            }
            if isSaved { statusSection }

            Section("Cliente") {
                TextField("Nome ou empresa", text: text(\.customerName)).frame(minHeight: Theme.minTouch)
                TextField("CPF / CNPJ", text: Binding(
                    get: { proposal.customerDocument },
                    set: { value in draft.update { $0.customerDocument = TextMask.cpfCnpj(value) } }))
                    .keyboardType(.numberPad).frame(minHeight: Theme.minTouch)
                TextField("Telefone / e-mail", text: Binding(
                    get: { proposal.customerContact },
                    set: { value in draft.update { $0.customerContact = TextMask.phone(value) } }))
                    .frame(minHeight: Theme.minTouch)
                TextField("Endereço", text: text(\.customerAddress), axis: .vertical).lineLimit(1...3)
            }

            Section {
                if proposal.items.isEmpty {
                    ContentUnavailableView("Nenhuma peça", systemImage: "cube",
                                           description: Text("Calcule uma nova peça ou adicione peças do histórico."))
                }
                ForEach(proposal.items) { item in
                    ProposalItemEditor(item: item, draft: draft)
                }
                Button { startNewPart() } label: {
                    Label("Calcular nova peça…", systemImage: "plus.circle.fill").frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                Button { showPartPicker = true } label: {
                    Label("Adicionar do histórico…", systemImage: "square.stack.3d.up.fill")
                        .frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                .disabled(model.parts.isEmpty)
            } header: { Text("Peças e itens") } footer: {
                Text("Os valores ficam copiados no orçamento: alterar ou excluir a peça no histórico não muda este documento.")
            }

            if isSaved || !proposal.filamentRequirements.isEmpty { stockSection }

            Section {
                LabeledContent("Subtotal dos itens", value: proposal.itemsTotal.map(Currency.format) ?? "Total excede o limite")
                moneyRow("Frete", \.shipping)
                moneyRow("Desconto", \.discount)
                LabeledContent("Total do orçamento", value: proposal.total.map(Currency.format) ?? "Total excede o limite")
                    .font(.title3.bold())
            }

            Section {
                Stepper(value: Binding(
                    get: { proposal.validityDays },
                    set: { value in draft.update { $0.validityDays = min(max(value, 0), 365) } }), in: 0...365) {
                    LabeledContent("Validade", value: proposal.validityDays == 0 ? "Sem validade" : "\(proposal.validityDays) dias")
                }
                .frame(minHeight: Theme.minTouch)
                TextField("Forma de pagamento", text: text(\.paymentTerms), axis: .vertical).lineLimit(1...4)
                TextField("Prazo de entrega", text: text(\.deliveryTime), axis: .vertical).lineLimit(1...3)
                TextField("Observações", text: text(\.notes), axis: .vertical).lineLimit(2...6)
            } header: { Text("Condições") } footer: {
                Text("Novos orçamentos começam com os padrões de “Personalizar orçamento”. Campos vazios não aparecem no PDF.")
            }

            Section {
                Button { exportPDF() } label: { Label("Gerar PDF", systemImage: "arrow.down.doc.fill") }
                    .disabled(!canExport)
                Button {
                    UIPasteboard.general.string = AppModel.proposalSummary(proposal, company: model.company)
                    feedback = "Resumo copiado ✔"
                } label: { Label("Copiar resumo", systemImage: "doc.on.doc") }
                    .disabled(proposal.items.isEmpty)
                if !canExport && !proposal.items.isEmpty {
                    Text("Salve o orçamento antes de gerar o PDF.").font(.footnote).foregroundStyle(Theme.muted)
                }
                if let feedback { Text(feedback).font(.callout).foregroundStyle(Theme.success) }
                if let failure { Text(failure).font(.callout).foregroundStyle(Theme.danger) }
                Button { draft.update { $0.clearFields(defaultsFrom: model.lastSavedCompany) } } label: {
                    Label("Limpar campos", systemImage: "eraser").frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                if isSaved {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Excluir orçamento", systemImage: "trash.fill").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                }
            }
        }
        .themedForm()
        .scrollDismissesKeyboard(.interactively)
        .keyboardNavigation()
        .navigationTitle(proposal.title.isEmpty ? "Novo orçamento" : proposal.title)
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(draft.hasUnsavedChanges)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Fechar") { draft.needsDiscardConfirmation ? (confirmDiscard = true) : close() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { save() }.disabled(!draft.hasUnsavedChanges)
            }
        }
        .onChange(of: proposal.items.compactMap(\.imageID)) { _, ids in model.protectedImageIDs = Set(ids) }
        .onAppear { model.protectedImageIDs = Set(proposal.items.compactMap(\.imageID)) }
        .alert("Confirmar venda", isPresented: $confirmSaleDialog) {
            Button("Confirmar e dar baixa no estoque") { confirmSale(deduct: true) }
            Button("Confirmar sem dar baixa") { confirmSale(deduct: false) }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Dar baixa desconta o filamento deste orçamento do peso restante dos rolos.") }
        .alert("Descartar alterações?", isPresented: $confirmDiscard) {
            Button("Descartar", role: .destructive) { close() }
            Button("Continuar editando", role: .cancel) {}
        } message: { Text("As alterações deste orçamento ainda não foram salvas.") }
        .alert("Excluir orçamento?", isPresented: $confirmDelete) {
            Button("Cancelar", role: .cancel) {}
            Button("Excluir", role: .destructive) {
                if let saved = savedRecord { model.deleteProposal(saved) }
                close()
            }
        } message: { Text("Será removido permanentemente.") }
        .sheet(item: Binding(get: { shareURL.map(ShareItem.init) }, set: { if $0 == nil { shareURL = nil } })) { item in
            ActivityView(items: [item.url]).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showPartPicker) {
            PartsPickerSheet { quotes in
                let items = quotes.compactMap(model.proposalItem(for:))
                draft.update { $0.items.append(contentsOf: items) }
            }
        }
        .sheet(isPresented: $showNewPart, onDismiss: { model.partDraft = nil }) {
            if let calc = model.partDraft {
                NavigationStack {
                    CalculateView(calculator: calc) { quote, alsoSave in
                        if alsoSave { model.savePart(quote) }
                        if let item = model.proposalItem(for: quote) { draft.update { $0.items.append(item) } }
                        showNewPart = false
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { showNewPart = false } } }
                }
            }
        }
    }

    // MARK: - Seções

    private var statusSection: some View {
        let blocked = draft.hasUnsavedChanges
        return Section {
            switch proposal.status() {
            case .waiting:
                statusRow(waitingText, ProposalStatus.waiting.systemImage, Theme.ink2)
                saleButton(blocked: blocked)
            case .expired:
                statusRow("Vencido em \(proposal.validUntil?.formatted(date: .abbreviated, time: .omitted) ?? "—")", ProposalStatus.expired.systemImage, Theme.danger)
                saleButton(blocked: blocked)
                Button { if let r = model.renewProposal(proposal) { draft.markSaved(r) } } label: {
                    Label("Renovar validade", systemImage: "arrow.clockwise").frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                .disabled(blocked)
            case .sold:
                statusRow("Venda confirmada em \((proposal.saleConfirmedAt ?? proposal.updatedAt).formatted(date: .abbreviated, time: .shortened))", ProposalStatus.sold.systemImage, Theme.success)
                Button("Desfazer venda") { if let r = model.reopenProposal(proposal) { draft.markSaved(r) } }
                    .disabled(blocked).frame(minHeight: Theme.minTouch)
            }
            if blocked { Text("Salve as alterações para mudar a situação.").font(.footnote).foregroundStyle(Theme.muted) }
        }
    }

    /// Linha da situação: rótulo à esquerda e o estado (ícone + texto) à direita. Não usa `LabeledContent` com `Label`,
    /// que fazia a linha crescer até quase a altura da tela no iOS.
    private func statusRow(_ text: String, _ systemImage: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("Situação")
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: systemImage)
                Text(text).multilineTextAlignment(.trailing)
            }
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: Theme.minTouch)
    }

    private func saleButton(blocked: Bool) -> some View {
        let canDeduct = !proposal.hasStockDeduction && !proposal.filamentRequirements.isEmpty
            && proposal.filamentRequirements.contains { model.filament(withID: $0.filamentID) != nil }
        return Button {
            if canDeduct { confirmSaleDialog = true } else { confirmSale(deduct: false) }
        } label: {
            Label("Confirmar venda", systemImage: "checkmark.seal.fill").frame(minHeight: Theme.minTouch, alignment: .leading)
        }
        .disabled(blocked)
    }

    private func confirmSale(deduct: Bool) {
        if let r = model.confirmSale(for: proposal, deductStock: deduct) { draft.markSaved(r) }
    }

    private var stockSection: some View {
        let requirements = proposal.filamentRequirements
        let done = proposal.hasStockDeduction
        let changed = done && FilamentUsage.hasChanged(since: proposal.stockDeductions, requirements: requirements)
        return Section {
            ForEach(requirements, id: \.filamentID) { need in
                let filament = model.filament(withID: need.filamentID)
                let shortage = FilamentUsage.shortage(required: need.grams, available: filament?.remainingWeight ?? 0)
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Weight.format(grams: need.grams, unit: model.settings.weightUnit)).monospacedDigit()
                        if !done {
                            if filament == nil {
                                Text("Filamento removido da biblioteca").font(.caption).foregroundStyle(Theme.warn)
                            } else if shortage > 0 {
                                Text("Faltam \(Weight.format(grams: shortage, unit: model.settings.weightUnit))")
                                    .font(.caption).foregroundStyle(Theme.warn)
                            } else if let filament {
                                Text("Disponível: \(Weight.format(grams: filament.remainingWeight, unit: model.settings.weightUnit))")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                } label: { Text(filament?.displayName ?? need.filamentName) }
            }
            if done, let date = proposal.stockDeductions.first?.date {
                Label("Baixa feita em \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
                if changed {
                    Text("As peças mudaram depois da baixa. Estorne a baixa e dê baixa de novo para atualizar o estoque.")
                        .font(.footnote).foregroundStyle(Theme.warn)
                }
                Button("Estornar baixa") { if let r = model.revertStock(for: proposal) { draft.markSaved(r) } }
                    .disabled(draft.hasUnsavedChanges).frame(minHeight: Theme.minTouch)
            } else if isSaved {
                Button {
                    if let r = model.deductStock(for: proposal) { draft.markSaved(r) }
                } label: {
                    Label("Dar baixa no estoque", systemImage: "arrow.down.circle.fill").frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                .disabled(draft.hasUnsavedChanges || requirements.allSatisfy { model.filament(withID: $0.filamentID) == nil })
            }
        } header: { Text("Consumo de filamento") } footer: {
            Text("Peso da mesa com desperdício, dividido pelas peças da mesa, vezes a quantidade. Itens sem filamento da biblioteca não entram.")
        }
    }

    // MARK: - Ações

    private var canExport: Bool { !proposal.items.isEmpty && proposal.total != nil && isSaved && !draft.hasUnsavedChanges }

    private func exportPDF() {
        do {
            shareURL = try model.exportProposalPDF(proposal)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func save() {
        model.saveProposal(draft.proposal)
        if let saved = model.proposals.first(where: { $0.id == draft.proposal.id }) { draft.markSaved(saved) }
        model.pruneImages()
        feedback = "Orçamento salvo ✔"
    }

    private func startNewPart() {
        model.partDraft = PartCalculator(settings: model.settings)
        showNewPart = true
    }

    private func close() {
        model.protectedImageIDs = []
        model.pruneImages()
        dismiss()
    }

    private var waitingText: String {
        guard let days = proposal.daysUntilExpiry() else { return "Aguardando aprovação · sem validade" }
        return days == 0 ? "Aguardando aprovação · vence hoje"
            : "Aguardando aprovação · vence em \(days) \(days == 1 ? "dia" : "dias")"
    }

    private func text(_ keyPath: WritableKeyPath<ProposalRecord, String>) -> Binding<String> {
        Binding(get: { proposal[keyPath: keyPath] }, set: { value in draft.update { $0[keyPath: keyPath] = value } })
    }

    private func moneyRow(_ title: String, _ keyPath: WritableKeyPath<ProposalRecord, Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(model.settings.currency.symbol).foregroundStyle(Theme.muted)
            MaskedNumberInput(title: title, value: Binding(
                get: { proposal[keyPath: keyPath] },
                set: { value in draft.update { $0[keyPath: keyPath] = value } }),
                style: .money, range: 0...1_000_000_000)
                .frame(width: 112)
        }
        .frame(minHeight: Theme.minTouch)
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct ProposalItemEditor: View {
    @Environment(AppModel.self) private var model
    let item: ProposalItem
    let draft: ProposalDraft
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            photoSlot
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Peça ou item", text: binding(\.name)).font(.headline).frame(minHeight: Theme.minTouch)
                    Button(role: .destructive) { draft.update { $0.items.removeAll { $0.id == item.id } } } label: {
                        Image(systemName: "trash").frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remover do orçamento")
                }
                TextField("Descrição (opcional)", text: binding(\.details)).font(.callout)
                Stepper(value: binding(\.quantity), in: 1...ProposalItem.maxQuantity) {
                    Text("Quantidade: \(item.quantity)").monospacedDigit()
                }
                .frame(minHeight: Theme.minTouch)
                HStack {
                    Text("Preço unitário")
                    Spacer()
                    Text(model.settings.currency.symbol).foregroundStyle(Theme.muted)
                    MaskedNumberInput(title: "Preço unitário", value: Binding(
                        get: { item.unitPrice },
                        set: { value in draft.updateItem(item.id) { $0.unitPrice = value } }),
                        style: .money, range: 0...1_000_000_000)
                        .frame(width: 112)
                }
                LabeledContent("Subtotal", value: item.subtotal.map(Currency.format) ?? "Valor excede o limite").font(.callout.bold())
            }
        }
        .padding(.vertical, 6)
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, picked in
            guard let picked else { return }
            Task {
                if let data = try? await picked.loadTransferable(type: Data.self),
                   let id = model.images.importImage(data: data, kind: .product) {
                    model.protectedImageIDs.insert(id)
                    draft.updateItem(item.id) { $0.imageID = id }
                }
                photoItem = nil
            }
        }
    }

    private var photoSlot: some View {
        Menu {
            Button { showPhotoPicker = true } label: { Label("Escolher foto", systemImage: "photo.on.rectangle") }
            if item.imageID != nil {
                Button(role: .destructive) { draft.updateItem(item.id) { $0.imageID = nil } } label: {
                    Label("Remover foto", systemImage: "trash")
                }
            }
        } label: {
            Group {
                if let image = model.images.image(for: item.imageID) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").font(.title2).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 64, height: 64).background(Theme.bg)
            .clipShape(.rect(cornerRadius: Theme.radiusMd, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMd, style: .continuous).strokeBorder(Theme.border))
        }
        .accessibilityLabel("Foto do item")
    }

    private func binding<V>(_ keyPath: WritableKeyPath<ProposalItem, V>) -> Binding<V> {
        Binding(get: { item[keyPath: keyPath] }, set: { value in draft.updateItem(item.id) { $0[keyPath: keyPath] = value } })
    }
}

/// Seleção de várias peças do histórico para incluir no orçamento.
private struct PartsPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let onAdd: ([QuoteRecord]) -> Void
    @State private var selection = Set<UUID>()
    @State private var search = ""

    private var visible: [QuoteRecord] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.parts : model.parts.filter { $0.job.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List(visible) { part in
                let enabled = AppModel.canAddToProposal(part)
                Button {
                    if selection.contains(part.id) { selection.remove(part.id) } else { selection.insert(part.id) }
                } label: {
                    HStack {
                        Image(systemName: selection.contains(part.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selection.contains(part.id) ? Theme.accent : Theme.muted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(part.job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Peça sem nome" : part.job.name)
                            Text(part.savedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text(part.result.suggestedPrice.map(Currency.format) ?? "Sem preço").monospacedDigit()
                    }
                    .frame(minHeight: Theme.minTouch).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
            .searchable(text: $search, prompt: "Buscar peça")
            .navigationTitle("Adicionar do histórico")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selection.count > 1 ? "Adicionar \(selection.count)" : "Adicionar") {
                        onAdd(model.parts.filter { selection.contains($0.id) })
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}
