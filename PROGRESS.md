# Notely Real-Time Sync Engine Progress

Branch: `feat/realtime-sync-engine`
(Prior feature milestones are archived in `docs/CHANGELOG.md`.)

## Part 1: Diagnose
- [x] **1–6. Diagnose current sync & write `/docs/SYNC_DIAGNOSIS.md`** (`done`): Audited Rust `firebase_sync.rs`, `flowy-document`, `flowy-database2`, `flowy-folder`, `NotelyCloudExtrasSync`, `SecurityVaultService`, `MediaStorageProvider`, `device_id.dart`, `rust_sdk.dart`, and `firestore.rules`; documented root causes of "only syncs on open" and recommended architecture before any code edits.

## Part 2: Design & Build the Sync Engine
- [ ] **7. Core sync engine (append-only change log, HLC, durable outbox, transactional inbox/apply, tombstones, reconciliation, resumable initial bootstrap, dry-run & backup)**: pending
- [ ] **8. Live sync (Android realtime Firestore subscription + Linux adaptive short-poll & focus/network-aware wakeup)**: pending
- [ ] **9. Android background sync (WorkManager periodic fallback, FCM data push wake + Cloud Function code/instructions, Doze/battery guidance & token hygiene, no persistent foreground service)**: pending
- [ ] **10. Linux/desktop background sync (system tray "keep running on close", tray menu Sync now / Open / Quit, flush outbox on Ctrl+Q/Quit, optional systemd user service)**: pending
- [ ] **11. Media & attachments sync (Firebase Storage resumable/queued transfer, SHA-256 content-hash dedupe, separate retry queue, large-file placeholder + on-demand download, Wi-Fi-only toggle)**: pending
- [ ] **12. Locked/protected pages sync (opaque AES-256-GCM ciphertext sync without server keys/passwords, plaintext metadata only)**: pending
- [ ] **13. Security rules & auth gating (`firestore.rules` via `firestore-rules-author`, `storage.rules`, rules tests, payload size bounds, signed-out offline safety & merge without duplication on sign-in)**: pending
- [ ] **14. Cost control & batching (1–2s coalescing debounce, batched writes, gzip/zlib compression for large payloads, cursor queries, zero per-doc listeners, quota math)**: pending

## Part 3: Visibility & Control
- [ ] **15. Sync status UI & Sync settings page (header/sidebar indicator, Sync settings page, last sync time, pending count, per-device list + remove, Sync now, pause/resume, Wi-Fi media toggle, readable error log, Reset & re-sync with warning+backup)**: pending
- [ ] **16. Conflict center (list of conflict copies with one-tap compare & resolve)**: pending
- [ ] **17. Non-blocking failure UX (never infinite spinners, clear error reasons & retry paths, never block editing)**: pending

## Part 4: Testing & Verification
- [ ] **18. Automated multi-device & soak tests (2–3 simulated devices: background propagation without open, concurrent doc/field merge, offline convergence, delete tombstones + stale device non-resurrection, crash mid-push/mid-apply, duplicate/out-of-order/±1d clock skew, large payload & media, divergent initial sync, old-format fixture migration, thousands-op soak test)**: pending
- [ ] **19. Build verification & `/docs/SYNC_TEST_CHECKLIST.md` (`flutter analyze`, `cargo check`/`cargo test`, platform builds if env supports, manual device test checklist)**: pending
- [ ] **20. Documentation (`/docs/SYNC_SETUP.md` & `/docs/SYNC_LIMITS.md`)**: pending
- [ ] **21. Final regression, `PROGRESS.md` finalization & `/docs/CHANGELOG.md` entry**: pending
