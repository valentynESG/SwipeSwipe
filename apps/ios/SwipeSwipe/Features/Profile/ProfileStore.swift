import Foundation

/// Profile (S07-A30, S07-A31): the on-demand storage estimate and Reset App Data.
@MainActor
final class ProfileStore: ObservableObject {
    enum Estimate: Equatable {
        /// Nothing read: opening Profile reads no size.
        case notStarted
        /// `total` is 0 until the fetch has counted the photos.
        case running(done: Int, total: Int)
        case finished(StorageBreakdown)
    }

    @Published private(set) var estimate: Estimate = .notStarted
    /// The last reset could not be saved; nothing changed.
    @Published private(set) var resetFailed = false

    /// Runs after a successful reset, so every store returns to its first-launch state.
    var onReset: (() -> Void)?

    private let estimator: StorageEstimating?
    private let resetter: AppDataResetting?
    private let gallery: GalleryStore
    private let actions: ActionStore
    private let pending: PendingStore
    private var task: Task<Void, Never>?
    /// Identifies the running read: a late progress or result of an earlier one is ignored.
    private var serial = 0

    init(
        estimator: StorageEstimating?, resetter: AppDataResetting?, gallery: GalleryStore, actions: ActionStore,
        pending: PendingStore
    ) {
        self.estimator = estimator
        self.resetter = resetter
        self.gallery = gallery
        self.actions = actions
        self.pending = pending
    }

    // MARK: Storage estimate (S07-A30)

    var canEstimate: Bool { estimator != nil }

    var isEstimating: Bool {
        if case .running = estimate { return true }
        return false
    }

    /// Starts one read of every accessible photo; estimates the gallery already holds are reused.
    func startEstimate() {
        guard let estimator, !isEstimating else { return }
        serial += 1
        let current = serial
        estimate = .running(done: 0, total: 0)
        let known = gallery.sizes
        let target = WeakProfile(self)
        task = Task {
            let samples = await estimator.storageSamples(known: known) { done, total in
                Task { @MainActor in target.store?.progress(current, done: done, total: total) }
            }
            target.store?.finish(current, samples)
        }
    }

    /// Cancel, leaving Profile or a reset: the read stops between batches and nothing is kept.
    func cancelEstimate() {
        guard isEstimating else { return }
        serial += 1
        task?.cancel()
        task = nil
        estimate = .notStarted
    }

    func progress(_ request: Int, done: Int, total: Int) {
        guard request == serial, case let .running(shown, _) = estimate, done >= shown else { return }
        estimate = .running(done: done, total: total)
    }

    func finish(_ request: Int, _ samples: [StorageSample]?) {
        guard request == serial else { return }
        task = nil
        if let samples {
            estimate = .finished(StorageBreakdown.compute(samples))
        } else {
            estimate = .notStarted
        }
    }

    // MARK: Reset App Data (S07-A31)

    /// A Favorite change, a favorite Undo or a deletion is with Photos (or being saved around it).
    var isMutationInFlight: Bool { actions.phase != .idle || !pending.isIdle }

    var canReset: Bool { resetter != nil && !isMutationInFlight }

    /// Checked again here, on confirmation. Returns whether the reset happened.
    @discardableResult
    func reset() -> Bool {
        guard let resetter, !isMutationInFlight else { return false }
        do {
            try resetter.resetAppData()
        } catch {
            resetFailed = true
            return false
        }
        resetFailed = false
        serial += 1
        task?.cancel()
        task = nil
        estimate = .notStarted
        onReset?()
        return true
    }

    func dismissResetFailure() { resetFailed = false }
}

/// Lets progress callbacks from any thread reach the store without keeping it alive.
private final class WeakProfile: @unchecked Sendable {
    /// Read on the main actor only.
    weak var store: ProfileStore?
    init(_ store: ProfileStore) { self.store = store }
}
