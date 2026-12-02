# Runtime privacy



The production app must work after installation with Wi-Fi/cellular off, and must also initiate no network traffic when connectivity is on. Prohibit app API clients, localhost services, URLSession/network libraries, sockets, remote assets/fonts, embedded web content, CloudKit, push registration, remote configuration, telemetry, crash-report uploads, ads and billing SDKs. Do not add a backend health check or connectivity monitor.

PhotoKit is a local system framework, not a remote service integration. Every relevant image/resource request and preheat path explicitly disables network access. Cloud-only content remains unavailable; no retries that enable downloads. Availability is per resource/rendition: a cached thumbnail does not prove the original is on-device. Provide a non-blocking unavailable state and a separate filtered view of items discovered unavailable. Do not scan every original at launch just to classify residency. “Local” can be unknown until a bounded request resolves it.

Photos remains source of truth for assets and favorite state. A user's enabled iCloud Photos can independently synchronize system-library favorite/deletion changes. The app cannot disable or guarantee the absence of operating-system networking. Communicate this boundary accurately: no app transmission/download, but system Photos behavior belongs to the device account. Do not promise that modifying a synced system library affects only that physical phone.

App stores contain IDs and minimal progress/settings/operation metadata, not photo binaries or EXIF copies. No persistent custom thumbnails by default; bounded in-memory caches. Diagnostics stay local and omit asset identifiers, filenames, images and sensitive metadata from routine logs. No secret credentials or personal photos in fixtures, screenshots, commits or CI artifacts.

Development is a separate boundary: Claude API, GitHub, documentation and dependency downloads require network and are allowed for development. Never send personal photo-library content to the coding assistant. Runtime offline is not a promise that Claude itself works offline.


Use .readWrite authorization with a human-readable Photos usage description. Inspect entitlements, linked frameworks, dependencies, privacy manifest obligations, compiled resources and device traffic with connectivity enabled as well as airplane mode. Compare process attribution against a quiet system baseline; OS sync is separate. Exclude the complete local store directory including SQLite sidecars from backup at creation. Recheck the exclusion after migrations. State can be lost on uninstall; the app cannot control device-level Photos backup. No identifiers in logs or exported traces.
