import Foundation

/// Dados da empresa e padrões usados para personalizar os orçamentos.
public struct CompanyProfile: Codable, Equatable, Sendable {
    // Identidade
    public var logoImageID: UUID?
    public var companyName = ""
    public var document = ""
    public var responsibleName = ""

    // Contato
    public var phone = ""
    public var whatsapp = ""
    public var email = ""
    public var website = ""
    public var instagram = ""
    public var address = ""

    // Aparência do PDF
    public var accentHex = "#1E6FD9"
    public var showProductPhotos = true

    // Padrões para novos orçamentos
    public var nextProposalNumber = 1
    public var defaultValidityDays = 15
    public var defaultPaymentTerms = "Pix, cartão de crédito ou boleto. 50% de entrada e 50% na entrega."
    public var defaultDeliveryTime = "Até 7 dias úteis após a aprovação."
    public var defaultNotes = ""
    public var footerText = "Obrigado pela preferência!"

    public static let defaults = CompanyProfile()

    public init() {}

    /// Decodifica campo a campo para que novas propriedades não invalidem dados salvos.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.defaults
        logoImageID = try c.decodeIfPresent(UUID.self, forKey: .logoImageID)
        companyName = try c.decodeIfPresent(String.self, forKey: .companyName) ?? d.companyName
        document = try c.decodeIfPresent(String.self, forKey: .document) ?? d.document
        responsibleName = try c.decodeIfPresent(String.self, forKey: .responsibleName) ?? d.responsibleName
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? d.phone
        whatsapp = try c.decodeIfPresent(String.self, forKey: .whatsapp) ?? d.whatsapp
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? d.email
        website = try c.decodeIfPresent(String.self, forKey: .website) ?? d.website
        instagram = try c.decodeIfPresent(String.self, forKey: .instagram) ?? d.instagram
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? d.address
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? d.accentHex
        showProductPhotos = try c.decodeIfPresent(Bool.self, forKey: .showProductPhotos) ?? d.showProductPhotos
        nextProposalNumber = try c.decodeIfPresent(Int.self, forKey: .nextProposalNumber) ?? d.nextProposalNumber
        defaultValidityDays = try c.decodeIfPresent(Int.self, forKey: .defaultValidityDays) ?? d.defaultValidityDays
        defaultPaymentTerms = try c.decodeIfPresent(String.self, forKey: .defaultPaymentTerms) ?? d.defaultPaymentTerms
        defaultDeliveryTime = try c.decodeIfPresent(String.self, forKey: .defaultDeliveryTime) ?? d.defaultDeliveryTime
        defaultNotes = try c.decodeIfPresent(String.self, forKey: .defaultNotes) ?? d.defaultNotes
        footerText = try c.decodeIfPresent(String.self, forKey: .footerText) ?? d.footerText
    }

    private enum CodingKeys: String, CodingKey {
        case logoImageID, companyName, document, responsibleName
        case phone, whatsapp, email, website, instagram, address
        case accentHex, showProductPhotos
        case nextProposalNumber, defaultValidityDays, defaultPaymentTerms, defaultDeliveryTime, defaultNotes, footerText
    }
}
