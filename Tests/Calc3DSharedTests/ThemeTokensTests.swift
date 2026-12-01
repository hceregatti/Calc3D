import Foundation
import Testing
@testable import Calc3DShared

@Suite struct ThemeTokensTests {
    @Test func defaultAccentIsBlackAndWhite() {
        #expect(ThemeTokens.accent.light == ThemeTokens.ink.light)
        #expect(ThemeTokens.accent.dark == ThemeTokens.ink.dark)
        #expect(AccentPalette.resolve(nil) == AccentPalette.neutral)
        #expect(AccentPalette.resolve("zzz") == AccentPalette.neutral)
    }

    @Test func customAccentKeepsContrastInBothModes() {
        for preset in AccentPalette.presets {
            let colors = AccentPalette.resolve(preset.hex)
            #expect(AccentPalette.contrast(colors.accent.light, 0xFFFFFF) >= 4.5)
            #expect(AccentPalette.contrast(colors.accent.dark, 0x161614) >= 4.5)
            #expect(AccentPalette.contrast(colors.onAccent.light, colors.accent.light) >= 4.5)
            #expect(AccentPalette.contrast(colors.onAccent.dark, colors.accent.dark) >= 4.5)
        }
        // Amarelo claro é escurecido no modo claro; azul-marinho é clareado no escuro.
        #expect(AccentPalette.resolve("#FFEB3B").accent.light != 0xFFEB3B)
        #expect(AccentPalette.resolve("#000080").accent.dark != 0x000080)
        #expect(AccentPalette.resolve("#2563eb").accent.light == 0x2563EB)
    }

    @Test func normalizesHex() {
        #expect(AccentPalette.normalized(" #c2410c ") == "#C2410C")
        #expect(AccentPalette.normalized("C2410C") == "#C2410C")
        #expect(AccentPalette.normalized("12345") == nil)
    }

    @Test func chartHasEightColors() {
        #expect(ThemeTokens.chart.count == 8)
    }

    #if os(macOS)
    // Só no macOS: lê web/src/design-system.css por #filePath, ausente no simulador iOS.
    /// Lê o primeiro bloco `:root` (modo claro) do CSS da web.
    private func lightWebTokens() throws -> [String: UInt32] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("web/src/design-system.css")
        guard let css = try? String(contentsOf: url, encoding: .utf8) else {
            Issue.record("design-system.css não encontrado em \(url.path)")
            throw CocoaError(.fileReadNoSuchFile)
        }
        guard let start = css.range(of: ":root {") ?? css.range(of: ":root{"),
              let end = css.range(of: "}", range: start.upperBound..<css.endIndex) else {
            Issue.record("bloco :root não encontrado em design-system.css")
            throw CocoaError(.fileReadCorruptFile)
        }
        let block = String(css[start.upperBound..<end.lowerBound])
        let regex = try NSRegularExpression(pattern: #"--(c-[a-z0-9-]+)\s*:\s*#([0-9a-fA-F]{6})\s*;"#)
        var result: [String: UInt32] = [:]
        let ns = block as NSString
        for m in regex.matches(in: block, range: NSRange(location: 0, length: ns.length)) {
            result[ns.substring(with: m.range(at: 1))] = UInt32(ns.substring(with: m.range(at: 2)), radix: 16)
        }
        return result
    }

    @Test func webTokensMatch() throws {
        let web = try lightWebTokens()
        var expected: [String: UInt32] = [
            "c-accent": ThemeTokens.accent.light,
            "c-bg": ThemeTokens.bg.light,
            "c-surface": ThemeTokens.surface.light,
            "c-ink": ThemeTokens.ink.light,
        ]
        for (i, c) in ThemeTokens.chart.enumerated() { expected["c-chart-\(i + 1)"] = c.light }
        for (name, hex) in expected {
            #expect(web[name] == hex, "--\(name): web=\(web[name].map { String($0, radix: 16) } ?? "ausente") tokens=\(String(hex, radix: 16))")
        }
    }
    #endif
}
