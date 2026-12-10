import SwiftUI
import UIKit

/// 3.1.2: jedna czytelna czcionka w całej aplikacji — IBM Plex Sans (OFL, pliki w Shared/Fonts, UIAppFonts w Info.plist).
/// Rozmiary skalują się z Dynamic Type (relativeTo). Gdy czcionki brak, iOS używa czcionki systemowej.
enum BrandFont {
    static let family = "IBM Plex Sans"
    private static func scaled(_ size: CGFloat, _ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        Font.custom(family, size: size, relativeTo: style).weight(weight)
    }
    static let largeTitle: Font = scaled(34, .largeTitle)
    static let title: Font = scaled(28, .title)
    static let title2: Font = scaled(22, .title2)
    static let title3: Font = scaled(20, .title3)
    static let headline: Font = scaled(17, .headline, .semibold)
    static let body: Font = scaled(17, .body)
    static let callout: Font = scaled(16, .callout)
    static let subheadline: Font = scaled(15, .subheadline)
    static let footnote: Font = scaled(13, .footnote)
    static let caption: Font = scaled(12, .caption)
    static let caption2: Font = scaled(11, .caption2)
    /// Duże liczby (kafelki, sumy) — stały rozmiar, cyfry tej samej szerokości.
    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { Font.custom(family, fixedSize: size).weight(weight).monospacedDigit() }
    /// Tekst o stałym rozmiarze (np. edytor notatki na liniach).
    static func fixed(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Font.custom(family, fixedSize: size).weight(weight) }
    // UIKit / PDF
    static func regular(_ size: CGFloat) -> UIFont { UIFont(name: "IBMPlexSans", size: size) ?? .systemFont(ofSize: size) }
    static func medium(_ size: CGFloat) -> UIFont { UIFont(name: "IBMPlexSans-Medm", size: size) ?? .systemFont(ofSize: size, weight: .medium) }
    static func semibold(_ size: CGFloat) -> UIFont { UIFont(name: "IBMPlexSans-SmBld", size: size) ?? .systemFont(ofSize: size, weight: .semibold) }
    static func bold(_ size: CGFloat) -> UIFont { UIFont(name: "IBMPlexSans-Bold", size: size) ?? .boldSystemFont(ofSize: size) }
}
