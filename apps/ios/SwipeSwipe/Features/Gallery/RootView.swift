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
    @Environment(\.scenePhase) private var scenePhase
    @State private var menuOpen = false
    /// The pushed menu page. The gallery stays underneath, so Back finds it where it was.
    @State private var path: [MenuDestination] = []
    /// The gesture practice, over everything; the gallery underneath keeps its scroll, sort and filter.
    @State private var practiceOpen = false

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
                                case .settings: SettingsView(appearance: appearance)
                                case .help:
                                    HelpView(practice: { practiceOpen = true }) {
                                        // Back to the grid; the next photo opened shows the guide (S07-A15).
                                        guide.reset()
                                        path = []
                                    }
                                case .analytics: AnalyticsView(pending: pending)
                                case .profile:
                                    // After Reset App Data: back to the gallery with first-launch defaults (S07-A31).
                                    ProfileView(profile: profile, gallery: store, actions: actions, pending: pending) {
                                        menuOpen = false
                                        path = []
                                    }
                                }
                            }
                            .environment(\.palette, .default)
                        }
                    }
                    // A drawer entry replaces whatever was pushed; Analytics is pushed from Profile (S07-A37).
                    SideMenu(isOpen: $menuOpen) { destination in path = [destination] }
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
                path = []
            }
        }
        .sheet(isPresented: $insights.isPresented) {
            InsightsView(insights: insights, gallery: store, pending: pending)
        }
        .background(EmptyView().sheet(isPresented: $pending.isPresented) {
            // Sheets keep the fixed dark theme.
            PendingView(pending: pending, gallery: store, loader: viewer.loader).environment(\.palette, appearance.sheetPalette)
        })
        .onAppear { store.start() }
        // Leaving Profile cancels a running estimate; pushing Analytics over it does not (S07-A30, S07-A37).
        .onChange(of: path) { pages in
            if !pages.contains(.profile) { profile.cancelEstimate() }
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
    }
}
