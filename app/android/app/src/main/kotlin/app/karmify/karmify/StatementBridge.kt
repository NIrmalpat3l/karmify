package app.karmify.karmify

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * karmify/statement: picks a statement PDF with Android's own file picker, so
 * Karmify sees only the file you choose, and remembers PDF passwords.
 */
class StatementBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private var picking: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "karmify/statement").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> pick(result)
                "passwords" -> result.success(Passwords.all(activity))
                "remember" -> {
                    (call.arguments as? String)?.let { Passwords.add(activity, it) }
                    result.success(null)
                }
                "forget" -> {
                    Passwords.clear(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun pick(result: MethodChannel.Result) {
        picking?.success(null)
        picking = result
        try {
            activity.startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/pdf"), REQUEST)
        } catch (e: ActivityNotFoundException) {
            picking = null
            result.error("NO_PICKER", "This phone has no file picker", null)
        }
    }

    fun onResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val waiting = picking ?: return true
        picking = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            waiting.success(null)
            return true
        }
        Thread {
            val file = try { StatementFile.copy(activity, uri) } catch (e: Exception) { null }
            activity.runOnUiThread {
                if (file == null) waiting.error("UNREADABLE", "That file couldn't be opened", null) else waiting.success(file)
            }
        }.start()
        return true
    }

    companion object {
        private const val REQUEST = 7341
    }
}

/** A copy of the PDF in Karmify's private cache. Dart deletes it once it's read. */
object StatementFile {
    private const val MAX_BYTES = 40L * 1024 * 1024

    fun copy(c: Context, uri: Uri): Map<String, String>? {
        // Only content:// links: never a file path chosen by another app.
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        val dir = File(c.cacheDir, "statements").apply { mkdirs() }
        dir.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() > 60 * 60 * 1000 }?.forEach { it.delete() }
        val file = File(dir, "${System.nanoTime()}.pdf")
        val fits = c.contentResolver.openInputStream(uri)?.use { input ->
            file.outputStream().use { out ->
                val buf = ByteArray(64 * 1024)
                var total = 0L
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    total += n
                    if (total > MAX_BYTES) return@use false
                    out.write(buf, 0, n)
                }
                total > 0
            }
        } ?: false
        if (!fits) {
            file.delete()
            return null
        }
        val name = try {
            c.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (e: Exception) { null }
        return mapOf("path" to file.path, "name" to (name ?: "Statement.pdf"))
    }
}

/**
 * PDF passwords you chose to keep, encrypted with a key that stays in the
 * phone's secure hardware. A bank uses the same one every month.
 */
object Passwords {
    private const val ALIAS = "karmify_pdf"
    private const val MANY = 6
    private fun prefs(c: Context) = c.getSharedPreferences("statement_passwords", Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build())
            generateKey()
        }
    }

    /** Newest first. Any that can't be decrypted, such as on a new phone, are left out. */
    fun all(c: Context): List<String> = (prefs(c).getString("list", "") ?: "").split('\n').filter { it.isNotEmpty() }.mapNotNull {
        try {
            val bytes = Base64.decode(it, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
            String(cipher.doFinal(bytes, 12, bytes.size - 12), Charsets.UTF_8)
        } catch (e: Exception) { null }
    }

    fun add(c: Context, password: String) {
        try {
            val list = (listOf(password) + all(c)).distinct().take(MANY).map {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, key())
                Base64.encodeToString(cipher.iv + cipher.doFinal(it.toByteArray(Charsets.UTF_8)), Base64.NO_WRAP)
            }
            prefs(c).edit().putString("list", list.joinToString("\n")).apply()
        } catch (e: Exception) {
            // No secure storage: it isn't kept, and you're asked next time.
        }
    }

    fun clear(c: Context) = prefs(c).edit().clear().apply()
}
