import Foundation
import UIKit
import UniformTypeIdentifiers

/// Pasta escolhida pelo usuário (iCloud Drive etc.), lembrada por bookmark. Um bookmark expirado
/// ou ilegível some e `resolve()` devolve nil: o app pede para escolher a pasta de novo.
@MainActor
final class FolderAccess {
    private let defaults: UserDefaults
    private let key: String
    private var accessed: URL?

    init(defaults: UserDefaults = .standard, key: String) {
        self.defaults = defaults
        self.key = key
    }

    var hasStoredBookmark: Bool { defaults.data(forKey: key) != nil }

    /// Guarda o bookmark da pasta escolhida.
    func save(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        defaults.set(try url.bookmarkData(options: []), forKey: key)
    }

    /// Resolve a pasta e mantém o acesso aberto enquanto o app a usa. Nil = escolha de novo.
    func resolve() -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale), !stale else {
            clear()
            return nil
        }
        if accessed != url {
            accessed?.stopAccessingSecurityScopedResource()
            _ = url.startAccessingSecurityScopedResource()
            accessed = url
        }
        return url
    }

    func clear() {
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
        defaults.removeObject(forKey: key)
    }

    /// Mostra o seletor de pastas e guarda a escolha. Nil se o usuário cancelar ou algo falhar.
    func choose() async -> URL? {
        guard let url = await FolderPickerPresenter.pick() else { return nil }
        guard (try? save(url)) != nil else { return nil }
        return resolve()
    }
}

/// Apresenta o `UIDocumentPickerViewController` de pastas a partir da tela visível.
@MainActor
private final class FolderPickerPresenter: NSObject, UIDocumentPickerDelegate {
    private var continuation: CheckedContinuation<URL?, Never>?
    private static var current: FolderPickerPresenter?

    static func pick() async -> URL? {
        let presenter = FolderPickerPresenter()
        current = presenter
        defer { current = nil }
        return await withCheckedContinuation { continuation in
            presenter.continuation = continuation
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = presenter
            picker.allowsMultipleSelection = false
            guard let top = topViewController() else { continuation.resume(returning: nil); return }
            top.present(picker, animated: true)
        }
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        continuation?.resume(returning: urls.first)
        continuation = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        continuation?.resume(returning: nil)
        continuation = nil
    }
}
