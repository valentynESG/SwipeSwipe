import CoreGraphics
import Foundation
import UIKit

/// The shared action reducer: Skip, Favorite (S03), Queue for Deletion (S04), the session Undo history (S07-A48), the
/// swipe and tap mapping and the card animations (S07-A04, S07-A05),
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
        /// Photos holds the Favorite, but the photo could not leave the deletion queue yet (S07-A45).
        case unqueueNotSaved
    }

    enum Retry: Equatable {
        case favorite
        case queue
        case undo
        /// Photos is already restored by an Undo: only its journaled local write remains.
        case completeUndo(UUID, ReviewChange?)
        /// The filled heart: set Favorite off again (S07-A47).
        case unfavorite
        /// The Favorite of a queued photo is in Photos: only leaving the queue remains, then the move to
        /// `target`, resolved before the action (S07-A45).
        case finishUnqueue(target: AssetID?)
        /// An Undo restored Photos; only putting the photo back in the queue remains (S07-A48).
        case completeRequeue(previousReview: Bool)
    }

    struct Failure: Equatable {
        let problem: Problem
        let assetID: AssetID
        /// `nil` when trying again is not safe.
        let retry: Retry?
    }

    /// One reversible change of this process's Undo history (S07-A48, amending D02).
    struct UndoRecord: Equatable {
        enum Change: Equatable {
            case favorite(prior: Bool, intended: Bool)
            case queued
            /// Favorite set on a queued photo, which then left the queue: one entry (S07-A45). `prior` is the
            /// flag before; `queuedReview` the queue row's saved earlier review state, restored on re-queueing.
            case favoriteUnqueued(prior: Bool, queuedReview: Bool)
        }

        let assetID: AssetID
        let change: Change
    }

    @Published private(set) var phase: Phase = .idle
    /// Last in, first out; memory only, so a fresh process starts empty (S07-A48).
    @Published private(set) var undoHistory: [UndoRecord] = []
    /// The entry the next Undo reverses.
    var undoRecord: UndoRecord? { undoHistory.last }
    /// A bound on the history; the oldest entries go first.
    static let undoHistoryLimit = 200
    /// Byte estimates read for the viewer's metadata row, offline metadata only (S07-A41). Memory only.
    @Published private(set) var sizeEstimates: [AssetID: ByteEstimate] = [:]
    private var sizeRequests: Set<AssetID> = []
    /// Capture dates read for the deletion list; an inner `nil` is a date Photos does not know (S07-A68).
    @Published private(set) var captureDates: [AssetID: Date?] = [:]
    private var dateRequests: Set<AssetID> = []
    /// The photo shown under a card leaving for a tap or a queued-photo swipe (S07-A43, S07-A44).
    private var revealOverride: AssetID?
    @Published private(set) var failure: Failure?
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
        advanceDirection = pending.advanceDirection()
        pending.onRemoved = { [weak self] id, _ in self?.queueRowRemoved(id) }
        pending.onCommitted = { [weak self] ids in self?.deletionCommitted(ids) }
        // A removed, revoked or out-of-scope photo takes its Undo with it (S05-A05).
        viewer.onLibraryChanged = { [weak self] invalidated in
            self?.dropUndoIfPhotoLeft()
            if let invalidated {
                for id in invalidated {
                    self?.sizeEstimates[id] = nil
                    self?.captureDates[id] = nil
                }
            } else {
                self?.sizeEstimates = [:]
                self?.captureDates = [:]
            }
            // A changed photo's flag is read again from Photos; an unknown change rereads all.
            if let invalidated {
                for id in invalidated { self?.favoriteOverrides[id] = nil }
            } else {
                self?.favoriteOverrides = [:]
            }
        }
    }

    private var gallery: GalleryStore { viewer.gallery }

    /// Reset App Data (S07-A31): the store holds no queue row or preference any more. Undo and messages are
    /// dropped; the Photos Favorite flags the app learned stay, as Photos keeps them.
    func resetAfterAppDataReset() {
        undoHistory = []
        failure = nil
        pending.resetAfterAppDataReset()
        reloadFromStore()
    }

    /// Reads the queue and the advance setting again, after the store reopens.
    func reloadFromStore() {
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
        !inputBlocked && phase == .idle && pending.isIdle && viewer.scrub == nil && !undoHistory.isEmpty
            && !card.isLeaving
    }

    func isQueued(_ id: AssetID) -> Bool { pending.contains(id) }

    /// Whether `id` is a Photos Favorite: this process's latest known change, else the library list.
    func isFavorite(_ id: AssetID) -> Bool {
        if let known = favoriteOverrides[id] { return known }
        guard let index = gallery.assets.index(of: id) else { return false }
        return gallery.assets.isFavorite(at: index)
    }

    /// The size for the viewer's metadata row (S07-A41): the gallery's estimate, else one read for the viewer;
    /// `nil` while it is read.
    func size(of id: AssetID) -> ByteEstimate? {
        gallery.size(of: id) ?? sizeEstimates[id]
    }

    /// The capture date for the deletion list (S07-A68): the gallery's when the photo is shown there, else one read
    /// from Photos metadata; `nil` while it is read or unknown.
    func captureDate(of id: AssetID) -> Date? {
        if let index = gallery.assets.index(of: id), let date = gallery.assets.date(at: index) { return date }
        return captureDates[id] ?? nil
    }

    /// The gallery icon of a "Selected for Deletion" row (S07-A68): closes the screen as Close does (queue and
    /// checkboxes kept) and opens the viewer on that photo by asset ID, in All Photos when a filter hides it.
    func showInGallery(_ id: AssetID) {
        pending.isPresented = false
        failure = nil
        gallery.focus(on: id) { [weak self] id in
            guard let self else { return }
            self.viewer.cancelScrub()
            self.card = .rest(animated: false)
            if self.viewer.route == .viewer {
                self.viewer.show(id)
            } else {
                self.viewer.open(id)
                self.setZoomed(false)
            }
        }
    }

    /// Reads a queued photo's size and capture date once, from Photos metadata (S07-A68).
    @discardableResult
    func loadMetadata(for id: AssetID) -> Task<Void, Never>? {
        let size = loadSize(for: id)
        guard captureDates[id] == nil, gallery.assets.index(of: id) == nil, !dateRequests.contains(id) else {
            return size
        }
        dateRequests.insert(id)
        return Task {
            let read = await self.deletion.creationDates([id])
            self.dateRequests.remove(id)
            if self.captureDates.count >= 512 { self.captureDates = [:] }
            self.captureDates[id] = .some(read[id])
            await size?.value
        }
    }

    /// Reads the shown photo's estimate once, from Photos metadata (never image data, never the network).
    @discardableResult
    func loadSize(for id: AssetID) -> Task<Void, Never>? {
        guard gallery.size(of: id) == nil, sizeEstimates[id] == nil, !sizeRequests.contains(id) else { return nil }
        sizeRequests.insert(id)
        return Task {
            let read = await self.deletion.byteEstimates([id])
            self.sizeRequests.remove(id)
            if self.sizeEstimates.count >= 512 { self.sizeEstimates = [:] }
            self.sizeEstimates[id] = read[id].map { ByteEstimate.known($0) } ?? .unknown
        }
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
    /// either end, while zoomed, scrubbing, or while any action or animation runs. The card leaves in the
    /// swipe style, revealing the neighbor: a next tap leaves left, a previous tap right (S07-A43).
    @discardableResult
    func navigate(_ tap: NavigationTap) -> Task<Void, Never>? {
        guard canAct, card == .rest(animated: false) || card == .rest(animated: true),
            let id = viewer.selectedID, let target = tap.target(from: id, in: gallery.assets)
        else { return nil }
        return step(from: id, to: target, exit: tap == .next ? .left : .right, accepted: .navigated)
    }

    /// Moves exactly once from `id` to `target`, resolved by the caller before anything changed. The card leaves
    /// with `exit` while `target` shows underneath; with Reduce Motion the photo changes at once.
    private func step(
        from id: AssetID, to target: AssetID, exit: CardMotion.Exit, accepted: AcceptedInput?
    ) -> Task<Void, Never>? {
        let duration = exitDuration()
        guard duration > 0 else {
            viewer.show(target)
            card = .rest(animated: false)
            if let accepted { onAccepted?(accepted) }
            return nil
        }
        revealOverride = target
        card = .leaving(exit)
        return Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard self.card == .leaving(exit), self.revealOverride == target else { return }
            self.revealOverride = nil
            if self.viewer.route == .viewer, self.viewer.selectedID == id { self.viewer.show(target) }
            self.card = .rest(animated: false)
            if let accepted { self.onAccepted?(accepted) }
        }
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
        guard let id = viewer.selectedID else { return nil }
        if card.isLeaving, let revealOverride { return revealOverride }
        guard let action = card.revealedAction else { return nil }
        switch action {
        // A queued photo stays queued and steps to the next photo (S07-A44).
        case .queue: return pending.contains(id) ? NavigationTap.next.target(from: id, in: gallery.assets) : queueNeighbor(from: id)
        // No review progress (S07-A63): Skip and Favorite go to the next photo in the displayed order.
        case .skip, .favorite:
            return NavigationTap.next.target(from: id, in: gallery.assets)
        }
    }

    // MARK: Reducer

    /// Skip finishes synchronously and returns `nil`. Favorite and Queue return their task, or `nil`
    /// when ignored.
    @discardableResult
    func perform(_ action: ReviewAction) -> Task<Void, Never>? {
        guard canAct, let id = viewer.selectedID else { return nil }
        failure = nil
        switch action {
        case .skip:
            // Nothing is saved (S07-A63): the card leaves right and the next photo in the displayed order shows;
            // on the last photo the card settles back and the photo stays.
            guard let next = NavigationTap.next.target(from: id, in: gallery.assets) else {
                springBack()
                return nil
            }
            feedback.actionSucceeded()
            return step(from: id, to: next, exit: .right, accepted: .skipped)
        case .favorite:
            // A queued photo moves to its immediate next neighbor, resolved now by asset ID (S07-A45).
            let target = pending.contains(id) ? NavigationTap.next.target(from: id, in: gallery.assets) : nil
            phase = .reconciling
            favoriteAcknowledged = true
            return Task {
                await self.favorite(id, queuedTarget: target)
                self.favoriteAcknowledged = false
            }
        case .queue:
            // An already queued photo stays queued with no new Undo, and the viewer steps once to the next
            // photo in the viewer order, even a queued one; at the end it stays (S07-A44, amending S07-A19).
            guard !pending.contains(id) else {
                guard let next = NavigationTap.next.target(from: id, in: gallery.assets) else {
                    springBack()
                    return nil
                }
                return step(from: id, to: next, exit: .left, accepted: nil)
            }
            // The neighbor is resolved now, by asset ID, from the order at the start (S07-A20).
            let target = queueNeighbor(from: id)
            phase = .reconciling
            // The card starts leaving now, before the write: no spring back in between (S07-A05).
            let leaving = startLeaving(id, .left)
            return Task { await self.queue(id, leaving: leaving, target: target) }
        }
    }

    /// The heart button (S07-A47): a filled heart sets Favorite off and stays; an empty heart sets it on, as
    /// a swipe up does.
    @discardableResult
    func toggleFavorite() -> Task<Void, Never>? {
        guard canAct, let id = viewer.selectedID else { return nil }
        guard isFavorite(id) else { return perform(.favorite) }
        failure = nil
        phase = .reconciling
        return Task { await self.unfavorite(id) }
    }

    /// The filled trash button (S07-A24): takes the shown, queued photo out of the queue exactly as the
    /// queue screen's minus does (earlier review state restored in the same save, nothing in Photos
    /// changes), and stays on it. Not undoable; the photo's Undo entries are dropped (S07-A48). A left swipe
    /// never comes here (S07-A44).
    @discardableResult
    func removeShownFromQueue() -> Bool {
        guard canAct, let id = viewer.selectedID, pending.contains(id) else { return false }
        failure = nil
        let restored: Bool?
        do {
            restored = try pending.remove(id)
        } catch {
            fail(.saveFailed, id, retry: nil)
            return false
        }
        guard restored != nil else { return false }
        queueRowRemoved(id)
        feedback.actionSucceeded()
        return true
    }

    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard canUndo, let record = undoRecord else { return nil }
        failure = nil
        phase = .reconciling
        return Task { await self.runUndo(record) }
    }

    /// Repeats the failed action when that is safe and its photo is still the one shown.
    @discardableResult
    func retry() -> Task<Void, Never>? {
        guard let failure, let retry = failure.retry else { return nil }
        switch retry {
        case let .finishUnqueue(target):
            guard phase == .idle else { return nil }
            self.failure = nil
            finishUnqueue(failure.assetID, target: target)
            return nil
        case let .completeRequeue(previousReview):
            guard phase == .idle else { return nil }
            self.failure = nil
            requeue(failure.assetID, previousReview: previousReview)
            phase = .idle
            return nil
        case .undo:
            guard undoRecord?.assetID == failure.assetID else {
                self.failure = nil
                return nil
            }
            return undo()
        case let .completeUndo(operationID, review):
            completeUndo(operationID, review: review, id: failure.assetID)
            return nil
        case .favorite, .queue, .unfavorite:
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
            if retry == .unfavorite { return isFavorite(failure.assetID) ? toggleFavorite() : nil }
            let action: ReviewAction = retry == .favorite ? .favorite : .queue
            return perform(action)
        }
    }

    /// Clears the messages. It records nothing: an Undo whose local write failed stays unrecorded.
    func dismissMessages() {
        failure = nil
    }

    /// After a return to the foreground, the history keeps what still applies (D03, S07-A48): entries of
    /// photos that left are dropped, then the newest entries while they no longer apply.
    func revalidateUndo() {
        dropUndoIfPhotoLeft()
        while let record = undoRecord, !isValid(record) { undoHistory.removeLast() }
    }

    /// After a library snapshot: only the photo's presence is checked here. Edits, including the app's
    /// own favorite change, keep the Undo; it rereads Photos when used (S03-A03).
    private func dropUndoIfPhotoLeft() {
        let assets = gallery.assets
        if undoHistory.contains(where: { assets.index(of: $0.assetID) == nil }) {
            undoHistory.removeAll { assets.index(of: $0.assetID) == nil }
        }
    }

    private func isValid(_ record: UndoRecord) -> Bool {
        guard gallery.assets.index(of: record.assetID) != nil else { return false }
        switch record.change {
        case .queued:
            guard let entry = pending.entry(record.assetID) else { return false }
            return entry.operationID == nil
        case .favoriteUnqueued:
            return !pending.contains(record.assetID)
        case .favorite:
            return true
        }
    }

    private func pushUndo(_ record: UndoRecord) {
        undoHistory.append(record)
        if undoHistory.count > Self.undoHistoryLimit {
            undoHistory.removeFirst(undoHistory.count - Self.undoHistoryLimit)
        }
    }

    /// Removes `record` once it was undone or can no longer be: it is the newest entry while its Undo runs.
    private func popUndo(_ record: UndoRecord) {
        if let index = undoHistory.lastIndex(of: record) { undoHistory.remove(at: index) }
    }

    private func dropUndo(for ids: Set<AssetID>) {
        undoHistory.removeAll { ids.contains($0.assetID) }
    }

    // MARK: Favorite (S03-A02)

    /// `queuedTarget`: for a photo queued at the start, its next neighbor resolved then (S07-A45).
    private func favorite(_ id: AssetID, queuedTarget: AssetID? = nil) async {
        let wasQueued = pending.contains(id)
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
        case .value(true) where wasQueued:
            // Already a Favorite in Photos: confirmed, so the queued photo leaves the queue (S07-A45).
            favoriteOverrides[id] = true
            unqueueAfterFavorite(id, prior: true, target: queuedTarget)
        case .value(true):
            // Already a favorite: nothing is written and there is no new Undo; the viewer moves on.
            favoriteOverrides[id] = true
            onAccepted?(.favorited)
            succeed(advancingFrom: id, arriving: true)
        case .value(false):
            await changeFavorite(id, queued: wasQueued, queuedTarget: queuedTarget)
        }
    }

    private func changeFavorite(_ id: AssetID, queued: Bool = false, queuedTarget: AssetID? = nil) async {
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
        case .changed where queued:
            favoriteOverrides[id] = true
            // The journal closes without a review change; leaving the queue marks the review (S07-A45).
            try? store.finishIntent(intent.operationID, outcome: .succeeded, review: nil, at: now())
            unqueueAfterFavorite(id, prior: false, target: queuedTarget)
        case .changed:
            // Photos holds the change: it is undoable even if the review save below fails.
            favoriteOverrides[id] = true
            pushUndo(UndoRecord(assetID: id, change: .favorite(prior: false, intended: true)))
            do {
                try store.finishIntent(intent.operationID, outcome: .succeeded, review: nil, at: now())
            } catch {
                // Retrying reads the favorite as set and moves on without a new Undo.
                fail(.saveFailed, id, retry: .favorite)
                return
            }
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

    /// Photos confirmed the Favorite of a queued photo: one Undo entry for the whole change, then the photo
    /// leaves the queue, then the viewer moves to `target` (S07-A45).
    private func unqueueAfterFavorite(_ id: AssetID, prior: Bool, target: AssetID?) {
        let queuedReview = pending.entry(id)?.previousReview ?? false
        pushUndo(UndoRecord(assetID: id, change: .favoriteUnqueued(prior: prior, queuedReview: queuedReview)))
        finishUnqueue(id, target: target)
    }

    /// The local half of S07-A45; repeated by Try Again. The viewer moves only after it is saved.
    private func finishUnqueue(_ id: AssetID, target: AssetID?) {
        phase = .persisting
        defer { phase = .idle }
        do {
            if pending.contains(id) { _ = try pending.remove(id) }
        } catch {
            fail(.unqueueNotSaved, id, retry: .finishUnqueue(target: target))
            return
        }
        feedback.actionSucceeded()
        onAccepted?(.favorited)
        guard viewer.route == .viewer, viewer.selectedID == id else { return }
        // The immediate next neighbor; with none, the photo stays.
        if let target, gallery.assets.index(of: target) != nil {
            viewer.show(target)
            card = animates ? .arriving(.next) : .rest(animated: false)
        }
    }

    /// The filled heart (S07-A47): Favorite off in Photos, journaled first; the viewer stays on the photo.
    private func unfavorite(_ id: AssetID) async {
        defer { phase = .idle }
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .unfavorite)
            return
        }
        switch await mutator.readFavorite(id) {
        case .missing:
            fail(.photoMissing, id, retry: nil)
            return
        case .failed:
            fail(.favoriteRejected, id, retry: .unfavorite)
            return
        case .value(false):
            // Already off in Photos: show what Photos holds, nothing to undo.
            favoriteOverrides[id] = false
            return
        case .value(true):
            break
        }
        let intent = FavoriteIntent(
            operationID: makeOperationID(), kind: .favorite, assetID: id, priorFavorite: true, intendedFavorite: false)
        guard hasWriteAccess() else {
            fail(.accessNeeded, id, retry: .unfavorite)
            return
        }
        phase = .persisting
        do {
            try store.recordIntent(intent, at: now())
        } catch {
            fail(.saveFailed, id, retry: .unfavorite)
            return
        }
        phase = .systemInFlight
        let result = await mutator.setFavorite(id, to: false)
        phase = .persisting
        switch result {
        case .changed:
            favoriteOverrides[id] = false
            pushUndo(UndoRecord(assetID: id, change: .favorite(prior: true, intended: false)))
            try? store.finishIntent(intent.operationID, outcome: .succeeded, review: nil, at: now())
            feedback.actionSucceeded()
        case .missing:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.photoMissing, id, retry: nil)
        case .rejected:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.favoriteRejected, id, retry: .unfavorite)
        case .notEditable:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.favoriteRejected, id, retry: nil)
        }
    }

    // MARK: Queue for deletion (S04-A01)

    /// Queues a deletable photo, installs the Undo and moves on.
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
        phase = .persisting
        do {
            try pending.add(id, previousReview: false)
        } catch {
            fail(.saveFailed, id, retry: .queue)
            return
        }
        pushUndo(UndoRecord(assetID: id, change: .queued))
        await leaving?.value
        succeedQueue(advancingFrom: id, target: target)
    }

    /// Starts the card's exit for the shown photo; returns the wait for its end, or `nil` when there
    /// is nothing to wait for (Reduce Motion, unit tests, or the photo is not shown).
    private func startLeaving(_ id: AssetID, _ exit: CardMotion.Exit) -> Task<Void, Never>? {
        guard viewer.route == .viewer, viewer.selectedID == id else { return nil }
        let duration = exitDuration()
        guard duration > 0 else { return nil }
        // An action's own exit reveals its own destination, never an earlier step's.
        revealOverride = nil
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
        guard viewer.route == .viewer, viewer.selectedID == id else { return }
        let resolved = target.flatMap { gallery.assets.index(of: $0) != nil ? $0 : nil } ?? queueNeighbor(from: id)
        if let resolved {
            viewer.show(resolved)
        } else {
            viewer.close()
        }
        // The next photo appears in place, without sliding back in.
        card = .rest(animated: false)
    }

    /// The photo exactly one position away in the preferred direction, else the opposite one; never
    /// wraps (S07-A20, amending S04-A01's nearest unreviewed photo).
    private func queueNeighbor(from id: AssetID) -> AssetID? {
        let assets = gallery.assets
        let preferred: NavigationTap = advanceDirection == .previous ? .previous : .next
        let opposite: NavigationTap = preferred == .next ? .previous : .next
        return preferred.target(from: id, in: assets) ?? opposite.target(from: id, in: assets)
    }

    private func queueRowRemoved(_ id: AssetID) {
        // The queue changed outside Undo: the photo's entries no longer describe the current state.
        dropUndo(for: [id])
    }

    private func deletionCommitted(_ ids: Set<AssetID>) {
        // A committed deletion cannot be undone (D03): the deleted photos' entries go (S07-A48).
        dropUndo(for: ids)
    }

    // MARK: Undo (S03-A03, S04-A02)

    private func runUndo(_ record: UndoRecord) async {
        defer { phase = .idle }
        switch record.change {
        case .queued:
            undoQueue(record)
        case let .favorite(prior, intended):
            await undoFavorite(record, prior: prior, intended: intended)
        case let .favoriteUnqueued(prior, queuedReview):
            await undoFavoriteUnqueued(record, prior: prior, queuedReview: queuedReview)
        }
    }

    /// One entry (S07-A45, S07-A48): the Favorite flag goes back first (when the action changed it), then the
    /// photo returns to the queue with its earlier review state; then the viewer returns to it.
    private func undoFavoriteUnqueued(_ record: UndoRecord, prior: Bool, queuedReview: Bool) async {
        let id = record.assetID
        guard isValid(record) else {
            popUndo(record)
            fail(.undoConflict, id, retry: nil)
            return
        }
        if !prior {
            guard hasWriteAccess() else {
                fail(.accessNeeded, id, retry: .undo)
                return
            }
            switch await mutator.readFavorite(id) {
            case .missing, .value(false):
                popUndo(record)
                fail(.undoConflict, id, retry: nil)
                return
            case .failed:
                fail(.undoFailed, id, retry: .undo)
                return
            case .value(true):
                break
            }
            let intent = FavoriteIntent(
                operationID: makeOperationID(), kind: .undoFavorite, assetID: id, priorFavorite: true,
                intendedFavorite: false)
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
            let result = await mutator.setFavorite(id, to: false)
            phase = .persisting
            switch result {
            case .changed:
                favoriteOverrides[id] = false
                try? store.finishIntent(intent.operationID, outcome: .succeeded, review: nil, at: now())
            case .missing:
                popUndo(record)
                try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
                fail(.undoConflict, id, retry: nil)
                return
            case .rejected:
                try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
                fail(.undoFailed, id, retry: .undo)
                return
            case .notEditable:
                popUndo(record)
                try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
                fail(.undoFailed, id, retry: nil)
                return
            }
        }
        // Photos is restored (or was never changed): repeating the Undo is not safe, so the entry goes now.
        popUndo(record)
        requeue(id, previousReview: queuedReview)
    }

    /// Puts the photo back in the queue (its row's unused review field restored as saved).
    private func requeue(_ id: AssetID, previousReview: Bool) {
        phase = .persisting
        do {
            try pending.add(id, previousReview: previousReview)
        } catch {
            fail(.saveFailed, id, retry: .completeRequeue(previousReview: previousReview))
            returnTo(id)
            return
        }
        returnTo(id)
        feedback.actionSucceeded()
    }

    /// Removes the row and restores the earlier review state in one save, then returns to the photo.
    private func undoQueue(_ record: UndoRecord) {
        let id = record.assetID
        guard isValid(record) else {
            popUndo(record)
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
        popUndo(record)
        guard restored != nil else {
            fail(.undoConflict, id, retry: nil)
            return
        }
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
            popUndo(record)
            fail(.undoConflict, id, retry: nil)
            return
        case .failed:
            fail(.undoFailed, id, retry: .undo)
            return
        case let .value(current) where current != intended:
            popUndo(record)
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
            popUndo(record)
            let review: ReviewChange? = nil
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
            returnTo(id)
            feedback.actionSucceeded()
        case .missing:
            popUndo(record)
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.undoConflict, id, retry: nil)
        case .rejected:
            try? store.finishIntent(intent.operationID, outcome: .failed, review: nil, at: now())
            fail(.undoFailed, id, retry: .undo)
        case .notEditable:
            // Trying again cannot succeed, so the Undo is dropped.
            popUndo(record)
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

    /// One haptic per accepted success, then the next photo in the displayed order; on the last photo the
    /// viewer stays (S07-A63). A Favorite's next photo slides in from the right (S07-A05).
    private func succeed(advancingFrom id: AssetID, arriving: Bool = false) {
        feedback.actionSucceeded()
        // The user may have left or moved while Photos worked: then the viewer stays where it is.
        guard viewer.route == .viewer, viewer.selectedID == id else { return }
        if let next = NavigationTap.next.target(from: id, in: gallery.assets) {
            viewer.show(next)
            card = arriving && animates ? .arriving(.next) : .rest(animated: false)
        } else {
            card = .rest(animated: false)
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
