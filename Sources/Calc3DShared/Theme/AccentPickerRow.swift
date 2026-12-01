import SwiftUI

/// Escolha da cor de destaque do app: preto e branco (padrão), sugestões e cor livre.
/// Usado nos Ajustes do Mac e do iPhone.
public struct AccentPickerRow: View {
    private var store = AccentStore.shared

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ForEach(AccentPalette.presets, id: \.name) { preset in
                    swatch(name: preset.name, hex: preset.hex)
                }
                Spacer(minLength: 0)
            }
            HStack {
                ColorPicker("Cor personalizada", selection: customBinding, supportsOpacity: false)
                if store.hex != nil {
                    Button("Restaurar") { store.hex = nil }
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func swatch(name: String, hex: String?) -> some View {
        let selected = store.hex == hex
        let fill = Color(hex: AccentPalette.resolve(hex).accent.light)
        return Button { store.hex = hex } label: {
            Circle()
                .fill(fill)
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(.secondary.opacity(0.35)))
                .overlay {
                    if selected {
                        Image(systemName: "checkmark").font(.caption.bold())
                            .foregroundStyle(Color(hex: AccentPalette.resolve(hex).onAccent.light))
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(name)
    }

    private var customBinding: Binding<Color> {
        Binding(
            get: { Color(hex: AccentPalette.resolve(store.hex).accent.light) },
            set: { color in
                let c = color.resolve(in: EnvironmentValues())
                func byte(_ v: Float) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
                store.hex = String(format: "#%02X%02X%02X", byte(c.red), byte(c.green), byte(c.blue))
            }
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}
