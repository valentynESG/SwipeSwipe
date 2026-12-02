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
}
