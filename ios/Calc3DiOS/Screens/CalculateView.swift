import Calc3DCore
import Calc3DShared
import PhotosUI
import SwiftUI

/// Aba "Calcular": os mesmos campos do Mac, com o preço sempre visível no fim da tela.
struct CalculateView: View {
    @Environment(AppModel.self) private var model
    /// Cálculo em edição: o da aba, ou um próprio quando aberto de dentro de um orçamento.
    let calculator: PartCalculator
    /// Se informado, a tela vira "para orçamento": o botão principal entrega a peça calculada.
    var forProposal: ((QuoteRecord, _ alsoSave: Bool) -> Void)?
    @State private var alsoSaveToHistory = true
    @State private var confirmSave = false
    /// Aviso curto no topo (some sozinho).
    @State private var toast: String?
    @State private var scrollToTop = 0
    /// Com o teclado aberto a barra de preço some (só aparece com o teclado fechado).
    @State private var keyboardVisible = false
    @State private var showImporter = false
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var feedback: String?

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: scrollToTop) { _, _ in withAnimation { proxy.scrollTo("calc-top", anchor: .top) } }
        }
        .overlay(alignment: .top) {
            if let toast {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.success, in: .capsule)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.easeOut(duration: 0.25), value: toast)
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toast == text { toast = nil }
        }
    }

    @ViewBuilder private var content: some View {
        @Bindable var calc = calculator
        let j = $calc.job

        Form {
            if !isForProposal, let editing = model.editingPart {
                Section {
                    Label("Editando “\(editing.job.name.isEmpty ? "peça sem nome" : editing.job.name)”",
                          systemImage: "pencil.circle.fill")
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: Theme.minTouch, alignment: .leading)
                    Button("Cancelar edição") { model.newJob(); feedback = nil }
                        .frame(minHeight: Theme.minTouch, alignment: .leading)
                }
            }
            Section {
                HStack(alignment: .top, spacing: 12) {
                    photoSlot
                    TextField("Nome da peça ou pedido", text: j.name, prompt: Text("Ex.: Suporte de headset"))
                        .frame(minHeight: Theme.minTouch)
                }
                .id("calc-top")
                Button {
                    showImporter = true
                } label: {
                    Label(calc.isImportingModel ? "Lendo arquivo…" : "Importar STL ou 3MF", systemImage: "square.and.arrow.down")
                        .frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                .disabled(calc.isImportingModel)
                Button { calculator.load(.defaults); feedback = nil } label: {
                    Label("Limpar campos", systemImage: "eraser")
                        .frame(minHeight: Theme.minTouch, alignment: .leading)
                }
                if let message = calc.importFeedback {
                    Text(message).font(.footnote)
                        .foregroundStyle(calc.importedWeightNeedsInput || calc.importedTimeNeedsInput || calc.importedWeightIsEstimate
                                         ? Theme.warn : Theme.muted)
                }
            } header: { Text("Identificação") }

            Section {
                filamentPicker
                NumberField(title: "Peso da mesa", value: j.partWeight, unit: "g",
                            hint: calc.importedWeightIsEstimate
                                ? "Estimado pelo volume do modelo (aproximação). Confira o peso no fatiador."
                                : calc.importedWeightNeedsInput ? "Não encontrado no arquivo. Preencha o peso do fatiador."
                                : "Valor do fatiador, somando todas as peças",
                            style: .weight)
                NumberField(title: "Desperdício", value: j.wastePercent, unit: "%",
                            hint: "Purga, skirt/brim e troca de cor (AMS/MMU pode passar de 20%)", range: 0...300)
                NumberField(title: "Horas", value: j.printHours, unit: "h",
                            hint: calc.importedTimeNeedsInput ? "Não encontrado no arquivo. Preencha o tempo do fatiador." : nil)
                NumberField(title: "Minutos", value: j.printMinutes, unit: "min", range: 0...59)
                Stepper(value: j.partsPerPlate, in: 1...999) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Peças por mesa: \(calc.job.partsPerPlate)").monospacedDigit()
                        Text("O custo da mesa é dividido entre as peças").font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                .frame(minHeight: Theme.minTouch)
            } header: { Text("Fatiador") }

            Section {
                NumberField(title: "Preparação", value: j.setupMinutes, unit: "min", hint: "Fatiar, preparar a mesa, retirar a peça")
                NumberField(title: "Pós-processamento", value: j.postProcessingMinutes, unit: "min",
                            hint: "Remover suportes, lixar, pintar")
                NumberField(title: "Insumos desta mesa", value: j.consumablesPerPlate, unit: Currency.symbol,
                            hint: "Cola, lixa, tinta, primer, ímãs, parafusos", style: .money)
            } header: { Text("Trabalho e acabamento") }

            Section {
                NumberField(title: "Margem de lucro", value: j.marginPercent, unit: "%",
                            hint: "Margem sobre o preço, não markup: 40% = custo ÷ 0,60", range: 0...95)
            } header: { Text("Preço") }

            Section {
                ResultsCard(result: calc.result, settings: calc.settings)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                actions
            } header: { Text("Resultado") }
        }
        .themedForm()
        .scrollDismissesKeyboard(.interactively)
        .keyboardNavigation()
        .navigationTitle(isForProposal ? "Peça para o orçamento" : "Calcular peça")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if isForProposal { calculator.load(.defaults) } else { model.newJob() }
                    feedback = nil
                } label: { Label("Nova peça", systemImage: "plus.circle") }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !keyboardVisible { priceBar } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
        .alert(isDuplicatePart ? "Peça já salva" : isEditingPart ? "Salvar alterações?" : "Salvar peça?", isPresented: $confirmSave) {
            Button(isDuplicatePart ? "Substituir" : "Salvar") {
                let wasEditing = isEditingPart
                let wasDuplicate = isDuplicatePart
                model.saveCurrentPartAndReset()
                feedback = nil
                KeyboardNavigator.dismiss()
                showToast(wasEditing ? "Peça atualizada" : wasDuplicate ? "Peça substituída" : "Peça salva no histórico")
                scrollToTop += 1
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            let name = calculator.job.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if isDuplicatePart {
                Text("\(name.isEmpty ? "Esta peça" : "“\(name)”") já está salva com o mesmo valor e os mesmos parâmetros. Deseja substituir a peça já salva?")
            } else {
            Text("\(name.isEmpty ? "A peça em cálculo" : "“\(name)”") \(isEditingPart ? "substituirá a peça salva, sem mudar orçamentos já criados, com o preço de" : "será guardada no histórico com o preço de") \(calculator.result.suggestedPrice.map(Currency.format) ?? "—").")
            }
        }
        .sheet(isPresented: $showImporter) {
            ModelImportPicker { urls in if let url = urls.first { calculator.importModel(from: url) } }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { model.setPartPhoto($0, in: calculator) }.ignoresSafeArea()
        }
        // Fora do Menu: um PhotosPicker dentro do Menu não abre (o menu fecha e leva o seletor junto).
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { model.setPartPhoto(data, in: calculator) }
                photoItem = nil
            }
        }
    }

    // MARK: - Partes

    private var photoSlot: some View {
        Menu {
            Button { showPhotoPicker = true } label: { Label("Escolher da biblioteca", systemImage: "photo.on.rectangle") }
            if CameraPicker.isAvailable {
                Button { showCamera = true } label: { Label("Tirar foto", systemImage: "camera") }
            }
            if calculator.job.imageID != nil {
                Button(role: .destructive) { model.removePartPhoto(in: calculator) } label: { Label("Remover foto", systemImage: "trash") }
            }
        } label: {
            Group {
                if let image = model.images.image(for: calculator.job.imageID) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    VStack(spacing: 2) {
                        Image(systemName: "photo").font(.title2)
                        Text("Foto").font(.caption2)
                    }
                    .foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 72, height: 72)
            .background(Theme.bg)
            .clipShape(.rect(cornerRadius: Theme.radiusMd, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMd, style: .continuous).strokeBorder(Theme.border))
        }
        .accessibilityLabel("Foto da peça")
    }

    private var filamentPicker: some View {
        let job = calculator.job
        let missing = job.filamentID.flatMap { id in model.filament(withID: id) == nil ? id : nil }
        return Picker(selection: Binding<UUID?>(
            get: { job.filamentID },
            set: { model.useFilament(model.filament(withID: $0), in: calculator) }
        )) {
            Text("Padrão dos parâmetros fixos").tag(UUID?.none)
            if let missing { Text("\(job.filamentName ?? "Filamento removido") (removido)").tag(UUID?.some(missing)) }
            ForEach(model.filaments) { Text($0.displayName).tag(UUID?.some($0.id)) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Filamento")
                Text(job.filamentPricePerGram.map { "Preço: " + Weight.pricePerBulkUnit(perGram: $0, unit: model.settings.weightUnit) }
                     ?? "Biblioteca em Mais ▸ Filamentos")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .frame(minHeight: Theme.minTouch)
    }

    private var canPrice: Bool { calculator.canPrice }
    private var isForProposal: Bool { forProposal != nil }
    private var isDuplicatePart: Bool { !isForProposal && model.duplicateOfCurrentPart != nil }
    private var isEditingPart: Bool { !isForProposal && model.editingPart != nil }

    private var actions: some View {
        VStack(spacing: 10) {
            if let forProposal {
                Toggle("Salvar também no histórico de peças", isOn: $alsoSaveToHistory)
                    .frame(minHeight: Theme.minTouch)
                Button { forProposal(calculator.snapshot, alsoSaveToHistory) } label: {
                    Label("Adicionar ao orçamento", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.primary)
                .disabled(!canPrice)
            } else {
            Button { confirmSave = true } label: { Label(isEditingPart ? "Salvar alterações" : "Salvar peça", systemImage: "bookmark.fill") }
                .buttonStyle(.primary)

            Button {
                UIPasteboard.general.string = QuoteSummary.text(for: calculator.result, job: calculator.job)
                feedback = "Resumo copiado ✔"
            } label: { Label("Copiar resumo", systemImage: "doc.on.doc").frame(maxWidth: .infinity, minHeight: Theme.minTouch) }

            Menu {
                Button { addToProposal(nil) } label: { Label("Novo orçamento", systemImage: "plus.rectangle.on.rectangle") }
                if !model.proposals.isEmpty {
                    Section("Orçamentos existentes") {
                        ForEach(model.proposals) { proposal in
                            let title = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
                            Button(title.isEmpty ? "Orçamento sem título" : title) { addToProposal(proposal.id) }
                        }
                    }
                }
            } label: {
                Label("Adicionar a orçamento", systemImage: "text.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: Theme.minTouch)
            }
            .disabled(!canPrice)

            if let feedback { Text(feedback).font(.callout).foregroundStyle(Theme.success) }
            }
        }
        .listRowBackground(Color.clear)
    }

    private func addToProposal(_ id: UUID?) {
        if model.addCurrentCalculation(toProposal: id) != nil { feedback = "Adicionado ao orçamento ✔" }
    }

    /// Preço sempre à vista, inclusive com o teclado aberto.
    private var priceBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("Preço sugerido").font(.caption).foregroundStyle(Theme.muted)
                Text(calculator.result.suggestedPrice.map(Currency.format) ?? "—")
                    .font(.title3.weight(.semibold)).foregroundStyle(Theme.accent).monospacedDigit()
            }
            Spacer()
            Button(isForProposal ? "Adicionar" : "Salvar") {
                if let forProposal {
                    forProposal(calculator.snapshot, alsoSaveToHistory)
                } else {
                    confirmSave = true
                }
            }
            .buttonStyle(.primary)
            .disabled(isForProposal && !canPrice)
            .frame(width: 140)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
