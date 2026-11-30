import AppKit
import Calc3DShared
import UniformTypeIdentifiers

extension PartCalculator {
    /// Escolhe um STL/3MF no painel do macOS e importa.
    func importModel() {
        let panel = NSOpenPanel()
        panel.title = "Importar modelo 3D"
        panel.allowedContentTypes = ["stl", "3mf"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importModel(from: url)
    }
}
