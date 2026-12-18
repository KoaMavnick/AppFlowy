package io.appflowy.appflowy

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * OS-scheduled background fallback sync worker (WorkManager periodic minimum
 * 15 min + immediate expedited wake on FCM silent data push). Does not run a
 * persistent foreground service.
 */
class NotelySyncWorker(
  context: Context,
  params: WorkerParameters
) : Worker(context, params) {

  override fun doWork(): Result {
    val sessionFile = findSessionFile(applicationContext) ?: return Result.success()
    val prefs = applicationContext.getSharedPreferences(
      NotelySyncBridge.BG_SYNC_PREFS,
      Context.MODE_PRIVATE
    )
    return try {
      val session = JSONObject(sessionFile.readText())
      var uid = session.optString("uid", "")
      var idToken = session.optString("id_token", "")
      val refreshToken = session.optString("refresh_token", "")
      val apiKey = session.optString("api_key", "")
      val projectId = session.optString("project_id", "notely-9b175")
      val expiresAtMs = session.optLong("expires_at_ms", 0L)

      if (uid.isEmpty() || idToken.isEmpty()) return Result.success()

      // Refresh expired Firebase ID token quietly if needed in background.
      if (System.currentTimeMillis() > expiresAtMs - 300_000L &&
        refreshToken.isNotEmpty() &&
        apiKey.isNotEmpty()
      ) {
        val refreshed = refreshTokenHttp(apiKey, refreshToken)
        if (refreshed != null) {
          idToken = refreshed.optString("id_token", idToken)
          val nextRefresh = refreshed.optString("refresh_token", refreshToken)
          val expiresIn = refreshed.optString("expires_in", "3600").toLongOrNull() ?: 3600L
          session.put("id_token", idToken)
          session.put("refresh_token", nextRefresh)
          session.put("expires_at_ms", System.currentTimeMillis() + expiresIn * 1000L)
          sessionFile.writeText(session.toString())
        }
      }

      // 1-read watermark head check so background wakes cost 1 read unless changed.
      val headUrl = URL(
        "https://firestore.googleapis.com/v1/projects/$projectId/databases/(default)/documents/users/$uid/sync_meta/head"
      )
      val conn = (headUrl.openConnection() as HttpURLConnection).apply {
        requestMethod = "GET"
        connectTimeout = 10_000
        readTimeout = 10_000
        setRequestProperty("Authorization", "Bearer $idToken")
      }
      val code = conn.responseCode
      val body = try {
        if (code in 200..299) conn.inputStream.bufferedReader().readText() else ""
      } finally {
        conn.disconnect()
      }

      if (code in 200..299 && body.isNotEmpty()) {
        val doc = JSONObject(body)
        val latestHlc = doc.optJSONObject("fields")
          ?.optJSONObject("latestHlc")
          ?.optString("stringValue", "") ?: ""
        val lastBgHlc = prefs.getString("last_bg_head_hlc", "") ?: ""
        prefs.edit()
          .putLong("last_bg_check_ms", System.currentTimeMillis())
          .putString("last_bg_head_hlc", latestHlc)
          .putBoolean("pending_bg_catchup", latestHlc.isNotEmpty() && latestHlc != lastBgHlc)
          .apply()

        // Also touch Rust wake flag if local app is paused/alive in memory.
        sessionFile.parentFile?.let { dir ->
          File(dir, "firebase_sync_wake.flag")
            .writeText(System.currentTimeMillis().toString())
        }
        NotelySyncBridge.notifyRemoteWake("workmanager:$latestHlc")
        Result.success()
      } else if (code == 404) {
        prefs.edit()
          .putLong("last_bg_check_ms", System.currentTimeMillis())
          .apply()
        Result.success()
      } else if (code == 429 || code >= 500) {
        Result.retry()
      } else {
        Result.success()
      }
    } catch (_: Exception) {
      Result.retry()
    }
  }

  private fun findSessionFile(ctx: Context): File? {
    val candidates = listOf(
      File(ctx.filesDir, "data/firebase_session.json"),
      File(ctx.filesDir.parentFile, "app_flutter/data/firebase_session.json"),
      File(ctx.filesDir, "data_dev/firebase_session.json"),
    )
    return candidates.firstOrNull { it.exists() }
  }

  private fun refreshTokenHttp(apiKey: String, refreshToken: String): JSONObject? {
    val url = URL("https://securetoken.googleapis.com/v1/token?key=$apiKey")
    val conn = (url.openConnection() as HttpURLConnection).apply {
      requestMethod = "POST"
      doOutput = true
      connectTimeout = 10_000
      readTimeout = 10_000
      setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
    }
    return try {
      val form = "grant_type=refresh_token&refresh_token=$refreshToken"
      conn.outputStream.use { it.write(form.toByteArray(Charsets.UTF_8)) }
      if (conn.responseCode in 200..299) {
        JSONObject(conn.inputStream.bufferedReader().readText())
      } else {
        null
      }
    } finally {
      conn.disconnect()
    }
  }
}
