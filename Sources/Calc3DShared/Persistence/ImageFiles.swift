import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageKind: Sendable {
    case product
    case logo

    public var maxPixelSize: Int { self == .logo ? 800 : 1200 }
}

/// Guarda logos e fotos de produtos como arquivos `<uuid>.img`, já redimensionados.
/// Neutro de plataforma (só ImageIO/CoreGraphics); o Mac embrulha com NSImage e cache.
public struct ImageFiles: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Importa uma imagem de arquivo, reduzindo o tamanho para não pesar o app nem o PDF.
    public func importImage(from url: URL, kind: ImageKind) -> UUID? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return store(source, kind: kind)
    }

    public func importImage(data: Data, kind: ImageKind) -> UUID? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return store(source, kind: kind)
    }

    public func data(for id: UUID) -> Data? {
        try? Data(contentsOf: fileURL(for: id))
    }

    /// Grava bytes já prontos (por exemplo, vindos da sincronização).
    public func write(_ data: Data, id: UUID) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: id), options: .atomic)
    }

    public func exists(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: id).path)
    }

    /// Remove arquivos que não são mais usados por nenhum orçamento nem pelo perfil.
    public func prune(keeping ids: Set<UUID>) {
        for id in allIDs().subtracting(ids) {
            try? FileManager.default.removeItem(at: fileURL(for: id))
        }
    }

    public func allIDs() -> Set<UUID> {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return Set(files.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }

    private func store(_ source: CGImageSource, kind: ImageKind) -> UUID? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kind.maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        // Mantém PNG quando há transparência (logos); JPEG para fotos.
        let hasAlpha: Bool = switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
        let type: UTType = (kind == .logo || hasAlpha) ? .png : .jpeg

        let id = UUID()
        guard let destination = CGImageDestinationCreateWithURL(
            fileURL(for: id) as CFURL, type.identifier as CFString, 1, nil
        ) else { return nil }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? id : nil
    }

    private func fileURL(for id: UUID) -> URL {
        directory.appending(path: "\(id.uuidString).img")
    }
}
