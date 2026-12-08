import Combine
import Foundation

/// The Progress screen (S05-A01, S05-A03, S05-A04, S05-A06): review progress for the current scope,
/// the latest-N setting, Review again, and historical deletion totals. Totals come from the store and
/// never depend on scope or order; progress is recomputed from values the other stores hold.
@MainActor
final class InsightsStore: ObservableObject {
    @Published var isPresented = false
    /// What the user typed for Latest N.
    @Published var scopeInput = ""
    /// The last input was not a positive whole number; the earlier setting stays.
    @Published private(set) var scopeInputRejected = false
    @Published private(set) var progress = ReviewProgress()

    let gallery: GalleryStore
    let viewer: ViewerStore
    let actions: ActionStore
    let pending: PendingStore
    private var subscriptions: Set<AnyCancellable> = []

    init(gallery: GalleryStore, viewer: ViewerStore, actions: ActionStore, pending: PendingStore, debounce: Bool = true) {
        self.gallery = gallery
        self.viewer = viewer
        self.actions = actions
        self.pending = pending
        refresh()
        guard debounce else { return }
        // @Published fires before the value changes, so recompute after a short quiet period, once.
        let changes: [AnyPublisher<Void, Never>] = [
            gallery.$assets.map { _ in () }.eraseToAnyPublisher(),
            actions.$reviewed.map { _ in () }.eraseToAnyPublisher(),
            pending.$queued.map { _ in () }.eraseToAnyPublisher(),
            viewer.$residency.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &subscriptions)
    }

    /// Recomputes progress for the photos currently shown.
    func refresh() {
        let updated = ReviewProgress.compute(
            assets: gallery.assets, available: gallery.availableCount, reviewed: actions.reviewed,
            queued: pending.queuedIDs, residency: viewer.residency)
        if updated != progress { progress = updated }
    }

    var totals: DeletionTotals { pending.totals }

    func present() {
        if case let .latest(count) = gallery.scope {
            scopeInput = String(count)
        } else {
            scopeInput = ""
        }
        scopeInputRejected = false
        refresh()
        isPresented = true
    }

    // MARK: Scope (S05-A01)

    var isLatest: Bool {
        if case .latest = gallery.scope { return true }
        return false
    }

    /// Latest N asked for more photos than exist: all of them are shown.
    var isClamped: Bool {
        if case let .latest(count) = gallery.scope { return count > gallery.availableCount }
        return false
    }

    /// Applies the typed N. Invalid input is rejected and the earlier scope stays.
    @discardableResult
    func applyLatest() -> Bool {
        guard let count = LibraryScope.parse(scopeInput) else {
            scopeInputRejected = true
            return false
        }
        scopeInputRejected = false
        scopeInput = String(count)
        gallery.setScope(.latest(count), anchor: viewer.selectedID)
        return true
    }

    /// Full scope: every authorized photo again.
    func showAll() {
        scopeInputRejected = false
        gallery.setScope(.all, anchor: viewer.selectedID)
    }

    // MARK: Review again (S05-A04)

    var canReviewAgain: Bool { progress.reviewed > 0 && actions.phase == .idle && pending.isIdle }

    func reviewAgain() {
        isPresented = false
        actions.startReviewAgain()
    }
}
