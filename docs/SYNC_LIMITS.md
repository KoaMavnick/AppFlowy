# Notely Sync Latency & Honest Limits (`/docs/SYNC_LIMITS.md`)

This document states the exact expected sync behaviour, latency bounds, and known limitations for Notely's v2 sync engine.

---

## Expected Sync Latency by Device State

| Platform & State | Transport Mechanism | Typical Propagation Latency | Notes |
|---|---|---|---|
| **Android — Foreground** | Native Firestore `addSnapshotListener` on `users/{uid}/sync_meta/head` | **1–3 seconds** | 1.5s local coalescing debounce on sender + instant single-doc listener wake on receiver. |
| **Linux — Window Focused** | Adaptive cursor poll (`sync_meta/head` + `rust_head`) + 1.5s debounced push | **2–16 seconds** | Linux lacks official Firestore gRPC Flutter SDK support; checks 1-doc watermark every 15s (or pushes in ~1.5s when editing locally). |
| **Linux — Hidden in System Tray** | Adaptive background poll via `StatusNotifierItem` background process | **15–60 seconds** | Window closes to tray when enabled; `Ctrl+Q` / Tray Quit flushes outbox cleanly before exit. |
| **Android — App Backgrounded / Screen Off** | FCM silent data wake (`notifyPeersOnSyncChange`) + `WorkManager` periodic fallback | **Seconds (with FCM) / 15–60+ min (WorkManager/Doze)** | Without Firebase Blaze Cloud Functions deployed, closed-app sync relies solely on OS `WorkManager` (Android enforces a 15 min minimum and defers under Doze). |
| **Android — Force-Stopped / Swiped Away on Restricted OEMs** | Pending outbox survives on disk; `WorkManager` after next OS window or app reopen | **On next OS job or launch** | Android stops all listeners when an app is force-stopped in System Settings. |
| **Signed Out / Local Offline Mode** | Disabled (`Local only`) | Local only | Zero network requests while signed out; merges cleanly with cloud without duplicating existing notes upon sign-in. |

---

## Known Architectural & Verification Limitations

1. **Linux Realtime Stream vs Adaptive Poll**: Official `cloud_firestore` Flutter SDK does not support Linux desktop. Linux uses HTTP REST `sync_meta/head` watermark polling (15s active / 60s backgrounded) rather than a persistent gRPC bi-di stream, keeping Spark quota usage low (~1 read per check).
2. **Firebase Cloud Functions Plan Requirement**: `firebase/functions/index.js` requires upgrading `notely-9b175` to the Firebase **Blaze** plan before `firebase deploy --only functions` succeeds. Until deployed, Android `NotelySyncBridge` still provides 1–3s foreground realtime sync via `addSnapshotListener` and 15-minute `WorkManager` fallback sync.
3. **Locked / Encrypted Pages**: Encrypted notes (`<vault>/<viewId>.enc`) sync strictly as client-side AES-256-GCM ciphertext envelopes; server-side full-text search cannot read them, and concurrent modifications on different devices without unlocking first surface in the Conflict Center (`Keep Mine` / `Use Remote` / `Keep Both`).
4. **Media Transfer Caps**: Firestore change payloads are compressed with gzip and chunked cleanly for structured items; large binary attachments (>5 MB) in Firebase Storage (`notely-9b175.firebasestorage.app`) create lightweight placeholders on peer devices and download on demand when tapped (up to 50 MB enforced by `storage.rules`).
5. **Test Environment Coverage**: Multi-device, concurrent-merge, offline-convergence, delete-tombstone, crash-mid-push, `±1d` clock-skew, >650KB chunked payload, encrypted-vault, media-queue, and 1,500-op 3-device soak tests were verified against `InMemorySyncTransport` + `MockClient` + real `SyncJournal`; live end-to-end testing on two physical devices with Firebase console Blaze/emulator credentials remains manual per [`/docs/SYNC_TEST_CHECKLIST.md`](./SYNC_TEST_CHECKLIST.md).
