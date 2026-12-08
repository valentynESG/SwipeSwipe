import CoreData
import XCTest

@testable import SwipeSwipe

/// Unit cases for S07 r11: Filters and Sort (S07-A32), the arrangement order and group sorting (S07-A33),
/// independent remembered choices (S07-A34) and similarity grouping (S07-A35). Synthetic identifiers,
/// dates and vectors; an isolated temporary store; Photos and Vision are never reached.
@MainActor
final class PresentationUnitTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_796_040_000)

    private func entry(_ name: String, minutes: Double?, screenshot: Bool = true) -> AssetEntry {
        AssetEntry(
            id: AssetID(rawValue: name), date: minutes.map { base.addingTimeInterval($0 * 60) },
            isScreenshot: screenshot)
    }

    private func print(_ values: [Float]) -> SimilarityPrint? { SimilarityPrint(values) }

    private func names(_ entries: [AssetEntry]) -> [String] { entries.map(\.id.rawValue) }

    private func groupNames(_ presented: PresentedLibrary) -> [[String]] {
        (presented.groups ?? []).map { group in group.range.map { presented.entries[$0].id.rawValue } }
    }

    // MARK: S07-A33 Order of operations and sessions

    func testUnitS07A33_latestNThenMediaFilterThenGroupingThenSort() {
        let entries = [
            entry("photo-new", minutes: 100, screenshot: false),
            entry("shot-a", minutes: 99),
            entry("shot-b", minutes: 95),
            entry("photo-mid", minutes: 50, screenshot: false),
            entry("shot-old", minutes: 0),
        ]
        var presentation = GalleryPresentation(media: .screenshots, grouping: .off)
        let flat = PresentedLibrary.arrange(
            entries, order: .oldestFirst, scope: .latest(4), sizes: [:], presentation: presentation, prints: [:])
        XCTAssertEqual(names(flat.entries), ["shot-b", "shot-a"], "Latest N first, then screenshots, then the photo sort")
        XCTAssertNil(flat.groups)

        presentation.grouping = .session
        let grouped = PresentedLibrary.arrange(
            entries, order: .oldestFirst, scope: .all, sizes: [:], presentation: presentation, prints: [:])
        XCTAssertEqual(groupNames(grouped), [["shot-a", "shot-b"], ["shot-old"]], "members newest first")
        XCTAssertEqual(names(grouped.entries), ["shot-a", "shot-b", "shot-old"], "the viewer follows the groups")

        presentation.media = .all
        let all = PresentedLibrary.arrange(
            entries, order: .newestFirst, scope: .all, sizes: [:], presentation: presentation, prints: [:])
        XCTAssertNil(all.groups, "grouping applies only to Screenshots")
        XCTAssertEqual(all.entries.count, 5)
    }

    func testUnitS07A33_sessionsSplitAfterTenMinutesAndUndatedStandAlone() {
        let entries = [
            entry("a", minutes: 0), entry("b", minutes: 10), entry("c", minutes: 20.02),
            entry("d", minutes: 25), entry("undated", minutes: nil),
        ]
        let sessions = ScreenshotGrouping.sessions(entries).map { $0.map(\.id.rawValue) }
        XCTAssertEqual(sessions.count, 3)
        XCTAssertTrue(sessions.contains(["b", "a"]), "exactly 10 minutes stays in the session, newest first")
        XCTAssertTrue(sessions.contains(["d", "c"]), "a gap over 10 minutes starts a new one")
        XCTAssertTrue(sessions.contains(["undated"]), "an undated screenshot is its own group")
    }

    func testUnitS07A33_groupSortingByCountOrNewestWithTieBreaks() {
        let session = AssetGroup.Kind.session
        let groups: [(kind: AssetGroup.Kind, members: [AssetEntry])] = [
            (session, [entry("p2", minutes: 50), entry("p1", minutes: 40)]),
            (session, [entry("q3", minutes: 90), entry("q2", minutes: 85), entry("q1", minutes: 80)]),
            (session, [entry("r2", minutes: 120), entry("r1", minutes: 115)]),
            (session, [entry("s1", minutes: 200)]),
        ]
        let largest = ScreenshotGrouping.sorted(groups, by: .largestFirst).map { names($0.members) }
        XCTAssertEqual(
            largest, [["q3", "q2", "q1"], ["r2", "r1"], ["p2", "p1"], ["s1"]],
            "count descending; equal counts by the newest screenshot")
        let newest = ScreenshotGrouping.sorted(groups, by: .newestFirst).map { names($0.members) }
        XCTAssertEqual(newest, [["s1"], ["r2", "r1"], ["q3", "q2", "q1"], ["p2", "p1"]])
    }

    // MARK: S07-A35 By Similarity

    func testUnitS07A35_similarityWithLargestGroupsFirstAndSortKeepsTheSameGroups() {
        let entries = [
            entry("x1", minutes: 100), entry("y1", minutes: 90), entry("x2", minutes: 80),
            entry("y2", minutes: 70), entry("x3", minutes: 60), entry("cloud", minutes: 110),
            entry("photo", minutes: 105, screenshot: false),
        ]
        let prints: [AssetID: SimilarityPrint?] = [
            AssetID(rawValue: "x1"): print([1, 0, 0]), AssetID(rawValue: "x2"): print([0.95, 0.05, 0]),
            AssetID(rawValue: "x3"): print([2, 0.1, 0]), AssetID(rawValue: "y1"): print([0, 1, 0]),
            AssetID(rawValue: "y2"): print([0, 1, 0.1]), AssetID(rawValue: "cloud"): SimilarityPrint?.none,
        ]
        var presentation = GalleryPresentation(media: .screenshots, grouping: .similarity, groupOrder: .largestFirst)
        let largest = PresentedLibrary.arrange(
            entries, order: .newestFirst, scope: .all, sizes: [:], presentation: presentation, prints: prints)
        XCTAssertFalse(largest.similarityPending)
        XCTAssertEqual(groupNames(largest), [["x1", "x2", "x3"], ["y1", "y2"], ["cloud"]])
        XCTAssertEqual(largest.groups?.map(\.kind), [.similar, .similar, .notCompared])

        presentation.groupOrder = .newestFirst
        let newest = PresentedLibrary.arrange(
            entries, order: .newestFirst, scope: .all, sizes: [:], presentation: presentation, prints: prints)
        XCTAssertEqual(groupNames(newest), [["cloud"], ["x1", "x2", "x3"], ["y1", "y2"]])
        XCTAssertEqual(
            Set(groupNames(newest).map(Set.init)), Set(groupNames(largest).map(Set.init)),
            "changing the sort keeps the same groups")
    }

    func testUnitS07A35_missingPrintsShowFlatNewestFirstUntilCompared() throws {
        let entries = [entry("a", minutes: 1), entry("b", minutes: 3), entry("c", minutes: 2)]
        let presentation = GalleryPresentation(media: .screenshots, grouping: .similarity)
        let prints: [AssetID: SimilarityPrint?] = [AssetID(rawValue: "a"): print([1, 0])]
        let pending = PresentedLibrary.arrange(
            entries, order: .oldestFirst, scope: .all, sizes: [:], presentation: presentation, prints: prints)
        XCTAssertTrue(pending.similarityPending)
        XCTAssertNil(pending.groups)
        XCTAssertEqual(names(pending.entries), ["b", "c", "a"])
        XCTAssertEqual(
            PresentedLibrary.missingPrints(entries, scope: .all, presentation: presentation, prints: prints).map(\.rawValue),
            ["b", "c"], "only screenshots without a print, newest first")
        XCTAssertTrue(
            PresentedLibrary.missingPrints(
                entries, scope: .all, presentation: GalleryPresentation(media: .screenshots, grouping: .session),
                prints: [:]
            ).isEmpty, "nothing is analyzed unless By Similarity is shown")
        XCTAssertNil(SimilarityPrint([0, 0]))
        XCTAssertEqual(print([3, 4])?.vector, [0.6, 0.8])
        let unitX = try XCTUnwrap(print([1, 0]))
        let unitY = try XCTUnwrap(print([0, 1]))
        XCTAssertEqual(unitX.distance(to: unitY), Float(2).squareRoot(), accuracy: 0.0001)
    }

    // MARK: S07-A34 Independent, remembered choices

    func testUnitS07A34_filtersGroupingAndBothSortsStayIndependent() {
        let state = FakeLocalState()
        let gallery = GalleryFixture(status: .authorized, preferences: state)
        gallery.startBrowsing(count: 4)
        let store = gallery.store

        store.setSort(.oldestFirst)
        store.setMedia(.screenshots)
        store.setGrouping(.similarity)
        XCTAssertTrue(store.isGrouped)
        store.setGroupOrder(.largestFirst)
        store.setGroupOrder(.newestFirst)
        XCTAssertEqual(store.sort, .oldestFirst, "a group sort change keeps the photo sort")
        XCTAssertEqual(store.presentation.grouping, .similarity, "and the grouping")
        XCTAssertEqual(store.presentation.media, .screenshots, "and the filter")

        store.setGrouping(.off)
        XCTAssertFalse(store.isGrouped)
        XCTAssertEqual(store.sort, .oldestFirst, "the flat view gets its photo sort back")
        store.setSort(.largestFirst)
        store.setGrouping(.similarity)
        XCTAssertEqual(store.presentation.groupOrder, .newestFirst, "the grouped view gets its group sort back")
        XCTAssertEqual(store.sort, .largestFirst)

        store.setMedia(.all)
        XCTAssertFalse(store.isGrouped, "grouping does not apply to All Photos")
        XCTAssertEqual(store.presentation.grouping, .similarity, "but is kept")
        store.setMedia(.screenshots)
        XCTAssertTrue(store.isGrouped, "and applies again with Screenshots")
        XCTAssertEqual(store.presentation.groupOrder, .newestFirst)

        XCTAssertEqual(
            gallery.source.presentations.last,
            GalleryPresentation(media: .screenshots, grouping: .similarity, groupOrder: .newestFirst))
        XCTAssertEqual(state.state.presentation, gallery.source.presentations.last, "saved locally")
        XCTAssertEqual(state.state.sort, .largestFirst)
    }

    func testUnitS07A34_snapshotGroupsReachTheGridAndTheAnchorStays() {
        let gallery = GalleryFixture(status: .authorized)
        let ids = gallery.startBrowsing(count: 6)
        let store = gallery.store
        store.setMedia(.screenshots)
        store.setGrouping(.session)
        var snapshot = LibrarySnapshot(
            generation: 2, assets: StaticAssetList(ids: [ids[3], ids[1], ids[2]]), invalidated: [])
        snapshot.presentation = store.presentation
        snapshot.groups = [
            AssetGroup(kind: .session, range: 0..<2, newest: nil, oldest: nil),
            AssetGroup(kind: .session, range: 2..<3, newest: nil, oldest: nil),
        ]
        store.setGroupOrder(.newestFirst, anchor: ids[2])
        snapshot.presentation = store.presentation
        store.apply(snapshot)
        XCTAssertEqual(store.groups?.count, 2)
        XCTAssertEqual(store.scrollTarget?.id, ids[2], "the active photo stays in view")
    }

    func testUnitS07A34_version7StoreMigratesAndChoicesSurviveReopenAndReset() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PresentationUnitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(CoreDataLocalStore.fileName)
        let container = NSPersistentContainer(name: "Direct", managedObjectModel: CoreDataLocalStore.modelVersion7)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: container.viewContext)
        preferences.setValue("oldest", forKey: "sort")
        preferences.setValue("FF453A", forKey: "deleteColor")
        try container.viewContext.save()
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }

        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readState().sort, .oldestFirst, "earlier choices are kept")
        XCTAssertEqual(store.readColor(.delete), "FF453A")
        XCTAssertEqual(store.readState().presentation, GalleryPresentation(), "All Photos, Off, Largest Groups First")
        let chosen = GalleryPresentation(media: .screenshots, grouping: .similarity, groupOrder: .newestFirst)
        store.save(presentation: chosen)
        store.flushWrites()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readState().presentation, chosen)
        try store.resetAppData()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readState().presentation, GalleryPresentation())
        XCTAssertNil(
            CoreDataLocalStore.modelVersion7.entitiesByName["Preferences"]?.attributesByName["mediaFilter"],
            "version 7 is kept as built")
    }
}
