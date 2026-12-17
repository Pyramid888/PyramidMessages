package fr.lastapps.bulle

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Handler
import android.os.Looper
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** États d'un message. */
object St {
    const val QUEUED = 0
    const val SENDING = 1
    const val SENT = 2
    const val DELIVERED = 3
    const val FAILED = 4
    const val RECEIVED = 5
}

/** Exécuteur partagé pour tout le travail d'arrière-plan (récepteurs, envoi, canal Flutter). */
object Engine {
    val io: ExecutorService = Executors.newFixedThreadPool(3)
}

data class Msg(
    val id: Long = 0,
    val threadKey: String,
    val address: String,
    val body: String = "",
    val timestamp: Long,
    val outgoing: Boolean,
    val status: Int,
    val isMms: Boolean = false,
    val mediaPath: String? = null,
    val mediaMime: String? = null,
    val durationMs: Long = 0,
    val replyToId: Long? = null,
    val replyPreview: String? = null,
    val read: Boolean = true,
    val hidden: Boolean = false,
) {
    val isAudio get() = mediaMime?.startsWith("audio/") == true
    val isImage get() = mediaMime?.startsWith("image/") == true

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id, "threadKey" to threadKey, "address" to address, "body" to body,
        "timestamp" to timestamp, "outgoing" to outgoing, "status" to status, "isMms" to isMms,
        "mediaPath" to mediaPath, "mediaMime" to mediaMime, "durationMs" to durationMs,
        "replyToId" to replyToId, "replyPreview" to replyPreview, "read" to read,
    )
}

class BulleDb private constructor(ctx: Context) : SQLiteOpenHelper(ctx.applicationContext, "bulle.db", null, 1) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE messages(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                threadKey TEXT NOT NULL, address TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',
                timestamp INTEGER NOT NULL, outgoing INTEGER NOT NULL, status INTEGER NOT NULL,
                isMms INTEGER NOT NULL DEFAULT 0, mediaPath TEXT, mediaMime TEXT,
                durationMs INTEGER NOT NULL DEFAULT 0, replyToId INTEGER, replyPreview TEXT,
                read INTEGER NOT NULL DEFAULT 1, hidden INTEGER NOT NULL DEFAULT 0)"""
        )
        db.execSQL("CREATE INDEX idx_msg_thread ON messages(threadKey)")
        db.execSQL("CREATE INDEX idx_msg_ts ON messages(timestamp)")
        db.execSQL("CREATE TABLE reactions(messageId INTEGER NOT NULL, fromMe INTEGER NOT NULL, emoji TEXT NOT NULL, PRIMARY KEY(messageId, fromMe))")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {}

    companion object {
        @Volatile private var instance: BulleDb? = null
        fun get(ctx: Context): BulleDb = instance ?: synchronized(this) {
            instance ?: BulleDb(ctx).also { instance = it }
        }

        /** Appelé (sur le thread principal) après chaque écriture. */
        @Volatile var listener: (() -> Unit)? = null
        private val main = Handler(Looper.getMainLooper())
        fun changed() { main.post { listener?.invoke() } }
    }

    private fun Cursor.msg() = Msg(
        id = getLong(getColumnIndexOrThrow("id")),
        threadKey = getString(getColumnIndexOrThrow("threadKey")),
        address = getString(getColumnIndexOrThrow("address")),
        body = getString(getColumnIndexOrThrow("body")) ?: "",
        timestamp = getLong(getColumnIndexOrThrow("timestamp")),
        outgoing = getInt(getColumnIndexOrThrow("outgoing")) == 1,
        status = getInt(getColumnIndexOrThrow("status")),
        isMms = getInt(getColumnIndexOrThrow("isMms")) == 1,
        mediaPath = getString(getColumnIndexOrThrow("mediaPath")),
        mediaMime = getString(getColumnIndexOrThrow("mediaMime")),
        durationMs = getLong(getColumnIndexOrThrow("durationMs")),
        replyToId = getColumnIndexOrThrow("replyToId").let { if (isNull(it)) null else getLong(it) },
        replyPreview = getString(getColumnIndexOrThrow("replyPreview")),
        read = getInt(getColumnIndexOrThrow("read")) == 1,
        hidden = getInt(getColumnIndexOrThrow("hidden")) == 1,
    )

    private fun list(sql: String, vararg args: String): List<Msg> =
        readableDatabase.rawQuery(sql, args).use { c ->
            val out = ArrayList<Msg>()
            while (c.moveToNext()) out.add(c.msg())
            out
        }

    private fun values(m: Msg) = ContentValues().apply {
        put("threadKey", m.threadKey); put("address", m.address); put("body", m.body)
        put("timestamp", m.timestamp); put("outgoing", if (m.outgoing) 1 else 0); put("status", m.status)
        put("isMms", if (m.isMms) 1 else 0); put("mediaPath", m.mediaPath); put("mediaMime", m.mediaMime)
        put("durationMs", m.durationMs); put("replyToId", m.replyToId); put("replyPreview", m.replyPreview)
        put("read", if (m.read) 1 else 0); put("hidden", if (m.hidden) 1 else 0)
    }

    // ----- Messages -----

    fun insert(m: Msg): Long {
        val id = writableDatabase.insertOrThrow("messages", null, values(m))
        changed()
        return id
    }

    fun insertAll(l: List<Msg>) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            l.forEach { db.insert("messages", null, values(it)) }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        changed()
    }

    fun get(id: Long): Msg? = list("SELECT * FROM messages WHERE id = ?", id.toString()).firstOrNull()

    fun thread(key: String): List<Msg> =
        list("SELECT * FROM messages WHERE threadKey = ? AND hidden = 0 ORDER BY timestamp, id", key)

    fun all(key: String): List<Msg> = list("SELECT * FROM messages WHERE threadKey = ?", key)

    fun queued(): List<Msg> = list("SELECT * FROM messages WHERE outgoing = 1 AND status = 0 ORDER BY id")

    /** Dernier message de chaque conversation + nombre de non lus. */
    fun conversations(): List<Map<String, Any?>> {
        val last = list(
            """SELECT m.* FROM messages m
               JOIN (SELECT MAX(id) AS mid FROM messages WHERE hidden = 0 GROUP BY threadKey) x ON m.id = x.mid
               ORDER BY m.timestamp DESC"""
        )
        val unread = HashMap<String, Int>()
        readableDatabase.rawQuery(
            "SELECT threadKey, COUNT(*) FROM messages WHERE read = 0 AND hidden = 0 GROUP BY threadKey", null
        ).use { c -> while (c.moveToNext()) unread[c.getString(0)] = c.getInt(1) }
        return last.map { it.toMap() + ("unread" to (unread[it.threadKey] ?: 0)) }
    }

    fun markRead(key: String) {
        val v = ContentValues().apply { put("read", 1) }
        val n = writableDatabase.update("messages", v, "threadKey = ? AND read = 0", arrayOf(key))
        if (n > 0) changed()
    }

    fun markAllRead() {
        val v = ContentValues().apply { put("read", 1) }
        if (writableDatabase.update("messages", v, "read = 0", null) > 0) changed()
    }

    fun setStatus(id: Long, status: Int) {
        val v = ContentValues().apply { put("status", status) }
        writableDatabase.update("messages", v, "id = ?", arrayOf(id.toString()))
        changed()
    }

    fun transition(id: Long, to: Int, from: List<Int>) {
        val v = ContentValues().apply { put("status", to) }
        val marks = from.joinToString(",") { "?" }
        val args = arrayOf(id.toString()) + from.map { it.toString() }
        val n = writableDatabase.update("messages", v, "id = ? AND status IN ($marks)", args)
        if (n > 0) changed()
    }

    fun failStuck(before: Long) {
        val v = ContentValues().apply { put("status", St.FAILED) }
        val n = writableDatabase.update(
            "messages", v, "outgoing = 1 AND status = 1 AND timestamp < ?", arrayOf(before.toString())
        )
        if (n > 0) changed()
    }

    fun findByPrefix(key: String, prefix: String): Msg? = list(
        "SELECT * FROM messages WHERE threadKey = ? AND hidden = 0 AND substr(body, 1, ?) = ? ORDER BY id DESC LIMIT 1",
        key, prefix.length.toString(), prefix,
    ).firstOrNull()

    fun lastByMime(key: String, like: String): Msg? = list(
        "SELECT * FROM messages WHERE threadKey = ? AND hidden = 0 AND mediaMime LIKE ? ORDER BY id DESC LIMIT 1",
        key, like,
    ).firstOrNull()

    fun delete(id: Long) {
        val db = writableDatabase
        db.delete("reactions", "messageId = ?", arrayOf(id.toString()))
        db.delete("messages", "id = ?", arrayOf(id.toString()))
        changed()
    }

    fun deleteThread(key: String) {
        val db = writableDatabase
        db.execSQL("DELETE FROM reactions WHERE messageId IN (SELECT id FROM messages WHERE threadKey = ?)", arrayOf(key))
        db.delete("messages", "threadKey = ?", arrayOf(key))
        changed()
    }

    // ----- Réactions -----

    fun upsertReaction(messageId: Long, fromMe: Boolean, emoji: String) {
        val v = ContentValues().apply {
            put("messageId", messageId); put("fromMe", if (fromMe) 1 else 0); put("emoji", emoji)
        }
        writableDatabase.insertWithOnConflict("reactions", null, v, SQLiteDatabase.CONFLICT_REPLACE)
        changed()
    }

    fun deleteReaction(messageId: Long, fromMe: Boolean) {
        writableDatabase.delete(
            "reactions", "messageId = ? AND fromMe = ?", arrayOf(messageId.toString(), if (fromMe) "1" else "0")
        )
        changed()
    }

    fun myReaction(messageId: Long): String? = readableDatabase.rawQuery(
        "SELECT emoji FROM reactions WHERE messageId = ? AND fromMe = 1", arrayOf(messageId.toString())
    ).use { if (it.moveToFirst()) it.getString(0) else null }

    fun reactions(key: String): List<Map<String, Any?>> = readableDatabase.rawQuery(
        """SELECT r.messageId, r.fromMe, r.emoji FROM reactions r
           JOIN messages m ON m.id = r.messageId WHERE m.threadKey = ?""", arrayOf(key)
    ).use { c ->
        val out = ArrayList<Map<String, Any?>>()
        while (c.moveToNext()) out.add(mapOf("messageId" to c.getLong(0), "fromMe" to (c.getInt(1) == 1), "emoji" to c.getString(2)))
        out
    }
}
