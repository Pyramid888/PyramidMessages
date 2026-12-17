package fr.lastapps.bulle

import android.app.Activity
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.provider.Telephony
import android.telephony.SmsManager
import androidx.core.app.RemoteInput
import androidx.core.content.FileProvider
import java.io.File

internal fun BroadcastReceiver.async(block: () -> Unit) {
    val pending = goAsync()
    Engine.io.execute {
        try { block() } finally { pending.finish() }
    }
}

class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        val msgs = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        val app = context.applicationContext
        val grouped = msgs.groupBy { it.originatingAddress ?: "?" }
        async {
            for ((addr, list) in grouped) {
                val body = list.joinToString("") { it.messageBody ?: "" }
                Inbox.onIncoming(app, addr, body, list.first().timestampMillis, null)
            }
        }
    }
}

class MmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val data = intent.getByteArrayExtra("data") ?: return
        val (location, from) = MmsParser.notification(data)
        if (location == null) return
        val app = context.applicationContext
        try {
            val f = File(app.cacheDir, "mms-dl-${System.nanoTime()}.pdu")
            f.createNewFile()
            val uri = FileProvider.getUriForFile(app, "${app.packageName}.files", f)
            app.grantUriPermission(
                "com.android.phone", uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            val done = Intent(app, MmsDownloadReceiver::class.java).putExtra("path", f.path).putExtra("from", from)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
            val pi = PendingIntent.getBroadcast(app, f.name.hashCode(), done, flags)
            val sm = if (Build.VERSION.SDK_INT >= 31) app.getSystemService(SmsManager::class.java)
            else @Suppress("DEPRECATION") SmsManager.getDefault()
            sm.downloadMultimediaMessage(app, location, uri, null, pi)
        } catch (e: Exception) {
        }
    }
}

class MmsDownloadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val path = intent.getStringExtra("path") ?: return
        val fallbackFrom = intent.getStringExtra("from")
        val ok = resultCode == Activity.RESULT_OK
        val app = context.applicationContext
        async {
            val f = File(path)
            try {
                if (ok && f.exists() && f.length() > 0) {
                    val mms = MmsParser.parse(f.readBytes())
                    if (mms != null) Inbox.onMms(app, mms.from ?: fallbackFrom ?: "?", mms)
                }
            } finally {
                f.delete()
            }
        }
    }
}

class SmsStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getLongExtra("id", -1L)
        if (id < 0) return
        val last = intent.getBooleanExtra("last", true)
        val code = resultCode
        val action = intent.action
        val app = context.applicationContext
        async {
            val db = BulleDb.get(app)
            when (action) {
                Sender.ACTION_SMS_SENT, Sender.ACTION_MMS_SENT -> when {
                    code == Activity.RESULT_OK -> if (last) {
                        db.transition(id, St.SENT, listOf(St.SENDING))
                        if (action == Sender.ACTION_MMS_SENT) File(app.cacheDir, "mms-send-$id.pdu").delete()
                    }
                    code == SmsManager.RESULT_ERROR_NO_SERVICE || code == SmsManager.RESULT_ERROR_RADIO_OFF -> {
                        db.setStatus(id, St.QUEUED)
                        Sender.enqueue(app, id, 30_000)
                    }
                    else -> db.transition(id, St.FAILED, listOf(St.SENDING))
                }
                Sender.ACTION_SMS_DELIVERED ->
                    if (last && code == Activity.RESULT_OK) db.transition(id, St.DELIVERED, listOf(St.SENDING, St.SENT))
            }
        }
    }
}

class ReplyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val addr = intent.getStringExtra(Notifier.EXTRA_ADDRESS) ?: return
        val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(Notifier.KEY_REPLY)?.toString() ?: return
        val app = context.applicationContext
        async {
            Sender.sendText(app, addr, text, null)
            val key = Wire.key(addr)
            BulleDb.get(app).markRead(key)
            Notifier.cancel(app, key)
        }
    }
}

class HeadlessSmsSendService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val data = intent?.data
        val text = intent?.getStringExtra(Intent.EXTRA_TEXT)
        if (data != null && !text.isNullOrBlank()) {
            val addr = Uri.decode(data.schemeSpecificPart).substringBefore('?')
            Engine.io.execute {
                Sender.sendText(applicationContext, addr, text, null)
                stopSelf(startId)
            }
        } else stopSelf(startId)
        return START_NOT_STICKY
    }
}
