package app.karmify.karmify

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import java.io.File

/**
 * Karmify's entry in the Share menu. Takes the receipt another app shares,
 * copies it into Karmify's private cache and opens the app.
 *
 * It's separate from MainActivity because Android starts a share target inside
 * the sharing app's task, which would leave two copies of Karmify running.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null || intent?.action != Intent.ACTION_SEND) {
            finish()
            return
        }
        val image = streamOf(intent)
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        Thread {
            val saved = try { ShareInbox.put(this, image, text) } catch (e: Exception) { false }
            runOnUiThread {
                if (saved) {
                    startActivity(Intent(this, MainActivity::class.java).addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                } else {
                    Toast.makeText(this, "Karmify couldn't open that", Toast.LENGTH_SHORT).show()
                }
                finish()
            }
        }.start()
    }

    private fun streamOf(i: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            i.getParcelableExtra(Intent.EXTRA_STREAM)
        }
}

/** One shared receipt waiting to be read. It is deleted as soon as it's taken. */
object ShareInbox {
    private const val MAX_BYTES = 25L * 1024 * 1024
    private fun dir(c: Context) = File(c.cacheDir, "shared").apply { mkdirs() }
    private fun image(c: Context) = File(dir(c), "receipt.img")
    private fun text(c: Context) = File(dir(c), "receipt.txt")

    fun put(c: Context, uri: Uri?, words: String?): Boolean {
        image(c).delete()
        text(c).delete()
        // Only content:// links: never a file path chosen by another app.
        if (uri != null && uri.scheme == ContentResolver.SCHEME_CONTENT) {
            val tmp = File(dir(c), "receipt.tmp")
            val fits = c.contentResolver.openInputStream(uri)?.use { input ->
                tmp.outputStream().use { out ->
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
            if (fits && tmp.renameTo(image(c))) return true
            tmp.delete()
        }
        if (words.isNullOrBlank()) return false
        text(c).writeText(words.take(5000))
        return true
    }

    /** Hands over the waiting image or text, or null when there is none. */
    fun take(c: Context): Pair<File?, String?>? {
        val img = image(c)
        if (img.exists()) {
            val mine = File(dir(c), "reading-${System.nanoTime()}.img")
            return if (img.renameTo(mine)) mine to null else null
        }
        val txt = text(c)
        if (!txt.exists()) return null
        val words = txt.readText()
        txt.delete()
        return null to words
    }
}
