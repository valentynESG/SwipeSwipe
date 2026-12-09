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
    static func format(
        _ key: String, _ arguments: CVarArg..., locale: Locale = AppLanguage.currentLocale, bundle: Bundle = .main
    ) -> String {
        String(format: string(key, bundle: bundle), locale: locale, arguments: arguments)
    }

    /// A count with the locale's digits and grouping, for `%@` placeholders, for example "1,234".
    static func number(_ value: Int, locale: Locale = AppLanguage.currentLocale) -> String {
        FormatterCache.shared.numberText(value, locale: locale)
    }
}


/// The app's own language (S07-A60): English until the user chooses, whatever the iPhone's language.
/// Every app-owned string and format reads the chosen language's `.lproj` and locale.
enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case ukrainian = "uk"

    /// Each language in its own name, the same in every language.
    var nativeName: String {
        switch self {
        case .english: return "English"
        case .ukrainian: return "Українська"
        }
    }

    /// The locale for dates, numbers and sizes: the iPhone's region kept, the chosen language applied.
    var locale: Locale { locale(region: Locale.current.region?.identifier) }

    /// The language with `region` (the iPhone's), or its home region when there is none.
    func locale(region: String?) -> Locale {
        let fallback = self == .english ? "US" : "UA"
        return Locale(identifier: rawValue + "_" + (region ?? fallback))
    }

    /// Unknown or missing codes read as English.
    init(code: String?) {
        self = code.flatMap(AppLanguage.init(rawValue:)) ?? .english
    }

    // MARK: The active language

    private static let lock = NSLock()
    private static var active: AppLanguage = .english
    private static var bundles: [AppLanguage: Bundle] = [:]

    /// The language in use now. Set only by `LanguageStore` (and tests).
    static var current: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return active
        }
        set {
            lock.lock()
            active = newValue
            lock.unlock()
            LanguageBundle.install()
        }
    }

    /// The locale of the language in use now.
    static var currentLocale: Locale { current.locale }

    /// The `.lproj` bundle of `language` inside `base`, or `nil` when it is missing.
    static func bundle(for language: AppLanguage, in base: Bundle = .main) -> Bundle? {
        if base === Bundle.main {
            lock.lock()
            defer { lock.unlock() }
            if let cached = bundles[language] { return cached }
            guard let path = base.path(forResource: language.rawValue, ofType: "lproj"),
                let bundle = Bundle(path: path)
            else { return nil }
            bundles[language] = bundle
            return bundle
        }
        guard let path = base.path(forResource: language.rawValue, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }
}

/// Makes `Bundle.main` answer string lookups from the chosen language's `.lproj`, so SwiftUI `Text` keys,
/// `NSLocalizedString` and `L10n` all follow the in-app choice without a restart (S07-A60). Info.plist
/// strings (the Photos permission prompt) are read by iOS itself and keep the iPhone's language.
final class LanguageBundle: Bundle, @unchecked Sendable {
    private static let installLock = NSLock()
    private static var installed = false

    static func install() {
        installLock.lock()
        defer { installLock.unlock() }
        guard !installed else { return }
        installed = true
        object_setClass(Bundle.main, LanguageBundle.self)
    }

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        guard let bundle = AppLanguage.bundle(for: AppLanguage.current) else {
            return super.localizedString(forKey: key, value: value, table: tableName)
        }
        return bundle.localizedString(forKey: key, value: value, table: tableName)
    }
}
