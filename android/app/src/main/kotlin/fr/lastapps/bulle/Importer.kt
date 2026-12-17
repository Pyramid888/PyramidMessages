package fr.lastapps.bulle

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Telephony

/** Importe une seule fois l'historique SMS existant du téléphone. */
object Importer {
    fun importSms(ctx: Context) {
        val prefs = ctx.getSharedPreferences("bulle", Context.MODE_PRIVATE)
        if (prefs.getBoolean("imported", false)) return
        if (ctx.checkSelfPermission(Manifest.permission.READ_SMS) != PackageManager.PERMISSION_GRANTED) return

        val list = ArrayList<Msg>()
        runCatching {
            ctx.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE, Telephony.Sms.TYPE, Telephony.Sms.READ),
                null, null, "date ASC",
            )?.use { c ->
                while (c.moveToNext()) {
                    val type = c.getInt(3)
                    if (type != Telephony.Sms.MESSAGE_TYPE_INBOX && type != Telephony.Sms.MESSAGE_TYPE_SENT) continue
                    val address = c.getString(0) ?: continue
                    val out = type == Telephony.Sms.MESSAGE_TYPE_SENT
                    list.add(
                        Msg(
                            threadKey = Wire.key(address), address = address, body = c.getString(1) ?: "",
                            timestamp = c.getLong(2), outgoing = out,
                            status = if (out) St.SENT else St.RECEIVED, read = c.getInt(4) == 1,
                        )
                    )
                }
            }
        }
        if (list.isNotEmpty()) BulleDb.get(ctx).insertAll(list)
        prefs.edit().putBoolean("imported", true).apply()
    }
}
