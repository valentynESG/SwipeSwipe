import SwiftUI
import UIKit

/// The chosen colors and their palette (S07-A01, S07-A27) and the swipe hint text choice (S07-A25).
/// Every change applies at once and saves locally, one color at a time.
@MainActor
final class AppearanceStore: ObservableObject {
    @Published private(set) var background: RGB
    @Published private(set) var choices: ColorChoices
    @Published private(set) var palette: Palette
    /// On unless the user turned it off (S07-A25).
    @Published private(set) var showsSwipeHintText: Bool

    private let storage: AppearanceStoring?

    init(storage: AppearanceStoring?) {
        self.storage = storage
        func saved(_ role: ColorRole) -> RGB? { storage?.loadColor(role).flatMap(RGB.init(hex:)) }
        let background = saved(.background) ?? BackgroundPreset.fallback.rgb
        var choices = ColorChoices()
        for role in ColorRole.allCases where role != .background { choices[role] = saved(role) }
        self.background = background
        self.choices = choices
        palette = Palette(background: background, choices: choices)
        showsSwipeHintText = storage?.loadSwipeHintText() ?? true
    }

    /// The preset matching the current background, or `nil` for a custom color.
    var selectedPreset: BackgroundPreset? { BackgroundPreset.matching(background) }

    func select(_ preset: BackgroundPreset) { set(.background, to: preset.rgb) }

    /// A custom opaque background, rounded to the stored 8-bit form so what is shown is what is saved.
    func setCustom(_ rgb: RGB) { set(.background, to: rgb) }

    /// The color shown for a role: the chosen one, else today's adaptive value.
    func color(_ role: ColorRole) -> RGB { palette.rgb(role) }

    /// The preset of a role whose color is the current one, if any.
    func selectedPreset(_ role: ColorRole) -> ColorPreset? {
        let current = color(role).hex
        return role.presets.first { $0.rgb.hex == current }
    }

    /// One color, applied at once and saved under its own attribute.
    func set(_ role: ColorRole, to rgb: RGB) {
        let stored = RGB(hex: rgb.hex) ?? rgb
        switch role {
        case .background:
            guard stored != background else { return }
            background = stored
        default:
            guard stored != choices[role] else { return }
            choices[role] = stored
        }
        palette = Palette(background: background, choices: choices)
        storage?.saveColor(stored.hex, for: role)
    }

    func setShowsSwipeHintText(_ shown: Bool) {
        guard shown != showsSwipeHintText else { return }
        showsSwipeHintText = shown
        storage?.saveSwipeHintText(shown)
    }

    /// Reset App Data (S07-A31): the saved choices are gone, so every color and the swipe hint text
    /// return to their defaults. Nothing is written: the store already holds no choice.
    func reload() {
        func saved(_ role: ColorRole) -> RGB? { storage?.loadColor(role).flatMap(RGB.init(hex:)) }
        background = saved(.background) ?? BackgroundPreset.fallback.rgb
        var reloaded = ColorChoices()
        for role in ColorRole.allCases where role != .background { reloaded[role] = saved(role) }
        choices = reloaded
        palette = Palette(background: background, choices: choices)
        showsSwipeHintText = storage?.loadSwipeHintText() ?? true
    }

    /// The fixed dark theme with the user's text and accent colors, for sheets and the practice.
    var sheetPalette: Palette { Palette(background: Theme.backgroundRGB, choices: choices) }
}

extension RGB {
    /// The sRGB components of a SwiftUI color, clamped; `nil` if it cannot be converted.
    init?(color: Color) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = UIColor(color).cgColor.converted(to: space, intent: .defaultIntent, options: nil),
            let components = converted.components, components.count >= 3
        else { return nil }
        self.init(red: Double(components[0]), green: Double(components[1]), blue: Double(components[2]))
    }
}

/// Pages pushed over the gallery (S07-A10, S07-A37). The drawer lists `drawer`; Analytics opens from Profile.
enum MenuDestination: String, Hashable, CaseIterable {
    /// Storage estimate, Analytics and Reset App Data (S07-A30, S07-A31, S07-A37), first in the drawer.
    case profile
    case settings
    /// Practice gestures and Show gesture guide (S07-A16).
    case help
    /// Deletion totals and Reset (S07-A08, S07-A51), pushed from Profile (S07-A37).
    case analytics
    /// The five color choices (S07-A27), pushed from Settings (S07-A49).
    case appearance
    /// The app language (S07-A50), pushed from Profile.
    case language

    /// The drawer's entries, in order (S07-A37).
    static let drawer: [MenuDestination] = [.profile, .settings, .help]

    var titleKey: LocalizedStringKey {
        switch self {
        case .settings: return "menu.settings"
        case .analytics: return "menu.analytics"
        case .help: return "menu.help"
        case .profile: return "menu.profile"
        case .appearance: return "settings.appearance"
        case .language: return "profile.language"
        }
    }

    var symbol: String {
        switch self {
        case .settings: return "gearshape"
        case .analytics: return "chart.pie"
        case .help: return "questionmark.circle"
        case .profile: return "person.crop.circle"
        case .appearance: return "paintpalette"
        case .language: return "globe"
        }
    }
}

/// Settings (S07-A62): which photo opens after marking one for deletion, which photos are shown, and the
/// Appearance page. The swipe hint text toggle moved to Help (S07-A61).
struct SettingsView: View {
    @ObservedObject var actions: ActionStore
    @ObservedObject var insights: InsightsStore
    @ObservedObject var gallery: GalleryStore

    var body: some View {
        Form {
            Section {
                // The same saved preference as before; Next Photo without one (S07-A40, S07-A62).
                ForEach(AdvanceDirection.allCases, id: \.self) { direction in
                    CheckmarkRow(
                        title: Text(LocalizedStringKey(direction.titleKey)),
                        isSelected: direction == actions.advanceDirection
                    ) {
                        actions.setAdvanceDirection(direction)
                    }
                    .accessibilityIdentifier("afterQueue.\(direction.rawValue)")
                }
            } header: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("settings.afterMarking")
                    Text("settings.afterMarking.subtitle")
                        .font(.footnote)
                        .textCase(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .listRowBackground(Theme.placeholder)
            ScopeSection(insights: insights, gallery: gallery)
            Section {
                NavigationLink(value: MenuDestination.appearance) {
                    Label(MenuDestination.appearance.titleKey, systemImage: MenuDestination.appearance.symbol)
                        .foregroundColor(Theme.title)
                }
                .accessibilityIdentifier("settings.appearance")
            }
            .listRowBackground(Theme.placeholder)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("settings.screen")
    }
}

/// Appearance (S07-A49): the five color rows of S07-A27, unchanged, on their own page under Settings.
struct AppearanceView: View {
    @ObservedObject var appearance: AppearanceStore

    var body: some View {
        Form {
            ForEach(ColorRole.allCases, id: \.self) { role in
                ColorRow(appearance: appearance, role: role)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("settings.appearance"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("appearance.screen")
    }
}

/// One color of Settings (S07-A27): six tappable presets in a single row, the custom picker under them,
/// and a note when the color is hard to see on the background.
private struct ColorRow: View {
    @ObservedObject var appearance: AppearanceStore
    let role: ColorRole

    /// Swatch and gap, in points: six 44 pt targets and five 8 pt gaps (304 pt) fit the iPhone 13's
    /// inset-grouped row (350 pt less 12 pt insets each side, 326 pt).
    static let swatchSide: CGFloat = 44
    static let spacing: CGFloat = 8

    var body: some View {
        let selected = appearance.selectedPreset(role)
        Section {
            HStack(spacing: Self.spacing) {
                ForEach(role.presets, id: \.self) { preset in
                    swatch(preset, selected: preset == selected)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
            ColorPicker(selection: binding, supportsOpacity: false) {
                HStack {
                    Text("settings.color.custom").foregroundColor(Theme.title)
                    if selected == nil {
                        Image(systemName: "checkmark")
                            .foregroundColor(Theme.accent)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityValue(Text(selected == nil ? "settings.background.selected" : ""))
            .accessibilityIdentifier("settings.\(role.rawValue).custom")
            if appearance.palette.isLowContrast(role) {
                Label("settings.color.lowContrast", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundColor(Theme.secondary)
                    .accessibilityIdentifier("settings.\(role.rawValue).lowContrast")
            }
        } header: {
            Text(LocalizedStringKey(role.titleKey))
        } footer: {
            if role == .background {
                Text("settings.background.footer").foregroundColor(Theme.secondary)
            }
        }
        .listRowBackground(Theme.placeholder)
    }

    private var binding: Binding<Color> {
        Binding(
            get: { appearance.color(role).color },
            set: { color in
                if let rgb = RGB(color: color) { appearance.set(role, to: rgb) }
            })
    }

    private func swatch(_ preset: ColorPreset, selected: Bool) -> some View {
        Button {
            appearance.set(role, to: preset.rgb)
        } label: {
            Circle()
                .fill(preset.rgb.color)
                .overlay(
                    Circle().stroke(
                        selected ? Theme.title : Theme.secondary.opacity(0.5), lineWidth: selected ? 3 : 1))
                .overlay {
                    if selected {
                        // A check in the color that reads on this swatch.
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(Palette(background: preset.rgb).title)
                    }
                }
                .frame(width: Self.swatchSide - 6, height: Self.swatchSide - 6)
                .frame(width: Self.swatchSide, height: Self.swatchSide)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LocalizedStringKey(preset.titleKey)))
        .accessibilityValue(Text(selected ? "settings.background.selected" : ""))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(
            role == .background ? "settings.swatch.\(preset.name)" : "settings.swatch.\(role.rawValue).\(preset.name)")
    }
}

/// Analytics (S07-A08, S07-A51): confirmed deletions and their estimated size, from the existing totals, then
/// Reset (moved from Profile, same confirmation and scope as S07-A31). Cards and the button use an 8 pt radius.
struct AnalyticsView: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @ObservedObject var pending: PendingStore
    @ObservedObject var profile: ProfileStore
    /// Observed so Reset follows Photos mutations as they start and end.
    @ObservedObject var actions: ActionStore
    /// Back to the gallery after a reset.
    let didReset: () -> Void
    @State private var confirmingReset = false

    /// Rows look like Profile's (S07-A64): the same grouped list, padding, corner radius and body text.
    static let rowInsets = ProfileView.rowInsets

    var body: some View {
        List {
            Section {
                DeletionTotalsRows(totals: pending.totals, idPrefix: "analytics")
                    .font(.body)
                    .listRowInsets(Self.rowInsets)
            } header: {
                Text("analytics.section")
            } footer: {
                Text("analytics.footer").foregroundColor(Theme.secondary)
            }
            .listRowBackground(Theme.placeholder)
            Section {
                Button(role: .destructive) {
                    confirmingReset = true
                } label: {
                    Label("analytics.reset", systemImage: "arrow.counterclockwise")
                        .foregroundColor(profile.canReset ? Theme.danger : Theme.secondary.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!profile.canReset)
                .listRowInsets(Self.rowInsets)
                .accessibilityIdentifier("analytics.reset")
            } footer: {
                Text(profile.isMutationInFlight ? "profile.reset.busy" : "profile.reset.footer")
                    .foregroundColor(Theme.secondary)
                    .accessibilityIdentifier("analytics.reset.footer")
            }
            .listRowBackground(Theme.placeholder)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("menu.analytics"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(Text("profile.reset.title"), isPresented: $confirmingReset) {
            Button("profile.reset.confirm", role: .destructive) {
                if profile.reset() { didReset() }
            }
            .accessibilityIdentifier("profile.reset.confirm")
            Button("profile.reset.cancel", role: .cancel) {}
                .accessibilityIdentifier("profile.reset.cancel")
        } message: {
            Text("profile.reset.message")
        }
        .alert(
            Text("profile.reset.failed"),
            isPresented: Binding(get: { profile.resetFailed }, set: { if !$0 { profile.dismissResetFailure() } })
        ) {
            Button("action.dismiss", role: .cancel) { profile.dismissResetFailure() }
        }
        .accessibilityIdentifier("analytics.screen")
    }
}

/// The grid header's menu icon, at the far left beside the title (S07-A36).
struct MenuButton: View {
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            // Slightly larger than the r12 body-size symbol (S07-A39).
            Label("menu.title", systemImage: "line.3.horizontal")
                .labelStyle(.iconOnly)
                .font(.title2.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .foregroundColor(palette.title)
        .accessibilityShowsLargeContentViewer {
            Label("menu.title", systemImage: "line.3.horizontal")
        }
        .accessibilityIdentifier("gallery.menu")
    }
}

/// The side drawer (S07-A10, S07-A16, S07-A37): Profile, Settings and Help, sliding in from the left edge. Tapping one closes the drawer and opens
/// it; tapping the dimmed area or swiping the drawer away closes it.
struct SideMenu: View {
    @Binding var isOpen: Bool
    let open: (MenuDestination) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: CGFloat = 0

    static let width: CGFloat = 280

    var body: some View {
        ZStack(alignment: .leading) {
            if isOpen {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .accessibilityLabel(Text("menu.close"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("menu.dismiss")
                    .transition(.opacity)
                panel
                    .offset(x: min(0, drag))
                    .gesture(
                        DragGesture(minimumDistance: 10)
                            .updating($drag) { value, state, _ in state = value.translation.width }
                            .onEnded { value in
                                if value.translation.width < -60 { close() }
                            })
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeOut(duration: 0.25), value: isOpen)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("menu.title")
                .font(.title2.weight(.bold))
                .foregroundColor(Theme.title)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)
            ForEach(MenuDestination.drawer, id: \.self) { destination in
                Button {
                    isOpen = false
                    open(destination)
                } label: {
                    Label(destination.titleKey, systemImage: destination.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundColor(Theme.title)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("menu.\(destination.rawValue)")
            }
            Spacer()
            PoweredByFooter()
                .frame(maxWidth: .infinity)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(Theme.placeholder.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("menu.drawer")
    }

    private func close() { isOpen = false }
}

/// "Powered by EasySoftGroup" at the bottom of the drawer (S07-A54). Only the company name is a link; it opens
/// the system browser, and the app itself sends nothing.
struct PoweredByFooter: View {
    /// Placeholder brand colors chosen by the owner on 2026-12-08 (blue-violet to warm gold); replace here.
    static let gradient = LinearGradient(
        colors: [
            Color(red: 0x5B / 255, green: 0x4B / 255, blue: 0xEB / 255),
            Color(red: 0xF2 / 255, green: 0xB6 / 255, blue: 0x40 / 255),
        ],
        startPoint: .leading, endPoint: .trailing)
    static let url = URL(string: "https://easysoftgroup.com")

    var body: some View {
        HStack(spacing: 4) {
            Text("menu.poweredBy")
                .foregroundColor(Theme.secondary)
            if let url = Self.url {
                Link(destination: url) {
                    Text(verbatim: "EasySoftGroup")
                        .fontWeight(.bold)
                        .foregroundStyle(Self.gradient)
                }
                .accessibilityHint(Text("menu.poweredBy.hint"))
                .accessibilityIdentifier("menu.poweredBy.link")
            }
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
    }
}
