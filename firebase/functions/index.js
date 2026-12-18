const { onDocumentWritten } = require("firebase-functions/v2/firestore");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");

initializeApp();

/**
 * Triggers on any new/updated change record under users/{uid}/sync_changes/{changeId}.
 * Sends a silent FCM data-only wake push (`type: "notely_sync"`) to all OTHER registered
 * devices of that user so backgrounded/closed Android clients pull changes promptly.
 * Automatically removes invalid/unregistered device FCM tokens.
 *
 * Deployment requires Firebase Blaze plan (documented in /docs/SYNC_SETUP.md).
 */
exports.notifyPeersOnSyncChange = onDocumentWritten(
  "users/{uid}/sync_changes/{changeId}",
  async (event) => {
    const uid = event.params.uid;
    const afterData = event.data && event.data.after ? event.data.after.data() : null;
    if (!afterData) return;

    const senderDeviceId = String(afterData.deviceId || "");
    const hlc = String(afterData.hlc || "");
    const db = getFirestore();

    const devicesSnap = await db.collection(`users/${uid}/devices`).get();
    const targetTokens = [];
    const tokenToDeviceRef = new Map();

    devicesSnap.forEach((doc) => {
      const data = doc.data() || {};
      const devId = String(data.deviceId || doc.id);
      const token = String(data.fcmToken || "");
      if (token && devId !== senderDeviceId) {
        targetTokens.push(token);
        tokenToDeviceRef.set(token, doc.ref);
      }
    });

    if (targetTokens.length === 0) return;

    const resp = await getMessaging().sendEachForMulticast({
      tokens: targetTokens,
      data: {
        type: "notely_sync",
        hlc,
        senderDeviceId,
      },
      android: {
        priority: "high",
      },
    });

    const cleanupWrites = [];
    resp.responses.forEach((r, idx) => {
      if (!r.success && r.error) {
        const code = r.error.code || "";
        if (
          code === "messaging/registration-token-not-registered" ||
          code === "messaging/invalid-registration-token"
        ) {
          const ref = tokenToDeviceRef.get(targetTokens[idx]);
          if (ref) {
            cleanupWrites.push(ref.update({ fcmToken: "" }));
          }
        }
      }
    });

    if (cleanupWrites.length > 0) {
      await Promise.allSettled(cleanupWrites);
    }
  }
);
