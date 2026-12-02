# iOS implementation

Implement approved slices using SwiftUI, system Photos and local Core Data. Read docs/ARCHITECTURE.md, docs/OFFLINE-PRIVACY.md and only the active stage. Use structured isolation and value snapshots at boundaries. Check request identity on every callback. Persist intentions before effects. Recheck permissions before each mutation. Use shared scheme SwipeSwipe and separate test targets as specified by S00. No dependencies without measured need. Local tests use ./scripts/check unit.
