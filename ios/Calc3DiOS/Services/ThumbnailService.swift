import Calc3DShared
import QuickLookThumbnailing
import UIKit

/// Imagem de um modelo do catálogo: a capa embutida no 3MF, senão a miniatura do Quick Look.
enum ThumbnailService {
    static func image(for url: URL) async -> UIImage? {
        let embedded = await Task.detached(priority: .utility) { CatalogThumbnailData.embeddedImageData(in: url) }.value
        if let embedded, let image = UIImage(data: embedded) { return image }
        return await quickLook(for: url)
    }

    /// `QLThumbnailRepresentation` não é Sendable: devolve só os bytes PNG pelo callback.
    @MainActor
    private static func quickLook(for url: URL) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 512, height: 512), scale: UIScreen.main.scale, representationTypes: .thumbnail)
        let png: Data? = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let completion: @Sendable (QLThumbnailRepresentation?, (any Error)?) -> Void = { representation, _ in
                continuation.resume(returning: representation.flatMap { UIImage(cgImage: $0.cgImage).pngData() })
            }
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request, completion: completion)
        }
        return png.flatMap { UIImage(data: $0) }
    }
}
