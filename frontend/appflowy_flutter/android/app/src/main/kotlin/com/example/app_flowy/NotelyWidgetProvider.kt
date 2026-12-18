package io.appflowy.appflowy

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

class NotelyWidgetProvider : AppWidgetProvider() {
  companion object {
    const val PREFS_NAME = "notely_widget_prefs"
    const val KEY_SNAPSHOT = "snapshot_json"
    const val KEY_PENDING_ACTIONS = "pending_actions_json"
    const val ACTION_TOGGLE_ITEM = "io.notely.app.WIDGET_TOGGLE_ITEM"
    const val ACTION_INCREMENT_COUNTER = "io.notely.app.WIDGET_INCREMENT_COUNTER"
    const val EXTRA_KIND = "kind"
    const val EXTRA_INDEX = "index"

    fun drainPendingActions(context: Context): String {
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val raw = prefs.getString(KEY_PENDING_ACTIONS, "[]") ?: "[]"
      prefs.edit().remove(KEY_PENDING_ACTIONS).apply()
      return raw
    }

    private fun enqueuePendingAction(
      context: Context,
      action: String,
      kind: String,
      id: String,
      delta: Int? = null
    ) {
      if (id.isEmpty()) return
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val raw = prefs.getString(KEY_PENDING_ACTIONS, "[]") ?: "[]"
      val arr = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
      arr.put(JSONObject().apply {
        put("action", action)
        put("kind", kind)
        put("id", id)
        if (delta != null) put("delta", delta)
      })
      prefs.edit().putString(KEY_PENDING_ACTIONS, arr.toString()).apply()
    }

    fun pushSnapshot(context: Context, json: String) {
      context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        .edit()
        .putString(KEY_SNAPSHOT, json)
        .apply()
      val mgr = AppWidgetManager.getInstance(context)
      val ids = mgr.getAppWidgetIds(ComponentName(context, NotelyWidgetProvider::class.java))
      for (id in ids) {
        updateWidget(context, mgr, id)
      }
    }

    fun updateWidget(context: Context, manager: AppWidgetManager, widgetId: Int) {
      val views = RemoteViews(context.packageName, R.layout.widget_notely_tasks)
      val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        .getString(KEY_SNAPSHOT, null)

      val openIntent = Intent(context, MainActivity::class.java)
      val openPending = PendingIntent.getActivity(
        context,
        10,
        openIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
      )
      views.setOnClickPendingIntent(R.id.notely_widget_header, openPending)

      val slotIds = intArrayOf(
        R.id.notely_widget_item_0,
        R.id.notely_widget_item_1,
        R.id.notely_widget_item_2,
        R.id.notely_widget_item_3
      )

      val lines = mutableListOf<Triple<String, Int, String>>()
      views.setViewVisibility(R.id.notely_widget_counter_0, View.GONE)
      if (!raw.isNullOrEmpty()) {
        try {
          val obj = JSONObject(raw)
          val counters = obj.optJSONArray("counters") ?: JSONArray()
          if (counters.length() > 0) {
            val c = counters.getJSONObject(0)
            val label = c.optString("label", "Count")
            val valNum = c.optInt("value", 0)
            views.setTextViewText(R.id.notely_widget_counter_0, "$label · $valNum  +")
            views.setViewVisibility(R.id.notely_widget_counter_0, View.VISIBLE)
            val incIntent = Intent(context, NotelyWidgetProvider::class.java).apply {
              action = ACTION_INCREMENT_COUNTER
              putExtra(EXTRA_INDEX, 0)
            }
            val incPending = PendingIntent.getBroadcast(
              context,
              200,
              incIntent,
              PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.notely_widget_counter_0, incPending)
          }
          val tasks = obj.optJSONArray("tasks") ?: JSONArray()
          for (i in 0 until tasks.length()) {
            val t = tasks.getJSONObject(i)
            val prefix = if (t.optBoolean("done", false)) "✓  " else "○  "
            lines.add(Triple("task", i, prefix + t.optString("title", "Task")))
          }
          val habits = obj.optJSONArray("habits") ?: JSONArray()
          for (i in 0 until habits.length()) {
            val h = habits.getJSONObject(i)
            val prefix = if (h.optBoolean("done", false)) "●  " else "○  "
            val streak = h.optInt("streak", 0)
            lines.add(Triple("habit", i, "$prefix${h.optString("name", "Habit")} (${streak}d)"))
          }
        } catch (_: Exception) {}
      }

      for (slot in slotIds.indices) {
        if (slot < lines.size) {
          val (kind, idx, label) = lines[slot]
          views.setTextViewText(slotIds[slot], label)
          views.setViewVisibility(slotIds[slot], View.VISIBLE)
          val toggleIntent = Intent(context, NotelyWidgetProvider::class.java).apply {
            action = ACTION_TOGGLE_ITEM
            putExtra(EXTRA_KIND, kind)
            putExtra(EXTRA_INDEX, idx)
          }
          val togglePending = PendingIntent.getBroadcast(
            context,
            100 + slot,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
          )
          views.setOnClickPendingIntent(slotIds[slot], togglePending)
        } else {
          views.setViewVisibility(slotIds[slot], if (slot == 0 && lines.isEmpty()) View.VISIBLE else View.GONE)
        }
      }
      manager.updateAppWidget(widgetId, views)
    }
  }

  override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
    for (id in appWidgetIds) {
      updateWidget(context, manager, id)
    }
  }

  override fun onReceive(context: Context, intent: Intent) {
    super.onReceive(context, intent)
    if (intent.action == ACTION_TOGGLE_ITEM) {
      val kind = intent.getStringExtra(EXTRA_KIND) ?: return
      val idx = intent.getIntExtra(EXTRA_INDEX, -1)
      if (idx < 0) return
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val raw = prefs.getString(KEY_SNAPSHOT, null) ?: return
      try {
        val obj = JSONObject(raw)
        val arr = obj.optJSONArray(if (kind == "task") "tasks" else "habits") ?: return
        if (idx < arr.length()) {
          val item = arr.getJSONObject(idx)
          item.put("done", !item.optBoolean("done", false))
          enqueuePendingAction(
            context = context,
            action = "toggle",
            kind = kind,
            id = item.optString("id", "")
          )
          pushSnapshot(context, obj.toString())
        }
      } catch (_: Exception) {}
    } else if (intent.action == ACTION_INCREMENT_COUNTER) {
      val idx = intent.getIntExtra(EXTRA_INDEX, 0)
      val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      val raw = prefs.getString(KEY_SNAPSHOT, null) ?: return
      try {
        val obj = JSONObject(raw)
        val arr = obj.optJSONArray("counters") ?: return
        if (idx in 0 until arr.length()) {
          val item = arr.getJSONObject(idx)
          val step = item.optInt("step", 1)
          item.put("value", item.optInt("value", 0) + step)
          enqueuePendingAction(
            context = context,
            action = "increment",
            kind = "counter",
            id = item.optString("id", ""),
            delta = step
          )
          pushSnapshot(context, obj.toString())
        }
      } catch (_: Exception) {}
    }
  }
}
