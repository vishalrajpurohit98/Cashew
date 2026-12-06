package com.budget.tracker_app

import android.Manifest
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    companion object {
        // Detected payments become a popup while the app is on screen and a
        // notification otherwise (CaptureAlerts.kt)
        @Volatile
        var isInForeground = false
    }

    private val smsRequestCode = 4711
    private var pendingSmsResult: MethodChannel.Result? = null
    private var captureChannel: MethodChannel? = null
    private val capturedReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            runOnUiThread { captureChannel?.invokeMethod("captured", null) }
        }
    }

    override fun onResume() {
        super.onResume()
        isInForeground = true
    }

    override fun onPause() {
        isInForeground = false
        super.onPause()
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(capturedReceiver)
        } catch (e: Exception) {
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val filter = IntentFilter(CaptureStore.ACTION_CAPTURED)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(capturedReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(capturedReceiver, filter)
        }
        // Payment capture: bank SMS and saved payment notifications
        captureChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kharcha/capture")
        captureChannel!!.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hasSmsPermission" -> result.success(hasSms())
                        "requestSmsPermission" -> {
                            if (hasSms()) {
                                result.success(true)
                            } else {
                                pendingSmsResult = result
                                // RECEIVE_SMS too, so bank SMS are caught as they arrive
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS),
                                    smsRequestCode
                                )
                            }
                        }
                        "readSms" -> {
                            val since = (call.argument<Number>("since") ?: 0).toLong()
                            val limit = call.argument<Int>("limit") ?: 300
                            result.success(readSms(since, limit))
                        }
                        "hasNotificationAccess" -> result.success(hasNotificationAccess())
                        "openNotificationAccess" -> {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                            result.success(true)
                        }
                        "readNotifications" -> {
                            val file = File(filesDir, PaymentCaptureService.FILE_NAME)
                            result.success(if (file.exists()) file.readLines().filter { it.isNotBlank() } else listOf<String>())
                        }
                        "setCaptureOptions" -> {
                            val alerts = call.argument<Boolean>("alerts") ?: true
                            val smsLive = call.argument<Boolean>("smsLive") ?: false
                            val background = call.argument<Boolean>("background") ?: false
                            getSharedPreferences(CaptureStore.PREFS, Context.MODE_PRIVATE).edit()
                                .putBoolean("alerts", alerts)
                                .putBoolean("smsLive", smsLive)
                                .putBoolean("background", background)
                                .apply()
                            // Already allowed to read SMS: the receive permission is in the
                            // same group, so Android grants it without asking again
                            if (smsLive && hasSms() && ContextCompat.checkSelfPermission(
                                    this, Manifest.permission.RECEIVE_SMS
                                ) != PackageManager.PERMISSION_GRANTED
                            ) {
                                ActivityCompat.requestPermissions(
                                    this, arrayOf(Manifest.permission.RECEIVE_SMS), smsRequestCode + 1
                                )
                            }
                            result.success(true)
                        }
                        "readIgnored" -> result.success(CaptureStore.readIgnored(this))
                        "cancelPaymentAlerts" -> {
                            CaptureAlerts.cancelAll(this)
                            result.success(true)
                        }
                        "clearNotifications" -> {
                            File(filesDir, PaymentCaptureService.FILE_NAME).delete()
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("capture", e.message, null)
                }
            }
    }

    private fun hasSms(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.READ_SMS) ==
            PackageManager.PERMISSION_GRANTED

    private fun hasNotificationAccess(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val mine = ComponentName(this, PaymentCaptureService::class.java).flattenToString()
        return enabled.split(":").any { it == mine || it.startsWith("$packageName/") }
    }

    private fun readSms(since: Long, limit: Int): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        if (!hasSms()) return out
        val cursor = contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("_id", "address", "body", "date"),
            "date > ?", arrayOf(since.toString()), "date DESC"
        ) ?: return out
        cursor.use {
            while (it.moveToNext() && out.size < limit) {
                out.add(
                    mapOf(
                        "id" to it.getString(0),
                        "address" to (it.getString(1) ?: ""),
                        "body" to (it.getString(2) ?: ""),
                        "date" to it.getLong(3)
                    )
                )
            }
        }
        return out
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == smsRequestCode) {
            pendingSmsResult?.success(
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            )
            pendingSmsResult = null
        }
    }
}
