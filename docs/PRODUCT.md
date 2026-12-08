# Product contract · draft r1



| ID | Requirement | Status |
|---|---|---|
| P01 | Native Swift iPhone app; no Android, web app or iPad-specific UI | Confirmed |
| P02 | First release contains the full photo swipe workflow and durable local state (review progress, settings, totals); the deletion queue lasts for one app process (S07 r3) | Confirmed; queue lifetime changed by S07 r3 (2026-12-03) |
| P03 | Free, open source, no advertising, payments, account, analytics or tracking | Current scope |
| P04 | Left = delete intent; right = Skip; up = system Photos Favorite; down = back to the grid without changing the photo; tap left/right half = previous/next photo in the displayed order | Confirmed; changed by S07 r3 (2026-12-03; r1 had down Favorite and up to the grid) |
| P05 | Equivalent explicit buttons for actions and one-level Undo | Confirmed; Undo scope ambiguous |
| P06 | Photo grid and full-screen viewer; bottom filmstrip supports press/drag scrubbing | Confirmed |
| P07 | No onboarding carousel; required permission explanation is allowed | Confirmed |
| P08 | A fresh launch opens the grid with no photo selected; switching apps or locking keeps the session | Confirmed; changed by S07 r3 (2026-12-03; resumed the last photo before) |
| P09 | Newest first by default; oldest and largest sort options | Confirmed |
| P10 | Default advancement after deletion is next photo; setting allows previous | Confirmed; changed by S07 r1 (2026-12-03; previous was the default) |
| P11 | Full library or recent N filter; support system full/limited access | Confirmed intent; iOS permission mechanics constrain implementation |
| P12 | Photos only, no videos; no cloud downloads | Confirmed |
| P13 | Favorites belong to Apple Photos, not a private collection | Confirmed |
| P14 | Pinch/double-tap zoom, aspect-fit photo, overlays, date only as metadata | Confirmed |
| P15 | Local review progress, review again, new/external Photos changes reconciled | Confirmed |
| P16 | No explicit sorting sessions; continuously browse accessible photos | Confirmed |
| P17 | Separate aggregate statistics: deleted count, size estimate, remaining | Earlier explicit request; later broad “no” answers need default reconciliation |
| P18 | Minimal style, near-black #0E0E0E default background the user can change in Settings, vivid green/orange accents kept readable on the chosen background | Confirmed; changed by S07 r1 (2026-12-03; deep purple before) |
| P19 | English first; localization infrastructure from day one | Confirmed; Ukrainian added by S07 r12 (2026-12-05) |
| P20 | Large libraries use lazy loading; no artificial photo count cap | Confirmed |
| P21 | Physical baseline device: iPhone 13 | Confirmed |
| P22 | No reminders, gamification, video, album-management or session-history features | Confirmed |

Local state means app-owned progress/settings/journals. Photo originals stay in the system Photos library. The app must not duplicate the entire photo collection. No face analysis, content classification, AI inspection, deduplication, photo uploads or remote processing is requested. Exception (S07 r11, owner-approved 2026-12-05): Screenshots › Grouping › By Similarity compares screenshots on the device with Apple Vision image feature prints from local thumbnails, offline, kept in memory only; nothing is classified, labelled, deduplicated, stored or sent.

## 3. Decisions to propose in the generated specification

These are recommendations, not owner approvals. The next model should make a coherent specification with these defaults and request one consolidated specification approval. Ask only for genuinely blocking choices.

| Decision | Proposed default | Reason / consequence |
|---|---|---|
| D01 Delete and Save | Swipe left stages a durable pending deletion. A count badge opens a review screen. `Delete selected` commits via PhotoKit and system consent. Avoid ambiguous `Save` label. | Supports safe Undo; prevents claiming immediate irreversible deletion is undoable. |
| D02 Undo | One latest reversible mutation in the current foreground interaction: pending-delete toggle or successful favorite change. Skip does not replace this undo record. Restore former state and return to affected photo. | Reconciles delete-only and favorite-undo answers. No multi-step history. |
| D03 Undo lifecycle | Clear volatile undo at process restart and after committed deletion; background/resume in same process retains it after validation. Deletion picks last for the process: a cold start clears them, restoring prior review states, except rows of an interrupted Photos deletion (S07 r3). | No user-visible “sessions”; recovery differs from Undo. |
| D04 Previous/next | Define as adjacent items in the displayed sort order. Previous = index minus one; next = index plus one. Default next (S07 r1; previous before 2026-12-03); a saved previous is honored; opposite-direction fallback at boundary; no wraparound. | With newest-first, previous normally means newer. Explain in settings and acceptance tests. |
| D05 Skip | Mark reviewed locally and advance; never delete/hide permanently. All-photo grid retains it. `Review again` filter includes reviewed photos. | Avoids an infinite skip loop while preserving user control. |
| D06 Favorite | Set favorite true, never toggle it off by a repeated up swipe or Favorite button (S07 r3; down in r1); mark reviewed and advance only on success. Undo restores prior state only if still compatible with current Photos state. | Idempotent and safe for already-favorited assets. |
| D07 Statistics/settings | Keep requested aggregate stats, sort, N filter, advancement preference and the background color (S07 r1); Settings holds appearance only and the deletion totals are on Analytics, both from a side menu (S07 r3); Help, third in the menu, offers a gesture practice on demo photos and Show gesture guide (S07 r6); a first-use gesture guide and a tap hint, each dismissed once and remembered locally (S07 r5); appearance grows to Background, Primary Text and the Favorite, Delete and Skip accents, six presets and a custom color each, plus a "Show swipe hint text" toggle, all saved locally (S07 r8); omit history and unrelated settings. | Explicit earlier requests take precedence over ambiguous later “no”. |
| D08 Formats | Still image presentation for supported Photos image assets including Live Photo stills, RAW previews and animated-image poster frames; no motion playback. | Document limits and test actual SDK/device behavior. Deleting a Live Photo removes the whole asset, including its motion component. |
| D09 Sharing | Defer share sheet from v1 under strict local-only product scope. | Earlier share request conflicts with latest no-service goal. Re-enable only by explicit scope decision; share extensions may use networks. |
| D10 Baseline OS | Inspect installed SDK and Apple compatibility, select a concrete stable deployment target that supports iPhone 13; record exact version and rationale. | “Actively supported” is not a numeric minimum. Do not silently interpret answer 43 (“13”) as iOS 13. |
| D11 Source license | Propose MIT for owner-created code; preserve third-party notices and check sample licenses. Owner approves license with setup spec. | Open source alone does not select a license. |
| D12 App-owned backup | Exclude app-owned state/caches from system backup where supported; no CloudKit. Explain loss of progress on uninstall/device loss. | Strict local-only expectation; does not control the user's Photos backup. |


All D choices require owner approval. Requirements P01–P22 retain their original status. Stage criteria specify proposed details. All-photo browsing includes reviewed items; the action traversal skips reviewed and queued items, except the explicit review-again route. In review-again, freeze an ordered set of reviewed IDs on entry, consume each once per visit, discard the cursor on exit. No durable session concept. Available thumbnail, viewer and original bytes are independent facts. Pending items are visibly marked in the grid and editable via the queue. No deletion until explicit commit.
