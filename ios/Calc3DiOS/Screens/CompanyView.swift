import Calc3DCore
import Calc3DShared
import PhotosUI
import SwiftUI
import UIKit

/// Personalizar orçamento: logo, dados e contatos, aparência do PDF, numeração e condições padrão.
struct CompanyView: View {
    @Environment(AppModel.self) private var model
    @State private var logoItem: PhotosPickerItem?
    @State private var hexText = ""
    @State private var hexInvalid = false
    @State private var previewURL: URL?
    @State private var failure: String?

    var body: some View {
        @Bindable var model = model
        let p = $model.company

        Form {
            Section {
                Label(model.companyHasUnsavedChanges ? "Alterações não salvas" : "Dados salvos",
                      systemImage: model.companyHasUnsavedChanges ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(model.companyHasUnsavedChanges ? Theme.warn : Theme.muted)
            } footer: { Text("Estes dados aparecem no cabeçalho, nas condições e no rodapé dos PDFs de orçamento.") }

            Section {
                HStack(spacing: 16) {
                    Group {
                        if let image = model.images.image(for: model.company.logoImageID) {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            VStack { Image(systemName: "photo.badge.plus").font(.title2); Text("Sem logo").font(.caption) }
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(width: 140, height: 80).background(Theme.bg)
                    .clipShape(.rect(cornerRadius: Theme.radiusMd, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radiusMd, style: .continuous).strokeBorder(Theme.border))
                    VStack(alignment: .leading, spacing: 8) {
                        PhotosPicker(selection: $logoItem, matching: .images) { Text("Escolher logo…") }
                            .frame(minHeight: Theme.minTouch)
                        if model.company.logoImageID != nil {
                            Button("Remover", role: .destructive) { model.company.logoImageID = nil }
                                .frame(minHeight: Theme.minTouch)
                        }
                    }
                }
            } header: { Text("Logo") } footer: {
                Text("PNG com fundo transparente fica melhor. A imagem é reduzida automaticamente.")
            }

            Section("Empresa") {
                TextField("Nome da empresa", text: p.companyName, prompt: Text("Ex.: Studio 3D Print")).frame(minHeight: Theme.minTouch)
                TextField("CNPJ / CPF", text: Binding(get: { model.company.document },
                                                      set: { model.company.document = TextMask.cpfCnpj($0) }),
                          prompt: Text("00.000.000/0001-00")).keyboardType(.numberPad).frame(minHeight: Theme.minTouch)
                TextField("Responsável (assinatura)", text: p.responsibleName, prompt: Text("Seu nome")).frame(minHeight: Theme.minTouch)
            }

            Section("Contato e endereço") {
                TextField("Telefone", text: Binding(get: { model.company.phone }, set: { model.company.phone = TextMask.phone($0) }),
                          prompt: Text("(11) 3000-0000")).keyboardType(.phonePad).frame(minHeight: Theme.minTouch)
                TextField("WhatsApp", text: Binding(get: { model.company.whatsapp }, set: { model.company.whatsapp = TextMask.phone($0) }),
                          prompt: Text("(11) 90000-0000")).keyboardType(.phonePad).frame(minHeight: Theme.minTouch)
                TextField("E-mail", text: p.email, prompt: Text("contato@empresa.com.br"))
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight: Theme.minTouch)
                TextField("Site", text: p.website, prompt: Text("www.empresa.com.br"))
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight: Theme.minTouch)
                TextField("Instagram", text: p.instagram, prompt: Text("@empresa"))
                    .textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight: Theme.minTouch)
                TextField("Endereço", text: p.address, prompt: Text("Rua, número, bairro\nCidade – UF, CEP"), axis: .vertical).lineLimit(2...4)
            }

            Section {
                ColorPicker("Cor de destaque", selection: Binding(get: { accentColor }, set: { setAccent($0) }), supportsOpacity: false)
                    .frame(minHeight: Theme.minTouch)
                HStack {
                    Text("Código da cor")
                    Spacer()
                    TextField("#RRGGBB", text: $hexText)
                        .multilineTextAlignment(.trailing).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .frame(width: 110).frame(minHeight: Theme.minTouch)
                        .onChange(of: hexText) { _, text in
                            if model.setAccentHex(text) { hexInvalid = false } else { hexInvalid = !text.isEmpty }
                        }
                }
                if hexInvalid {
                    Text("Use 6 dígitos hexadecimais, como #C2410C.").font(.footnote).foregroundStyle(Theme.warn)
                }
                Toggle("Mostrar fotos dos produtos no PDF", isOn: p.showProductPhotos).frame(minHeight: Theme.minTouch)
                TextField("Rodapé", text: p.footerText, prompt: Text("Obrigado pela preferência!")).frame(minHeight: Theme.minTouch)
            } header: { Text("Aparência do PDF") } footer: { Text("Produtos sem foto usam uma imagem padrão.") }

            Section {
                HStack {
                    Text("Próximo número")
                    Spacer()
                    TextField("Próximo número", value: Binding(
                        get: { model.company.nextProposalNumber },
                        set: { model.company.nextProposalNumber = max($0, 1) }), format: .number.grouping(.never))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 96).frame(minHeight: Theme.minTouch)
                }
                Stepper(value: p.defaultValidityDays, in: 0...365) {
                    LabeledContent("Validade", value: model.company.defaultValidityDays == 0
                                   ? "Sem validade" : "\(model.company.defaultValidityDays) dias")
                }
                .frame(minHeight: Theme.minTouch)
                TextField("Forma de pagamento", text: p.defaultPaymentTerms, axis: .vertical).lineLimit(1...4)
                TextField("Prazo de entrega", text: p.defaultDeliveryTime, axis: .vertical).lineLimit(1...3)
                TextField("Observações", text: p.defaultNotes, prompt: Text("Ex.: cores podem variar levemente"), axis: .vertical)
                    .lineLimit(2...6)
                Button("Restaurar condições padrão") { model.resetCompanyDefaults() }.frame(minHeight: Theme.minTouch)
            } header: { Text("Padrões para novos orçamentos") } footer: {
                Text("A numeração é atribuída ao salvar um orçamento pela primeira vez. Condições podem ser ajustadas em cada orçamento.")
            }

            Section {
                Button {
                    var cleared = CompanyProfile.defaults
                    cleared.nextProposalNumber = model.company.nextProposalNumber
                    model.company = cleared
                    hexText = cleared.accentHex
                } label: { Label("Limpar campos", systemImage: "eraser") }
                    .frame(minHeight: Theme.minTouch)
                Button { previewSample() } label: { Label("Pré-visualizar PDF de exemplo", systemImage: "eye") }
                    .frame(minHeight: Theme.minTouch)
                if let failure { Text(failure).font(.callout).foregroundStyle(Theme.danger) }
            }
        }
        .themedForm()
        .scrollDismissesKeyboard(.interactively)
        .keyboardNavigation()
        .navigationTitle("Personalizar orçamento")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salvar") { model.saveCompany() }.disabled(!model.companyHasUnsavedChanges)
            }
        }
        .onAppear { hexText = model.company.accentHex }
        .onChange(of: model.company.accentHex) { _, hex in if AccentColor.normalized(hexText) != hex { hexText = hex } }
        .onChange(of: logoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { model.setCompanyLogo(data) }
                logoItem = nil
            }
        }
        .sheet(item: Binding(get: { previewURL.map(PreviewItem.init) }, set: { if $0 == nil { previewURL = nil } })) { item in
            ActivityView(items: [item.url]).presentationDetents([.medium, .large])
        }
    }

    // MARK: - Cor

    private var accentColor: Color {
        let value = UInt32((AccentColor.normalized(model.company.accentHex) ?? "#1E6FD9").dropFirst(), radix: 16) ?? 0x1E6FD9
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    private func setAccent(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        model.setAccentHex(String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())))
    }

    // MARK: - Pré-visualização

    private func previewSample() {
        var sample = ProposalRecord(defaultsFrom: model.company, title: "Orçamento de exemplo")
        sample.number = max(model.company.nextProposalNumber, 1)
        sample.customerName = "Cliente Exemplo"
        sample.items = [
            ProposalItem(name: "Suporte de headset", details: "PLA preto, 120 g", quantity: 2, unitPrice: 45),
            ProposalItem(name: "Vaso decorativo", details: "Silk dourado", quantity: 1, unitPrice: 78.9),
        ]
        do {
            previewURL = try PDFShare.makePDF(proposal: sample, company: model.company, images: model.images)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct PreviewItem: Identifiable {
    let url: URL
    var id: URL { url }
}
