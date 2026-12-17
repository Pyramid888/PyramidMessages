package fr.lastapps.bulle

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

object Mime {
    fun ext(mime: String): String {
        val sub = mime.substringAfter('/').substringBefore(';').lowercase().removePrefix("x-")
        return when (sub) {
            "jpeg" -> "jpg"
            "mpeg" -> "mp3"
            else -> sub.ifEmpty { "bin" }
        }
    }
}

fun mediaDir(ctx: Context): File = File(ctx.filesDir, "media").also { it.mkdirs() }

fun audioDuration(path: String): Long = runCatching {
    val r = MediaMetadataRetriever()
    try {
        r.setDataSource(path)
        r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L
    } finally {
        r.release()
    }
}.getOrDefault(0L)

object ImageUtil {
    /** Réduit et recompresse une photo pour tenir dans un MMS (~300 Ko max chez la plupart des opérateurs). */
    fun compress(ctx: Context, uri: Uri, maxSide: Int = 1280, maxBytes: Int = 280_000): File? =
        runCatching {
            val cr = ctx.contentResolver
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            cr.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1
            while (max(bounds.outWidth, bounds.outHeight) / sample > maxSide * 2) sample *= 2
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            var bmp = cr.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, opts) }!!
            val orient = cr.openInputStream(uri)!!.use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }
            val m = Matrix()
            when (orient) {
                ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            }
            val scale = min(1f, maxSide.toFloat() / max(bmp.width, bmp.height))
            m.postScale(scale, scale)
            bmp = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            val out = File(mediaDir(ctx), "${UUID.randomUUID()}.jpg")
            var q = 85
            while (true) {
                val bos = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.JPEG, q, bos)
                if (bos.size() <= maxBytes || q <= 35) { out.writeBytes(bos.toByteArray()); break }
                q -= 10
            }
            out
        }.getOrNull()
}
