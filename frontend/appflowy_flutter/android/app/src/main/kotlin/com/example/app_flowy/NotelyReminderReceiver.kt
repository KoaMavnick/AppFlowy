package io.appflowy.appflowy

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

class NotelyReminderReceiver : BroadcastReceiver() {
  companion object {
    const val CHANNEL_ID = "notely_reminders_v1"
    const val PREFS_NAME = "notely_reminders_prefs"
    const val KEY_SCHEDULED = "scheduled_json"

    fun ensureChannel(context: Context) {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (mgr.getNotificationChannel(CHANNEL_ID) == null) {
          val ch = NotificationChannel(
            CHANNEL_ID,
            "Notely Reminders",
            NotificationManager.IMPORTANCE_HIGH
          ).apply {
            description = "Task due dates, habit check-ins, and calendar reminders"
          }
          mgr.createNotificationChannel(ch)
        }
      }
    }

    fun scheduleAlarm(
      context: Context,
      id: Int,
      title: String,
      body: String,
      triggerAtMs: Long,
      persist: Boolean = true
    ) {
      ensureChannel(context)
      if (persist) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULED, "[]") ?: "[]"
        val list = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
        val filtered = JSONArray()
        for (i in 0 until list.length()) {
          val item = list.getJSONObject(i)
          if (item.optInt("id") != id) filtered.put(item)
        }
        filtered.put(JSONObject().apply {
          put("id", id)
          put("title", title)
          put("body", body)
          put("triggerAtMs", triggerAtMs)
        })
        prefs.edit().putString(KEY_SCHEDULED, filtered.toString()).apply()
      }

      if (triggerAtMs <= System.currentTimeMillis()) return
      val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
      val intent = Intent(context, NotelyReminderReceiver::class.java).apply {
        putExtra("id", id)
        putExtra("title", title)
        putExtra("body", body)
      }
      val pi = PendingIntent.getBroadcast(
        context,
        id,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
      )
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
      } else {
        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pi)
      }
    }
  }

  override fun onReceive(context: Context, intent: Intent) {
    if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
      intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
    ) {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val raw = prefs.getString(KEY_SCHEDULED, "[]") ?: "[]"
      try {
        val list = JSONArray(raw)
        for (i in 0 until list.length()) {
          val obj = list.getJSONObject(i)
          scheduleAlarm(
            context = context,
            id = obj.getInt("id"),
            title = obj.optString("title", "Notely Reminder"),
            body = obj.optString("body", ""),
            triggerAtMs = obj.getLong("triggerAtMs"),
            persist = false
          )
        }
      } catch (_: Exception) {}
      return
    }

    ensureChannel(context)
    val id = intent.getIntExtra("id", 1)
    val title = intent.getStringExtra("title") ?: "Notely Reminder"
    val body = intent.getStringExtra("body") ?: ""
    val launch = Intent(context, MainActivity::class.java)
    val tapPending = PendingIntent.getActivity(
      context,
      id,
      launch,
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      android.app.Notification.Builder(context, CHANNEL_ID)
    } else {
      @Suppress("DEPRECATION")
      android.app.Notification.Builder(context)
    }
    val notification = builder
      .setSmallIcon(R.mipmap.ic_launcher)
      .setContentTitle(title)
      .setContentText(body)
      .setContentIntent(tapPending)
      .setAutoCancel(true)
      .build()

    val mgr = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    mgr.notify(id, notification)
  }
}
