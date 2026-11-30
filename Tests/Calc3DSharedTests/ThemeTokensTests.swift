import Foundation
import Testing
import Calc3DShared

@Suite struct ThemeTokensTests {
    @Test func accentMatchesDesignSystem() {
        #expect(ThemeTokens.accent.light == 0xC2410C)
        #expect(ThemeTokens.accent.dark == 0xF2784B)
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
