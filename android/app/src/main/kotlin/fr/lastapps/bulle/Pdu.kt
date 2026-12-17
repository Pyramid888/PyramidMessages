package fr.lastapps.bulle

import java.io.ByteArrayOutputStream
import java.util.UUID

/**
 * Encodeur / décodeur MMS minimal (WSP + OMA MMS 1.x), sans bibliothèque externe.
 * Suffisant pour du texte + une pièce jointe (photo ou message vocal).
 */
class MmsPart(
    val contentType: String,
    val name: String,
    val data: ByteArray,
    val charsetUtf8: Boolean = false,
)

object MmsEncoder {
    fun build(to: String, parts: List<MmsPart>): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(0x8C); out.write(0x80)                    // X-Mms-Message-Type : m-send-req
        out.write(0x98); out.str(UUID.randomUUID().toString().replace("-", "").take(12)) // Transaction-Id
        out.write(0x8D); out.write(0x90)                    // MMS-Version 1.0
        out.write(0x89); out.write(0x01); out.write(0x81)   // From : insert-address-token
        out.write(0x97); out.str(toAddress(to))             // To
        out.write(0x8A); out.write(0x80)                    // Message-Class : personal
        out.write(0x8F); out.write(0x81)                    // Priority : normal
        out.write(0x84); out.write(0xA3)                    // Content-Type : multipart/mixed

        out.uintvar(parts.size)
        for (p in parts) {
            val h = ByteArrayOutputStream()
            if (p.charsetUtf8) {
                val ct = ByteArrayOutputStream()
                ct.str(p.contentType); ct.write(0x81); ct.write(0xEA) // ; charset=utf-8
                val b = ct.toByteArray()
                h.valueLength(b.size); h.write(b)
            } else {
                h.str(p.contentType)
            }
            h.write(0x8E); h.str(p.name)                    // Content-Location
            h.write(0xC0); h.write(0x22); h.str("<${p.name}>") // Content-ID
            val hb = h.toByteArray()
            out.uintvar(hb.size)
            out.uintvar(p.data.size)
            out.write(hb)
            out.write(p.data)
        }
        return out.toByteArray()
    }

    private fun toAddress(raw: String): String {
        val n = raw.filter { it.isDigit() || it == '+' }
        return "$n/TYPE=PLMN"
    }

    private fun ByteArrayOutputStream.str(s: String) { write(s.toByteArray(Charsets.UTF_8)); write(0) }

    private fun ByteArrayOutputStream.uintvar(v: Int) {
        var x = v
        val tmp = ArrayList<Int>()
        tmp.add(x and 0x7F)
        x = x shr 7
        while (x > 0) { tmp.add((x and 0x7F) or 0x80); x = x shr 7 }
        for (i in tmp.indices.reversed()) write(tmp[i])
    }

    private fun ByteArrayOutputStream.valueLength(n: Int) {
        if (n <= 30) write(n) else { write(31); uintvar(n) }
    }
}

class MmsContent(val from: String?, val parts: List<Part>) {
    class Part(val type: String, val name: String?, val data: ByteArray)
}

object MmsParser {
    private class Cur(val d: ByteArray, var p: Int = 0) {
        fun u8(): Int = d[p].toInt() and 0xFF
        fun uintvar(): Int {
            var v = 0
            while (true) {
                val b = u8(); p++
                v = (v shl 7) or (b and 0x7F)
                if ((b and 0x80) == 0) break
            }
            return v
        }
        fun text(): String {
            val s = p
            while (p < d.size && d[p].toInt() != 0) p++
            val str = String(d, s, p - s, Charsets.UTF_8)
            p++
            return str
        }
        /** Longueur d'une valeur « Value-length » (octet <31, ou 31 + uintvar). */
        fun valueLength(): Int {
            val b = u8(); p++
            return if (b < 31) b else uintvar()
        }
        fun skipValue() {
            val b = u8()
            when {
                b < 31 -> { p++; p += b }
                b == 31 -> { p++; val l = uintvar(); p += l }
                b < 128 -> text()
                else -> p++
            }
        }
    }

    private val WELL_KNOWN = mapOf(
        0x82 to "text/html", 0x83 to "text/plain", 0x9D to "image/gif",
        0x9E to "image/jpeg", 0x9F to "image/tiff", 0xA0 to "image/png",
    )

    /** Notification MMS (m-notification-ind) → (URL de téléchargement, expéditeur). */
    fun notification(d: ByteArray): Pair<String?, String?> = try {
        val c = Cur(d)
        var loc: String? = null
        var from: String? = null
        while (c.p < d.size) {
            val h = c.u8(); c.p++
            when (h) {
                0x83 -> loc = c.text()
                0x89 -> { val len = c.valueLength(); val end = c.p + len; from = addr(d, c.p, end); c.p = end }
                else -> c.skipValue()
            }
        }
        loc to from
    } catch (e: Exception) { null to null }

    /** Message MMS reçu (m-retrieve-conf). */
    fun parse(d: ByteArray): MmsContent? = try {
        val c = Cur(d)
        var from: String? = null
        var result: MmsContent? = null
        while (c.p < d.size) {
            val h = c.u8(); c.p++
            if (h == 0x89) {
                val len = c.valueLength(); val end = c.p + len; from = addr(d, c.p, end); c.p = end
            } else if (h == 0x84) {
                c.skipValue()
                result = body(d, c, from)
                break
            } else c.skipValue()
        }
        result
    } catch (e: Exception) { null }

    private fun addr(d: ByteArray, s: Int, e: Int): String? {
        var i = s
        while (i < e && (d[i].toInt() and 0xFF).let { it < 0x20 || it >= 0x80 }) i++
        var j = i
        while (j < e && d[j].toInt() != 0) j++
        val a = String(d, i, j - i, Charsets.UTF_8).substringBefore('/')
        return a.ifEmpty { null }
    }

    private fun body(d: ByteArray, c: Cur, from: String?): MmsContent {
        val n = c.uintvar()
        val parts = ArrayList<MmsContent.Part>()
        repeat(n) {
            val hl = c.uintvar()
            val dl = c.uintvar()
            val hEnd = c.p + hl
            val hc = Cur(d, c.p)
            var type = "application/octet-stream"
            var name: String? = null

            val b = hc.u8()
            when {
                b >= 0x80 -> { type = WELL_KNOWN[b] ?: type; hc.p++ }
                b < 32 -> {
                    val len = hc.valueLength(); val end = hc.p + len
                    val t = hc.u8()
                    if (t >= 0x80) type = WELL_KNOWN[t] ?: type
                    else if (t >= 32) type = hc.text()
                    hc.p = end
                }
                else -> type = hc.text()
            }
            while (hc.p < hEnd) {
                val h = hc.u8(); hc.p++
                when {
                    h == 0x8E -> name = hc.text()
                    h == 0xC0 -> { if (hc.u8() == 0x22) hc.p++; hc.text() }
                    h < 0x80 -> { hc.p--; hc.text(); hc.skipValue() }
                    else -> hc.skipValue()
                }
            }
            parts.add(MmsContent.Part(type.substringBefore(';').trim().lowercase(), name, d.copyOfRange(hEnd, hEnd + dl)))
            c.p = hEnd + dl
        }
        return MmsContent(from, parts)
    }
}
