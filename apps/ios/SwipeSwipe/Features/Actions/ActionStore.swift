import CoreGraphics
import Foundation
import UIKit

/// The shared action reducer: Skip, Favorite (S03), Queue for Deletion (S04), one-level Undo, the
/// Review again pass (S05-A04), the swipe and tap mapping and the card animations (S07-A04, S07-A05),
/// and each photo's Favorite state for the action row (S07-A11).
/// Swipes and buttons enter through `perform(_:)`, so both follow the same rules (S03-A04). One action
/// runs at a time: while it runs, every other action, swipe and Undo is ignored. Each Photos change is
/// journaled before it is requested, permission is rechecked before it, and a review is saved before
/// the viewer advances.
@MainActor
final class ActionStore: ObservableObject {
    /// The mutation dimension of docs/ARCHITECTURE.md.
    enum Phase: Equatable {
        case idle
        /// Saving a review, a queue change or an intent.
        case persisting
        /// Photos is applying a favorite change.
        case systemInFlight
        /// Reading the current Photos state before a change.
        case reconciling
    }

    enum Problem: Equatable {
        /// The local store did not confirm the save. Photos may already hold the change.
        case saveFailed
        /// Photos refused the favorite change; the photo and its review are unchanged.
        case favoriteRejected
        /// Photos access no longer allows changes.
        case accessNeeded
        /// The photo is gone or outside the authorized scope.
        case photoMissing
        /// The favorite changed outside the app, the photo is gone, or the queue changed: Undo is not safe.
        case undoConflict
        /// Photos refused the undo; nothing changed.
        case undoFailed
        /// Photos holds the undone favorite, but the local record of the Undo is not saved.
        /// `reviewStillMarked`: the photo still shows as reviewed until the save completes.
        case undoNotSaved(reviewStillMarked: Bool)
        /// Photos does not allow deleting this photo, so it cannot be queued.
        case notDeletable
    }

    enum Retry: Equatable {
        case skip
        case favorite
        case queue
        case undo
        /// Photos is already restored by an Undo: only its journaled local write remains.
        case completeUndo(UUID, ReviewChange?)
    }

    struct Failure: Equatable {
        let problem: Problem
        let assetID: AssetID
        /// `nil` when trying again is not safe.
        let retry: Retry?
    }

    /// Feedback after the viewer returns to the grid (S03-A05).
    enum Notice: Equatable {
        case allReviewed
        /// Nothing unreviewed follows in this order; earlier photos are still unreviewed.
        case endReached
        /// Every photo of the Review again pass was visited (S05-A04).
        case reviewAgainFinished
        /// No reviewed photo in the current scope to review again.
        case nothingToReviewAgain
    }

    /// The single reversible change (D02): the latest successful favorite change or queue toggle.
    struct UndoRecord: Equatable {
        enum Change: Equatable {
            case favorite(prior: Bool, intended: Bool)
            case queued
        }

        let assetID: AssetID
        let priorReviewed: Bool
        let change: Change
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var reviewed: Set<AssetID>
    @Published private(set) var undoRecord: UndoRecord?
    @Published private(set) var failure: Failure?
    @Published private(set) var notice: Notice?
    /// What an ongoing swipe would do if it ended now.
    @Published private(set) var swipeHint: SwipeIntent?
    /// The viewer card: following a drag, leaving after an accepted swipe, arriving after a tap, or at
    /// rest (S07-A05).
    @Published private(set) var card: CardMotion = .rest(animated: false)
    /// A Favorite was accepted and is being applied: the viewer shows a heart (S07-A05).
    @Published private(set) var favoriteAcknowledged = false
    /// Favorite flags this process changed or read, ahead of the next Photos snapshot (S07-A11).
    @Published private(set) var favoriteOverrides: [AssetID: Bool] = [:]
    /// Reported by the viewer: zoomed photos take no actions.
    @Published private(set) var isZoomed = false
    /// Accepted inputs, after they took effect. Observation only: the gesture practice advances its steps
    /// with it (S07-A17). Nothing in the app depends on it.
    var onAccepted: ((AcceptedInput) -> Void)?
    /// The gesture guide is open (S07-A14): no swipe, tap, button or Undo does anything.
    @Published var inputBlocked = false {
        didSet {
            guard inputBlocked, !oldValue else { return }
            swipeHint = nil
            if case .dragging = card { card = .rest(animated: true) }
        }
    }
    /// Where the viewer goes after queueing (S04-A01).
    @Published private(set) var advanceDirection: AdvanceDirection
    /// The running Review again pass; `nil` in normal browsing (S05-A04).
    @Published private(set) var reviewAgain: ReviewAgainPass?

    let viewer: ViewerStore
    let pending: PendingStore
    private let authorizer: PhotoAuthorizing
    private let mutator: FavoriteMutator
    private let deletion: DeletionPerformer
    private let store: ReviewStore
    private let feedback: ActionFeedback
    private let now: () -> Date
    private let makeOperationID: () -> UUID
    /// Seconds the card takes to leave; zero with Reduce Motion, and in unit tests.
    private let exitDuration: @MainActor () -> TimeInterval

    /// The card leaves at `CardMotion.exitDuration`, or at once with Reduce Motion (S07-A05).
    static func systemExitDuration() -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0 : CardMotion.exitDuration
    }

    init(
        viewer: ViewerStore,
        pending: PendingStore,
        authorizer: PhotoAuthorizing,
        mutator: FavoriteMutator,
        deletion: DeletionPerformer,
        store: ReviewStore,
        feedback: ActionFeedback,
        now: @escaping () -> Date = Date.init,
        makeOperationID: @escaping () -> UUID = UUID.init,
        exitDuration: @escaping @MainActor () -> TimeInterval = ActionStore.systemExitDuration
    ) {
        self.viewer = viewer
        self.pending = pending
        self.authorizer = authorizer
        self.mutator = mutator
        self.deletion = deletion
        self.store = store
        self.feedback = feedback
        self.now = now
        self.makeOperationID = makeOperationID
        self.exitDuration = exitDuration
        reviewed = store.reviewedIDs()
        advanceDirection = pending.advanceDirection()
        pending.onRemoved = { [weak self] id, restored in self?.queueRowRemoved(id, restoredReview: restored) }
        pending.onCommitted = { [weak self] ids in self?.deletionCommitted(ids) }
        // Leaving the viewer ends the pass; nothing about it is stored (docs/PRODUCT.md §3).
        viewer.onClosed = { [weak self] in self?.reviewAgain = nil }
        // A removed, revoked or out-of-scope photo takes its Undo with it (S05-A05).
        viewer.onLibraryChanged = { [weak self] invalidated in
            self?.dropUndoIfPhotoLeft()
            // A changed photo's flag is read again from Photos; an unknown change rereads all.
            if let invalidated {
                for id in invalidated { self?.favoriteOverrides[id] = nil }
            } else {
                self?.favoriteOverrides = [:]
            }
        }
    }

    private var gallery: GalleryStore { viewer.gallery }

    /// Reads review progress, the queue and the advance setting again, after the store reopens.
    /// Reset App Data (S07-A31): the store holds no review, queue row or preference any more. Undo, messages
    /// and a Review again pass are dropped; the Photos Favorite flags the app learned stay, as Photos keeps them.
    func resetAfterAppDataReset() {
        undoRecord = nil
        failure = nil
        notice = nil
        reviewAgain = nil
        pending.resetAfterAppDataReset()
        reloadFromStore()
    }

    func reloadFromStore() {
        reviewed = store.reviewedIDs()
        advanceDirection = pending.advanceDirection()
        pending.reload()
        revalidateUndo()
    }

    // MARK: Gates (S03-A04)

    /// An idle, fit-scale viewer that is not scrubbing, showing a photo in the current list, while no
    /// deletion runs.
    var canAct: Bool {
        guard !inputBlocked, phase == .idle, pending.isIdle, viewer.route == .viewer, viewer.scrub == nil,
            !isZoomed, !card.isLeaving, let id = viewer.selectedID
        else { return false }
        return gallery.assets.index(of: id) != nil
    }

    var canUndo: Bool {
        !inputBlocked && phase == .idle && pending.isIdle && viewer.scrub == nil && undoRecord != nil
    }

    func isReviewed(_ id: AssetID) -> Bool { reviewed.contains(id) }
    func isQueued(_ id: AssetID) -> Bool { pending.contains(id) }

    /// Whether `id` is a Photos Favorite: this process's latest known change, else the library list.
    func isFavorite(_ id: AssetID) -> Bool {
        if let known = favoriteOverrides[id] { return known }
        guard let index = gallery.assets.index(of: id) else { return false }
        return gallery.assets.isFavorite(at: index)
    }

    /// Whether movement is allowed: no with Reduce Motion (and in unit tests).
    private var animates: Bool { exitDuration() > 0 }

    func setZoomed(_ zoomed: Bool) {
        guard zoomed != isZoomed else { return }
        isZoomed = zoomed
        if zoomed {
            swipeHint = nil
            if case .dragging = card { card = .rest(animated: true) }
        }
    }

    /// Saves the preference first; the shown value changes only when it is saved.
    func setAdvanceDirection(_ direction: AdvanceDirection) {
        guard direction != advanceDirection, (try? pending.saveAdvanceDirection(direction)) != nil else { return }
        advanceDirection = direction
    }

    // MARK: Swipes and taps (S07-A04, S07-A05)

    /// The card follows the finger along the dominant axis, only while an action could be taken.
    func swipeChanged(translation: CGSize) {
        let hint = canAct ? SwipeClassifier.intent(for: translation) : nil
        if hint != swipeHint { swipeHint = hint }
        guard !card.isLeaving else { return }
        if canAct, let offset = CardMotion.follow(translation) {
            card = .dragging(offset)
        } else if case .dragging = card {
            card = .rest(animated: true)
        }
    }

    /// A finished swipe goes through the same reducer as the buttons. Down returns to the grid and
    /// changes nothing about the photo. A short or unrecognized swipe settles back.
    @discardableResult
    func swipeEnded(translation: CGSize) -> Task<Void, Never>? {
        swipeHint = nil
        switch SwipeClassifier.intent(for: translation) {
        case .returnToGrid?:
            // A zoomed photo pans instead; Back works at any time.
            guard !inputBlocked, viewer.route == .viewer, viewer.scrub == nil, !isZoomed, !card.isLeaving else {
                springBack()
                return nil
            }
            return dismissToGrid()
        case let .action(action)?:
            let task = perform(action)
            // An accepted queue or skip is already leaving; anything else, or an ignored one, settles.
            springBack()
            return task
        case nil:
            springBack()
            return nil
        }
    }

    func swipeCancelled() {
        swipeHint = nil
        springBack()
    }

    /// A single tap on the photo: the neighbor in the displayed order, nothing else (S07-A04). Ignored at
    /// either end, while zoomed, scrubbing, or while any action or animation runs.
    func navigate(_ tap: NavigationTap) {
        guard canAct, card == .rest(animated: false) || card == .rest(animated: true),
            let id = viewer.selectedID, let target = tap.target(from: id, in: gallery.assets)
        else { return }
        viewer.show(target)
        card = animates ? .arriving(tap) : .rest(animated: false)
        onAccepted?(.navigated)
    }

    /// Called by the viewer once an arriving photo is laid out at its start, to slide it in.
    func settleArrival() {
        if case .arriving = card { card = .rest(animated: true) }
    }

    private func springBack() {
        switch card {
        case .dragging, .arriving: card = .rest(animated: true)
        case .rest, .leaving: break
        }
    }

    /// Down: the viewer follows the finger away, then the grid shows the photo (S07-A05).
    private func dismissToGrid() -> Task<Void, Never>? {
        guard animates else {
            card = .rest(animated: false)
            viewer.close()
            return nil
        }
        card = .leaving(.down)
        let duration = exitDuration()
        return Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard self.card == .leaving(.down) else { return }
            if self.viewer.route == .viewer { self.viewer.close() }
            self.card = .rest(animated: false)
        }
    }

    /// The photo revealed under a dragged or leaving card: where that action would go (S07-A05).
    var revealedNextID: AssetID? {
        guard let id = viewer.selectedID, let action = card.revealedAction else { return nil }
        switch action {
        case .queue: return pending.contains(id) ? nil : queueNeighbor(from: id)
        case .skip, .favorite:
            return ReviewTraversal.next(after: id, in: gallery.assets, reviewed: reviewed.union([id]))
        }
    }

    // MARK: Reducer

    /// Skip finishes synchronously and returns `nil`. Favorite and Queue return their task, or `nil`
    /// when ignored.
    @discardableResult
    func perform(_ action: ReviewAction) -> Task<Void, Never>? {
        guard canAct, let id = viewer.selectedID else { return nil }
        failure = nil
        notice = nil
        switch action {
        case .skip:
            // The card leaves right first; with Reduce Motion the skip is saved at once (S07-A05).
            guard let leaving = startLeaving(id, .right) else {
                skip(id)
                return nil
            }
            phase = .persisting
            return Task {
                await leaving.value
                self.phase = .idle
                self.skip(id)
                if self.card.isLeaving { self.card = .rest(animated: true) }
            }
        case .favorite:
            phase = .reconciling
            favoriteAcknowledged = true
            return Task {
                await self.favorite(id)
                self.favoriteAcknowledged = false
            }
        case .queue:
            // Idempotent (S07-A19): an already queued photo stays queued, shown, and the Undo stays.
            guard !pending.contains(id) else {
                springBack()
                return nil
            }
            // The neighbor is resolved now, by asset ID, from the order at the start (S07-A20).
            let target = queueNeighbor(from: id)
            phase = .reconciling
            // The card starts leaving now, before the write: no spring back in between (S07-A05).
            let leaving = startLeaving(id, .left)
            return Task { await self.queue(id, leaving: leaving, target: target) }
        }
    }

    /// The filled trash button (S07-A24): takes the shown, queued photo out of the queue exactly as the
    /// queue screen's minus does (earlier review state restored in the same save, nothing in Photos
    /// changes), and stays on it. Not undoable; an Undo of that queueing is dropped. A left swipe never
    /// comes here: on a queued photo it changes nothing (S07-A19).
    @discardableResult
    func removeShownFromQueue() -> Bool {
        guard canAct, let id = viewer.selectedID, pending.contains(id) else { return false }
        failure = nil
        notice = nil
        let restored: Bool?
        do {
            restored = try pending.remove(id)
        } catch {
            fail(.saveFailed, id, retry: nil)
            return false
        }
        guard let restored else { return false }
        queueRowRemoved(id, restoredReview: restored)
        feedback.actionSucceeded()
        return true
    }

    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard canUndo, let record = undoRecord else { return nil }
        failure = nil
        notice = nil
        phase = .reconciling
        return Task { await self.runUndo(record) }
    }

    /// Repeats the failed action when that is safe and its photo is still the one shown.
    @discardableResult
    func retry() -> Task<Void, Never>? {
        guard let failure, let retry = failure.retry else { return nil }
        switch retry {
        case .undo:
            guard undoRecord?.assetID == failure.assetID else {
                self.failure = nil
                return nil
            }
            return undo()
        case let .completeUndo(operationID, review):
            completeUndo(operationID, review: review, id: failure.assetID)
            return nil
        case .skip, .favorite, .queue:
            // From the grid, Try Again reopens the photo first, as Undo does.
            if viewer.route != .viewer, phase == .idle, gallery.assets.index(of: failure.assetID) != nil {
                viewer.cancelScrub()
                viewer.open(failure.assetID)
                // A reopened viewer starts at fit scale; a zoom left from before closing no longer applies.
                setZoomed(false)
            }
            guard viewer.selectedID == failure.assetID, canAct else {
                // Nothing can be retried here; never leave a Try Again that does nothing.
                self.failure = nil
                return nil
            }
            let action: ReviewAction = retry == .skip ? .skip : retry == .favorite ? .favorite : .queue
            return perform(action)
        }
    }

    /// Clears the messages. It records nothing: an Undo whose local write failed stays unrecorded.
    func dismissMessages() {
        failure = nil
        notice = nil
    }

    /// After a return to the foreground, the Undo survives only if it still applies (D03).
    func revalidateUndo() {
        if let record = undoRecord, !isValid(record) { undoRecord = nil }
    }

    /// After a library snapshot: only the photo's presence is checked here. Edits, including the app's
    /// own favorite change, keep the Undo; it rereads Photos when used (S03-A03).
    private func dropUndoIfPhotoLeft() {
        if let record = undoRecord, gallery.assets.index(of: record.assetID) == nil { undoRecord = nil }
    }

    private func isValid(_ record: UndoRecord) -> Bool {
        guard gallery.assets.index(of: record.assetID) != nil else { return false }
        if record.change == .queued {
            guard let entry = pending.entry(record.assetID) else { return false }
            return entry.operationID == nil
        }
        return true
    }

    // MARK: Review again (S05-A04)

    /// Freezes the reviewed, not queued photos of the current scope in the displayed order and opens
    /// the first. Each is visited once; the pass ends at the last one or when the viewer closes.
    func startReviewAgain() {
        guard phase == .idle, pending.isIdle else { return }
        failure = nil
        notice = nil
        let pass = ReviewAgainPass(assets: gallery.assets, reviewed: reviewed, queued: pending.queuedIDs)
        guard let first = pass.order.first else {
            notice = .nothingToReviewAgain
            return
        }
        viewer.cancelScrub()
        if viewer.route == .viewer {
            viewer.show(first)
        } else {
            viewer.open(first)
            setZoomed(false)
        }
        reviewAgain = pass
    }

    /// Photos of the pass not visited yet.
    var reviewAgainRemaining: Int {
        reviewAgain?.remaining(in: gallery.assets, queued: pending.queuedIDs).count ?? 0
    }

    /// Consumes `id` and moves to the next photo of the pass, or ends it on the grid.
    /// Returns `false` when no pass is running.
    private func advanceReviewAgain(from id: AssetID) -> Bool {
        guard var pass = reviewAgain else { return false }
        pass.consume(id)
        reviewAgain = pass
        guard viewer.route == .viewer, viewer.selectedID == id else { return true }
        if let next = pass.next(after: id, in: gallery.assets, queued: pending.queuedIDs) {
            viewer.show(next)
        } else {
            notice = .reviewAgainFinished
            viewer.close()
        }
        return true
    }

    // MARK: Skip (S03-A01)

    /// Marks reviewed and advances. The prior Undo stays as it is.
    private func skip(_ id: AssetID) {
        phase = .persisting
        do {
            try store.setReviewed(id, at: now())
        } catch {
            phase = .idle
            failure = Failure(problem: .saveFailed, assetID: id, retry: .skip)
            return
        }
        reviewed.insert(id)
        phase = .idle
        onAccepted?(.skipped)
        succeed(advancingFrom: id)
    }

    // MARK: Favorite (S03-A02)

    private func favorite(_ id: AssetID) async {
        defer { phase = .idle }
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .favorite)
            return
        }
        switch await mutator.readFavorite(id) {
        case .missing:
            fail(.photoMissing, id, retry: nil)
        case .failed:
            fail(.favoriteRejected, id, retry: .favorite)
        case .value(true):
            // Already a favorite: a reviewed no-op with no new Undo.
            favoriteOverrides[id] = true
            phase = .persisting
            do {
                try store.setReviewed(id, at: now())
            } catch {
                fail(.saveFailed, id, retry: .favorite)
                return
            }
            reviewed.insert(id)
            onAccepted?(.favorited)
            succeed(advancingFrom: id, arriving: true)
        case .value(false):
            await changeFavorite(id)
        }
    }

    private func changeFavorite(_ id: AssetID) async {
        let wasReviewed = reviewed.contains(id)
        let intent = FavoriteIntent(
            operationID: makeOperationID(), kind: .favorite, assetID: id, priorFavorite: false, intendedFavorite: true)
        // Checked again right before the change: access may have changed while Photos was read.
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .favorite)
            return
        }
        phase = .persisting
        do {
            try store.recordIntent(intent, at: now())
        } catch {
            fail(.saveFailed, id, retry: .favorite)
            return
        }
        phase = .systemInFlight
        let result = await mutator.setFavorite(id, to: true)
        phase = .persisting
        switch result {
        case .changed:
            // Photos holds the change: it is undoable even if the review save below fails.
            favoriteOverrides[id] = true
            undoRecord = UndoRecord(
                assetID: id, priorReviewed: wasReviewed, change: .favorite(prior: false, intended: true))
            do {
                try store.finishIntent(intent.operationID, outcome: .succeeded, review: .mark(id), at: now())
            } catch {
                // Retrying reads the favorite as set and saves the review without a new Undo.
                fail(.saveFailed, id, retry: .favorite)
                return
            }
            reviewed.insert(id)
            onAccepted?(.favorited)
            succeed(advancingFrom: id, arriving: true)
        case .missing:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.photoMissing, id, retry: nil)
        case .rejected:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.favoriteRejected, id, retry: .favorite)
        case .notEditable:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.favoriteRejected, id, retry: nil)
        }
    }

    // MARK: Queue for deletion (S04-A01)

    /// Queues a deletable photo, marks it reviewed in the same save, installs the Undo and moves on.
    /// Nothing is deleted here: deletion happens only from the queue, through Photos.
    /// The card left in `perform`; the viewer advances once, after the write and the exit (S07-A05).
    private func queue(_ id: AssetID, leaving: Task<Void, Never>?, target: AssetID?) async {
        defer {
            phase = .idle
            // Any path that did not advance restores the card.
            if card.isLeaving { card = .rest(animated: true) }
        }
        if pending.contains(id) {
            // Queued meanwhile (S07-A19): nothing changes, nothing moves.
            await leaving?.value
            return
        }
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .queue)
            return
        }
        switch await deletion.inspect([id])[id] {
        case .deletable?:
            break
        case .readOnly?:
            fail(.notDeletable, id, retry: nil)
            return
        case .missing?, nil:
            fail(.photoMissing, id, retry: nil)
            return
        }
        let wasReviewed = reviewed.contains(id)
        phase = .persisting
        do {
            try pending.add(id, previousReview: wasReviewed)
        } catch {
            fail(.saveFailed, id, retry: .queue)
            return
        }
        reviewed.insert(id)
        undoRecord = UndoRecord(assetID: id, priorReviewed: wasReviewed, change: .queued)
        await leaving?.value
        succeedQueue(advancingFrom: id, target: target)
    }

    /// Starts the card's exit for the shown photo; returns the wait for its end, or `nil` when there
    /// is nothing to wait for (Reduce Motion, unit tests, or the photo is not shown).
    private func startLeaving(_ id: AssetID, _ exit: CardMotion.Exit) -> Task<Void, Never>? {
        guard viewer.route == .viewer, viewer.selectedID == id else { return nil }
        let duration = exitDuration()
        guard duration > 0 else { return nil }
        card = .leaving(exit)
        guard duration > 0 else { return nil }
        return Task { try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000)) }
    }

    /// One haptic, then exactly one step (S07-A20): the neighbor resolved at the start of the action,
    /// the opposite one at a boundary, or the grid. Never wraps. Called once per new queueing; only a
    /// still-shown photo moves, so a later reload, rebuild or animation end cannot move it again.
    private func succeedQueue(advancingFrom id: AssetID, target: AssetID?) {
        feedback.actionSucceeded()
        onAccepted?(.queued)
        if advanceReviewAgain(from: id) { return }
        guard viewer.route == .viewer, viewer.selectedID == id else { return }
        let resolved = target.flatMap { gallery.assets.index(of: $0) != nil ? $0 : nil } ?? queueNeighbor(from: id)
        if let resolved {
            viewer.show(resolved)
        } else {
            if !ReviewTraversal.hasUnreviewed(in: gallery.assets, reviewed: reviewed) { notice = .allReviewed }
            viewer.close()
        }
        // The next photo appears in place, without sliding back in.
        card = .rest(animated: false)
    }

    /// The photo exactly one position away in the preferred direction, else the opposite one; never
    /// wraps (S07-A20, amending S04-A01's nearest unreviewed photo). Review Again keeps its own order.
    private func queueNeighbor(from id: AssetID) -> AssetID? {
        if let pass = reviewAgain {
            return pass.next(after: id, in: gallery.assets, queued: pending.queuedIDs.union([id]))
        }
        let assets = gallery.assets
        let preferred: NavigationTap = advanceDirection == .previous ? .previous : .next
        let opposite: NavigationTap = preferred == .next ? .previous : .next
        return preferred.target(from: id, in: assets) ?? opposite.target(from: id, in: assets)
    }

    private func queueRowRemoved(_ id: AssetID, restoredReview: Bool) {
        if !restoredReview { reviewed.remove(id) }
        // The queue changed outside Undo: its token no longer describes the current state.
        if undoRecord?.assetID == id { undoRecord = nil }
    }

    private func deletionCommitted(_ ids: Set<AssetID>) {
        // A committed deletion cannot be undone (D03): the Undo is cleared whatever it held.
        undoRecord = nil
        reviewed.subtract(ids)
    }

    // MARK: Undo (S03-A03, S04-A02)

    private func runUndo(_ record: UndoRecord) async {
        defer { phase = .idle }
        switch record.change {
        case .queued:
            undoQueue(record)
        case let .favorite(prior, intended):
            await undoFavorite(record, prior: prior, intended: intended)
        }
    }

    /// Removes the row and restores the earlier review state in one save, then returns to the photo.
    private func undoQueue(_ record: UndoRecord) {
        let id = record.assetID
        guard isValid(record) else {
            undoRecord = nil
            fail(.undoConflict, id, retry: nil)
            return
        }
        phase = .persisting
        let restored: Bool?
        do {
            restored = try pending.remove(id)
        } catch {
            fail(.saveFailed, id, retry: .undo)
            return
        }
        undoRecord = nil
        guard let restored else {
            fail(.undoConflict, id, retry: nil)
            return
        }
        if !restored { reviewed.remove(id) }
        returnTo(id)
        feedback.actionSucceeded()
    }

    private func undoFavorite(_ record: UndoRecord, prior: Bool, intended: Bool) async {
        let id = record.assetID
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .undo)
            return
        }
        switch await mutator.readFavorite(id) {
        case .missing:
            undoRecord = nil
            fail(.undoConflict, id, retry: nil)
            return
        case .failed:
            fail(.undoFailed, id, retry: .undo)
            return
        case let .value(current) where current != intended:
            undoRecord = nil
            fail(.undoConflict, id, retry: nil)
            return
        case .value:
            break
        }
        let intent = FavoriteIntent(
            operationID: makeOperationID(), kind: .undoFavorite, assetID: id, priorFavorite: intended,
            intendedFavorite: prior)
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .undo)
            return
        }
        phase = .persisting
        do {
            try store.recordIntent(intent, at: now())
        } catch {
            fail(.saveFailed, id, retry: .undo)
            return
        }
        phase = .systemInFlight
        let result = await mutator.setFavorite(id, to: prior)
        phase = .persisting
        switch result {
        case .changed:
            // Photos is restored, so repeating the Undo is not safe.
            favoriteOverrides[id] = prior
            undoRecord = nil
            let review: ReviewChange? = record.priorReviewed ? nil : .clear(id)
            do {
                try store.finishIntent(intent.operationID, outcome: .succeeded, review: review, at: now())
            } catch {
                // Keep the state actually stored, say what remains, and let Try Again complete only the
                // local write. Dismissing records nothing; the open journal entry ends as interrupted.
                returnTo(id)
                fail(
                    .undoNotSaved(reviewStillMarked: review != nil), id,
                    retry: .completeUndo(intent.operationID, review))
                return
            }
            if !record.priorReviewed { reviewed.remove(id) }
            returnTo(id)
            feedback.actionSucceeded()
        case .missing:
            undoRecord = nil
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.undoConflict, id, retry: nil)
        case .rejected:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.undoFailed, id, retry: .undo)
        case .notEditable:
            // Trying again cannot succeed, so the Undo is dropped.
            undoRecord = nil
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.undoFailed, id, retry: nil)
        }
    }

    /// Completes the journaled local write of an Undo whose Photos change already succeeded. Photos is
    /// not asked again. The success haptic plays once, when the Undo is fully recorded.
    private func completeUndo(_ operationID: UUID, review: ReviewChange?, id: AssetID) {
        guard phase == .idle else { return }
        failure = nil
        phase = .persisting
        do {
            try store.finishIntent(operationID, outcome: .succeeded, review: review, at: now())
        } catch {
            phase = .idle
            fail(
                .undoNotSaved(reviewStillMarked: review != nil), id, retry: .completeUndo(operationID, review))
            return
        }
        if case .clear? = review { reviewed.remove(id) }
        phase = .idle
        feedback.actionSucceeded()
    }

    // MARK: Helpers

    /// Permission is read again before every change (apps/ios/CLAUDE.md).
    private func hasWriteAccess() -> Bool {
        let status = authorizer.currentStatus()
        guard status.allowsBrowsing else {
            gallery.refreshAuthorization()
            return false
        }
        return true
    }

    private func fail(_ problem: Problem, _ id: AssetID, retry: Retry?) {
        failure = Failure(problem: problem, assetID: id, retry: retry)
    }

    /// One haptic per accepted success, then the next unreviewed photo or the grid (S03-A05). A Favorite's
    /// next photo slides in from the right (S07-A05); a skipped card already left, so its next one
    /// appears in place.
    private func succeed(advancingFrom id: AssetID, arriving: Bool = false) {
        feedback.actionSucceeded()
        if advanceReviewAgain(from: id) { return }
        // The user may have left or moved while Photos worked: then the viewer stays where it is.
        guard viewer.route == .viewer, viewer.selectedID == id else { return }
        if let next = ReviewTraversal.next(after: id, in: gallery.assets, reviewed: reviewed) {
            viewer.show(next)
            card = arriving && animates ? .arriving(.next) : .rest(animated: false)
        } else {
            notice = ReviewTraversal.hasUnreviewed(in: gallery.assets, reviewed: reviewed) ? .endReached : .allReviewed
            viewer.close()
        }
    }

    /// Undo returns to the affected photo, from the viewer or the grid.
    private func returnTo(_ id: AssetID) {
        onAccepted?(.undone)
        guard gallery.assets.index(of: id) != nil else { return }
        viewer.cancelScrub()
        viewer.open(id)
    }
}

/// System haptics. iOS skips them when the user turned system haptics off.
@MainActor
final class SystemActionFeedback: ActionFeedback {
    private let generator = UINotificationFeedbackGenerator()

    func actionSucceeded() {
        generator.notificationOccurred(.success)
    }
}

/// What `ActionStore.onAccepted` reports (S07-A17).
enum AcceptedInput: Equatable, Sendable {
    case navigated
    case queued
    case undone
    case skipped
    case favorited
}
