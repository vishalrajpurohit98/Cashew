package com.budget.tracker_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import org.json.JSONObject
import java.io.File

// Detected payments: saving them for the app, and telling you about each one
// as it happens.
//  - App open: the app is told right away and shows a popup to add it.
//  - App closed or in the background: the app's code runs in a short
//    background task (lib/struct/paymentCapture/backgroundCapture.dart) that
//    adds trusted payees and posts "₹450 paid to Zomato" with Add, Review
//    and Ignore. Before the app has set that up, a simpler notification
//    with Review and Ignore is shown from here.
// Everything stays on the phone.
object CaptureStore {
    const val FILE_NAME = "payment_notifications.jsonl"
    const val IGNORED_FILE = "payment_ignored.txt"
    const val MAX_LINES = 300
    const val PREFS = "kharcha_capture"
    const val ACTION_CAPTURED = "com.budget.tracker_app.PAYMENT_CAPTURED"

    val money = Regex("(?i)(₹|rs\\.?|inr)\\s*[0-9]")

    fun save(context: Context, app: String, title: String, text: String, time: Long, key: String) {
        val line = JSONObject()
            .put("app", app)
            .put("title", title)
            .put("text", text)
            .put("time", time)
            .put("key", key)
            .toString()
        synchronized(CaptureStore::class.java) {
            val file = File(context.filesDir, FILE_NAME)
            val lines = if (file.exists()) file.readLines().toMutableList() else mutableListOf()
            lines.add(line)
            val kept = if (lines.size > MAX_LINES) lines.takeLast(MAX_LINES) else lines
            file.writeText(kept.joinToString("\n") + "\n")
        }
    }

    /** Ignore from the notification: forget the line and tell the app */
    fun ignore(context: Context, key: String) {
        synchronized(CaptureStore::class.java) {
            val file = File(context.filesDir, FILE_NAME)
            if (file.exists()) {
                val kept = file.readLines().filter { line ->
                    line.isNotBlank() && try {
                        JSONObject(line).optString("key") != key
                    } catch (e: Exception) { true }
                }
                file.writeText(if (kept.isEmpty()) "" else kept.joinToString("\n") + "\n")
            }
            File(context.filesDir, IGNORED_FILE).appendText(key + "\n")
        }
    }

    fun readIgnored(context: Context): List<String> {
        synchronized(CaptureStore::class.java) {
            val file = File(context.filesDir, IGNORED_FILE)
            if (!file.exists()) return listOf()
            val keys = file.readLines().filter { it.isNotBlank() }
            file.delete()
            return keys
        }
    }
}

object CaptureAlerts {
    const val CHANNEL_ID = "detected_payments"
    const val ACTION_IGNORE = "com.budget.tracker_app.IGNORE_PAYMENT"
    private const val IDS = "alertIds"

    private val names = mapOf(
        "sms" to "a bank SMS",
        "com.google.android.apps.nbu.paisa.user" to "Google Pay",
        "com.phonepe.app" to "PhonePe",
        "net.one97.paytm" to "Paytm",
        "in.org.npci.upiapp" to "BHIM",
        "com.dreamplug.androidapp" to "CRED",
        "com.mobikwik_new" to "MobiKwik",
        "in.amazon.mShop.android.shopping" to "Amazon Pay",
        "com.whatsapp" to "WhatsApp",
        "com.freecharge.android" to "Freecharge"
    )

    // Words that mean money moved, so offers and OTPs don't raise alerts
    private val payment = Regex("(?i)debited|credited|paid|sent|received|spent|purchase|txn|transaction|transferred|withdrawn|payment of|deducted")
    private val otp = Regex("(?i)\\botp\\b|one.time.password|verification code")
    private val amount = Regex("(?i)(?:₹|rs\\.?|inr)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)")

    // The same payment often arrives as an SMS and an app notification
    private var recent = mutableListOf<Pair<String, Long>>()

    fun announce(context: Context, app: String, title: String, text: String, key: String) {
        val all = "$title $text"
        if (!payment.containsMatchIn(all) || otp.containsMatchIn(all)) return
        val value = amount.find(all)?.groupValues?.get(1)?.replace(",", "") ?: return
        val now = System.currentTimeMillis()
        synchronized(this) {
            recent = recent.filter { now - it.second < 3 * 60 * 1000 }.toMutableList()
            if (recent.any { it.first == value }) return
            recent.add(Pair(value, now))
        }

        if (MainActivity.isInForeground) {
            context.sendBroadcast(Intent(CaptureStore.ACTION_CAPTURED).setPackage(context.packageName))
            return
        }
        val prefs = context.getSharedPreferences(CaptureStore.PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean("alerts", true)) return

        // The app's own code takes it from here (backgroundCapture.dart): it
        // reads the payment properly, adds trusted payees, and shows
        // Add / Review / Ignore. Until the app has registered that, the
        // simple notification below is used.
        if (prefs.getBoolean("background", false)) {
            try {
                context.sendBroadcast(
                    Intent(context, es.antonborri.home_widget.HomeWidgetBackgroundReceiver::class.java)
                        .setAction("es.antonborri.home_widget.action.BACKGROUND")
                        .setData(Uri.parse("kharcha://captured"))
                )
                return
            } catch (e: Exception) {
            }
        }

        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Detected payments", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "A payment was found in a bank SMS or payment app notification"
                })
        }
        val id = key.hashCode()
        val open = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("reviewPayments"))
        val ignore = PendingIntent.getBroadcast(
            context, id,
            Intent(context, CaptureActionReceiver::class.java)
                .setAction(ACTION_IGNORE)
                .putExtra("key", key)
                .putExtra("id", id),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val from = names[app] ?: "a payment app"
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.notification_icon_android2)
            .setContentTitle("₹$value payment detected")
            .setContentText("From $from · tap to add it to Kharcha")
            .setStyle(NotificationCompat.BigTextStyle().bigText(text.ifBlank { title }))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .addAction(0, "Review", open)
            .addAction(0, "Ignore", ignore)
            .build()
        try {
            manager.notify(id, notification)
            prefs.edit().putStringSet(IDS, (prefs.getStringSet(IDS, setOf()) ?: setOf()) + id.toString()).apply()
        } catch (e: SecurityException) {
            // Notifications not allowed: the payment still waits in the app
        }
    }

    /** The app has picked the payments up: clear their notifications */
    fun cancelAll(context: Context) {
        val prefs = context.getSharedPreferences(CaptureStore.PREFS, Context.MODE_PRIVATE)
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        for (id in prefs.getStringSet(IDS, setOf()) ?: setOf()) {
            id.toIntOrNull()?.let { manager.cancel(it) }
        }
        prefs.edit().remove(IDS).apply()
    }
}

class CaptureActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != CaptureAlerts.ACTION_IGNORE) return
        val key = intent.getStringExtra("key") ?: return
        CaptureStore.ignore(context, key)
        context.getSystemService(NotificationManager::class.java)?.cancel(intent.getIntExtra("id", 0))
    }
}

/** Bank SMS the moment they arrive (needs RECEIVE_SMS, asked with READ_SMS) */
class SmsCaptureReceiver : BroadcastReceiver() {
    private val phoneNumber = Regex("^\\+?[0-9 ]{8,}$")

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "android.provider.Telephony.SMS_RECEIVED") return
        val prefs = context.getSharedPreferences(CaptureStore.PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean("smsLive", false)) return
        try {
            val messages = android.provider.Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
            if (messages.isEmpty()) return
            val sender = messages[0].originatingAddress ?: return
            // Same rule as the app: banks send from names, not phone numbers
            if (!Regex("[A-Za-z]").containsMatchIn(sender) || phoneNumber.matches(sender)) return
            val body = messages.joinToString("") { it.messageBody ?: "" }
            if (!CaptureStore.money.containsMatchIn(body)) return
            val time = System.currentTimeMillis()
            val key = "sms|$sender|$time"
            CaptureStore.save(context, "sms", sender, body, time, key)
            CaptureAlerts.announce(context, "sms", sender, body, key)
        } catch (e: Exception) {
        }
    }
}
