package com.budget.tracker_app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File

// Keeps payment notifications from UPI and bank apps in a small file, so
// Kharcha can offer them as transactions the next time it opens, even if it
// was closed when the payment happened. Nothing leaves the phone.
class PaymentCaptureService : NotificationListenerService() {
    companion object {
        const val FILE_NAME = "payment_notifications.jsonl"
        const val MAX_LINES = 300
        val WATCHED = setOf(
            "com.google.android.apps.nbu.paisa.user", // Google Pay
            "com.phonepe.app",                        // PhonePe
            "net.one97.paytm",                        // Paytm
            "in.org.npci.upiapp",                     // BHIM
            "com.dreamplug.androidapp",               // CRED
            "com.mobikwik_new",                       // MobiKwik
            "in.amazon.mShop.android.shopping",       // Amazon Pay
            "com.whatsapp",                           // WhatsApp Pay
            "com.msf.kbank.mobile",                   // Kotak
            "com.snapwork.hdfc",                      // HDFC
            "com.sbi.lotusintouch",                   // SBI YONO
            "com.csam.icici.bank.imobile",            // ICICI iMobile
            "com.axis.mobile",                        // Axis
            "com.bankofbaroda.mconnect",              // Bank of Baroda
            "com.freecharge.android",                 // Freecharge
            "com.google.android.apps.messaging"       // Google Messages (bank SMS)
        )
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || !WATCHED.contains(sbn.packageName)) return
        try {
            val extras = sbn.notification.extras
            val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
            if (title.isBlank() && text.isBlank()) return
            // Only keep notifications that mention money
            val all = "$title $text"
            if (!Regex("(?i)(₹|rs\\.?|inr)\\s*[0-9]").containsMatchIn(all)) return
            val line = JSONObject()
                .put("app", sbn.packageName)
                .put("title", title)
                .put("text", text)
                .put("time", sbn.postTime)
                .put("key", sbn.key + "|" + sbn.postTime)
                .toString()
            synchronized(PaymentCaptureService::class.java) {
                val file = File(filesDir, FILE_NAME)
                val lines = if (file.exists()) file.readLines().toMutableList() else mutableListOf()
                lines.add(line)
                val kept = if (lines.size > MAX_LINES) lines.takeLast(MAX_LINES) else lines
                file.writeText(kept.joinToString("\n") + "\n")
            }
        } catch (_: Exception) {
        }
    }
}
