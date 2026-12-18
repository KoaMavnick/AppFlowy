# Notely Sync Architecture Diagnosis (`/docs/SYNC_DIAGNOSIS.md`)

**Scope:** Read-only audit of Notely (`main` / `feat/realtime-sync-engine`) prior to implementing the new sync engine.
**Target platforms:** Linux desktop (primary), Android (secondary).
**Firebase project:** `notely-9b175` (`firebase_config.dart`, `firestore.rules`, `firebase.json`).

---

## 1. Sync Backend & Platform Clients Today

Notely runs **two separate, uncoordinated polling loops** on top of Cloud Firestore REST v1, while AppFlowy's built-in Rust `af_cloud` WebSocket/HTTP engine is **turned off**:

1. **AppFlowy Cloud (`flowy-server/src/af_cloud`, `cloud_service_impl.rs`) — Disabled:**
   - `rust_sdk.dart:62-64` intentionally sets `authenticator_type: AuthenticatorType.local` whenever Firebase auth is active (`env.authenticatorType.isFirebase`).
   - Consequently, `ServerProvider::get_auth_type()` (`cloud_service_impl.rs:605`) returns `AuthType::Local`, `CollabCloudPluginProvider::get_plugins()` (`cloud_service_impl.rs:613-619`) returns `vec![]`, and AppFlowy's WebSocket `SyncPlugin` never starts.
2. **Rust Firestore REST Polling Loop (`frontend/rust-lib/flowy-core/src/firebase_sync.rs`) — Both Linux & Android:**
   - `AppFlowyCore::init()` (`flowy-core/src/lib.rs:303-309`) spawns `firebase_sync::spawn_sync_loop(...)` inside the Tokio runtime on both Linux and Android.
   - Uses **`reqwest`** over HTTP/1.1 (`firebase_sync.rs:67-70`) to call Firestore REST v1 (`.../users/{uid}/collabs`) every **`1200 ms`** (`SYNC_INTERVAL`, line 25), authenticating with the Bearer token saved in `<storage_path>/firebase_session.json`.
   - Note on Firebase official plugins: `pubspec.yaml` includes only `firebase_auth: ^5.3.4` and `firebase_core: ^3.8.0` (used on Android for native Google Sign-In in `android_native_google_auth.dart`). `cloud_firestore` and `firebase_messaging` are not in `pubspec.yaml`, and neither official Firebase plugin supports Linux. Therefore Linux currently talks to Firestore **purely via HTTPS REST** (`reqwest` in Rust + `package:http` in Dart), with **no realtime stream/listener** on either Linux or Android.
3. **Flutter Firestore REST Polling Loop (`frontend/appflowy_flutter/lib/shared/notely_cloud_extras_sync.dart`) — Both Linux & Android:**
   - `NotelyCloudExtrasSync` uses `package:http` against a single Firestore document (`users/{uid}/collabs/notely_workspace_extras_v1`), polling every **4 seconds** (`Duration(seconds: 4)`, line 54) plus a **350 ms** debounce trigger (`notifyLocalChange()`, line 68). Started from `DesktopHomeScreen` (`desktop_home_screen.dart:56`) and `MobileHomePage` (`mobile_home_page.dart:112`).

---

## 2. When Data Is Pushed & Pulled (and Why Changes Only Appear on Open)

### Current pull/push schedule
- **App start:** `spawn_sync_loop` starts on core init (`lib.rs:303`); `NotelyCloudExtrasSync.start()` runs once home screen mounts. Zero WorkManager/FCM background sync on Android; zero system-tray background runner on Linux (`my_application.cc` exits cleanly when window closes).
- **While running:** Every `1.2s` (`firebase_sync.rs:76`), Rust reads up to 2,000 docs (`pageSize=200`, max 10 pages, lines 171-211) from `users/{uid}/collabs`, applies them to `CollabKVDB`, and iterates `folder_mgr.get_all_views()` to PATCH any view/doc whose FNV/SipHash changed in memory (`pushed_hashes`). Every `4s` (or `350ms` after `notifyLocalChange()`), Dart GETs and PATCHes `notely_workspace_extras_v1`.
- **On document open (`flowy-document/src/manager.rs:239-299`):** Calls `DocumentManager::create_document_instance()` -> loads latest bytes from local `CollabKVDB` (falling back to `cloud_service.get_document_doc_state()`, which is a local no-op under `AuthType::Local`).

### Root causes for "changes only bring in when I open a file/page" (and missed updates)
1. **Unopened vs cached/closed docs (`flowy-document/src/manager.rs:314-386`, `firebase_sync.rs:347-368`):**
   - `apply_remote_doc_state` (`manager.rs:322-331`) ONLY updates `self.documents` (currently open docs). When `close_document` runs (`manager.rs:362-386`), the document moves to `self.removing_documents` for **120 seconds**. Both `apply_remote_doc_state` and `encode_live_doc_state` ignore `removing_documents`! Reopening within 2 minutes restores stale in-memory state instead of disk `CollabKVDB`.
   - Even when `firebase_sync.rs` writes closed documents via `merge_remote_collab` into `CollabKVDB`, nothing indexes them or updates Dart-side previews/mentions/search/favorites/recents or other open views until the user actually navigates to open that document.
2. **Databases & Database Rows never sync (`firebase_sync.rs:404-417` vs `flowy-database2/src/manager.rs:136, 222-243`):**
   - `firebase_sync.rs:412` pushes `(view.id, CollabType::Database)` from `folder_mgr.get_all_views()`.
   - In `flowy-database2`, a database's CRDT object ID is a **separate `database_id`** mapped inside `WorkspaceDatabase` (`CollabType::WorkspaceDatabase`), NOT `view.id`, and every row is stored as its own `CollabType::DatabaseRow` collab (`database_editor.rs:840`). Because `firebase_sync.rs` never enumerates `WorkspaceDatabase`, `database_id`s, or `DatabaseRow`s, **database schemas, rows, cells, views, filters, and sorts do not sync at all**, and open databases never receive remote live updates (`dm.apply_remote_state` does not exist for databases).
3. **Folder tree updates fail to refresh nested UI/Recents/Favorites (`flowy-folder/src/manager.rs:2587-2718`):**
   - `apply_remote_sync_views` populates `changed_parents` ONLY in the `else` branch for brand-new views (lines 2693-2697), NOT when an existing page's name, icon, favorites, or extra metadata changes (lines 2652-2664). Listeners on sub-folders/mobile cards/recents/favorites do not re-render until opened or restarted.
4. **Shared Android `deviceId` collision (`device_id.dart:18-19` & `firebase_sync.rs:316`):**
   - `getDeviceId()` uses `androidInfo.device`, which is the hardware board/codename (not a per-install UUID). Two devices with the same model codename silently drop each other's updates (`if remote_device == device_id { continue; }`). An empty `device_id` fails `firestore.rules:252` (`deviceId` min length 1) with HTTP 403.
5. **Quota exhaustion & silent loop stalls (`firebase_sync.rs:164-213`):**
   - Reading the entire `collabs` collection every 1.2s consumes >50,000 reads in minutes on active workspaces. Once Firestore returns HTTP 429 (`RESOURCE_EXHAUSTED`), `fetch_all_remote_collabs` logs a warning and skips silently with zero UI error. Changes made in the meantime sit unsynced until re-synced or reopened after backoff.
6. **Dart stores silently skip updates (`notely_cloud_extras_sync.dart:224-251, 318-347`):**
   - `habits`: ONLY written if local `notely_habits_v1` is empty (`(prefs.getString(_habitsKey) ?? '').isEmpty`, line 238).
   - `tasks`: `mergeJsonListById` only inserts unseen IDs (`!byId.containsKey(id)`, line 337); task completions (`isDone`), title edits, and deletes never propagate!
   - Multiple Dart stores (`Counters`, `Sheets`, `Calendar/Meetings`, `User Templates`, `Synced Blocks`, `Custom Fonts`, `Theme/Accent`, `Recordings Manifest`) are not synced at all, and open Flutter widgets don't receive reactive refresh events for `tasks`/`habits`.

---

## 3. Data Model Currently Synced vs Unsynced

| Domain | Storage Engine | Synced Today? | Identifier Used | Notes / Gaps |
|---|---|---|---|---|
| **Documents** | Yrs CRDT (`CollabKVDB`) + in-memory `Document` | Partial (full Yrs `DocStateV1` snapshot) | `view.id` (UUID) | Skips `removing_documents`; 900KB base64 hard cap drops large docs; no incremental delta log |
| **Folder / Page Tree** | Yrs `Folder` (`CollabKVDB`) | Partial (`notely_folder_tree_v1` blob) | Fixed ID `notely_folder_tree_v1` | Monolithic JSON snapshot of all `RemoteSyncView`s; no tombstones; drops updates >900KB; incomplete parent notifications |
| **Databases / Views / Rows** | Yrs `WorkspaceDatabase`, `Database`, `DatabaseRow` (`CollabKVDB`) | **Broken / Mostly Unsynced** | Mismatch (`view.id` vs `database_id` + `row_id`) | `firebase_sync.rs` queries `view.id`, missing `WorkspaceDatabase`, `database_id`, and `DatabaseRow` collabs |
| **Whiteboards** | Inline doc node (`notely_whiteboard`) & Document-backed pages | Partial (via Document snapshot) | `view.id` | Shares Document limits (900KB cap, no offline queue/conflict copy if raw JSON attributes collide) |
| **Writing Projects** | `SharedPreferences` (`notely_writing_projects_v1`) | Partial (`NotelyCloudExtrasSync`) | `WritingProject.id` | Whole-project timestamp overwrite loses concurrent chapter/scene edits; no delete tombstones |
| **Locked/Encrypted Pages** | `<vault>/<viewId>.enc` + prefs metadata | Partial (`NotelyCloudExtrasSync` `vault` field) | `viewId` | Ciphertext syncs cleanly via prefs payload, **excluding content from server**, but shares 900KB single-doc cap with extras |
| **To-dos (`GlobalTaskItem`)** | `SharedPreferences` (`notely_global_tasks_v1`) | **Broken (insert-only)** | `task.id` | Edits, completion toggles, and deletes never update existing tasks on other devices |
| **Habits (`HabitItem`)** | `SharedPreferences` (`notely_habits_v1`) | **Broken (empty-only)** | `habit.id` | Remote habits are ignored whenever local habits are non-empty; deletes/check-ins don't merge |
| **Counters, Sheets, Calendar, Templates, Synced Blocks, Theme/Fonts, Appearance** | `SharedPreferences` & local files | **Not Synced** | Feature-specific keys/UUIDs | Completely local today |
| **Media (Images, Audio, Video, Custom Fonts)** | Local filesystem (`notely_media`, `notely_recordings`, `notely_fonts`) | **Not Synced Automatically** | Local file path / object key | `MediaStorageProvider` exists (`FirebaseMediaStorageProvider`), but only supports manual API calls; no upload/download queue, no content-hash dedupe |

---

## 4. Conflict, Delete, Clock & Locked-Page Handling Today

- **Conflicts:**
  - `CollabType::Document` uses Yrs CRDT (`merge_remote_collab` loads both remote `DocStateV1` and local `CollabKVDB` into `Collab` -> Yrs merges concurrent block/text ops). **However**, at the Firestore layer (`patch_collab_doc`), Device B blindly overwrites the cloud document `encodedCollab` snapshot with its local snapshot — if Device A wrote between Device B's pull and push, **A's snapshot in Firestore is overwritten** until Device A re-pushes later (lost if Device A goes offline or closes!).
  - `RemoteSyncView` metadata (`name`, `icon`, `is_favorite`, `is_trashed`) uses raw `last_edited_time` (wall-clock seconds) with arbitrary `name` tie-break (`manager.rs:2641-2644`) — vulnerable to device clock skew.
  - `WritingProject` overwrites the whole project JSON blob on newer `_projectTimestampMs`.
  - `Tasks` & `Habits` have zero conflict resolution (insert-only / ignore).
  - Zero **conflict copy** mechanism or user-visible Conflict Center exists.
- **Deletes:**
  - **No tombstones anywhere.**
  - `firebase_sync.rs` has no delete propagation: trashing syncs only while the view remains in `export_sync_views()`, and permanent `delete` removes the view locally so the other device re-uploads it on the next cycle (**zombie resurrection bug**!).
  - Same for `WritingProject`, `Tasks`, `Habits`, `SecurityVault`.
- **Ordering / Clocks:**
  - Uses raw device wall-clock `now_ms()` / `last_edited_time` and unpersisted in-memory `remote_seen_ts` (`HashMap<String, i64>`). No Hybrid Logical Clock (HLC) or monotonic per-user/per-change sequence cursor exists.
- **Locked / Password-Protected Pages:**
  - `SecurityVaultService` encrypts plaintext document JSON locally with AES-256-GCM (PBKDF2-HMAC-SHA256) into `<vault>/<viewId>.enc`, optionally replaces the Rust `Collab` document with a redaction stub, and includes the sealed `.enc` envelope + unencrypted `hint`/`hideTitle`/`updatedAtMs` inside `NotelyCloudExtrasSync` (no password or key ever leaves the device). Works safely with zero plaintext upload, though bound to `NotelyCloudExtrasSync`'s broken single-doc limit.

---

## 5. Failure Behaviour Today

- **Offline:** Zero durable local outbox (`pushed_hashes` and `remote_seen_ts` live only in RAM and vanish on app kill/restart). While offline, edits sit only in local storage; on restart every object is re-read/re-hashed/re-uploaded.
- **App killed mid-push / mid-apply:** Rewriting full `encodedCollab` snapshots with no idempotent change IDs or transactional inbox can leave partial multi-object state (e.g., folder tree updated without row/doc, or doc updated without extras).
- **Large payloads & media:** Any snapshot exceeding `900_000` base64 bytes (`firebase_sync.rs:385, 444`; `notely_cloud_extras_sync.dart:156`) is silently dropped without chunking, compression, or user warning. Media binaries in `notely_media`/`notely_recordings` never upload automatically.
- **Duplicate pushes:** Every cold restart clears `pushed_hashes`, forcing redundant PATCH writes for every single view/collab and `notely_workspace_extras_v1`.
- **Stale auth session:** `firebase_auth_service.dart:415` saves desktop expiry using client `expiresInSeconds: 3600`; if `refresh_token` is empty (`android_native_google_auth.dart:186` fallback), Rust keeps failing silently with HTTP 401 after 1 hour. Additionally, if `AFCloudConfiguration` env exists, Rust `config.rs:44-47` alters `storage_path` relative to `appFlowyApplicationDataDirectory()`.

---

## 6. Cost & Quota Risks (Firestore Free Tier / Spark Plan)

Firestore free tier allows **50,000 reads/day**, **20,000 writes/day**, and **20,000 deletes/day** (per rule evaluation, note `firestore.rules:119-120` uses `exists` + `get` on `/approved_users/{userId}` on reads/writes!).

Current cost on a **single running device** with just **50 notes**:
- `firebase_sync.rs` runs every `1.2s` -> `50 queries/min` x `50 docs` = **2,500 reads/min = 150,000 reads/hour** (~**3x the entire daily free quota in 1 hour**).
- `NotelyCloudExtrasSync` runs every `4s` -> `15 reads/min = 900 reads/hour`.
- Plus `isApprovedUser()` triggers an additional document evaluation unless cached/structured cleanly (note `get` inside security rules counts toward rule-read limits per request!).
- Two active devices burn the daily Spark free tier in **< 10 minutes**.

---

## Root Cause Summary ("Only Syncs When I Open Files")

1. **Databases (`WorkspaceDatabase`, `Database`, `DatabaseRow`) and several Dart stores (`Counters`, `Sheets`, `Calendar`, `Templates`, `Habits`, `Tasks`) either use mismatched IDs (`view.id` vs `database_id`), insert/empty-only merge guards, or no sync at all.**
2. **Closed / recently-closed documents (`removing_documents` 120s cache) and updated existing views (`apply_remote_sync_views` missing `changed_parents` / `Favorite` / `Recent` refresh) do not proactively propagate into UI caches until navigated/opened.**
3. **Full-collection 1.2s polling with no change feed cursor exhausts Firestore Spark quotas silently (`HTTP 429`), while identical Android hardware `deviceId` values drop incoming updates (`remote_device == device_id`), and `local` server mode disables AppFlowy's cloud fetch-on-demand fallback.**

---

## Recommended Sync Architecture (Part 2 Blueprint)

1. **Per-User Append-Only Change Feed + Single Head Cursor:**
   - Collection: `users/{uid}/sync_changes/{changeId}` with integer/HLC ordering (`seq` assigned transactionally or monotonically via HLC-ordered key + `hlc` string + `updatedAt`), plus a 1-document watermark `users/{uid}/sync_meta/head` (`{ latestHlc, changeCount, deviceChecksums, compactedBeforeHlc }`).
   - Devices **never scan the whole collection**:
     - Android foreground: single Firestore `addSnapshotListener` on `users/{uid}/sync_meta/head` (or `sync_changes` where `hlc > cursor`), costing **1 read per remote batch**, NOT per doc per second.
     - Linux foreground/background: adaptive poll on `sync_meta/head` (15s focused, 60s backgrounded/tray; 1 read per check), fetching `sync_changes` ONLY when remote head advances past `lastAppliedHlc`!
2. **Durable Local Outbox & Transactional Inbox (`SQLite` / durable atomic journal in app data dir):**
   - Local mutations append an idempotent `SyncChangeRecord` (`changeId`, `itemId`, `itemType`, `op`, `payload`/`crdtUpdate`/`fieldPatch`, `hlc`, `deviceId`, `schemaVersion`, `sha256`, optional `compressed`) to a durable local **Outbox** table/journal, then push via exponential backoff + jitter and coalesce rapid edits (`1.5s` debounce).
   - Remote changes land in an **Inbox** and apply transactionally & idempotently (`applied_change_ids` deduplication, batched with UI event-loop yields):
     - **Documents / Whiteboards (Yrs CRDT):** apply incremental updates or full compressed snapshot **without overwriting peer edits**, updating both `CollabKVDB`, `documents`, AND `removing_documents` (evicting stale closed docs!) and notifying open editors & sidebars immediately.
     - **Databases (`WorkspaceDatabase` + `Database` + `DatabaseRow`):** enumerate real `database_id` + `row_id` collabs + notify `DatabaseManager` / view subscribers cleanly.
     - **Structured records (`Tasks`, `Habits`, `Projects`, `Sheets`, `Calendar`, `Templates`, `SyncedBlocks`, `Appearance`):** **per-field LWW using HLC** (`hlcCompare(a, b)` removes clock skew bias); **`Counters`:** delta/CRDT counter merge (PN-Counter per deviceId so offline increments on A and B both add cleanly instead of overwriting!); **irreconcilable blobs/conflicts:** preserve non-destructively as a clearly tagged **Conflict Copy** surfaced in Conflict Center!
     - **Deletes:** explicit tombstones (`op: 'delete'`, `deletedAtHlc`, retained 30+ days before compaction) so stale devices never resurrect deleted items.
3. **Resumable Bootstrap, Reconciliation & Backup/Dry-Run:**
   - Dedicated persistent per-install UUID `device_id` (`notely_install_device_id`).
   - Pre-first-sync automatic timestamped backup of local data + **Dry-Run planner** (`uploadCount`, `downloadCount`, `conflictCount` without mutating state).
   - Resumable page-by-page initial bootstrap (`pageSize=100` with persistent cursor) usable immediately while syncing.
   - Daily & startup lightweight **Reconciliation** comparing collection counts/checksums against `sync_meta/head` / snapshots.
4. **Media Queue, Background Delivery & Rules:**
   - Separate `MediaSyncQueue` backed by Firebase Storage (`notely-9b175.firebasestorage.app`) with SHA-256 content-hash dedupe, resumable chunks/offsets, large-file (>5MB) on-demand placeholder download, and `wifiOnlyMedia` toggle.
   - Android WorkManager 15-min fallback + FCM data-message wake handler (`MainActivity.kt` / `FirebaseMessagingService`) + Cloud Function source & setup docs (`docs/SYNC_SETUP.md`).
   - Linux GTK tray (`Keep running in system tray when window is closed`, default ON) + flush-outbox-on-Quit/`Ctrl+Q` + optional systemd user service.
   - Hardened `firestore.rules` (authored via `firestore-rules-author`) + `storage.rules` + emulator/unit rules verification.
