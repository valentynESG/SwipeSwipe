# Current checkpoint

**Stage:** S00 r1 · Native shell. Approved 2026-12-02 (see docs/specs/APPROVALS.md; spec blob `ae116ef7ee80738ca536b45c81fa9a8ebfb909a1`). Local implementation complete; **CI not run**. Stopped for the owner to try the build. **S01 is not approved; do not start it.**

## Host and toolchain (observed 2026-12-02)

| Item | Value |
|---|---|
| macOS | 26.5.2 (25F84) |
| Xcode | 14.2 (14C18) at /Applications/Xcode.app/Contents/Developer |
| Swift | 5.7.2 (swiftlang-5.7.2.135.5) |
| SDK / simulator runtime | iOS 16.2 SDK; runtime `com.apple.CoreSimulator.SimRuntime.iOS-16-2` (16.2, 20C52) |
| Simulator used | iPhone 14 · UDID `34A21B13-5102-4F16-8E8C-5BC92BAAD345` · iOS 16.2 (no iPhone 13 simulator installed) |
| swift-format | **Unavailable**: Xcode 14.2 does not ship it. `./scripts/check lint` runs only in CI (Xcode 16.4) |
| Physical phone OS | Not inspected (no device connected) |

## Decisions made under S00 / D10

- **Deployment target iOS 16.0, iPhone only** (`TARGETED_DEVICE_FAMILY = 1`). iPhone 13 supports iOS 16 and later. The newest local SDK is 16.2, so local testing is possible, and the target is also buildable with CI Xcode 16.4. Revisit if the owner's phone OS requires it.
- **Bundle ID `org.swipeswipe.SwipeSwipe` is provisional**; the owner must confirm it before device signing. No signing team in the project (`CODE_SIGN_STYLE = Automatic`, team left to the owner locally).
- Version 0.1.0 (1). Swift 5 language mode, strict concurrency `targeted`, warnings as errors.
- No asset catalog: on this host, Xcode 14.2 `actool` cannot launch `AssetCatalogSimulatorAgent` ("Failed to launch AssetCatalogSimulatorAgent via CoreSimulator spawn"). The palette is in code (`Theme.swift`). The launch screen is system-generated (`UILaunchScreen_Generation`), so it shows the dark system background, not purple. App icon deferred.
- Localization: `en.lproj/Localizable.strings`. String Catalogs need Xcode 15+.
- No Core Data model yet: S00 has no user data. A versioned model will be added before first store use (S01+).

## Files added or modified

- New: `apps/ios/SwipeSwipe.xcodeproj` (project, shared scheme `SwipeSwipe`); `apps/ios/SwipeSwipe/{App,Domain,Features/Shell,Theme,Resources/en.lproj}`; `apps/ios/SwipeSwipe{Unit,Integration,UI}Tests/`; `.github/ios-ci.json`.
- Modified: `docs/specs/APPROVALS.md`, `docs/specs/INDEX.md`, `docs/quality/COVERAGE.md`, this file.
- Local only (ignored): `.local/s00-sim.sh` owner-run helper, `.local/*.log`, `.local/s00-launch.png`, `.local/DerivedData`.

## Evidence (local, owner-run commands outside the Claude sandbox)

| Step | Result |
|---|---|
| `./scripts/check kit` | Pass, before and after changes |
| Red attempt 1 (`./scripts/check unit`) | Build failure: asset catalog agent (toolchain/host incompatibility). Not a test red. Asset catalog removed. |
| Red attempt 2 | **6 executed, 9 failures**: theme contrast and purple checks, title/subtitle unresolved keys, and an embedded-framework check that flagged Xcode-injected `XCUnit.framework` / `XCUIAutomation.framework`. That check was corrected to ignore Apple `XC*` test frameworks; this changed the test, not the app. |
| Green (`./scripts/check unit`) | **6 executed, 0 failures**, `** TEST SUCCEEDED **` |
| `./scripts/check build` | `** BUILD SUCCEEDED **`, 0 warnings |
| Simulator launch | Installed and launched on iPhone 14 / iOS 16.2. The screenshot shows the deep-purple surface, the "Swipe Swipe" title and the status line; no prompt, no controls |
| Bundle inspection | MinimumOSVersion 16.0, UIDeviceFamily [1], UIUserInterfaceStyle Dark, no `Frameworks/`; links only system libraries (`otool -L`) |

## Why the owner ran the commands

The Claude Code shell sandbox blocks the CoreSimulatorService XPC connection and writes to the per-user temp dir, which Xcode uses for atomic saves. The owner chose to run `.local/s00-sim.sh` with the `!` prefix. No sandbox settings were changed, and no host-path exception was granted or recorded.

## CI pins (`.github/ios-ci.json`), unverified until the first CI run

From GitHub's published `macos-15-arm64` image 20261123.0558.1: Xcode 16.4 (16F6, image default) at `/Applications/Xcode_16.4.app`, runtime `com.apple.CoreSimulator.SimRuntime.iOS-18-5`, device `iPhone 16`. The image has no iOS 16 runtime or iPhone 13 simulator. Runner billing/cost was not checked.

## Remaining acceptance work and gaps

- S00-A03: integration (2 cases) and UI (1 case) are written but have **never executed**; this needs a GitHub CI run. Risk: Xcode 16.4's Swift 6 compiler may emit new warnings, which fail the build under warnings-as-errors.
- `./scripts/check lint` (swift-format) has not run anywhere yet.
- No fresh-checkout build: the repository has no commits, and Git operations were out of scope.
- No CI URL, branch protection, or required checks: no remote push from the planning kit.
- Performance baseline (cold launch, idle RSS on iPhone 13) is not recorded; it needs the physical device.
- Release evidence must not be booked from simulator-only results.

## Spend

Claude usage for this session: unavailable from inside the session. No paid services and no downloads.

## Next exact commands

1. Owner: open `apps/ios/SwipeSwipe.xcodeproj` in Xcode, select scheme SwipeSwipe and an iPhone simulator, then press Run (⌘R).
2. Owner: commit on `feature/s00-native-shell` and push to get the first CI run; record the URL here.
3. After the owner approves S01: implement S01 r1.
