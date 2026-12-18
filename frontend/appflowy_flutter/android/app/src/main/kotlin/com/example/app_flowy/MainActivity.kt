package io.appflowy.appflowy

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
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
  private var shakeListener: SensorEventListener? = null
  private val keyAlias = "notely_master_aes_key_v1"
  private val prefsName = "notely_secure_keystore_blobs"

  private fun readAndroidStringResource(name: String): String? {
    val resId = resources.getIdentifier(name, "string", packageName)
    if (resId == 0) return null
    val value = getString(resId)
    return if (value.isBlank()) null else value
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger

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
}
