# Product contract · draft r1



| ID | Requirement | Status |
|---|---|---|
| P01 | Native Swift iPhone app; no Android, web app or iPad-specific UI | Confirmed |
| P02 | First release contains the full photo swipe workflow and durable local state | Confirmed |
| P03 | Free, open source, no advertising, payments, account, analytics or tracking | Current scope |
| P04 | Left = delete intent; right = Skip; up = system Photos Favorite | Confirmed; deletion timing needs proposed default below |
| P05 | Equivalent explicit buttons for actions and one-level Undo | Confirmed; Undo scope ambiguous |
| P06 | Photo grid and full-screen viewer; bottom filmstrip supports press/drag scrubbing | Confirmed |
| P07 | No onboarding carousel; required permission explanation is allowed | Confirmed |
| P08 | Resume last valid photo; otherwise open grid | Proposed precise interpretation of owner answer |
| P09 | Newest first by default; oldest and largest sort options | Confirmed |
| P10 | Default advancement after deletion is previous photo; setting allows next | Confirmed; exact direction clarified below |
| P11 | Full library or recent N filter; support system full/limited access | Confirmed intent; iOS permission mechanics constrain implementation |
| P12 | Photos only, no videos; no cloud downloads | Confirmed |
| P13 | Favorites belong to Apple Photos, not a private collection | Confirmed |
| P14 | Pinch/double-tap zoom, aspect-fit photo, overlays, date only as metadata | Confirmed |
| P15 | Local review progress, review again, new/external Photos changes reconciled | Confirmed |
| P16 | No explicit sorting sessions; continuously browse accessible photos | Confirmed |
| P17 | Separate aggregate statistics: deleted count, size estimate, remaining | Earlier explicit request; later broad “no” answers need default reconciliation |
| P18 | Minimal dark style, deep purple background and vivid green/orange accents | Confirmed direction; palette is a design choice |
| P19 | English first; localization infrastructure from day one | Confirmed |
| P20 | Large libraries use lazy loading; no artificial photo count cap | Confirmed |
| P21 | Physical baseline device: iPhone 13 | Confirmed |
| P22 | No reminders, gamification, video, album-management or session-history features | Confirmed |

Local state means app-owned progress/settings/journals. Photo originals stay in the system Photos library. The app must not duplicate the entire photo collection. No face analysis, content classification, AI inspection, deduplication, photo uploads or remote processing is requested.

## 3. Decisions to propose in the generated specification

These are recommendations, not owner approvals. The next model should make a coherent specification with these defaults and request one consolidated specification approval. Ask only for genuinely blocking choices.

| Decision | Proposed default | Reason / consequence |
|---|---|---|
| D01 Delete and Save | Swipe left stages a durable pending deletion. A count badge opens a review screen. `Delete selected` commits via PhotoKit and system consent. Avoid ambiguous `Save` label. | Supports safe Undo; prevents claiming immediate irreversible deletion is undoable. |
| D02 Undo | One latest reversible mutation in the current foreground interaction: pending-delete toggle or successful favorite change. Skip does not replace this undo record. Restore former state and return to affected photo. | Reconciles delete-only and favorite-undo answers. No multi-step history. |
| D03 Undo lifecycle | Clear volatile undo at process restart and after committed deletion; background/resume in same process retains it after validation. Durable deletion picks survive restart. | No user-visible “sessions”; recovery differs from Undo. |
| D04 Previous/next | Define as adjacent items in the displayed sort order. Previous = index minus one; next = index plus one. Default previous with opposite-direction fallback at boundary; no wraparound. | With newest-first, previous normally means newer. Explain in settings and acceptance tests. |
| D05 Skip | Mark reviewed locally and advance; never delete/hide permanently. All-photo grid retains it. `Review again` filter includes reviewed photos. | Avoids an infinite skip loop while preserving user control. |
| D06 Favorite | Set favorite true, never toggle it off by repeated up-swipe; mark reviewed and advance only on success. Undo restores prior state only if still compatible with current Photos state. | Idempotent and safe for already-favorited assets. |
| D07 Statistics/settings | Keep requested aggregate stats, sort, N filter and advancement preference; omit history and unrelated settings. | Explicit earlier requests take precedence over ambiguous later “no”. |
| D08 Formats | Still image presentation for supported Photos image assets including Live Photo stills, RAW previews and animated-image poster frames; no motion playback. | Document limits and test actual SDK/device behavior. Deleting a Live Photo removes the whole asset, including its motion component. |
| D09 Sharing | Defer share sheet from v1 under strict local-only product scope. | Earlier share request conflicts with latest no-service goal. Re-enable only by explicit scope decision; share extensions may use networks. |
| D10 Baseline OS | Inspect installed SDK and Apple compatibility, select a concrete stable deployment target that supports iPhone 13; record exact version and rationale. | “Actively supported” is not a numeric minimum. Do not silently interpret answer 43 (“13”) as iOS 13. |
| D11 Source license | Propose MIT for owner-created code; preserve third-party notices and check sample licenses. Owner approves license with setup spec. | Open source alone does not select a license. |
| D12 App-owned backup | Exclude app-owned state/caches from system backup where supported; no CloudKit. Explain loss of progress on uninstall/device loss. | Strict local-only expectation; does not control the user's Photos backup. |


All D choices require owner approval. Requirements P01–P22 retain their original status. Stage criteria specify proposed details. All-photo browsing includes reviewed items; the action traversal skips reviewed and queued items, except the explicit review-again route. In review-again, freeze an ordered set of reviewed IDs on entry, consume each once per visit, discard the cursor on exit. No durable session concept. Available thumbnail, viewer and original bytes are independent facts. Pending items are visibly marked in the grid and editable via the queue. No deletion until explicit commit.
