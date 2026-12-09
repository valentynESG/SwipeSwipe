# Stage order

| Stage | Increment | Status |
|---|---|---|
| [S00](S00.md) | Native shell | r1 · approved 2026-12-02 · local green, CI deferred |
| [S01](S01.md) | Authorization and gallery | r1 · approved 2026-12-02 · local unit and build green; owner permission checks pending; CI deferred |
| [S02](S02.md) | Viewer and navigation | r1 · approved 2026-12-02 · local unit (51/0) and build green; owner verified filmstrip drag and release; other manual checks pending; CI deferred |
| [S03](S03.md) | Review actions | r1 · approved 2026-12-02 · spec-reviewed 2026-12-03; local unit 79/0 and build green after review fixes; owner verified Skip, up-swipe Favorite and Undo, and after the fixes Favorite, Undo and the restored flag in Photos; other manual checks pending; owner decisions 2026-12-03 (migration Try Again, unsaved Undo) implemented, unit run pending; CI deferred |
| [S04](S04.md) | Durable deletion | r1 · approved 2026-12-03 · implemented locally; type-check green; unit run 1 red (2 cases, fixed in source), re-run and build await the owner run; manual checks pending; CI deferred |
| [S05](S05.md) | Progress, filters and estimates | r1 · approved 2026-12-03 · implemented locally; type-check green; local unit and build await the owner run; manual checks pending; CI deferred |
| [S06](S06.md) | Release verification | r1 · approved 2026-12-03 · implemented locally; type-check green; unit, build and Release build await the owner run (2026-12-03 attempts stalled before testing, 0 executed); UI cases for A01–A04 written (CI only); device, accessibility and CI evidence pending; not release-ready |
| [S07](S07.md) | Viewer, gestures and appearance | r16 · approved 2026-12-09 (r15 and r16 2026-12-09; r13 and r14 2026-12-08; r1 to r3 2026-12-03, r4 to r8 2026-12-04, r9 to r12 2026-12-05) · in progress locally; unit run, build and device checks pending; CI deferred |

Implement in listed order. Approvals belong in APPROVALS.md. Changed behavior requires a new revision.
