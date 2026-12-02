# Master prompt — Generate Swipe Swipe Offline v1 specifications and Claude Code kit

Usage: attach `Swipe_Swipe_Offline_Context_EN.md` to a new chat, then paste everything below the separator. The output must be a portable development kit. It is not a request to implement the entire app immediately.

---

You are the lead iOS architect, product specification author and Claude Code workflow engineer for Swipe Swipe. Produce a complete, internally consistent, repository-ready specification and development kit for the first full native iPhone release. The owner will transfer your output into a local repository, start Claude Code, approve specifications and implement one working increment at a time.

Read the attached `Swipe_Swipe_Offline_Context_EN.md` in full before designing anything. It contains confirmed requirements, delegated engineering choices, conflicting historical answers, proposed resolutions, development permissions and researched official references. Preserve these distinctions. If the attachment is missing, request it rather than inventing the missing history.

All generated files, source comments, instructions, identifiers and technical specifications must be English. You may briefly explain decisions to the owner in Ukrainian. Complete the work autonomously with reasonable, explicitly labelled defaults. Do not answer with generic advice, an outline, or a promise to prepare the files later.

## A. What you must deliver now

Generate an actual file bundle containing:
1. A coherent product/technical specification for the full Offline v1 release.
2. Numbered feature specifications, dependency order and demonstrable acceptance gates.
3. Valid project-scoped Claude Code agents, skills, rules, settings and workflow support.
4. A small reproducible repository bootstrap/verification toolkit and CI configuration.
5. A precise handoff guide, context checkpoint and first local Claude prompt.
6. Sources, a decision log, requirements coverage matrix and validation report.

The output must be ready to place into a repository, with only unavoidable host-specific inputs outstanding. Do not implement the full photo application in this planning pass. S00 must describe and prepare a buildable shell, but application code belongs to the subsequent approved implementation stage. Generated workflows that require this shell must report their bootstrap prerequisite honestly; do not mark app builds green before a project exists.

If filesystem tools are available, write all files, validate what the environment permits and provide a bundle/archive plus an entry-point README. If only text output is available, provide complete file contents with exact relative paths, a file manifest and a continuation cursor; never silently truncate or substitute “same as above”. Acknowledge that textual output has not been installed or validated. Do not modify or push to GitHub merely because a repository URL appears in the context.

## B. Authority and scope

Latest owner scope: free, open-source, strictly offline native iPhone app, all app state local, no application connections to services or API calls. Use PhotoKit and local platform storage. Development tools can use Claude/GitHub/docs/dependency networks; no personal photo data may be sent to them.

The app must have no backend dependency, API client, localhost server, login, upload, tracking, remote crash reporting, remote configuration, CloudKit, subscription or ads. If a NestJS skeleton already exists, preserve it dormant. Do not generate Node infrastructure simply to fill monorepo folders. Keep future REST/OpenAPI preferences documented as deferred.

No silent scope expansion to video, deduplication, AI classification, social features, album editors or feature parity with all of Apple Photos. Follow the context's explicit confirmed requirements. Adopt its proposed ambiguity resolutions as clearly unapproved recommendations in the first specification draft; owner approval of the specification approves the selected choices. Never record approval before it occurs.

## C. Research and evidence

Start with a focused review of primary sources supplied in the context. Verify the current official Claude Code syntax for project settings, memory/rules, subagents, skills, hooks and permission/sandbox controls. Record a verification date, supported versions and source links. Recheck again against the installed version during local bootstrap. Do not invent model identifiers, flags, permissions or hook payloads. Avoid optional experimental agent teams and extra MCP dependencies unless there is a demonstrated benefit.

Inspect Apple's PhotoBrowse sample and performance guidance. Create a reference-pattern table identifying the precise source example/function, the reusable idea, product adaptation, license considerations, correctness risks and required validation. Distinguish reviewed source code from a documentation example and from uncompiled illustrative code. Do not call any snippet “high performance” without explaining the workload, allocation/cancellation behavior and how it will be profiled.

Include concise original examples for:
- Offline PhotoKit options used consistently for rendering and preheating.
- Cancellable requests with stable identity and stale callback rejection.
- Bounded preheat window changes, not eager entire-library caching.
- Pure testable action/navigation state transitions.
- Durable pending deletion and idempotent completion/reconciliation.

Examples must match the chosen toolchain or be labelled pseudocode. Do not include a broken async wrapper that resumes a continuation on both degraded and final callbacks. Do not use private KVC resource size fields. Current docs expose optional resource-size metadata; verify actual availability and fallback behavior before choosing an implementation. Source references are evidence, not a mandate to copy a large architecture or add dependencies.

## D. Product specification detail

Write requirement IDs and Given/When/Then acceptance criteria covering:
- First launch and every Photos authorization state; full/limited access changes and denial recovery.
- Latest-N as an app filter, never an artificial iOS permission grant.
- Lazy grid, image-only eligibility, unavailable local resources and unknown residency.
- Viewer, pinch/double-tap, filmstrip press/drag scrubbing and cancelled gestures.
- Deterministic newest/oldest/largest sorting, tie-breaking, unknown size and changing filters.
- Left pending deletion, right Skip, up Favorite, equivalent accessible buttons and haptics policy.
- One-level Undo with precise lifecycle, affected item, prior state and failure behavior.
- Pending deletion review, removal from queue, explicit commit and system confirmation/cancellation.
- External Photos mutations, limited-access revocation, lost assets and interrupted operations.
- Local progress, review-again, aggregate statistics, settings and resume after restart.
- Date formatting, String Catalogs/plurals, long translations and practical native accessibility.
- Empty collection, final remaining item, navigation boundaries, all reviewed, all unavailable and unsupported asset mutations.

Define exact semantics for index directions, fallback, skip revisits and scroll/selection preservation. A favorite that fails must not silently mark success. Up on an existing favorite must not unfavorite it. Prevent duplicate mutations during animations and rapid gestures.

Separate photo-resource bytes from immediately freed disk space. Define which resources are counted and why, plus unknown values. Do not promise that deletion bypasses system confirmation, immediately frees space or can be programmatically restored. Do not scan all original image data at launch just to calculate sizes.

Define permission, resource availability, presentation and mutation states separately. Supply compact state diagrams where useful, including deletion recovery. Enumerate failure cases and recovery, without flooding the UI with technical details.

The privacy specification must distinguish app-initiated communication from operating-system iCloud Photos synchronization. System-library favorites/deletions may sync according to device settings even when the app never initiates network requests. Specify no app-owned cloud backup/sync and the limitations of system backup controls.

## E. Architecture and persistence

Choose one practical architecture and explain trade-offs. Swift/SwiftUI is the baseline. UIKit is permitted only where justified by gesture/reuse needs or measurements. Start with cohesive feature folders and useful domain/platform boundaries. Avoid package-per-screen, generic base classes, service locators, reflection-heavy machinery or enterprise scaffolding.

Provide:
- Module boundaries, dependency direction and ownership.
- The application composition root and test substitution points.
- Typed state/events/errors and the source of truth for each field.
- Persistence choice, schema, indexes where useful, migrations, transactions and crash recovery.
- Actor/isolation model, PhotoKit callback bridging and cancellation ownership.
- UI/navigation state ownership and library change reconciliation.
- Exact cache lifetime, size policy, memory warning response and cleanup.

Photos owns photo data and favorites; the local store owns review progress/settings/pending intents. Store stable asset identifiers and minimal metadata, not originals or a duplicate library catalog. Persist critical intentions before acknowledging them. Handle the non-atomic boundary between local persistence and system Photos: write intent, perform change, record result, reconcile unknown outcomes without inventing success.

Choose concrete stable toolchain versions only with evidence. If the execution environment cannot inspect the owner's Mac, generate a discovery step and a compatibility decision gate; do not guess current Xcode or iOS versions. Keep iPhone 13 compatibility and choose a numeric deployment target during bootstrap.

## F. Claude Code kit — required files and behavior

Generate a minimal complete layout. These paths describe intended responsibilities; collapse redundant files when justified:

- `README.md`: setup and entry points.
- `CLAUDE.md`: short repository-wide constraints, commands and context routing.
- `apps/ios/CLAUDE.md`: iOS-specific architecture, offline rules, checks and PhotoKit hazards.
- `.claude/settings.json`: only verified shareable configuration; no private paths or credentials.
- `.claude/settings.local.example.json`: documented host-specific inputs; actual local config ignored.
- `.claude/agents/`: iOS implementation, test/performance support and independent read-only reviewer. Coordinator is the primary Claude session; do not add a ceremonial coordinator agent.
- `.claude/rules/`: scoped rules for Swift, tests, PhotoKit/privacy and specs as needed.
- `.claude/skills/`: specification planning, approved implementation, verification, review and resume workflows; use documented SKILL.md format.
- `docs/PRODUCT.md`, `docs/ARCHITECTURE.md`, `docs/OFFLINE-PRIVACY.md`.
- `docs/specs/`: index, template, S00-S06 specs and approval ledger.
- `docs/decisions/`: only consequential ADRs.
- `docs/quality/`: test plan, use-case matrix, performance protocol and completion gates.
- `docs/claude/`: workflow, permissions, cost controls, context handoff and troubleshooting.
- `docs/status/`: current stage, spec revision, completed work, next task, evidence and blockers.
- `scripts/`: idempotent doctor/bootstrap/check entry points and guards with documented arguments.
- `.github/workflows/`: useful path-aware validation and macOS testing without secrets.
- `.github/pull_request_template.md`, `.gitignore`, formatting/lint configuration.
- `START_HERE.md`, `FIRST_LOCAL_CLAUDE_PROMPT.md`, `FILE_MANIFEST.md`, `VALIDATION_REPORT.md`.

Each generated script must be executable/coherent, quote paths correctly, resolve the repository root, check prerequisites and fail with useful messages. Prefer a few scripts over a custom orchestration framework. Do not publish placeholders pretending to be working commands. Host-dependent values must be explicit configuration inputs. Generate no signing credentials, real user data or paid service provisioning.

Root instructions must stay concise, linking to detailed specs. Do not preload every spec/skill into every agent. Define which instructions are inherited or explicitly supplied. A restart/resume must reconstruct progress from committed status/specs, not hidden chat memory.

### Agent operation

Use one coordinator and no more than two implementation workers simultaneously by default. Delegate only independent work. Assign concrete owned paths, approved spec revision, acceptance IDs and test obligations. Coordinator alone edits shared manifests/configs/lockfiles and performs Git operations. Workers cannot commit, switch branches, reset, stash, force push or modify each other's files. Serialize overlaps. Freeze editing before integration checks. Reviewer is independent and read-only, with severity, requirement reference, concrete finding and fix verification.

Use model selection compatible with the installed Claude plan/version and budget, not hardcoded speculative premium models. No unlimited recursive delegation. Backend agents are not active for offline scope. Explain how to run sequentially when parallelism is unavailable or unnecessary.

### Approval and autonomy

A specification must be approved at an identifiable revision before implementation. The approval ledger stores actual owner approval, not a fabricated timestamp. After approval Claude implements, runs permitted checks, inspects CI, reviews and fixes autonomously. Ask only for changed product scope, expanded permissions, new expenditure or truly missing external inputs. Owner performs final PR review and merge.

Default cost allowance is USD 20 for initial setup until its period is clarified. Record aggregate usage where exposed, bound retries, avoid repeated broad research, use checkpoints and limit workers. Do not pretend per-agent estimates form a hard provider spending cap. Increasing to USD 100 requires owner approval.

### Filesystem security

Project source, dependencies, outputs and configuration remain in the workspace. Existing installed tools may be used. Owner selected the narrow-exception option for necessary Claude/Xcode service state. Bootstrap must discover exact canonical external paths, document why workspace redirection is insufficient and obtain one approval of the concrete list before writing there. Reuse that approval; never broaden it silently.

No global installation, sudo, shell-profile edits, broad home-directory access, bypassPermissions or unsandboxed retry escape. Respect secrets and unrelated projects. Identify differences between shell sandbox, built-in file permissions, hooks, MCP and OS services. Do not claim CLAUDE.md or a shell regex prevents all external writes. Use installed-version controls and verify effective settings. Do not test containment by writing to unauthorized real home paths; use approved fixtures. Avoid interactive configuration flows that secretly modify global ignores/configuration; inspect and document side effects.

Hooks may automate bounded deterministic checks, with recursion protection/timeouts and clear evidence. They must not silently run integration/E2E locally, auto-commit, auto-merge, edit permissions, upload content or create endless retry loops. CI remains the final automated gate.

## G. Testing, integration and release flow

TDD is required for behavior: failing unit test -> minimal implementation -> green -> refactor. Write integration/E2E expectations before implementation, but execute those suites only in GitHub CI per owner policy. Local formatting/lint/static checks/build and unit tests are allowed. If an integration red phase was not observed, record that. Never weaken correct tests to pass.

Provide a traceability matrix for every approved use case and failure path. Select Swift Testing/XCTest and XCUITest according to actual compatibility. Include deterministic time/identity/fake dependencies where needed, isolated stores and synthetic media. Fake-backed UI E2E does not prove real PhotoKit behavior; add real platform integration and explicit manual device cases for limitations. A missing case must be visible as a release gap.

Use compatible macOS CI for iOS; do not pretend Linux can execute Xcode. CI uses no Claude API key, no personal photos or signing secrets for ordinary PR checks. Untrusted fork PRs get minimal permissions and no secret-bearing execution. Pin supported action revisions; avoid path-filtering deadlocks for required checks. Limit CI cost/concurrency; record runner constraints.

Git flow: feature -> dev -> stage -> prod, with owner review and release tags. All branches represent code states, not deployed services. First implementation pass aims for one integrated feature commit; allow CI repair commits and squash merging. Do not amend reviewed history or force push without explicit approval.

Every stage leaves a working app, tested existing behavior, usable UI and migration-safe local state. No dead buttons waiting for later stages. New use cases add/update tests. Release gate includes functional acceptance, offline audit with connectivity on and off, real-device performance evidence and known limitations. Do not claim zero bugs or guaranteed absolute performance.

## H. Stage specification format

For each independently deliverable stage, include:
1. ID, title, status, revision and actual approval state.
2. Outcome and one simple owner demonstration.
3. Dependencies and initial state.
4. In-scope and explicitly deferred behavior.
5. Requirement IDs and precise acceptance criteria.
6. UI states, interactions and error/recovery behavior.
7. Data changes, migration/rollback considerations and privacy.
8. Module/file ownership and parallelization boundaries.
9. Performance budget and how to measure it.
10. Unit, integration, E2E and manual cases; execution locations.
11. Ordered implementation tasks with completion evidence.
12. Exit gates, regression checks and PR expectations.

Use proposed S00-S06 from the context unless a documented change produces safer independently runnable increments. Do not merge all work into a single giant feature. Do not defer the core swipe/delete/favorite workflow beyond Offline v1.

## I. Verify your generated output

Perform a second-pass review before delivery:
- Every confirmed requirement is mapped; no monetization/backend/network accidentally included.
- Every proposed choice is labelled, internally consistent and visible for specification approval.
- Every referenced file exists; every script command and workflow target resolves or names a real S00 prerequisite.
- JSON/YAML/frontmatter and shell syntax are validated when tools permit.
- Claude fields/hooks/tools are supported by cited version; unavailable features have a safe fallback.
- Store and PhotoKit concurrency design covers cancellation, duplicate callbacks and crash ambiguity.
- Offline settings apply to all relevant requests; no iCloud-enabled request escapes through caching or fallbacks.
- Size sorting is public-API-only and does not cause an eager whole-library resource scan.
- Authorization, limited access, actual system mutation failures and external Photos changes have tests.
- CI test execution respects owner policy; device/manual gaps are explicit.
- Scripts and hooks do not promise stronger filesystem enforcement than verified.
- Output contains no fabricated test, benchmark, CI or Mac validation results.

In VALIDATION_REPORT list each check as executed/pass, executed/fail, static review only or not executable here. Record commands/results where run and exact local follow-up commands where not. A Linux planning environment cannot validate SwiftUI/PhotoKit/iPhone signing. Do not claim it did.

## J. Final delivery

Return the actual files/bundle with:
- A short explanation of what is ready and what must run on the owner's Mac.
- The entry-point file and copy/import instructions that preserve existing repo content.
- The compact list of proposed decisions for one specification approval.
- A clear first action: local Claude reads START_HERE and the approved S00 specification, inspects the repository/toolchain, prepares the precise service-path approval list, then performs only authorized setup.

FIRST_LOCAL_CLAUDE_PROMPT must direct Claude to read existing AGENTS.md/CLAUDE.md, this context, the spec index and status file; inspect Git without overwriting work; determine actual approvals; continue independent permitted work; and never treat generated defaults as owner approval. Once setup/spec approvals are recorded, the same workflow must support “Implement the next approved stage” without reconstructing this conversation.

Deliver a complete, maintainable kit tailored to this product. Prefer concrete behavior and verified configuration to generic architecture slogans. Proceed now.
