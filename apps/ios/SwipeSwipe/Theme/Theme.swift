import SwiftUI

/// An sRGB color with WCAG helpers, so palette decisions are unit-testable.
struct RGB: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.039_28 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    func contrastRatio(against other: RGB) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// Minimal dark palette (P18).
enum Theme {
    /// Deep purple surface.
    static let backgroundRGB = RGB(red: 0.13, green: 0.05, blue: 0.25)
    /// Near-white title, contrast about 16:1 on the surface.
    static let titleRGB = RGB(red: 0.97, green: 0.96, blue: 1.0)
    /// Soft lavender body text, contrast about 10:1 on the surface.
    static let secondaryRGB = RGB(red: 0.80, green: 0.76, blue: 0.92)

    static var background: Color { backgroundRGB.color }
    static var title: Color { titleRGB.color }
    static var secondary: Color { secondaryRGB.color }
}
