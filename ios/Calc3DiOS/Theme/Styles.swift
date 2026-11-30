import SwiftUI

/// Botão primário: fundo na cor de destaque, texto legível sobre ela, alvo de toque de 44 pt.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 16)
            .frame(minHeight: Theme.minTouch)
            .frame(maxWidth: .infinity)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.85 : 1),
                        in: .rect(cornerRadius: Theme.radiusMd, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.rect(cornerRadius: Theme.radiusMd))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

/// Link discreto: tinta secundária com sublinhado sutil, alvo de toque de 44 pt.
struct SubtleLinkButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(configuration.isPressed ? Theme.accent : Theme.ink2)
            .underline(color: Theme.border)
            .frame(minHeight: Theme.minTouch)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == SubtleLinkButtonStyle {
    static var subtleLink: SubtleLinkButtonStyle { SubtleLinkButtonStyle() }
}

extension View {
    /// Cartão do design system: superfície, borda fina, sem sombra.
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface()
    }

    /// Fundo e borda de cartão, sem padding.
    func surface(cornerRadius: CGFloat = Theme.radiusLg) -> some View {
        background(Theme.surface, in: .rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.border))
    }

    /// Formulário agrupado sobre o fundo do app.
    func themedForm() -> some View {
        scrollContentBackground(.hidden).background(Theme.bg)
    }
}
