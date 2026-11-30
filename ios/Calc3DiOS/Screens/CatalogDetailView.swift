import Calc3DCore
import Calc3DShared
import SwiftUI

/// Detalhe de um modelo do catálogo: dados do arquivo, custo com os parâmetros do usuário e ações.
struct CatalogDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let file: CatalogFile
    @State private var confirmDelete = false
    @State private var exportURL: URL?
    @State private var shareURL: URL?

    private var catalog: CatalogModel { app.catalog }

    var body: some View {
        @Bindable var catalog = catalog
        let info = catalog.infos[file.id]
        let job = catalog.job(for: file)

        Form {
            if let image = catalog.thumbnails[file.id] {
                Section {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 260)
                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                        .listRowInsets(EdgeInsets())
                }
            }

            Section(file.name) {
                LabeledContent("Formato", value: file.fileExtension.uppercased())
                if !file.folder.isEmpty { LabeledContent("Pasta", value: file.folder) }
                LabeledContent("Modificado em", value: file.modifiedAt.formatted(date: .long, time: .shortened))
            }

            Section {
                switch info {
                case nil:
                    HStack { ProgressView(); Text("Lendo o arquivo…") }
                case .failed(let message):
                    Text(message).foregroundStyle(Theme.warn)
                case .loaded(let raw):
                    if raw.plates.count > 1 {
                        Picker("Mesa", selection: Binding(
                            get: { catalog.plateChoice[file.id] ?? raw.plates[0].index },
                            set: { catalog.plateChoice[file.id] = $0 })) {
                            ForEach(raw.plates) { Text("Mesa \($0.index)").tag($0.index) }
                        }
                    }
                    let data = catalog.data(for: file) ?? raw
                    if let printer = raw.printer {
                        if let name = printer.model ?? printer.profile { LabeledContent("Impressora", value: name) }
                        if let nozzle = printer.nozzleDiameter {
                            LabeledContent("Bico", value: nozzle.replacingOccurrences(of: ".", with: ",") + " mm")
                        }
                        if let layer = printer.layerHeight {
                            LabeledContent("Altura de camada", value: layer.replacingOccurrences(of: ".", with: ",") + " mm")
                        }
                        if let profile = printer.printProfile { LabeledContent("Perfil de impressão", value: profile) }
                    }
                    LabeledContent("Peso", value: data.weightGrams.map { Weight.format(grams: $0, unit: app.settings.weightUnit) }
                                   ?? "Não informado no arquivo")
                    LabeledContent("Tempo de impressão",
                                   value: data.durationSeconds.flatMap { $0 > 0 ? Self.format(seconds: $0) : nil } ?? "Não informado no arquivo")
                    if data.weightGrams == nil, let estimate = raw.estimatedWeight {
                        LabeledContent("Peso estimado") {
                            Text("≈ " + Weight.format(grams: estimate.grams, unit: app.settings.weightUnit)).foregroundStyle(Theme.warn)
                        }
                        Text("Calculado pelo volume do modelo (\(estimate.pieces == 1 ? "1 peça" : "\(estimate.pieces) peças")), com a densidade e o preenchimento do projeto, ou PLA a 15% se não constarem. É uma aproximação; o tempo não pode ser estimado.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                    let usedPlate = raw.plates.count > 1
                        ? raw.plates.first { $0.index == (catalog.plateChoice[file.id] ?? raw.plates[0].index) }
                        : raw.plates.first
                    ForEach(Array((usedPlate?.filaments ?? []).enumerated()), id: \.offset) { offset, filament in
                        LabeledContent("Filamento \(offset + 1)") {
                            Text([filament.type, filament.colorHex, Weight.format(grams: filament.grams, unit: app.settings.weightUnit)]
                                .compactMap { $0 }.joined(separator: " · "))
                        }
                    }
                }
            } header: { Text("Informações do arquivo") } footer: {
                if case .loaded? = info, let data = catalog.data(for: file), data.weightGrams == nil || data.durationSeconds == nil {
                    Text("O arquivo não traz peso e/ou tempo (precisa estar fatiado). Abra em “Calcular” para preencher à mão.")
                }
            }

            if let job {
                let result = CostCalculator.calculate(settings: app.settings, job: job)
                Section {
                    LabeledContent("Custo por peça", value: Currency.format(result.unitCost))
                    LabeledContent("Preço sugerido", value: result.suggestedPrice.map(Currency.format) ?? "Indisponível").fontWeight(.semibold)
                    ForEach(result.items) { LabeledContent($0.category.title, value: Currency.format($0.amount)) }
                } header: { Text("Com os seus parâmetros") } footer: {
                    Text("Usa os parâmetros fixos, o filamento e a margem da peça que está em “Calcular”.")
                }
            }

            Section {
                Button { catalog.openInCalculator(file); dismiss() } label: { action("Calcular", "function") }
                    .disabled(!isLoaded)
                Button { catalog.saveToHistory(file) } label: { action("Salvar no histórico", "square.and.arrow.down") }
                    .disabled(job == nil)
                Button { exportURL = file.url } label: { action("Baixar (salvar em Arquivos)", "arrow.down.circle") }
                Button { shareURL = catalog.temporaryCopy(of: file) } label: { action("Abrir no fatiador", "square.and.arrow.up") }
                Button(role: .destructive) { confirmDelete = true } label: { action("Excluir", "trash") }
                if let message = catalog.message { Text(message).font(.callout).foregroundStyle(Theme.success) }
            } footer: {
                Text("“Abrir no fatiador” envia uma cópia pelo menu Compartilhar: salvar no fatiador não altera o arquivo do catálogo.")
            }
        }
        .themedForm()
        .navigationTitle(file.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { catalog.loadInfo(file); catalog.loadThumbnail(file) }
        .alert("Excluir modelo?", isPresented: $confirmDelete) {
            Button("Cancelar", role: .cancel) {}
            Button("Excluir", role: .destructive) { catalog.delete(file); dismiss() }
        } message: { Text("Como a pasta é compartilhada, o arquivo some para todos que a usam.") }
        .sheet(item: Binding(get: { exportURL.map(URLItem.init) }, set: { if $0 == nil { exportURL = nil } })) { item in
            ExportPicker(url: item.url)
        }
        .sheet(item: Binding(get: { shareURL.map(URLItem.init) }, set: { if $0 == nil { shareURL = nil } })) { item in
            ActivityView(items: [item.url]).presentationDetents([.medium, .large])
        }
    }

    private var isLoaded: Bool {
        if case .loaded? = app.catalog.infos[file.id] { return true }
        return false
    }

    private func action(_ title: String, _ image: String) -> some View {
        Label(title, systemImage: image).frame(minHeight: Theme.minTouch, alignment: .leading)
    }

    private static func format(seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60) h \(minutes % 60) min"
    }
}

private struct URLItem: Identifiable {
    let url: URL
    var id: URL { url }
}
