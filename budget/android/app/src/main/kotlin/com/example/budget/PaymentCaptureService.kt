package com.budget.tracker_app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

// Keeps payment notifications from UPI and bank apps in a small file, so
// Kharcha can offer them as transactions even if it was closed when the
// payment happened, and announces each one (CaptureAlerts.kt). Nothing
// leaves the phone.
class PaymentCaptureService : NotificationListenerService() {
    companion object {
        const val FILE_NAME = CaptureStore.FILE_NAME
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
            "com.google.android.apps.messaging",      // Google Messages (bank SMS)
            "com.samsung.android.messaging",          // Samsung Messages
            "com.android.mms"                         // Xiaomi and other SMS apps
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
            if (!CaptureStore.money.containsMatchIn("$title $text")) return
            val key = sbn.key + "|" + sbn.postTime
            CaptureStore.save(this, sbn.packageName, title, text, sbn.postTime, key)
            CaptureAlerts.announce(this, sbn.packageName, title, text, key)
        } catch (_: Exception) {
        }
    }
}
