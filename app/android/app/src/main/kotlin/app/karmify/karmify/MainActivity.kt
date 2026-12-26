package app.karmify.karmify

import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Native bridges for Karmify (it never touches SMS):
 *  - karmify/upi  : list installed UPI apps and pay through a chosen one
 *  - karmify/scan : scan a QR code with Google's code scanner
 *  - karmify/share: read a receipt shared from another app, on the phone
 */
class MainActivity : FlutterActivity() {
    private val upiRequestCode = 7001
    private var pendingPayment: MethodChannel.Result? = null
    private val notifyRequestCode = 7002
    private var pendingNotify: MethodChannel.Result? = null
    private var shareChannel: MethodChannel? = null
    private var shareReady = false // Dart is listening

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
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, upiRequestCode)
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
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "karmify/scan").setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> {
                    val options = GmsBarcodeScannerOptions.Builder()
                        .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
                        .build()
                    val scanner = GmsBarcodeScanning.getClient(this, options)
                    val installer = ModuleInstall.getClient(this)
                    fun start() {
                        scanner.startScan()
                            .addOnSuccessListener { result.success(it.rawValue) }
                            .addOnCanceledListener { result.success(null) }
                            .addOnFailureListener {
                                // Backing out while the scanner is still opening
                                // arrives as a failure, not a cancel.
                                val cancelled = (it as? MlKitException)?.errorCode == MlKitException.CODE_SCANNER_CANCELLED ||
                                    it.message?.contains("cancel", ignoreCase = true) == true
                                if (cancelled) result.success(null) else result.error("SCAN_FAILED", it.message, null)
                            }
                    }
                    // The scanner UI is a Play services module. If it isn't on the
                    // phone yet, ask for it now and tell Dart to retry shortly,
                    // instead of leaving the user with a tap that does nothing.
                    installer.areModulesAvailable(scanner)
                        .addOnSuccessListener { resp ->
                            if (resp.areModulesAvailable()) {
                                start()
                            } else {
                                installer.installModules(ModuleInstallRequest.newBuilder().addApi(scanner).build())
                                result.error("DOWNLOADING", "Scanner module is downloading", null)
                            }
                        }
                        .addOnFailureListener { start() }
                }
                else -> result.notImplemented()
            }
        }

        shareReady = false
        shareChannel = MethodChannel(messenger, "karmify/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "ready") {
                    shareReady = true
                    result.success(null)
                    readShared()
                } else {
                    result.notImplemented()
                }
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

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readShared()
    }

    /** Reads a waiting shared receipt and sends its text to Dart. */
    private fun readShared() {
        if (!shareReady) return // picked up when Dart says it's ready
        val (file, words) = ShareInbox.take(this) ?: return
        if (file == null) {
            shareChannel?.invokeMethod("shared", mapOf("text" to words))
            return
        }
        shareChannel?.invokeMethod("reading", null)
        readText(file) { lines ->
            file.delete()
            shareChannel?.invokeMethod("shared", mapOf("lines" to lines))
        }
    }

    /** On-device text recognition. The picture is never uploaded. */
    private fun readText(file: File, done: (List<Map<String, Any>>) -> Unit) {
        val image = try {
            InputImage.fromFilePath(this, Uri.fromFile(file))
        } catch (e: Exception) {
            done(emptyList())
            return
        }
        val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        reader.process(image)
            .addOnSuccessListener { result ->
                done(result.textBlocks.flatMap { it.lines }.map {
                    val box = it.boundingBox
                    mapOf(
                        "text" to it.text,
                        "top" to (box?.top ?: 0).toDouble(),
                        "left" to (box?.left ?: 0).toDouble(),
                        "height" to (box?.height() ?: 0).toDouble()
                    )
                })
            }
            .addOnFailureListener { done(emptyList()) }
            .addOnCompleteListener { reader.close() }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != upiRequestCode) return
        val res = pendingPayment ?: return
        pendingPayment = null
        // UPI apps reply with "txnId=..&responseCode=00&Status=SUCCESS&txnRef=.."
        val raw = data?.getStringExtra("response")
            ?: data?.getStringExtra("Status")?.let { "Status=$it" }
        res.success(mapOf("resultCode" to resultCode, "raw" to raw))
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
}
