package io.appflowy.appflowy

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.drawable.Icon
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import java.io.File
import java.io.FileOutputStream
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.math.sqrt

class MainActivity : FlutterActivity() {
  private val authChannel = "io.notely.app/auth"
  private val secureChannel = "io.notely.app/secure_store"
  private val widgetChannel = "io.notely.app/widget"
  private val notifChannel = "io.notely.app/notifications"
  private val shakeSensorChannel = "io.notely.app/shake_sensor"
  private val lifecycleChannel = "io.notely.app/app_lifecycle"
  private val shortcutsChannel = "io.notely.app/shortcuts"
  private val mediaCaptureChannel = "io.notely.app/media_capture"
  private var shakeListener: SensorEventListener? = null
  private var pendingInitialDeepLink: String? = null
  private var shortcutsMethodChannel: MethodChannel? = null
  private var audioRecorder: MediaRecorder? = null
  private var activeAudioPath: String? = null
  private var audioPlayer: MediaPlayer? = null
  private var pendingPermissionResult: MethodChannel.Result? = null
  private var pendingPermissionOp: (() -> Unit)? = null
  private var pendingVideoResult: MethodChannel.Result? = null
  private var pendingVideoOutputPath: String? = null
  private val keyAlias = "notely_master_aes_key_v1"
  private val prefsName = "notely_secure_keystore_blobs"

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    val dataStr = intent?.data?.toString()
    if (!dataStr.isNullOrEmpty() && dataStr.startsWith("notely://")) {
      pendingInitialDeepLink = dataStr
    }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    val dataStr = intent.data?.toString()
    if (!dataStr.isNullOrEmpty() && dataStr.startsWith("notely://")) {
      shortcutsMethodChannel?.invokeMethod("onDeepLink", dataStr)
    }
  }

  private fun buildGlyphShortcutIcon(glyph: String): Icon {
    val size = 192
    val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.parseColor("#232326")
      style = Paint.Style.FILL
    }
    val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.parseColor("#3E3E44")
      style = Paint.Style.STROKE
      strokeWidth = 4f
    }
    val rect = RectF(6f, 6f, (size - 6).toFloat(), (size - 6).toFloat())
    canvas.drawRoundRect(rect, 44f, 44f, bgPaint)
    canvas.drawRoundRect(rect, 44f, 44f, borderPaint)

    val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = Color.WHITE
      textSize = if (glyph.length > 1) 84f else 92f
      textAlign = Paint.Align.CENTER
      isFakeBoldText = true
    }
    val fm = textPaint.fontMetrics
    val baseline = size / 2f - (fm.ascent + fm.descent) / 2f
    canvas.drawText(glyph, size / 2f, baseline, textPaint)
    return Icon.createWithBitmap(bmp)
  }

  private fun readAndroidStringResource(name: String): String? {
    val resId = resources.getIdentifier(name, "string", packageName)
    if (resId == 0) return null
    val value = getString(resId)
    return if (value.isBlank()) null else value
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    NotelySyncBridge.attach(this, messenger)

    MethodChannel(messenger, authChannel)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "getGoogleWebClientId" -> {
            result.success(readAndroidStringResource("default_web_client_id"))
          }
          "getAndroidFirebaseStatus" -> {
            result.success(
              mapOf(
                "packageName" to applicationContext.packageName,
                "hasGoogleAppId" to (readAndroidStringResource("google_app_id") != null),
                "hasDefaultWebClientId" to (readAndroidStringResource("default_web_client_id") != null),
                "webClientId" to readAndroidStringResource("default_web_client_id"),
              )
            )
          }
          else -> result.notImplemented()
        }
      }

    MethodChannel(messenger, widgetChannel)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "updateWidgetSnapshot" -> {
            val json = call.argument<String>("snapshotJson") ?: "{}"
            NotelyWidgetProvider.pushSnapshot(this, json)
            result.success(null)
          }
          "drainWidgetActions" -> {
            result.success(NotelyWidgetProvider.drainPendingActions(this))
          }
          else -> result.notImplemented()
        }
      }

    MethodChannel(messenger, notifChannel)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "requestPermission" -> {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
              checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
              requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4001)
            }
            NotelyReminderReceiver.ensureChannel(this)
            result.success(null)
          }
          "scheduleReminder" -> {
            val id = call.argument<Int>("id") ?: 1
            val title = call.argument<String>("title") ?: "Notely"
            val body = call.argument<String>("body") ?: ""
            val triggerAtMs = call.argument<Number>("triggerAtMs")?.toLong() ?: 0L
            NotelyReminderReceiver.scheduleAlarm(this, id, title, body, triggerAtMs)
            result.success(null)
          }
          "showImmediateNotification" -> {
            val id = call.argument<Int>("id") ?: 1
            val title = call.argument<String>("title") ?: "Notely"
            val body = call.argument<String>("body") ?: ""
            NotelyReminderReceiver.scheduleAlarm(
              this,
              id,
              title,
              body,
              System.currentTimeMillis() + 250L
            )
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }

    MethodChannel(messenger, secureChannel)
      .setMethodCallHandler { call, result ->
        try {
          when (call.method) {
            "setSecret" -> {
              val key = call.argument<String>("key") ?: ""
              val value = call.argument<String>("value") ?: ""
              saveEncryptedSecret(key, value)
              result.success(null)
            }
            "getSecret" -> {
              val key = call.argument<String>("key") ?: ""
              result.success(readEncryptedSecret(key))
            }
            "deleteSecret" -> {
              val key = call.argument<String>("key") ?: ""
              getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                .edit().remove(key).apply()
              result.success(null)
            }
            else -> result.notImplemented()
          }
          } catch (e: Exception) {
          result.error("SECURE_STORE_ERR", e.message, null)
        }
      }

    MethodChannel(messenger, lifecycleChannel)
      .setMethodCallHandler { call, result ->
        if (call.method == "moveToBackground") {
          moveTaskToBack(true)
          result.success(null)
        } else {
          result.notImplemented()
        }
      }

    val scChannel = MethodChannel(messenger, shortcutsChannel)
    shortcutsMethodChannel = scChannel

    MethodChannel(messenger, mediaCaptureChannel)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "startAudioRecording" -> {
            val outPath = call.argument<String>("filePath")
            if (outPath.isNullOrEmpty()) {
              result.error("INVALID_ARG", "Missing filePath", null)
              return@setMethodCallHandler
            }
            val startOp = {
              try {
                File(outPath).parentFile?.mkdirs()
                audioRecorder?.release()
                val rec = MediaRecorder(this).apply {
                  setAudioSource(MediaRecorder.AudioSource.MIC)
                  setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                  setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                  setAudioEncodingBitRate(128000)
                  setAudioSamplingRate(44100)
                  setOutputFile(outPath)
                  prepare()
                  start()
                }
                audioRecorder = rec
                activeAudioPath = outPath
                result.success(outPath)
              } catch (e: Exception) {
                audioRecorder?.release()
                audioRecorder = null
                result.error("AUDIO_START_FAILED", e.message ?: "Failed to start microphone", null)
              }
            }
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
              startOp()
            } else {
              pendingPermissionResult = result
              pendingPermissionOp = startOp
              requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 4002)
            }
          }
          "pauseAudioRecording" -> {
            try {
              audioRecorder?.pause()
              result.success(true)
            } catch (e: Exception) {
              result.error("AUDIO_PAUSE_FAILED", e.message, null)
            }
          }
          "resumeAudioRecording" -> {
            try {
              audioRecorder?.resume()
              result.success(true)
            } catch (e: Exception) {
              result.error("AUDIO_RESUME_FAILED", e.message, null)
            }
          }
          "getAudioAmplitude" -> {
            val amp = try { (audioRecorder?.maxAmplitude ?: 0) / 32767.0 } catch (_: Exception) { 0.0 }
            result.success(amp.coerceIn(0.0, 1.0))
          }
          "stopAudioRecording" -> {
            val path = activeAudioPath
            try {
              audioRecorder?.stop()
            } catch (_: Exception) {
              // Ignore short-capture stop errors; keep any flushed bytes on disk.
            } finally {
              audioRecorder?.release()
              audioRecorder = null
              activeAudioPath = null
            }
            result.success(path)
          }
          "playAudio" -> {
            val path = call.argument<String>("filePath")
            if (path.isNullOrEmpty() || !File(path).exists()) {
              result.error("AUDIO_MISSING", "Audio file not found", null)
              return@setMethodCallHandler
            }
            try {
              audioPlayer?.release()
              audioPlayer = MediaPlayer().apply {
                setDataSource(path)
                prepare()
                start()
              }
              result.success(true)
            } catch (e: Exception) {
              result.error("AUDIO_PLAY_FAILED", e.message, null)
            }
          }
          "stopAudioPlayback" -> {
            try {
              audioPlayer?.stop()
            } catch (_: Exception) {}
            audioPlayer?.release()
            audioPlayer = null
            result.success(true)
          }
          "captureVideo" -> {
            val outPath = call.argument<String>("filePath")
            if (outPath.isNullOrEmpty()) {
              result.error("INVALID_ARG", "Missing filePath", null)
              return@setMethodCallHandler
            }
            if (!packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
              result.error("NO_CAMERA", "No camera hardware detected on this device.", null)
              return@setMethodCallHandler
            }
            val launchCam = {
              try {
                File(outPath).parentFile?.mkdirs()
                pendingVideoResult = result
                pendingVideoOutputPath = outPath
                val intent = Intent(MediaStore.ACTION_VIDEO_CAPTURE)
                startActivityForResult(intent, 4005)
              } catch (e: Exception) {
                pendingVideoResult = null
                result.error("VIDEO_LAUNCH_FAILED", e.message ?: "Could not open camera", null)
              }
            }
            val needPerms = mutableListOf<String>()
            if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
              needPerms.add(Manifest.permission.CAMERA)
            }
            if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
              needPerms.add(Manifest.permission.RECORD_AUDIO)
            }
            if (needPerms.isEmpty()) {
              launchCam()
            } else {
              pendingPermissionResult = result
              pendingPermissionOp = launchCam
              requestPermissions(needPerms.toTypedArray(), 4003)
            }
          }
          else -> result.notImplemented()
        }
      }
    scChannel.setMethodCallHandler { call, result ->
      val mgr = getSystemService(ShortcutManager::class.java)
      when (call.method) {
        "getInitialDeepLink" -> {
          val link = pendingInitialDeepLink
          pendingInitialDeepLink = null
          result.success(link)
        }
        "pinShortcut" -> {
          val id = call.argument<String>("id") ?: "notely_shortcut"
          val label = call.argument<String>("label") ?: "Notely"
          val glyph = call.argument<String>("glyph") ?: "N"
          val deepLink = call.argument<String>("deepLink") ?: "notely://open/todos"
          if (mgr == null || !mgr.isRequestPinShortcutSupported) {
            result.success(false)
            return@setMethodCallHandler
          }
          val launchIntent = Intent(Intent.ACTION_VIEW, Uri.parse(deepLink), this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
          }
          val info = ShortcutInfo.Builder(this, id)
            .setShortLabel(label)
            .setLongLabel(label)
            .setIcon(buildGlyphShortcutIcon(glyph))
            .setIntent(launchIntent)
            .build()
          result.success(mgr.requestPinShortcut(info, null))
        }
        "updateDynamicShortcuts" -> {
          val items = call.argument<List<Map<String, Any>>>("shortcuts") ?: emptyList()
          if (mgr != null) {
            val infos = items.take(4).mapNotNull { m ->
              val id = m["id"]?.toString() ?: return@mapNotNull null
              val label = m["label"]?.toString() ?: "Notely"
              val glyph = m["glyph"]?.toString() ?: "N"
              val deepLink = m["deepLink"]?.toString() ?: "notely://open/todos"
              val launchIntent = Intent(Intent.ACTION_VIEW, Uri.parse(deepLink), this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
              }
              ShortcutInfo.Builder(this, id)
                .setShortLabel(label)
                .setLongLabel(label)
                .setIcon(buildGlyphShortcutIcon(glyph))
                .setIntent(launchIntent)
                .build()
            }
            mgr.dynamicShortcuts = infos
          }
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }

    EventChannel(messenger, shakeSensorChannel)
      .setStreamHandler(object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
          val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
          val accel = sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
          if (sm == null || accel == null || events == null) return
          val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
              val x = event.values[0]
              val y = event.values[1]
              val z = event.values[2]
              val gForce = sqrt((x * x + y * y + z * z).toDouble()) / SensorManager.GRAVITY_EARTH
              events.success(gForce)
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
          }
          shakeListener = listener
          sm.registerListener(listener, accel, SensorManager.SENSOR_DELAY_UI)
        }

        override fun onCancel(arguments: Any?) {
          val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
          shakeListener?.let { sm?.unregisterListener(it) }
          shakeListener = null
        }
      })
  }

  private fun getOrCreateKey(): SecretKey {
    val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    val existing = ks.getKey(keyAlias, null) as? SecretKey
    if (existing != null) return existing
    val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
    gen.init(
      KeyGenParameterSpec.Builder(
        keyAlias,
        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
      )
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
        .setKeySize(256)
        .build()
    )
    return gen.generateKey()
  }

  private fun saveEncryptedSecret(key: String, plain: String) {
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
    val iv = cipher.iv
    val ct = cipher.doFinal(plain.toByteArray(StandardCharsets.UTF_8))
    val payload = ByteArray(1 + iv.size + ct.size)
    payload[0] = iv.size.toByte()
    System.arraycopy(iv, 0, payload, 1, iv.size)
    System.arraycopy(ct, 0, payload, 1 + iv.size, ct.size)
    getSharedPreferences(prefsName, Context.MODE_PRIVATE)
      .edit()
      .putString(key, Base64.encodeToString(payload, Base64.NO_WRAP))
      .apply()
  }

  private fun readEncryptedSecret(key: String): String? {
    val b64 = getSharedPreferences(prefsName, Context.MODE_PRIVATE).getString(key, null)
      ?: return null
    val raw = Base64.decode(b64, Base64.NO_WRAP)
    val ivLen = raw[0].toInt() and 0xFF
    val iv = raw.copyOfRange(1, 1 + ivLen)
    val ct = raw.copyOfRange(1 + ivLen, raw.size)
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
    return String(cipher.doFinal(ct), StandardCharsets.UTF_8)
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<out String>,
    grantResults: IntArray
  ) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode == 4002 || requestCode == 4003) {
      val res = pendingPermissionResult
      val op = pendingPermissionOp
      pendingPermissionResult = null
      pendingPermissionOp = null
      if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) {
        op?.invoke()
      } else {
        res?.error("PERMISSION_DENIED", "Microphone / Camera permission denied by user.", null)
      }
    }
  }

  @Deprecated("Deprecated in Java")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode == 4005) {
      val res = pendingVideoResult
      val outPath = pendingVideoOutputPath
      pendingVideoResult = null
      pendingVideoOutputPath = null
      if (resultCode == RESULT_OK && data?.data != null && !outPath.isNullOrEmpty()) {
        try {
          contentResolver.openInputStream(data.data!!)?.use { input ->
            FileOutputStream(File(outPath)).use { output ->
              input.copyTo(output)
            }
          }
          res?.success(outPath)
        } catch (e: Exception) {
          res?.error("VIDEO_SAVE_FAILED", e.message, null)
        }
      } else {
        res?.success(null)
      }
    }
  }

  override fun onDestroy() {
    NotelySyncBridge.stopHeadListener()
    super.onDestroy()
  }

  override fun onStop() {
    super.onStop()
    // Ensure active audio recording is safely flushed to disk on background interruption.
    if (audioRecorder != null) {
      try {
        audioRecorder?.stop()
      } catch (_: Exception) {
      } finally {
        audioRecorder?.release()
        audioRecorder = null
      }
    }
  }
}
