import Calc3DCore
import Calc3DShared
import SwiftUI

/// Parâmetros fixos: valem para todas as impressões. Só valem depois de salvar.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmReset = false

    var body: some View {
        @Bindable var model = model
        let s = $model.settings

        Form {
            Section {
                Label(model.settingsHaveUnsavedChanges ? "Alterações não salvas" : "Parâmetros salvos",
                      systemImage: model.settingsHaveUnsavedChanges ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(model.settingsHaveUnsavedChanges ? Theme.warn : Theme.muted)
            }

            Section {
                Picker("Moeda", selection: s.currency) {
                    ForEach(CurrencyOption.allCases) { Text($0.title).tag($0) }
                }
                .frame(minHeight: Theme.minTouch)
                Picker("Unidade de peso", selection: s.weightUnit) {
                    ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
                }
                .frame(minHeight: Theme.minTouch)
            } header: { Text("Moeda e unidades") } footer: {
                Text("Muda só a exibição e a digitação: valores não são convertidos entre moedas. Pesos ficam guardados em gramas.")
            }

            Section {
                hourRow("Energia", model.settings.energyCostPerHour, .energy)
                hourRow("Depreciação", model.settings.depreciationPerHour, .depreciation)
                hourRow("Manutenção", model.settings.maintenancePerHour, .maintenance)
                hourRow("Custos fixos", model.settings.overheadPerHour, .overhead)
                LabeledContent {
                    Text(Currency.format(model.settings.machineCostPerHour) + "/h").bold().monospacedDigit()
                } label: { Text("Total por hora de máquina").bold() }
            } header: { Text("Quanto custa uma hora de impressão") } footer: {
                Text("Calculado a partir dos campos abaixo. As perdas por falha são somadas em cada impressão.")
            }

            Section {
                Picker(selection: Binding<UUID?>(
                    get: { model.settings.defaultFilamentID },
                    set: { id in
                        let filament = model.filament(withID: id)
                        model.settings.defaultFilamentID = filament?.id
                        if let filament { model.settings.spoolPrice = filament.price; model.settings.spoolWeight = filament.netWeight }
                    })) {
                    Text("Outro (manual)").tag(UUID?.none)
                    ForEach(model.filaments) { Text($0.displayName).tag(UUID?.some($0.id)) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Filamento padrão")
                        Text(model.filaments.isEmpty ? "Cadastre rolos em Mais ▸ Filamentos" : "Usado nas peças sem filamento escolhido")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                .frame(minHeight: Theme.minTouch)
                let fromLibrary = model.settings.defaultFilamentID != nil
                NumberField(title: "Preço do rolo", value: s.spoolPrice, unit: Currency.symbol,
                            hint: fromLibrary ? "Vem da biblioteca; escolha “Outro (manual)” para digitar" : nil, style: .money)
                    .disabled(fromLibrary)
                NumberField(title: "Peso do rolo", value: s.spoolWeight, unit: "g", style: .weight).disabled(fromLibrary)
            } header: { Text("Filamento padrão") }

            Section {
                NumberField(title: "Consumo médio", value: s.powerWatts, unit: "W",
                            hint: "PLA ~100–150 W; ABS/ASA ~200–300 W. Meça com uma tomada medidora.")
                NumberField(title: "Tarifa de energia", value: s.energyTariff, unit: Currency.symbol + "/kWh",
                            hint: "Valor final da conta: impostos + bandeira", style: .money)
            } header: { Text("Energia") }

            Section {
                NumberField(title: "Preço da impressora", value: s.printerPrice, unit: Currency.symbol, style: .money)
                NumberField(title: "Valor de revenda", value: s.resaleValue, unit: Currency.symbol, style: .money)
                NumberField(title: "Vida útil", value: s.lifetimeHours, unit: "h")
                NumberField(title: "Manutenção por ano", value: s.maintenancePerYear, unit: Currency.symbol,
                            hint: "Bicos, mesa/PEI, correias, ventoinhas, lubrificação", style: .money)
                NumberField(title: "Horas impressas por ano", value: s.hoursPerYear, unit: "h")
            } header: { Text("Máquina") }

            Section {
                NumberField(title: "Valor da sua hora", value: s.laborRate, unit: Currency.symbol + "/h", style: .money)
                NumberField(title: "Embalagem por peça", value: s.packagingPerPart, unit: Currency.symbol, style: .money)
            } header: { Text("Mão de obra e embalagem") }

            Section {
                NumberField(title: "Custos fixos mensais", value: s.fixedCostsPerMonth, unit: Currency.symbol,
                            hint: "Aluguel, software, internet, contador, DAS", style: .money)
                NumberField(title: "Horas impressas por mês", value: s.hoursPerMonth, unit: "h")
                NumberField(title: "Taxa de falha", value: s.failureRatePercent, unit: "%",
                            hint: "Típico: 5–15%. Registre suas falhas por um mês.", range: 0...90)
            } header: { Text("Custos fixos e falhas") }

            Section {
                NumberField(title: "Impostos", value: s.taxPercent, unit: "%", hint: "Ex.: Simples Nacional ~6%", range: 0...100)
                NumberField(title: "Taxa marketplace/cartão", value: s.marketplaceFeePercent, unit: "%", range: 0...100)
                NumberField(title: "Taxa fixa por venda", value: s.fixedFeePerSale, unit: Currency.symbol,
                            hint: "Shopee/Mercado Livre cobram um valor fixo por item", style: .money)
            } header: { Text("Encargos de venda") }

            Section {
                AccentPickerRow()
            } header: { Text("Cor de destaque") } footer: {
                Text("Vale só neste aparelho. O padrão é preto e branco.")
            }

            Section {
                Button(role: .destructive) { confirmReset = true } label: {
                    Label("Restaurar padrões", systemImage: "arrow.counterclockwise").frame(minHeight: Theme.minTouch, alignment: .leading)
                }
            }
        }
        .themedForm()
        .scrollDismissesKeyboard(.interactively)
        .keyboardNavigation()
        .navigationTitle("Parâmetros fixos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { model.saveSettings() }.disabled(!model.settingsHaveUnsavedChanges)
            }
        }
        .alert("Restaurar padrões?", isPresented: $confirmReset) {
            Button("Cancelar", role: .cancel) {}
            Button("Restaurar", role: .destructive) { model.resetSettings() }
        } message: { Text("Volta tudo ao padrão: parâmetros, moeda, unidade de peso, tema e cor de destaque. Toque em Salvar para valer nos parâmetros.") }
    }

    private func hourRow(_ title: String, _ value: Double, _ category: CostCategory) -> some View {
        LabeledContent {
            Text(Currency.format(value) + "/h").monospacedDigit()
        } label: {
            HStack(spacing: 8) { Circle().fill(category.color).frame(width: 9, height: 9); Text(title) }
        }
    }
}
