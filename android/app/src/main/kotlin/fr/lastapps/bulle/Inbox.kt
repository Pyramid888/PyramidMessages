package fr.lastapps.bulle

import android.content.Context
import java.io.File
import java.util.UUID

class Attachment(val path: String, val mime: String, val durationMs: Long)

/** Tout ce qui arrive (SMS ou MMS) passe ici. À appeler hors du thread principal. */
object Inbox {

    fun onMms(ctx: Context, address: String, mms: MmsContent) {
        var text = mms.parts.filter { it.type.startsWith("text/plain") }
            .joinToString("\n") { String(it.data, Charsets.UTF_8) }.trim()
        val media = mms.parts.firstOrNull { it.type.startsWith("audio/") || it.type.startsWith("image/") }
        var att: Attachment? = null
        if (media != null) {
            val f = File(mediaDir(ctx), "${UUID.randomUUID()}.${Mime.ext(media.type)}")
            f.writeBytes(media.data)
            val dur = if (media.type.startsWith("audio/")) audioDuration(f.path) else 0L
            att = Attachment(f.path, media.type, dur)
        } else if (text.isEmpty() && mms.parts.any { !it.type.startsWith("text/") && !it.type.contains("smil") }) {
            text = "📎 Pièce jointe non prise en charge"
        }
        onIncoming(ctx, address, text, System.currentTimeMillis(), att)
    }

    fun onIncoming(ctx: Context, address: String, body: String, ts: Long, att: Attachment?) {
        val db = BulleDb.get(ctx)
        val key = Wire.key(address)
        if (Prefs.list(ctx, "blocked").contains(key)) return   // numéro bloqué : on jette

        // Réaction envoyée par SMS : on l'attache au message visé au lieu de l'afficher.
        Wire.decodeReaction(body)?.let { r ->
            val target = Wire.findTarget(db, key, r.quote)
            if (target != null) {
                if (r.removed) db.deleteReaction(target.id, false) else db.upsertReaction(target.id, false, r.emoji)
                return
            }
        }

        var text = body
        var preview: String? = null
        var replyId: Long? = null
        Wire.decodeReply(body)?.let { (quote, t) ->
            text = t
            preview = quote
            replyId = Wire.findTarget(db, key, quote)?.id
        }

        val visible = Notifier.openKey == key
        db.insert(
            Msg(
                threadKey = key, address = address, body = text, timestamp = ts,
                outgoing = false, status = St.RECEIVED, isMms = att != null,
                mediaPath = att?.path, mediaMime = att?.mime, durationMs = att?.durationMs ?: 0,
                replyToId = replyId, replyPreview = preview, read = visible,
            )
        )
        if (att == null) Provider.writeInbox(ctx, address, body, ts)

        if (!visible) {
            val label = when {
                text.isNotBlank() -> text
                att?.mime?.startsWith("audio/") == true -> Wire.VOICE
                else -> Wire.PHOTO
            }
            Notifier.message(ctx, address, key, label)
        }
    }
}
