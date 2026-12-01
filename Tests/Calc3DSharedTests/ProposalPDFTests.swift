import Calc3DCore
import CoreGraphics
import Foundation
import PDFKit
import Testing
import Calc3DShared

struct ProposalPDFTests {
    private func proposal(items: Int = 2, customer: String = "Maria Silva", conditions: Bool = true) -> ProposalRecord {
        ProposalRecord(
            number: 7, title: "Vasos", customerName: customer,
            items: (1...items).map { ProposalItem(name: "Item \($0)", details: "Detalhe \($0)", quantity: 2, unitPrice: 12.5) },
            validityDays: conditions ? 15 : 0,
            paymentTerms: conditions ? "Pix" : "", deliveryTime: conditions ? "7 dias" : "", notes: "")
    }

    private func render(_ p: ProposalRecord, company: CompanyProfile = CompanyProfile(),
                        logo: CGImage? = nil, photos: [UUID: CGImage] = [:]) -> PDFDocument? {
        PDFDocument(data: ProposalPDFRenderer.render(
            ProposalPDFInput(proposal: p, company: company, logo: logo, productImages: photos)))
    }

    private func solidImage(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    @Test func rendersValidPDF() throws {
        let doc = try #require(render(proposal()))
        #expect(doc.pageCount >= 1)
    }

    @Test func longItemListPaginates() throws {
        let doc = try #require(render(proposal(items: 60)))
        #expect(doc.pageCount >= 2)
        for index in 0..<doc.pageCount {
            let text = try #require(doc.page(at: index)?.string)
            #expect(text.contains("Página \(index + 1)"), "página \(index + 1) sem número")
        }
    }

    @Test func omitsEmptyConditions() throws {
        let doc = try #require(render(proposal(conditions: false)))
        let text = try #require(doc.string)
        #expect(!text.contains("CONDIÇÕES"))
        #expect(!text.contains("Forma de pagamento"))
        #expect(!text.contains("Prazo de entrega"))
        let full = try #require(render(proposal(conditions: true))?.string)
        #expect(full.contains("CONDIÇÕES"))
    }

    @Test func containsCustomerAndTotal() throws {
        let p = proposal()
        let text = try #require(render(p)?.string)
        #expect(text.contains("Maria Silva"))
        // O texto extraído troca o espaço não separável de "R$ 50,00" por espaço comum.
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ") }
        let total = plain(Currency.format(try #require(p.total)))
        #expect(plain(text).contains(total), "total \(total) ausente em: \(text)")
    }

    @Test func worksWithoutPhotosAndLogo() throws {
        var company = CompanyProfile()
        company.showProductPhotos = false
        let doc = try #require(render(proposal(), company: company))
        #expect(doc.pageCount >= 1)
        // E com fotos ligadas mas sem nenhuma imagem (quadro cinza padrão).
        #expect(render(proposal())?.pageCount ?? 0 >= 1)
    }

    @Test func drawsLogoAndPhotos() throws {
        var p = proposal(items: 1)
        let photoID = UUID()
        p.items[0].imageID = photoID
        let withImages = ProposalPDFRenderer.render(ProposalPDFInput(
            proposal: p, company: CompanyProfile(), logo: solidImage(200, 80), productImages: [photoID: solidImage(100, 100)]))
        let without = ProposalPDFRenderer.render(ProposalPDFInput(proposal: p, company: CompanyProfile()))
        #expect(PDFDocument(data: withImages)?.pageCount == 1)
        #expect(withImages.count > without.count)
    }

    @Test func validateRejectsEmptyAndInvalid() {
        #expect(throws: ProposalPDFError.self) { try ProposalPDFRenderer.validate(ProposalRecord(title: "x")) }
        #expect(throws: Never.self) { try ProposalPDFRenderer.validate(proposal()) }
    }
}

@Suite("ProposalRecord.clearFields")
struct ProposalClearFieldsTests {
    @Test("Limpar zera cliente, ajustes e condições, mas mantém número e peças")
    func clearKeepsItemsAndNumber() {
        var p = ProposalRecord(number: 7, title: "Meu orçamento", customerName: "Ana", validityDays: 3, paymentTerms: "à vista", notes: "x")
        p.items = [ProposalItem(name: "Peça", quantity: 1, unitPrice: 10)]
        p.discount = 5
        p.shipping = 8
        let profile = CompanyProfile.defaults
        p.clearFields(defaultsFrom: profile)
        #expect(p.title.isEmpty && p.customerName.isEmpty)
        #expect(p.discount == 0 && p.shipping == 0)
        #expect(p.validityDays == profile.defaultValidityDays)
        #expect(p.paymentTerms == profile.defaultPaymentTerms)
        #expect(p.number == 7)
        #expect(p.items.count == 1)
    }
}
