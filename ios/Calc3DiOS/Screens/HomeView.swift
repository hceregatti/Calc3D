import Calc3DCore
import Calc3DShared
import SwiftUI

/// Início: atalhos, números gerais e itens recentes.
struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Calcule peças, guarde no histórico e monte orçamentos com várias peças.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                quickActions
                stats
                recentParts
                recentProposals
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Calc3D")
        .navigationDestination(for: UUID.self) { PartDetailView(partID: $0) }
    }

    private var quickActions: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                ActionCard(title: "Calcular peça", subtitle: "Novo cálculo a partir do fatiador",
                           systemImage: "function", prominent: true) {
                    model.newJob()
                    model.selectedTab = AppTab.calculate.rawValue
                }
                ActionCard(title: "Novo orçamento", subtitle: "Junte várias peças do histórico",
                           systemImage: "doc.badge.plus") {
                    model.pendingProposalAction = .new
                    model.selectedTab = AppTab.proposals.rawValue
                }
            }
            GridRow {
                ActionCard(title: "Peças", subtitle: "Histórico de cálculos salvos", systemImage: "cube") {
                    model.selectedTab = AppTab.parts.rawValue
                }
                NavigationLink { SettingsView() } label: {
                    ActionCardLabel(title: "Parâmetros", subtitle: "Filamento, máquina e taxas",
                                    systemImage: "slider.horizontal.3", prominent: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var stats: some View {
        let waiting = model.proposals(in: .waiting)
        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                StatTile(value: "\(model.parts.count)", title: "Peças no histórico", systemImage: "cube")
                StatTile(value: "\(model.proposals.count)", title: "Orçamentos", systemImage: "doc.text")
            }
            GridRow {
                StatTile(value: Currency.format(model.proposalsTotal(in: .waiting)),
                         title: "Aguardando aprovação (\(waiting.count))", systemImage: "banknote")
                StatTile(value: model.calculator.result.suggestedPrice.map(Currency.format) ?? "—",
                         title: model.calculator.job.name.isEmpty ? "Cálculo em andamento"
                             : "Em andamento: \(model.calculator.job.name)", systemImage: "pencil.and.ruler")
            }
        }
    }

    private var recentParts: some View {
        RecentSection(title: "Peças recentes", emptyText: "Nenhuma peça salva ainda.", isEmpty: model.parts.isEmpty,
                      seeAll: { model.selectedTab = AppTab.parts.rawValue }) {
            ForEach(model.parts.prefix(5)) { part in
                NavigationLink(value: part.id) {
                    RecentRow(
                        title: part.job.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Peça sem nome" : part.job.name,
                        detail: part.savedAt.formatted(date: .abbreviated, time: .shortened),
                        value: part.result.suggestedPrice.map(Currency.format) ?? "—", systemImage: "cube")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var recentProposals: some View {
        RecentSection(title: "Orçamentos recentes", emptyText: "Nenhum orçamento criado ainda.", isEmpty: model.proposals.isEmpty,
                      seeAll: { model.selectedTab = AppTab.proposals.rawValue }) {
            ForEach(model.proposals.prefix(5)) { proposal in
                let title = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
                Button {
                    model.pendingProposalAction = .open(proposal.id)
                    model.selectedTab = AppTab.proposals.rawValue
                } label: {
                    RecentRow(
                        title: title.isEmpty ? "Orçamento sem título" : title,
                        detail: "\(proposal.items.count) \(proposal.items.count == 1 ? "item" : "itens")"
                            + (proposal.customerName.isEmpty ? "" : " · \(proposal.customerName)"),
                        value: proposal.total.map(Currency.format) ?? "—", systemImage: "doc.text")
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct ActionCardLabel: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let prominent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(prominent ? Theme.onAccent : Theme.accent)
            Spacer(minLength: 0)
            Text(title).font(.headline)
            Text(subtitle).font(.caption)
                .foregroundStyle(prominent ? Theme.onAccent.opacity(0.8) : Theme.muted)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        .background(prominent ? Theme.accent : Theme.surface, in: .rect(cornerRadius: Theme.radiusLg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusLg, style: .continuous)
            .strokeBorder(prominent ? Theme.accent : Theme.border))
        .contentShape(.rect(cornerRadius: Theme.radiusLg))
    }
}

private struct ActionCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionCardLabel(title: title, subtitle: subtitle, systemImage: systemImage, prominent: prominent)
        }
        .buttonStyle(.plain)
    }
}

private struct StatTile: View {
    let value: String
    let title: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage).foregroundStyle(Theme.accent)
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .surface()
    }
}

private struct RecentSection<Content: View>: View {
    let title: String
    let emptyText: String
    let isEmpty: Bool
    let seeAll: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Ver todos", action: seeAll).buttonStyle(.subtleLink).disabled(isEmpty)
            }
            if isEmpty {
                Text(emptyText).font(.callout).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                VStack(spacing: 0) { content }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .surface()
    }
}

private struct RecentRow: View {
    let title: String
    let detail: String
    let value: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(Theme.muted)
            Image(systemName: "chevron.forward").font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(minHeight: Theme.minTouch)
        .contentShape(.rect)
    }
}
