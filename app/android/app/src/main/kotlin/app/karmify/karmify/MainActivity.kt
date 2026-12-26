package app.karmify.karmify

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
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
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uri))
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
