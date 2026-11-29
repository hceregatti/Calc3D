import AppKit
import Calc3DShared
import Foundation

/// Camada do Mac sobre `ProposalPDFRenderer` (Calc3DShared): reúne as imagens como `CGImage`,
/// chama o renderer e grava o arquivo.
@MainActor
enum ProposalPDFExporter {
    typealias ExportError = ProposalPDFError

    static func write(_ proposal: ProposalRecord, profile: CompanyProfile, images: ImageStore, to url: URL) throws {
        try ProposalPDFRenderer.validate(proposal)

        var productImages: [UUID: CGImage] = [:]
        for case let id? in proposal.items.map(\.imageID) where productImages[id] == nil {
            if let image = cgImage(images.image(for: id)) { productImages[id] = image }
        }
        let input = ProposalPDFInput(
            proposal: proposal, company: profile,
            logo: cgImage(images.image(for: profile.logoImageID)),
            productImages: productImages,
            defaultProductImage: placeholderSymbol())
        let data = ProposalPDFRenderer.render(input)
        guard !data.isEmpty else { throw ProposalPDFError.cannotCreatePDF }
        try data.write(to: url, options: .atomic)
    }

    private static func cgImage(_ image: NSImage?) -> CGImage? {
        image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Ícone de "sem foto", desenhado em @2x (o renderer o mostra com metade do tamanho).
    private static func placeholderSymbol() -> CGImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
            .applying(.init(hierarchicalColor: NSColor(white: 0.62, alpha: 1)))
        guard let symbol = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let scale = 2
        let width = Int((symbol.size.width * CGFloat(scale)).rounded(.up))
        let height = Int((symbol.size.height * CGFloat(scale)).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        symbol.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
