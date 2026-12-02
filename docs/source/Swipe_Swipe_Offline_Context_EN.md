# Swipe Swipe — Offline v1: consolidated context

Version 1.0 • 21 November 2026 • Owner: Valentyn Tishchenko

## 1. Purpose, authority and status

This is the portable source of truth for generating a complete technical specification and a repository-ready Claude Code development kit. It is not an implemented application or proof of tested configuration. Pair it with `Swipe_Swipe_Master_Prompt_EN.md` in the next planning chat.

Priority: latest explicit owner instructions > earlier explicit answers > delegated engineering decisions > proposed defaults. Resolve contradictions explicitly. Do not reinterpret short historical yes/no answers without their question. The latest scope is a complete, free, native iPhone application operating exclusively locally, with no application network communication. Previous backend and monetization plans cannot create runtime dependencies.

Known project: Swipe Swipe. Intended open-source repository: https://github.com/valentynESG/swipe-swipe. Inspect its actual state before making changes. Do not assume it remains empty or claim repository access without verification.

The immediate deliverable is specifications, Claude Code instructions/configuration, reproducible setup and handoff. The next planning model should generate the complete development kit; the local Claude Code implementation follows approved stages. Do not start implementing all product features in the planning chat.

## 2. Product requirements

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

## 4. Offline and privacy contract

The production app must work after installation with Wi-Fi/cellular off, and must also initiate no network traffic when connectivity is on. Prohibit app API clients, localhost services, URLSession/network libraries, sockets, remote assets/fonts, embedded web content, CloudKit, push registration, remote configuration, telemetry, crash-report uploads, ads and billing SDKs. Do not add a backend health check or connectivity monitor.

PhotoKit is a local system framework, not a remote service integration. Every relevant image/resource request and preheat path explicitly disables network access. Cloud-only content remains unavailable; no retries that enable downloads. Availability is per resource/rendition: a cached thumbnail does not prove the original is on-device. Provide a non-blocking unavailable state and a separate filtered view of items discovered unavailable. Do not scan every original at launch just to classify residency. “Local” can be unknown until a bounded request resolves it.

Photos remains source of truth for assets and favorite state. A user's enabled iCloud Photos can independently synchronize system-library favorite/deletion changes. The app cannot disable or guarantee the absence of operating-system networking. Communicate this boundary accurately: no app transmission/download, but system Photos behavior belongs to the device account. Do not promise that modifying a synced system library affects only that physical phone.

App stores contain IDs and minimal progress/settings/operation metadata, not photo binaries or EXIF copies. No persistent custom thumbnails by default; bounded in-memory caches. Diagnostics stay local and omit asset identifiers, filenames, images and sensitive metadata from routine logs. No secret credentials or personal photos in fixtures, screenshots, commits or CI artifacts.

Development is a separate boundary: Claude API, GitHub, documentation and dependency downloads require network and are allowed for development. Never send personal photo-library content to the coding assistant. Runtime offline is not a promise that Claude itself works offline.

## 5. Data and deletion correctness

Define typed local models for ReviewState, PendingDeletion, LastViewedAsset, Preferences and aggregate counters. Define stable identity, schema versions, migrations, transaction boundaries, writes that may be coalesced and writes that must be durable before UI acknowledgment. Do not persist a duplicate of every PHAsset or decoded image.

Proposed deletion lifecycle: visible -> pendingDelete -> committing -> committed OR cancelled/failed/unknown. Persist the intended asset IDs and operation identity before invoking PhotoKit. Disable duplicate submission. Cancellation retains the review queue without incrementing deleted counts. A successful result is recorded once. If killed between Photos completion and app persistence, reconcile conservatively: an absent asset may reflect permission changes or external deletion, not proof of app success. Unknown outcomes must not fabricate deletion totals or storage savings. Per-item status must survive permission changes without deleting unrelated state.

No programmatic recovery promise for committed deletion. User may recover through system Photos when supported; do not recreate originals as an Undo workaround. Pending queue is not a second photo store. Removing an item from the queue is non-destructive and always available before commit.

Compute remaining as unreviewed eligible assets in the selected scope; label inaccessible/unknown separately. Keep counters consistent after filter changes, review-again, limited-access changes and external edits. Define whether historical counts are confirmed app operations; never count external disappearances as app deletions.

Storage is an estimate of selected/confirmed-deleted resource sizes, not guaranteed immediately reclaimed free space. Recently Deleted and system storage can delay reclamation. Show unknown sizes explicitly. Avoid double counting original/current/paired resources. Verify current public resource-size APIs and deployment availability; never use private KVC such as `value(forKey: "fileSize")`. Prefer available public metadata; otherwise a cancellable, bounded, opt-in/on-demand local byte-count pass with explicit battery/I/O cost. Never read the full library solely to order the initial grid. Largest sort shows known sizes first and unknowns last with progress, a deterministic tie-breaker, and stable current selection.

## 6. Native architecture and performance

Use Swift/SwiftUI with UIKit only for a demonstrated need such as efficient gallery reuse or gesture arbitration. Feature modules may start as folders; a Swift package per screen is not required. Separate presentation, application behavior and platform adapters at useful boundaries. Keep PhotoKit and persistence behind small protocols where tests need substitution. No generic repository framework, speculative event bus, microservices, DI container or arbitrary layer count.

Choose a local persistence technology after inspecting the deployment target. SwiftData or Core Data can be suitable; explicitly configure a local store without CloudKit. Write an ADR with migration and concurrency strategy. UI state is MainActor-isolated; expensive decoding/indexing/resource work stays off the main actor. Respect framework thread rules and Swift Sendable checking; do not blanket suppress diagnostics with unchecked Sendable or detached tasks.

Performance mechanisms to specify and measure:
- Query photo metadata lazily, paginate/window app bookkeeping, keep stable asset IDs and deterministic sorting.
- Request display-sized thumbnails in pixels, not full originals; bound the viewer's high-resolution work to the active photo.
- Use PHCachingImageManager with bounded adjacent preheat; stop caching old ranges; reconcile memory pressure.
- Cancel work on cell reuse, offscreen exit and changed selection. Guard against stale results with identity/generation checks.
- Handle multiple degraded/final callback deliveries, cancellation and error callbacks. Avoid double-resuming continuations; document stream/final-result semantics.
- Scrubbing throttles image requests while updating selection responsively. Zoom/pan disables conflicting swipe decisions; cancelled gestures do not mutate state.
- Coalesce noncritical disk writes; make destructive-intent persistence durable. Avoid full-store rewrites per swipe.
- React to Photos changes incrementally; preserve current item if valid; serialize mutations and observation updates.

Proposed benchmark budgets, to be calibrated with recorded device evidence rather than asserted as achieved: iPhone 13 release build, 10k accessible assets, cold first usable grid p95 <=2 seconds excluding permission UI; 60 Hz interaction with frame time p95 <=16.7 ms; cached adjacent-photo presentation p95 <=150 ms; steady browsing memory <=200 MiB and no continuing growth after 1,000 swipes. Measure at least five cold launches and repeated fixed scrolling/swiping scripts. Profile larger 50k/100k metadata fixtures; fixtures prove algorithm behavior, not real Photos latency. Record device, OS, build, thermal state, library composition, trace and results. An unmet budget needs optimization or an approved evidence-based adjustment, never silent removal.

## 7. UI, localization and platform behavior

Grid -> viewer with filmstrip -> pending deletion review; separate compact stats/settings routes. No home dashboard before the gallery. Permission denied/restricted, empty library, limited library, missing asset, unsupported preview and unavailable-local-resource states need meaningful actions. iOS controls permission scope: a custom “all photos” button cannot grant full access. “Latest N” is a content filter over authorized assets; validate N and show available counts. Provide system-supported management of limited selections and settings guidance.

Use String Catalogs, plural-aware messages and locale-aware dates/numbers. Adding a language must require translation resources only, not branching business logic. Test long strings, RTL layout and pseudolocalization where supported. Keep localization keys stable.

Dark theme uses semantic tokens and clear states; bright accents cannot be the only action signal. Preserve native accessibility labels, tappable buttons, usable hit targets, contrast and reduced-motion behavior. Owner did not request a separate advanced accessibility feature programme. Photo edits, burst representations, hidden/shared albums and read-only assets need a documented inclusion policy; propose excluding hidden assets and unsupported deletions while surfacing a clear reason. Do not promise parity with every Apple Photos feature.

## 8. Development environment and quality

Host: Apple Silicon MacBook Pro M1 Max. Xcode and Claude Code installed; inspect actual versions. iPhone 13 used for device verification. English source/docs/specs. GitHub open source. Initial Claude API budget USD 20, potentially USD 100 after explicit owner approval; period not specified, so treat initial allowance as setup budget and clarify before recurring spend.

Monorepo structure: apps/ios, optional existing apps/api, docs/specs, docs/decisions, docs/claude, scripts, .claude, .github/workflows and ignored .local. Keep existing Node/NestJS skeleton and contracts dormant if present; no API runtime, generated client or backend requirement in Offline v1. Empty repository does not need a NestJS implementation for this release. Future backend preference remains Node.js/NestJS, REST/OpenAPI, strict TypeScript; no GraphQL. Do not create backend parallel tasks to satisfy an obsolete topology.

Readable naming, small cohesive units, composition, KISS/SOLID and OOP when helpful. Errors modeled explicitly. No force-unwraps in runtime paths, broad warning suppression, arbitrary coverage targets or “clean architecture” ceremony. Dependencies require a concrete benefit, compatible stable versions, lockfiles, provenance/license/advisory review. Choose local formatter/linter compatible with actual Swift. No global package installation.

## 9. Claude Code workflow and containment

Deliver short root CLAUDE.md plus scoped apps/ios/CLAUDE.md, path-scoped rules and on-demand skills. Repo context is shared within this repository, not installed globally. Version-specific configuration must be verified against installed Claude Code and official documentation. Do not invent keys, hook behavior or available model IDs. No mandatory experimental features or MCP servers.

Default orchestration: one coordinator, at most two workers when independent work warrants it, then read-only reviewer. For v1 roles are iOS implementation and test/performance support; backend role dormant. Parallel workers have disjoint file ownership in the same feature checkout. Coordinator owns Git, Xcode project manifests, dependencies, root configuration and shared files. Freeze workers before checks. Serialize collisions. No worker git operations or nested unlimited delegation. This is a project choice, not an Anthropic requirement.

Skills should cover specifying a feature, implementing an approved feature with TDD, verifying, reviewing and resuming work. They must reference shared policies rather than repeat the entire context. Coordinator hands each worker exact spec revision, acceptance IDs, owned files, commands, boundaries and completion evidence. Durable progress records survive context compaction. Record known failures honestly; no blanket “all tests pass”.

Filesystem policy: workspace-only source/dependencies/configuration/caches wherever supported. Owner previously selected option B: narrowly enumerated unavoidable Claude/Xcode service directories may be approved once during bootstrap. That is not approval of any specific external path. Generate the exact canonical path allowlist with purpose/tool/access/reason, obtain owner approval once, then reuse. Do not ask again for the same scope. No sudo, global installation, broad home grants, shell-profile edits or bypassPermissions. No unsandboxed fallback to defeat the policy. Explain limitations of Bash sandbox vs file tools/hooks/MCP and OS services. Plain text instructions and regex hooks are not containment guarantees. Test controls safely without unauthorized write probes outside approved locations.

Autonomy: owner approves versioned specs; implementation, local permitted checks, CI, review and fixes then proceed without routine confirmation. Ask again for scope/behavior changes, extra cost, credentials, expanded filesystem permissions or destructive external actions. Owner reviews and merges PRs. Defaults are approved by approving the spec, not by silence.

## 10. Testing and Git

Branch flow: feature/<spec-id>-<slug> -> dev -> stage -> prod; tags on releases. These are release states, not servers. Local Dev runs on the phone without a backend. Preserve existing repository history. One integrated feature commit is desired; allow transparent CI repair commits and final squash merge. No unauthorized amend/force-push.

TDD: write meaningful failing unit cases, observe red locally, implement green, refactor. Local format/lint/static/build checks and relevant unit tests are permitted. Integration and E2E execute in GitHub CI, as the owner requested. Design them before implementation; do not claim red was observed if not run. CI cannot run iOS tests on Linux; use a compatible pinned macOS/Xcode environment. Device launch/manual verification is distinct from automated integration/E2E execution.

Every approved user use case maps to E2E coverage including meaningful failures. Maintain a requirements -> acceptance -> test -> stage matrix. Fake PhotoKit tests validate UI/domain behavior only. Add real simulator PhotoKit integration for synthetic media where feasible; document system prompt, permission, iCloud and physical-device cases requiring manual evidence. Never call fake-only coverage complete platform validation. No changes that weaken correct tests merely to pass.

Public PRs run untrusted code without secrets, restricted permissions and no Claude API key requirement. Pin CI actions, cancel obsolete jobs, ensure path-filtered required checks still complete. Use local hooks for fast checks and CI as the enforceable gate. Report unsupported branch protections or runner/billing limitations.

## 11. Proposed independently runnable delivery stages

Each stage has its own approved spec, working build, relevant tests, review and explicit manual demo. Intermediate capabilities remain usable; pending future screens must not expose dead controls. Existing stages cannot regress.

| Stage | Complete increment | Demonstration |
|---|---|---|
| S00 | Repository/Claude kit, toolchain, CI, empty native shell and theme/localization foundation | Fresh checkout builds; shell opens offline |
| S01 | Permissions, local-only PhotoKit boundary, lazy grid, empty/error states | Browse synthetic and real locally available photos |
| S02 | Viewer, filmstrip, zoom, stable navigation, basic sort and resume | Select/scrub/reopen photos without wrong-image callbacks |
| S03 | Shared action state machine, Skip, Favorite, equivalent buttons and applicable Undo | Swipe/buttons agree; favorite changes in Photos; failure preserves state |
| S04 | Pending deletion queue, Undo, review, confirmed commit and crash reconciliation | Cancel or confirm safely; counts correct; restart preserves pending work |
| S05 | Review progress, review-again, latest-N, aggregate stats, largest sorting and external-change reconciliation | Change filters and Photos externally without data corruption |
| S06 | Complete hardening, localization validation, large-library performance, offline/privacy evidence and release | All v1 use cases and gates pass on stated environments |

These stage boundaries are proposed. Refine if required to make every stage a genuine vertical slice. S00-S06 are delivery increments; only the completed sequence is Offline v1.

## 12. High-performance reference examples

Reviewed on 21 November 2026. These are source references and patterns, not benchmarks of our app. Sample code may target older SDKs; adapt and validate rather than copy an entire architecture. Inspect licenses before code reuse.

| Official reference | Useful example/pattern | Adaptation for this product |
|---|---|---|
| [Apple PhotoBrowse sample](https://developer.apple.com/documentation/photokit/browsing-and-modifying-photo-albums) | Grid controller, preheat ranges, image manager, Photos updates | Reuse the bounded preheating idea, enforce offline options and protect reused cells from stale deliveries. Do not import its video/album scope. |
| [Loading and caching assets](https://developer.apple.com/documentation/photokit/loading-and-caching-assets-and-thumbnails) | Sized image requests and batch caching | Thumbnail pixel sizes, a bounded adjacent window, matching cache/request options. |
| [Demystify SwiftUI performance, WWDC23](https://developer.apple.com/videos/play/wwdc2023/10160/) | View identity, dependencies and update cost | Stable asset identity; small observable state; no costly work in view body. |
| [Image network option](https://developer.apple.com/documentation/photos/phimagerequestoptions/isnetworkaccessallowed) | Explicit iCloud download control | Set false centrally, including cache paths; model unavailable results. |
| [Resource network option](https://developer.apple.com/documentation/photos/phassetresourcerequestoptions/isnetworkaccessallowed) | Local resource request behavior | False for resource reads too; cancellation and unavailable are expected outcomes. |
| [PHAssetChangeRequest](https://developer.apple.com/documentation/photos/phassetchangerequest) | Favorite changes and deletion inside change blocks | Serialize mutations; await success before updating confirmed counters. |
| [PHAssetResource.dataSize](https://developer.apple.com/documentation/photos/phassetresource/datasize-5lxva) | Current docs expose optional resource byte size | Verify SDK/deployment availability before selecting it; nil means unknown. Avoid old private fileSize snippets. |

Two deliberately small, original illustrative patterns (not compiled or benchmarked here):

```swift
// Centralize this policy. Also apply it to preheating requests.
func makeOfflineThumbnailOptions() -> PHImageRequestOptions {
    let options = PHImageRequestOptions()
    options.isNetworkAccessAllowed = false
    options.isSynchronous = false
    options.deliveryMode = .opportunistic
    options.resizeMode = .fast
    return options
}
```

An opportunistic request may deliver more than once. This factory alone is not a safe image loader; the implementation also needs main-actor delivery, cancellation and current asset/request identity checks.

```swift
// Pure action policy can be tested without UI or PhotoKit.
enum PhotoDecision { case skip, stageDeletion, favorite }
func decision(horizontal: Double, vertical: Double,
              threshold: Double) -> PhotoDecision? {
    guard threshold > 0 else { return nil }
    if abs(horizontal) > abs(vertical), abs(horizontal) >= threshold {
        return horizontal < 0 ? .stageDeletion : .skip
    }
    if abs(vertical) > abs(horizontal), vertical <= -threshold {
        return .favorite
    }
    return nil
}
```

This intentionally does not handle velocity, zoom state or animation; the spec must define those separately. Test diagonal ties, cancelled drags, both horizontal directions and downward drags. No claim that this is the optimal final gesture implementation.

Claude references: [best practices](https://code.claude.com/docs/en/best-practices), [subagents](https://code.claude.com/docs/en/sub-agents), [skills](https://code.claude.com/docs/en/skills), [hooks](https://code.claude.com/docs/en/hooks), [memory](https://code.claude.com/docs/en/memory), [settings](https://code.claude.com/docs/en/settings), [sandbox](https://code.claude.com/docs/en/sandboxing). Verify configuration syntax and feature availability during actual setup.

## 13. Historical context and remaining setup inputs

Earlier business ideas: ads every 50 photos; $1/month or $10/year ad removal; $2/month or $20/year no tracking; optional supporter $3/month or $30/year. They are deferred and must not leave monetization or tracking scaffolding in Offline v1. Prior market forecasts and download estimates are not validated product requirements.

Inputs to discover during setup: actual repository contents, project path, Claude/Xcode/Swift versions, signing team and bundle identifier, approved service paths, CI macOS availability/costs, exact OS minimum and license. Keep private identity values in ignored local configuration. None prevents drafting complete specifications now.

Source context: current conversation; `Photo_Cleaner_Development_Context_EN.md` v0.2 (12 Nov 2026); product questionnaire/answers; latest strict-offline instruction. This consolidation supersedes incompatible older setup/runtime scope while retaining the owner's development controls.
