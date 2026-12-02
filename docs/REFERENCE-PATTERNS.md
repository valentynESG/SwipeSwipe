# Sources and original implementation sketches

Primary documentation reviewed 2026-12-02. The Apple sample article contains source excerpts; the downloadable project was not built or audited. No vendor implementation copied. Inspect the distribution license and retain notices before any later reuse.

| Source / symbol | Adaptation | Risk and validation |
|---|---|---|
| [PhotoBrowse sample article](https://developer.apple.com/documentation/photokit/browsing-and-modifying-photo-albums.md), grid startCachingImages/stopCachingImages and representedAssetIdentifier check | Diff bounded windows and reject reused-cell callbacks | Match sizes/options; rapidly scroll and reorder while injecting delayed callbacks |
| [Loading and caching](https://developer.apple.com/documentation/photokit/loading-and-caching-assets-and-thumbnails.md), PHCachingImageManager | Display-size pixel thumbnails; one active detail request | Profile allocations, memory pressure and cancellation on device |
| [WWDC23 SwiftUI performance](https://developer.apple.com/videos/play/wwdc2023/10160/), identity and dependencies | Stable asset ID and narrow observable state | Inspect body reevaluations and frame times during scrubbing |
| [Image request](https://developer.apple.com/documentation/photos/phimagerequestoptions/isnetworkaccessallowed) and [resource request](https://developer.apple.com/documentation/photos/phassetresourcerequestoptions/isnetworkaccessallowed) options | Central local-only policy for render, preheat and byte counting | A cached preview does not prove original residency; test cloud-only and unknown |
| [dataSize](https://developer.apple.com/documentation/photos/phassetresource/datasize-5lxva.md) | Optional Int, documented iOS 27.0+. If installed SDK lacks symbol, build fallback only; otherwise guard OS availability. | nil = unknown. For original primary still, choose one unambiguous .photo resource. Exclude paired motion, alternates, edited derivatives and adjustments. Ambiguous/missing stays unknown. User-initiated cancellable local streaming for selected IDs only, one resource at a time; sum bytes without buffering. |
| [PHAssetChangeRequest](https://developer.apple.com/documentation/photos/phassetchangerequest) | Recheck capability, then serialize system writes | Test external edits, callback loss and system consent on device |

Claude Code official reference: [settings and precedence](https://code.claude.com/docs/en/settings), [sandbox](https://code.claude.com/docs/en/sandboxing), [agents](https://code.claude.com/docs/en/sub-agents), [skills](https://code.claude.com/docs/en/skills), [memory and scoped rules](https://code.claude.com/docs/en/memory), [hooks](https://code.claude.com/docs/en/hooks). Target documented project layout. No pinned model, hooks, MCP, or agent teams. Sandbox documentation describes additional managed-setting precedence from 2.1.285 onward. No minimum binary compatibility certified here. S00 records and checks the actual CLI, capability discovery and effective configuration on the Mac; stop shell execution if unsupported.

Original pseudocode, deliberately SDK-independent:
```text
thumbnailOptions = {networkAccessAllowed:false, synchronous:false, delivery:opportunistic}
key = (assetID, revision, targetPixels, cropMode, generation)
onRebind: invalidate old key; cancel old request; install new key BEFORE request
onDelivery(key, result) on main actor:
    ignore if key differs or request already terminal
    if cancelled or error: finish once with matching status
    else if degraded: publish preview if present, remain open
    else: finish once with local image or unavailable
onWindowChanged: stop(old - new, oldOptions); start(new - old, sameOptionsAsRender)
onSizeOrOptionsChange: stop entire old window with old options before replacing
onMemoryWarning: invalidate generations, cancel loads, stop all caching, clear cache
resourceOptions = {networkAccessAllowed:false}; cancel stream on scope change

advance(orderedIDs, current, eligible, delta):
    walk from current + delta toward the edge for first eligible ID
    if none, walk from current - delta toward opposite edge; otherwise return grid
reduce(idle, acceptedSkip): persist reviewed; on save success advance(delta:+1)
reduce(busy, anyGesture): return unchanged

commit(selection):
    transaction: validate all rows pending; insert op + exact item snapshots; mark committing
    performChanges once for op; never silently drop a missing selected ID
    confirmed: transaction only if op still committing: add totals; remove rows; mark committed
    cancelled/failed: transaction: unlock rows; keep pending; record result
    no callback on restart: mark unknown; refetch currently authorized IDs
    accessible survivors -> offer explicit new selection and consent
    missing/revoked -> unresolved row, allow forgetting locally; no historical credit
```
For interrupted favorite writes, refetch the flag. If the desired state is visible, show system state but do not infer an app-confirmed mutation, issue Undo or auto-advance. Allow an explicit new action. On local-save failure after a confirmed system write, freeze related actions and retry the idempotent finalization while receipt is available; after restart apply unknown-outcome recovery.
