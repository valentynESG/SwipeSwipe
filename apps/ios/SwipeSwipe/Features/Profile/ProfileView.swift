import SwiftUI

/// The app language (S07-A60): read once at launch and after Reset, saved locally on each choice, and applied
/// at once by setting `AppLanguage.current` (string lookups) and the root `\.locale` (formats, `Text` keys).
@MainActor
final class LanguageStore: ObservableObject {
    @Published private(set) var language: AppLanguage
    private let storage: LanguageStoring?

    init(storage: LanguageStoring?) {
        self.storage = storage
        let saved = AppLanguage(code: storage?.loadLanguage())
        language = saved
        AppLanguage.current = saved
    }

    func choose(_ language: AppLanguage) {
        guard language != self.language else { return }
        storage?.saveLanguage(language.rawValue)
        AppLanguage.current = language
        self.language = language
    }

    /// After Reset App Data: no saved choice, so English (S07-A60).
    func reload() {
        let saved = AppLanguage(code: storage?.loadLanguage())
        AppLanguage.current = saved
        if saved != language { language = saved }
    }
}

/// Profile (S07-A59): Language, then Analytics, in compact rows with the same slightly larger padding; each
/// whole row is tappable. Keeps the fixed dark theme, as Settings does.
struct ProfileView: View {
    /// 14 pt above and below one line of body text, 16 pt at the sides (S07-A59).
    static let rowInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)

    @ObservedObject var language: LanguageStore

    var body: some View {
        List {
            Section {
                NavigationLink(value: MenuDestination.language) {
                    HStack {
                        Label(MenuDestination.language.titleKey, systemImage: MenuDestination.language.symbol)
                            .foregroundColor(Theme.title)
                        Spacer()
                        Text(verbatim: language.language.nativeName).foregroundColor(Theme.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .listRowInsets(Self.rowInsets)
                .accessibilityIdentifier("profile.language")
                // Pushes Analytics on the gallery's stack: its Back returns here (S07-A37).
                NavigationLink(value: MenuDestination.analytics) {
                    Label("menu.analytics", systemImage: MenuDestination.analytics.symbol)
                        .foregroundColor(Theme.title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .listRowInsets(Self.rowInsets)
                .accessibilityIdentifier("profile.analytics")
            }
            .listRowBackground(Theme.placeholder)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("menu.profile"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("profile.screen")
    }
}

/// One choice of a single-choice list: the title, and a checkmark beside the current one (S07-A60, S07-A62).
/// The whole row is the button.
struct CheckmarkRow: View {
    let title: Text
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                title.foregroundColor(Theme.title)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundColor(Theme.accent)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(ProfileView.rowInsets)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Profile › Language (S07-A60): English and Українська, each in its own name, the current one checked.
/// A choice applies at once and is saved.
struct LanguageView: View {
    @ObservedObject var language: LanguageStore

    var body: some View {
        List {
            Section {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    CheckmarkRow(title: Text(verbatim: option.nativeName), isSelected: option == language.language) {
                        language.choose(option)
                    }
                    .environment(\.locale, option.locale)
                    .accessibilityIdentifier("language.\(option.rawValue)")
                }
            } footer: {
                Text("profile.language.footer").foregroundColor(Theme.secondary)
            }
            .listRowBackground(Theme.placeholder)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("profile.language"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("language.screen")
    }
}
