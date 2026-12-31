package app.karmify.karmify

import android.Manifest
import android.app.UiModeManager
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.FileProvider
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * A UPI app's answer: its result code and the texts that came with it, null if
 * nothing came with it at all.
 */
class Reply(val code: Int, val texts: Map<String, String>?) {
    /**
     * The same answer for the app that asked. Built from scratch, because the
     * original could carry a link or a permission that hands over Karmify's own
     * files.
     */
    fun toIntent(): Intent? = texts?.let { Intent().apply { for ((k, v) in it) putExtra(k, v) } }

    /**
     * As one line, "txnId=..&responseCode=00&Status=SUCCESS&txnRef=..". Most
     * apps send that line as "response"; some send its parts one by one.
     */
    fun line(): String? {
        fun find(key: String) = texts?.entries?.firstOrNull { it.key.equals(key, ignoreCase = true) }?.value
        return find("response")?.takeIf { it.isNotBlank() } ?: KEYS
            .mapNotNull { k -> find(k)?.let { "$k=${Uri.encode(it)}" } }
            .joinToString("&").ifEmpty { null }
    }

    companion object {
        private val KEYS = listOf("Status", "txnId", "responseCode", "ApprovalRefNo", "txnRef")

        fun of(code: Int, data: Intent?): Reply {
            if (data == null) return Reply(code, null)
            val texts = LinkedHashMap<String, String>()
            try {
                val extras = data.extras
                for (k in extras?.keySet().orEmpty()) {
                    @Suppress("DEPRECATION")
                    (extras?.get(k) as? CharSequence)?.let { texts[k] = it.toString() }
                }
            } catch (e: Exception) { /* made of the other app's own classes */ }
            return Reply(code, texts)
        }
    }
}

/** A payment handed to a UPI app: when it was started, which is its id, and its link. */
class Payment(val id: Long, val link: String)

/**
 * Answers that came after Android closed Karmify to free memory, kept until it
 * asks for them. Only the payment link and the UPI app's short reply.
 */
private object LateReplies {
    private fun prefs(ctx: Context) = ctx.getSharedPreferences("replies", Context.MODE_PRIVATE)

    fun keep(ctx: Context, p: Payment, code: Int, line: String?) {
        val all = JSONArray(prefs(ctx).getString("late", "[]"))
        all.put(JSONObject().put("id", p.id).put("link", p.link).put("resultCode", code).put("raw", line ?: ""))
        prefs(ctx).edit().putString("late", all.toString()).commit()
    }

    fun take(ctx: Context): List<Map<String, Any?>> {
        val all = JSONArray(prefs(ctx).getString("late", "[]"))
        prefs(ctx).edit().remove("late").apply()
        return (0 until all.length()).map { i ->
            all.getJSONObject(i).let { mapOf("id" to it.getLong("id"), "link" to it.getString("link"), "resultCode" to it.getInt("resultCode"), "raw" to it.getString("raw")) }
        }
    }
}

/**
 * A Karmify window that can list the phone's UPI apps and pay through a chosen
 * one (channel karmify/upi). Karmify never touches SMS.
 */
abstract class UpiActivity : FlutterActivity() {
    private val upiRequestCode = 7001
    private var pendingPayment: MethodChannel.Result? = null
    private val notifyRequestCode = 7002
    private var pendingNotify: MethodChannel.Result? = null

    /** The last answer from a UPI app, null while there is none. */
    protected var reply: Reply? = null
        private set

    /** Dart is waiting for an answer. False after Android closed and restored us. */
    protected val awaitingReply get() = pendingPayment != null

    /**
     * The payment this window handed to a UPI app. Kept when Android closes the
     * window, so an answer is never taken for another window's payment.
     */
    protected var payment: Payment? = null
        private set

    override fun onCreate(savedInstanceState: Bundle?) {
        // First, because starting Flutter reads it.
        savedInstanceState?.getString(LINK)?.let { payment = Payment(savedInstanceState.getLong(ID), it) }
        super.onCreate(savedInstanceState)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        payment?.let {
            outState.putLong(ID, it.id)
            outState.putString(LINK, it.link)
        }
    }

    /** A payment was just handed to a UPI app. */
    protected open fun payingStarted() {}

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "karmify/upi").setMethodCallHandler { call, result ->
            when (call.method) {
                "apps" -> Thread {
                    try {
                        val out = upiApps()
                        runOnUiThread { result.success(out) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("LIST_FAILED", e.message, null) }
                    }
                }.start()
                "pay" -> {
                    val uri = call.argument<String>("uri")
                    val pkg = call.argument<String>("package")
                    if (uri == null) {
                        result.error("BAD_ARGS", "uri missing", null)
                        return@setMethodCallHandler
                    }
                    pendingPayment?.success(mapOf("status" to "unknown", "raw" to "replaced"))
                    // Some QRs say UPI:// in capitals, which Android wouldn't match.
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uri).normalizeScheme())
                    if (pkg != null) intent.setPackage(pkg)
                    try {
                        pendingPayment = result
                        reply = null
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, upiRequestCode)
                        payment = Payment(call.argument<Number>("id")?.toLong() ?: 0L, uri)
                        payingStarted()
                    } catch (e: Exception) {
                        pendingPayment = null
                        result.error("NO_APP", e.message, null)
                    }
                }
                "allowReminders" -> askToNotify(result)
                "remind" -> {
                    val note = PayNote(call.argument<String>("title") ?: "", call.argument<String>("text") ?: "",
                        call.argument<String>("vpa"), call.argument<String>("amount"))
                    val pkg = call.argument<String>("package")
                    val notify = call.argument<Boolean>("notify") == true
                    if (pkg != null && ReturnWatch.canSeeScreens(this)) {
                        val settle = call.argument<Number>("settleMs")?.toLong() ?: 7000L
                        try { ReturnWatch.start(this, pkg, note, settle) } catch (e: Exception) { Reminder.show(this, note) }
                    } else if (notify) {
                        Reminder.show(this, note)
                    }
                    if (notify) Reminder.popUpDetails(this, note)
                    result.success(null)
                }
                "returnAccess" -> result.success(mapOf(
                    "screens" to ReturnWatch.canSeeScreens(this),
                    "front" to ReturnWatch.canComeForward(this)))
                "setNight" -> {
                    if (Build.VERSION.SDK_INT >= 31) {
                        getSystemService(UiModeManager::class.java).setApplicationNightMode(when (call.argument<String>("mode")) {
                            "light" -> UiModeManager.MODE_NIGHT_NO
                            "dark" -> UiModeManager.MODE_NIGHT_YES
                            else -> UiModeManager.MODE_NIGHT_AUTO
                        })
                    }
                    result.success(null)
                }
                "openSetting" -> result.success(openSetting(call.argument<String>("which")))
                "sendQr" -> {
                    val uri = call.argument<String>("uri")
                    val pkg = call.argument<String>("package")
                    result.success(uri != null && pkg != null && try { sendQr(uri, pkg) } catch (e: Exception) { false })
                }
                "open" -> {
                    val pkg = call.argument<String>("package")
                    val launch = pkg?.let { packageManager.getLaunchIntentForPackage(it) }
                    if (launch == null) {
                        result.success(false)
                    } else {
                        try {
                            startActivity(launch)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                }
                "pinEntered" -> {
                    val pkg = call.argument<String>("package")
                    val since = call.argument<Number>("since")?.toLong()
                    // A window that's closing has no time left to act on it.
                    if (pkg == null || since == null || isFinishing || !ReturnWatch.canSeeScreens(this)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val until = minOf(System.currentTimeMillis(), since + PAY_WINDOW_MS)
                        val entered = pinEntered(screenEvents(this, since, until), pkg, packageName, until)
                        runOnUiThread { result.success(entered) }
                    }.start()
                }
                "lateReplies" -> result.success(if (isFinishing) emptyList() else LateReplies.take(this))
                "finishRequest" -> {
                    // Already closing: its answer came late, and Home deals with it.
                    if (!isFinishing) call.argument<String>("say")?.let { Toast.makeText(applicationContext, it, Toast.LENGTH_LONG).show() }
                    result.success(null)
                    finishRequest()
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Asks once to show the "come back" reminder; paying works either way. */
    private fun askToNotify(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingNotify?.success(false)
        pendingNotify = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notifyRequestCode)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != notifyRequestCode) return
        pendingNotify?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        pendingNotify = null
    }

    /** Opens the phone's page for one permission, on Karmify's row if it can. */
    private fun openSetting(which: String?): Boolean {
        val action = when (which) {
            "screens" -> Settings.ACTION_USAGE_ACCESS_SETTINGS
            "front" -> Settings.ACTION_MANAGE_OVERLAY_PERMISSION
            else -> Settings.ACTION_APPLICATION_DETAILS_SETTINGS
        }
        for (intent in listOf(Intent(action, Uri.parse("package:$packageName")), Intent(action))) {
            try {
                startActivity(intent)
                return true
            } catch (e: Exception) { /* some phones only have the full list */ }
        }
        return false
    }

    override fun onResume() {
        super.onResume()
        // You're back.
        ReturnWatch.stop(this)
        Reminder.clear(this)
    }

    /** Another app is waiting for this payment: only [PayRequestActivity] has one. */
    protected open fun finishRequest() {}

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != upiRequestCode) return
        val answer = Reply.of(resultCode, data)
        reply = answer
        // Android closed Karmify while you paid, so Dart isn't listening yet.
        val res = pendingPayment ?: run {
            payment?.let { LateReplies.keep(this, it, resultCode, answer.line()) }
            return
        }
        pendingPayment = null
        res.success(mapOf("resultCode" to resultCode, "raw" to answer.line()))
    }

    /** Hands [pkg] a picture of the payment QR. False if it doesn't take one. */
    private fun sendQr(uri: String, pkg: String): Boolean {
        val send = Intent(Intent.ACTION_SEND).setType("image/png").setPackage(pkg)
        if (send.resolveActivity(packageManager) == null) return false
        val size = 800
        val grid = QRCodeWriter().encode(uri, BarcodeFormat.QR_CODE, size, size,
            mapOf(EncodeHintType.MARGIN to 4, EncodeHintType.CHARACTER_SET to "UTF-8"))
        val px = IntArray(size * size) { if (grid.get(it % size, it / size)) Color.BLACK else Color.WHITE }
        val file = File(File(cacheDir, "qr").apply { mkdirs() }, "pay.png")
        file.outputStream().use {
            Bitmap.createBitmap(px, size, size, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it)
        }
        val shared = FileProvider.getUriForFile(this, "$packageName.files", file)
        send.putExtra(Intent.EXTRA_STREAM, shared)
        send.clipData = ClipData.newRawUri("", shared) // carries the read permission
        // Google Pay passes through an empty screen before its own opens. Without
        // this, that one animates too and the switch looks jumpy.
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NO_ANIMATION)
        startActivity(send)
        return true
    }

    private fun upiApps(): List<Map<String, Any?>> {
        val pm = packageManager
        val probe = Intent(Intent.ACTION_VIEW, Uri.parse("upi://pay?pa=test@upi&pn=test&am=1&cu=INR"))
        @Suppress("DEPRECATION")
        val found = pm.queryIntentActivities(probe, 0)
        val seen = HashSet<String>()
        val out = ArrayList<Map<String, Any?>>()
        for (info in found) {
            val pkg = info.activityInfo.packageName
            if (pkg == packageName || !seen.add(pkg)) continue
            val icon = try { iconPng(info.loadIcon(pm)) } catch (e: Exception) { null }
            out.add(mapOf(
                "package" to pkg,
                "label" to info.loadLabel(pm).toString(),
                "icon" to icon
            ))
        }
        return out
    }

    private fun iconPng(d: Drawable): ByteArray {
        val size = 128
        val src = (d as? BitmapDrawable)?.bitmap
        val bmp = if (src != null) {
            // Icons may be HARDWARE bitmaps, which can't be read; copy to a normal one first.
            val readable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && src.config == Bitmap.Config.HARDWARE)
                src.copy(Bitmap.Config.ARGB_8888, false) else src
            Bitmap.createScaledBitmap(readable, size, size, true)
        } else {
            Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also {
                val c = Canvas(it)
                d.setBounds(0, 0, size, size)
                d.draw(c)
            }
        }
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }

    private companion object {
        /** How long after opening the app its PIN screen still counts as this payment. */
        const val PAY_WINDOW_MS = 5 * 60_000L

        const val ID = "payment_id"
        const val LINK = "payment_link"
    }
}
