import Combine
import SwiftUI
import UIKit

// The gesture practice (S07-A17, S07-A18): the real viewer, reducer, filmstrip and buttons, driven by
// a separate in-memory library of demo photos drawn by the app. Nothing here reaches Photos or the
// local store, so practice cannot change real photos, Favorites, the queue, progress or analytics.

/// Every port the practice stores need, in memory, for one session. Discarded with the session.
@MainActor
final class PracticeLibrary: PhotoAuthorizing, AssetSource, RenditionLoader, SystemAccessActions, LocalStateStore,
    FavoriteMutator, DeletionPerformer, ReviewStore, QueueStore, LocalStoreHealth, ActionFeedback
{
    static let photoCount = 8

    private let entries: [AssetEntry]
    private var favorites: Set<AssetID> = []
    private var reviewed: Set<AssetID> = []
    private var queued: [PendingEntry] = []
    private var sink: (@Sendable (LibrarySnapshot) -> Void)?
    private var generation = 0
    private var order: DisplayOrder = .fallback
    /// The user's saved Next/Previous setting, read once and never written back (S07-A26).
    private let direction: AdvanceDirection

    init(advanceDirection: AdvanceDirection = .next) {
        direction = advanceDirection
        let base = Date(timeIntervalSince1970: 1_796_040_000)
        entries = (0..<Self.photoCount).map { number in
            AssetEntry(id: Self.id(number), date: base.addingTimeInterval(-Double(number) * 86_400))
        }
    }

    static func id(_ number: Int) -> AssetID { AssetID(rawValue: "practice-\(number)") }

    static func number(of id: AssetID) -> Int {
        Int(id.rawValue.split(separator: "-").last ?? "") ?? 0
    }

    // MARK: Authorization and system: always browsable, never prompts, opens nothing.

    func currentStatus() -> PhotoAuthorization { .authorized }
    func requestReadWrite() async -> PhotoAuthorization { .authorized }
    func openSettings() {}
    func presentLimitedLibraryPicker() {}

    // MARK: Library

    func activate(order: DisplayOrder, scope: LibraryScope, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void) {
        self.sink = sink
        self.order = order
        publish(invalidated: [])
    }

    func setOrder(_ order: DisplayOrder) {
        self.order = order
        publish(invalidated: [])
    }

    func setScope(_ scope: LibraryScope) { publish(invalidated: []) }
    func deactivate() { sink = nil }

    private func publish(invalidated: Set<AssetID>?) {
        generation += 1
        let flagged = entries.map { entry -> AssetEntry in
            var entry = entry
            entry.isFavorite = favorites.contains(entry.id)
            return entry
        }
        let arranged = LibraryArrangement.arrange(flagged, order: order, scope: .all, sizes: [:])
        var snapshot = LibrarySnapshot(
            generation: generation, assets: OrderedAssetList(arranged), invalidated: invalidated, order: order)
        snapshot.availableCount = entries.count
        sink?(snapshot)
    }

    // MARK: Renditions: drawn on demand.

    func requestThumbnail(
        _ token: RequestToken, for id: AssetID, size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        let side = CGFloat(max(1, min(size.width, size.height, 240)))
        let image = PracticeArt.cachedScene(Self.number(of: id), size: CGSize(width: side, height: side))
        DispatchQueue.main.async { deliver(token, .image(DecodedImage(image: image), degraded: false)) }
    }

    func requestViewerImage(
        _ token: RequestToken, for id: AssetID, size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        let number = Self.number(of: id)
        let image = PracticeArt.cachedScene(number, size: PracticeArt.photoSize(number))
        DispatchQueue.main.async { deliver(token, .image(DecodedImage(image: image), degraded: false)) }
    }

    func cancel(_ token: RequestToken) {}
    func updatePreheat(start: [AssetID], stop: [AssetID], size: PixelSize) {}
    func stopAllPreheating() {}

    // MARK: Favorites: in memory only.

    func readFavorite(_ id: AssetID) async -> FavoriteReading { .value(favorites.contains(id)) }

    func setFavorite(_ id: AssetID, to value: Bool) async -> FavoriteWriting {
        if value { favorites.insert(id) } else { favorites.remove(id) }
        publish(invalidated: [id])
        return .changed
    }

    // MARK: Deletion: never deletes anything.

    func inspect(_ ids: [AssetID]) async -> [AssetID: DeletionCheck] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, DeletionCheck.deletable(isLive: false)) })
    }

    /// Demo sizes for the viewer's metadata row (S07-A41); nothing is read from Photos.
    func byteEstimates(_ ids: [AssetID]) async -> [AssetID: Int64] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, Int64(1_800_000 + Self.number(of: $0) * 350_000)) })
    }
    func delete(_ ids: [AssetID]) async -> DeletionResult { .cancelled }

    // MARK: Review progress and queue: in memory only.

    func reviewedIDs() -> Set<AssetID> { reviewed }
    func setReviewed(_ id: AssetID, at date: Date) throws { reviewed.insert(id) }
    func recordIntent(_ intent: FavoriteIntent, at date: Date) throws {}

    func finishIntent(_ operationID: UUID, outcome: IntentOutcome, review: ReviewChange?, at date: Date) throws {
        switch review {
        case let .mark(id)?: reviewed.insert(id)
        case let .clear(id)?: reviewed.remove(id)
        case nil: break
        }
    }

    func pendingEntries() -> [PendingEntry] { queued }

    func addPending(_ id: AssetID, previousReview: Bool, at date: Date) throws {
        queued.removeAll { $0.assetID == id }
        queued.append(
            PendingEntry(assetID: id, previousReview: previousReview, addedAt: date, operationID: nil, interrupted: false))
        reviewed.insert(id)
    }

    func removePending(_ id: AssetID) throws -> Bool? {
        guard let entry = queued.first(where: { $0.assetID == id }) else { return nil }
        queued.removeAll { $0.assetID == id }
        if !entry.previousReview { reviewed.remove(id) }
        return entry.previousReview
    }

    func clearAbandonedPending() throws -> Int { 0 }
    func recordDeletion(_ operationID: UUID, ids: [AssetID], estimates: [AssetID: Int64], at date: Date) throws {}
    func finishDeletion(_ operationID: UUID, outcome: DeletionOutcome, at date: Date) throws -> Int { 0 }
    func deletionTotals() -> DeletionTotals { DeletionTotals() }
    func advanceDirection() -> AdvanceDirection { direction }
    func saveAdvanceDirection(_ direction: AdvanceDirection) throws {}

    // MARK: Sort, resume, health, feedback

    func load() -> LocalState { LocalState() }
    func save(sort: DisplayOrder) {}
    func save(resumeID: AssetID?) {}
    func save(scope: LibraryScope) {}
    func flush() {}
    var condition: StoreCondition { .ready }
    func retryOpen() -> StoreCondition { .ready }
    func actionSucceeded() {}
}

/// The demo photos: simple synthetic landscapes, some portrait and some landscape, drawn by the app and kept in
/// memory once drawn (S07-A52). No real photos.
enum PracticeArt {
    static func photoSize(_ number: Int) -> CGSize {
        number % 3 == 1 ? CGSize(width: 1200, height: 800) : CGSize(width: 800, height: 1120)
    }

    /// Drawn once per photo and size for the process: reopening the practice or the guide draws nothing again.
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor static func cachedScene(_ number: Int, size: CGSize) -> UIImage {
        let key = "\(number)-\(Int(size.width))x\(Int(size.height))"
        if let image = cache[key] { return image }
        let image = scene(number, size: size)
        if cache.count >= 32 { cache.removeAll() }
        cache[key] = image
        return image
    }

    private static let skies: [(UIColor, UIColor)] = [
        (UIColor(red: 0.98, green: 0.62, blue: 0.40, alpha: 1), UIColor(red: 0.45, green: 0.30, blue: 0.62, alpha: 1)),
        (UIColor(red: 0.45, green: 0.75, blue: 0.98, alpha: 1), UIColor(red: 0.85, green: 0.93, blue: 1.00, alpha: 1)),
        (UIColor(red: 0.12, green: 0.16, blue: 0.38, alpha: 1), UIColor(red: 0.42, green: 0.36, blue: 0.70, alpha: 1)),
        (UIColor(red: 1.00, green: 0.82, blue: 0.55, alpha: 1), UIColor(red: 0.98, green: 0.50, blue: 0.45, alpha: 1)),
    ]
    private static let hills: [UIColor] = [
        UIColor(red: 0.18, green: 0.45, blue: 0.32, alpha: 1), UIColor(red: 0.30, green: 0.30, blue: 0.42, alpha: 1),
        UIColor(red: 0.42, green: 0.55, blue: 0.25, alpha: 1), UIColor(red: 0.22, green: 0.32, blue: 0.50, alpha: 1),
    ]

    static func scene(_ number: Int, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let sky = skies[number % skies.count]
            let space = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(
                colorsSpace: space, colors: [sky.0.cgColor, sky.1.cgColor] as CFArray, locations: [0, 1])
            {
                cg.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [.drawsAfterEndLocation])
            }
            let sun = min(size.width, size.height) * 0.14
            let sunX = size.width * (0.2 + 0.6 * CGFloat((number * 37) % 10) / 10)
            UIColor(white: 1, alpha: 0.85).setFill()
            cg.fillEllipse(in: CGRect(x: sunX - sun / 2, y: size.height * 0.18, width: sun, height: sun))
            for layer in 0..<2 {
                let color = hills[(number + layer) % hills.count].withAlphaComponent(layer == 0 ? 0.75 : 1)
                color.setFill()
                let top = size.height * (layer == 0 ? 0.48 : 0.62)
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: top + size.height * 0.08))
                path.addLine(to: CGPoint(x: size.width * (0.3 + 0.1 * CGFloat(layer)), y: top))
                path.addLine(to: CGPoint(x: size.width * 0.55, y: top + size.height * 0.1))
                path.addLine(to: CGPoint(x: size.width * (0.8 - 0.1 * CGFloat(layer)), y: top - size.height * 0.05))
                path.addLine(to: CGPoint(x: size.width, y: top + size.height * 0.06))
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.close()
                path.fill()
            }
        }
    }
}

/// One practice session: its own stores over `PracticeLibrary`, the current step and how it ends.
@MainActor
final class PracticeSession: ObservableObject {
    enum Step: Int, CaseIterable {
        case tap
        case queue
        case undo
        case skip
        case favorite
        case close

        var instructionKey: String {
            switch self {
            case .tap: return "practice.step.tap"
            case .queue: return "practice.step.queue"
            case .undo: return "practice.step.undo"
            case .skip: return "practice.step.skip"
            case .favorite: return "practice.step.favorite"
            case .close: return "practice.step.close"
            }
        }

        /// The arrow's direction; `nil` for the two taps.
        var direction: GuideDirection? {
            switch self {
            case .tap, .undo: return nil
            case .queue: return .left
            case .skip: return .right
            case .favorite: return .up
            case .close: return .down
            }
        }
    }

    /// What the session is for: the steps, or only the gesture guide over a demo photo (S07-A53).
    enum Mode: Equatable {
        case practice
        case guide
    }

    @Published private(set) var step: Step = .tap
    /// Set once the session ended, by Done or by the final swipe down.
    @Published private(set) var isFinished = false
    /// The demo viewer is open. Published here because the practice screen observes the session, not the viewer:
    /// without it the screen showed the viewer only when something else redrew it, so the practice opened late
    /// or seemed frozen (S07-A52).
    @Published private(set) var isViewerOpen = false
    let mode: Mode

    let library: PracticeLibrary
    let gallery: GalleryStore
    let viewer: ViewerStore
    let actions: ActionStore
    let pending: PendingStore
    let storage: StorageStore
    let guide: GuideStore
    /// Called once when the session ends.
    var onFinish: (() -> Void)?

    private var cancellables: Set<AnyCancellable> = []
    private var lastShownID: AssetID?

    /// Demo photo 4 of 8: a neighbor on each side, so the first queue works with either setting (S07-A26).
    static let startIndex = 3

    init(
        advanceDirection: AdvanceDirection = .next,
        mode: Mode = .practice,
        exitDuration: @escaping @MainActor () -> TimeInterval = ActionStore.systemExitDuration
    ) {
        self.mode = mode
        let library = PracticeLibrary(advanceDirection: advanceDirection)
        self.library = library
        gallery = GalleryStore(
            authorizer: library, source: library, loader: library, system: library, preferences: library)
        viewer = ViewerStore(gallery: gallery, loader: library, state: nil, resumeID: nil)
        pending = PendingStore(store: library, authorizer: library, performer: library)
        actions = ActionStore(
            viewer: viewer, pending: pending, authorizer: library, mutator: library, deletion: library,
            store: library, feedback: library, exitDuration: exitDuration)
        storage = StorageStore(health: library)
        if mode == .guide {
            // A fresh, unsaved guide: it shows on this demo photo and blocks input until "Got it".
            let guide = GuideStore(storage: nil)
            guide.onBlockingChanged = { [weak actions, weak viewer] blocked in
                actions?.inputBlocked = blocked
                viewer?.inputBlocked = blocked
            }
            self.guide = guide
        } else {
            guide = GuideStore.inactive()
        }
        actions.onAccepted = { [weak self] input in self?.accepted(input) }
        viewer.$route
            .sink { [weak self] route in self?.isViewerOpen = route == .viewer }
            .store(in: &cancellables)
        viewer.$route
            .dropFirst()
            .sink { [weak self] route in
                // Published before the change: read the new value on the next turn.
                DispatchQueue.main.async { self?.routeChanged(route) }
            }
            .store(in: &cancellables)
    }

    /// Loads the demo library and opens demo photo 4, whose neighbors are both there.
    func start() {
        gallery.start()
        // The demo library may publish on a later turn: open the first photo once it is there.
        gallery.$assets
            .first { $0.count > 0 }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.openFirst() } }
            .store(in: &cancellables)
    }

    private func openFirst() {
        guard !isFinished, viewer.route != .viewer, gallery.assets.count > Self.startIndex + 1 else { return }
        let first = gallery.assets.id(at: Self.startIndex)
        lastShownID = first
        // The neighbors' thumbnails, which the card reveals, are requested before the first transition and
        // held for this throwaway session; the viewer adds larger previews once the shown photo is final.
        for offset in [-1, 1] {
            gallery.thumbnailAppeared(gallery.assets.id(at: Self.startIndex + offset), at: -1)
        }
        viewer.open(first)
    }

    /// Done, at any step.
    func finish() {
        guard !isFinished else { return }
        isFinished = true
        onFinish?()
    }

    /// The next step starts only when the expected input succeeded; anything else works but waits.
    func accepted(_ input: AcceptedInput) {
        guard !isFinished else { return }
        switch (step, input) {
        case (.tap, .navigated): advance()
        case (.queue, .queued): advance()
        case (.undo, .undone): advance()
        case (.skip, .skipped): advance()
        case (.favorite, .favorited): advance()
        default: break
        }
        if let shown = viewer.selectedID { lastShownID = shown }
    }

    private func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
        UIAccessibility.post(
            notification: .announcement, argument: L10n.string(next.instructionKey))
    }

    /// Step 6's swipe down ends the practice; an earlier close reopens the demo viewer where it was.
    private func routeChanged(_ route: ViewerStore.Route) {
        guard !isFinished, route == .grid else {
            if let shown = viewer.selectedID { lastShownID = shown }
            return
        }
        if step == .close || mode == .guide {
            finish()
        } else if let id = lastShownID
            ?? (gallery.assets.count > Self.startIndex ? gallery.assets.id(at: Self.startIndex) : nil)
        {
            viewer.open(id)
        }
    }
}

/// The practice screen: the real viewer over the demo stores, a Done button, and the instruction.
struct PracticeView: View {
    @StateObject private var session: PracticeSession
    let palette: Palette
    let showsSwipeHintText: Bool
    let close: () -> Void

    init(
        advanceDirection: AdvanceDirection, palette: Palette, showsSwipeHintText: Bool,
        mode: PracticeSession.Mode = .practice, close: @escaping () -> Void
    ) {
        _session = StateObject(wrappedValue: PracticeSession(advanceDirection: advanceDirection, mode: mode))
        self.palette = palette
        self.showsSwipeHintText = showsSwipeHintText
        self.close = close
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if session.isViewerOpen {
                ViewerView(
                    viewer: session.viewer, gallery: session.gallery, actions: session.actions,
                    pending: session.pending, storage: session.storage, guide: session.guide,
                    done: { session.finish() },
                    photoOverlay: session.mode == .practice ? AnyView(PracticeInstruction(session: session)) : nil)
            }
        }
        // The user's colors on the fixed dark background; the hint text as chosen (S07-A25, S07-A27).
        .environment(\.palette, palette)
        .environment(\.showsSwipeHintText, showsSwipeHintText)
        .onAppear {
            session.onFinish = close
            session.start()
        }
        .accessibilityIdentifier("practice.screen")
    }
}

/// One short instruction over the demo photo, with an arrow moving in the expected direction.
struct PracticeInstruction: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @ObservedObject var session: PracticeSession
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moved = false

    var body: some View {
        let step = session.step
        VStack(spacing: 10) {
            Text(L10n.format("practice.progress", step.rawValue + 1, PracticeSession.Step.allCases.count))
                .font(.caption.weight(.semibold))
                .foregroundColor(Theme.secondary)
            HStack(spacing: 10) {
                if let direction = step.direction {
                    Image(systemName: Self.arrow(direction))
                        .font(.title2.weight(.bold))
                        .foregroundColor(direction.color(palette))
                        .offset(moved ? direction.nudge : .zero)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "hand.tap")
                        .font(.title2.weight(.bold))
                        .foregroundColor(palette.accent)
                        .scaleEffect(moved ? 0.85 : 1)
                        .accessibilityHidden(true)
                }
                Text(LocalizedStringKey(step.instructionKey))
                    .font(.headline)
                    .foregroundColor(palette.titleOnDark)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("practice.instruction")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.72)))
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // Gestures pass through to the real viewer underneath.
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .id(step)
        .task(id: step) {
            // Repeats while the step waits, so the direction is easy to see; no movement with Reduce Motion.
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.45)) { moved = true }
                try? await Task.sleep(nanoseconds: 450_000_000)
                withAnimation(.easeInOut(duration: 0.45)) { moved = false }
                try? await Task.sleep(nanoseconds: 1_100_000_000)
            }
        }
    }

    static func arrow(_ direction: GuideDirection) -> String {
        switch direction {
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        }
    }
}

/// Help (S07-A16): practice the gestures, or show the first-use guide again.
struct HelpView: View {
    @ObservedObject var appearance: AppearanceStore
    let practice: () -> Void
    let showGuide: () -> Void

    var body: some View {
        List {
            // Moved from Settings (S07-A61): the same saved value, On unless turned off. Off shows swipe
            // feedback as icons only; the guide and practice keep their text instructions.
            Section {
                Toggle(isOn: hintBinding) {
                    Text("help.swipeHints.toggle").foregroundColor(Theme.title)
                }
                .tint(Theme.accent)
                .accessibilityIdentifier("settings.swipeHintText")
            } header: {
                Text("help.swipeHints")
            } footer: {
                Text("settings.swipeHintText.footer").foregroundColor(Theme.secondary)
            }
            .listRowBackground(Theme.placeholder)
            Section {
                Button(action: practice) {
                    Label("help.practice", systemImage: "hand.draw")
                        .foregroundColor(Theme.title)
                }
                .accessibilityIdentifier("help.practice")
                Button(action: showGuide) {
                    Label("help.showGuide", systemImage: "rectangle.and.hand.point.up.left")
                        .foregroundColor(Theme.title)
                }
                .accessibilityIdentifier("help.showGuide")
            } footer: {
                Text("help.footer").foregroundColor(Theme.secondary)
            }
            .listRowBackground(Theme.placeholder)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("menu.help"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("help.screen")
    }

    private var hintBinding: Binding<Bool> {
        Binding(get: { appearance.showsSwipeHintText }, set: { appearance.setShowsSwipeHintText($0) })
    }
}
