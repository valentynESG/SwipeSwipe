import SwiftUI

@main
@MainActor
struct SwipeSwipeApp: App {
    @StateObject private var root = AppComposition.makeRoot()

    var body: some Scene {
        WindowGroup {
            RootView(
                store: root.gallery, viewer: root.viewer, actions: root.actions, pending: root.pending,
                storage: root.storage, insights: root.insights, appearance: root.appearance, guide: root.guide,
                profile: root.profile, language: root.language)
                .preferredColorScheme(.dark)
        }
    }
}

/// Holds the main-actor stores for the app's lifetime. Views observe the stores themselves.
@MainActor
final class AppRoot: ObservableObject {
    let gallery: GalleryStore
    let viewer: ViewerStore
    let actions: ActionStore
    let pending: PendingStore
    let storage: StorageStore
    let insights: InsightsStore
    let appearance: AppearanceStore
    let guide: GuideStore
    let profile: ProfileStore
    let language: LanguageStore

    init(
        gallery: GalleryStore, viewer: ViewerStore, actions: ActionStore, pending: PendingStore, storage: StorageStore,
        insights: InsightsStore, appearance: AppearanceStore, guide: GuideStore, profile: ProfileStore,
        language: LanguageStore
    ) {
        self.gallery = gallery
        self.viewer = viewer
        self.actions = actions
        self.pending = pending
        self.storage = storage
        self.insights = insights
        self.appearance = appearance
        self.guide = guide
        self.profile = profile
        self.language = language
    }
}

/// Owns the concrete adapters (docs/ARCHITECTURE.md).
@MainActor
enum AppComposition {
    static func makeRoot(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppRoot {
        #if DEBUG
            if let root = UITestFixture.makeRoot(arguments: arguments) {
                return root
            }
        #endif
        let library = PhotoKitLibrary()
        let store = CoreDataLocalStore.makeDefault()
        return makeRoot(
            authorizer: PhotoKitAuthorization(), source: library, loader: library, system: UIKitSystemAccess(),
            state: store, mutator: PhotoKitFavorites(), reviews: store, queue: store, deletion: PhotoKitDeletion(),
            health: store, feedback: SystemActionFeedback(), appearance: store, guides: store,
            estimator: PhotoKitStorageEstimate(), resetter: store, languages: store)
    }

    static func makeRoot(
        authorizer: PhotoAuthorizing,
        source: AssetSource,
        loader: RenditionLoader,
        system: SystemAccessActions,
        state: LocalStateStore,
        mutator: FavoriteMutator,
        reviews: ReviewStore,
        queue: QueueStore,
        deletion: DeletionPerformer,
        health: LocalStoreHealth,
        feedback: ActionFeedback,
        appearance: AppearanceStoring? = nil,
        guides: GuideStoring? = nil,
        estimator: StorageEstimating? = nil,
        resetter: AppDataResetting? = nil,
        languages: LanguageStoring? = nil
    ) -> AppRoot {
        // First, so every string and format below already reads the chosen language (S07-A60).
        let language = LanguageStore(storage: languages)
        let saved = state.load()
        // Cold start (S07-A12): this runs once per process. An abandoned queue is cleared with its review
        // marks restored; the journal was already compacted at open, so interrupted rows stay. If the
        // store is not open yet, the clear runs when Try Again recovers it.
        ColdStart.clearAbandonedQueue(queue)
        let gallery = GalleryStore(
            authorizer: authorizer, source: source, loader: loader, system: system, sort: saved.sort,
            scope: saved.scope, presentation: saved.presentation, preferences: state)
        // No photo is reopened at launch (S07-A12 supersedes S02-A04): no resume is read or written.
        let viewer = ViewerStore(gallery: gallery, loader: loader, state: nil, resumeID: nil)
        if saved.resumeID != nil { state.save(resumeID: nil) }
        let pending = PendingStore(store: queue, authorizer: authorizer, performer: deletion)
        let actions = ActionStore(
            viewer: viewer, pending: pending, authorizer: authorizer, mutator: mutator, deletion: deletion,
            store: reviews, feedback: feedback)
        let storage = StorageStore(health: health)
        // While the gesture guide is open, no input reaches the photo, the buttons or the filmstrip (S07-A14).
        let guide = GuideStore(storage: guides)
        guide.onBlockingChanged = { [weak actions, weak viewer] blocked in
            actions?.inputBlocked = blocked
            viewer?.inputBlocked = blocked
        }
        // After a failed migration succeeds on Try Again, read the saved state again.
        storage.onRecovered = { [weak gallery, weak viewer, weak actions, weak guide, weak language] in
            guard let gallery, let viewer, let actions else { return }
            guide?.reload()
            language?.reload()
            let reloaded = state.load()
            // Still this launch: nothing can have been queued while the store was closed.
            ColdStart.clearAbandonedQueue(queue)
            gallery.setSort(reloaded.sort, anchor: viewer.selectedID)
            gallery.setScope(reloaded.scope, anchor: viewer.selectedID)
            gallery.setMedia(reloaded.presentation.media, anchor: viewer.selectedID)
            gallery.setGrouping(reloaded.presentation.grouping, anchor: viewer.selectedID)
            gallery.setGroupOrder(reloaded.presentation.groupOrder, anchor: viewer.selectedID)
            actions.reloadFromStore()
        }
        let insights = InsightsStore(gallery: gallery, viewer: viewer)
        let appearanceStore = AppearanceStore(storage: appearance)
        let profile = ProfileStore(
            estimator: estimator, resetter: resetter, gallery: gallery, actions: actions, pending: pending)
        // Reset App Data (S07-A31): the store is already empty; every store reads its defaults again.
        profile.onReset = {
            [weak gallery, weak viewer, weak actions, weak appearanceStore, weak guide, weak language] in
            if viewer?.route == .viewer { viewer?.close() }
            actions?.resetAfterAppDataReset()
            gallery?.resetToDefaults()
            appearanceStore?.reload()
            guide?.reload()
            language?.reload()
        }
        return AppRoot(
            gallery: gallery, viewer: viewer, actions: actions, pending: pending, storage: storage, insights: insights,
            appearance: appearanceStore, guide: guide, profile: profile, language: language)
    }
}

/// What a fresh process does before the first screen (S07-A12). Backgrounding and locking keep the
/// process, so they never come here.
@MainActor
enum ColdStart {
    /// Clears the queue left by an ended process. A failed save changes nothing: the rows stay, and
    /// nothing is ever deleted or counted here.
    static func clearAbandonedQueue(_ queue: QueueStore) {
        _ = try? queue.clearAbandonedPending()
    }
}
