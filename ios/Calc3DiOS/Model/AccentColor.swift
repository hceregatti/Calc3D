import Foundation

/// Cor de destaque do PDF no formato `#RRGGBB`.
enum AccentColor {
    /// Devolve `#RRGGBB` em maiúsculas, ou nil se o texto não for uma cor hexadecimal de 6 dígitos.
    static func normalized(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, value.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + value.uppercased()
    }
}
