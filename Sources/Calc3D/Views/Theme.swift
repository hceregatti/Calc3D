import AppKit
import Calc3DShared
import SwiftUI

/// Tokens do design system Calc3D (neutro / minimalista), os mesmos da versão web
/// em `web/src/design-system.css`. Cada cor tem variante clara e escura.
enum Theme {
    // Paleta base
    static let ink = adaptive(ThemeTokens.ink)
    static let ink2 = adaptive(ThemeTokens.ink2)
    static let muted = adaptive(ThemeTokens.muted)
    static let border = adaptive(ThemeTokens.border)
    static let divider = adaptive(ThemeTokens.divider)
    static let fill = adaptive(ThemeTokens.fill)
    static let active = adaptive(ThemeTokens.active)
    static let bg = adaptive(ThemeTokens.bg)
    static let surface = adaptive(ThemeTokens.surface)

    // Cor de destaque (padrão preto e branco; o usuário escolhe em Parâmetros) e o texto sobre ela.
    // Computadas: ler `AccentStore` dentro do `body` faz a tela redesenhar quando a cor muda.
    static var accent: Color { adaptive(AccentStore.shared.colors.accent) }
    static var onAccent: Color { adaptive(AccentStore.shared.colors.onAccent) }

    // Estados (discretos)
    static let danger = adaptive(ThemeTokens.danger)
    static let warn = adaptive(ThemeTokens.warn)
    static let success = adaptive(ThemeTokens.success)

    /// Cores categóricas dos gráficos, distintas entre si (uma por categoria de custo).
    static let chart: [Color] = ThemeTokens.chart.map { adaptive($0) }

    // Raios
    static let radiusSm: CGFloat = CGFloat(ThemeTokens.radiusSm)
    static let radiusMd: CGFloat = CGFloat(ThemeTokens.radiusMd)
    static let radiusLg: CGFloat = CGFloat(ThemeTokens.radiusLg)

    private static func adaptive(_ token: ThemeColor) -> Color {
        let (light, dark) = (token.light, token.dark)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light)
        })
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }
}

/// Botão primário do design system: fundo na cor de destaque, texto legível sobre ela.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.85 : 1),
                        in: .rect(cornerRadius: Theme.radiusMd, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.rect(cornerRadius: Theme.radiusMd))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

/// Link discreto: texto em tinta secundária com sublinhado sutil.
struct SubtleLinkButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(configuration.isPressed ? Theme.accent : Theme.ink2)
            .underline(color: Theme.border)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == SubtleLinkButtonStyle {
    static var subtleLink: SubtleLinkButtonStyle { SubtleLinkButtonStyle() }
}

extension View {
    /// Cartão do design system: superfície branca, borda fina, sem sombra.
    func card() -> some View {
        padding(20)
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
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
    }
}
