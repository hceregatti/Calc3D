import Calc3DCore
import Calc3DShared
import SwiftUI

/// Detalhe de uma peça salva, com os parâmetros usados na época do cálculo.
struct PartDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let partID: UUID
    @State private var nameDraft: String?
    @State private var confirmDelete = false
    @State private var feedback: String?

    var body: some View {
        if let part = model.parts.first(where: { $0.id == partID }) {
            Form {
                if let image = model.images.image(for: part.job.imageID) {
                    Section {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 220)
                            .clipShape(.rect(cornerRadius: 12, style: .continuous))
                            .listRowInsets(EdgeInsets())
                    }
                }
                Section("Nome") {
                    TextField("Nome da peça", text: Binding(
                        get: { nameDraft ?? part.job.name }, set: { nameDraft = $0 }))
                        .frame(minHeight: Theme.minTouch)
                    if let draft = nameDraft, draft != part.job.name {
                        Button("Salvar nome") { model.renamePart(part, to: draft); nameDraft = nil }
                    }
                    Text("Salvo em \(part.savedAt.formatted(date: .long, time: .shortened))")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Section {
                    PriceSection(result: part.result)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section("Dados da impressão") {
                    LabeledContent("Peso da mesa", value: Weight.format(grams: part.job.partWeight))
                    LabeledContent("Tempo de impressão", value: "\(NumberMask.format(part.result.printHours)) h")
                    LabeledContent("Peças por mesa", value: "\(part.result.partsPerPlate)")
                    LabeledContent("Custo por peça", value: Currency.format(part.result.unitCost))
                    LabeledContent("Custo da mesa", value: Currency.format(part.result.plateCost))
                }
                Section("Composição do custo por peça") {
                    ForEach(part.result.items) { item in
                        LabeledContent(item.category.title, value: Currency.format(item.amount))
                    }
                    LabeledContent("Total", value: Currency.format(part.result.unitCost)).bold()
                }
                if let c = part.result.saleCharges(settings: part.settings) {
                    Section("Impostos e taxas sobre a venda") {
                        LabeledContent("Impostos (\(SaleChargesFormat.percent(c.taxPercent)))", value: Currency.format(c.tax))
                        LabeledContent("Taxa do marketplace (\(SaleChargesFormat.percent(c.marketplaceFeePercent)))", value: Currency.format(c.marketplaceFee))
                        LabeledContent("Taxa fixa por venda", value: Currency.format(c.fixedFee))
                        LabeledContent("Lucro líquido", value: Currency.format(c.profit))
                        LabeledContent("Preço sugerido", value: Currency.format(c.price)).bold()
                    }
                }
                Section("Parâmetros fixos salvos") {
                    LabeledContent("Filamento", value: Weight.pricePerBulkUnit(
                        perGram: part.job.filamentPricePerGram ?? part.settings.filamentPricePerGram))
                    LabeledContent("Hora de máquina", value: Currency.format(part.settings.machineCostPerHour) + "/h")
                    LabeledContent("Valor da hora", value: Currency.format(part.settings.laborRate) + "/h")
                }
                Section {
                    AddPartsMenu(parts: [part]) { if $0 != nil { feedback = "Adicionado ao orçamento ✔" } }
                        .frame(minHeight: Theme.minTouch)
                    Button { model.editPart(part) } label: {
                        Label("Editar", systemImage: "pencil.circle")
                            .frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    Button { model.useQuoteAsBase(part); feedback = "Carregada na aba Calcular ✔" } label: {
                        Label("Usar como base", systemImage: "arrow.uturn.backward.circle")
                            .frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Excluir peça", systemImage: "trash").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    if let feedback { Text(feedback).font(.callout).foregroundStyle(Theme.success) }
                }
            }
            .themedForm()
            .navigationTitle(part.job.name.isEmpty ? "Peça" : part.job.name)
            .navigationBarTitleDisplayMode(.inline)
            .alert("Excluir peça?", isPresented: $confirmDelete) {
            Button("Cancelar", role: .cancel) {}
                Button("Excluir", role: .destructive) { model.deletePart(part); dismiss() }
            } message: { Text("Orçamentos já criados não mudam.") }
        } else {
            ContentUnavailableView("Peça não encontrada", systemImage: "cube")
        }
    }
}
