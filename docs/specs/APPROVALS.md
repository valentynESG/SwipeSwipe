# Owner approval ledger

All seven r1 specifications were drafts until the owner approved them. For each actual approval, record the stage, revision, spec Git blob/hash, owner, date, the exact statement or a reference to it, the accepted decision IDs and any exclusions. A change of scope invalidates the affected approvals. Keep host paths in the private local ledger.

## S00 r1 · Native shell

| Field | Value |
|---|---|
| Stage / revision | S00 r1 (docs/specs/S00.md) |
| Spec Git blob | `ae116ef7ee80738ca536b45c81fa9a8ebfb909a1` (`git hash-object`, uncommitted working tree) |
| Spec SHA-256 | `8ab5297c92ff843f046b59b0a8a419f55ae3ca3e85f3e106d2975034442cd1af` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-02 |
| Statement | "I approve S00 r1 as written in docs/specs/S00.md. Start implementing it now." |
| Accepted decisions | Only the S00 text. D10 applies only as S00 states it: the numeric minimum is selected from inspected tooling and recorded in the checkpoint. |
| Exclusions | S01–S06 are not approved. D01–D09, D11 (license) and D12 are not approved. No host-path exception is recorded. Integration and UI tests run only in GitHub CI. Stop after S00 for the owner's trial. |

## S01 r1 · Authorization and gallery

| Field | Value |
|---|---|
| Stage / revision | S01 r1 (docs/specs/S01.md) |
| Spec Git blob | `b5f9794b1e41ccbcb164021866baec694c1eeeaf` (`git hash-object`; identical to the blob committed in 917d371) |
| Spec SHA-256 | `d1aa1a1171652ed9fa9f81ad66bf6fda2933f32392ae90c60894d8f981067c5e` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-02 |
| Statement | "I approve S01 r1 as written in docs/specs/S01.md. Record the approval and implement it now. Build the offline photo gallery with Photos authorization, full and limited access, denial recovery, and a lazy image-only grid." |
| Accepted decisions | Only the S01 text. D08 still previews apply only as far as S01-A03 states them (edited current preview, Live still, RAW preview, animated poster). P09 newest-first is used as the grid order because S01 needs an order; sort options stay in S02. |
| Exclusions | S02–S06 are not approved. D01–D07, D09, D11 (license) and D12 are not approved. No host-path exception is recorded. Local development only: no push, PR or GitHub Actions until the owner asks. CI, integration and UI test execution are deferred to future CI and do not block local development. Stop after S01 for the owner's trial. |

## S02 r1 · Viewer and navigation

| Field | Value |
|---|---|
| Stage / revision | S02 r1 (docs/specs/S02.md) |
| Spec Git blob | `674895e985028412001962231f16f443668b1ade` (`git hash-object`, working tree at approval) |
| Spec SHA-256 | `42869cffe9a5a13b2e1c629f0f59a479fa61bd40cc73d41426d3fc839ec14fb5` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-02 |
| Statement | "I approve S02 r1. Continue local development now. Record the S01 manual permission checks as pending and proceed without waiting for me to test them. Implement the photo viewer and bottom filmstrip from docs/specs/S02.md. I want to open a photo from the grid, drag my finger along the filmstrip to preview different photos, and release to select one. Include zoom, sorting and resume as specified." |
| Accepted decisions | Only the S02 text. P06, P08, P09 (newest and oldest only; largest stays deferred as S02 states) and P14 apply as far as S02-A01 to S02-A04 state them. The viewer has no swipe actions: horizontal swipes belong to S03. The Resume and Preferences entities follow docs/ARCHITECTURE.md, limited to the fields S02 needs (sort; resume asset ID). The store directory is excluded from backup because S02 applies docs/OFFLINE-PRIVACY.md; this does not approve D12 as a whole. |
| Exclusions | S03–S06 are not approved. D01–D07, D09, D11 (license) and D12 are not approved. No host-path exception is recorded. Local development only: no push, PR or GitHub Actions until the owner asks. CI, integration and UI test execution are deferred to future CI. The S01 manual permission checks (grant, limited, denied on the simulator) are recorded as pending, not passed. Test execution and the next simulator launch wait until the filmstrip slider is implemented. |

## S03 r1 · Review actions

| Field | Value |
|---|---|
| Stage / revision | S03 r1 (docs/specs/S03.md) |
| Spec Git blob | `b5270b6019e72c4c507408aff266451fe323ae70` (`git hash-object`; identical to the blob committed in 917d371) |
| Spec SHA-256 | `53a52630072786334d3638b8d64807bded8c42bdb9a915351b968d6324a478f9` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-02 |
| Statement | "I approve S03 r1. Continue locally with swipe right to Skip, swipe up to Favorite, equivalent buttons, and Undo for a successful favorite change. Run the local unit tests and prepare a simulator demo. No commits, pushes, PRs or CI." |
| Accepted decisions | Only the S03 text. P04 (right = Skip, up = Photos Favorite), P05 (equivalent buttons, one-level Undo) and P13 apply as far as S03-A01 to S03-A05 state them. D02, D05 and D06 apply only as S03 states them: Undo covers only the latest successful favorite change, Skip keeps the prior Undo, Favorite only sets true. The Review entity and the favorite intent journal (Operation, Item) follow docs/ARCHITECTURE.md, limited to the fields S03 needs. |
| Exclusions | S04–S06 are not approved: no left swipe, deletion or pending queue. D01, D03, D04, D07, D09, D11 (license) and D12 are not approved as a whole. No haptics setting is added (D07); "when enabled" means the iOS system haptics setting. No host-path exception is recorded. Local development only: no commits, pushes, PRs or CI. Integration and UI test execution are deferred to future CI. |
| Owner confirmation (2026-12-03) | "I confirm the three S03 interpretations as written." Confirmed: next unreviewed is forward only in the displayed order, returning to the grid when none follows (no wraparound); Skip and Favorite buttons share the swipe gate, so they are disabled while zoomed or scrubbing; haptics follow the iOS system setting with no app setting. The 1 pt diagonal-tie interpretation was not part of this confirmation. |
| Owner confirmation (2026-12-03) | "I confirm the 1 pt diagonal tie as written." Confirmed: a swipe whose horizontal and vertical distances differ by less than 1 pt is a tie and triggers no action. |
| Owner decision (2026-12-03) | "For S03, show a recoverable error with Try Again if migration fails and preserve the existing store. If Undo restores the Photos favorite but the local reviewed-state write fails, keep the actual stored state, explain what remains, and let Retry complete only the local write. Dismissing the error must not record a successful Undo. Cover both cases with unit tests." Resolves the two decisions left open by the S03 spec review. |

## S04 r1 · Durable deletion

| Field | Value |
|---|---|
| Stage / revision | S04 r1 (docs/specs/S04.md) |
| Spec Git blob | `193c5d5f801eeffe5f79d8cf80f10e64ecd481e8` (`git hash-object`; identical to the blob committed in 917d371) |
| Spec SHA-256 | `e47afaa7f96335f55597b82bd674943529f9313a8d2844c5c09cdf315828978d` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | "I approve S04 r1 in docs/specs/S04.md. Record the approval and implement it now. Keep the remaining S03 manual checks pending so I can test both stages in one demo. Implement swipe left and the equivalent button to queue a photo for deletion. Persist the queue across app restarts. Let me undo the last queue action, review the queue, remove individual photos, and explicitly confirm deletion through Photos. If I cancel the system prompt, keep the queue intact and the deletion count unchanged. Run local unit tests and build checks. Use synthetic photos for the demo. When ready, give me one simulator launch command and a short walkthrough. Keep everything local: no commits, pushes, PRs or CI." |
| Accepted decisions | Only the S04 text. P04 (left = delete intent), P05 (equivalent button, one-level Undo), P10 (previous by default, setting allows next) and P17 (deleted count only) apply as far as S04-A01 to S04-A05 state them. D01, D02, D03 and D04 apply only as S04 states them: left stages a durable pending deletion, a count badge opens the review screen, `Delete selected` commits through PhotoKit and the system confirmation; Undo covers the latest queue toggle or successful favorite change; restart clears Undo and keeps the queue; previous/next are adjacent unreviewed photos in the displayed order with opposite fallback and no wraparound. Pending and Totals follow docs/ARCHITECTURE.md, limited to the fields S04 needs. |
| Exclusions | S05 and S06 are not approved: no size sorting, size estimates, statistics screen, history screen or review-again route. D05–D12 are not approved as a whole. No settings screen: the after-queueing setting sits in the grid's sort menu. No host-path exception is recorded. Local development only: no commits, pushes, PRs or CI. Integration and UI test execution are deferred to future CI. |
| Owner confirmation (2026-12-03) | "I confirm the seven S04 interpretations as written." Confirmed as listed in docs/status/CHECKPOINT.md: the after-queueing setting lives in the grid's sort menu; queueing marks the photo reviewed, so Skip and Favorite pass over queued photos; queueing requires current Photos access and a deletable photo, and a read-only photo is refused with an explanation and no Try Again; removing a row on the queue screen restores its review state, installs no Undo and drops an Undo that pointed at that photo; the Live Photo warning shows on the queue screen above Delete Selected when the selection includes a Live Photo, with no extra in-app confirmation before the system one; only the deleted count is kept (no size estimate, S05); after a confirmed deletion the review rows of the deleted photos are removed with their queue rows. |


## S05 r1 · Progress, filters and estimates

| Field | Value |
|---|---|
| Stage / revision | S05 r1 (docs/specs/S05.md) |
| Spec Git blob | `352c035ad8d5e2f0f6bc83c48a8b6c9b0a2e76b4` (`git hash-object`; identical to the blob committed in 917d371) |
| Spec SHA-256 | `8f9674daefded367498f23e443deac331f17ab71007123fbe7275a08a4758dad` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | "Continue local development now. I approve S05 r1 as written in docs/specs/S05.md. Record my approval and start implementing S05 in the current checkout. Preserve my uncommitted changes. […] Implement review progress, Review Again, the latest-N filter, largest-first sorting, and aggregate statistics. Keep the current photo selected when filters or sorting change if it remains in scope. Show unknown photo sizes explicitly. Count only confirmed deletions and keep historical totals stable when filters change. […] Keep integration and UI test execution deferred to CI. No commits, pushes, PRs or CI runs. […] Stop before S06." |
| Accepted decisions | Only the S05 text. P09 (largest sort option), P11 (recent N filter), P15 (review progress, review again, external changes reconciled) and P17 (deleted count, size estimate, remaining) apply as far as S05-A01 to S05-A06 state them. D05 (Review again includes reviewed photos) and D07 (aggregate statistics, sort, N filter and advancement preference; no history) apply only as S05 states them. The review-again route follows docs/PRODUCT.md §3 notes: freeze the ordered reviewed IDs on entry, consume each once, discard on exit, no durable session. Preferences and Totals follow docs/ARCHITECTURE.md, limited to the fields S05 needs. |
| Exclusions | S06 (release verification) is not approved. No history screen, session history, gamification or reminders (P22). D08–D12 are not approved as a whole. Local development only: no commits, pushes, PRs or CI. Integration and UI test execution are deferred to future CI. |
| Owner confirmation (2026-12-03) | "I confirm the seven S05 interpretations as written." Confirmed as listed in docs/status/CHECKPOINT.md: (1) a size estimate is the primary still resource size from Photos metadata (`PHAssetResource` `fileSize`, read only when answered), read only while Largest First is shown and only for in-scope photos, in batches; no image data is read; (2) sizes show only on grid thumbnails in Largest First and as the deletion estimate on the Progress screen; the viewer stays date only; (3) scope, progress, Review Again and totals share one Progress screen opened from the grid header; sort and the after-queueing setting stay in the sort menu; (4) queued photos count as queued, not reviewed; "Not on this iPhone" and "not verified" come from viewer requests in this launch only, never thumbnails; (5) Review Again covers reviewed, not queued photos of the current scope in displayed order; each action consumes the photo and moves to the next unvisited one, ignoring the after-queueing direction; leaving the viewer ends it; arrivals are left for normal browsing; (6) an Undo is dropped when its photo stops being shown (removed, revoked or outside a new scope); edits keep it; (7) totals store `knownBytes` and `knownSizeCount`, and unknown sizes are derived. |

## S06 r1 · Release verification

| Field | Value |
|---|---|
| Stage / revision | S06 r1 (docs/specs/S06.md) |
| Spec Git blob | `0e7eba2f2a3328d3cc901faa44a378d9c2672c71` (`git hash-object`; identical to the blob committed in 917d371) |
| Spec SHA-256 | `3e35ee4cd7d80e4ffe24c368e788e0f384b3fd86367efe04c191b66d55ed3291` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | "I approve S06 r1 as written in docs/specs/S06.md. Record my approval and start S06 now. This supersedes the earlier instruction to stop after S05. Continue in the current local checkout and preserve my uncommitted changes. […] Implement S06, including fixes in the app itself. Check VoiceOver labels and focus, Dynamic Type, reduced motion, localized dates and plurals, and long text. Audit all PhotoKit image, resource and preheat requests for offline behavior. Check cache bounds and cancellation during rapid scrubbing. Use synthetic data for repeatable performance checks and fix regressions you find. Run local build and unit checks. Keep integration and UI test execution deferred to CI. No commits, pushes, PRs, CI runs or release tags. […] Leave release readiness pending until the required device and CI evidence exists." |
| Accepted decisions | Only the S06 text, with no new feature scope. Budgets are the proposed numbers in docs/quality/PERFORMANCE.md. Fixes in the app are allowed where S06-A01 to S06-A04 or earlier acceptance cases need them. |
| Exclusions | No release, promotion or tag: release readiness stays pending until iPhone 13 and CI evidence exists and the owner approves a PR (S06-A04). D11 (license) is not approved; a license choice is recorded as an open owner decision, not made. Local development only: no commits, pushes, PRs, CI runs or release tags. Integration and UI test execution are deferred to future CI. |

## S07 r1 · Viewer, gestures and appearance

| Field | Value |
|---|---|
| Stage / revision | S07 r1 (docs/specs/S07.md) |
| Spec Git blob | `1ec010e1c91eed482ccfd665861a69815130d347` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `71698f1854f6f2b512d43dcdcf81e5dd183dcedcbc05a255eb56c0a2ced28e66` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | Asked whether S07 r1 is approved as written, the owner chose "Approve S07 r1": record the approval of docs/specs/S07.md as written, then implement all five parts locally, with no commits, pushes or CI. |
| Accepted decisions | S07-A01 to S07-A06 as written. Amends S03-A01 (up was Favorite; now down), S03-A04 (down was ignored; up now returns to the grid), S04-A01 and D04 (the unset default is now next), P18 (default surface #0E0E0E, user-selectable). |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. Deletion still needs the queue confirmation. S06 release readiness stays pending. |

## S07 r2 · Queue screen and Statistics

| Field | Value |
|---|---|
| Stage / revision | S07 r2 (docs/specs/S07.md) |
| Spec Git blob | `a4f1903638a969411f03ca0cdb97a212c58ef324` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `6082c2c47c2a90a29934ff2358858067db2ae5634e317f1fbf808654ba9de783` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | Asked whether S07 r2 is approved as written, the owner chose "Approve S07 r2": record the approval and implement S07-A07 and S07-A08 locally, with no commits, pushes or CI. Asked about the Progress sheet's deleted totals, the owner chose "Keep in Progress too". |
| Accepted decisions | S07-A01 to S07-A08 as written. r2 amends the S04 queue screen layout (D01) and moves the S05-A06 totals from the queue screen to a Statistics section in Settings; the Progress sheet keeps its Deleted section. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. Deletion still needs the system Photos confirmation. |

## S07 r3 · Taps, drawer, button state and cold-start reset

| Field | Value |
|---|---|
| Stage / revision | S07 r3 (docs/specs/S07.md) |
| Spec Git blob | `5e49f011e42fd0f4c0a5280fa35331e63357af75` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `6654e56a28ecbc1c8e82c665470c649edbf9e1a34f8f40a55ae26b9f286bb7d5` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-03 |
| Statement | Asked whether S07 r3 is approved as written, the owner chose "Approve S07 r3": record the approval and implement all six parts locally, with no commits, pushes or CI. Interrupted deletion rows at a cold start: "Keep them in the queue". Single tap while zoomed: "Nothing while zoomed". |
| Accepted decisions | S07-A01 to S07-A12 as written. r3 supersedes the r1 vertical mapping (now down closes, up favorites), the queue surviving a process restart (S04-A02, D03, P02), resume at launch (S02-A04, P08), the Settings sheet behind a gear, and Statistics in Settings (now Analytics). |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. Deletion still needs the system Photos confirmation. Nothing is replayed or counted after an interrupted deletion. |

## S07 r4 · Queued dot in the filmstrip

| Field | Value |
|---|---|
| Stage / revision | S07 r4 (docs/specs/S07.md) |
| Spec Git blob | `195dcfdcab35a8ed6bdeacefd207b50f360b1d32` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `be0e5d069510709ff7a50e51d403d66895a9cc181e1e772187880defcdbeb219` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-04 |
| Statement | Asked whether S07 r4 is approved as written (VoiceOver: "Queued for deletion" in the filmstrip's value for the photo it is on), the owner chose "Approve S07 r4": record the approval and implement it locally. |
| Accepted decisions | S07-A01 to S07-A13 as written. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r5 · First-use gesture guide and tap hint

| Field | Value |
|---|---|
| Stage / revision | S07 r5 (docs/specs/S07.md) |
| Spec Git blob | `27f6db76b3333bf6e1d00d75a2dee1066d7c699b` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `0702d03a8f5ece3531dd12bb5ba39b5ff01150e98d87d4c5f83d3fdc5d9bfcb5` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-04 |
| Statement | Asked whether S07 r5 is approved as written (Settings gains "Show gesture guide"; dismissals saved in store model version 6), the owner chose "Approve S07 r5". Reopen: "Next photo opened" (clear both dismissals, return to the grid). Tap hint: "Only the close button". |
| Accepted decisions | S07-A01 to S07-A15 as written. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r6 · Help menu item and gesture practice

| Field | Value |
|---|---|
| Stage / revision | S07 r6 (docs/specs/S07.md) |
| Spec Git blob | `f0c94d28e5dc6da24d88992ae6654ae677d6d8df` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `303c7b9a9c8872e708d135432d393cec47fc55103432245539e18f9b543dd29b` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-04 |
| Statement | Asked whether S07 r6 is approved as written (practice on separate in-memory demo data; Help also on the access screens), the owner chose "Approve S07 r6". Demo photos: "Drawn by the app". Help in the menu: "A Help page" with Practice gestures and Show gesture guide. |
| Accepted decisions | S07-A01 to S07-A18 as written; S07-A15's Settings entry moves to Help. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r7 · Idempotent queue, one-step advance, stable navigation, Favorite hearts

| Field | Value |
|---|---|
| Stage / revision | S07 r7 (docs/specs/S07.md) |
| Spec Git blob | `5b7dca2cc67030ae35a1838f25d917c774f98d25` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `4d99b0fb7b9a9473563a823b0833f1a673174043b47e8d0bf021e03236302134` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-04 |
| Statement | Asked whether S07 r7 is approved as written (queue advances to the immediate neighbor even if reviewed or queued, amending S04-A01; a repeated delete swipe changes nothing; offline neighbor previews of at most 1,024 px; green heart top-left), the owner chose "Approve S07 r7". |
| Accepted decisions | S07-A01 to S07-A22 as written; S04-A01 amended by S07-A20. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r8 · Unqueue button, swipe hint toggle, practice start, five appearance colors

| Field | Value |
|---|---|
| Stage / revision | S07 r8 (docs/specs/S07.md) |
| Spec Git blob | `dbbc2c66f783a14bb9fe6d095ba3d903756e5069` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `8d02cfc06481e2456440bc4136c85adf28a9d1666a819ec3d1ccc2b3a7838fd2` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-04 |
| Statement | Asked whether S07 r8 is approved as written (filmstrip trash icon; filled trash button removes from the queue and stays, left swipe stays idempotent; swipe hint text toggle On by default; practice starts on demo photo 4 of 8 with the saved Next/Previous setting; Primary Text and three accents with six presets in one row each; store version 7; Settings, Help and menu keep the fixed theme), the owner chose "Approve S07 r8". Unqueue Undo: "No Undo". Low contrast: "Use it, show a note". |
| Accepted decisions | S07-A01 to S07-A27 as written; S07-A01, S07-A13 and S07-A19 amended by r8. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r9 · Full-screen preview from the queue screen

| Field | Value |
|---|---|
| Stage / revision | S07 r9 (docs/specs/S07.md) |
| Spec Git blob | `04cb4a9a6d00f93d00e9258276537868361c6a1b` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `cc3b05305275cf8f4cdee1d9d548ed83e6347bf3125046cde3c3b05ea9aa4653` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-05 |
| Statement | Asked whether S07 r9 is approved as written (tapping a queue thumbnail opens that photo full screen inside the queue sheet with native Back and one trash button; offline loader only; swipes and side taps inert; the button toggles the row's selection, filled when selected, outlined when not, with matching VoiceOver labels; the photo stays queued; deletion only through Delete Selected (N) and the Photos confirmation), the owner chose "Approve S07 r9". Read-only photos: "Open, trash disabled". |
| Accepted decisions | S07-A01 to S07-A28 as written. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r10 · Queue preview closes after toggling, Profile storage estimate, Reset App Data

| Field | Value |
|---|---|
| Stage / revision | S07 r10 (docs/specs/S07.md) |
| Spec Git blob | `ff84087f9275d25a63eae6d7dfa618a06d2d773d` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `0dee66d21b6073c1238297dd4a9868efd72d86f357ea26e7806a491e73aeb9f9` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-05 |
| Statement | Asked whether S07 r10 is approved as written (the queue preview's trash button toggles the selection in either direction and closes the preview to the same queue position; a Profile page with an on-demand, metadata-only, offline storage estimate with Screenshots, Other Photos, unknown sizes and the 20 largest photos; Reset App Data with a confirmation, blocked during Photos mutations, no schema change), the owner chose "Approve S07 r10". Location: "New Profile menu page", a fourth side-menu item after Help. |
| Accepted decisions | S07-A01 to S07-A31 as written; S07-A28 and S07-A10 amended by r10. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r11 · Filters and Sort controls, screenshot grouping, group sorting

| Field | Value |
|---|---|
| Stage / revision | S07 r11 (docs/specs/S07.md) |
| Spec Git blob | `5ced73309089523234b4b4076aad4a9aeebacfea` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `4a284347558abce8141525510c700245e64d5141bf5f8d2c761739531afe976c` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-05 |
| Statement | Decisions asked first: By Similarity "On-device Vision, offline"; session gap "10-minute gap"; persistence "Save all locally" (store version 8); the unavailable toggle "Inside Filters menu". Then asked whether S07 r11 is approved as written (separate Filters and Sort controls with checkmarks; Latest N, media filter, grouping, sort in that order; Largest Groups First by count with ties by newest screenshot; independent saved choices cleared by Reset App Data; By Similarity via on-device Vision feature prints from local thumbnails, offline, in memory only; amends S07-A02 and the PRODUCT.md content-analysis exclusion for screenshots only), the owner chose "Approve S07 r11". |
| Accepted decisions | S07-A01 to S07-A35 as written; S07-A02 amended by r11; PRODUCT.md exclusion note amended for screenshot similarity only. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r12 · Header order, drawer with Profile first, Analytics in Profile, Ukrainian

| Field | Value |
|---|---|
| Stage / revision | S07 r12 (docs/specs/S07.md) |
| Spec Git blob | `b05a093d8a2d1c8c785ee3047252ddf1f3ebe3cd` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `e60e8759ae779c27f4727eab9de125f181c3f6f54e9a13a13c1191e427ee078c` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-05 |
| Statement | Decisions asked first: Ukrainian "Full Ukrainian localization"; Progress button "Keep it on the right". Then asked whether S07 r12 is approved as written (menu button far left with the "Gallery"/"Галерея" title beside it; Progress, queue, Filters and Sort on the right in one row on iPhone 13 with a three-digit queue; drawer Profile, Settings, Help; Analytics inside Profile above Reset App Data with Back to Profile and then to the gallery at the same scroll position; full Ukrainian localization), the owner chose "Approve S07 r12". |
| Accepted decisions | S07-A01 to S07-A38 as written; S07-A09, S07-A10, S07-A30 and S07-A32 amended by r12. P19 (English first, localization infrastructure) gains a Ukrainian localization. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r13 · Header and filter control, Smallest First, viewer metadata and grid button, queued swipes and Favorite, session Undo history, Settings and Profile pages, Reset in Analytics, practice, drawer footer, deletion review screen

| Field | Value |
|---|---|
| Stage / revision | S07 r13 (docs/specs/S07.md) |
| Spec Git blob | `729c8ae429796c166afe2e836948742df56f57b1` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `2086da16d3ca0b93b6ede61d1f827d3ee3a05436509f95e57e5398c2c9166d9f` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-08 |
| Statement | Asked whether S07 r13 is approved as written (S07-A39 to S07-A57, with the stated interpretations: the viewer's filled trash stays without an Undo entry and drops only that photo's entries; a confirmed deletion drops only the deleted photos' entries; un-queueing after a Favorite marks the photo reviewed; demo photos stay app-drawn and cached; the storage estimate code stays unreachable), the owner chose "Approve S07 r13". Brand gradient: "Placeholder colors" (#5B4BEB to #F2B640). Language: "Row only" (English shown as the only, selected language; Ukrainian strings kept). |
| Accepted decisions | S07-A01 to S07-A57 as written; S07-A02, S07-A04, S07-A05, S07-A07, S07-A19, S07-A24, S07-A29, S07-A30, S07-A31, S07-A37 and D02 amended by r13. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r14 · Icon-only Filters control, header order and spacing

| Field | Value |
|---|---|
| Stage / revision | S07 r14 (docs/specs/S07.md) |
| Spec Git blob | `e5d479ba5835ee32d1130b0f1c2ac50cc3449cdd` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `7f2d585ccd0881eda215100fa5d7f4a927a7fa0b3df90b2f7c4b0a1390a565d1` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-08 |
| Statement | The owner asked for an icon-only Filters button with no filter name, the existing Filters menu with checkmarks, a highlighted icon for a non-default filter, the VoiceOver label kept, and the menu, title, filter, sort and trash-with-badge on one tighter row with 44 pt targets on iPhone 13 with a three-digit queue. Asked about the Progress button, the owner chose "Keep Progress": order menu, Gallery, Progress, Filters, Sort, trash with badge. |
| Accepted decisions | S07-A01 to S07-A58 as written; S07-A36 and S07-A39 amended by r14. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r15 · Profile padding, English or Ukrainian in the app, Swipe Hints in Help, Photo After Marking, no review progress

| Field | Value |
|---|---|
| Stage / revision | S07 r15 (docs/specs/S07.md) |
| Spec Git blob | `d4c1ce854a9e401d61dbf638cc424c9f50c86840` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `e10204ad8a5c5ef82ac0b6cf62c9a46d7dd9f7c03df695f60d9309f93dab47c5` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-09 |
| Statement | Asked whether S07 r15 is approved (language saved in store version 9 and applied at once, English until chosen, Reset returns to English; the permission prompt follows the iPhone's language; review marks kept unused in the schema; Swipe Hints in Help, Photo After Marking, Profile padding), the owner chose "Approve S07 r15". Progress: "remove modal that open on click, but icon and amount of photos should be stayed and safe functionality", implemented as a non-interactive chart icon with the number of photos in the current view, and the All Photos / Latest N scope moved to Settings so it stays changeable. Skip at the end: "Stay on it". |
| Accepted decisions | S07-A01 to S07-A63 as written; amendments as listed in the r15 header. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |

## S07 r16 · Analytics rows, drawer Back, viewer metadata above, deletion screen Cancel and rows, sort loader

| Field | Value |
|---|---|
| Stage / revision | S07 r16 (docs/specs/S07.md) |
| Spec Git blob | `224e9c8703d11efb0532f05de0d2cc7b6d68b73f` (`git hash-object` of the working-tree file; not committed) |
| Spec SHA-256 | `ed7a755fe97e0ed5d0e525324708aa2cb8eccf346219fa6a5ccfb44923588d80` |
| Owner | Repository owner (local Claude Code session) |
| Date | 2026-12-09 |
| Statement | Asked to approve S07 r16 (grid button removed because iOS has no documented public way to open Apple Photos; Cancel unchecks the whole batch and closes, Close keeps checkboxes; per-row gallery icon switching to All Photos when filtered out; sort loader after about 0.3 s, latest sort wins; drawer Back returns to the open drawer with the scroll kept), the owner chose "Approve S07 r16". |
| Accepted decisions | S07-A01 to S07-A69 as written; amendments as listed in the r16 header. |
| Exclusions | Local only: no commits, pushes, PRs or CI runs. |
