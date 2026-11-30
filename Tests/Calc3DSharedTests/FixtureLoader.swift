import Foundation

/// Localiza as fixtures tanto no SwiftPM (`Bundle.module`) quanto no alvo de testes do Xcode (iOS).
enum FixtureLoader {
    private final class Anchor {}

    static var bundle: Bundle {
        #if SWIFT_PACKAGE
        Bundle.module
        #else
        Bundle(for: Anchor.self)
        #endif
    }

    static func url(_ name: String, _ ext: String) -> URL? {
        bundle.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
    }
}
