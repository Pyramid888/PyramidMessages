package fr.lastapps.bulle

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.RemoteInput

object Notifier {
    const val CHANNEL = "messages"
    const val KEY_REPLY = "reply"
    const val EXTRA_ADDRESS = "address"

    /** Conversation actuellement affichée par Flutter : pas de notification pour elle. */
    @Volatile var openKey: String? = null

    fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Messages", NotificationManager.IMPORTANCE_HIGH))
        }
    }

    private fun mutableFlag() = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0

    @SuppressLint("MissingPermission")
    fun message(ctx: Context, address: String, key: String, text: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        if (Prefs.list(ctx, "muted").contains(key)) return
        val nm = NotificationManagerCompat.from(ctx)
        if (!nm.areNotificationsEnabled()) return
        ensureChannel(ctx)

        val name = Contacts.name(ctx, address) ?: address
        val open = PendingIntent.getActivity(
            ctx, key.hashCode(),
            Intent(ctx, MainActivity::class.java)
                .putExtra(EXTRA_ADDRESS, address)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val replyPi = PendingIntent.getBroadcast(
            ctx, key.hashCode(),
            Intent(ctx, ReplyReceiver::class.java).putExtra(EXTRA_ADDRESS, address),
            PendingIntent.FLAG_UPDATE_CURRENT or mutableFlag(),
        )
        val ri = RemoteInput.Builder(KEY_REPLY).setLabel("Répondre").build()
        val action = NotificationCompat.Action.Builder(R.drawable.ic_notification, "Répondre", replyPi)
            .addRemoteInput(ri).build()

        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(name)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(open)
            .addAction(action)
            .build()
        nm.notify(key.hashCode(), n)
    }

    fun cancel(ctx: Context, key: String) {
        NotificationManagerCompat.from(ctx).cancel(key.hashCode())
    }
}
