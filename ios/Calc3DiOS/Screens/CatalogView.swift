import Calc3DCore
import Calc3DShared
import SwiftUI

/// Catálogo: modelos 3MF/STL da pasta compartilhada, com miniatura, busca e envio.
struct CatalogView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var showUpload = false

    private var catalog: CatalogModel { app.catalog }

    private var visible: [CatalogFile] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return catalog.files.filter {
            q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || $0.folder.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        Group {
            if catalog.isConfigured { list } else { setup }
        }
        .navigationTitle("Catálogo")
        .task {
            catalog.restoreFolder()
            catalog.refresh()
        }
    }

    private var setup: some View {
        ContentUnavailableView {
            Label("Catálogo de modelos", systemImage: "books.vertical")
        } description: {
            Text(catalog.needsFolder && catalog.message != nil
                 ? catalog.message!
                 : "Escolha a pasta (iCloud Drive, por exemplo) com os arquivos 3MF/STL já configurados e compartilhada com as outras pessoas.")
        } actions: {
            Button("Escolher pasta") { Task { await catalog.chooseFolder() } }.buttonStyle(.primary).frame(maxWidth: 260)
        }
    }

    private var list: some View {
        List {
            if let message = catalog.message {
                Section { Text(message).font(.footnote).foregroundStyle(Theme.muted) }
            }
            Section {
                ForEach(visible) { file in
                    NavigationLink(value: file.id) { CatalogRow(file: file) }
                }
            }
        }
        .themedForm()
        .searchable(text: $search, prompt: "Buscar modelo")
        .refreshable { catalog.refresh() }
        .navigationDestination(for: String.self) { id in
            if let file = catalog.files.first(where: { $0.id == id }) { CatalogDetailView(file: file) }
        }
        .overlay {
            if catalog.files.isEmpty {
                ContentUnavailableView("Nenhum modelo", systemImage: "cube",
                                       description: Text("Não há arquivos 3MF/STL nesta pasta. Envie um com o botão +."))
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { showUpload = true } label: { Label("Enviar arquivo", systemImage: "plus") }
                Menu {
                    Button { catalog.refresh() } label: { Label("Atualizar", systemImage: "arrow.clockwise") }
                    Button { Task { await catalog.chooseFolder() } } label: { Label("Trocar pasta…", systemImage: "folder") }
                    Button(role: .destructive) { catalog.disconnect() } label: { Label("Desconectar do catálogo", systemImage: "xmark.circle") }
                } label: { Label("Pasta", systemImage: "folder") }
            }
        }
        .sheet(isPresented: $showUpload) {
            ModelImportPicker(allowsMultiple: true) { urls in catalog.upload(urls) }
        }
    }
}

private struct CatalogRow: View {
    @Environment(AppModel.self) private var app
    let file: CatalogFile

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.fill)
                if let image = app.catalog.thumbnails[file.id] {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "cube").foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name).font(.headline).lineLimit(1)
                HStack {
                    Text(file.fileExtension.uppercased())
                    if !file.folder.isEmpty { Text("·"); Text(file.folder).lineLimit(1).truncationMode(.middle) }
                    Spacer()
                    Text(file.modifiedAt.formatted(date: .abbreviated, time: .omitted))
                }
                .font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .frame(minHeight: Theme.minTouch)
        .onAppear { app.catalog.loadThumbnail(file) }
    }
}
