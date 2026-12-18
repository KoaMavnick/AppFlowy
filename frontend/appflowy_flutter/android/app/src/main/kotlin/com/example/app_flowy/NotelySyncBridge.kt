package io.appflowy.appflowy

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import com.google.firebase.FirebaseApp
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.ListenerRegistration
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

/**
 * Bridges Android native Firestore snapshot listener (1-doc `sync_meta/head`),
 * WorkManager periodic sync, FCM registration tokens, Android 13+ notification
 * permission, and Doze battery-exemption settings to Notely's Dart SyncEngine.
 */
object NotelySyncBridge {
  const val METHOD_CHANNEL = "io.notely.app/realtime_sync"
  const val EVENT_CHANNEL = "io.notely.app/realtime_sync_events"
  const val BG_SYNC_PREFS = "notely_bg_sync_prefs"
  private const val WORK_NAME = "notely_periodic_sync_v2"

  private val mainHandler = Handler(Looper.getMainLooper())
  private var headRegistration: ListenerRegistration? = null
  @Volatile
  private var eventSink: EventChannel.EventSink? = null
  @Volatile
  private var methodChannel: MethodChannel? = null

  fun attach(activity: Activity, messenger: BinaryMessenger) {
    val ch = MethodChannel(messenger, METHOD_CHANNEL)
    methodChannel = ch

    ch.setMethodCallHandler { call, result ->
      when (call.method) {
        "startHeadListener" -> {
          val uid = call.argument<String>("uid") ?: ""
          startHeadListener(activity.applicationContext, uid)
          result.success(true)
        }
        "stopHeadListener" -> {
          stopHeadListener()
          result.success(true)
        }
        "scheduleWorkManager" -> {
          val intervalMins = (call.argument<Int>("intervalMinutes") ?: 15).coerceAtLeast(15)
          val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
          val req = PeriodicWorkRequestBuilder<NotelySyncWorker>(
            intervalMins.toLong(),
            TimeUnit.MINUTES
          )
            .setConstraints(constraints)
            .build()
          WorkManager.getInstance(activity.applicationContext)
            .enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, req)
          result.success(true)
        }
        "cancelWorkManager" -> {
          WorkManager.getInstance(activity.applicationContext).cancelUniqueWork(WORK_NAME)
          result.success(true)
        }
        "getFcmToken" -> {
          fetchFcmToken(activity.applicationContext) { token ->
            result.success(token)
          }
        }
        "isIgnoringBatteryOptimizations" -> {
          val pm = activity.getSystemService(Context.POWER_SERVICE) as? PowerManager
          val ignoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && pm != null) {
            pm.isIgnoringBatteryOptimizations(activity.packageName)
          } else {
            true
          }
          result.success(ignoring)
        }
        "openBatteryOptimizationSettings" -> {
          try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
              Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:${activity.packageName}")
              }
            } else {
              Intent(Settings.ACTION_SETTINGS)
            }
            activity.startActivity(intent)
            result.success(true)
          } catch (_: Exception) {
            try {
              activity.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
              result.success(true)
            } catch (_: Exception) {
              result.success(false)
            }
          }
        }
        "requestNotificationPermission" -> {
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
              PackageManager.PERMISSION_GRANTED
            if (!granted) {
              activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4010)
            }
            result.success(granted)
          } else {
            result.success(true)
          }
        }
        "consumeBackgroundCatchupStatus" -> {
          val prefs = activity.getSharedPreferences(BG_SYNC_PREFS, Context.MODE_PRIVATE)
          val pending = prefs.getBoolean("pending_bg_catchup", false)
          val lastBgMs = prefs.getLong("last_bg_check_ms", 0L)
          prefs.edit().putBoolean("pending_bg_catchup", false).apply()
          result.success(mapOf("pending" to pending, "lastBgCheckMs" to lastBgMs))
        }
        else -> result.notImplemented()
      }
    }

    EventChannel(messenger, EVENT_CHANNEL)
      .setStreamHandler(object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
          eventSink = events
        }

        override fun onCancel(arguments: Any?) {
          eventSink = null
        }
      })
  }

  private fun hasFirebaseApp(context: Context): Boolean {
    return try {
      FirebaseApp.getApps(context).isNotEmpty() || FirebaseApp.initializeApp(context) != null
    } catch (_: Exception) {
      false
    }
  }

  private fun startHeadListener(context: Context, uid: String) {
    stopHeadListener()
    if (uid.isEmpty() || !hasFirebaseApp(context)) return
    try {
      headRegistration = FirebaseFirestore.getInstance()
        .collection("users")
        .document(uid)
        .collection("sync_meta")
        .document("head")
        .addSnapshotListener { snap, err ->
          if (err != null) return@addSnapshotListener
          if (snap != null && snap.exists()) {
            val latestHlc = snap.getString("latestHlc") ?: ""
            notifyRemoteWake("firestore_head:$latestHlc")
          }
        }
    } catch (_: Exception) {
    }
  }

  fun stopHeadListener() {
    try {
      headRegistration?.remove()
    } catch (_: Exception) {
    }
    headRegistration = null
  }

  private fun fetchFcmToken(context: Context, callback: (String?) -> Unit) {
    if (!hasFirebaseApp(context)) {
      callback(null)
      return
    }
    try {
      FirebaseMessaging.getInstance().token
        .addOnSuccessListener { token -> callback(token) }
        .addOnFailureListener { callback(null) }
    } catch (_: Exception) {
      callback(null)
    }
  }

  fun notifyRemoteWake(reason: String) {
    mainHandler.post {
      try {
        eventSink?.success(reason)
      } catch (_: Exception) {
      }
    }
  }

  fun notifyFcmTokenRefresh(token: String) {
    mainHandler.post {
      try {
        methodChannel?.invokeMethod("onFcmTokenRefresh", token)
      } catch (_: Exception) {
      }
    }
  }
}
