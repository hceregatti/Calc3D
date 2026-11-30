import AppKit
import Calc3DShared
import QuickLookThumbnailing

/// Imagem de pré-visualização de um modelo do catálogo.
enum CatalogThumbnail {
    /// Bytes da imagem embutida no 3MF (nil se não houver). Roda fora da thread principal.
    static func embeddedImageData(in url: URL) -> Data? {
        CatalogThumbnailData.embeddedImageData(in: url)
    }

    /// Miniatura gerada pelo Quick Look (funciona para STL e 3MF sem imagem embutida).
    /// Usa a versão com callback e devolve só os bytes da imagem: `QLThumbnailRepresentation` não é
    /// `Sendable`, e o compilador do macOS 15 recusa passá-lo entre contextos de concorrência.
    @MainActor
    static func quickLookImage(for url: URL) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 512, height: 512),
            scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail
        )
        let png: Data? = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            // `@Sendable` explícito: o Quick Look chama o callback numa thread de fundo e o fechamento
            // não pode herdar o isolamento da thread principal.
            let completion: @Sendable (QLThumbnailRepresentation?, (any Error)?) -> Void = { representation, _ in
                let data = representation.flatMap {
                    NSBitmapImageRep(cgImage: $0.cgImage).representation(using: .png, properties: [:])
                }
                continuation.resume(returning: data)
            }
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request, completion: completion)
        }
        return png.flatMap { NSImage(data: $0) }
    }
}
