import SwiftUI
import UIKit

/// Routes between access surfaces, the gallery with its side menu and pushed Settings and Analytics pages
/// (S07-A10), the viewer and the queue; applies the chosen background palette (S07-A01); forwards
/// lifecycle and memory pressure.
struct RootView: View {
    @ObservedObject var store: GalleryStore
    @ObservedObject var viewer: ViewerStore
    @ObservedObject var actions: ActionStore
    @ObservedObject var pending: PendingStore
    @ObservedObject var storage: StorageStore
    @ObservedObject var insights: InsightsStore
    @ObservedObject var appearance: AppearanceStore
    @ObservedObject var guide: GuideStore
    @ObservedObject var profile: ProfileStore
    @ObservedObject var language: LanguageStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var menuOpen = false
    /// The pushed menu page. The gallery stays underneath, so Back finds it where it was.
    @State private var path: [MenuDestination] = []
    /// The first page came from the drawer: Back from it returns to the open drawer (S07-A65). Programmatic
    /// returns (Reset, practice, the gesture guide) clear it first.
    @State private var returnsToDrawer = false
    /// The gesture practice, over everything; the gallery underneath keeps its scroll, sort and filter.
    @State private var practiceOpen = false
    /// The gesture guide over a demo photo, when the gallery has no photo to show it on (S07-A53).
    @State private var guideDemoOpen = false

    var body: some View {
        ZStack {
            appearance.palette.background.ignoresSafeArea()
            switch store.screen {
            case .gallery:
                if viewer.route == .viewer {
                    ViewerView(
                        viewer: viewer, gallery: store, actions: actions, pending: pending, storage: storage,
                        guide: guide)
                } else {
                    NavigationStack(path: $path) {
                        GalleryView(
                            store: store, viewer: viewer, actions: actions, pending: pending, storage: storage,
                            insights: insights, openMenu: { menuOpen = true }
                        )
                        .background(appearance.palette.background.ignoresSafeArea())
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationDestination(for: MenuDestination.self) { destination in
                            // Pages keep the fixed dark theme, as sheets do.
                            Group {
                                switch destination {
                                case .settings:
                                    SettingsView(actions: actions, insights: insights, gallery: store)
                                case .appearance: AppearanceView(appearance: appearance)
                                case .help:
                                    HelpView(appearance: appearance, practice: { practiceOpen = true }) { showGuide() }
                                case .analytics:
                                    // After Reset: back to the gallery with first-launch defaults (S07-A31, S07-A51).
                                    AnalyticsView(pending: pending, profile: profile, actions: actions) {
                                        returnsToDrawer = false
                                        menuOpen = false
                                        path = []
                                    }
                                case .profile: ProfileView(language: language)
                                case .language: LanguageView(language: language)
                                }
                            }
                            .environment(\.palette, .default)
                        }
                    }
                    // A drawer entry replaces whatever was pushed; Analytics is pushed from Profile (S07-A37).
                    SideMenu(isOpen: $menuOpen) { destination in
                        returnsToDrawer = true
                        path = [destination]
                    }
                }
            case .explain, .requesting, .denied, .restricted, .unsupported:
                AccessView(store: store) { practiceOpen = true }
            }
        }
        .environment(\.palette, appearance.palette)
        .environment(\.showsSwipeHintText, appearance.showsSwipeHintText)
        .fullScreenCover(isPresented: $practiceOpen) {
            // Exits to the gallery (or the access screen) as it was (S07-A18).
            PracticeView(
                advanceDirection: actions.advanceDirection, palette: appearance.sheetPalette,
                showsSwipeHintText: appearance.showsSwipeHintText
            ) {
                practiceOpen = false
                returnsToDrawer = false
                path = []
            }
        }
        .fullScreenCover(isPresented: $guideDemoOpen) {
            PracticeView(
                advanceDirection: actions.advanceDirection, palette: appearance.sheetPalette,
                showsSwipeHintText: appearance.showsSwipeHintText, mode: .guide
            ) {
                guideDemoOpen = false
            }
        }
        .background(EmptyView().sheet(isPresented: $pending.isPresented) {
            // Sheets keep the fixed dark theme.
            PendingView(pending: pending, gallery: store, actions: actions, loader: viewer.loader).environment(\.palette, appearance.sheetPalette)
        })
        .onAppear { store.start() }
        // Leaving Profile cancels a running estimate; pushing Analytics over it does not (S07-A30, S07-A37).
        .onChange(of: path) { pages in
            if !pages.contains(.profile) { profile.cancelEstimate() }
            // Back from a page opened in the drawer: the gallery underneath, at its scroll position, with the
            // drawer open again; nested pages went back one level first (S07-A65).
            if pages.isEmpty, returnsToDrawer {
                returnsToDrawer = false
                menuOpen = true
            }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                store.didBecomeActive()
                viewer.didBecomeActive()
                // Same process, back in the foreground: keep the Undo only if it still applies (D03).
                actions.revalidateUndo()
            case .background:
                viewer.didEnterBackground()
                store.didEnterBackground()
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            store.didReceiveMemoryWarning()
        }
        // The chosen language for every screen, sheet and cover below, applied without a restart (S07-A60).
        .environment(\.locale, language.language.locale)
    }

    /// Help › Show gesture guide (S07-A53): the guide's dismissals are cleared, then the first photo of the
    /// current gallery order opens with the guide; with no photo, the guide opens over a demo photo.
    private func showGuide() {
        guide.reset()
        returnsToDrawer = false
        path = []
        menuOpen = false
        if case .gallery = store.screen, store.assets.count > 0 {
            viewer.open(store.assets.id(at: 0))
            actions.setZoomed(false)
        } else {
            guideDemoOpen = true
        }
    }
}
