package fr.lastapps.bulle

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import java.util.concurrent.ConcurrentHashMap

object Contacts {
    private val cache = ConcurrentHashMap<String, String>()

    private fun allowed(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    fun name(ctx: Context, address: String): String? {
        if (!allowed(ctx)) return null
        cache[address]?.let { return it.ifEmpty { null } }
        val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(address))
        val n = runCatching {
            ctx.contentResolver.query(uri, arrayOf(ContactsContract.PhoneLookup.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        }.getOrNull()
        cache[address] = n ?: ""
        return n
    }

    fun search(ctx: Context, q: String): List<Map<String, String>> {
        if (!allowed(ctx)) return emptyList()
        val p = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val nameCol = ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
        val numCol = ContactsContract.CommonDataKinds.Phone.NUMBER
        val sel = if (q.isBlank()) null else "$nameCol LIKE ? OR $numCol LIKE ?"
        val args = if (q.isBlank()) null else arrayOf("%$q%", "%$q%")
        return runCatching {
            ctx.contentResolver.query(p, arrayOf(nameCol, numCol), sel, args, "$nameCol COLLATE LOCALIZED ASC")
                ?.use { c ->
                    val out = ArrayList<Map<String, String>>()
                    while (c.moveToNext() && out.size < 40) {
                        out.add(mapOf("name" to (c.getString(0) ?: ""), "number" to (c.getString(1) ?: "")))
                    }
                    out
                } ?: emptyList()
        }.getOrDefault(emptyList())
    }
}
