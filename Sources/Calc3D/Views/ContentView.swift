import Calc3DShared
import AppKit
import SwiftUI

/// Janela principal: barra lateral com as telas e o conteúdo selecionado.
struct ContentView: View {
    @Environment(CalculatorViewModel.self) private var model
    @Environment(UpdateChecker.self) private var updater
    @Environment(MacSyncController.self) private var sync

    var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            List {
                ForEach(Screen.allCases.filter { !Screen.footerScreens.contains($0) }) { screen in
                    SidebarButton(screen: screen, isSelected: model.screen == screen) {
                        model.screen = screen
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Configurações ficam no rodapé da barra lateral.
                VStack(spacing: 2) {
                    Divider()
                        .overlay(Theme.border)
                        .padding(.bottom, 6)
                    Picker("Aparência", selection: $model.appearance) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Image(systemName: mode.systemImage).help(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                    .help("Aparência: automático, claro ou escuro")
                    ForEach(Screen.footerScreens) { screen in
                        SidebarButton(screen: screen, isSelected: model.screen == screen) {
                            model.screen = screen
                        }
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.bottom, 8)
            }
            .background(Theme.bg)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
        } detail: {
            switch model.screen ?? .home {
            case .home:
                HomeView()
            case .printJob:
                PrintJobView()
            case .parts:
                PartsView()
            case .filaments:
                FilamentsView()
            case .catalog:
                CatalogView()
            case .proposals:
                ProposalsView()
            case .settings:
                ShopSettingsView()
            case .company:
                CompanySettingsView()
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(model.appearance.colorScheme)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshCatalogIfConfigured()
            Task { await sync.syncNow() }
        }
        .task {
            model.refreshCatalogIfConfigured()
            await sync.syncNow()
        }
        .sheet(isPresented: Binding(
            get: { updater.isPresented },
            set: { if !$0 { updater.dismiss() } }
        )) {
            UpdateSheet()
        }
        .toolbarBackground(Theme.bg, for: .windowToolbar)
        .confirmationDialog(
            "Descartar alterações?",
            isPresented: Binding(
                get: { model.isConfirmingProposalDiscard },
                set: { if !$0 && model.isConfirmingProposalDiscard { model.cancelDiscardProposalDraft() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Descartar e continuar", role: .destructive) {
                model.confirmDiscardProposalDraft()
            }
                .pointerCursor()
            Button("Continuar editando", role: .cancel) {
                model.cancelDiscardProposalDraft()
            }
                .pointerCursor()
        } message: {
            Text("As alterações não salvas neste orçamento serão perdidas.")
        }
    }
}

extension Screen {
    /// Telas de configuração exibidas no rodapé da barra lateral.
    static let footerScreens: [Screen] = [.company, .settings]
}

/// Item da barra lateral com o destaque neutro do design system
/// (fundo cinza claro e texto em negrito em vez do azul do sistema).
private struct SidebarButton: View {
    let screen: Screen
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                SymbolBadge(systemImage: screen.systemImage, color: screen.color, size: 28,
                            fill: isSelected ? Theme.surface : Theme.fill, iconColor: isSelected ? Theme.accent : nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(screen.title)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .foregroundStyle(isSelected ? Theme.accent : Theme.ink2)
                    Text(screen.subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Theme.radiusMd, style: .continuous)
                    .fill(isSelected ? Theme.accent.opacity(0.12) : .clear)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
            .pointerCursor()
    }
}
