package fr.lastapps.bulle

import android.content.Context
import android.provider.Telephony

/** Recopie les SMS dans la base système pour que les autres applis (sauvegarde, etc.) les voient aussi. */
object Provider {
    fun isDefault(ctx: Context): Boolean = Telephony.Sms.getDefaultSmsPackage(ctx) == ctx.packageName

    fun writeInbox(ctx: Context, address: String, body: String, ts: Long) {
        if (!isDefault(ctx)) return
        runCatching { Telephony.Sms.Inbox.addMessage(ctx.contentResolver, address, body, null, ts, false) }
    }

    fun writeSent(ctx: Context, address: String, body: String, ts: Long) {
        if (!isDefault(ctx)) return
        runCatching { Telephony.Sms.Sent.addMessage(ctx.contentResolver, address, body, null, ts) }
    }
}
