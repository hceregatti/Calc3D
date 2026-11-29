import Calc3DShared
import SwiftUI
import UIKit

/// Gera o PDF do orçamento em arquivo temporário e entrega pelo menu Compartilhar.
enum PDFShare {
    @MainActor
    static func makePDF(proposal: ProposalRecord, company: CompanyProfile, images: PhoneImageStore) throws -> URL {
        try ProposalPDFRenderer.validate(proposal)
        var productImages: [UUID: CGImage] = [:]
        for case let id? in proposal.items.map(\.imageID) where productImages[id] == nil {
            if let image = images.cgImage(for: id) { productImages[id] = image }
        }
        let input = ProposalPDFInput(
            proposal: proposal, company: company, logo: images.cgImage(for: company.logoImageID),
            productImages: productImages, defaultProductImage: placeholderSymbol())
        let data = ProposalPDFRenderer.render(input)
        guard !data.isEmpty else { throw ProposalPDFError.cannotCreatePDF }

        let title = proposal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = proposal.formattedNumber.map { "Orcamento \($0) - " } ?? "Orcamento - "
        let name = (prefix + (title.isEmpty ? "sem titulo" : title))
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".pdf"
        let dir = FileManager.default.temporaryDirectory.appending(path: "pdf-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Ícone de "sem foto" em @2x (o renderer o desenha com metade do tamanho).
    @MainActor
    private static func placeholderSymbol() -> CGImage? {
        let config = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        guard let symbol = UIImage(systemName: "photo", withConfiguration: config)?
            .withTintColor(UIColor(white: 0.62, alpha: 1), renderingMode: .alwaysOriginal) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: symbol.size, format: format).image { _ in symbol.draw(at: .zero) }.cgImage
    }
}

/// Folha de compartilhamento do iOS (Arquivos, Mensagens, WhatsApp, AirDrop…).
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
