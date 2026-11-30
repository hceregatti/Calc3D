import SwiftUI
import UIKit

/// Navegação entre campos pelo teclado: Anterior / Próximo / OK, e Return = próximo campo.
/// Percorre os campos de texto visíveis na tela, de cima para baixo.
@MainActor
enum KeyboardNavigator {
    /// Índice do campo de destino, ou nil para fechar o teclado (passou do primeiro/último).
    nonisolated static func target(current: Int?, count: Int, step: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current else { return step > 0 ? 0 : count - 1 }
        let next = current + step
        return (0..<count).contains(next) ? next : nil
    }

    /// Ordem de leitura: de cima para baixo e, na mesma linha, da esquerda para a direita.
    nonisolated static func readingOrder(_ frames: [(y: Double, x: Double)]) -> [Int] {
        frames.indices.sorted { a, b in
            let (fa, fb) = (frames[a], frames[b])
            if abs(fa.y - fb.y) > 8 { return fa.y < fb.y }
            return fa.x < fb.x
        }
    }

    static func move(_ step: Int) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        var fields: [UIView] = []
        collect(in: window, into: &fields)
        let frames = fields.map { view -> (y: Double, x: Double) in
            let rect = view.convert(view.bounds, to: window)
            return (Double(rect.minY), Double(rect.minX))
        }
        let ordered = readingOrder(frames).map { fields[$0] }
        let current = ordered.firstIndex { $0.isFirstResponder }
        if let index = target(current: current, count: ordered.count, step: step) {
            ordered[index].becomeFirstResponder()
        } else {
            ordered.first { $0.isFirstResponder }?.resignFirstResponder()
        }
    }

    private static var tapToDismiss: TapToDismiss?

    /// Instala (uma vez) um reconhecedor de toque na janela: tocar fora de um campo de digitação fecha o teclado.
    /// Não cancela o toque, então botões e linhas continuam funcionando normalmente.
    static func installTapToDismiss() {
        guard tapToDismiss == nil,
              let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        let handler = TapToDismiss()
        let recognizer = UITapGestureRecognizer(target: handler, action: #selector(TapToDismiss.tapped))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = handler
        window.addGestureRecognizer(recognizer)
        tapToDismiss = handler
    }

    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private static func collect(in view: UIView, into fields: inout [UIView]) {
        for sub in view.subviews where !sub.isHidden && sub.alpha > 0 {
            if let field = sub as? UITextField, field.isEnabled, field.window != nil { fields.append(field) }
            else if let text = sub as? UITextView, text.isEditable, text.window != nil { fields.append(text) }
            collect(in: sub, into: &fields)
        }
    }
}

/// Alvo do reconhecedor de toque: ignora toques dentro de campos de digitação.
@MainActor
private final class TapToDismiss: NSObject, UIGestureRecognizerDelegate {
    @objc func tapped() { KeyboardNavigator.dismiss() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

extension View {
    /// Barra única acima do teclado (Anterior, Próximo, OK), Return = próximo campo e toque fora fecha o teclado.
    /// Aplique UMA vez por tela (no Form), nunca em cada campo.
    func keyboardNavigation() -> some View {
        self
            .submitLabel(.next)
            .onSubmit { KeyboardNavigator.move(1) }
            .onAppear { KeyboardNavigator.installTapToDismiss() }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Button { KeyboardNavigator.move(-1) } label: { Image(systemName: "chevron.up") }
                        .accessibilityLabel("Campo anterior")
                    Button { KeyboardNavigator.move(1) } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Próximo campo")
                    Spacer()
                    Button("OK") { KeyboardNavigator.dismiss() }.fontWeight(.semibold)
                }
            }
    }
}
