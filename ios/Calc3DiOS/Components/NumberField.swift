import Calc3DCore
import SwiftUI

/// Como o valor do campo é mascarado e exibido.
enum NumberFieldStyle {
    case decimal(Int = 2)
    case money
    /// Peso guardado em gramas, digitado na unidade dos parâmetros fixos.
    case weight

    /// Texto mostrado quando o campo está vazio (valor zero).
    var zeroPlaceholder: String {
        if case .money = self { return "0,00" }
        return "0"
    }

    var isWeight: Bool {
        if case .weight = self { return true }
        return false
    }
}

/// Linha de formulário com campo numérico (teclado decimal com botão "OK"), unidade e dica.
struct NumberField: View {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var value: Double
    let unit: String
    var hint: String?
    var range: ClosedRange<Double> = 0...1_000_000
    var style: NumberFieldStyle = .decimal()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                MaskedNumberInput(title: title, value: $value, style: style, range: range)
                    .frame(width: 112)
                Text(style.isWeight ? model.settings.weightUnit.symbol : unit)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 40, alignment: .leading)
            }
            if let hint {
                Text(hint).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .frame(minHeight: Theme.minTouch)
    }
}

/// Campo de texto com máscara numérica brasileira aplicada enquanto se digita.
struct MaskedNumberInput: View {
    @Environment(AppModel.self) private var model
    let title: String
    @Binding var value: Double
    var style: NumberFieldStyle = .decimal()
    var range: ClosedRange<Double> = 0...1_000_000

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(title, text: textBinding, prompt: Text(style.zeroPlaceholder))
            .labelsHidden()
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .focused($isFocused)
            .frame(minHeight: Theme.minTouch)
            .onAppear { text = display(value) }
            .onChange(of: value) { _, newValue in if !isFocused { text = display(newValue) } }
            .onChange(of: isFocused) { _, focused in if !focused { text = display(value) } }
            .onChange(of: model.settings.weightUnit) { _, _ in text = display(value) }
    }

    private var unit: WeightUnit { model.settings.weightUnit }

    private var maxFraction: Int {
        switch style {
        case .decimal(let digits): digits
        case .money: 2
        case .weight: unit.fractionDigits
        }
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { text },
            set: { newText in
                let masked = NumberMask.live(newText, previous: text, maxFraction: maxFraction)
                text = masked
                if masked.isEmpty { value = min(max(0, range.lowerBound), range.upperBound); return }
                guard let typed = NumberMask.parse(masked) else { return }
                let stored = style.isWeight ? unit.toGrams(typed) : typed
                value = min(max(stored, range.lowerBound), range.upperBound)
            }
        )
    }

    private func display(_ stored: Double) -> String {
        if stored == 0 { return "" }
        return switch style {
        case .decimal(let digits): NumberMask.format(stored, maxFraction: digits)
        case .money: NumberMask.format(stored, minFraction: 2, maxFraction: 2)
        case .weight: NumberMask.format(unit.fromGrams(stored), maxFraction: unit.fractionDigits)
        }
    }
}
