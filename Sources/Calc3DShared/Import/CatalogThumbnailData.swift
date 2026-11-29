import Foundation
import ImageIO

/// Imagem que o fatiador/site grava dentro de um 3MF (neutro de plataforma; Mac e iPhone a usam).
public enum CatalogThumbnailData {
    /// Da mais bonita (capa) para a mais técnica.
    private static let candidates = [
        "Auxiliaries/.thumbnails/thumbnail_middle.png",
        "Auxiliaries/.thumbnails/thumbnail_3mf.png",
        "Metadata/thumbnail.png",
        "Thumbnails/thumbnail.png",
        "Metadata/plate_1.png",
        "Metadata/top_1.png",
    ]
    private static let maxImageBytes = 12 * 1024 * 1024

    /// Bytes da imagem embutida no 3MF (nil se não houver). Roda fora da thread principal.
    public static func embeddedImageData(in url: URL) -> Data? {
        guard url.pathExtension.lowercased() == "3mf",
              let archive = try? ModelFileImporter.openArchive(at: url) else { return nil }
        let entries = archive.entryNames
        for candidate in candidates {
            guard let path = entries.first(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }),
                  let data = try? ModelFileImporter.entryData(in: archive, name: path, maxBytes: maxImageBytes),
                  CGImageSourceCreateWithData(data as CFData, nil).flatMap({ CGImageSourceGetCount($0) }) ?? 0 > 0
            else { continue }
            return data
        }
        return nil
    }
}
