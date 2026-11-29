import Calc3DShared
import UIKit

/// Fotos de produtos e logo no `Application Support` do app: camada fina sobre `ImageFiles`
/// (Calc3DShared) que adiciona `UIImage`, cache e `CGImage` para o PDF.
@MainActor
final class PhoneImageStore {
    let files: ImageFiles
    private let cache = NSCache<NSUUID, UIImage>()

    init(directory: URL) {
        files = ImageFiles(directory: directory)
    }

    func importImage(data: Data, kind: ImageKind) -> UUID? {
        files.importImage(data: data, kind: kind)
    }

    func image(for id: UUID?) -> UIImage? {
        guard let id else { return nil }
        if let cached = cache.object(forKey: id as NSUUID) { return cached }
        guard let data = files.data(for: id), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: id as NSUUID)
        return image
    }

    func cgImage(for id: UUID?) -> CGImage? {
        image(for: id)?.cgImage
    }

    /// Remove arquivos que nenhum registro usa mais.
    func prune(keeping ids: Set<UUID>) {
        for id in files.allIDs().subtracting(ids) { cache.removeObject(forKey: id as NSUUID) }
        files.prune(keeping: ids)
    }
}
