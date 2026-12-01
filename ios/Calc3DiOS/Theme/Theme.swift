import Calc3DShared
import SwiftUI
import UIKit

/// Tokens do design system Calc3D (os mesmos do Mac e da web, via `ThemeTokens`),
/// com variante clara e escura.
enum Theme {
    static let ink = adaptive(ThemeTokens.ink)
    static let ink2 = adaptive(ThemeTokens.ink2)
    static let muted = adaptive(ThemeTokens.muted)
    static let border = adaptive(ThemeTokens.border)
    static let divider = adaptive(ThemeTokens.divider)
    static let fill = adaptive(ThemeTokens.fill)
    static let active = adaptive(ThemeTokens.active)
    static let bg = adaptive(ThemeTokens.bg)
    static let surface = adaptive(ThemeTokens.surface)

    // Padrão preto e branco; o usuário escolhe em Parâmetros fixos. Computadas para que
    // ler `AccentStore` dentro do `body` redesenhe a tela quando a cor muda.
    static var accent: Color { adaptive(AccentStore.shared.colors.accent) }
    static var onAccent: Color { adaptive(AccentStore.shared.colors.onAccent) }

    static let danger = adaptive(ThemeTokens.danger)
    static let warn = adaptive(ThemeTokens.warn)
    static let success = adaptive(ThemeTokens.success)

    static let chart: [Color] = ThemeTokens.chart.map { adaptive($0) }

    static let radiusSm = CGFloat(ThemeTokens.radiusSm)
    static let radiusMd = CGFloat(ThemeTokens.radiusMd)
    static let radiusLg = CGFloat(ThemeTokens.radiusLg)

    /// Altura mínima de qualquer alvo de toque (guia da Apple: 44 pt).
    static let minTouch: CGFloat = 44

    private static func adaptive(_ token: ThemeColor) -> Color {
        Color(uiColor: UIColor { traits in
            rgb(traits.userInterfaceStyle == .dark ? token.dark : token.light)
        })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
