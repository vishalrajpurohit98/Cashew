package com.budget.tracker_app

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val smsRequestCode = 4711
    private var pendingSmsResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Payment capture: bank SMS and saved payment notifications
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kharcha/capture")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "hasSmsPermission" -> result.success(hasSms())
                        "requestSmsPermission" -> {
                            if (hasSms()) {
                                result.success(true)
                            } else {
                                pendingSmsResult = result
                                ActivityCompat.requestPermissions(
                                    this, arrayOf(Manifest.permission.READ_SMS), smsRequestCode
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
