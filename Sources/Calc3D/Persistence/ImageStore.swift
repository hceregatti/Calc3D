import AppKit
import Calc3DShared

/// Guarda logos e fotos de produtos em disco (Application Support), já redimensionados.
/// Camada fina sobre `ImageFiles` (Calc3DShared) que adiciona `NSImage`, cache e o seletor de arquivos.
@MainActor
final class ImageStore {
    typealias Kind = ImageKind

    private let files: ImageFiles
    private let cache = NSCache<NSUUID, NSImage>()

    init(directory: URL? = nil) {
        files = ImageFiles(directory: directory ?? Self.defaultDirectory)
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "Calc3D/Images", directoryHint: .isDirectory)
    }

    /// Importa uma imagem de arquivo, reduzindo o tamanho para não pesar o app nem o PDF.
    func importImage(from url: URL, kind: Kind) -> UUID? {
        files.importImage(from: url, kind: kind)
    }

    func image(for id: UUID?) -> NSImage? {
        guard let id else { return nil }
        if let cached = cache.object(forKey: id as NSUUID) { return cached }
        guard let data = files.data(for: id), let image = NSImage(data: data) else { return nil }
        cache.setObject(image, forKey: id as NSUUID)
        return image
    }

    /// Remove arquivos que não são mais usados por nenhum orçamento nem pelo perfil.
    func prune(keeping ids: Set<UUID>) {
        for id in files.allIDs().subtracting(ids) { cache.removeObject(forKey: id as NSUUID) }
        files.prune(keeping: ids)
    }

    /// Abre o seletor de arquivos e importa a imagem escolhida.
    func chooseImage(kind: Kind, title: String) -> UUID? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return importImage(from: url, kind: kind)
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        guard let color = usingColorSpace(.sRGB) else { return "#000000" }
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent))
    }
}
