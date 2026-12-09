import CoreData
import Foundation

/// The versioned local SQLite store (docs/ARCHITECTURE.md): Preferences and Resume (S02), Review and
/// the intent journal, Operation and Item (S03), Pending and Totals (S04), the scope, byte estimates of
/// journaled deletions and size totals (S05). It holds identifiers, dates, flags, counts, byte
/// estimates and settings, including the background color (S07), only: no image data, EXIF or thumbnails. One private writer context
/// serializes every write. A store that fails to load is never reset: the app runs on defaults and
/// leaves the file untouched. An older store is migrated on a copy, verified and swapped in only on
/// success; a failed migration can be tried again without relaunching.
final class CoreDataLocalStore: @unchecked Sendable {
    enum Status: Equatable {
        case loaded
        /// The file exists but could not be opened. It is kept as it is.
        case unavailable
        /// An older store could not be migrated. The original is kept as it is; the next launch tries again.
        case migrationFailed
    }

    /// The current model version. Entities and attributes are listed so tests can prove no binary attribute exists.
    static let modelVersion = "9"
    static let directoryName = "LocalStore"
    static let fileName = "SwipeSwipe.sqlite"

    let directory: URL
    private(set) var status: Status = .unavailable
    private let container: NSPersistentContainer
    private var writer: NSManagedObjectContext?
    /// Compares rows before and after a migration; tests replace it to force a verification failure.
    var verifyMigration: ([String], [String]) -> Bool

    /// The default location: Application Support/LocalStore, excluded from backup.
    static func makeDefault() -> CoreDataLocalStore {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return CoreDataLocalStore(directory: base.appendingPathComponent(directoryName, isDirectory: true))
    }

    init(directory: URL, verifyMigration: @escaping ([String], [String]) -> Bool = { $0 == $1 }) {
        self.directory = directory
        self.verifyMigration = verifyMigration
        container = NSPersistentContainer(name: "SwipeSwipe", managedObjectModel: Self.model)
        let description = NSPersistentStoreDescription(url: directory.appendingPathComponent(Self.fileName))
        description.type = NSSQLiteStoreType
        description.shouldAddStoreAsynchronously = false
        description.shouldMigrateStoreAutomatically = false
        description.shouldInferMappingModelAutomatically = false
        container.persistentStoreDescriptions = [description]
        open()
    }

    /// Opens the store, migrating a copy first if it is older. Safe to call again after a failure.
    private func open() {
        guard writer == nil else { return }
        status = .unavailable
        do {
            try Self.prepareDirectory(directory)
        } catch {
            return
        }
        switch Self.prepareStore(
            at: directory.appendingPathComponent(Self.fileName), in: directory, verify: verifyMigration)
        {
        case .ready:
            break
        case .unreadable:
            return
        case .migrationFailed:
            status = .migrationFailed
            return
        }
        // A retry after a later step failed finds the store already added.
        if container.persistentStoreCoordinator.persistentStores.isEmpty {
            var failed = false
            container.loadPersistentStores { _, error in
                if error != nil { failed = true }
            }
            guard !failed else { return }
        }
        // Recheck after loading, so a migrated or replaced store directory is still excluded.
        guard (try? Self.excludeFromBackup(directory)) != nil else { return }
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        context.undoManager = nil
        writer = context
        status = .loaded
        compactJournal()
    }

    // MARK: Model

    static let model: NSManagedObjectModel = makeModel(version: 9)

    /// Version 1 (S02), kept exactly as shipped so its stores can be recognized and migrated.
    static let modelVersion1: NSManagedObjectModel = makeModel(version: 1)
    /// Version 2 (S03), kept exactly as shipped.
    static let modelVersion2: NSManagedObjectModel = makeModel(version: 2)
    /// Version 3 (S04), kept exactly as built.
    static let modelVersion3: NSManagedObjectModel = makeModel(version: 3)
    /// Version 4 (S05 and S06), kept exactly as built.
    static let modelVersion4: NSManagedObjectModel = makeModel(version: 4)
    /// Version 5 (S07 r1 to r4), kept exactly as built.
    static let modelVersion5: NSManagedObjectModel = makeModel(version: 5)
    /// Version 6 (S07 r5 to r7), kept exactly as built.
    static let modelVersion6: NSManagedObjectModel = makeModel(version: 6)
    /// Version 7 (S07 r8 to r10), kept exactly as built.
    static let modelVersion7: NSManagedObjectModel = makeModel(version: 7)
    /// Version 8 (S07 r11 to r14), kept exactly as built.
    static let modelVersion8: NSManagedObjectModel = makeModel(version: 8)

    /// Older versions this build migrates, newest first.
    static var olderModels: [NSManagedObjectModel] { [modelVersion8, modelVersion7, modelVersion6, modelVersion5, modelVersion4, modelVersion3, modelVersion2, modelVersion1] }

    private static func attribute(
        _ name: String, _ type: NSAttributeType, optional: Bool = true, defaultValue: Any? = nil
    ) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.attributeType = type
        attribute.isOptional = optional
        attribute.defaultValue = defaultValue
        return attribute
    }

    private static func entity(_ name: String, _ attributes: [NSAttributeDescription]) -> NSEntityDescription {
        let entity = NSEntityDescription()
        entity.name = name
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        entity.properties = attributes
        return entity
    }

    private static func makeModel(version: Int) -> NSManagedObjectModel {
        var preferenceAttributes = [attribute("sort", .stringAttributeType)]
        if version >= 3 {
            // After queueing: next (default since S07) or previous (S04-A01, P10). Unset means the default.
            preferenceAttributes.append(attribute("reviewDirection", .stringAttributeType))
        }
        if version >= 4 {
            // Latest N (S05-A01); nil means all photos.
            preferenceAttributes.append(attribute("scopeN", .integer64AttributeType))
        }
        if version >= 5 {
            // Background color as "RRGGBB" (S07-A01); nil means the default.
            preferenceAttributes.append(attribute("background", .stringAttributeType))
        }
        if version >= 6 {
            // First-use hints dismissed (S07-A14, S07-A15); nil means not dismissed.
            preferenceAttributes.append(attribute("guideDismissed", .booleanAttributeType))
            preferenceAttributes.append(attribute("tapHintDismissed", .booleanAttributeType))
        }
        if version >= 7 {
            // Text and accent colors as "RRGGBB" (S07-A27) and the swipe hint text (S07-A25); nil means
            // the default (today's colors; text shown).
            for role in ColorRole.allCases where role != .background {
                preferenceAttributes.append(attribute(colorAttribute(role), .stringAttributeType))
            }
            preferenceAttributes.append(attribute("swipeHintText", .booleanAttributeType))
        }
        if version >= 8 {
            // Media filter, grouping and group sort (S07-A34); nil means All Photos, Off, Largest Groups First.
            preferenceAttributes.append(attribute("mediaFilter", .stringAttributeType))
            preferenceAttributes.append(attribute("grouping", .stringAttributeType))
            preferenceAttributes.append(attribute("groupSort", .stringAttributeType))
        }
        if version >= 9 {
            // The app language (S07-A60): "en" or "uk"; nil means English until the user chooses.
            preferenceAttributes.append(attribute("language", .stringAttributeType))
        }
        let preferences = entity("Preferences", preferenceAttributes)
        let resume = entity("Resume", [attribute("assetID", .stringAttributeType)])
        var entities = [preferences, resume]
        if version >= 2 {
            // Existence means reviewed (S03-A01).
            let review = entity(
                "Review",
                [
                    attribute("assetID", .stringAttributeType, optional: false, defaultValue: ""),
                    attribute("reviewedAt", .dateAttributeType),
                ])
            review.uniquenessConstraints = [["assetID"]]
            // One journaled favorite change; Item holds its per-asset detail.
            let operation = entity(
                "Operation",
                [
                    attribute("uuid", .UUIDAttributeType, optional: false),
                    attribute("kind", .stringAttributeType, optional: false, defaultValue: ""),
                    attribute("status", .stringAttributeType, optional: false, defaultValue: ""),
                    attribute("createdAt", .dateAttributeType),
                ])
            operation.uniquenessConstraints = [["uuid"]]
            let operationID = attribute("operationID", .UUIDAttributeType, optional: false)
            var itemAttributes = [
                operationID,
                attribute("assetID", .stringAttributeType, optional: false, defaultValue: ""),
                attribute("priorFavorite", .booleanAttributeType),
                attribute("intendedFavorite", .booleanAttributeType),
            ]
            if version >= 4 {
                // The primary still estimate snapshotted when a deletion is journaled; nil is unknown (S05-A06).
                itemAttributes.append(attribute("byteEstimate", .integer64AttributeType))
            }
            let item = entity("Item", itemAttributes)
            item.uniquenessConstraints = [["operationID", "assetID"]]
            item.indexes = [
                NSFetchIndexDescription(
                    name: "byOperation", elements: [NSFetchIndexElementDescription(property: operationID, collationType: .binary)])
            ]
            entities += [review, operation, item]
        }
        if version >= 3 {
            // One durable pending deletion; existence means queued (S04).
            let pendingOperation = attribute("operationID", .UUIDAttributeType)
            let pending = entity(
                "Pending",
                [
                    attribute("assetID", .stringAttributeType, optional: false, defaultValue: ""),
                    attribute("previousReview", .booleanAttributeType, optional: false, defaultValue: false),
                    attribute("addedAt", .dateAttributeType),
                    pendingOperation,
                    attribute("interrupted", .booleanAttributeType, optional: false, defaultValue: false),
                ])
            pending.uniquenessConstraints = [["assetID"]]
            pending.indexes = [
                NSFetchIndexDescription(
                    name: "byOperation",
                    elements: [NSFetchIndexElementDescription(property: pendingOperation, collationType: .binary)])
            ]
            // A singleton: photos deleted through the app, credited once per confirmed operation. Not named
            // "deleted": that key resolves to NSManagedObject.isDeleted through key-value coding.
            var totalAttributes = [attribute("deletedCount", .integer64AttributeType, optional: false, defaultValue: 0)]
            if version >= 4 {
                // Known estimate sum and how many deletions it covers (S05-A06). Deletions recorded before
                // version 4 have no estimate, so they stay unknown: deletedCount - knownSizeCount.
                totalAttributes += [
                    attribute("knownBytes", .integer64AttributeType, optional: false, defaultValue: 0),
                    attribute("knownSizeCount", .integer64AttributeType, optional: false, defaultValue: 0),
                ]
            }
            let totals = entity("Totals", totalAttributes)
            entities += [pending, totals]
        }
        let model = NSManagedObjectModel()
        model.entities = entities
        model.versionIdentifiers = ["\(version)"]
        return model
    }

    // MARK: Opening and migration (docs/ARCHITECTURE.md)

    enum Preparation: Equatable {
        case ready
        case unreadable
        case migrationFailed
    }

    /// Leaves a current or missing store alone, migrates a known older store, and refuses anything else.
    static func prepareStore(
        at url: URL, in directory: URL, verify: ([String], [String]) -> Bool = { $0 == $1 }
    ) -> Preparation {
        guard FileManager.default.fileExists(atPath: url.path) else { return .ready }
        guard
            let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                ofType: NSSQLiteStoreType, at: url, options: nil)
        else { return .unreadable }
        if model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) { return .ready }
        guard
            let source = olderModels.first(where: {
                $0.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata)
            })
        else { return .unreadable }
        return migrate(at: url, in: directory, from: source, verify: verify) ? .ready : .migrationFailed
    }

    /// Name of the working directory inside the store directory, so it shares the backup exclusion.
    static let migrationDirectoryName = "Migration"

    /// Migrates a copy, verifies every row of every source entity, then swaps it in.
    /// On any failure the original store is untouched and the working copy is removed.
    /// `verify` compares the rows before and after; tests replace it to force a verification failure.
    static func migrate(
        at url: URL, in directory: URL, from source: NSManagedObjectModel,
        verify: ([String], [String]) -> Bool = { $0 == $1 }
    ) -> Bool {
        let work = directory.appendingPathComponent(migrationDirectoryName, isDirectory: true)
        let manager = FileManager.default
        try? manager.removeItem(at: work)
        defer { try? manager.removeItem(at: work) }
        do {
            try manager.createDirectory(at: work, withIntermediateDirectories: true)
            let copy = work.appendingPathComponent(fileName)
            let mapping = try NSMappingModel.inferredMappingModel(forSourceModel: source, destinationModel: model)
            let migration = NSMigrationManager(sourceModel: source, destinationModel: model)
            try migration.migrateStore(
                from: url, sourceType: NSSQLiteStoreType, options: [NSReadOnlyPersistentStoreOption: true],
                with: mapping, toDestinationURL: copy, destinationType: NSSQLiteStoreType, destinationOptions: nil)
            let before = try rows(at: url, model: source, shape: source)
            let after = try rows(at: copy, model: model, shape: source)
            guard verify(before, after) else { return false }
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
            try coordinator.replacePersistentStore(
                at: url, destinationOptions: nil, withPersistentStoreFrom: copy, sourceOptions: nil,
                ofType: NSSQLiteStoreType)
            return true
        } catch {
            return false
        }
    }

    /// Every row of the entities and attributes in `shape`, as "entity|key=value|…", read only with
    /// `model`, for migration verification.
    static func rows(at url: URL, model: NSManagedObjectModel, shape: NSManagedObjectModel) throws -> [String] {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let store = try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: url,
            options: [NSReadOnlyPersistentStoreOption: true])
        defer { try? coordinator.remove(store) }
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return try context.performAndWait {
            var rows: [String] = []
            for entity in shape.entities {
                guard let name = entity.name else { continue }
                let keys = entity.attributesByName.keys.sorted()
                let objects = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name))
                rows += objects.map { object in
                    let fields = keys.map { key -> String in
                        let value = object.value(forKey: key).map { String(describing: $0) } ?? "<nil>"
                        return "\(key)=\(value)"
                    }
                    return ([name] + fields).joined(separator: "|")
                }
            }
            return rows.sorted()
        }
    }

    // MARK: Backup exclusion (docs/OFFLINE-PRIVACY.md)

    private static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try excludeFromBackup(directory)
    }

    /// Excludes the whole directory, so SQLite sidecars (-wal, -shm) are excluded with the store.
    static func excludeFromBackup(_ directory: URL) throws {
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    static func isExcludedFromBackup(_ directory: URL) -> Bool {
        (try? directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true
    }

    // MARK: Reads and writes

    func readState() -> LocalState {
        guard let writer else { return LocalState() }
        var state = LocalState()
        writer.performAndWait {
            let preferences = Self.singleton("Preferences", in: writer)
            state.sort = DisplayOrder(stored: preferences?.value(forKey: "sort") as? String)
            state.scope = LibraryScope(storedN: preferences?.value(forKey: "scopeN") as? Int64)
            state.presentation = GalleryPresentation(
                media: MediaFilter(stored: preferences?.value(forKey: "mediaFilter") as? String),
                grouping: Grouping(stored: preferences?.value(forKey: "grouping") as? String),
                groupOrder: GroupOrder(stored: preferences?.value(forKey: "groupSort") as? String))
            if let raw = Self.singleton("Resume", in: writer)?.value(forKey: "assetID") as? String, !raw.isEmpty {
                state.resumeID = AssetID(rawValue: raw)
            }
        }
        return state
    }

    func saveSort(_ order: DisplayOrder) {
        write { context in
            Self.singletonForWriting("Preferences", in: context).setValue(order.rawValue, forKey: "sort")
        }
    }

    /// Media filter, grouping and group sort (S07-A34), each under its own attribute.
    func savePresentation(_ presentation: GalleryPresentation) {
        write { context in
            let preferences = Self.singletonForWriting("Preferences", in: context)
            preferences.setValue(presentation.media.rawValue, forKey: "mediaFilter")
            preferences.setValue(presentation.grouping.rawValue, forKey: "grouping")
            preferences.setValue(presentation.groupOrder.rawValue, forKey: "groupSort")
        }
    }

    func saveScope(_ scope: LibraryScope) {
        write { context in
            Self.singletonForWriting("Preferences", in: context).setValue(scope.storedN, forKey: "scopeN")
        }
    }

    /// The Preferences attribute of each color (S07-A01 background, S07-A27 the others).
    static func colorAttribute(_ role: ColorRole) -> String {
        switch role {
        case .background: return "background"
        case .text: return "textColor"
        case .favorite: return "favoriteColor"
        case .delete: return "deleteColor"
        case .skip: return "skipColor"
        }
    }

    /// The saved background as "RRGGBB", or `nil` when none was chosen (S07-A01).
    func readBackground() -> String? { readColor(.background) }
    func saveBackgroundHex(_ hex: String) { saveColorHex(hex, for: .background) }

    /// A saved color as "RRGGBB", or `nil` when none was chosen.
    func readColor(_ role: ColorRole) -> String? {
        readPreference(Self.colorAttribute(role)) as? String
    }

    func saveColorHex(_ hex: String, for role: ColorRole) {
        write { context in
            Self.singletonForWriting("Preferences", in: context).setValue(hex, forKey: Self.colorAttribute(role))
        }
    }

    /// The saved swipe hint text choice (S07-A25), or `nil` when none was made.
    func readSwipeHintText() -> Bool? { readPreference("swipeHintText") as? Bool }

    func saveSwipeHintTextChoice(_ shown: Bool) {
        write { context in
            Self.singletonForWriting("Preferences", in: context).setValue(shown, forKey: "swipeHintText")
        }
    }

    /// The chosen app language code (S07-A60), or `nil` when none was chosen.
    func readLanguage() -> String? { readPreference("language") as? String }

    func saveLanguageCode(_ code: String) {
        write { context in
            Self.singletonForWriting("Preferences", in: context).setValue(code, forKey: "language")
        }
    }

    private func readPreference(_ key: String) -> Any? {
        guard let writer else { return nil }
        return writer.performAndWait {
            Self.singleton("Preferences", in: writer)?.value(forKey: key)
        }
    }

    /// The saved first-use hint dismissals (S07-A14, S07-A15); both false when nothing was saved.
    func readGuideDismissals() -> GuideDismissals {
        guard let writer else { return GuideDismissals() }
        return writer.performAndWait {
            let preferences = Self.singleton("Preferences", in: writer)
            return GuideDismissals(
                guide: (preferences?.value(forKey: "guideDismissed") as? Bool) ?? false,
                tapHint: (preferences?.value(forKey: "tapHintDismissed") as? Bool) ?? false)
        }
    }

    func saveGuide(_ dismissals: GuideDismissals) {
        write { context in
            let preferences = Self.singletonForWriting("Preferences", in: context)
            preferences.setValue(dismissals.guide, forKey: "guideDismissed")
            preferences.setValue(dismissals.tapHint, forKey: "tapHintDismissed")
        }
    }

    func saveResume(_ id: AssetID?) {
        write { context in
            Self.singletonForWriting("Resume", in: context).setValue(id?.rawValue, forKey: "assetID")
        }
    }

    // MARK: Review and favorite journal (S03). Saved before returning.

    func reviewedIDs() -> Set<AssetID> {
        guard let writer else { return [] }
        return writer.performAndWait {
            let request = NSFetchRequest<NSDictionary>(entityName: "Review")
            request.resultType = .dictionaryResultType
            request.propertiesToFetch = ["assetID"]
            let rows = (try? writer.fetch(request)) ?? []
            return Set(rows.compactMap { ($0["assetID"] as? String).map(AssetID.init(rawValue:)) })
        }
    }

    func setReviewed(_ id: AssetID, at date: Date) throws {
        try writeAndWait { context in
            Self.markReviewed(id, at: date, in: context)
        }
    }

    func recordIntent(_ intent: FavoriteIntent, at date: Date) throws {
        try writeAndWait { context in
            let operation = NSEntityDescription.insertNewObject(forEntityName: "Operation", into: context)
            operation.setValue(intent.operationID, forKey: "uuid")
            operation.setValue(intent.kind.rawValue, forKey: "kind")
            operation.setValue(Self.pendingStatus, forKey: "status")
            operation.setValue(date, forKey: "createdAt")
            let item = NSEntityDescription.insertNewObject(forEntityName: "Item", into: context)
            item.setValue(intent.operationID, forKey: "operationID")
            item.setValue(intent.assetID.rawValue, forKey: "assetID")
            item.setValue(intent.priorFavorite, forKey: "priorFavorite")
            item.setValue(intent.intendedFavorite, forKey: "intendedFavorite")
        }
    }

    /// Saves the journal outcome and the review change in one save.
    func finishIntent(_ operationID: UUID, outcome: IntentOutcome, review: ReviewChange?, at date: Date) throws {
        try writeAndWait { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "Operation")
            request.predicate = NSPredicate(format: "uuid == %@", operationID as CVarArg)
            request.fetchLimit = 1
            guard let operation = try context.fetch(request).first else { throw LocalStoreUnavailable() }
            operation.setValue(outcome.rawValue, forKey: "status")
            switch review {
            case let .mark(id)?:
                Self.markReviewed(id, at: date, in: context)
            case let .clear(id)?:
                try Self.reviews(of: id, in: context).forEach(context.delete)
            case nil:
                break
            }
        }
    }

    /// Journal states as stored: pending until Photos answers.
    static let pendingStatus = "pending"
    static let interruptedStatus = "interrupted"

    /// The journal entries as (kind, status, assetID, prior, intended), for tests and diagnostics.
    func journal() -> [(kind: String, status: String, assetID: String, prior: Bool, intended: Bool)] {
        guard let writer else { return [] }
        return writer.performAndWait {
            let operations = (try? writer.fetch(NSFetchRequest<NSManagedObject>(entityName: "Operation"))) ?? []
            let items = (try? writer.fetch(NSFetchRequest<NSManagedObject>(entityName: "Item"))) ?? []
            return operations.compactMap { operation in
                guard let uuid = operation.value(forKey: "uuid") as? UUID,
                    let item = items.first(where: { ($0.value(forKey: "operationID") as? UUID) == uuid })
                else { return nil }
                return (
                    operation.value(forKey: "kind") as? String ?? "", operation.value(forKey: "status") as? String ?? "",
                    item.value(forKey: "assetID") as? String ?? "", item.value(forKey: "priorFavorite") as? Bool ?? false,
                    item.value(forKey: "intendedFavorite") as? Bool ?? false
                )
            }
        }
    }

    /// At open no earlier Photos answer can still arrive: finished entries are removed, and pending ones
    /// become interrupted tombstones until the next open. Favorite is idempotent, so the user simply acts
    /// again. A pending deletion's rows go back to the queue marked interrupted: its result is unknown,
    /// nothing is credited, and nothing is repeated automatically (S04-A05).
    private func compactJournal() {
        try? writeAndWait { context in
            let operations = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Operation"))
            var finished: Set<UUID> = []
            var interrupted: Set<UUID> = []
            for operation in operations {
                if operation.value(forKey: "status") as? String == Self.pendingStatus {
                    operation.setValue(Self.interruptedStatus, forKey: "status")
                    if let uuid = operation.value(forKey: "uuid") as? UUID { interrupted.insert(uuid) }
                } else {
                    if let uuid = operation.value(forKey: "uuid") as? UUID { finished.insert(uuid) }
                    context.delete(operation)
                }
            }
            let pending = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Pending"))
            for row in pending {
                guard let operationID = row.value(forKey: "operationID") as? UUID else { continue }
                // A link to anything but a pending operation is stale: release the row.
                if interrupted.contains(operationID) { row.setValue(true, forKey: "interrupted") }
                row.setValue(nil, forKey: "operationID")
            }
            guard !finished.isEmpty else { return }
            let items = NSFetchRequest<NSManagedObject>(entityName: "Item")
            items.predicate = NSPredicate(format: "operationID IN %@", Array(finished))
            try context.fetch(items).forEach(context.delete)
        }
    }

    // MARK: Pending deletion queue, deletion journal and totals (S04). Saved before returning.

    static let deleteKind = "delete"

    func pendingEntries() -> [PendingEntry] {
        guard let writer else { return [] }
        return writer.performAndWait {
            let request = NSFetchRequest<NSManagedObject>(entityName: "Pending")
            request.sortDescriptors = [NSSortDescriptor(key: "addedAt", ascending: true)]
            let rows = (try? writer.fetch(request)) ?? []
            return rows.compactMap { row in
                guard let raw = row.value(forKey: "assetID") as? String, !raw.isEmpty else { return nil }
                return PendingEntry(
                    assetID: AssetID(rawValue: raw),
                    previousReview: row.value(forKey: "previousReview") as? Bool ?? false,
                    addedAt: row.value(forKey: "addedAt") as? Date ?? .distantPast,
                    operationID: row.value(forKey: "operationID") as? UUID,
                    interrupted: row.value(forKey: "interrupted") as? Bool ?? false)
            }
        }
    }

    func addPending(_ id: AssetID, previousReview: Bool, at date: Date) throws {
        try writeAndWait { context in
            guard try Self.pendingRows(of: [id], in: context).isEmpty else { return }
            let row = NSEntityDescription.insertNewObject(forEntityName: "Pending", into: context)
            row.setValue(id.rawValue, forKey: "assetID")
            row.setValue(previousReview, forKey: "previousReview")
            row.setValue(date, forKey: "addedAt")
            Self.markReviewed(id, at: date, in: context)
        }
    }

    @discardableResult
    func removePending(_ id: AssetID) throws -> Bool? {
        var restored: Bool?
        try writeAndWait { context in
            guard let row = try Self.pendingRows(of: [id], in: context).first else { return }
            // A row in a deletion that Photos is answering cannot leave the queue.
            guard row.value(forKey: "operationID") == nil else { throw LocalStoreUnavailable() }
            let previous = row.value(forKey: "previousReview") as? Bool ?? false
            context.delete(row)
            if !previous { try Self.reviews(of: id, in: context).forEach(context.delete) }
            restored = previous
        }
        return restored
    }

    @discardableResult
    func clearAbandonedPending() throws -> Int {
        var cleared = 0
        try writeAndWait { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "Pending")
            request.predicate = NSPredicate(format: "operationID == nil AND interrupted == NO")
            for row in try context.fetch(request) {
                if let raw = row.value(forKey: "assetID") as? String,
                    !(row.value(forKey: "previousReview") as? Bool ?? false)
                {
                    try Self.reviews(of: AssetID(rawValue: raw), in: context).forEach(context.delete)
                }
                context.delete(row)
                cleared += 1
            }
        }
        return cleared
    }

    func recordDeletion(_ operationID: UUID, ids: [AssetID], at date: Date) throws {
        try recordDeletion(operationID, ids: ids, estimates: [:], at: date)
    }

    func recordDeletion(_ operationID: UUID, ids: [AssetID], estimates: [AssetID: Int64], at date: Date) throws {
        try writeAndWait { context in
            let rows = try Self.pendingRows(of: ids, in: context)
            guard rows.count == Set(ids).count, rows.allSatisfy({ $0.value(forKey: "operationID") == nil }) else {
                throw LocalStoreUnavailable()
            }
            let operation = NSEntityDescription.insertNewObject(forEntityName: "Operation", into: context)
            operation.setValue(operationID, forKey: "uuid")
            operation.setValue(Self.deleteKind, forKey: "kind")
            operation.setValue(Self.pendingStatus, forKey: "status")
            operation.setValue(date, forKey: "createdAt")
            for id in Set(ids) {
                let item = NSEntityDescription.insertNewObject(forEntityName: "Item", into: context)
                item.setValue(operationID, forKey: "operationID")
                item.setValue(id.rawValue, forKey: "assetID")
                if let estimate = estimates[id], estimate >= 0 { item.setValue(estimate, forKey: "byteEstimate") }
            }
            for row in rows {
                row.setValue(operationID, forKey: "operationID")
                row.setValue(false, forKey: "interrupted")
            }
        }
    }

    @discardableResult
    func finishDeletion(_ operationID: UUID, outcome: DeletionOutcome, at date: Date) throws -> Int {
        var credited = 0
        try writeAndWait { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "Operation")
            request.predicate = NSPredicate(format: "uuid == %@", operationID as CVarArg)
            request.fetchLimit = 1
            guard let operation = try context.fetch(request).first else { throw LocalStoreUnavailable() }
            // Already finished: a repeated completion changes nothing and credits nothing.
            guard operation.value(forKey: "status") as? String == Self.pendingStatus else { return }
            let items = NSFetchRequest<NSManagedObject>(entityName: "Item")
            items.predicate = NSPredicate(format: "operationID == %@", operationID as CVarArg)
            var estimates: [AssetID: Int64] = [:]
            var journaled: Set<AssetID> = []
            for item in try context.fetch(items) {
                guard let raw = item.value(forKey: "assetID") as? String else { continue }
                let id = AssetID(rawValue: raw)
                journaled.insert(id)
                if let estimate = item.value(forKey: "byteEstimate") as? Int64 { estimates[id] = estimate }
            }
            let linked = NSFetchRequest<NSManagedObject>(entityName: "Pending")
            linked.predicate = NSPredicate(format: "operationID == %@", operationID as CVarArg)
            let rows = try context.fetch(linked)
            switch outcome {
            case let .deleted(ids):
                // Only journaled IDs Photos confirmed are credited; the rest go back to the queue.
                let confirmed = ids.intersection(journaled)
                for row in rows {
                    let id = AssetID(rawValue: row.value(forKey: "assetID") as? String ?? "")
                    if confirmed.contains(id) {
                        context.delete(row)
                        try Self.reviews(of: id, in: context).forEach(context.delete)
                    } else {
                        row.setValue(nil, forKey: "operationID")
                    }
                }
                let totals = Self.singletonForWriting("Totals", in: context)
                let previous = (totals.value(forKey: "deletedCount") as? Int64) ?? 0
                totals.setValue(previous + Int64(confirmed.count), forKey: "deletedCount")
                // Only snapshotted estimates of credited photos; unknown ones stay unknown (S05-A06).
                let known = confirmed.compactMap { estimates[$0] }
                let bytes = (totals.value(forKey: "knownBytes") as? Int64) ?? 0
                let sized = (totals.value(forKey: "knownSizeCount") as? Int64) ?? 0
                totals.setValue(bytes + known.reduce(0, +), forKey: "knownBytes")
                totals.setValue(sized + Int64(known.count), forKey: "knownSizeCount")
                operation.setValue(IntentOutcome.succeeded.rawValue, forKey: "status")
                credited = confirmed.count
            case .released:
                rows.forEach { $0.setValue(nil, forKey: "operationID") }
                operation.setValue(IntentOutcome.failed.rawValue, forKey: "status")
            }
        }
        return credited
    }

    func deletedTotal() -> Int { deletionTotals().deletedCount }

    func deletionTotals() -> DeletionTotals {
        guard let writer else { return DeletionTotals() }
        return writer.performAndWait {
            let totals = Self.singleton("Totals", in: writer)
            func count(_ key: String) -> Int64 { (totals?.value(forKey: key) as? Int64) ?? 0 }
            return DeletionTotals(
                deletedCount: Int(clamping: count("deletedCount")), knownBytes: count("knownBytes"),
                knownSizeCount: Int(clamping: count("knownSizeCount")))
        }
    }

    func advanceDirection() -> AdvanceDirection {
        guard let writer else { return .fallback }
        return writer.performAndWait {
            AdvanceDirection(stored: Self.singleton("Preferences", in: writer)?.value(forKey: "reviewDirection") as? String)
        }
    }

    func saveAdvanceDirection(_ direction: AdvanceDirection) throws {
        try writeAndWait { context in
            Self.singletonForWriting("Preferences", in: context).setValue(direction.rawValue, forKey: "reviewDirection")
        }
    }

    private static func pendingRows(of ids: [AssetID], in context: NSManagedObjectContext) throws -> [NSManagedObject] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "Pending")
        request.predicate = NSPredicate(format: "assetID IN %@", ids.map(\.rawValue))
        return try context.fetch(request)
    }

    private static func reviews(of id: AssetID, in context: NSManagedObjectContext) throws -> [NSManagedObject] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "Review")
        request.predicate = NSPredicate(format: "assetID == %@", id.rawValue)
        return try context.fetch(request)
    }

    private static func markReviewed(_ id: AssetID, at date: Date, in context: NSManagedObjectContext) {
        let review =
            (try? reviews(of: id, in: context).first)
            ?? NSEntityDescription.insertNewObject(forEntityName: "Review", into: context)
        review.setValue(id.rawValue, forKey: "assetID")
        review.setValue(date, forKey: "reviewedAt")
    }

    /// Every entity Reset App Data clears (S07-A31). Each reader returns its default without them.
    static let resettableEntities = ["Preferences", "Resume", "Review", "Operation", "Item", "Pending", "Totals"]

    /// Reset App Data (S07-A31): deletes every app-owned row in one save. A failed save rolls back and
    /// changes nothing. Photos is never touched here.
    func resetAppData() throws {
        try writeAndWait { context in
            for name in Self.resettableEntities {
                for object in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: name)) {
                    context.delete(object)
                }
            }
        }
    }

    /// A synchronous write: returns after the save, or throws and rolls back.
    private func writeAndWait(_ change: (NSManagedObjectContext) throws -> Void) throws {
        guard let writer else { throw LocalStoreUnavailable() }
        try writer.performAndWait {
            do {
                try change(writer)
                if writer.hasChanges { try writer.save() }
            } catch {
                writer.rollback()
                throw error
            }
        }
    }

    /// Waits for every queued write.
    func flushWrites() {
        writer?.performAndWait {}
    }

    private func write(_ change: @escaping (NSManagedObjectContext) -> Void) {
        guard let writer else { return }
        writer.perform {
            change(writer)
            if writer.hasChanges {
                do {
                    try writer.save()
                } catch {
                    writer.rollback()
                }
            }
        }
    }

    private static func singleton(_ entity: String, in context: NSManagedObjectContext) -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    private static func singletonForWriting(_ entity: String, in context: NSManagedObjectContext) -> NSManagedObject {
        if let existing = singleton(entity, in: context) { return existing }
        return NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
    }
}

extension CoreDataLocalStore: LocalStateStore {}
extension CoreDataLocalStore: ReviewStore {}
extension CoreDataLocalStore: QueueStore {}
extension CoreDataLocalStore: AppDataResetting {}

extension CoreDataLocalStore: AppearanceStoring {
    func loadColor(_ role: ColorRole) -> String? { readColor(role) }
    func saveColor(_ hex: String, for role: ColorRole) { saveColorHex(hex, for: role) }
    func loadSwipeHintText() -> Bool? { readSwipeHintText() }
    func saveSwipeHintText(_ shown: Bool) { saveSwipeHintTextChoice(shown) }
}

extension CoreDataLocalStore: LanguageStoring {
    func loadLanguage() -> String? { readLanguage() }
    func saveLanguage(_ code: String) { saveLanguageCode(code) }
}

extension CoreDataLocalStore: GuideStoring {
    func loadGuideDismissals() -> GuideDismissals { readGuideDismissals() }
    func saveGuideDismissals(_ dismissals: GuideDismissals) { saveGuide(dismissals) }
}

extension CoreDataLocalStore: LocalStoreHealth {
    var condition: StoreCondition {
        switch status {
        case .loaded: return .ready
        case .unavailable: return .unreadable
        case .migrationFailed: return .migrationFailed
        }
    }

    func retryOpen() -> StoreCondition {
        open()
        return condition
    }
}

extension CoreDataLocalStore {
    // The main-actor port, implemented with the nonisolated members above.
    func load() -> LocalState { readState() }
    func save(sort: DisplayOrder) { saveSort(sort) }
    func save(resumeID: AssetID?) { saveResume(resumeID) }
    func save(scope: LibraryScope) { saveScope(scope) }
    func save(presentation: GalleryPresentation) { savePresentation(presentation) }
    func flush() { flushWrites() }
}
