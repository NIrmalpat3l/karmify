package app.karmify.karmify

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Karmify among the UPI apps that other apps offer at checkout. It receives
 * their payment link, lets you split the payment, and passes the same link on
 * to the UPI app you choose.
 *
 * The link is never changed, and the waiting app gets the UPI app's own answer.
 * With no answer it gets "cancelled": Karmify never says that a payment
 * succeeded.
 *
 * It opens inside the other app's window, with its own Flutter engine, because
 * Android only returns an answer to the window that asked.
 */
class PayRequestActivity : UpiActivity() {
    private var paying = false // handed to a UPI app, so it may have been paid

    override fun onCreate(savedInstanceState: Bundle?) {
        // Anyone can open this window. Only the link counts, not extras that
        // would change how Flutter starts.
        intent?.replaceExtras(null as Bundle?)
        paying = savedInstanceState?.getBoolean(PAYING) == true // before Dart starts, which reads it
        super.onCreate(savedInstanceState)
        setResult(Activity.RESULT_CANCELED)
        if (link() == null) finish()
        // Answered before Android closed this window: nothing left to do here.
        savedInstanceState?.getBundle(REPLY)?.let {
            answer(Reply(it.getInt("code"), texts(it.getBundle("texts"))))
            finish()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(PAYING, paying)
        reply?.let { r ->
            outState.putBundle(REPLY, Bundle().apply {
                putInt("code", r.code)
                r.texts?.let { t -> putBundle("texts", Bundle().apply { for ((k, v) in t) putString(k, v) }) }
            })
        }
    }

    private fun texts(b: Bundle?) = b?.keySet()?.associateWith { b.getString(it) ?: "" }

    /**
     * Read by main() in Dart: the link, who is asking, and whether Android
     * closed this window after the payment had been handed over.
     */
    override fun getDartEntrypointArgs(): List<String> =
        listOf("pay-request", link() ?: "", askedBy() ?: "", if (paying) "restored" else "")

    private fun link(): String? {
        val uri = intent?.data?.normalizeScheme() ?: return null
        val pays = intent.action == Intent.ACTION_VIEW && uri.scheme == "upi" && uri.host.equals("pay", ignoreCase = true)
        return if (pays) uri.toString() else null
    }

    /**
     * The name of the app waiting for an answer. Unknown for a website, and for
     * apps Karmify can't see.
     */
    private fun askedBy(): String? {
        val pkg = callingPackage ?: return null
        if (pkg == packageName) return null
        return try {
            @Suppress("DEPRECATION")
            packageManager.getApplicationInfo(pkg, 0).loadLabel(packageManager).toString()
        } catch (e: Exception) {
            null
        }
    }

    override fun payingStarted() {
        paying = true
        setResult(Activity.RESULT_CANCELED) // not the answer to an earlier try
    }

    /** Set at once, so the other app gets it however this window closes. */
    private fun answer(r: Reply) = setResult(r.code, r.toIntent())

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val asked = awaitingReply
        super.onActivityResult(requestCode, resultCode, data)
        val r = reply ?: return
        answer(r)
        // Android closed Karmify while you paid. The answer is kept for the next
        // time you open it; the other app shouldn't have to wait for that.
        if (!asked) finish()
    }

    override fun finishRequest() = finish()

    private companion object {
        const val PAYING = "paying"
        const val REPLY = "reply"
    }
}
