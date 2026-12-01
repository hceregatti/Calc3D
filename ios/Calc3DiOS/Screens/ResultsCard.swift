import Calc3DCore
import Charts
import SwiftUI

extension CostCategory {
    /// Cor de cada categoria nos gráficos (as 8 cores de `ThemeTokens.chart`, na ordem do Mac).
    var color: Color {
        switch self {
        case .filament: Theme.chart[0]
        case .labor: Theme.chart[1]
        case .supplies: Theme.chart[2]
        case .depreciation: Theme.chart[3]
        case .overhead: Theme.chart[4]
        case .failures: Theme.chart[5]
        case .energy: Theme.chart[6]
        case .maintenance: Theme.chart[7]
        }
    }
}

/// Preço sugerido, indicadores e composição do custo de uma peça.
struct ResultsCard: View {
    let result: CostResult
    let settings: ShopSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PriceSection(result: result)
            BreakdownSection(result: result, settings: settings)
        }
    }
}

struct PriceSection: View {
    let result: CostResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Preço sugerido por peça").font(.subheadline).foregroundStyle(Theme.muted)
                Text(result.suggestedPrice.map(Currency.format) ?? "—")
                    .font(.system(size: 40, weight: .semibold))
                    .tracking(-1.2)
                    .foregroundStyle(Theme.accent)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                if case .failure(let error) = result.pricing {
                    Label(error.message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(Theme.danger)
                }
            }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    Kpi(title: "Custo por peça", value: Currency.format(result.unitCost))
                    Kpi(title: "Lucro líquido/peça", value: result.profitPerPart.map(Currency.format) ?? "—")
                }
                GridRow {
                    Kpi(title: "Custo da mesa", value: Currency.format(result.plateCost))
                    Kpi(title: "Lucro por hora", value: result.profitPerMachineHour.map { Currency.format($0) + "/h" } ?? "—")
                }
            }
        }
        .card()
    }
}

private struct Kpi: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
        }
        .padding(10)
        .frame(minHeight: 70, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg, in: .rect(cornerRadius: Theme.radiusMd, style: .continuous))
    }
}

struct BreakdownSection: View {
    let result: CostResult
    let settings: ShopSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Composição do custo por peça").font(.headline)

            Chart(result.items.filter { $0.amount > 0 }) { item in
                SectorMark(angle: .value("Valor", item.amount), innerRadius: .ratio(0.62), angularInset: 1.5)
                    .cornerRadius(3)
                    .foregroundStyle(item.category.color)
            }
            .frame(height: 170)
            .overlay {
                VStack(spacing: 0) {
                    Text(Currency.format(result.unitCost)).font(.title3.bold()).monospacedDigit()
                    Text("por peça").font(.caption).foregroundStyle(Theme.muted)
                }
            }

            VStack(spacing: 0) {
                ForEach(result.items) { item in
                    HStack {
                        RoundedRectangle(cornerRadius: 3).fill(item.category.color).frame(width: 10, height: 10)
                        Text(item.category.title)
                        Spacer()
                        Text(Currency.format(item.amount)).monospacedDigit()
                        Text(result.share(of: item.category)
                            .formatted(.percent.precision(.fractionLength(1)).locale(Currency.locale)))
                            .font(.caption).foregroundStyle(Theme.muted).monospacedDigit()
                            .frame(width: 50, alignment: .trailing)
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
                HStack {
                    Text("Custo total por peça").bold()
                    Spacer()
                    Text(Currency.format(result.unitCost)).bold().monospacedDigit()
                }
                .padding(.top, 8)
            }
            .font(.callout)

            if let c = result.saleCharges(settings: settings) {
                VStack(spacing: 0) {
                    Text("Impostos e taxas sobre a venda").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                    chargeRow("Impostos (\(SaleChargesFormat.percent(c.taxPercent)))", c.tax)
                    chargeRow("Taxa do marketplace (\(SaleChargesFormat.percent(c.marketplaceFeePercent)))", c.marketplaceFee)
                    chargeRow("Taxa fixa por venda", c.fixedFee)
                    chargeRow("Lucro líquido", c.profit)
                    HStack {
                        Text("Preço sugerido").bold()
                        Spacer()
                        Text(Currency.format(c.price)).bold().monospacedDigit()
                    }
                    .padding(.top, 8)
                }
                .font(.callout)
            }
        }
        .card()
    }
}

private extension BreakdownSection {
    func chargeRow(_ title: String, _ amount: Double) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                Spacer()
                Text(Currency.format(amount)).monospacedDigit()
            }
            .padding(.vertical, 6)
            Divider()
        }
    }
}
