package app.karmify.karmify

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Native bridges for Karmify:
 *  - karmify/sms  : read the SMS inbox (read only; never sends or deletes)
 *  - karmify/upi  : list installed UPI apps and pay through a chosen one
 *  - karmify/scan : scan a QR code with Google's code scanner
 */
class MainActivity : FlutterActivity() {
    private val smsRequestCode = 4421
    private val upiRequestCode = 7001
    private var pendingPermission: MethodChannel.Result? = null
    private var pendingPayment: MethodChannel.Result? = null

    private fun smsGranted() =
        checkCallingOrSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "karmify/sms").setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(smsGranted())
                "requestPermission" -> {
                    if (smsGranted() || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                        result.success(smsGranted())
                    } else if (pendingPermission != null) {
                        result.error("BUSY", "A permission request is already showing", null)
                    } else {
                        pendingPermission = result
                        requestPermissions(arrayOf(Manifest.permission.READ_SMS), smsRequestCode)
                    }
                }
                "inbox" -> {
                    if (!smsGranted()) {
                        result.error("NO_PERMISSION", "READ_SMS not granted", null)
                        return@setMethodCallHandler
                    }
                    val afterId = (call.argument<Number>("afterId") ?: 0).toLong()
                    val since = (call.argument<Number>("since") ?: 0).toLong()
                    Thread {
                        try {
                            val out = readInbox(afterId, since)
                            runOnUiThread { result.success(out) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("READ_FAILED", e.message, null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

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
                            .addOnFailureListener { result.error("SCAN_FAILED", it.message, null) }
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

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == smsRequestCode) {
            pendingPermission?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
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

    private fun readInbox(afterId: Long, since: Long): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val cursor = contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("_id", "address", "body", "date"),
            "_id > ? AND date > ?",
            arrayOf(afterId.toString(), since.toString()),
            "_id ASC"
        ) ?: return out
        cursor.use {
            val iId = it.getColumnIndexOrThrow("_id")
            val iAddr = it.getColumnIndexOrThrow("address")
            val iBody = it.getColumnIndexOrThrow("body")
            val iDate = it.getColumnIndexOrThrow("date")
            while (it.moveToNext() && out.size < 5000) {
                out.add(mapOf(
                    "id" to it.getLong(iId),
                    "address" to it.getString(iAddr),
                    "body" to it.getString(iBody),
                    "date" to it.getLong(iDate)
                ))
            }
        }
        return out
    }
}
