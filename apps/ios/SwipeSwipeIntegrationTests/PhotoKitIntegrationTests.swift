import Photos
import XCTest

@testable import SwipeSwipe

/// Platform cases for S01 r1 against the real PhotoKit adapter. Run only in GitHub CI, on a simulator
/// seeded with synthetic photos and Photos access granted (apps/ios/Fixtures/seed-simulator-photos.sh).
/// A failed setup fails the test; it never turns into a skip.
@MainActor
final class PhotoKitIntegrationTests: XCTestCase {
    // Integration-S01-A01: status values map one to one; future values stay distinct.
    func testIntegrationS01A01_authorizationMapping() {
        XCTAssertEqual(PhotoKitAuthorization.map(.notDetermined), .notDetermined)
        XCTAssertEqual(PhotoKitAuthorization.map(.authorized), .authorized)
        XCTAssertEqual(PhotoKitAuthorization.map(.limited), .limited)
        XCTAssertEqual(PhotoKitAuthorization.map(.denied), .denied)
        XCTAssertEqual(PhotoKitAuthorization.map(.restricted), .restricted)
        if let future = PHAuthorizationStatus(rawValue: 99) {
            XCTAssertEqual(PhotoKitAuthorization.map(future), .unknown(rawValue: 99))
        }
    }

    // Integration-S01-A03: image-only, hidden excluded, burst representatives, shared readable, newest first.
    func testIntegrationS01A03_fetchOptions() {
        let options = PhotoKitLibrary.fetchOptions()
        XCTAssertEqual(options.predicate, NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue))
        XCTAssertFalse(options.includeHiddenAssets)
        XCTAssertFalse(options.includeAllBurstAssets)
        XCTAssertEqual(options.includeAssetSourceTypes, [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced])
        XCTAssertEqual(options.sortDescriptors?.first?.key, "creationDate")
        XCTAssertEqual(options.sortDescriptors?.first?.ascending, false)
    }

    // Integration-S02-A01: the single viewer request is local only, current edit, aspect fit at exact size.
    func testIntegrationS02A01_viewerOptionsNeverDownload() {
        let options = PhotoKitLibrary.viewerOptions()
        XCTAssertFalse(options.isNetworkAccessAllowed)
        XCTAssertFalse(options.isSynchronous)
        XCTAssertEqual(options.version, .current)
        XCTAssertEqual(options.deliveryMode, .opportunistic)
        XCTAssertEqual(options.resizeMode, .exact)
    }

    // Integration-S02-A03: the seeded library publishes in date order with unknown dates last, both ways,
    // and a reorder keeps the same identities without invalidating renditions.
    func testIntegrationS02A03_seededLibraryOrdersByDateBothWays() throws {
        let library = PhotoKitLibrary()
        let box = SnapshotBox()
        let first = expectation(description: "newest")
        let second = expectation(description: "oldest")
        let counter = CallCounter()
        library.activate(order: .newestFirst) { snapshot in
            box.set(snapshot)
            switch counter.next() {
            case 1: first.fulfill()
            case 2: second.fulfill()
            default: break
            }
        }
        wait(for: [first], timeout: 10)
        let newest = try XCTUnwrap(box.value)
        XCTAssertGreaterThan(newest.assets.count, 0, "CI must seed synthetic photos")
        Self.assertOrdered(newest.assets, .newestFirst)

        library.setOrder(.oldestFirst)
        wait(for: [second], timeout: 10)
        let oldest = try XCTUnwrap(box.value)
        XCTAssertEqual(oldest.generation, newest.generation + 1)
        XCTAssertEqual(oldest.invalidated, [])
        XCTAssertEqual(oldest.order, .oldestFirst)
        XCTAssertEqual(oldest.assets.count, newest.assets.count)
        Self.assertOrdered(oldest.assets, .oldestFirst)
        library.deactivate()
    }

    // Integration-S05-A01 / A02 / A06: on the seeded synthetic library, largest first reads metadata-only
    // estimates for in-scope photos and orders them; Latest N keeps the newest N; the deletion adapter
    // returns the same estimates for the journal. CI only.
    func testIntegrationS05A02_seededLibraryLargestFirstAndLatestN() throws {
        let library = PhotoKitLibrary()
        let box = SnapshotBox()
        let loaded = expectation(description: "first snapshot")
        let sized = expectation(description: "estimates read")
        let scoped = expectation(description: "latest 5")
        let counter = CallCounter()
        let phase = CallCounter()
        library.activate(order: .newestFirst, scope: .all) { snapshot in
            box.set(snapshot)
            if counter.next() == 1 { loaded.fulfill() }
            if snapshot.order == .largestFirst, snapshot.scope == .all, snapshot.sizesPending == 0,
                !snapshot.sizes.isEmpty, phase.next() == 1
            {
                sized.fulfill()
            }
            if snapshot.scope == .latest(5) { scoped.fulfill() }
        }
        wait(for: [loaded], timeout: 10)
        let newest = try XCTUnwrap(box.value)
        XCTAssertGreaterThan(newest.assets.count, 0, "CI must seed synthetic photos")

        library.setOrder(.largestFirst)
        wait(for: [sized], timeout: 60)
        let largest = try XCTUnwrap(box.value)
        XCTAssertEqual(largest.assets.count, newest.assets.count)
        var previous = Int64.max
        for index in 0..<largest.assets.count {
            let bytes = largest.sizes[largest.assets.id(at: index)]?.bytes ?? -1
            XCTAssertLessThanOrEqual(bytes, previous, "known estimates descend, unknown last")
            previous = bytes
        }
        let firstID = largest.assets.id(at: 0)
        XCTAssertGreaterThan(largest.sizes[firstID]?.bytes ?? 0, 0, "seeded PNGs have a known primary still size")

        library.setOrder(.newestFirst)
        library.setScope(.latest(5))
        wait(for: [scoped], timeout: 10)
        let latest = try XCTUnwrap(box.value)
        XCTAssertEqual(latest.assets.count, min(5, newest.assets.count))
        XCTAssertEqual(latest.availableCount, newest.assets.count)
        for index in 0..<latest.assets.count {
            XCTAssertEqual(latest.assets.id(at: index), newest.assets.id(at: index), "the newest five")
        }
        library.deactivate()

        let journal = expectation(description: "journal estimates")
        Task {
            let estimates = await PhotoKitDeletion.byteEstimates([firstID.rawValue, "missing-identifier"])
            XCTAssertEqual(estimates[firstID], largest.sizes[firstID]?.bytes)
            XCTAssertNil(estimates[AssetID(rawValue: "missing-identifier")], "unknown, never guessed")
            journal.fulfill()
        }
        wait(for: [journal], timeout: 10)
    }

    private static func assertOrdered(_ list: any AssetList, _ order: DisplayOrder, line: UInt = #line) {
        guard list.count > 1 else { return }
        for index in 1..<list.count {
            let previous = AssetEntry(id: list.id(at: index - 1), date: list.date(at: index - 1))
            let current = AssetEntry(id: list.id(at: index), date: list.date(at: index))
            XCTAssertTrue(AssetOrdering.precedes(previous, current, order: order), "index \(index)", line: line)
            XCTAssertEqual(list.index(of: current.id), index, line: line)
        }
    }

    // Integration-S01-A03 / A05: every thumbnail request is local only and shows the current edit.
    func testIntegrationS01A05_thumbnailOptionsNeverDownload() {
        let options = PhotoKitLibrary.thumbnailOptions()
        XCTAssertFalse(options.isNetworkAccessAllowed)
        XCTAssertFalse(options.isSynchronous)
        XCTAssertEqual(options.version, .current)
        XCTAssertEqual(options.deliveryMode, .opportunistic)
    }

    // Integration-S01-A04: PhotoKit result info maps to unavailable, failed, cancelled or degraded.
    func testIntegrationS01A04_outcomeMapping() {
        func name(_ outcome: RenditionOutcome) -> String {
            switch outcome {
            case let .image(_, degraded): return degraded ? "degraded" : "final"
            case .unavailable: return "unavailable"
            case .failed: return "failed"
            case .cancelled: return "cancelled"
            }
        }
        let image = UIImage(systemName: "photo")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: nil, info: [PHImageResultIsInCloudKey: true])), "unavailable")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: nil, info: [PHImageErrorKey: NSError(domain: "t", code: 1)])), "failed")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: nil, info: nil)), "failed")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: image, info: [PHImageCancelledKey: true])), "cancelled")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: image, info: [PHImageResultIsDegradedKey: true])), "degraded")
        XCTAssertEqual(name(PhotoKitLibrary.outcome(image: image, info: [:])), "final")
    }

    // Integration-S01-A03: the seeded synthetic library publishes a snapshot and a local thumbnail.
    func testIntegrationS01A03_seededLibraryLoadsLocalThumbnail() throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        XCTAssertTrue(status == .authorized || status == .limited, "CI must grant Photos access before tests")
        let library = PhotoKitLibrary()
        let snapshotArrived = expectation(description: "snapshot")
        let box = SnapshotBox()
        library.activate(order: .newestFirst) { snapshot in
            box.set(snapshot)
            snapshotArrived.fulfill()
        }
        wait(for: [snapshotArrived], timeout: 10)
        let snapshot = try XCTUnwrap(box.value)
        XCTAssertEqual(snapshot.generation, 1)
        XCTAssertGreaterThan(snapshot.assets.count, 0, "CI must seed synthetic photos")

        let delivered = expectation(description: "final thumbnail")
        library.requestThumbnail(
            RequestToken(rawValue: 1), for: snapshot.assets.id(at: 0), size: PixelSize(width: 120, height: 120)
        ) { _, outcome in
            if case .image(_, degraded: false) = outcome { delivered.fulfill() }
        }
        wait(for: [delivered], timeout: 10)
        library.deactivate()
    }

    // Integration-S03-A02 / A03: favorite readback on a seeded synthetic photo, set, read back, then restore.
    // A missing identifier reads and writes as missing. Runs only in CI against the seeded simulator.
    func testIntegrationS03A02_favoriteSetReadBackAndRestore() async throws {
        let fetch = PHAsset.fetchAssets(with: PhotoKitLibrary.fetchOptions())
        let asset = try XCTUnwrap(fetch.firstObject, "the CI seed step must provide synthetic photos")
        let id = AssetID(rawValue: asset.localIdentifier)
        let favorites = PhotoKitFavorites()
        guard case let .value(original) = await favorites.readFavorite(id) else {
            return XCTFail("seeded photo must be readable")
        }
        let changed = await favorites.setFavorite(id, to: !original)
        XCTAssertEqual(changed, .changed)
        let readBack = await favorites.readFavorite(id)
        XCTAssertEqual(readBack, .value(!original))
        let restored = await favorites.setFavorite(id, to: original)
        XCTAssertEqual(restored, .changed)
        let final = await favorites.readFavorite(id)
        XCTAssertEqual(final, .value(original))

        let gone = AssetID(rawValue: "synthetic-missing/L0/001")
        let missingRead = await favorites.readFavorite(gone)
        XCTAssertEqual(missingRead, .missing)
        let missingWrite = await favorites.setFavorite(gone, to: true)
        XCTAssertEqual(missingWrite, .missing)
    }
}

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}

private final class SnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LibrarySnapshot?

    var value: LibrarySnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ snapshot: LibrarySnapshot) {
        lock.lock()
        stored = snapshot
        lock.unlock()
    }
}
