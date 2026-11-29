import SwiftUI

/// Abas do app. As telas de cada aba chegam nas próximas tarefas.
struct RootTabView: View {
    var body: some View {
        TabView {
            NavigationStack { PlaceholderScreen(title: "Início", systemImage: "house") }
                .tabItem { Label("Início", systemImage: "house") }
            NavigationStack { PlaceholderScreen(title: "Calcular", systemImage: "function") }
                .tabItem { Label("Calcular", systemImage: "function") }
            NavigationStack { PlaceholderScreen(title: "Peças", systemImage: "cube") }
                .tabItem { Label("Peças", systemImage: "cube") }
            NavigationStack { PlaceholderScreen(title: "Orçamentos", systemImage: "doc.text") }
                .tabItem { Label("Orçamentos", systemImage: "doc.text") }
            NavigationStack { MoreView() }
                .tabItem { Label("Mais", systemImage: "ellipsis") }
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
