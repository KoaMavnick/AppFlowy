package io.appflowy.appflowy

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Handles silent FCM data pushes (`type = "notely_sync"`) from other devices
 * and FCM registration token rotation cleanly without displaying unwanted banners
 * or running a persistent foreground service.
 */
class NotelyFirebaseMessagingService : FirebaseMessagingService() {

  override fun onNewToken(token: String) {
    super.onNewToken(token)
    getSharedPreferences(NotelySyncBridge.BG_SYNC_PREFS, Context.MODE_PRIVATE)
      .edit()
      .putString("pending_fcm_token", token)
      .apply()
    NotelySyncBridge.notifyFcmTokenRefresh(token)
  }

  override fun onMessageReceived(message: RemoteMessage) {
    super.onMessageReceived(message)
    val type = message.data["type"] ?: ""
    if (type == "notely_sync") {
      val hlc = message.data["hlc"] ?: ""
      NotelySyncBridge.notifyRemoteWake("fcm:$hlc")
      val work = OneTimeWorkRequestBuilder<NotelySyncWorker>()
        .setConstraints(
          Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        )
        .build()
      WorkManager.getInstance(applicationContext).enqueueUniqueWork(
        "notely_fcm_sync_wake",
        ExistingWorkPolicy.REPLACE,
        work
      )
    }
  }
}
