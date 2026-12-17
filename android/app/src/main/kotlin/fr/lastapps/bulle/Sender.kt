package fr.lastapps.bulle

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.telephony.SmsManager
import androidx.core.content.FileProvider
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Envoi « hors-ligne d'abord » : écriture locale (EN ATTENTE) → WorkManager → radio de l'opérateur.
 * Sans signal, le message reste en attente et repart tout seul. Aucun Internet requis.
 * Toutes les fonctions publiques sont synchrones : appeler depuis Engine.io, jamais le thread UI.
 */
object Sender {
    const val ACTION_SMS_SENT = "fr.lastapps.bulle.SMS_SENT"
    const val ACTION_SMS_DELIVERED = "fr.lastapps.bulle.SMS_DELIVERED"
    const val ACTION_MMS_SENT = "fr.lastapps.bulle.MMS_SENT"

    private fun smsManager(ctx: Context): SmsManager =
        if (Build.VERSION.SDK_INT >= 31) ctx.getSystemService(SmsManager::class.java)
        else @Suppress("DEPRECATION") SmsManager.getDefault()

    private fun piFlags() =
        PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)

    private fun pi(ctx: Context, action: String, id: Long, part: Int, last: Boolean): PendingIntent {
        val i = Intent(ctx, SmsStatusReceiver::class.java).setAction(action)
            .putExtra("id", id).putExtra("last", last)
        return PendingIntent.getBroadcast(ctx, "$action-$id-$part".hashCode(), i, piFlags())
    }

    /** [at] : date d'envoi programmée (ms) ou null pour envoyer tout de suite. */
    fun sendText(ctx: Context, address: String, body: String, reply: Msg?, at: Long? = null): Long {
        val text = body.trim()
        if (text.isEmpty()) return -1
        val now = at ?: System.currentTimeMillis()
        val id = BulleDb.get(ctx).insert(
            Msg(
                threadKey = Wire.key(address), address = address, body = text, timestamp = now,
                outgoing = true, status = St.QUEUED,
                replyToId = reply?.id, replyPreview = reply?.let { Wire.quoteFor(it) },
            )
        )
        enqueue(ctx, id, maxOf(0L, now - System.currentTimeMillis()))
        return id
    }

    fun sendMedia(ctx: Context, address: String, caption: String, file: File, mime: String, durationMs: Long, reply: Msg?, at: Long? = null): Long {
        val ts = at ?: System.currentTimeMillis()
        val id = BulleDb.get(ctx).insert(
            Msg(
                threadKey = Wire.key(address), address = address, body = caption.trim(),
                timestamp = ts, outgoing = true, status = St.QUEUED,
                isMms = true, mediaPath = file.path, mediaMime = mime, durationMs = durationMs,
                replyToId = reply?.id, replyPreview = reply?.let { Wire.quoteFor(it) },
            )
        )
        enqueue(ctx, id, maxOf(0L, ts - System.currentTimeMillis()))
        return id
    }

    /** Pose, change ou retire (même emoji une 2e fois) une réaction ; option : la transmettre par SMS. */
    fun react(ctx: Context, target: Msg, emoji: String, alsoBySms: Boolean) {
        val db = BulleDb.get(ctx)
        val removing = db.myReaction(target.id) == emoji
        if (removing) db.deleteReaction(target.id, true) else db.upsertReaction(target.id, true, emoji)
        if (!alsoBySms) return
        val q = Wire.quoteFor(target)
        val wire = if (removing) Wire.encodeUnreact(emoji, q) else Wire.encodeReaction(emoji, q)
        val id = db.insert(
            Msg(
                threadKey = target.threadKey, address = target.address, body = wire,
                timestamp = System.currentTimeMillis(), outgoing = true, status = St.QUEUED, hidden = true,
            )
        )
        enqueue(ctx, id)
    }

    fun retry(ctx: Context, id: Long) {
        BulleDb.get(ctx).setStatus(id, St.QUEUED)
        enqueue(ctx, id)
    }

    fun flushQueue(ctx: Context) {
        val db = BulleDb.get(ctx)
        db.failStuck(System.currentTimeMillis() - 2 * 60_000)
        val now = System.currentTimeMillis()
        db.queued().forEach { enqueue(ctx, it.id, maxOf(0L, it.timestamp - now)) }
    }

    fun enqueue(ctx: Context, id: Long, delayMs: Long = 0) {
        val req = OneTimeWorkRequestBuilder<SendWorker>()
            .setInputData(workDataOf("id" to id))
            .setInitialDelay(delayMs, TimeUnit.MILLISECONDS)
            .build()
        WorkManager.getInstance(ctx).enqueueUniqueWork("send-$id", ExistingWorkPolicy.REPLACE, req)
    }

    fun dispatch(ctx: Context, id: Long) {
        val db = BulleDb.get(ctx)
        val m = db.get(id) ?: return
        if (m.status != St.QUEUED && m.status != St.FAILED) return
        db.setStatus(id, St.SENDING)
        try {
            if (m.isMms) sendMms(ctx, m) else sendSms(ctx, m)
        } catch (e: Exception) {
            db.setStatus(id, St.FAILED)
        }
    }

    private fun wireBody(m: Msg): String =
        if (m.replyPreview != null) Wire.encodeReply(m.replyPreview, m.body) else m.body

    private fun sendSms(ctx: Context, m: Msg) {
        val sm = smsManager(ctx)
        val parts = sm.divideMessage(wireBody(m))
        val sent = ArrayList<PendingIntent>()
        val delivered = ArrayList<PendingIntent>()
        for (i in parts.indices) {
            val last = i == parts.lastIndex
            sent.add(pi(ctx, ACTION_SMS_SENT, m.id, i, last))
            delivered.add(pi(ctx, ACTION_SMS_DELIVERED, m.id, i, last))
        }
        sm.sendMultipartTextMessage(m.address, null, parts, sent, delivered)
        if (!m.hidden) runCatching { Provider.writeSent(ctx, m.address, wireBody(m), System.currentTimeMillis()) }
    }

    private fun sendMms(ctx: Context, m: Msg) {
        val parts = ArrayList<MmsPart>()
        val text = wireBody(m)
        if (text.isNotBlank()) parts.add(MmsPart("text/plain", "text.txt", text.toByteArray(Charsets.UTF_8), true))
        val f = File(m.mediaPath!!)
        parts.add(MmsPart(m.mediaMime!!, f.name, f.readBytes()))
        val pdu = File(ctx.cacheDir, "mms-send-${m.id}.pdu")
        pdu.writeBytes(MmsEncoder.build(m.address, parts))
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.files", pdu)
        ctx.grantUriPermission("com.android.phone", uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        smsManager(ctx).sendMultimediaMessage(ctx, uri, null, null, pi(ctx, ACTION_MMS_SENT, m.id, 0, true))
    }
}

class SendWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    override fun doWork(): Result {
        val id = inputData.getLong("id", -1L)
        if (id >= 0) Sender.dispatch(applicationContext, id)
        return Result.success()
    }
}
