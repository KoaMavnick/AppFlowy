# Notely Cloud Sync Setup Guide (`/docs/SYNC_SETUP.md`)

**Firebase Project:** `notely-9b175`
**Config Reference:** `frontend/appflowy_flutter/lib/user/application/auth/firebase_config.dart`, `firebase.json`

---

## 1. Required Firebase Console Services

1. **Authentication**: Enable Google and Email/Password providers (already configured for `notely-9b175`).
2. **Cloud Firestore**: Database `(default)` in native mode.
   - Collections used by Sync v2:
     - `users/{uid}/sync_meta/head` & `users/{uid}/sync_meta/rust_head`
     - `users/{uid}/sync_changes/{changeId}` (indexed single-field `hlc` ascending automatically)
     - `users/{uid}/collabs/{collabId}` (indexed single-field `updatedAt` ascending automatically)
     - `users/{uid}/devices/{deviceId}`
     - `users/{uid}/media_index/{hash}`
3. **Firebase Cloud Storage**: Bucket `notely-9b175.firebasestorage.app` (used by `MediaSyncQueue` under `users/{uid}/media_blobs/{sha256}`).
4. **Cloud Messaging (FCM)**: Enabled automatically with the Firebase project for silent Android data-message wakes (`notifyPeersOnSyncChange`).

---

## 2. Config Files (Gitignored & Secrets)

Keep all private keys & platform files gitignored (never commit secrets):
- `frontend/appflowy_flutter/android/app/google-services.json` -> required for Android Google Sign-In, native Firestore realtime listener (`addSnapshotListener`), and FCM tokens.
  - On GitHub Actions, supply base64-encoded via `GOOGLE_SERVICES_JSON_B64`.
- `frontend/appflowy_flutter/android/app/release.jks` & `android/key.properties` -> Android release signing (`ANDROID_KEYSTORE_B64`, `ANDROID_KEY_PROPERTIES`).
- No server-side service account keys are embedded in client binaries.

---

## 3. Deploying Security Rules (`firestore.rules` & `storage.rules`)

Install Firebase CLI and authenticate (`firebase login`), then from the repo root:

```bash
firebase use notely-9b175
firebase deploy --only firestore:rules,firestore:indexes,storage
```

Security invariants enforced by the rules:
- Every sync path under `/users/{userId}/**` requires `isApprovedUser(userId)` (matching authenticated UID + `/approved_users/{userId}.approved == true` or owner admin).
- Per-change documents enforce strict field allowlists, immutable `changeId`/`uid`, valid `op` (`upsert`, `delete`, `move`, `counter_delta`), and `<= 900 KB` payload cap (`compressedB64.size() <= 921600`).
- Cloud Storage rules enforce `request.auth.uid == userId` and `<= 50 MB` per object.

---

## 4. Deploying FCM Background Wake Cloud Function (Requires Blaze Plan)

Code lives in [`firebase/functions/index.js`](../firebase/functions/index.js) (`notifyPeersOnSyncChange`).
When a device commits a change record to `users/{uid}/sync_changes/{changeId}`, the function sends a high-priority data-only FCM message (`{ type: "notely_sync", hlc, senderDeviceId }`) to every **other** registered device of that user and clears invalid tokens automatically.

> **Blaze Plan Note:** Firebase Cloud Functions v2 (Cloud Run + Eventarc) requires the **Blaze (pay-as-you-go)** billing plan on `notely-9b175`. If the project stays on the Spark free tier, Notely still syncs cleanly in foreground (via Firestore `addSnapshotListener` on Android / adaptive 15s poll on Linux) and periodically in background via Android `WorkManager` (>=15 min); only instant closed-app FCM wakes are inactive.

To deploy when Blaze is enabled:

```bash
cd firebase/functions
npm install
cd ../..
firebase deploy --only functions
```

---

## 5. Linux System Tray & Optional Headless User Service

- **In-app default**: `"Keep running in system tray when window is closed"` is ON by default (`Sync Settings -> Background & Media`), exposing `Open Notely`, `Sync Now`, and `Quit Notely` via `org.kde.StatusNotifierItem` DBus tray. Closing the window hides it without killing Tokio/Dart sync; `Ctrl+Q` or Tray **Quit Notely** flushes pending outbox batches before exiting.
- **Optional systemd user service** ([`notely-sync.service`](../frontend/scripts/linux_distribution/notely/notely-sync.service)):

```bash
mkdir -p ~/.config/systemd/user
cp frontend/scripts/linux_distribution/notely/notely-sync.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now notely-sync.service
```

---

## 6. Cost & Firestore Free-Tier Headroom

Estimated daily quota for an active user editing 200 changes/day across 2 running devices:
- **Watermarks (`sync_meta/head` & `rust_head`)**: Android uses a single `addSnapshotListener` (~1 read per remote commit); Linux focused polling every 15s (~2,880 checks/day during 12h uptime = ~2,880 reads).
- **Change queries (`runQuery` where `hlc > cursor`)**: Only triggered when head advances (~200–400 reads/day).
- **Batched commits (`:commit`, up to 25 ops/request, 1.5s debounce)**: ~150–400 writes/day.
- **Total estimated usage**: **~3,500–6,000 reads/day** and **<500 writes/day** — well within Spark free-tier limits (50,000 reads/day, 20,000 writes/day).

---

## 7. Troubleshooting

- **"Sync issue" / HTTP 403**: Check `/approved_users/{uid}.approved == true` in Firestore Console or sign out and back in to refresh your ID token.
- **"Cloud sync quota temporarily reached" (HTTP 429)**: Local edits remain queued safely in `notely_sync_v2/<uid>/outbox.json` and retry with exponential backoff + jitter once quota resets.
- **Android background sync slow under Doze**: Open **Settings -> Sync & Conflicts -> Background battery activity (Doze) -> Configure** and allow unrestricted background activity.
