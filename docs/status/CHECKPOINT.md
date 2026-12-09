# Current checkpoint

**Stage:** S07 r16 (Analytics rows, drawer Back, viewer metadata above, deletion screen Cancel, rows, shortcut and preview, sort loader) on r15 (in-app English or Ukrainian, Swipe Hints in Help, Photo After Marking, no review progress, Profile padding) on r14 and r13 · header and filter control, Smallest First, viewer metadata row and grid button, animated taps, queued-photo swipes and Favorite, heart toggle, session Undo history, Settings › Appearance, Profile with Language, Reset in Analytics, practice and gesture guide, drawer footer, deletion review screen (S07-A39 to A57, approved 2026-12-08) on top of r1–r12. **Implemented locally; type-check green** (`swiftc -typecheck`, iOS 16.2 simulator SDK, target iOS 16.0, Swift 5, strict concurrency targeted, warnings as errors: app Debug and Release, unit and UI test sources). **Unit tests and builds have not run**: on 2026-12-08 the sandbox again could not reach CoreSimulator, and xcodebuild could not write its DerivedData log store. The owner runs `.local/s07-sim.sh` from a normal Terminal; the expected unit count rises by 13 over r12. Local only: no commits, pushes, PRs or CI. Earlier S06/S07 evidence is still pending as well.

**S07 r16 (2026-12-09, approved).** A64: `AnalyticsView` is a grouped `List` with Profile's row insets and Reset in its own section. A65: `RootView.returnsToDrawer` set by drawer entries; when the path empties by Back the drawer reopens over the unchanged gallery; Reset, practice and the gesture guide clear it first. A66: `MetadataRow` moved above `photoArea`; the viewer grid button removed: iOS has no documented public API or URL scheme to open Apple Photos (`photos-redirect://` is undocumented), so the action is not offered. A67: `PendingStore.cancelBatch()` empties `selection`, marks every queued row offered (a running check cannot reselect), closes; footer Cancel is `.bordered`, accent-alt tint, min width 96, right of the prominent Delete Selected. A68: `DeletionPerformer.creationDates` (default empty; PhotoKit reads `creationDate` from asset records only; fixture from entries); `ActionStore.loadMetadata`/`captureDate(of:)` (bounded at 512, invalidated with library changes); rows show size and date, the preview title shows "size · date"; `queue.showInGallery` calls `ActionStore.showInGallery` → `GalleryStore.focus(on:)` (media and scope back to all when hidden, opens the viewer when the snapshot arrives). A69: `GalleryStore.isSorting` after `sortLoaderDelay` (0.3 s); snapshots arranged for an older order are skipped with their invalidations carried forward; the loader clears on completion, a return to the shown order, or deactivation; the sort button shows a `ProgressView` in place of its glyph; the toolbar trash glyph is `.title3` semibold like Filters and Sort (Ukrainian exact counts now take the compact form). Strings: 3 new keys in both languages. Unit: 6 new cases (net 209 test methods). UI (CI only): 4 new scenarios and shared drawer helpers in RefinementUITests.swift; older suites use `openMenu()`. Type-check green (app Debug and Release, unit and UI sources); `./scripts/check kit` passes; unit run and build blocked again (CoreSimulator unreachable from the sandbox). Owner checks on iPhone 13: Cancel with 120 queued photos then reopen, Close keeps checkboxes, preview trash in both states, drawer Back from Settings, Profile, Help, Analytics and Appearance, the gallery icon on a photo hidden by a filter, a slow sort on the real library, the header row in both languages.

**S07 r15 (2026-12-09, approved).** A59: Profile rows 14 pt top and bottom, 16 pt sides, whole row tappable. A60: `AppLanguage` (en, uk) and `LanguageBundle` in Domain/ShellContent.swift: `Bundle.main` answers string lookups from the chosen `.lproj`, so SwiftUI keys, `NSLocalizedString` and `L10n` follow the choice at once; the root sets `\.locale` (language plus the iPhone's region) for formats; views that build strings in code declare `\.locale` so they redraw. `L10n.format`, `L10n.number`, `ViewerDate` default to the chosen locale; `ByteText` formats sizes itself (decimal units, localized unit names) because `ByteCountFormatter` ignores locale. `LanguageStore` (Features/Profile/ProfileView.swift) reads the saved code once, English without one; store version 9 adds the optional Preferences string `language` (version 8 kept as built and migrated); Reset and storage recovery reload it. UI test fixture: `-AppleLanguages (uk)` seeds Ukrainian as a saved choice. The Photos permission prompt keeps the iPhone's language. A61: Help › Swipe Hints holds the same `swipeHintText` toggle ("Show hint text"), removed from Settings. A62: Settings › Photo After Marking with subtitle and `CheckmarkRow` (shared with Language), option titles "Next Photo" and "Previous Photo"; Settings › Photos Shown (`ScopeSection`, the S05-A01 scope). A63: `ActionStore` keeps no review state (no `reviewed`, `notice`, Review Again, `Retry.skip`, `UndoRecord.priorReviewed`); Skip writes nothing, moves to the next photo in display order with the swipe-style exit, and settles back on the last photo; an ordinary Favorite moves to the next photo or stays; queueing writes `previousReview: false`; `ReviewTraversal`, `ReviewProgress`, `ReviewAgainPass`, `ReviewNoticeBanner`, `InsightsView` sheet and the viewer reviewed mark removed; the header chart icon is a non-interactive count of photos in the view (`progress.count` plural). Stored review rows stay unused. New text: 4 string keys and a renamed plural key in both languages (parity kept). Unit: removed the Skip save-failure, Review Again (2) and review-progress (2) cases; S03-A05 (2) replaced by S07-A63; added S07-A63 (animated Skip, header count), S07-A60 (3) and S07-A59toA62; the total is net +1 over r14, 203 test methods in the unit sources (to be confirmed by the first run). UI (CI only): ProgressUITests rewritten to Settings and Analytics, new UI-S07-A60 and UI-S07-A63. Type-check green (app Debug and Release, unit and UI sources), `./scripts/check kit` passes. Unit run and build blocked here again (CoreSimulator unreachable from the sandbox, 2026-12-09). Owner checks on iPhone 13: switch to Українська and back from Profile, every screen in both languages for clipping and wrapping, relaunch keeps the choice, Help toggle Off shows icons only, Next and Previous after marking, Skip on the last photo.

**S07 r14 (2026-12-08, approved).** A58: Filters is icon-only (`line.3.horizontal.decrease.circle`, `.title3`, 44 × 44 pt), filled and tinted with the Favorite accent while a filter differs from its default, `.isSelected` trait, label "Filters" and the active-choices value kept; the menu with its checkmarks is unchanged. Header order: menu, "Gallery", Progress, Filters, Sort, trash with count; controls 0 pt apart, count controls 2 pt inner padding, spacer minimum 4 pt; Sort `.title3`. Width estimate on a 390 pt iPhone 13 (macOS SF font and SF Symbols metrics at the iOS Large sizes, not a device measurement), three-digit queue (120): English 373 pt exact counts / 349 compact; Ukrainian 388 pt exact / 364 compact; ViewThatFits takes compact counts if the exact row does not fit. UI-S07-A36 updated to the new order plus an icon-only width and label check (CI only). Type-check green (app Debug and Release, unit and UI sources); unit run, build and the iPhone 13 header check pending.

**S07 r13.** A39: Filters is one labelled control (filter symbol, active media name, chevron) with the same identifier and value; menu icon `.title2`, 2 pt to the title, controls 0 pt apart. A40: `DisplayOrder.smallestFirst` ("smallest", same `sort` string, no schema change), `usesSizes` drives scan, captions and fixture; After Queueing moved to Settings. A41: `MetadataRow` (size left, date right) between photo and actions; `ActionStore.loadSize` reads `DeletionPerformer.byteEstimates` once per photo, memory only. A42: grid button (`viewer.grid`) calls `viewer.close()`, hidden in practice. A43/A44: `ActionStore.step` leaves left or right in the swipe style with `revealOverride` showing the target, moves once; a left swipe on a queued photo steps to the next photo in viewer order. A45: Favorite on a queued photo: journal, Photos, then `pending.remove` + `setReviewed`, then the next neighbor resolved first; `unqueueNotSaved` with `Retry.finishUnqueue`. A47: `toggleFavorite` (filled heart sets off, stays). A48: `undoHistory` (LIFO, 200 entries, memory only); `favoriteUnqueued` is one entry; queue-screen or filled-trash removal and confirmed deletion drop only that photo's entries. A49–A51: `SettingsView` (hint, After Queueing, Appearance link), `AppearanceView`, `ProfileView` (Language, Analytics; estimate UI removed, `ProfileStore` estimate code kept but unreachable), `LanguageView` (English only; Ukrainian strings kept per owner), `AnalyticsView` with Reset (8 pt radius); zero deletions read "0 KB". A52: cause of the slow or frozen practice: `PracticeView` observed only the session, not the demo viewer, so it showed the viewer only after an unrelated redraw; fixed with `PracticeSession.isViewerOpen`; demo art cached and drawn smaller. A53: Show gesture guide opens the gallery's first photo with the guide, else `PracticeView(mode: .guide)`. A54: `PoweredByFooter`, placeholder gradient #5B4BEB→#F2B640, `Link` to https://easysoftgroup.com. A55–A57: "Selected for Deletion", "Close", Cancel beside Delete Selected, minus and checkbox 4 pt apart; `canToggleSelection` allows toggling while checking; queue rows preheat ±20 around the viewport and stop on close; thumbnail cache 64 MB. Owner checks on iPhone 13: crowded header, two consecutive queued photos, Favorite on a queued photo, deleting a disposable test Favorite, repeated Undo, both preview checkbox states, 120-photo queue scroll, practice opening time, footer link.

**S07 r12.** A36: `GalleryView` header = `leading` (MenuButton, then the "gallery.title" text) and, after a spacer, Progress, queue badge, Filters, Sort (Manage Selection last when limited), 2 pt apart; outer padding 8 pt; Progress and queue badge buttons use 4 pt inner padding with a 44 pt minimum width (the viewer's queue badge shares it). Same ViewThatFits fallbacks (exact, compact, then controls on a second row; always two rows at accessibility sizes). Width estimate (macOS system font, same SF metrics; not a device measurement): 360–380 pt of 390 with compact counts and a three-digit queue, English and Ukrainian. "gallery.title" is "Gallery"; the viewer's back label follows as "Back to Gallery" (a string-only change outside the spec text, made for consistency). A37: `MenuDestination` is profile, settings, help, analytics; the drawer lists `MenuDestination.drawer` (Profile, Settings, Help); Profile has a `NavigationLink(value: .analytics)` row above Reset App Data, so Analytics is pushed on the gallery's stack and Back returns to Profile; a running storage estimate is cancelled when Profile leaves the stack (RootView `onChange(of: path)`), not when Analytics covers it. A38: uk.lproj with Localizable.strings (231 keys), Localizable.stringsdict (8 entries with one, few, many, other) and InfoPlist.strings; `uk` in knownRegions and the three variant groups. Generated from a key table and checked for key and format-specifier parity before writing. Translations are Claude's, not reviewed by a native speaker. Fixture: `-UITestQueueCount N` queues the first N synthetic photos after the cold-start clear. Owner checks on iPhone 13: header in English and Ukrainian with 23,117 photos and 100+ queued; drawer from the left; Profile → Analytics → Back → Back; Ukrainian wording.

**S07 r11.** A32: the header has `filtersMenu` (Media Type; Grouping only with Screenshots; Availability while unavailable photos exist, replacing the old toggle) and `sortMenu` (Sorting in the flat view, Group Sorting while grouped; After Queueing kept); a checkmark Label marks each active option; each control's accessibility value names its active choices. A33/A35 domain (Domain/Presentation.swift): `GalleryPresentation` (media, grouping, groupOrder), `PresentedLibrary.arrange` runs Latest N → media filter → grouping → photo or group sort; `ScreenshotGrouping.sessions` (10-minute gap, undated alone), `.similar` (newest first, join the first group whose seed is within 0.6 unit-vector distance, else new; no print → not compared), `.sorted` (count then newest then id, or newest then count then id). The adapter reads `photoScreenshot` with the list; By Similarity compares missing screenshots in batches of 16 on a separate utility queue (`VisionScreenshotPrints`: synchronous offline fast thumbnail at 300 px, `VNGenerateImageFeaturePrintRequest` revision 1, unit vector), serial-checked, progress published at most twice a second; changed photos drop their prints. The grid renders sections with `GroupHeader`; the viewer and filmstrip follow the displayed list. A34: `GalleryStore.setMedia/setGrouping/setGroupOrder` change one value, save (store version 8: `mediaFilter`, `grouping`, `groupSort`; version 7 kept and migrated) and keep the anchor like sorting; size scanning and captions apply only to the flat Largest First view. Reset App Data also restores the presentation defaults. Fixture: every eighth synthetic photo is a screenshot; synthetic prints make similarity groups of 14, 10 and 5 plus one not compared. Interpretation to confirm: the similarity threshold (0.6) is a single constant chosen without real-library data. Owner checks on iPhone 13: grouping quality and comparison time on the real library, checkmarks in both menus, header fit with two controls.

**S07 r10.** A29: `PendingStore.toggleSelection` returns whether it changed the selection; the preview's trash button pops its `NavigationStack` path entry only then (both directions), so the queue reappears at the same scroll position with the checkbox and "Delete Selected (N)" already updated; read-only rows or a running deletion keep the preview open. A30: `MenuDestination.profile` (fourth, person.crop.circle) pushes `ProfileView`. `ProfileStore` starts a read only on "Estimate Storage": `PhotoKitStorageEstimate` fetches with `PhotoKitLibrary.fetchOptions()`, reads `mediaSubtypes.photoScreenshot` and the existing `PhotoKitSizes.estimate` per asset (gallery-known estimates reused), off the main thread in batches of 128, checking a cancel flag between batches; progress and result carry a serial, so a cancelled or superseded read is ignored; leaving Profile cancels. `StorageBreakdown` (pure) gives the known-size total, Screenshots and Other Photos subtotals with counts, the unknown count and the 20 largest known sizes. A31: `CoreDataLocalStore.resetAppData()` deletes Preferences, Resume, Review, Operation, Item, Pending and Totals rows in one save (no schema change, still version 7). `ProfileStore.reset()` refuses while `ActionStore.phase` is not idle or a deletion runs (button disabled with a note; checked again on confirm); on success `onReset` closes the viewer and Progress, drops Undo and messages (`ActionStore.resetAfterAppDataReset`, `PendingStore.resetAfterAppDataReset`), sets newest first, all photos and the full grid and scrolls to the top (`GalleryStore.resetToDefaults`, no preference write), reloads appearance and guide dismissals; RootView pops to the gallery. A failed save shows an alert and changes nothing. Also fixed a stale pre-existing assertion (Unit-S07-A08 expected exactly two menu destinations since r6 added Help). New files: Domain/StorageEstimate.swift, Platform/Photos/PhotoKitStorageEstimate.swift, Features/Profile/ProfileStore.swift, Features/Profile/ProfileView.swift, SwipeSwipeUnitTests/ProfileUnitTests.swift (all added to the project). Owner checks on iPhone 13: both preview directions and the scroll position on return; estimate time and Cancel on the real library (23,117 photos); Reset Cancel and Reset.

**S07 r9.** A28: `PendingView` is a `NavigationStack` keyed by `AssetID`; a queue thumbnail (only when the last check found the photo) pushes `QueuePhotoPreview`, so Back returns to the same list and scroll position. `QueuePreviewStore` (one per queue presentation) requests one viewer image through the existing offline `RenditionLoader` (shared from `ViewerStore.loader`; tokens use bit 62, distinct from the viewer's bit 63), checks request identity on every callback and drops the image on Back. `ZoomableImageView(navigates: false)` disables the swipe recognizer, side-tap navigation and the VoiceOver previous/next actions; zoom stays. The single trash button calls `PendingStore.toggleSelection` (the checkbox's own state): trash.fill / "Deselect for deletion" when selected, trash / "Select for deletion" when not; disabled for read-only rows and while a deletion runs. A row that leaves the queue pops its preview. No store change. Tests: Unit-S07-A28 (2 cases), UI-S07-A28 (CI only).

**S07 r8.** A23: `QueuedMark` (trash.fill on a dark disc, 12 pt in the filmstrip, 20 pt in the grid) in the Delete accent, top-right; `FavoriteMark` top-left. A24: `ActionStore.removeShownFromQueue()` behind the filled trash button: `PendingStore.remove` plus the same bookkeeping as the queue screen's minus, stays on the photo, one haptic, no Undo; `perform(.queue)` and the left swipe stay idempotent. A25: `AppearanceStore.showsSwipeHintText` (nil saved means On) in the `showsSwipeHintText` environment; `SwipeHintView` shows only the icon when Off. A26: `PracticeSession.startIndex = 3`, the practice library reads the saved Next/Previous setting, the neighbors' thumbnails are requested before the first transition. Code reading found no reducer check that blocks a left swipe on the first demo photo; the blocked step was not reproduced on screen, so the fix removes the conditions that could block it (a start at the edge of the list, a missing neighbor). A27: `ColorRole`, six `ColorPreset`s per role, `ColorChoices` in `Palette` (a chosen color is used as chosen; `isLowContrast` drives the note); store model version 7 (`textColor`, `favoriteColor`, `deleteColor`, `skipColor`, `swipeHintText`); queue screen and practice use `sheetPalette` (fixed dark background, chosen accents); Settings, Help and the menu keep the fixed theme.

**S07 r7.** A19: `perform(.queue)` on a queued photo springs the card back and returns; no haptic, no move, no Undo change. A20: the neighbor is `queueNeighbor` (index plus or minus one per the preference, opposite at the boundary), resolved before the write and used if still listed; it used to be the nearest unreviewed photo, which skipped reviewed and queued photos and contradicted D04. A21: `ZoomingScrollView.centerContent` now resets the offset at fit scale (the stale offset drew each new rendition off center, then it snapped back); `ViewerStore` prefetches offline previews (at most 1,024 px) of the photo before and after once the shown one is final, shows a cached preview at once and ignores a smaller first delivery; previews outside the window are cancelled and late callbacks discarded. The jitter was diagnosed from code; it was not reproduced on screen. A22: `FavoriteMark` top-left in grid cells and filmstrip cells, from `ActionStore.isFavorite`; the filmstrip and grid VoiceOver text add "Favorite".

**S07 r6 (A16 to A18).** Help is the third menu item (questionmark.circle), a pushed page with Practice gestures and Show gesture guide (moved from Settings, which is appearance-only again); the access screens show Help too. `PracticeSession` (Features/Help/Practice.swift) builds its own GalleryStore, ViewerStore, PendingStore and ActionStore over `PracticeLibrary`, an in-memory implementation of every port with eight drawn demo scenes (portrait and landscape), and shows the real `ViewerView` full screen with Done in place of Back and one instruction over the photo. Steps advance on `ActionStore.onAccepted` (an observation-only hook), and step 6 on the viewer closing; an earlier close reopens the demo photo. The real stores are never handed to practice, so it cannot reach Photos, the local store, the queue, Favorites, progress, analytics, the guide dismissals or the gallery's sort, filter and scroll. VoiceOver: each new step is announced; queue, skip and favorite also advance through their buttons; Done ends the practice.

**S07 r5 (A14, A15).** `GuideStore` (Features/Viewer/GestureGuide.swift) decides per separate viewer opening: the guide while not dismissed, else the tap hint while not dismissed. While the guide is open, `ActionStore.inputBlocked` and `ViewerStore.inputBlocked` close every gate (swipes, taps, down swipe, buttons, Undo, filmstrip) and a full-viewer overlay takes every touch; "Got it" returns to the same photo. Hints sit in the photo area over a 35% dim, with the action bar's symbols and the Theme accents, nudge once (none with Reduce Motion), and cap text at accessibility2. Dismissals are two Preferences booleans in store model version 6 (version 5 kept and migrated). The UI-test fixture marks both dismissed unless `-UITestGestureGuide`, so earlier viewer tests are unaffected. Owner check on iPhone 13: portrait and landscape photos, large text, VoiceOver, Reduce Motion, Settings › Show gesture guide.

**S07 r4 (A13).** Each filmstrip cell gets `queued: pending.contains(id)`: a 6 pt dot in `palette.danger`, top-right inside the cell, drawn over the selection border, no hit testing (the strip's touch view is unchanged). The strip's VoiceOver value appends "Queued for deletion" for the photo it is on. The dot follows the queue state directly, so queue, Undo, removal, cancel, confirmed deletion and the cold-start reset need no extra code. Owner check: queue one photo, scrub away and back, Undo.

## What S07 r3 changes

- **A09 Header.** The first layout that fits: one row with exact grouped counts, one row with compact counts ("23K"), then the title on its own row. Counts are one line (`lineLimit(1)`, `fixedSize`); VoiceOver keeps the exact count. Not checked at 23,117 photos on a device.
- **A10 Side menu.** A menu icon where the gear was opens a leading drawer with Settings and Analytics. The gallery is the root of a `NavigationStack`, so the native Back returns to it with its scroll position. The drawer closes on a destination, on the dimmed area or by swiping it left.
- **A01/A08.** Settings (pushed) holds only appearance; Analytics (pushed) shows the existing totals through the shared `DeletionTotalsRows`. Progress keeps its section.
- **A04 Gestures.** Up favorites, down closes, left queues, right skips. A single tap on a half of the photo shows the neighbor in the displayed order (`NavigationTap`); the tap recognizer requires the double tap and the swipe to fail, so neither also fires a tap. Zoomed or scrubbing: no taps. VoiceOver gets Previous Photo and Next Photo custom actions.
- **A05 Animation.** `CardMotion` now follows every axis: horizontal drags move and tilt and reveal the next photo; a down drag moves and shrinks the viewer and an accepted one leaves before the viewer closes; an up drag moves a little (resisted) and an accepted Favorite shows a heart until Photos answers, then the next photo slides in; Skip (swipe or button) now leaves right before its save; taps slide in from their side. All input goes through the same gates, which now include an exiting card. Reduce Motion: no travel, immediate changes.
- **A11 Button state.** Filled heart and filled trash with color and `.isSelected`. The Favorite flag comes from the Photos list (new `isFavorite` read with identifiers and dates, memory only) plus the app's own latest change, dropped when Photos reports that photo changed.
- **A12 Cold start.** `ColdStart.clearAbandonedQueue` runs once per process in the composition (and after a store recovery): one save deletes rows not linked to a deletion and not interrupted, restoring each prior review state. Interrupted rows stay, as chosen. The resume photo is no longer read or written, and a stored one is cleared. Undo was already in memory only.

### S07 r3 interpretations to confirm

1. A single tap waits for a possible double tap (about a third of a second), the standard iOS trade-off for tap plus double-tap.
2. The tap halves follow the screen, not the reading direction, also in right-to-left layouts.
3. After a tap, only the new photo slides in; the old one is replaced at once.
4. iOS may end a backgrounded process on its own; the next launch is then a fresh launch and clears the queue.

### Owner checks on iPhone 13 (S07 r3)

Crowded header with the real library (23,117) and zero, one and 100+ queued, also at a larger text size; drawer and Back keeping the scroll; tap versus swipe versus double tap; drag feel in every direction, the heart, the slide; filled heart and trash, also after a change made in Photos; Home or lock versus quitting from the app switcher.

## What S07 adds (r1 and r2)

- **A01 Settings and background.** A gear right of sort and filter opens a native Settings sheet with six swatches (Near Black #0E0E0E default, Black, Graphite, Deep Purple, Midnight Blue, Forest), a checkmark on the selected one, and an opaque ColorPicker. The choice applies at once to the grid header, grid gutters, viewer canvas and filmstrip backdrop (`\.palette` environment), and is saved in store version 5 (`Preferences.background`, "RRGGBB"; v4 migrates on a copy). Text and controls pick colors with ≥ 4.5:1 contrast; a light background gets dark text. Sheets (Progress, Queue, Settings) keep the fixed dark theme.
- **A02 Sort menu.** A "Sorting" section header; After Queueing stays its own section. Unset advance is now Go to Next Photo; a saved Previous is honored; the boundary fallback is kept.
- **A03 Viewer layout.** Top bar: back chevron, separate Undo, state mark, date, queue badge. One row of icon-only 52 pt buttons: trash ("Queue for deletion"), heart (Favorite), arrow (Skip); then the filmstrip.
- **A04 Gestures.** Left queues, right skips, down favorites (never unfavorites), up returns to the grid without changing anything (blocked while zoomed, scrubbing or mid-transition).
- **A05 Card.** A left drag moves and tilts the photo over the next eligible photo's thumbnail; an accepted queue (swipe or Remove) animates out while the durable write runs, then advances once; a failure brings the card back with the existing error; short or cancelled drags spring back; actions are refused during the transition; Reduce Motion: no tilt, no exit animation.
- **A06 Filmstrip regression.** Cause found by code reading and reproduced in unit tests: filmstrip cells register as non-grid cells (index -1); after a library change purged their images (a favorite or edit makes Photos report the asset as changed; a non-incremental change or generation gap purges all), `requestVisibleAgain()` re-requested grid cells only, so tiles stayed empty placeholders under the green outline. Fixed: visible non-grid cells still in the library are requested again; visible images are evicted last. The Debug fixture now reports favorites as changes, as PhotoKit does. Identity checks, offline options and the unavailable state are unchanged.

- **A07 Queue screen (r2).** Rows separated by spacing (list separators hidden). Thumbnail left, reasons, then an icon-only minus-in-circle "Remove from queue" (44 × 44 pt) immediately left of a square checkbox at the far right. Store behavior was already independent (`toggleSelection` only changes the batch; `removeRow` only takes the row out of the queue and never calls Photos) and is now pinned by unit cases. Delete Selected (N) stays, disabled at zero, still through the Photos confirmation. The "Deleted with Swipe Swipe" line is gone from the queue screen.
- **A08 Statistics (r2).** Settings gains a Statistics section reusing the existing `DeletionTotals` (confirmed deletions only, "About …" estimate, unknown-size line) through a shared `DeletionTotalsRows` view, also used by Progress, which keeps its section.

### Prior-stage behavior changed by S07

S03-A01 (up was Favorite), S03-A04 (down was ignored), S04-A01 (unset advance was previous), P18 (background was deep purple); r2: the S04 queue screen layout (D01) and the queue-screen total from S05-A06. Updated cases: Unit S03/S04 swipe and advance cases, LocalStore schema and migration cases, the S06-A02 action-title case (now a 44 pt target case); UI ActionUITests, PendingUITests, ProgressUITests, ReleaseUITests; new AppearanceUnitTests (14 cases) and RefinementUITests (6 cases, CI only); the S06-A02 key case drops the removed `queue.deletedTotal` string.

### S07 interpretations to confirm with the owner

1. "Gallery header and grid gutters" also covers the access and empty screens; sheets stay on the fixed dark theme.
2. Up-swipe is ignored while zoomed (it pans), while scrubbing and during a queue transition.
3. The revealed photo under the card is the next photo by the active advance direction, from the grid thumbnail cache (no extra full-size request).
4. Only queueing (swipe or Remove) uses the card exit; Skip and Favorite advance as before.
5. Palette contrast was additionally swept over ~140k sampled sRGB backgrounds by a script (worst 4.50:1); this is a design check, not a test run.

### Owner checks on iPhone 13 (S07)

Gear and header fit with Progress, badge, sort, filter; swatch and custom-color readability on light colors (e.g. white, yellow, mid gray); top bar fit with a long date and the badge; icon row size; card drag, tilt, reveal, exit and spring-back feel; Reduce Motion; filmstrip tiles after Remove, Skip, Favorite and Undo on the real library; swipe-up and Back return with the photo in view and filter/sort kept; background persistence across restarts; queue screen without dividers, minus and checkbox placement and tap targets, the selected count while toggling; Statistics in Settings after a real deletion.

## S06 status

**Stage:** S06 r1 · Release verification. Approved 2026-12-03 (docs/specs/APPROVALS.md; spec blob `0e7eba2f2a3328d3cc901faa44a378d9c2672c71`); this supersedes the earlier "stop before S06". **Implemented locally; type-check green** (app Debug and Release, all three test targets, warnings as errors). **Unit tests, Debug build and Release build have not run**: the Claude sandbox still cannot reach CoreSimulator (re-checked 2026-12-03 19:47 and 19:56: `simctl` "Connection invalid"). The owner runs `.local/s06-sim.sh`. **Not release-ready**: iPhone 13, accessibility, Instruments and CI evidence are missing, and S06-A04 needs owner PR approval before any tag.

**S05 logs (checked 2026-12-03 19:47):** none exist. There is no `.local/s05-unit.log` or `.local/s05-build.log`; `.local/s05-sim.sh` was never run. S05 unit and build results are **not verified**; the S06 unit run re-runs every S00–S05 case. The only earlier log remains `.local/s04-unit.log` (run 1, 99 executed, 4 failures in 2 cases, fixed in source). No regression was confirmed that blocks S06.

**Overwritten files (2026-12-03, Claude error):** `apps/ios/SwipeSwipe/Resources/PrivacyInfo.xcprivacy` and `apps/ios/SwipeSwipe/Resources/en.lproj/Localizable.stringsdict` existed as untracked files and were overwritten without being read first. Their earlier contents could not be recovered (no transcript record, no local snapshot). Neither file was in the Xcode project before S06, so neither was built into the app. Both now hold the S06 versions described below; the owner may restore their own copies if they kept them.

**Mode:** local development only. No commits, pushes, PRs, CI runs or release tags (owner, 2026-12-02, repeated 2026-12-03). The local commit `917d371` (S00) stays as it is; S01 to S06 are uncommitted working-tree changes on `feature/s00-native-shell`. Integration and UI tests are deferred to future CI and never run locally.

## What S06 adds

- **Localization (S06-A02):** `Localizable.stringsdict` with English plural forms for every count followed by a noun (progress button, not verified, unknown sizes, reading sizes, photos deleted, Review Again remaining). Counts without a noun use `%@` with locale grouping ("1,234 of 10,000", "1.234" in German). `L10n.format` and `L10n.number` replace every `String(format:)` in app code. "Showing X of Y photos." became "Photos shown: X of Y" so it needs no plural. Dates were already locale-formatted; formatters are now cached per locale and time zone (`FormatterCache`, at most 8 of each, reset past the bound).
- **Dynamic Type and long text (S06-A02):** at accessibility sizes the grid title moves above its controls, the viewer date and Review Again text move to their own rows, and the action buttons show their distinct symbols only, keeping their names for VoiceOver and the Large Content Viewer (long-press). Long texts wrap instead of truncating. The sort, filter and Manage Selection controls gained 44 pt targets; the viewer close button uses a minimum, not a fixed, size.
- **VoiceOver (S06-A02):** each grid thumbnail is named by its date (or "Photo") with its state and, in Largest First, its size as the value. Existing labels for actions, queue badge, filmstrip (adjustable) and viewer image are unchanged.
- **Reduced motion (S06-A02):** double-tap zoom jumps instead of animating when Reduce Motion is on (`ZoomPolicy.animatesZoom`). No other app animation exists (grid scrolling to a photo was already unanimated; system sheets follow the system setting).
- **Right-to-left (S06-A02):** the filmstrip is pinned left to right, because its scrub math and UIKit touch view work in left-to-right points; the rest of the layout mirrors.
- **Privacy manifest (S06-A01):** `PrivacyInfo.xcprivacy`, now in the app target: no tracking, no tracking domains, no collected data; one required-reason API, system boot time (`ProcessInfo.systemUptime` for throttling), reason 35F9.1.
- **Tests:** `ReleaseUnitTests` (11 cases including 1 performance case); `ReleaseUITests` (5 cases, CI only: UI-S06-A01, A02 ×2, A03, A04); `ProgressUITests` gained UI-S05-A03, A05, A06 (CI only). The Debug-only fixture gained a `large` scenario (10,000 synthetic photos) for UI-S06-A03. `GalleryStore.cachedImageCost` exposes the cache size for tests. `ProgressUITests` expectations follow the new "Photos shown" text.
- **Owner helper** `.local/s06-sim.sh` (ignored): unit, Debug build, Release build (`.local/DerivedData-release`), then the synthetic `full` scenario at the largest accessibility text size; `rtl` and `german` launch variants.

### Offline and request audit (S06-A01, code reading 2026-12-03)

| Call | Where | Network |
|---|---|---|
| `requestImage` thumbnails | `PhotoKitLibrary.requestThumbnail` → `thumbnailOptions()` | `isNetworkAccessAllowed = false`, asynchronous, current edit |
| `requestImage` viewer | `requestViewerImage` → `viewerOptions()` (thumbnail options, exact resize) | off |
| `startCachingImages` / `stopCachingImages` preheat | `PhotoKitLibrary.preheat` → `thumbnailOptions()` | off |
| `PHAssetResource.assetResources` sizes | `PhotoKitSizes` | metadata only; no `PHAssetResourceManager` data request exists in the app |
| `fetchAssets` (list, by identifier) | library, sizes, favorites, deletion | local database read |
| `performChanges` favorite and delete | `PhotoKitFavorites`, `PhotoKitDeletion` | local change; iCloud Photos may sync it afterwards, which is OS sync, not an app request |
| Other networking | none: no `URLSession`, `Network`, web views, analytics, logging SDKs or URLs in app code; no third-party code | — |

Runtime evidence (captured network activity on iPhone 13 online and offline) is still required by S06-A01.

### Cache bounds and cancellation (S06-A03)

- Grid: at most 12 active thumbnail requests; a cell that leaves cancels its request; decoded thumbnails are an LRU bounded by 32 MiB and purged on memory warning, background and invalidation. Preheat is bounded to 120 extra cells. New unit case flings through 10,000 synthetic cells and checks the request and cost bounds.
- Viewer: one viewer request at a time; scrubbing previews at most 10 per second plus one trailing request, each superseding and cancelling the previous. New unit case scrubs 1,000 moves across 10,000 photos over ten simulated seconds.
- Sizes (S05): scanned in batches of 128, cancelled on any order or scope change.
- Regression found and fixed: per-call `DateFormatter` creation would have run for every grid cell once thumbnails were labelled by date; formatters are now cached.

### S06 interpretations to confirm with the owner

1. Only English ships, so "localized" means locale-correct dates, numbers and English plurals; no translation was added. RTL is checked by forcing right-to-left layout with English text.
2. At accessibility text sizes the action buttons drop their visible titles and keep symbols, VoiceOver names and Large Content Viewer, rather than wrapping into a taller bar.
3. The filmstrip keeps left-to-right direction under RTL (like a timeline scrubber) instead of mirroring.
4. The privacy manifest declares only the system boot time API. Core Data's own file access is the framework's responsibility, not the app's declaration.
5. S06-A04 license: D11 (MIT proposed) is not approved, so no LICENSE file was added. There is no third-party code, so there are no third-party notices; the synthetic fixtures are generated by the repository's own scripts.

## Evidence (S06)

| Step | Result |
|---|---|
| Approval | Recorded 2026-12-03 in docs/specs/APPROVALS.md; spec blob and SHA-256 match the committed blob. |
| `./scripts/check kit` | Pass before and after changes (Claude session). |
| Type-check (`swiftc -typecheck`, iOS 16.2 simulator SDK, target iOS 16.0, strict concurrency targeted, warnings as errors) | App Debug **pass**, app Release **pass**; unit, integration and UI test sources **pass**. Not a build or a test run. |
| `plutil -lint`, `xcodebuild -list` | `project.pbxproj`, `Localizable.strings`, `Localizable.stringsdict`, `PrivacyInfo.xcprivacy` valid; project parses with 4 targets; 4 files newly registered (manifest and plurals in the app's resources, 1 unit and 1 UI test file). |
| Unit red | **Not observed**, as in S01–S05: the sandbox cannot run XCTest. |
| Owner run attempt (`.local/s06-sim.sh`, 2026-12-03 ~20:32; checked by Claude 20:35) | **Incomplete, no test result.** `.local/s06-unit.log` shows Xcode compiling and linking all four targets (app, unit, integration, UI; Debug, iPhone 14 simulator, warnings as errors) with 0 errors, then ends before "Testing started": no `Test Case` line, no `** TEST` line, no exit line. `.local/s06-run.txt` is empty. Neither file changed over a further minute, so the run stopped or hung before XCTest launched. No build or test failure to fix. **Re-checked 2026-12-03 20:42:** unchanged. The activity log `.local/DerivedData/Logs/Build/C988D15D-….xcactivitylog` ends "Build succeeded"; the result bundle `Test-SwipeSwipe-2026.12.03_8-32-22-+0100.xcresult` holds only `Staging` (never finalized). `.local/s06-run.txt` was created 20:41:43 and is still 0 bytes: that later run printed nothing, not even the script's first `Simulator:` line, so it stopped at or before `xcrun simctl list` (or was interrupted) and did not reach `check unit` (the unit log was not rewritten). Both attempts stall at the simulator service, not in Swift code. Actual counts: 0 tests executed, 0 failures; `.local/s06-build.log` and `.local/s06-release.log` do not exist (Debug `check build` and the Release build never ran). Claude re-ran `swiftc -typecheck` (iOS 16.2 simulator SDK, strict concurrency targeted, warnings as errors): app Debug, app Release, unit (9 files, 128 test functions), integration and UI sources **pass**. |
| Unit run | **Pending (owner).** 128 cases expected (24 action, 25 gallery, 14 insights, 18 local store, 15 pending, 11 release, 6 shell, 15 viewer; 3 are performance cases). Includes the S04 and S05 re-runs. |
| Debug build, Release build | **Pending (owner)** via `.local/s06-sim.sh`. |
| Integration, UI, lint, CI | Deferred to future CI. Not run. Written for S06: UI-S06-A01, A02 (2), A03, A04; written for S05 on 2026-12-03: UI-S05-A03, A05, A06. A01, A03 and A04 are simulator proxies and do not replace device network capture, Instruments, license or PR approval. Type-check 2026-12-03 20:48 (iOS 16.2 simulator SDK, target 16.0, strict concurrency targeted, warnings as errors): app Debug, app Release and UI test sources **pass**. |
| Performance protocol (docs/quality/PERFORMANCE.md) | **Not run.** Synthetic unit `measure` cases exist (S05 arrangement 50k/100k, S06 labelling 10k); their numbers come with the owner unit run, simulator only. The iPhone 13 protocol (10k library, five cold launches, frame-time p95, adjacent-photo p95, memory over 1,000 swipes, airplane mode, memory pressure) is owner device work. |
| Release readiness | **Pending.** Needs iPhone 13 evidence, CI integration and UI results, the license decision, and owner PR approval (S06-A04). No production claim from simulator evidence. |

### Owner checks (S06)

After `.local/s06-sim.sh` is green, on the simulator (synthetic `full`, largest text size):
1. Grid title sits above the controls; nothing is clipped; long-press the Skip symbol in the viewer shows "Skip".
2. `.local/s06-sim.sh rtl`: layout mirrors; dragging the filmstrip left still moves forward.
3. `.local/s06-sim.sh german`: viewer dates read like "5. März 2024"; counts group as "1.234".

iPhone 13 (Release build, synthetic or owner-chosen test library, never private media in traces):
1. Online and airplane mode: browse, favorite, queue and delete; capture network activity (for example, an Instruments Network trace or the App Privacy Report) and confirm no app-initiated connections; note iCloud Photos sync separately.
2. VoiceOver: every control in the grid, viewer, queue and Progress screens is announced by name; focus order runs header → grid, and close → photo → filmstrip → actions.
3. Largest accessibility text size, Bold Text and Reduce Motion: every screen usable; double-tap zoom jumps.
4. Performance protocol from docs/quality/PERFORMANCE.md with a 10k library: record cold-launch p95, frame-time p95, adjacent-photo p95, memory after 1,000 swipes, thermal state.

## S05 status

S05 r1 approved and implemented 2026-12-03; seven interpretations confirmed by the owner. Unit run and build never executed (see S05 logs above). Every S03, S04 and S05 manual check is pending.

## What S05 adds

- **Domain** `Domain/Insights.swift`: `LibraryScope` (all, latest N; strict input parsing: ASCII digits, positive, fits `Int`; unusable stored values mean all), `ByteEstimate` (known bytes, unknown), `LibraryArrangement` (scope first: newest N by creation date, undated as oldest, identifier ties; then display order; largest first is known estimates descending, unknown or unread last, then newest date, then identifier, keys read once per sort), `SizeScan` (in-scope, not-yet-read IDs only, batches of 128, invalidation by changed IDs or all), `Residency` and `ReviewProgress` (each photo counts once: queued, reviewed, unavailable or remaining; remaining includes unverified), `ReviewAgainPass` (frozen ordered reviewed and not queued IDs, consumed once, next unvisited forward then earlier), `DeletionTotals`, `ByteText`. `DateOrder` is renamed `DisplayOrder` and gains `largestFirst` (stored "largest").
- **Ports:** `LibrarySnapshot` gains scope, available count, sizes, pending size count and a rearrangement flag; `AssetSource.activate(order:scope:)` and `setScope`; `LocalState.scope` and `LocalStateStore.save(scope:)`; `DeletionPerformer.byteEstimates`; `QueueStore.recordDeletion(…estimates:…)` and `deletionTotals()`.
- **Store** model version 4: `Preferences.scopeN`, `Item.byteEstimate`, `Totals.knownBytes` and `Totals.knownSizeCount`. Unknown size count is `deletedCount − knownSizeCount`, so every deletion recorded before version 4 stays unknown. Migration from 1, 2 or 3 on a verified copy (version 3 kept as built). `finishDeletion` adds only the journaled estimates of credited photos, in the same save, once.
- **Photos adapter:** scope and arrangement in `publish`; while Largest First is shown, a scan reads `PhotoKitSizes` (primary still `PHAssetResource` size from metadata, no image data, no request) for in-scope photos without an estimate, in batches of 128, each its own queue item so rendition requests interleave, cancelled by any order or scope change, publishing at most twice a second and once at the end. Changed, removed or revoked photos lose their estimates; a non-incremental change drops all. `PhotoKitDeletion.byteEstimates` snapshots estimates for the journal.
- **GalleryStore:** scope (persisted, anchor kept), available count, sizes and pending count from snapshots; arriving estimates keep the first visible photo in view.
- **ViewerStore:** in-memory residency facts from viewer requests (final local image, or unavailable), cleared for invalidated photos and on revoke; `onClosed` and `onLibraryChanged` hooks.
- **ActionStore:** Review again (`startReviewAgain`, `reviewAgainRemaining`, notices `reviewAgainFinished` and `nothingToReviewAgain`); Skip, Favorite and Queue consume the photo and move within the pass; closing the viewer ends it. After every snapshot, an Undo whose photo is no longer shown is dropped.
- **PendingStore:** journals byte estimates read after the capability check and before the access recheck; publishes `totals`; `isAccessible` gates row media.
- **InsightsStore / InsightsView** `Features/Insights/`: the Progress screen (grid header button with the remaining count): scope (All Photos / Latest with Apply, rejection message, "Showing X of Y", clamped note), progress (left to review with the unverified part, reviewed, queued, not on this iPhone, Review Again), and Deleted with Swipe Swipe (count, "About X" estimate or Unknown, unknown-size count, footer saying it is an estimate and space is not freed right away). Progress is recomputed 150 ms after changes.
- **Views:** Largest First in the sort menu; size caption on each grid thumbnail in Largest First ("2.4 MB" or "Size unknown"); "Reading photo sizes… N to go"; "Review Again · N left" in the viewer bar; queue rows show media only after Photos confirmed the photo is accessible.
- **Fixture** (Debug): scope, arrangement and synthetic sizes (every sixth photo unknown) in `full` and the other scenarios; byte estimates for the synthetic deletion.
- **Tests written:** `InsightsUnitTests` (14 cases incl. 2 performance cases), 3 store cases in `LocalStoreUnitTests`, `ProgressUITests` (3 UI cases, CI only), `Integration-S05-A02` (CI only). Shared test doubles updated; `ViewerFixture.publish` arranges like the adapter.

### Prior-stage code changed by S05

- `DateOrder` → `DisplayOrder` everywhere (app, unit, integration, UI tests). Behavior of newest and oldest is unchanged.
- `RootView`, `GalleryView`, `AppRoot`, `AppComposition.makeRoot` take the insights store; `Integration-S00-A03` passes it. The queue sheet is attached through a background view so two sheets can coexist.
- `Unit-S02-A04 modelHoldsNoImageData` lists the four version 4 attributes and checks version 3 is kept as built.
- Queue rows (S04) show a placeholder until the row check finds the photo, instead of requesting a thumbnail at once.

### S05 interpretations

The owner confirmed all seven as written on 2026-12-03 ("I confirm the seven S05 interpretations as written"; recorded in docs/specs/APPROVALS.md).

1. **Size source.** An estimate is the primary still resource size from Photos metadata (`PHAssetResource`, key `fileSize`, read only when the resource answers it; there is no public API). It is read only while Largest First is shown, only for in-scope photos, in batches. "No whole-library byte scan" is read as: no image data is ever read, and nothing outside the scope. Risk: an undocumented key; if Photos stops answering it, every size becomes unknown, nothing crashes.
2. **Where sizes show.** Only on grid thumbnails while Largest First is selected, plus the deletion estimate on the Progress screen. The viewer stays date only (P14).
3. **Settings place.** Scope, progress, Review Again and totals share one Progress screen opened from the grid header; sort and the after-queueing setting stay in the sort menu. No separate settings screen.
4. **Progress meanings.** Queued photos count as queued, not reviewed. "Not on this iPhone" means unreviewed photos whose viewer image Photos reported unavailable; "not verified" means remaining photos whose viewer image has not loaded in this launch. Thumbnails do not count. These facts are kept in memory only, so they reset at relaunch.
5. **Review Again.** Covers reviewed, not queued photos of the current scope in the displayed order. Skip, Favorite and Queue each consume the photo and go to the next unvisited one (forward, else an earlier unvisited one); the after-queueing direction does not apply inside the pass. Leaving the viewer ends it; photos that arrive during the pass are left for normal browsing.
6. **Undo and changes.** An Undo is dropped when its photo stops being shown: removed, revoked, or outside a new scope. Edits keep it (Undo rereads Photos when used).
7. **Size totals storage.** `knownBytes` and `knownSizeCount` instead of an `unknownSizeCount` field (docs/ARCHITECTURE.md): unknown is derived, so no migration step has to backfill it.

## Evidence (S05)

| Step | Result |
|---|---|
| Approval | Recorded 2026-12-03 in docs/specs/APPROVALS.md; spec blob and SHA-256 match the committed blob. |
| `./scripts/check kit` | Pass before and after changes (Claude session). |
| Type-check, `swiftc -typecheck`, iOS 16.2 simulator SDK (target iOS 16.0), Swift 5, strict concurrency targeted, warnings as errors | App Debug **pass**, app Release **pass**; unit, integration and UI test sources against an emitted testable module **pass**. Type-checking is not a build or a test run. |
| `xcodebuild -list`, `plutil -lint` | Project parses with 4 targets; `project.pbxproj` and `Localizable.strings` valid; 6 new files registered (4 app, 1 unit, 1 UI). |
| Build attempt from the Claude sandbox | Blocked, as before: CoreSimulator XPC "Connection invalid". Not a code result. |
| Unit red | **Not observed.** Tests and implementation were written in the same pass; the sandbox cannot run XCTest. Process gap, as in S01–S03. |
| Unit run | **Pending (owner).** 117 cases expected (24 action, 25 gallery, 14 insights incl. 2 performance, 18 local store, 15 pending, 6 shell, 15 viewer). Includes the S04 re-run. |
| Build | **Pending (owner).** |
| Integration, UI, lint, CI | Deferred to future CI. Not run. Written: `Integration-S05-A02` and `ProgressUITests` (3). Not written: UI-S05-A03, A05, A06. |
| Performance gate (sorting 50k/100k metadata off main, peak memory, cancellation latency) | **Not measured.** `testPerfS05_*` measure clock and memory for the pure arrangement at 50k and 100k (results come with the owner unit run; simulator only). Cancellation latency is bounded by one batch of 128 by construction, not measured. Risk: reading resource metadata may cost about a millisecond per photo on device, so a 100k library could take minutes to fill in; estimates appear progressively. |

### Owner demo (S05), after `.local/s05-sim.sh` is green

1. The app opens the synthetic `full` scenario (240 photos). Tap the chart button in the grid header: Progress shows "Showing 240 of 240 photos".
2. Choose **Latest**, type `0`, tap Apply: the rejection message shows and the count stays. Type `12`, Apply: "Showing 12 of 240". Type `500`: the clamped note shows. Choose **All Photos**: 240 again.
3. Latest 12, then sort menu → **Largest First**: each thumbnail shows its size; photos 5 and 11 show "Size unknown" at the end.
4. Open a photo, tap **Skip**, go back to the grid. Progress → **Review Again**: the skipped photo opens with "Review Again · 1 left"; Skip ends the pass on the grid. The deleted total does not change.
5. Queue two photos and delete them from the queue: Progress shows the deleted count and "About X", with an unknown-size count if photo 5, 11, 17… was among them.
6. Optional: `.local/s05-sim.sh launch` for the real seeded library (sizes from Photos metadata; first launch migrates the store to version 4) and the pending S03/S04 checks.

## What S04 adds

- **Domain** `Domain/DeletionQueue.swift`: `AdvanceDirection` (previous default, next), `PendingEntry`, `DeletionCheck` (deletable with Live flag, read-only, missing), `DeletionResult` (deleted IDs, cancelled, failed), `DeletionOutcome`, ports `DeletionPerformer`, `QueueStore`, `LocalStoreHealth` and `StoreCondition`. `ReviewAction.queue`; the classifier maps a dominant left swipe of 60 pt or more to it; `ReviewTraversal.previous`.
- **Store** model version 3: `Pending` (assetID unique, previousReview, addedAt, operationID indexed, interrupted) and `Totals` (deletedCount; not `deleted`, which key-value coding resolves to `NSManagedObject.isDeleted`); `Preferences.reviewDirection`. Migration from version 1 or 2 on a verified copy, comparing every row of every source entity. Queueing inserts the row and marks the photo reviewed in one save; removal deletes the row and restores the earlier review state in one save, refused while Photos answers for that row. `recordDeletion` journals the immutable ID set and links the rows; a second journal for a linked row is refused. `finishDeletion` saves outcome, rows, reviews and totals in one save, credits only journaled IDs Photos confirmed, and credits nothing when the operation is already finished. At open, a deletion still pending becomes interrupted: its rows go back to the queue marked interrupted, nothing is credited, nothing is replayed.
- **ActionStore**: Queue through the shared reducer and gates. It checks access and Photos delete capability, refuses read-only or missing photos without Try Again, saves, installs the Undo with the prior review state, plays one haptic, and moves to the adjacent unreviewed photo in the preferred direction, the opposite one at a boundary, or the grid ("All photos reviewed."). Already queued: moves on, no new Undo. Undo is now one record for either a favorite change or a queue toggle (D02); queue Undo restores row and review in one save and returns to the photo, from the viewer or the grid. Skip keeps the Undo. A committed deletion clears the Undo. Back in the foreground, the Undo is kept only if it still applies. No action runs while a deletion runs.
- **PendingStore** `Features/Pending/PendingStore.swift`: the queue, totals, row checks, selection and commit. Opening the queue checks every row; deletable rows start selected, read-only and missing rows stay with reasons and can be removed. Delete Selected rechecks access, rechecks capability, rechecks access, journals, then asks Photos; a second press is ignored until Photos answers. Cancel or failure releases the rows, keeps the queue and selection, counts zero and offers Try Again. A local save failure after Photos answered offers Try Again that completes only the local write.
- **PhotoKitDeletion**: `canPerform(.delete)` and `.photoLive` per asset on a fresh fetch; one `PHAssetChangeRequest.deleteAssets` request per commit, so Photos shows its own confirmation; only assets still found are reported as deleted; user cancellation is recognized in both Photos and Cocoa error domains.
- **Views**: Queue button (trash, "Queue for Deletion" to VoiceOver) in the action bar, swipe hint, queued mark in the viewer and on grid thumbnails, count badge in the grid header and viewer bar, the queue screen (select, remove, Live Photo warning, Delete Selected, deleted total, messages with Try Again), and "After Queueing: Go to Previous / Next Photo" in the grid's sort menu. `Theme.danger` (coral, contrast tested).
- **Fixtures** (Debug only): synthetic deletion with read-only and Live photos, scenarios `cancelDeletion` and `migrationFailed` (a real version 1 store whose migration check fails until Try Again).

### S03 owner decisions implemented (2026-12-03)

- **Failed migration:** `StorageStore` shows "Swipe Swipe couldn't update its saved progress…" with Try Again in the grid and the viewer. The original store is never reset or replaced by an unverified copy; Try Again migrates a copy again and, once it opens, the app reloads sort, reviews, queue and setting without relaunching. An unreadable store keeps the S02 behavior (defaults, file untouched, no message).
- **Undo whose local write fails:** the shown state stays the stored state (the photo stays reviewed if its mark was not removed). The message says Photos was restored and what remains. Try Again completes only the journaled local write (`finishIntent` with the original operation), never asks Photos again, and plays the one haptic when it succeeds. Dismissing records nothing: the journal entry stays unfinished and ends as interrupted at the next launch. This replaces the earlier review-only retry, and `ReviewStore.clearReviewed` is removed.

### S04 interpretations

The owner confirmed all seven as written on 2026-12-03 ("I confirm the seven S04 interpretations as written"; recorded in docs/specs/APPROVALS.md).

- The after-queueing setting lives in the grid's sort menu, since no settings screen is approved.
- Queueing marks the photo reviewed (the spec's "prior review state" restores it), so Skip and Favorite pass over queued photos.
- Queueing requires current Photos access and a deletable photo; a read-only photo is refused with an explanation and no Try Again.
- Removing a row on the queue screen restores its review state but does not install an Undo, and drops an Undo that pointed at that photo.
- The Live Photo warning shows when the selection includes a Live Photo, on the queue screen above Delete Selected; there is no extra in-app confirmation before the system one.
- Only the deleted count is kept (Totals.deletedCount); no size estimate (S05).
- After a confirmed deletion, review rows of the deleted photos are removed with their queue rows.

## Evidence (S04)

| Step | Result |
|---|---|
| `./scripts/check kit` | Pass before and after changes (Claude session) |
| Type-check, `swiftc -typecheck`, iOS 16.0 simulator SDK, Swift 5, strict concurrency targeted, warnings as errors | App Debug **pass**, app Release **pass**; unit, integration and UI test sources against an emitted testable module **pass**. Type-checking is not a build or a test run. |
| `plutil -lint` | `project.pbxproj` and `Localizable.strings` valid; 7 new files registered (5 app, 1 unit, 1 UI) |
| Unit red | Observed only for the store total (run 1, defect 2). Other new cases were written with the implementation; red not observed. |
| Unit run 1 (owner, `.local/s04-sim.sh`, iPhone 14 / iOS 16.2, 2026-12-03) | **Red: 99 executed, 4 failures in 2 cases** (`** TEST FAILED **`, exit 65; launch skipped). (1) `testUnitS02A04_modelHoldsNoImageData`: its entity, attribute and type lists were not updated for model version 3 (test fix; `integer64` allowed for the count). (2) `testUnitS04A05_deletionJournalCreditsConfirmedIDsOnce`: the total read back 0 after crediting 1, because the attribute was named `deleted`, which key-value coding resolves to `NSManagedObject.isDeleted` (product defect; renamed `deletedCount`, never shipped, so no migration needed). All other 97 cases, including every S00–S03 case, passed. Log `.local/s04-unit.log`. |
| Verification pass (Claude, 2026-12-03 evening) | Code read against S04-A01 to S04-A05 and the owner's restatement (queue by left swipe or button, Undo, queue reopens after restart, remove rows, Delete Selected through the system confirmation, cancel keeps the queue, credit confirmed deletions once per operation, restart with an unknown outcome reconciles without replay). No product gap found. Added `testUnitS04A05_restartAfterInterruptedCommitReconcilesWithoutReplay` (PendingUnitTests, real Core Data store in a temporary directory, synthetic IDs): journal, end the process, reopen; rows come back interrupted and unlinked, the missing row shows its reason and is removable, nothing is requested from Photos and nothing is credited until the user presses Delete Selected, then one credit that survives a reopen. Red not observed (written after the implementation). |
| Type-check after the verification pass | `./scripts/check kit` pass. `swiftc -typecheck` (iOS 16.2 simulator SDK, Swift 5, strict concurrency targeted, warnings as errors): app Debug **pass**, app Release **pass**, unit, integration and UI sources against an emitted testable module **pass**. |
| Build attempt from the Claude sandbox | `xcodebuild … -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO`: **BUILD FAILED** in Build Preparation; the only errors are CoreSimulator XPC "Connection invalid" (sandbox). Not a code result. |
| Unit run 2 | **Pending (owner)** after the fix; 100 cases expected (24 action, 25 gallery, 15 local store, 15 pending, 6 shell, 15 viewer). |
| Build | **Pending (owner).** |
| Integration, UI, lint, CI | Deferred to future CI. Not run. `PendingUITests` (4 cases) added. |
| Performance gate (queue save, selection frame time, no blocked main thread during the system request) | **Not measured.** The Photos request is async off the main actor by construction; frame times need Instruments. |

## S03 status

**S03 status:** S03 r1 · Review actions. Approved 2026-12-02 (docs/specs/APPROVALS.md; spec blob `b5270b6019e72c4c507408aff266451fe323ae70`). **Local unit tests green (73/0) and build green** (owner run 2026-12-02, iPhone 14 / iOS 16.2, `.local/s03-sim.sh`). Owner simulator demo 2026-12-03: **Skip, Favorite by up swipe and Undo worked, and Photos shows the favorite: verified.** Both apply to the code **before** the 2026-12-03 spec-review fixes, which changed the Undo, Try Again and permission paths. **Unit re-run after the fixes: green, 79/0; build green** (owner, 2026-12-03). Repeat demo on the fixed code (owner, 2026-12-03): **up-swipe Favorite and Undo worked, and Photos no longer shows the favorite after Undo: verified.** Try Again (`fixture rejectFavorite`) is still pending. Other S03 manual checks are pending (listed under Evidence). **S04 is not approved; do not start it.**

**S02 status:** local unit (51/0) and build green. Owner simulator check 2026-12-02 (iPhone 14, iOS 16.2): **dragging the filmstrip updates the main photo, and releasing keeps the selected photo: verified.** Every other S02 manual check (open, zoom, filmstrip tap, sort, relaunch/resume) is **pending**.

**S01 status:** local unit and build green. Manual permission checks (grant, limited + Manage Selection, denied → Open Settings) are **pending**.

## What S03 adds

- **Domain** `Domain/ReviewActions.swift`: `ReviewAction` (skip, favorite), `SwipeClassifier` (dominant axis, 60 pt threshold, ties within 1 pt ignored, down and left ignored), `ReviewTraversal` (next unreviewed after the current photo in the displayed order; no wraparound), ports `FavoriteMutator`, `ReviewStore`, `ActionFeedback`, journal values `FavoriteIntent`, `IntentOutcome`, `ReviewChange`.
- **ActionStore** `Features/Actions/ActionStore.swift` (MainActor): the shared reducer for swipes and buttons. It acts only on an idle, fit-scale viewer that is not scrubbing; one action at a time, and everything else is ignored while it runs. Skip saves the review synchronously, then advances, keeping the prior Undo. Favorite checks permission, reads the current flag, checks permission again right before the change, treats an existing favorite as a reviewed no-op (no Photos write, no new Undo), else journals the intent, asks Photos (a photo Photos marks as not editable fails without Try Again), then saves the outcome and the review in one save before advancing. Rejection stays on the photo with Try Again and an unchanged review. Undo (latest successful favorite only) checks permission, rereads the flag, refuses on mismatch or a missing photo (conflict, Undo dropped), checks permission again, journals, restores the former flag in Photos, then saves the journal outcome and the review change in one save and returns to the photo, from the viewer or the grid. The Photos change and the save are two steps, not one atomic change: if the save fails after Photos is restored, the app returns to the photo with an error and a Try Again that only clears the review (idempotent), with no haptic until it succeeds. A rejected Undo keeps Try Again; an Undo on a photo that cannot be edited is dropped. Try Again shown on the grid reopens the photo first; a Try Again that cannot act is cleared. One success haptic per accepted action, none on failure. After the last unreviewed photo the viewer returns to the grid with "All photos reviewed."
- **Views**: `ActionBar` (Undo, Skip, Favorite; disabled when a swipe would be ignored), failure banner with Try Again/Dismiss, swipe hint, reviewed check mark in the viewer bar, grid notice with Undo. `ZoomingScrollView` gains a one-finger pan for fit-scale swipes (own delegate object; cancelled by pinch or zoom) and reports zoom changes.
- **Photos adapter** `Platform/Photos/PhotoKitFavorites.swift`: fresh fetch per read; `canPerform(.properties)` then `performChanges { isFavorite = value }`. No image data, no deletion, no network.
- **Local store**: model version 2 adds Review(assetID unique, reviewedAt), Operation(uuid unique, kind, status, createdAt), Item(operationID + assetID unique, priorFavorite, intendedFavorite; indexed by operation). Review and journal writes are synchronous (`performAndWait` + save, rollback and throw on failure). A version 1 store is migrated on a copy inside the excluded store directory with an inferred mapping, every version 1 row is compared, and the result is swapped in with `replacePersistentStore`; any failure leaves the original untouched (status `migrationFailed`, defaults, retried next launch). An unknown schema is never touched. On open, finished journal entries are removed and unanswered ones become `interrupted` tombstones (removed on the next open); an interrupted change is never repeated automatically.
- **Debug fixtures**: `FixtureLibrary` implements favorites in memory (`fixture-2` starts as a favorite); new scenarios `rejectFavorite` and `few` (3 photos).

### Prior-stage code changed by S03

- `AppRoot` holds an `ActionStore`; `AppComposition.makeRoot` takes `mutator`, `reviews` and `feedback`. `RootView`, `GalleryView` and `ViewerView` take the action store.
- `ViewerStore.show(_:)` added; `selectFromFilmstrip` now calls it (same behavior).
- `CoreDataLocalStore.modelVersion` is `"2"`; `Unit-S02-A04 modelHoldsNoImageData` now lists the S03 entities and allows string, date, UUID and Boolean attributes only.
- `Integration-S00-A03` passes the action store to `RootView`.

### S03 interpretations

The owner confirmed all four as written on 2026-12-03: the first three ("I confirm the three S03 interpretations as written"), then the diagonal tie ("I confirm the 1 pt diagonal tie as written").

- "Next unreviewed" means the next unreviewed photo **after** the current one in the displayed order. When none follows but earlier photos are unreviewed, the viewer returns to the grid with "No unreviewed photos follow in this order" (no wraparound, per "do not loop"). **Confirmed 2026-12-03.**
- Skip and Favorite buttons follow the same gate as the swipes, so they are disabled while zoomed or scrubbing. **Confirmed 2026-12-03.**
- "Haptic when enabled" means the iOS system haptics setting; no app setting is added (D07 not approved). **Confirmed 2026-12-03.**
- A diagonal tie is a difference under 1 pt between the axes. **Confirmed 2026-12-03.**

## Evidence (S03)

| Step | Result |
|---|---|
| `./scripts/check kit` | Pass before and after changes (Claude session) |
| Type-check, `swiftc -typecheck`, iOS 16.0 simulator SDK, Swift 5, strict concurrency targeted, warnings as errors | App Debug **pass**, app Release **pass**; unit, integration and UI test sources against an emitted testable module **pass**. Type-checking is not a build or a test run. |
| `xcodebuild -list` / `plutil -lint` | Project parses with 4 targets; 6 new files registered; `Localizable.strings` valid |
| Unit red | **Not observed separately.** Tests and implementation were written in the same pass; the sandbox cannot run XCTest. Process gap, as in S01 and S02. |
| Unit run (owner, `.local/s03-sim.sh` → `./scripts/check unit`, iPhone 14 / iOS 16.2) | **Green: 73 executed, 0 failures** (18 action + 25 gallery + 9 local store + 6 shell + 15 viewer), `** TEST SUCCEEDED **`, exit 0, first run. 0 warnings in the log. All S00, S01 and S02 unit cases re-ran green (their integration and UI cases did not run). Log `.local/s03-unit.log`. Ran before the spec-review fixes. |
| Unit re-run after the spec-review fixes (owner, `.local/s03-sim.sh unit`, iPhone 14 / iOS 16.2, 2026-12-03 14:36) | **Green: 79 executed, 0 failures** (23 action + 25 gallery + 10 local store + 6 shell + 15 viewer), `** TEST SUCCEEDED **`, exit 0. 0 warnings. The log's 4 CoreData `(26)` error lines come from `testUnitS02A04_unreadableStoreIsKeptAndDefaultsApply` (non-database file on purpose), which passed. Unit red for the new cases was not observed. Log `.local/s03-unit.log` (overwrites the 2026-12-02 log). |
| Build after the spec-review fixes (owner, `.local/s03-sim.sh build`, 2026-12-03 14:42) | **Green:** `** BUILD SUCCEEDED **`, exit 0, 0 warnings, 0 errors (warnings are errors). Log `.local/s03-build.log` (overwrites the 2026-12-02 log). |
| Repeat owner demo on the fixed build (`.local/s03-sim.sh launch`, iPhone 14 / iOS 16.2, 2026-12-03) | **Verified by the owner:** Favorite by up swipe and Undo worked; after Undo the system Photos app no longer shows the photo as a favorite. **Pending:** Try Again from the viewer and the grid (`fixture rejectFavorite`), plus the earlier pending list. |
| Build (owner, `./scripts/check build`) | **Green:** `** BUILD SUCCEEDED **`, exit 0, 0 warnings (warnings are errors). Log `.local/s03-build.log` |
| Simulator demo (owner) | App installed and launched. Screenshot `.local/s03-demo-launch.png` (checked by Claude): access explanation with one Continue button, because Photos access on this simulator was still not determined. Store migration on the real store: **pending** (not observed). |
| Owner demo (2026-12-03, iPhone 14 / iOS 16.2) | **Verified by the owner:** Skip advanced; Favorite by up swipe advanced; Undo returned to the photo; the system Photos app shows the favorite after the second up swipe. **Pending:** right-swipe Skip, the Favorite button, ignored swipes (down, short, diagonal, zoomed, scrubbing), rejection with Try Again (`fixture rejectFavorite`), all-reviewed return to the grid (`fixture few`), Undo conflict, carry-over of S02 sort and resume after migration, haptics. |
| Integration, UI, lint, CI | Deferred to future CI. Not run. |
| Performance gate (1,000 decisions, steady ≤200 MiB, no sustained growth) | **Not measured.** Needs Instruments on a device. |

### Spec review (spec-reviewer, 2026-12-03)

First pass: no blockers, 2 major, 7 minor, 1 nit. Resolutions (type-check passes for the app in Debug and Release and for all test targets; **not yet run**):

| # | Finding | Resolution |
|---|---|---|
| 1 | Major, A03/A04: Undo whose review save fails left the review wrong, had no retry and still played the haptic | Fixed: no haptic on that path; new `Retry.clearReview` with an idempotent `ReviewStore.clearReviewed`; haptic once the clear succeeds. Unit `undoReviewSaveFailureHasNoHapticAndRetryClearsTheReview`, store case extended. |
| 2 | Major: migration failure untested and not surfaced | Test seam (`verify` on `migrateVersion1`) and unit `failedMigrationVerificationKeepsTheOriginalStore` (original bytes kept, working copy removed, still version 1). **Not fixed:** an in-app "store unavailable" state is new UI outside S03's text; owner decision. Real-store migration still pending. |
| 3 | Minor: permission checked once, before an await | Fixed: checked again right before the journal and the Photos change, for Favorite and Undo. Units `accessRevokedWhilePhotosIsReadNeverWrites`, `undoWithoutAccessOrOnAnUneditablePhotoNeverWritesAgain`; event-order assertion updated. |
| 4 | Minor: interrupted journal entries are never reconciled | Documented as S03 behaviour: if the app ends after Photos applied a favorite but before the save, the photo is a favorite, unreviewed, and that Undo is lost; the next up swipe takes the already-favorite path and marks it reviewed. No automatic repeat. No extra test. |
| 5 | Minor: Retry offered when the photo cannot be edited | Fixed: `FavoriteWriting.notEditable` gives no Try Again (Undo dropped). Unit `notEditablePhotoOffersNoRetry` and the Undo case above. |
| 6 | Minor: Try Again does nothing when the viewer cannot act | Fixed: from the grid it reopens the photo; otherwise it clears the message. Unit `retryFromTheGridReopensThePhotoOrClears`. |
| 7 | Minor: gesture layer and tie rule not proven | Classifier boundary cases added (61/60 acts, 60.5/60 ties). The recognizer and `SwipeGate` stay unproven until CI UI runs; the classifier is the proof of the tie rule. |
| 8 | Minor: evidence overstated | Reworded: Undo is two steps, not atomic; prior-stage re-runs were unit only; demo step 4 no longer claims a cleared heart. COVERAGE notes the restored flag in Photos was not verified. |
| 9 | Minor: unit red, CI, integration, UI, memory gate | Unchanged, recorded open. |
| 10 | Nit: grid-count assertions proved nothing | Now assert the skipped photo is in the list and the full order is unchanged. |

Recheck (same reviewer, 2026-12-03): 1, 3, 5, 6, 8 and 10 resolved; 2 and 7 partly (as above; also no test drives `init` to `.migrationFailed`, no test makes the migration itself throw, and the byte check covers the main file only); 4 accepted; 9 open. New from the fixes, resolved the same day (type-checked, not run):

| # | Finding | Resolution |
|---|---|---|
| N1 | Minor: Try Again from the grid could reopen the photo and then clear itself because a zoom from before closing was still recorded | Reopening resets the zoom state to fit scale. Covered in `retryFromTheGridReopensThePhotoOrClears`. |
| N2 | Minor: dismissing the reviewed-mark failure, or quitting first, leaves the photo reviewed for good | **Recorded as a gap**, not reconciled (same reasoning as #4). |
| N3 | Minor: header and coverage rows presented pre-fix results as current | Reworded here and in COVERAGE. |
| N4 | Nit: the message did not say Photos was already restored | New problem `reviewNotCleared` with its own message; asserted in the Undo save-failure test. |

### Owner demo (after `.local/s03-sim.sh` is green)

1. Tap **Continue** and allow full access (the simulator's Photos access is not determined). Open any photo.
2. Tap **Skip**: the next photo appears and the check mark shows on the skipped one if you go back.
3. Swipe **up** on the photo: the next photo appears (Favorite).
4. Tap **Undo**: the favorited photo returns. The viewer has no favorite indicator; check in Photos (step 5) that it left Albums › Favorites.
5. Swipe up again, then run `.local/s03-sim.sh photos` and check Albums › Favorites in Photos.
6. Optional: `.local/s03-sim.sh fixture rejectFavorite` (rejection + Try Again), `.local/s03-sim.sh fixture few` (all reviewed → grid).

## Host and toolchain (observed 2026-12-02)

| Item | Value |
|---|---|
| macOS | 26.5.2 (25F84) |
| Xcode | 14.2 (14C18), Swift 5.7.2, iOS 16.2 SDK |
| Simulator | iPhone 14 · UDID `34A21B13-5102-4F16-8E8C-5BC92BAAD345` · iOS 16.2 (no iPhone 13 simulator installed) |
| swift-format | Unavailable locally (Xcode 14.2); `./scripts/check lint` is CI only |
| Claude sandbox | Blocks CoreSimulatorService XPC (re-confirmed 2026-12-02: `simctl` gives "Connection invalid"). The owner runs the simulator, build and test commands. No sandbox settings changed, and no host-path exception was granted. |

## What S02 adds

- **Domain** `Domain/Navigation.swift`: `DateOrder` (newest, oldest; unknown stored values fall back to newest; named to avoid Foundation's `SortOrder`), `AssetOrdering` (known dates in the chosen direction, unknown dates last, identifier ascending for ties), `OrderedAssetList` (immutable, O(1) identity lookup), `ZoomPolicy` (fit 1x, double tap 2x, clamp 1–4x, pan only while zoomed), `ViewerDate` (locale long date, no time, nil when unknown), `FilmstripMath`, `AdjacentSelection` (previous survivor in the former order, then next, else grid).
- **Ports** (`GalleryPorts.swift`): `AssetList.date(at:)` and `index(of:)`; `LibrarySnapshot.order`; `AssetSource.activate(order:)` and `setOrder(_:)`; `RenditionLoader.requestViewerImage`; `LocalStateStore`; `ViewerClock`.
- **GalleryStore**: persisted sort, `setSort(_:anchor:)` (anchor is the active photo, else the first visible cell), scroll requests for the grid, snapshot and revocation hooks. A reorder keeps cached thumbnails.
- **ViewerStore** `Features/Viewer/` (MainActor): route, selected ID, filmstrip press/drag/end/cancel with stable identity across library changes, one viewer request at a time with tokens on every callback, scrub previews throttled to 10 requests/s with a trailing request, the final selection unthrottled, resume decided once at the first browsing snapshot (viewer only if the ID is in the authorized snapshot), resume writes debounced 250 ms and flushed on background, removal fallback, edited-photo reload. It has no Photos mutation path.
- **Views**: `ViewerView` (black full-screen viewer, Back to Grid, date only, unavailable/failed message), `ZoomableImageView` (UIScrollView, aspect fit, 1–4x, double tap toggles fit/2x at the tapped point, zoom reset per photo), `FilmstripView` (only nearby cells; the strip follows the finger and the centered item previews; release selects; a tap selects the tapped item; VoiceOver adjustable; UIKit press recognizer so system cancellation is distinguishable). The grid gains tap-to-open and a Sort menu (Newest First / Oldest First). No swipe actions (S03).
- **Photos adapter**: reads identifiers and creation dates only (no image data) on its serial queue, sorts with `AssetOrdering`, publishes reorders as a new generation with nothing invalidated; viewer requests are aspect fit, exact size, local only, current version.
- **Local store** `Platform/Store/CoreDataLocalStore.swift`: Core Data SQLite, model version 1 built in code, entities Preferences(sort) and Resume(assetID), strings only. One private writer context. Directory `Application Support/LocalStore` excluded from backup at creation and rechecked on every open. A store that fails to open is never reset; the app runs on defaults.
- **Debug fixtures**: synthetic dates (descending days, every tenth pair shares a date, every twenty-fifth photo undated), viewer posters, a separate fixture store (`UITestLocalStore`, reset with `-UITestResetState`).

### Prior-stage code changed by S02

- `SwipeSwipeApp` composes an `AppRoot` (gallery + viewer) instead of one store; `RootView` takes both stores and routes to the viewer.
- `PhotoKitAssetList` (lazy PHFetchResult view) is replaced by `OrderedAssetList`: the adapter now reads every identifier and date once per fetch or change to apply S02's order. The grid store stays lazy (Unit-S01-A03 still applies to it). Performance risk recorded below.
- Integration-S00-A03 and Integration-S01-A03 updated for the new composition and `activate(order:)` signature.

## Evidence (S02)

| Step | Result |
|---|---|
| `./scripts/check kit` | Pass before and after changes (Claude session) |
| Type-check, `swiftc -typecheck`, iOS 16.0 simulator SDK, Swift 5, strict concurrency targeted, warnings as errors | App Debug **pass**, app Release **pass**; unit, integration and UI test sources against an emitted testable module **pass**. Errors found and fixed on the way: a main-actor default argument (`SystemViewerClock()`), and `SortOrder` ambiguity with Foundation (renamed `DateOrder`). Type-checking is not a build or a test run. |
| Unit red | **Not observed separately.** Tests and implementation were written in the same pass; the sandbox cannot run XCTest. Process gap, as in S01. |
| Unit run (owner, `.local/s02-sim.sh` → `./scripts/check unit`, iPhone 14 / iOS 16.2) | **Green: 51 executed, 0 failures** (6 S00 + 25 S01 + 15 viewer + 5 local store), `** TEST SUCCEEDED **`, exit 0, first run. Log `.local/s02-unit.log`. The log shows `NSSQLiteErrorDomain (26)` (SQLITE_NOTADB) from `testUnitS02A04_unreadableStoreIsKeptAndDefaultsApply`, which writes a non-database file on purpose; that case passed. All S00 and S01 cases re-ran green. |
| Build (owner, `./scripts/check build`) | **Green:** `** BUILD SUCCEEDED **`, exit 0, 0 warnings. Log `.local/s02-build.log` |
| Combined S01 + S02 walkthrough (owner) | App installed, Photos access reset, launched. Screenshot `.local/s02-demo-launch.png` (checked by Claude): explanation screen, one Continue button, no system alert. Owner check 2026-12-02: filmstrip drag updates the main photo and release keeps the selected photo, **verified**. All other walkthrough steps **pending**. |
| Integration, UI, lint, CI | Deferred to future CI. Not run. |
| Performance gate (adjacent cached render p95 ≤150 ms, frame p95 ≤16.7 ms) | **Not measured.** Needs iPhone 13 Release traces. |

## What S01 added

- **Domain** (no Photos import): `PhotoAccess.swift` (authorization → screen), `GalleryPorts.swift` (AssetID, lazy `AssetList`, `LibrarySnapshot`, rendition outcome/phase, ports), `ThumbnailCache.swift` (deterministic 32 MiB LRU, preheat window).
- **Store** `Features/Gallery/GalleryStore.swift` (MainActor). It explains access once and requests readWrite only from Continue. A request in flight or any status other than notDetermined never prompts. The store refetches status on foreground. Each activation gets an epoch and each snapshot a generation, so stale snapshots, generation gaps and non-incremental changes purge everything. Edits, removals and limited-scope shrink purge only the affected in-memory thumbnails. At most 12 active requests; disappearing cells cancel or dequeue. Each callback is checked by token, so duplicate, late and cancelled callbacks are ignored. An interim degraded image survives an unavailable final. The unavailable/failed list is kept in discovery order with retry. Empty and all-unavailable are separate states. Preheat covers at most 120 extra items, with identical size and options. Background and memory pressure drop decoded images.
- **Photos adapter** `Platform/Photos/`. The fetch is image-only and newest first. It excludes hidden assets, returns burst representatives, and includes user library, cloud-shared and iTunes-synced sources. Thumbnail requests and preheating use `isNetworkAccessAllowed = false`, `version = .current` and opportunistic delivery. The change observer publishes removed and changed IDs, or `nil` for non-incremental changes. Settings and the limited picker open only on the user's tap.
- **UI**: `RootView` (routing, scenePhase, memory warning), `AccessView` (explain/Continue, denied → Open Settings, restricted, unsupported), `GalleryView` (4-column `LazyVGrid` over `0..<count`, Manage Selection in limited mode, unavailable filter, retry overlays).
- **Info.plist**: `NSPhotoLibraryUsageDescription` (build setting + `en.lproj/InfoPlist.strings`), and `PHPhotoLibraryPreventAutomaticLimitedAccessAlert = YES` (merged from `Resources/Info.plist`) so iOS does not re-prompt for limited access.
- **Debug-only fixtures** `App/UITestFixture.swift`: `-UITestScenario <name>` swaps in synthetic ports for CI UI tests and demos of states the simulator cannot produce (cloud-only, restricted, unknown). They are compiled only in Debug and never touch Photos.
- **Synthetic media** `apps/ios/Fixtures/`: a stdlib PNG generator (numbered gradients) and `seed-simulator-photos.sh UDID [COUNT] [--grant]`.
- **CI (written, not run)**: `check.yml` seeds 12 synthetic photos and grants Photos access before `./scripts/check ci`.
- **Theme**: green accent, orange secondary accent and placeholder colors (P18).
- **Removed** `Features/Shell/ShellView.swift`. The first surface is now `AccessView`, which keeps the `shell.title` heading on the purple surface. `ShellContent` remains.

### Prior-stage cases changed by S01

- `Unit-S00-A02 noPermissionPromptOrInactiveControls` used to assert that no Photos usage key exists ("Photos access starts in S01"). It now asserts that add-only Photos and camera keys are absent. Unit-S01-A01 proves the prompt appears only after Continue.
- `UI-S00-A02` launches with `-UITestScenario grantFull` (deterministic undetermined access) and expects exactly one enabled control (Continue) and no system alert.
- `Integration-S00-A03` hosts `RootView` with a fixture store instead of `ShellView`.

### S01 evidence

| Step | Result |
|---|---|
| `./scripts/check kit` | Pass before and after changes (Claude session) |
| Type-check, `swiftc -typecheck`, iOS 16.0 simulator SDK, Swift 5, strict concurrency targeted, warnings as errors | App Debug **pass**; app Release (no `DEBUG`) **pass**; unit, integration and UI test sources against a testable app module **pass**. Two errors were found and fixed on the way (missing `PhotosUI` import; MainActor fixture helpers). Type-checking is not a build or a test run. |
| `xcodebuild -list` | The project parses: 4 targets, shared scheme SwipeSwipe, all 20 Swift files referenced |
| Unit red | **Not observed separately.** Tests and implementation were written in the same pass, and the sandbox cannot run them. Recorded as a process gap. |
| Unit run 1 (owner, `./scripts/check unit`, iPhone 14 / iOS 16.2) | **31 executed, 1 failure**, `** TEST FAILED **`, exit 65. `testUnitS01A03_preheatIsBoundedExcludesVisibleAndUsesRequestSize` line 178. Cause: the assertion was stronger than the design. The store recomputes the preheat window only after a quarter-viewport move, so a newly visible item can stay preheated until the next recomputation. The test also derived state from started-minus-stopped, which miscounts restarted IDs. Fix (repair attempt 1 of 2): the test now asserts the store's actual preheat set (≤120 and inside the window while scrolling; disjoint from visible and exactly the window after a recomputation), and the store documents the threshold. App behavior is unchanged. All S00 cases passed. |
| Unit run 2 (owner, `./scripts/check unit`, iPhone 14 / iOS 16.2) | **Green: 31 executed, 0 failures** (25 S01 + 6 S00), `** TEST SUCCEEDED **`, exit 0. Log `.local/s01-unit.log` |
| Build (owner, `./scripts/check build`, iPhone 14 / iOS 16.2) | **Green:** `** BUILD SUCCEEDED **`, exit 0, 0 warnings in the log (warnings are errors). Log `.local/s01-build.log` |
| Simulator demo (owner, `.local/s01-sim.sh demo`, iPhone 14 / iOS 16.2) | Seeded 60 synthetic photos, reset Photos access, installed and launched (pid 49183). Screenshot `.local/s01-demo-launch.png` (checked by Claude) shows the explanation screen: purple surface, `Swipe Swipe` heading, offline explanation, one green Continue button, no system alert. The owner then reset access once. |
| S01 manual permission checks (grant, limited + Manage Selection, denied → Open Settings) | **Pending**, recorded at the owner's request on 2026-12-02. Folded into the combined S01 + S02 walkthrough below. Not passed. |
| Integration, UI, lint, CI | Deferred to future CI. Not run. |

## Remaining acceptance work and gaps

- S06: owner unit run, Debug and Release builds (both 2026-12-03 attempts stalled at the simulator before testing); simulator accessibility, RTL and locale checks; the whole iPhone 13 checklist (network capture online and offline, VoiceOver, text size, Reduce Motion, performance protocol); CI integration and UI runs (UI-S06-A01 to A04 now written, never run); D11 license decision; owner PR approval; release readiness not claimed. No spec-reviewer pass yet.

- S05: owner unit run and build; the S05 demo; CI integration and UI runs (deferred; UI-S05-A03, A05 and A06 written 2026-12-03, never run); real external edits, deletions and limited-grant changes are not drilled (unit doubles only); performance gate not measured on device; `fileSize` metadata key is undocumented (platform risk). No spec-reviewer pass yet.

- S03: remaining manual checks (see Evidence); CI integration (favorite readback on the seeded library) and UI runs; device evidence for haptics, swipe feel and the 1,000-decision memory gate. Gaps: a migration failure has no in-app message or retry (it retries on the next launch; owner decision); an interrupted favorite loses its Undo (see Spec review #4); if the reviewed-mark clear after a restored Undo is dismissed or the app ends first, the photo stays reviewed although Photos is restored (nothing reconciles it; see Spec review recheck N2). Spec review done 2026-12-03; fixes unit-green (79/0) and build green; repeat demo verified Favorite, Undo and the restored flag in Photos.

- S02: owner unit run and build; then CI integration and UI runs (deferred). The integration cases need the CI seed/grant step, which has not been verified.
- S02 interpretations to confirm with the owner: resume keeps the last photo viewed even after returning to the grid (P08 "resume last valid photo"), so a relaunch reopens the viewer; sort is chosen in the grid only; the filmstrip moves with the finger (dragging left moves forward), and a tap jumps to the tapped item.
- S02 migration evidence: only model version 1 exists. "Migrated" is covered by the S01 upgrade (no store → fresh) and by stores without a Preferences row or with an unknown value. The copy-migrate-verify-swap path in docs/ARCHITECTURE.md is not built yet; it is needed with the first schema change.
- Performance risk: the adapter reads every identifier and date once per fetch and per library change (O(n), plus an O(n log n) sort) on its own queue. Not measured; the 10k first usable grid p95 ≤2 s budget must be checked on iPhone 13.
- Seeded simulator photos probably share one import date, so the real-library sort shows identifier order; the `fixture full` scenario shows distinct, tied and unknown dates.
- Device-only evidence: physical pinch/pan feel, system cancellation of a filmstrip press, process kill during a resume write, real edited photos in the viewer, VoiceOver adjustable filmstrip, Reduced Motion.
- Risk: the CI toolchain (Xcode 16.4, Swift 6 compiler in Swift 5 mode) may raise new warnings, which fail under warnings-as-errors. Type-checking covered only Xcode 14.2.
- No spec-reviewer pass yet (no subagents were used). Run `review-stage` before any PR.
- From S01: manual permission checks pending; device evidence (permission matrix, cloud-only, Live/RAW/burst/shared/hidden, 10k p95). From S00: lint never run; no fresh-checkout build; bundle ID provisional.

## Spend

Claude usage for this session: unavailable from inside the session. No paid services and no downloads.

## Next exact commands (owner terminal, repository root)

S07 (current):

1. `.local/s07-sim.sh`: unit tests (174 expected), Debug build, Release build; only if all pass, launches the synthetic `full` scenario. Logs `.local/s07-unit.log`, `.local/s07-build.log`, `.local/s07-release.log`; screenshot `.local/s07-launch.png`. If it stalls, use S06 step 0 below.
2. Owner checks above; `.local/s07-sim.sh launch` for the seeded library (store migration to version 5); `.local/s07-sim.sh a11y` for large text.
3. Committing, pushing and CI wait until the owner asks.

S06 (current):

0. If the run stalls again with no output: reset the simulator service in your own terminal (`xcrun simctl shutdown all`, then `killall -9 com.apple.CoreSimulator.CoreSimulatorService`), confirm `xcrun simctl list devices available | grep 34A21B13` answers, then retry step 1. Run step 1 with `2>&1 | tee .local/s06-run.txt` so the output is visible while it runs.
1. `.local/s06-sim.sh`: unit tests (128 expected), Debug build, Release build; only if all pass, launches the synthetic `full` scenario at the largest accessibility text size. Logs `.local/s06-unit.log`, `.local/s06-build.log`, `.local/s06-release.log`; performance lines `.local/s06-perf.txt`; screenshot `.local/s06-a11y-launch.png`.
2. `.local/s06-sim.sh rtl` and `.local/s06-sim.sh german`, then the owner checks above; the pending S03 to S05 demos via `.local/s06-sim.sh launch` and `.local/s06-sim.sh fixture full`.
3. iPhone 13 checklist above (signing team is set in the project; device install is the owner's).
4. Decide D11 (license) and confirm or change the five S06 interpretations.
5. Committing, pushing, CI and any tag wait until the owner asks. Run `review-stage` before any PR.

S05 (earlier; covered by step 1):

1. `.local/s05-sim.sh`: unit tests (117 expected), then the build, and only if both pass launches the synthetic `full` scenario. Logs `.local/s05-unit.log`, `.local/s05-build.log`; screenshot `.local/s05-demo-launch.png`.
2. The S05 demo above; then optionally `.local/s05-sim.sh launch` (real seeded library, store migration to version 4, S03/S04 checks) and `.local/s05-sim.sh photos`.
3. Done (owner, 2026-12-03): the seven S05 interpretations are confirmed.
4. Committing, pushing and CI wait until the owner asks. Run `review-stage` before any PR. Do not start S06.

S04 (earlier; its unit re-run and build are covered by step 1):

1. `.local/s04-sim.sh`: runs the unit tests (100 expected), then the build, and only if both pass installs and launches on the seeded synthetic library, keeping Photos access and saved state. The first launch migrates the S03 store to version 3. Logs `.local/s04-unit.log`, `.local/s04-build.log`; screenshot `.local/s04-demo-launch.png`.
2. Combined S03 + S04 demo (walkthrough in the session). `.local/s04-sim.sh photos` opens Photos to check Favorites and Recently Deleted.
3. Optional: `.local/s04-sim.sh fixture migrationFailed` (Try Again after a failed migration), `fixture cancelDeletion`, `fixture rejectFavorite`, `fixture few`.
4. Committing, pushing and CI wait until the owner asks. Run `review-stage` before any PR.

S03 (earlier):

1. Done (green, launched): `.local/s03-sim.sh`. Logs `.local/s03-unit.log`, `.local/s03-build.log`; screenshot `.local/s03-demo-launch.png`.
2. Done (owner, 2026-12-03): Skip, up-swipe Favorite, Undo, Favorites in Photos.
3. Optional pending checks: `.local/s03-sim.sh fixture rejectFavorite`, `.local/s03-sim.sh fixture few`.
4. Done (owner, 2026-12-03): `.local/s03-sim.sh unit`, 79/0. Done (owner, 2026-12-03): `.local/s03-sim.sh build`, green. Done (owner, 2026-12-03): repeat demo, Undo removes the favorite in Photos. Optional next: `.local/s03-sim.sh fixture rejectFavorite` for Try Again from the viewer and the grid.
5. Committing, pushing and CI wait until the owner asks.
