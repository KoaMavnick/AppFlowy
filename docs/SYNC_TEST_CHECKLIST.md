# Notely Multi-Device Real-World Sync Test Checklist (`/docs/SYNC_TEST_CHECKLIST.md`)

Run this manual verification suite on **Device A (Linux Desktop)** and **Device B (Android Phone)** signed into the same approved Google / Email account on Firebase project `notely-9b175`.

---

## Pre-Flight

- [ ] Both devices show the **same account UID** in Account Settings and `Synced` (green/primary cloud icon) in the Sync badge.
- [ ] On both devices, inspect **Settings -> Cloud / Sync -> Devices** and verify **two distinct device IDs** appear (one Linux, one Android).
- [ ] Tap **Dry-Run & Backup** on one device and confirm it completes with zero errors and creates a backup folder path.

## 1. Background Propagation (Never Opening Target File on B)

- [ ] **Foreground B**: Leave Device B on Home / Spaces screen (do NOT open any note or Tasks view). On Device A, create a new page, type a paragraph, add a To-do item, increment a Counter, and create a Database row.
  - Expected: Within ~2–3s on Android foreground (or ~15s from Android -> Linux), Device B updates its sidebar/Home/Tasks/Counters automatically. Open those views on B and verify all content is already present.
- [ ] **Backgrounded B (Home button pressed)**: Background Notely on Android, edit a page + toggle a Habit check-in on Linux. Return to Android.
  - Expected: Changes appear immediately on resume or within seconds via FCM / `addSnapshotListener`.
- [ ] **Closed B**: Swipe Notely away on Android (wait 15+ min for `WorkManager`, or immediately if Blaze Cloud Function is deployed). Reopen Android -> changes catch up automatically.
- [ ] **Closed Linux Window (Tray)**: Close the Notely window on Linux with `"Keep running in system tray when window is closed"` enabled. Edit a task on Android -> click **Sync Now** or open Notely from the system tray icon -> Android's edit is already pulled!

## 2. Offline & Airplane Mode Cycles

- [ ] Put Android in **Airplane Mode**. Edit a Task title, add a Habit check-in today, increment a Counter by `+2`, and type into a document. Confirm Sync badge shows **Offline** with `Pending (N)` and editing remains completely responsive.
- [ ] Simultaneously on Linux (online or also offline), toggle the same Task's completion checkbox, check in the same Habit on a different day, and increment the same Counter by `+3`.
- [ ] Disable Airplane Mode on Android and tap **Sync Now** (or wait ~3s).
  - Expected: Task has Linux's completion state AND Android's renamed title; Habit has BOTH days checked; Counter converges cleanly to `+5` increase; Document merges both edits via Yrs CRDT!

## 3. Kill Mid-Edit & Quit Flush

- [ ] On Linux, edit a Task and press `Ctrl+Q` (or Tray -> **Quit Notely**) immediately. Reopen Linux / check Android.
  - Expected: Pending outbox flushed cleanly before process exit; edit appears on Android.
- [ ] On Android, create an edit while offline and force-close the app before syncing. Reopen Android while online.
  - Expected: Durable WAL + Outbox pushes cleanly with zero duplicates or data loss.

## 4. Delete Propagation & Stale Device Check

- [ ] On Device A, permanently delete a Task, a Writing Project, and delete a Page from Trash.
  - Expected: Deleted items disappear from Device B. Bring an offline third device (or simulated offline session) online afterwards -> deleted items stay deleted (no zombie resurrection).

## 5. Locked / Encrypted Pages & Conflicts

- [ ] Lock/encrypt a page on Device A with a password. Confirm Device B shows the locked note cleanly (title/icon visible unless `Hide title` was checked), unlock with the same password on Device B, and confirm content matches identically.
- [ ] Modify the same Spreadsheet/Sheet offline on both A and B, then reconnect.
  - Expected: **Sync -> Conflict Center** flags 1 conflict with **Keep Mine / Use Remote / Keep Both** comparison; tapping **Keep Both** preserves both versions without data loss.

## 6. Media & Large Attachments

- [ ] Record a short audio/video clip or upload an image on Device A. Verify it syncs to Device B.
- [ ] Toggle **"Sync media on Wi-Fi only"** ON on Android, switch Android to cellular data, queue an attachment -> stays pending until reconnected to Wi-Fi.
- [ ] Upload an attachment >5 MB -> verify Device B shows a remote placeholder with **Download** button instead of auto-downloading on start.
