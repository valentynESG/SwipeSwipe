import SwiftUI
import XCTest

@testable import SwipeSwipe

/// Platform smoke for S00 r1. Runs only in GitHub CI (./scripts/check ci).
@MainActor
final class ShellIntegrationTests: XCTestCase {
    // Integration-S00-A03: the installed bundle resolves English and hosts the shell in UIKit.
    func testIntegrationS00A03_installedBundleHostsLocalizedShell() throws {
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
        XCTAssertTrue(Bundle.main.localizations.contains("en"))
        XCTAssertEqual(L10n.string(ShellContent.welcome.titleKey), "Swipe Swipe")

        let host = UIHostingController(rootView: ShellView())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        XCTAssertGreaterThan(host.view.intrinsicContentSize.height + host.view.bounds.height, 0)
        window.isHidden = true
    }

    // Integration-S00-A01: no non-system code is linked into the app bundle.
    func testIntegrationS00A01_appBundleEmbedsNoFrameworks() {
        let frameworks = Bundle.main.privateFrameworksPath ?? ""
        let embedded = (try? FileManager.default.contentsOfDirectory(atPath: frameworks)) ?? []
        XCTAssertEqual(embedded.filter { !$0.hasPrefix("XC") && !$0.hasPrefix("libXC") }, [])
    }
}
