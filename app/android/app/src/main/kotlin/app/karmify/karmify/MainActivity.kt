package app.karmify.karmify

import android.content.Intent
import android.net.Uri
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Karmify itself. On top of paying through UPI apps ([UpiActivity]):
 *  - karmify/scan : scan a QR code with Google's code scanner
 *  - karmify/share: read a receipt or statement shared from another app, on the phone
 *  - karmify/statement: pick a statement PDF ([StatementBridge])
 *  - karmify/ai: the phone's own AI model ([PhoneModel])
 */
class MainActivity : UpiActivity() {
    private var shareChannel: MethodChannel? = null
    private var shareReady = false // Dart is listening
    private var statements: StatementBridge? = null
    private var phoneModel: PhoneModel? = null

    /** Never from the intent: other apps could fake a checkout with it. */
    override fun getDartEntrypointArgs(): List<String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        statements = StatementBridge(this, messenger)
        phoneModel = PhoneModel(messenger)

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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        phoneModel?.close()
        phoneModel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (statements?.onResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readShared()
    }

    /** Reads a waiting shared receipt and sends its text to Dart. */
    private fun readShared() {
        if (!shareReady) return // picked up when Dart says it's ready
        ShareInbox.takeStatement()?.let { shareChannel?.invokeMethod("statement", it) }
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
}
