import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Tela descartável do spike: prova leitura/escrita numa pasta do iCloud Drive.
struct SpikeView: View {
    @State private var log = "Nenhuma pasta escolhida."
    @State private var showPicker = false

    private let bookmarkKey = "spike.folderBookmark"

    var body: some View {
        VStack(spacing: 12) {
            Button("Escolher pasta") { showPicker = true }
                .buttonStyle(.borderedProminent)
            Button("Gravar teste") { gravar() }
                .buttonStyle(.bordered)
            Button("Ler teste") { ler() }
                .buttonStyle(.bordered)
            ScrollView {
                Text(log)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(8)
            .background(Color.gray.opacity(0.15))
        }
        .padding()
        .sheet(isPresented: $showPicker) {
            FolderPicker { url in
                showPicker = false
                guardar(url)
            } onCancel: {
                showPicker = false
            }
        }
    }

    // MARK: - Bookmark

    private func guardar(_ url: URL) {
        let acessou = url.startAccessingSecurityScopedResource()
        defer { if acessou { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData(options: [])
            UserDefaults.standard.set(data, forKey: bookmarkKey)
            log = "Pasta guardada: \(url.path)"
        } catch {
            log = descrever("Falha ao criar bookmark", error)
        }
    }

    /// Resolve o bookmark e executa `trabalho` com acesso à pasta.
    private func comPasta(_ trabalho: (URL) throws -> String) {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else {
            log = "Escolha uma pasta primeiro."
            return
        }
        var stale = false
        let pasta: URL
        do {
            pasta = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
        } catch {
            log = descrever("Falha ao resolver bookmark", error)
            return
        }
        if stale {
            UserDefaults.standard.removeObject(forKey: bookmarkKey)
            log = "Bookmark desatualizado. Escolha a pasta novamente."
            showPicker = true
            return
        }
        let acessou = pasta.startAccessingSecurityScopedResource()
        defer { if acessou { pasta.stopAccessingSecurityScopedResource() } }
        do {
            let saida = try trabalho(pasta)
            log = acessou ? saida : "Aviso: startAccessingSecurityScopedResource retornou false.\n" + saida
        } catch {
            log = descrever("Erro", error)
        }
    }

    // MARK: - Gravar / Ler

    private func gravar() {
        comPasta { pasta in
            let dir = pasta.appendingPathComponent("Calc3D-Sync", isDirectory: true)
            let arquivo = dir.appendingPathComponent("spike.json")
            let conteudo: [String: String] = [
                "device": UIDevice.current.name,
                "date": ISO8601DateFormatter().string(from: Date()),
                "token": UUID().uuidString,
            ]
            let json = try JSONSerialization.data(
                withJSONObject: conteudo, options: [.prettyPrinted, .sortedKeys])

            var coordErro: NSError?
            var gravacaoErro: Error?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(
                writingItemAt: dir, options: [], error: &coordErro
            ) { dirURL in
                do {
                    try FileManager.default.createDirectory(
                        at: dirURL, withIntermediateDirectories: true)
                } catch { gravacaoErro = error }
            }
            if let e = coordErro { throw e }
            if let e = gravacaoErro { throw e }

            coordinator.coordinate(
                writingItemAt: arquivo, options: .forReplacing, error: &coordErro
            ) { url in
                do { try json.write(to: url, options: .atomic) } catch { gravacaoErro = error }
            }
            if let e = coordErro { throw e }
            if let e = gravacaoErro { throw e }
            return "Gravado em \(arquivo.path)\n\(String(decoding: json, as: UTF8.self))"
        }
    }

    private func ler() {
        comPasta { pasta in
            let arquivo = pasta.appendingPathComponent("Calc3D-Sync/spike.json")
            var saida = ""

            let chaves: Set<URLResourceKey> = [
                .ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey,
            ]
            if let valores = try? arquivo.resourceValues(forKeys: chaves) {
                if valores.isUbiquitousItem == true,
                    let status = valores.ubiquitousItemDownloadingStatus,
                    status != .current
                {
                    saida += "Placeholder iCloud ainda nao baixado (status: \(status.rawValue)). Iniciando download...\n"
                    do {
                        try FileManager.default.startDownloadingUbiquitousItem(at: arquivo)
                    } catch {
                        saida += descrever("startDownloadingUbiquitousItem falhou", error) + "\n"
                    }
                } else if let status = valores.ubiquitousItemDownloadingStatus {
                    saida += "Status iCloud: \(status.rawValue)\n"
                }
            }

            var coordErro: NSError?
            var leituraErro: Error?
            var dados: Data?
            var data: Date?
            NSFileCoordinator().coordinate(
                readingItemAt: arquivo, options: [], error: &coordErro
            ) { url in
                do {
                    dados = try Data(contentsOf: url)
                    data = try url.resourceValues(forKeys: [.contentModificationDateKey])
                        .contentModificationDate
                } catch { leituraErro = error }
            }
            if let e = coordErro ?? leituraErro {
                throw LeituraFalhou(parcial: saida, erro: e)
            }
            let texto = dados.map { String(decoding: $0, as: UTF8.self) } ?? "(vazio)"
            let quando = data.map { "\($0)" } ?? "?"
            return saida + "Modificado em: \(quando)\n\(texto)"
        }
    }

    // MARK: - Erros

    private struct LeituraFalhou: Error {
        let parcial: String
        let erro: Error
    }

    private func descrever(_ titulo: String, _ error: Error) -> String {
        if let f = error as? LeituraFalhou {
            return f.parcial + descrever(titulo, f.erro)
        }
        let ns = error as NSError
        var s = "\(titulo): \(error.localizedDescription)\nNSError \(ns.domain) code \(ns.code)"
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            s += "\nSubjacente: \(under.domain) code \(under.code) - \(under.localizedDescription)"
        }
        return s
    }
}

/// Seletor de pasta (UIDocumentPicker) para SwiftUI.
struct FolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: FolderPicker
        init(_ parent: FolderPicker) { self.parent = parent }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { parent.onPick(url) }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
