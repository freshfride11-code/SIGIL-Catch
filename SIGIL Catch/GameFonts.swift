import CoreText
import SwiftUI
import UIKit

/// The game's chunky cartoon face: Luckiest Guy (Apache 2.0), bundled in
/// Resources/Fonts. It is registered at runtime, so no Info.plist entry is needed;
/// if it ever fails to load, text falls back to the system's black rounded face.
enum GameFonts {
    static let displayName = "LuckiestGuy-Regular"
    private static let fileName = "LuckiestGuy-Regular"

    /// Registers the bundled font once. True when the game face is ready to use.
    @discardableResult
    static func register() -> Bool { isRegistered }

    private static let isRegistered: Bool = {
        if UIFont(name: displayName, size: 12) != nil { return true }
        guard let url = Bundle(for: BundleToken.self).url(forResource: fileName, withExtension: "ttf") else {
            return false
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return UIFont(name: displayName, size: 12) != nil
    }()

    /// For text drawn on the game canvas (PERFECT, SPEED UP).
    static func uiFont(size: CGFloat) -> UIFont {
        if register(), let font = UIFont(name: displayName, size: size) {
            return font
        }
        let fallback = UIFont.systemFont(ofSize: size, weight: .black)
        return fallback.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? fallback
    }

    /// For SwiftUI text (HUD, start and game-over screens).
    static func display(_ size: CGFloat) -> Font {
        register() ? .custom(displayName, fixedSize: size) : .system(size: size, weight: .black, design: .rounded)
    }
}

private final class BundleToken {}
