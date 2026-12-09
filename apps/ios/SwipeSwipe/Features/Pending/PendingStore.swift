import Foundation
import UIKit

/// The durable deletion queue and its review screen (S04-A02 to S04-A05). Rows survive restarts.
/// Deleting always goes through the system Photos confirmation: access and delete capability are
/// rechecked, the immutable ID set is journaled before Photos is asked, and a second submission is
/// refused while one runs. Cancelling or a failure keeps every row and credits nothing.
@MainActor
final class PendingStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        /// Asking Photos which rows can be deleted.
        case checking
        /// Saving the journal or an outcome.
        case persisting
        /// The system confirmation is showing, or Photos is deleting.
        case systemInFlight
    }

    enum Problem: Equatable {
        /// The local store did not confirm the save. Nothing was deleted.
        case saveFailed
        /// Photos access no longer allows changes.
        case accessNeeded
        /// None of the selected photos can be deleted now; their rows say why.
        case nothingDeletable
        /// The system confirmation was cancelled. Nothing was deleted.
        case cancelled
        /// Photos did not delete the photos. Nothing was deleted.
        case deletionFailed
        /// Photos deleted the photos, but the app could not record it yet.
        case resultNotSaved
    }

    enum Retry: Equatable {
        /// Ask Photos again, with a new journal entry and the system confirmation.
        case delete
        /// Photos answered; only the local write remains.
        case finish(UUID, Set<AssetID>)
        /// Photos deleted nothing; only releasing the rows remains.
        case release(UUID, Problem)
    }

    struct Failure: Equatable {
        let problem: Problem
        let retry: Retry?
    }

    @Published private(set) var queued: [PendingEntry] = []
    @Published private(set) var deletedCount = 0
    /// Confirmed deletions with their size estimates, independent of scope and order (S05-A03, S05-A06).
    @Published private(set) var totals = DeletionTotals()
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var checks: [AssetID: DeletionCheck] = [:]
    @Published private(set) var selection: Set<AssetID> = []
    @Published private(set) var failure: Failure?
    /// The number credited by the last confirmed deletion, for feedback on the queue screen.
    @Published private(set) var lastDeleted: Int?
    @Published var isPresented = false

    /// A row left the queue from the review screen, with its restored review state.
    var onRemoved: ((AssetID, Bool) -> Void)?
    /// Photos confirmed deleting these photos.
    var onCommitted: ((Set<AssetID>) -> Void)?

    private let store: QueueStore
    private let authorizer: PhotoAuthorizing
    private let performer: DeletionPerformer
    private let now: () -> Date
    private let makeOperationID: () -> UUID
    /// Rows already offered for selection, so a later check does not reselect what the user cleared.
    private var offered: Set<AssetID> = []

    init(
        store: QueueStore,
        authorizer: PhotoAuthorizing,
        performer: DeletionPerformer,
        now: @escaping () -> Date = Date.init,
        makeOperationID: @escaping () -> UUID = UUID.init
    ) {
        self.store = store
        self.authorizer = authorizer
        self.performer = performer
        self.now = now
        self.makeOperationID = makeOperationID
        reload()
    }

    /// Reads the queue and totals as saved.
    func reload() {
        queued = store.pendingEntries()
        totals = store.deletionTotals()
        deletedCount = totals.deletedCount
        let ids = Set(queued.map(\.assetID))
        selection.formIntersection(ids)
        offered.formIntersection(ids)
        checks = checks.filter { ids.contains($0.key) }
    }

    var count: Int { queued.count }
    var isIdle: Bool { phase == .idle }

    /// Reset App Data (S07-A31): the queue and the totals are empty in the store; read them again and forget
    /// the selection, the last checks and any message.
    func resetAfterAppDataReset() {
        selection = []
        offered = []
        checks = [:]
        failure = nil
        lastDeleted = nil
        reload()
    }

    func contains(_ id: AssetID) -> Bool { queued.contains { $0.assetID == id } }
    var queuedIDs: Set<AssetID> { Set(queued.map(\.assetID)) }
    func entry(_ id: AssetID) -> PendingEntry? { queued.first { $0.assetID == id } }

    // MARK: Queue changes (used by ActionStore)

    /// Queues the photo and marks it reviewed in one save.
    func add(_ id: AssetID, previousReview: Bool) throws {
        try store.addPending(id, previousReview: previousReview, at: now())
        reload()
    }

    /// Removes the row and restores the review state in one save. Refused while a deletion runs.
    /// Returns the restored review state, or `nil` when the photo was not queued.
    func remove(_ id: AssetID) throws -> Bool? {
        guard phase == .idle else { throw LocalStoreUnavailable() }
        let restored = try store.removePending(id)
        reload()
        return restored
    }

    func advanceDirection() -> AdvanceDirection { store.advanceDirection() }
    func saveAdvanceDirection(_ direction: AdvanceDirection) throws { try store.saveAdvanceDirection(direction) }

    // MARK: Review screen (S04-A03)

    @discardableResult
    func present() -> Task<Void, Never>? {
        failure = nil
        lastDeleted = nil
        isPresented = true
        return checkRows()
    }

    /// Asks Photos which rows can be deleted now. Newly offered deletable rows start selected.
    @discardableResult
    func checkRows() -> Task<Void, Never>? {
        guard phase == .idle, !queued.isEmpty else { return nil }
        phase = .checking
        let ids = queued.map(\.assetID)
        return Task {
            let results = await performer.inspect(ids)
            apply(results)
            phase = .idle
        }
    }

    func status(of id: AssetID) -> DeletionCheck? { checks[id] }

    /// The last check found the photo in the authorized library (deletable or read-only).
    func isAccessible(_ id: AssetID) -> Bool {
        switch checks[id] {
        case .deletable?, .readOnly?: return true
        case .missing?, nil: return false
        }
    }

    func isSelectable(_ id: AssetID) -> Bool {
        if case .deletable = checks[id] { return true }
        return false
    }

    /// A deletable row's selection can change while the screen is idle or still checking the other rows; never
    /// while the selection is being journaled or deleted (S07-A56).
    func canToggleSelection(_ id: AssetID) -> Bool {
        (phase == .idle || phase == .checking) && isSelectable(id)
    }

    /// Returns whether the selection changed; the queue preview closes only then (S07-A29, S07-A56). A row the user
    /// toggled counts as offered, so a check finishing later never reselects it.
    @discardableResult
    func toggleSelection(_ id: AssetID) -> Bool {
        guard canToggleSelection(id) else { return false }
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        offered.insert(id)
        return true
    }

    /// Cancel (S07-A67): unchecks every photo of the current batch, offscreen rows included, and closes the
    /// screen. Every queue row stays and Photos is never called; a check still running cannot reselect a row.
    @discardableResult
    func cancelBatch() -> Bool {
        guard phase == .idle || phase == .checking else { return false }
        selection = []
        offered.formUnion(queued.map(\.assetID))
        failure = nil
        lastDeleted = nil
        isPresented = false
        return true
    }

    /// Removes one row from the review screen and restores its review state.
    func removeRow(_ id: AssetID) {
        guard phase == .idle else { return }
        failure = nil
        do {
            if let restored = try remove(id) { onRemoved?(id, restored) }
        } catch {
            failure = Failure(problem: .saveFailed, retry: nil)
        }
    }

    /// The selected rows in queue order.
    var selectedIDs: [AssetID] { queued.map(\.assetID).filter { selection.contains($0) } }

    /// Whether the selection includes a Live Photo, whose motion is deleted with it.
    var selectionIncludesLive: Bool {
        selection.contains { checks[$0] == .deletable(isLive: true) }
    }

    var canDelete: Bool { phase == .idle && !selection.isEmpty }

    /// Starts one deletion. A second press while it runs is ignored (S04-A03).
    @discardableResult
    func deleteSelected() -> Task<Void, Never>? {
        guard canDelete else { return nil }
        failure = nil
        lastDeleted = nil
        let ids = selectedIDs
        phase = .checking
        return Task { await commit(ids) }
    }

    @discardableResult
    func retry() -> Task<Void, Never>? {
        guard phase == .idle, let retry = failure?.retry else { return nil }
        switch retry {
        case .delete:
            return deleteSelected()
        case let .finish(operationID, ids):
            failure = nil
            finish(operationID, deleted: ids)
            return nil
        case let .release(operationID, problem):
            failure = nil
            release(operationID, problem: problem)
            return nil
        }
    }

    /// Clears the message. It records nothing: an unfinished result stays unknown until the next launch.
    func dismissFailure() {
        failure = nil
        lastDeleted = nil
    }

    // MARK: Commit (S04-A03 to S04-A05)

    private func commit(_ ids: [AssetID]) async {
        defer { phase = .idle }
        guard hasAccess() else { return }
        let results = await performer.inspect(ids)
        apply(results)
        let deletable = ids.filter { if case .deletable = results[$0] { return true } else { return false } }
        guard !deletable.isEmpty else {
            failure = Failure(problem: .nothingDeletable, retry: nil)
            return
        }
        // Estimates are snapshotted now, from metadata only, and journaled with the IDs (S05-A06).
        let estimates = await performer.byteEstimates(deletable)
        // Checked again right before the journal: access may have changed while Photos was asked.
        guard hasAccess() else { return }
        let operationID = makeOperationID()
        phase = .persisting
        do {
            try store.recordDeletion(operationID, ids: deletable, estimates: estimates, at: now())
        } catch {
            reload()
            failure = Failure(problem: .saveFailed, retry: .delete)
            return
        }
        reload()
        phase = .systemInFlight
        let result = await performer.delete(deletable)
        phase = .persisting
        switch result {
        case let .deleted(confirmed):
            finish(operationID, deleted: confirmed)
        case .cancelled:
            release(operationID, problem: .cancelled)
        case .failed:
            release(operationID, problem: .deletionFailed)
        }
    }

    private func hasAccess() -> Bool {
        guard authorizer.currentStatus().allowsBrowsing else {
            failure = Failure(problem: .accessNeeded, retry: .delete)
            return false
        }
        return true
    }

    private func finish(_ operationID: UUID, deleted confirmed: Set<AssetID>) {
        do {
            let credited = try store.finishDeletion(operationID, outcome: .deleted(confirmed), at: now())
            reload()
            selection.subtract(confirmed)
            lastDeleted = credited
        } catch {
            failure = Failure(problem: .resultNotSaved, retry: .finish(operationID, confirmed))
        }
        // Photos holds the deletion either way: Undo cannot bring these photos back.
        onCommitted?(confirmed)
    }

    private func release(_ operationID: UUID, problem: Problem) {
        do {
            try store.finishDeletion(operationID, outcome: .released, at: now())
            reload()
            failure = Failure(problem: problem, retry: .delete)
        } catch {
            failure = Failure(problem: .saveFailed, retry: .release(operationID, problem))
        }
    }

    private func apply(_ results: [AssetID: DeletionCheck]) {
        for (id, check) in results where contains(id) {
            checks[id] = check
            if case .deletable = check {
                if !offered.contains(id) { selection.insert(id) }
            } else {
                selection.remove(id)
            }
            offered.insert(id)
        }
    }
}

/// The queue screen's full-screen preview (S07-A28): one photo, one viewer request at a time, through the
/// existing offline loader. It changes nothing: selection stays with `PendingStore`, keyed by asset ID.
/// The image lives in memory only and is dropped when the preview closes.
@MainActor
final class QueuePreviewStore: ObservableObject {
    @Published private(set) var shownID: AssetID?
    @Published private(set) var image: UIImage?
    @Published private(set) var phase: RenditionPhase = .unknown

    /// The longest side of a request, in pixels, as the viewer's.
    static let maxPixels = 4096

    private let loader: RenditionLoader
    private var request: (token: RequestToken, id: AssetID)?
    private var requestedSize: PixelSize?
    private var nextToken: UInt64 = 0

    init(loader: RenditionLoader) {
        self.loader = loader
    }

    /// Shows `id` in an area of `pixelSize`: the cached thumbnail at once, then the local rendition.
    /// The same photo at the same size is not requested again.
    func show(_ id: AssetID, pixelSize: PixelSize, placeholder: UIImage?) {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        let size = Self.requestSize(for: pixelSize)
        if shownID == id, requestedSize == size, phase != .failed { return }
        cancelRequest()
        if shownID != id {
            shownID = id
            image = placeholder
        }
        requestedSize = size
        phase = .requesting
        nextToken += 1
        // Bit 62: distinct from the viewer's tokens (bit 63) and the gallery's counters.
        let token = RequestToken(rawValue: (1 << 62) | nextToken)
        request = (token, id)
        loader.requestViewerImage(token, for: id, size: size) { [weak self] token, outcome in
            Task { @MainActor [weak self] in
                self?.receive(token, outcome)
            }
        }
    }

    /// Back: cancels the request and drops the image, unless another photo is already shown.
    func close(_ id: AssetID) {
        guard shownID == id else { return }
        cancelRequest()
        shownID = nil
        image = nil
        requestedSize = nil
        phase = .unknown
    }

    /// Only the current request's callbacks may change the image.
    func receive(_ token: RequestToken, _ outcome: RenditionOutcome) {
        guard let current = request, current.token == token, current.id == shownID else { return }
        switch outcome {
        case let .image(decoded, degraded):
            image = decoded.image
            phase = degraded ? .preview : .localFinal
            if !degraded { request = nil }
        case .unavailable:
            request = nil
            if phase != .preview { phase = .unavailable }
        case .failed:
            request = nil
            if phase != .preview { phase = .failed }
        case .cancelled:
            request = nil
        }
    }

    static func requestSize(for area: PixelSize) -> PixelSize {
        let longest = max(area.width, area.height)
        let factor = min(1, Double(maxPixels) / Double(longest))
        return PixelSize(
            width: Int((Double(area.width) * factor).rounded()), height: Int((Double(area.height) * factor).rounded()))
    }

    private func cancelRequest() {
        guard let current = request else { return }
        request = nil
        loader.cancel(current.token)
    }
}
