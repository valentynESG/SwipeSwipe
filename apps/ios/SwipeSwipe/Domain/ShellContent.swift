import Foundation

/// The S00 welcome surface. Holds no user data and offers no actions.
struct ShellContent: Equatable {
    let titleKey: String
    let subtitleKey: String
    /// Feature controls shown on the surface. S00 deliberately has none.
    let controls: [String]

    var localizationKeys: [String] { [titleKey, subtitleKey] }

    static let welcome = ShellContent(titleKey: "shell.title", subtitleKey: "shell.subtitle", controls: [])
}

enum L10n {
    static func string(_ key: String, bundle: Bundle = .main) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    /// A localized format filled in for `locale`. Keys in Localizable.stringsdict choose their plural
    /// form from the first `%d` argument (S06-A02).
    static func format(_ key: String, _ arguments: CVarArg..., locale: Locale = .current, bundle: Bundle = .main) -> String {
        String(format: string(key, bundle: bundle), locale: locale, arguments: arguments)
    }

    /// A count with the locale's digits and grouping, for `%@` placeholders, for example "1,234".
    static func number(_ value: Int, locale: Locale = .current) -> String {
        FormatterCache.shared.numberText(value, locale: locale)
    }
}
