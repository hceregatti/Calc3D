import SwiftUI

/// Abas do app. As telas de cada aba chegam nas próximas tarefas.
struct RootTabView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        // `-calc3d.initialTab N` abre direto na aba N (usado para conferir telas no simulador).
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Início", systemImage: "house") }.tag(0)
            NavigationStack { CalculateView(calculator: model.calculator) }
                .tabItem { Label("Calcular", systemImage: "function") }.tag(1)
            NavigationStack { PartsView() }
                .tabItem { Label("Peças", systemImage: "cube") }.tag(2)
            NavigationStack { ProposalsView() }
                .tabItem { Label("Orçamentos", systemImage: "doc.text") }.tag(3)
            NavigationStack { MoreView() }
                .tabItem { Label("Mais", systemImage: "ellipsis") }.tag(4)
        }
        .tint(Theme.accent)
        .safeAreaInset(edge: .top, spacing: 0) { syncBanner }
    }

    /// Faixa discreta no topo enquanto sincroniza ou quando a sincronização falha.
    @ViewBuilder private var syncBanner: some View {
        if model.sync.isEnabled {
            switch model.sync.status {
            case .syncing:
                HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Sincronizando…") }
                    .font(.caption).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 3).background(.bar)
            case .failed(let message):
                Button { model.selectedTab = AppTab.more.rawValue } label: {
                    Label(message, systemImage: "exclamationmark.triangle.fill").font(.caption).lineLimit(1)
                        .foregroundStyle(Theme.warn)
                        .frame(maxWidth: .infinity).padding(.vertical, 3).background(.bar)
                }
                .buttonStyle(.plain)
            default:
                EmptyView()
            }
        }
    }
}

/// Tela vazia nomeada, enquanto a aba não é implementada.
struct PlaceholderScreen: View {
    let title: String
    let systemImage: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text("Em construção."))
            .navigationTitle(title)
            .background(Theme.bg)
    }
}
