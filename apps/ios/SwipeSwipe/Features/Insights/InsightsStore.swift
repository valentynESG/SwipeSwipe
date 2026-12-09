import Foundation

/// Which photos the app shows (S05-A01): every authorized photo or the newest N. The choice lives in
/// Settings › Photos Shown since the Progress screen was removed with review progress (S07-A62, S07-A63).
@MainActor
final class InsightsStore: ObservableObject {
    /// What the user typed for Latest N.
    @Published var scopeInput = ""
    /// The last input was not a positive whole number; the earlier setting stays.
    @Published private(set) var scopeInputRejected = false

    let gallery: GalleryStore
    let viewer: ViewerStore

    init(gallery: GalleryStore, viewer: ViewerStore) {
        self.gallery = gallery
        self.viewer = viewer
        syncInput()
    }

    /// Fills the field from the saved scope, for example when Settings opens.
    func syncInput() {
        if case let .latest(count) = gallery.scope {
            scopeInput = String(count)
        } else {
            scopeInput = ""
        }
        scopeInputRejected = false
    }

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
}
