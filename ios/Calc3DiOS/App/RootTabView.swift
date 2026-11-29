import SwiftUI

/// Abas do app. As telas de cada aba chegam nas próximas tarefas.
struct RootTabView: View {
    /// `-calc3d.initialTab N` abre direto na aba N (usado para conferir telas no simulador).
    @State private var selection = UserDefaults.standard.integer(forKey: "calc3d.initialTab")

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { PlaceholderScreen(title: "Início", systemImage: "house") }
                .tabItem { Label("Início", systemImage: "house") }.tag(0)
            NavigationStack { CalculateView() }
                .tabItem { Label("Calcular", systemImage: "function") }.tag(1)
            NavigationStack { PlaceholderScreen(title: "Peças", systemImage: "cube") }
                .tabItem { Label("Peças", systemImage: "cube") }.tag(2)
            NavigationStack { PlaceholderScreen(title: "Orçamentos", systemImage: "doc.text") }
                .tabItem { Label("Orçamentos", systemImage: "doc.text") }.tag(3)
            NavigationStack { MoreView() }
                .tabItem { Label("Mais", systemImage: "ellipsis") }.tag(4)
        }
        .tint(Theme.accent)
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
