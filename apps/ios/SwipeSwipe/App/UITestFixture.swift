#if DEBUG
    import CoreData
    import UIKit

    /// Debug-only synthetic ports for CI UI scenarios and simulator demos of states that system
    /// automation cannot produce (cloud-only items, restriction, unknown status).
    /// Launch with `-UITestScenario <name>`. Never compiled into Release; never touches Photos.
    /// State persists in a separate fixture store; `-UITestResetState` starts it fresh.
    @MainActor
    enum UITestFixture {
        enum Scenario: String {
            /// Undetermined; Continue grants full access.
            case grantFull
            /// Undetermined; Continue grants limited access.
            case grantLimited
            /// Undetermined; Continue is denied.
            case grantDenied
            case denied
            case restricted
            case unknown
            /// Full access, 240 synthetic photos. Dates descend by day; every tenth pair shares a date and
            /// every twenty-fifth photo has no date (S02-A03). Every sixth photo has no size estimate (S05-A02).
            case full
            /// Limited access; Manage Selection shrinks the selection to 3 items.
            case limited
            case empty
            case emptyLimited
            /// Every thumbnail is cloud-only.
            case allUnavailable
            /// Every fifth item is cloud-only and every seventh fails.
            case mixed
            /// Like `full`, but Photos rejects every favorite change (S03-A02 rejection).
            case rejectFavorite
            /// Like `full`, with only three photos, to reach the end of review (S03-A05).
            case few
            /// Like `full`, but the system deletion confirmation is always cancelled (S04-A04).
            case cancelDeletion
            /// Like `full`, but the local store reports a failed migration until Try Again (S03 storage).
            case migrationFailed
            /// Like `full`, with 10,000 synthetic photos for the UI performance scenario (S06-A03).
            case large
        }

        static func makeRoot(arguments: [String]) -> AppRoot? {
            guard let flag = arguments.firstIndex(of: "-UITestScenario"), flag + 1 < arguments.count,
                let scenario = Scenario(rawValue: arguments[flag + 1])
            else { return nil }
            let library = FixtureLibrary(scenario: scenario)
            let authorizer = FixtureAuthorizer(scenario: scenario)
            let base =
                FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let directory = base.appendingPathComponent("UITestLocalStore", isDirectory: true)
            if arguments.contains("-UITestResetState") {
                try? FileManager.default.removeItem(at: directory)
            }
            let store: CoreDataLocalStore
            let health: LocalStoreHealth
            if scenario == .migrationFailed {
                // A real S02 (version 1) store whose migration check fails until Try Again.
                try? FileManager.default.removeItem(at: directory)
                FixtureStoreHealth.seedVersion1Store(in: directory)
                store = CoreDataLocalStore(directory: directory) { _, _ in false }
                health = FixtureStoreHealth(store: store)
            } else {
                store = CoreDataLocalStore(directory: directory)
                health = store
            }
            // The first-use hints would cover every viewer test; only `-UITestGestureGuide` keeps them (S07-A14).
            if !arguments.contains("-UITestGestureGuide"), store.status == .loaded {
                store.saveGuide(GuideDismissals(guide: true, tapHint: true))
                store.flushWrites()
            }
            // English is the app default (S07-A60); a Ukrainian test run stands for a user who chose Ukrainian.
            if let flag = arguments.firstIndex(of: "-AppleLanguages"), flag + 1 < arguments.count,
                arguments[flag + 1].contains("uk"), store.status == .loaded, store.readLanguage() == nil
            {
                store.saveLanguageCode(AppLanguage.ukrainian.rawValue)
                store.flushWrites()
            }
            let root = AppComposition.makeRoot(
                authorizer: authorizer, source: library, loader: library, system: FixtureSystem(library: library),
                state: store, mutator: library, reviews: store, queue: store, deletion: library, health: health,
                feedback: SystemActionFeedback(), appearance: store, guides: store, estimator: library,
                resetter: store, languages: store)
            // `-UITestQueueCount N` queues the first N synthetic photos after the cold-start clear, for the
            // header layout check with a three-digit queue (S07-A36).
            if let flag = arguments.firstIndex(of: "-UITestQueueCount"), flag + 1 < arguments.count,
                let count = Int(arguments[flag + 1]), count > 0
            {
                for number in 0..<count {
                    try? store.addPending(
                        AssetID(rawValue: "fixture-\(number)"), previousReview: false, at: Date(timeIntervalSince1970: 1))
                }
                root.actions.reloadFromStore()
            }
            return root
        }
    }

    @MainActor
    final class FixtureAuthorizer: PhotoAuthorizing {
        private var status: PhotoAuthorization
        private let grant: PhotoAuthorization

        init(scenario: UITestFixture.Scenario) {
            switch scenario {
            case .grantFull: (status, grant) = (.notDetermined, .authorized)
            case .grantLimited: (status, grant) = (.notDetermined, .limited)
            case .grantDenied: (status, grant) = (.notDetermined, .denied)
            case .denied: (status, grant) = (.denied, .denied)
            case .restricted: (status, grant) = (.restricted, .restricted)
            case .unknown: (status, grant) = (.unknown(rawValue: 99), .unknown(rawValue: 99))
            case .limited, .emptyLimited: (status, grant) = (.limited, .limited)
            case .full, .empty, .allUnavailable, .mixed, .rejectFavorite, .few, .cancelDeletion, .migrationFailed,
                .large:
                (status, grant) = (.authorized, .authorized)
            }
        }

        func currentStatus() -> PhotoAuthorization { status }

        func requestReadWrite() async -> PhotoAuthorization {
            status = grant
            return grant
        }
    }

    @MainActor
    final class FixtureLibrary: AssetSource, RenditionLoader, FavoriteMutator, DeletionPerformer, StorageEstimating {
        private let scenario: UITestFixture.Scenario
        private var entries: [AssetEntry]
        private var order: DisplayOrder = .fallback
        private var scope: LibraryScope = .all
        private var presentation = GalleryPresentation()
        private var sink: (@Sendable (LibrarySnapshot) -> Void)?
        private var generation = 0
        /// Synthetic favorite flags; the photo numbered 2 starts as a favorite.
        private var favorites: Set<AssetID> = [AssetID(rawValue: "fixture-2")]

        init(scenario: UITestFixture.Scenario) {
            self.scenario = scenario
            let count: Int
            switch scenario {
            case .empty, .emptyLimited: count = 0
            case .allUnavailable: count = 6
            case .limited, .grantLimited: count = 12
            case .few: count = 3
            case .large: count = 10_000
            default: count = 240
            }
            entries = (0..<count).map { Self.entry($0) }
        }

        /// A fixed, synthetic date: noon UTC on 2026-11-30 minus `number` days. Every eighth photo
        /// (numbers 7, 15, …) is a screenshot (S07-A33).
        static func entry(_ number: Int) -> AssetEntry {
            let id = AssetID(rawValue: "fixture-\(number)")
            let screenshot = isScreenshot(number)
            if number % 25 == 24 { return AssetEntry(id: id, date: nil, isScreenshot: screenshot) }
            let day = number % 10 == 3 ? number - 1 : number
            let base = Date(timeIntervalSince1970: 1_796_040_000)
            return AssetEntry(
                id: id, date: base.addingTimeInterval(-Double(day) * 86_400), isScreenshot: screenshot)
        }

        static func isScreenshot(_ number: Int) -> Bool { number % 8 == 7 }

        /// Synthetic similarity prints (S07-A35): three clusters of different sizes by `(number / 8) % 6`
        /// (0–2, 3–4, 5), and screenshot 23 not comparable. Different clusters are √2 apart.
        static func print(_ number: Int) -> SimilarityPrint? {
            guard number != 23 else { return nil }
            let cluster: Int
            switch (number / 8) % 6 {
            case 0, 1, 2: cluster = 0
            case 3, 4: cluster = 1
            default: cluster = 2
            }
            return SimilarityPrint((0..<3).map { $0 == cluster ? 1 : 0 })
        }

        func setPresentation(_ presentation: GalleryPresentation) {
            guard presentation != self.presentation else { return }
            self.presentation = presentation
            publish(invalidated: [])
        }

        func activate(order: DisplayOrder, scope: LibraryScope, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void) {
            self.sink = sink
            self.order = order
            self.scope = scope
            generation = 0
            publish(invalidated: [])
        }

        func setOrder(_ order: DisplayOrder) {
            guard order != self.order else { return }
            self.order = order
            publish(invalidated: [])
        }

        func setScope(_ scope: LibraryScope) {
            guard scope != self.scope else { return }
            self.scope = scope
            publish(invalidated: [])
        }

        func deactivate() { sink = nil }

        /// Synthetic primary still sizes: every sixth photo (numbers 5, 11, …) has none.
        static func estimate(_ id: AssetID) -> ByteEstimate {
            let number = Int(id.rawValue.split(separator: "-").last ?? "") ?? 0
            if number % 6 == 5 { return .unknown }
            return .known(Int64(600_000 + ((number * 7919) % 40) * 110_000))
        }

        /// Simulates the user narrowing a limited selection.
        func shrinkSelection() {
            let kept = Array(entries.prefix(3))
            let removed = Set(entries.dropFirst(3).map(\.id))
            entries = kept
            publish(invalidated: removed)
        }

        private func publish(invalidated: Set<AssetID>?) {
            generation += 1
            var sizes: [AssetID: ByteEstimate] = [:]
            if order.usesSizes {
                for entry in LibraryArrangement.scoped(entries, scope: scope) { sizes[entry.id] = Self.estimate(entry.id) }
            }
            // The Favorite flag is read with each snapshot, as PhotoKit does (S07-A11).
            let flagged = entries.map { entry -> AssetEntry in
                var entry = entry
                entry.isFavorite = favorites.contains(entry.id)
                return entry
            }
            var prints: [AssetID: SimilarityPrint?] = [:]
            for entry in entries where entry.isScreenshot {
                prints[entry.id] = .some(Self.print(Int(entry.id.rawValue.dropFirst("fixture-".count)) ?? 0))
            }
            let presented = PresentedLibrary.arrange(
                flagged, order: order, scope: scope, sizes: sizes, presentation: presentation, prints: prints)
            let arranged = presented.entries
            var snapshot = LibrarySnapshot(
                generation: generation, assets: OrderedAssetList(arranged), invalidated: invalidated, order: order)
            snapshot.scope = scope
            snapshot.presentation = presentation
            snapshot.groups = presented.groups
            snapshot.availableCount = entries.count
            snapshot.sizes = sizes
            sink?(snapshot)
        }

        func creationDates(_ ids: [AssetID]) async -> [AssetID: Date] {
            var dates: [AssetID: Date] = [:]
            for entry in entries where ids.contains(entry.id) {
                if let date = entry.date { dates[entry.id] = date }
            }
            return dates
        }

        func byteEstimates(_ ids: [AssetID]) async -> [AssetID: Int64] {
            var known: [AssetID: Int64] = [:]
            for id in ids where entries.contains(where: { $0.id == id }) {
                if let bytes = Self.estimate(id).bytes { known[id] = bytes }
            }
            return known
        }

        func requestThumbnail(
            _ token: RequestToken, for id: AssetID, size: PixelSize,
            deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
        ) {
            let number = Int(id.rawValue.split(separator: "-").last ?? "") ?? 0
            let outcome: RenditionOutcome
            if scenario == .allUnavailable || (scenario == .mixed && number % 5 == 4) {
                outcome = .unavailable
            } else if scenario == .mixed && number % 7 == 6 {
                outcome = .failed
            } else {
                outcome = .image(DecodedImage(image: Self.swatch(number, size: size)), degraded: false)
            }
            DispatchQueue.main.async { deliver(token, outcome) }
        }

        func requestViewerImage(
            _ token: RequestToken, for id: AssetID, size: PixelSize,
            deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
        ) {
            let number = Int(id.rawValue.split(separator: "-").last ?? "") ?? 0
            let outcome: RenditionOutcome
            if scenario == .allUnavailable || (scenario == .mixed && number % 5 == 4) {
                outcome = .unavailable
            } else {
                outcome = .image(DecodedImage(image: Self.poster(number)), degraded: false)
            }
            DispatchQueue.main.async { deliver(token, outcome) }
        }

        func readFavorite(_ id: AssetID) async -> FavoriteReading {
            guard entries.contains(where: { $0.id == id }) else { return .missing }
            return .value(favorites.contains(id))
        }

        func setFavorite(_ id: AssetID, to value: Bool) async -> FavoriteWriting {
            guard entries.contains(where: { $0.id == id }) else { return .missing }
            if scenario == .rejectFavorite { return .rejected }
            if value { favorites.insert(id) } else { favorites.remove(id) }
            // As PhotoKit does: a favorite change reports the asset as changed (S07-A06 reproduction).
            publish(invalidated: [id])
            return .changed
        }

        /// Every tenth photo is read-only and every seventh is a Live Photo (S04-A03).
        func inspect(_ ids: [AssetID]) async -> [AssetID: DeletionCheck] {
            var checks: [AssetID: DeletionCheck] = [:]
            for id in ids {
                let number = Int(id.rawValue.split(separator: "-").last ?? "") ?? 0
                if !entries.contains(where: { $0.id == id }) {
                    checks[id] = .missing
                } else if number % 10 == 9 {
                    checks[id] = .readOnly
                } else {
                    checks[id] = .deletable(isLive: number % 7 == 5)
                }
            }
            return checks
        }

        /// Stands in for the system confirmation: `cancelDeletion` always cancels, otherwise the
        /// existing photos are removed from the synthetic library.
        func delete(_ ids: [AssetID]) async -> DeletionResult {
            if scenario == .cancelDeletion { return .cancelled }
            let removed = Set(ids).intersection(entries.map(\.id))
            guard !removed.isEmpty else { return .failed }
            entries.removeAll { removed.contains($0.id) }
            publish(invalidated: removed)
            return .deleted(removed)
        }

        func cancel(_ token: RequestToken) {}
        func updatePreheat(start: [AssetID], stop: [AssetID], size: PixelSize) {}
        func stopAllPreheating() {}

        /// A synthetic gradient swatch; no personal media.
        /// Synthetic storage samples (S07-A30): every eighth photo is a screenshot; sizes as `estimate`.
        func storageSamples(
            known: [AssetID: ByteEstimate], progress: @escaping @Sendable (Int, Int) -> Void
        ) async -> [StorageSample]? {
            let samples = entries.map { entry -> StorageSample in
                let number = Int(entry.id.rawValue.dropFirst("fixture-".count)) ?? 0
                return StorageSample(
                    id: entry.id, isScreenshot: Self.isScreenshot(number), size: known[entry.id] ?? Self.estimate(entry.id))
            }
            progress(samples.count, samples.count)
            return Task.isCancelled ? nil : samples
        }

        static func swatch(_ number: Int, size: PixelSize) -> UIImage {
            let side = CGFloat(max(8, min(size.width, 512)))
            return gradient(number, size: CGSize(width: side, height: side))
        }

        /// A 3:4 synthetic viewer image with the same number and colors.
        static func poster(_ number: Int) -> UIImage {
            gradient(number, size: CGSize(width: 900, height: 1200))
        }

        private static func gradient(_ number: Int, size: CGSize) -> UIImage {
            let side = min(size.width, size.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let hue = CGFloat((number * 37) % 360) / 360
                let colors = [
                    UIColor(hue: hue, saturation: 0.7, brightness: 0.95, alpha: 1).cgColor,
                    UIColor(hue: hue, saturation: 0.9, brightness: 0.45, alpha: 1).cgColor,
                ]
                if let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])
                {
                    context.cgContext.drawLinearGradient(
                        gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
                }
                let label = "\(number)" as NSString
                label.draw(
                    at: CGPoint(x: side * 0.1, y: side * 0.1),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: side * 0.3, weight: .bold), .foregroundColor: UIColor.white,
                    ])
            }
        }
    }

    /// The fixture store, whose first migration check fails; Try Again uses the real check.
    @MainActor
    final class FixtureStoreHealth: LocalStoreHealth {
        private let store: CoreDataLocalStore

        init(store: CoreDataLocalStore) { self.store = store }

        var condition: StoreCondition { store.condition }

        func retryOpen() -> StoreCondition {
            store.verifyMigration = { $0 == $1 }
            return store.retryOpen()
        }

        /// Writes a version 1 store with Oldest First saved, so a successful retry shows it carried over.
        static func seedVersion1Store(in directory: URL) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let container = NSPersistentContainer(name: "Seed", managedObjectModel: CoreDataLocalStore.modelVersion1)
            container.persistentStoreDescriptions = [
                NSPersistentStoreDescription(url: directory.appendingPathComponent(CoreDataLocalStore.fileName))
            ]
            var failed = false
            container.loadPersistentStores { _, error in failed = error != nil }
            guard !failed else { return }
            let context = container.viewContext
            NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
                .setValue(DisplayOrder.oldestFirst.rawValue, forKey: "sort")
            try? context.save()
            for loaded in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(loaded)
            }
        }
    }

    @MainActor
    final class FixtureSystem: SystemAccessActions {
        private let library: FixtureLibrary
        private(set) var settingsOpened = 0

        init(library: FixtureLibrary) { self.library = library }

        func openSettings() { settingsOpened += 1 }
        func presentLimitedLibraryPicker() { library.shrinkSelection() }
    }
#endif
