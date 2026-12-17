package fr.lastapps.bulle

import android.app.Activity
import android.app.role.RoleManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var pendingRole: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "fr.lastapps.bulle/engine")
        channel.setMethodCallHandler { call, result -> handle(call, result) }
        EventChannel(messenger, "fr.lastapps.bulle/changes").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                BulleDb.listener = { sink.success(System.currentTimeMillis()) }
            }
            override fun onCancel(args: Any?) { BulleDb.listener = null }
        })
        Notifier.ensureChannel(this)
    }

    override fun onResume() {
        super.onResume()
        handleOpenIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOpenIntent(intent)
    }

    private fun handleOpenIntent(i: Intent?) {
        if (i == null || !::channel.isInitialized) return
        val addr = i.getStringExtra(Notifier.EXTRA_ADDRESS)
            ?: i.data?.takeIf { it.scheme in listOf("sms", "smsto", "mms", "mmsto") }
                ?.let { Uri.decode(it.schemeSpecificPart).substringBefore('?') }
        if (!addr.isNullOrBlank()) {
            i.removeExtra(Notifier.EXTRA_ADDRESS)
            i.data = null
            channel.invokeMethod("openAddress", addr)
        }
    }

    private fun io(result: MethodChannel.Result, block: () -> Any?) {
        Engine.io.execute {
            try {
                val r = block()
                runOnUiThread { result.success(r) }
            } catch (e: Exception) {
                runOnUiThread { result.error("ERR", e.message, null) }
            }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val db = BulleDb.get(this)
        val app = applicationContext
        when (call.method) {
            "isDefaultSmsApp" -> result.success(Provider.isDefault(this))
            "requestDefaultSmsApp" -> {
                if (Provider.isDefault(this)) { result.success(true); return }
                pendingRole = result
                val i = if (Build.VERSION.SDK_INT >= 29) {
                    getSystemService(RoleManager::class.java).createRequestRoleIntent(RoleManager.ROLE_SMS)
                } else {
                    Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                        .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, packageName)
                }
                @Suppress("DEPRECATION") startActivityForResult(i, 4242)
            }
            "getConversations" -> io(result) {
                db.conversations().map { it + ("name" to Contacts.name(app, it["address"] as String)) }
            }
            "getThread" -> io(result) { db.thread(call.argument<String>("key")!!).map { it.toMap() } }
            "getReactions" -> io(result) { db.reactions(call.argument<String>("key")!!) }
            "sendText" -> io(result) {
                val reply = call.argument<Number>("replyToId")?.toLong()?.let { db.get(it) }
                Sender.sendText(app, call.argument("address")!!, call.argument("body")!!, reply,
                    call.argument<Number>("at")?.toLong())
            }
            "sendMedia" -> io(result) {
                val reply = call.argument<Number>("replyToId")?.toLong()?.let { db.get(it) }
                val src = File(call.argument<String>("path")!!)
                val mime = call.argument<String>("mime")!!
                var file = src
                var mm = mime
                if (mime.startsWith("image/")) {
                    ImageUtil.compress(app, Uri.fromFile(src))?.let { file = it; mm = "image/jpeg" }
                } else {
                    file = File(mediaDir(app), src.name)
                    if (file.path != src.path) src.copyTo(file, overwrite = true)
                }
                val dur = call.argument<Number>("durationMs")?.toLong() ?: audioDuration(file.path)
                Sender.sendMedia(app, call.argument("address")!!, call.argument<String>("caption") ?: "", file, mm, dur, reply,
                    call.argument<Number>("at")?.toLong())
            }
            "react" -> io(result) {
                db.get(call.argument<Number>("id")!!.toLong())?.let {
                    Sender.react(app, it, call.argument("emoji")!!, call.argument<Boolean>("sms") ?: true)
                }
                null
            }
            "retry" -> io(result) { Sender.retry(app, call.argument<Number>("id")!!.toLong()); null }
            "deleteMessage" -> io(result) { db.delete(call.argument<Number>("id")!!.toLong()); null }
            "deleteThread" -> io(result) { db.deleteThread(call.argument("key")!!); null }
            "markRead" -> io(result) {
                val k = call.argument<String>("key")!!
                db.markRead(k); Notifier.cancel(app, k); null
            }
            "markAllRead" -> io(result) { db.markAllRead(); null }
            "setOpenThread" -> { Notifier.openKey = call.argument("key"); result.success(null) }
            "contactName" -> io(result) { Contacts.name(app, call.argument("address")!!) }
            "searchContacts" -> io(result) { Contacts.search(app, call.argument<String>("q") ?: "") }
            "importHistory" -> io(result) { Importer.importSms(app); null }
            "flushQueue" -> io(result) { Sender.flushQueue(app); null }
            "setPrefList" -> {
                Prefs.setList(app, call.argument("name")!!, call.argument<List<String>>("values") ?: emptyList())
                result.success(null)
            }
            "openInGoogleMessages" -> {
                val addr = call.argument<String>("address")!!
                val path = call.argument<String>("path")
                val mime = call.argument<String>("mime")
                val i = if (path != null && mime != null) {
                    // Photo / vocal : Google Messages l'envoie en MMS ou en RCS selon le destinataire.
                    val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.files", java.io.File(path))
                    Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
                        .putExtra("address", addr).putExtra("sms_body", call.argument<String>("body") ?: "")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                } else {
                    Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(addr)))
                        .putExtra("sms_body", call.argument<String>("body") ?: "")
                }
                i.setPackage("com.google.android.apps.messaging")
                try { startActivity(i); result.success(true) } catch (e: Exception) { result.success(false) }
            }
            "keyFor" -> result.success(Wire.key(call.argument("address")!!))
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4242) {
            pendingRole?.success(Provider.isDefault(this))
            pendingRole = null
        }
    }
}
