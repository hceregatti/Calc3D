import Calc3DCore
import Calc3DShared
import SwiftUI
import UIKit

/// Ficha completa do rolo. Edita um rascunho: só grava ao tocar em Salvar (Cancelar descarta).
struct FilamentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let filamentID: UUID
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var confirmClear = false
    @State private var draft: Filament?
    @State private var isDefault = false
    @State private var initialIsDefault = false
    @State private var toast: String?

    private var saved: Filament? { model.filaments.first { $0.id == filamentID } }
    private var hasChanges: Bool { draft != nil && (draft != saved || isDefault != initialIsDefault) }

    private func load() {
        draft = saved
        isDefault = model.settings.defaultFilamentID == filamentID
        initialIsDefault = isDefault
    }

    private func save() {
        guard let draft else { return }
        model.saveFilament(draft)
        if isDefault != initialIsDefault || isDefault { model.setDefaultFilament(isDefault ? draft : nil) }
        initialIsDefault = isDefault
        KeyboardNavigator.dismiss()
        toast = "Filamento salvo"
        Task { try? await Task.sleep(for: .seconds(2.5)); toast = nil }
    }

    var body: some View {
        if draft != nil {
            let filament = Binding<Filament>(get: { draft ?? Filament() }, set: { draft = $0 })
            let f = filament.wrappedValue
            Form {
                Section("Identificação") {
                    TextField("Marca", text: filament.brand, prompt: Text("Ex.: Voolt3D"))
                    TextField("Linha / nome", text: filament.name, prompt: Text("Ex.: Silk, Basic"))
                    Picker("Material", selection: filament.material) {
                        ForEach(FilamentMaterial.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Cor", text: filament.colorName, prompt: Text("Ex.: Preto"))
                    ColorPicker("Cor de exibição", selection: Binding(
                        get: { filamentColor(hex: f.colorHex) },
                        set: { filament.wrappedValue.colorHex = hexString($0) }), supportsOpacity: false)
                        .frame(minHeight: Theme.minTouch)
                }

                Section("Rolo e preço") {
                    NumberField(title: "Preço do rolo", value: filament.price, unit: Currency.symbol, style: .money)
                    NumberField(title: "Peso líquido", value: filament.netWeight, unit: "g", style: .weight)
                    NumberField(title: "Peso restante", value: filament.remainingWeight, unit: "g",
                                hint: "Quanto ainda há no rolo", style: .weight)
                    NumberField(title: "Diâmetro", value: filament.diameter, unit: "mm", hint: "1,75 ou 2,85")
                    LabeledContent("Preço por \(model.settings.weightUnit.bulkUnit.symbol)",
                                   value: Weight.pricePerBulkUnit(perGram: f.pricePerGram, unit: model.settings.weightUnit))
                    ProgressView(value: f.remainingFraction).tint(filamentColor(hex: f.colorHex))
                    Toggle("Filamento padrão", isOn: $isDefault)
                        .frame(minHeight: Theme.minTouch)
                }

                Section("Impressão") {
                    NumberField(title: "Bico (mínimo)", value: filament.nozzleTempMin, unit: "°C", range: 0...500)
                    NumberField(title: "Bico (máximo)", value: filament.nozzleTempMax, unit: "°C", range: 0...500)
                    NumberField(title: "Mesa", value: filament.bedTemp, unit: "°C", range: 0...200)
                    NumberField(title: "Densidade", value: filament.density, unit: "g/cm³", style: .decimal(2))
                    Button("Usar valores típicos de \(f.material.rawValue)") { filament.wrappedValue.applyTypicalProfile() }
                        .buttonStyle(.subtleLink)
                }

                Section {
                    TextField("Loja", text: filament.store, prompt: Text("Ex.: Mercado Livre"))
                    TextField("Link de compra", text: filament.purchaseURL, prompt: Text("https://…"))
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button { if let url = f.searchURL { openURL(url) } } label: {
                        Label("Buscar na web", systemImage: "magnifyingglass").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    Button { if let url = f.purchaseLink { openURL(url) } } label: {
                        Label("Abrir link de compra", systemImage: "arrow.up.right.square")
                            .frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    .disabled(f.purchaseLink == nil)
                    if !f.purchaseURL.isEmpty && f.purchaseLink == nil {
                        Text("Link inválido: use um endereço http ou https.").font(.footnote).foregroundStyle(Theme.warn)
                    }
                } header: { Text("Compra") } footer: {
                    Text("“Buscar na web” abre uma pesquisa com marca, material, cor e peso. Cole aqui o link do anúncio escolhido.")
                }

                let history = model.stockHistory(for: f.id)
                if !history.isEmpty {
                    Section("Consumo") {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                            LabeledContent {
                                Text("−\(Weight.format(grams: entry.deduction.grams, unit: model.settings.weightUnit))").monospacedDigit()
                            } label: {
                                Text(entry.proposal.title.isEmpty ? "Orçamento sem título" : entry.proposal.title)
                                Text(entry.deduction.date.formatted(date: .abbreviated, time: .shortened))
                            }
                        }
                    }
                }

                Section("Observações") {
                    TextField("Observações", text: filament.notes, axis: .vertical).lineLimit(3...8)
                }

                Section {
                    Button { confirmClear = true } label: {
                        Label("Limpar campos", systemImage: "eraser").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Excluir filamento", systemImage: "trash").frame(minHeight: Theme.minTouch, alignment: .leading)
                    }
                }
            }
            .themedForm()
            .scrollDismissesKeyboard(.interactively)
        .keyboardNavigation()
            .navigationTitle(f.displayName.isEmpty ? "Novo filamento" : f.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(hasChanges)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if hasChanges { Button("Cancelar") { confirmDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { save() }.disabled(!hasChanges)
                }
            }
            .overlay(alignment: .top) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Theme.success, in: .capsule).padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: toast)
            .alert("Descartar alterações?", isPresented: $confirmDiscard) {
                Button("Descartar", role: .destructive) { load(); dismiss() }
                Button("Continuar editando", role: .cancel) {}
            } message: { Text("As alterações deste filamento ainda não foram salvas.") }
            .alert("Limpar campos?", isPresented: $confirmClear) {
                Button("Limpar", role: .destructive) {
                    var blank = Filament()
                    blank.id = filamentID
                    draft = blank
                }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("Todos os campos voltam ao valor inicial. Toque em Salvar para confirmar.") }
            .alert("Excluir filamento?", isPresented: $confirmDelete) {
            Button("Cancelar", role: .cancel) {}
                Button("Excluir", role: .destructive) { model.deleteFilament(f); dismiss() }
            } message: { Text("Peças já calculadas mantêm o preço usado na época.") }
        } else if saved == nil {
            ContentUnavailableView("Filamento não encontrado", systemImage: "cylinder.split.1x2")
        } else {
            Color.clear.onAppear(perform: load)
        }
    }

    private func hexString(_ color: Color) -> String {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}
