import SwiftUI

/// An sRGB color with WCAG helpers, so palette decisions are unit-testable.
struct RGB: Equatable, Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    /// Channels are clamped to 0…1, so extended-range colors from a picker stay representable.
    init(red: Double, green: Double, blue: Double) {
        func clamp(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
        self.red = clamp(red)
        self.green = clamp(green)
        self.blue = clamp(blue)
    }

    /// 8-bit channels, for constants.
    init(bytes red: Int, _ green: Int, _ blue: Int) {
        self.init(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    /// "0E0E0E" or "#0E0E0E"; anything else is `nil`.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let value = UInt32(text, radix: 16) else {
            return nil
        }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }

    /// Uppercase "RRGGBB", the stored form (S07-A01).
    var hex: String {
        func byte(_ value: Double) -> Int { Int((value * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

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

    /// `fraction` of the way from `self` to `other`.
    func mixed(with other: RGB, _ fraction: Double) -> RGB {
        RGB(
            red: red + (other.red - red) * fraction, green: green + (other.green - green) * fraction,
            blue: blue + (other.blue - blue) * fraction)
    }

    static let white = RGB(red: 1, green: 1, blue: 1)
    static let black = RGB(red: 0, green: 0, blue: 0)
}

/// The background presets of Settings (S07-A01). Raw values are stable identifiers, not stored.
enum BackgroundPreset: String, CaseIterable, Sendable {
    case nearBlack
    case black
    case graphite
    case deepPurple
    case midnightBlue
    case forest

    var rgb: RGB {
        switch self {
        case .nearBlack: return RGB(bytes: 0x0E, 0x0E, 0x0E)
        case .black: return RGB(bytes: 0x00, 0x00, 0x00)
        case .graphite: return RGB(bytes: 0x2C, 0x2C, 0x2E)
        case .deepPurple: return RGB(bytes: 0x21, 0x0D, 0x40)
        case .midnightBlue: return RGB(bytes: 0x0F, 0x1B, 0x3D)
        case .forest: return RGB(bytes: 0x0F, 0x2A, 0x1C)
        }
    }

    var titleKey: String { "settings.background.\(rawValue)" }

    /// The preset with exactly this color, if any.
    static func matching(_ rgb: RGB) -> BackgroundPreset? {
        allCases.first { $0.rgb.hex == rgb.hex }
    }

    /// Used when nothing was chosen or the stored value is unusable.
    static let fallback = BackgroundPreset.nearBlack
}

/// The colors Settings can change (S07-A01, S07-A27). Raw values name the stored attributes' roles.
enum ColorRole: String, CaseIterable, Sendable {
    case background
    case text
    case favorite
    case delete
    case skip

    var titleKey: String { "settings.color.\(rawValue)" }

    /// The least contrast against the background before Settings notes it (S07-A27): text 4.5:1,
    /// accents 3:1 (non-text contrast). The background itself has none.
    var minimumContrast: Double? {
        switch self {
        case .background: return nil
        case .text: return Palette.minimumTextContrast
        case .favorite, .delete, .skip: return 3
        }
    }

    /// Six presets, shown in one row (S07-A27). The first of each accent and text row is today's value.
    var presets: [ColorPreset] {
        switch self {
        case .background:
            return BackgroundPreset.allCases.map { ColorPreset(role: self, name: $0.rawValue, rgb: $0.rgb) }
        case .text:
            return [
                ColorPreset(role: self, name: "nearWhite", rgb: Theme.titleRGB),
                ColorPreset(role: self, name: "white", rgb: RGB(bytes: 0xFF, 0xFF, 0xFF)),
                ColorPreset(role: self, name: "warmWhite", rgb: RGB(bytes: 0xFF, 0xF1, 0xDC)),
                ColorPreset(role: self, name: "silver", rgb: RGB(bytes: 0xD1, 0xD1, 0xD6)),
                ColorPreset(role: self, name: "lavender", rgb: RGB(bytes: 0xD8, 0xCF, 0xF5)),
                ColorPreset(role: self, name: "ink", rgb: RGB(bytes: 0x1C, 0x1C, 0x22)),
            ]
        case .favorite:
            return [
                ColorPreset(role: self, name: "green", rgb: Theme.accentRGB),
                ColorPreset(role: self, name: "teal", rgb: RGB(bytes: 0x2D, 0xD4, 0xBF)),
                ColorPreset(role: self, name: "lime", rgb: RGB(bytes: 0xA3, 0xE6, 0x35)),
                ColorPreset(role: self, name: "yellow", rgb: RGB(bytes: 0xFA, 0xCC, 0x15)),
                ColorPreset(role: self, name: "pink", rgb: RGB(bytes: 0xF4, 0x72, 0xB6)),
                ColorPreset(role: self, name: "sky", rgb: RGB(bytes: 0x38, 0xBD, 0xF8)),
            ]
        case .delete:
            return [
                ColorPreset(role: self, name: "coral", rgb: Theme.dangerRGB),
                ColorPreset(role: self, name: "red", rgb: RGB(bytes: 0xFF, 0x45, 0x3A)),
                ColorPreset(role: self, name: "rose", rgb: RGB(bytes: 0xFB, 0x71, 0x85)),
                ColorPreset(role: self, name: "orange", rgb: RGB(bytes: 0xF9, 0x73, 0x16)),
                ColorPreset(role: self, name: "magenta", rgb: RGB(bytes: 0xE8, 0x79, 0xF9)),
                ColorPreset(role: self, name: "crimson", rgb: RGB(bytes: 0xFF, 0x2D, 0x55)),
            ]
        case .skip:
            return [
                ColorPreset(role: self, name: "orange", rgb: Theme.accentAltRGB),
                ColorPreset(role: self, name: "amber", rgb: RGB(bytes: 0xFB, 0xBF, 0x24)),
                ColorPreset(role: self, name: "sky", rgb: RGB(bytes: 0x38, 0xBD, 0xF8)),
                ColorPreset(role: self, name: "violet", rgb: RGB(bytes: 0xA7, 0x8B, 0xFA)),
                ColorPreset(role: self, name: "cyan", rgb: RGB(bytes: 0x22, 0xD3, 0xEE)),
                ColorPreset(role: self, name: "silver", rgb: RGB(bytes: 0xC7, 0xC7, 0xCC)),
            ]
        }
    }
}

/// One preset swatch of a color row (S07-A27).
struct ColorPreset: Equatable, Hashable, Sendable {
    let role: ColorRole
    let name: String
    let rgb: RGB

    /// The VoiceOver name and identifier; background presets keep their S07-A01 names.
    var titleKey: String {
        role == .background ? "settings.background.\(name)" : "settings.color.\(role.rawValue).\(name)"
    }
}

/// The user's text and accent choices (S07-A27); `nil` keeps today's adaptive value.
struct ColorChoices: Equatable, Sendable {
    var text: RGB?
    var favorite: RGB?
    var delete: RGB?
    var skip: RGB?

    subscript(role: ColorRole) -> RGB? {
        get {
            switch role {
            case .background: return nil
            case .text: return text
            case .favorite: return favorite
            case .delete: return delete
            case .skip: return skip
            }
        }
        set {
            switch role {
            case .background: break
            case .text: text = newValue
            case .favorite: favorite = newValue
            case .delete: delete = newValue
            case .skip: skip = newValue
            }
        }
    }
}

/// Colors for one background (S07-A01): text and controls are chosen for contrast, so a light custom
/// background gets dark text and darker accents. Text colors meet 4.5:1 against the background.
/// A color the user chose (S07-A27) is used exactly as chosen; Settings notes low contrast instead.
struct Palette: Equatable {
    let backgroundRGB: RGB
    let titleRGB: RGB
    let secondaryRGB: RGB
    let accentRGB: RGB
    let accentAltRGB: RGB
    let dangerRGB: RGB
    let placeholderRGB: RGB

    static let minimumTextContrast = 4.5

    init(background: RGB, choices: ColorChoices = ColorChoices()) {
        backgroundRGB = background
        func contrast(_ color: RGB) -> Double { color.contrastRatio(against: background) }
        let isLight = contrast(.black) > contrast(.white)
        func firstReadable(_ candidates: [RGB], else fallback: RGB) -> RGB {
            if let first = candidates.first(where: { contrast($0) >= Self.minimumTextContrast }) {
                return first
            }
            return (candidates + [fallback]).max { contrast($0) < contrast($1) } ?? fallback
        }
        // Pure black or white always reaches about 4.58:1, so mid tones such as #777777 still read.
        let adaptiveTitle = isLight
            ? firstReadable([RGB(red: 0.07, green: 0.07, blue: 0.08)], else: .black)
            : firstReadable([Theme.titleRGB], else: .white)
        let title = choices.text ?? adaptiveTitle
        titleRGB = title
        func readable(_ candidates: [RGB]) -> RGB { firstReadable(candidates, else: adaptiveTitle) }
        secondaryRGB = choices.text.map { $0.mixed(with: background, 0.25) }
            ?? readable([adaptiveTitle.mixed(with: background, 0.25), adaptiveTitle])
        accentRGB = choices.favorite ?? readable([Theme.accentRGB, RGB(red: 0.0, green: 0.40, blue: 0.17)])
        accentAltRGB = choices.skip ?? readable([Theme.accentAltRGB, RGB(red: 0.60, green: 0.28, blue: 0.0)])
        dangerRGB = choices.delete ?? readable([Theme.dangerRGB, RGB(red: 0.68, green: 0.06, blue: 0.14)])
        placeholderRGB = background.mixed(with: title, 0.10)
    }

    static let `default` = Palette(background: BackgroundPreset.fallback.rgb)

    /// The effective color of a role.
    func rgb(_ role: ColorRole) -> RGB {
        switch role {
        case .background: return backgroundRGB
        case .text: return titleRGB
        case .favorite: return accentRGB
        case .delete: return dangerRGB
        case .skip: return accentAltRGB
        }
    }

    /// Whether a role falls below its minimum contrast against the background (S07-A27).
    func isLowContrast(_ role: ColorRole) -> Bool {
        guard let minimum = role.minimumContrast else { return false }
        return rgb(role).contrastRatio(against: backgroundRGB) < minimum
    }

    /// A light background: black reads better on it than white. Independent of a chosen text color.
    var isLight: Bool { RGB.black.contrastRatio(against: backgroundRGB) > RGB.white.contrastRatio(against: backgroundRGB) }
    var background: Color { backgroundRGB.color }
    var title: Color { titleRGB.color }
    var secondary: Color { secondaryRGB.color }
    var accent: Color { accentRGB.color }
    var accentAlt: Color { accentAltRGB.color }
    var danger: Color { dangerRGB.color }
    var placeholder: Color { placeholderRGB.color }
    /// System controls (menus, sheets) follow the background's lightness.
    var colorScheme: ColorScheme { isLight ? .light : .dark }
}

extension Palette {
    /// Text on the app's own dark backings (hint capsules, marks): the chosen text color when it reads
    /// there (4.5:1 against black), else the fixed near-white.
    var titleOnDark: Color {
        titleRGB.contrastRatio(against: .black) >= Self.minimumTextContrast ? title : Theme.title
    }
}

private struct SwipeHintTextKey: EnvironmentKey {
    static let defaultValue = true
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.default
}

extension EnvironmentValues {
    /// Whether the swipe hint shows its text next to the icon (S07-A25).
    var showsSwipeHintText: Bool {
        get { self[SwipeHintTextKey.self] }
        set { self[SwipeHintTextKey.self] = newValue }
    }

    /// The palette of the chosen background (S07-A01). Sheets use the fixed `Theme`.
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// The fixed dark palette (P18) for sheets and the default background.
enum Theme {
    /// Near black #0E0E0E (S07-A01; deep purple before).
    static let backgroundRGB = BackgroundPreset.nearBlack.rgb
    /// Near-white title, contrast about 18:1 on the surface.
    static let titleRGB = RGB(red: 0.97, green: 0.96, blue: 1.0)
    /// Soft lavender body text, contrast about 11:1 on the surface.
    static let secondaryRGB = RGB(red: 0.80, green: 0.76, blue: 0.92)

    /// Vivid green accent for primary actions.
    static let accentRGB = RGB(red: 0.36, green: 0.92, blue: 0.52)
    /// Vivid orange accent for secondary state such as unavailable items.
    static let accentAltRGB = RGB(red: 1.0, green: 0.62, blue: 0.24)
    /// Coral red for queued deletions, contrast above 4.5:1 on the surface.
    static let dangerRGB = RGB(red: 1.0, green: 0.42, blue: 0.48)
    /// Thumbnail placeholder, slightly lifted from the surface.
    static let placeholderRGB = RGB(red: 0.15, green: 0.15, blue: 0.16)

    static var background: Color { backgroundRGB.color }
    static var accent: Color { accentRGB.color }
    static var accentAlt: Color { accentAltRGB.color }
    static var placeholder: Color { placeholderRGB.color }
    static var danger: Color { dangerRGB.color }
    static var title: Color { titleRGB.color }
    static var secondary: Color { secondaryRGB.color }
}
