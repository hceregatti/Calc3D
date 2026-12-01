import Foundation
import Observation

/// Cores de destaque resolvidas para os modos claro e escuro.
public struct AccentColors: Sendable, Equatable {
    public let accent: ThemeColor
    public let onAccent: ThemeColor
}

/// Cálculo da cor de destaque escolhida pelo usuário.
///
/// Sem escolha, o app é preto e branco (a tinta do tema vira o destaque). Com uma cor
/// personalizada, ela é ajustada em cada modo para manter contraste legível com o fundo
/// (mesma regra de `web/src/accent.ts`).
public enum AccentPalette {
    /// Sugestões mostradas nos Ajustes. O primeiro (nil) é o padrão preto e branco.
    public static let presets: [(name: String, hex: String?)] = [
        ("Preto e branco", nil),
        ("Terracota", "#C2410C"),
        ("Azul", "#2563EB"),
        ("Verde", "#15803D"),
        ("Roxo", "#7C3AED"),
        ("Rosa", "#DB2777"),
    ]

    /// Padrão neutro: tinta como destaque.
    public static let neutral = AccentColors(
        accent: ThemeColor(light: 0x1C1C1A, dark: 0xF2F1EE),
        onAccent: ThemeColor(light: 0xFFFFFF, dark: 0x161614)
    )

    /// Devolve `#RRGGBB` em maiúsculas, ou nil se o texto não for uma cor de 6 dígitos.
    public static func normalized(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, value.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + value.uppercased()
    }

    public static func value(of hex: String) -> UInt32? {
        guard let n = normalized(hex) else { return nil }
        return UInt32(n.dropFirst(), radix: 16)
    }

    /// Cores para o destaque `hex` (nil ou inválido = preto e branco).
    public static func resolve(_ hex: String?) -> AccentColors {
        guard let hex, let base = value(of: hex) else { return neutral }
        let bgLight: UInt32 = 0xFFFFFF, bgDark: UInt32 = 0x161614
        let light = adjust(base, against: bgLight, toward: 0x000000)
        let dark = adjust(base, against: bgDark, toward: 0xFFFFFF)
        return AccentColors(
            accent: ThemeColor(light: light, dark: dark),
            onAccent: ThemeColor(light: readableText(on: light), dark: readableText(on: dark))
        )
    }

    /// Mistura a cor com `target` até ter contraste ≥ 4,5 contra `background`.
    static func adjust(_ color: UInt32, against background: UInt32, toward target: UInt32) -> UInt32 {
        var result = color
        var t = 0.0
        while contrast(result, background) < 4.5 && t < 1 {
            t += 0.05
            result = mix(color, target, t)
        }
        return result
    }

    /// Branco ou quase preto, o que tiver mais contraste sobre `background`.
    static func readableText(on background: UInt32) -> UInt32 {
        contrast(0xFFFFFF, background) >= contrast(0x161614, background) ? 0xFFFFFF : 0x161614
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * t).rounded())
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }

    static func luminance(_ hex: UInt32) -> Double {
        func lin(_ shift: UInt32) -> Double {
            let c = Double((hex >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(16) + 0.7152 * lin(8) + 0.0722 * lin(0)
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

/// Cor de destaque escolhida no aparelho (não sincroniza). As telas leem `colors` no
/// `body`, então a Observação as redesenha sozinha quando a cor muda.
@Observable
public final class AccentStore: @unchecked Sendable {
    public static let defaultsKey = "calc3d.accent"
    public static let shared = AccentStore()

    /// `#RRGGBB` ou nil para o padrão preto e branco.
    public var hex: String? {
        didSet {
            if let hex { UserDefaults.standard.set(hex, forKey: Self.defaultsKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.defaultsKey) }
        }
    }

    public var colors: AccentColors { AccentPalette.resolve(hex) }

    private init() {
        hex = UserDefaults.standard.string(forKey: Self.defaultsKey).flatMap(AccentPalette.normalized)
    }
}
