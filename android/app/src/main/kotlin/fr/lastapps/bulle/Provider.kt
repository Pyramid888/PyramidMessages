package fr.lastapps.bulle

import android.content.ContentValues
import android.content.Context
import android.provider.Telephony

object Provider {
    fun isDefault(ctx: Context): Boolean =
        Telephony.Sms.getDefaultSmsPackage(ctx) == ctx.packageName

    fun writeInbox(ctx: Context, address: String, body: String, ts: Long) {
        if (!isDefault(ctx)) return
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, ts)
            put(Telephony.Sms.READ, 0)
            put(Telephony.Sms.SEEN, 0)
            put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_INBOX)
        }
        runCatching { ctx.contentResolver.insert(Telephony.Sms.Inbox.CONTENT_URI, values) }
    }

    fun writeSent(ctx: Context, address: String, body: String, ts: Long) {
        if (!isDefault(ctx)) return
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, ts)
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
            put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_SENT)
        }
        runCatching { ctx.contentResolver.insert(Telephony.Sms.Sent.CONTENT_URI, values) }
    }
}
