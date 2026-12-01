/// Cor do design system com variantes clara e escura (hex 0xRRGGBB).
public struct ThemeColor: Sendable, Equatable {
    public let light: UInt32
    public let dark: UInt32

    public init(light: UInt32, dark: UInt32) {
        self.light = light
        self.dark = dark
    }
}

/// Tokens do design system Calc3D, fonte única para Mac e iPhone
/// (os mesmos de `web/src/design-system.css`; o teste confere a paridade).
public enum ThemeTokens {
    public static let ink = ThemeColor(light: 0x1C1C1A, dark: 0xF2F1EE)
    public static let ink2 = ThemeColor(light: 0x3A3A37, dark: 0xD6D5D0)
    public static let muted = ThemeColor(light: 0x6B6A66, dark: 0x9D9C97)
    public static let border = ThemeColor(light: 0xE7E6E2, dark: 0x34342F)
    public static let divider = ThemeColor(light: 0xEFEEEB, dark: 0x2B2B27)
    public static let fill = ThemeColor(light: 0xEFEEEB, dark: 0x2B2B27)
    public static let active = ThemeColor(light: 0xE9E8E4, dark: 0x34342F)
    public static let bg = ThemeColor(light: 0xF6F6F4, dark: 0x161614)
    public static let surface = ThemeColor(light: 0xFFFFFF, dark: 0x1F1F1C)

    /// Destaque padrão: preto e branco (a tinta). O usuário pode trocar em Ajustes (`AccentPalette`).
    public static let accent = AccentPalette.neutral.accent
    public static let onAccent = AccentPalette.neutral.onAccent

    public static let danger = ThemeColor(light: 0x8A2B22, dark: 0xE8867C)
    public static let warn = ThemeColor(light: 0x8A5A12, dark: 0xE0B067)
    public static let success = ThemeColor(light: 0x2F5D3A, dark: 0x8FC39B)

    /// Cores categóricas dos gráficos (uma por categoria de custo).
    public static let chart: [ThemeColor] = [
        ThemeColor(light: 0x2F6FDB, dark: 0x6EA4F5),
        ThemeColor(light: 0x38A6E8, dark: 0x7CC4F2),
        ThemeColor(light: 0x1A9E8F, dark: 0x4FC7B8),
        ThemeColor(light: 0x7A4FD1, dark: 0xA98AF0),
        ThemeColor(light: 0xC9A21A, dark: 0xE5C75A),
        ThemeColor(light: 0xD6403A, dark: 0xF0766F),
        ThemeColor(light: 0x3F9E3F, dark: 0x7FCF7F),
        ThemeColor(light: 0xD1479B, dark: 0xEE86C4),
    ]

    public static let radiusSm: Double = 8
    public static let radiusMd: Double = 10
    public static let radiusLg: Double = 16
}
