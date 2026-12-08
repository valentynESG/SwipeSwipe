import XCTest

@testable import SwipeSwipe

/// Local unit cases for S00 r1. Synthetic only: no Photos, no UI automation, no store.
final class ShellUnitTests: XCTestCase {
    private var appInfo: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    private func englishBundle() throws -> Bundle {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "en", ofType: "lproj"), "missing en.lproj")
        return try XCTUnwrap(Bundle(path: path))
    }

    // MARK: Unit-S00-A01

    func testUnitS00A01_iPhoneOnlyNumericDeploymentTarget() throws {
        let minimum = try XCTUnwrap(appInfo["MinimumOSVersion"] as? String)
        XCTAssertEqual(minimum, "16.0")
        XCTAssertEqual(appInfo["UIDeviceFamily"] as? [Int], [1], "iPhone only")
    }

    func testUnitS00A01_noEmbeddedRuntimeDependencies() throws {
        let frameworks = try XCTUnwrap(Bundle.main.privateFrameworksURL)
        let embedded = (try? FileManager.default.contentsOfDirectory(atPath: frameworks.path)) ?? []
        // Xcode injects its own XC* test frameworks (XCTest, XCUnit, XCUIAutomation)
        // into a hosted test app; they are not part of the shipped product.
        let shipped = embedded.filter { !$0.hasPrefix("XC") && !$0.hasPrefix("libXC") }
        XCTAssertEqual(shipped, [], "S00 ships no third-party runtime dependencies")
    }

    // MARK: Unit-S00-A02

    func testUnitS00A02_titleIsLocalizedNotKey() throws {
        let english = try englishBundle()
        let content = ShellContent.welcome
        let title = L10n.string(content.titleKey, bundle: english)
        XCTAssertEqual(title, "Swipe Swipe")
        XCTAssertNotEqual(L10n.string(content.subtitleKey, bundle: english), content.subtitleKey)
    }

    func testUnitS00A02_deepPurpleSurfaceWithReadableTitle() {
        let background = Theme.backgroundRGB
        XCTAssertGreaterThan(background.blue, background.green, "purple: blue over green")
        XCTAssertGreaterThan(background.red, background.green, "purple: red over green")
        XCTAssertLessThan(background.relativeLuminance, 0.05, "deep, dark surface")
        XCTAssertGreaterThanOrEqual(Theme.titleRGB.contrastRatio(against: background), 7, "WCAG AAA")
        XCTAssertGreaterThanOrEqual(Theme.secondaryRGB.contrastRatio(against: background), 4.5, "WCAG AA")
        XCTAssertGreaterThanOrEqual(Theme.dangerRGB.contrastRatio(against: background), 4.5, "queued marks (S04)")
    }

    func testUnitS00A02_noPermissionPromptOrInactiveControls() {
        XCTAssertEqual(ShellContent.welcome.controls, [])
        // S01 adds the read/write Photos usage description; the prompt still appears only after
        // Continue (Unit-S01-A01). No add-only Photos or camera access is declared.
        for key in ["NSPhotoLibraryAddUsageDescription", "NSCameraUsageDescription"] {
            XCTAssertNil(appInfo[key], "\(key) is out of scope")
        }
        XCTAssertEqual(appInfo["UIUserInterfaceStyle"] as? String, "Dark")
    }

    // MARK: Unit-S00-A03

    func testUnitS00A03_everyShellKeyResolvesInEnglishCatalog() throws {
        let english = try englishBundle()
        for key in ShellContent.welcome.localizationKeys {
            let value = L10n.string(key, bundle: english)
            XCTAssertFalse(value.isEmpty, key)
            XCTAssertNotEqual(value, key, "unresolved key \(key)")
        }
    }
}
