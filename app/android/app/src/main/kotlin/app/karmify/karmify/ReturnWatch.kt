package app.karmify.karmify

import android.app.AppOpsManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Process
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * What the notifications for one payment say. [vpa] and [amount] are only set
 * when the payment app couldn't be opened filled in; they get copy buttons.
 */
data class PayNote(val title: String, val text: String, val vpa: String?, val amount: String?) {
    fun toBundle() = Bundle().apply {
        putString("title", title); putString("text", text); putString("vpa", vpa); putString("amount", amount)
    }

    companion object {
        fun from(b: Bundle?) = PayNote(b?.getString("title") ?: "", b?.getString("text") ?: "", b?.getString("vpa"), b?.getString("amount"))
    }
}

/**
 * Brings back the Karmify that is already open. CLEAR_TOP because a payment app
 * opened by link can sit on top of it in the same window. The same action as the
 * launcher icon, or Android could open a second Karmify next to the first.
 */
fun openKarmify(ctx: Context): Intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
    .setClass(ctx, MainActivity::class.java)
    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)

private const val RESUMED = 1 // UsageEvents.Event.ACTIVITY_RESUMED
private const val PAUSED = 2

/** Which screens opened and closed. Empty without "Usage access". */
fun screenEvents(ctx: Context, from: Long, to: Long): List<ScreenEvent> {
    val out = ArrayList<ScreenEvent>()
    val all = try {
        ctx.getSystemService(UsageStatsManager::class.java).queryEvents(from, to)
    } catch (e: Exception) { null } ?: return out
    val e = UsageEvents.Event()
    while (all.hasNextEvent()) {
        all.getNextEvent(e)
        // "Stopped" is left out: it can arrive seconds late and look like a
        // second PIN screen closing.
        if (e.eventType != RESUMED && e.eventType != PAUSED) continue
        out.add(ScreenEvent(e.timeStamp, e.packageName ?: "", e.className ?: "", e.eventType == RESUMED))
    }
    return out
}

/** The notifications that lead back to Karmify while you're in a payment app. */
object Reminder {
    /** Quiet, stays in the shade. */
    const val ID = 1
    /** Shows over the app in front for a moment. */
    const val POPUP_ID = 2

    fun quiet(ctx: Context, note: PayNote): Notification = builder(ctx, note.title, note.text, popUp = false).also { copyButtons(ctx, it, note) }.build()

    fun show(ctx: Context, note: PayNote) = manager(ctx).notify(ID, quiet(ctx, note))

    /** For what has to be typed in by hand: the ID and amount, one tap to copy. */
    fun popUpDetails(ctx: Context, note: PayNote) {
        if (note.amount == null) return
        val b = if (note.vpa == null) builder(ctx, "Enter ₹${note.amount} in the app", "This shop's QR can't be filled in with an amount.", popUp = true)
            else builder(ctx, "Pay ₹${note.amount} to ${note.vpa}", "UPI ID copied. Scan the QR again or paste it.", popUp = true)
        copyButtons(ctx, b, note)
        manager(ctx).notify(POPUP_ID, b.build())
    }

    fun popUpDone(ctx: Context, note: PayNote) =
        manager(ctx).notify(POPUP_ID, builder(ctx, note.title, note.text, popUp = true).build())

    fun popUpReturning(ctx: Context) {
        val stay = PendingIntent.getService(ctx, 1, Intent(ctx, ReturnWatch::class.java).setAction(ReturnWatch.STAY),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager(ctx).notify(POPUP_ID, builder(ctx, "Taking you back to Karmify", "Tap to go now", popUp = true)
            .addAction(0, "Stay here", stay).setDeleteIntent(stay).build())
    }

    fun clearPopUp(ctx: Context) = manager(ctx).cancel(POPUP_ID)

    fun clear(ctx: Context) {
        manager(ctx).cancel(ID)
        manager(ctx).cancel(POPUP_ID)
    }

    private fun manager(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)

    private fun builder(ctx: Context, title: String, text: String, popUp: Boolean): NotificationCompat.Builder {
        val channel = if (popUp) "payments_now" else "payments"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager(ctx).createNotificationChannel(NotificationChannel(channel,
                if (popUp) "While you're paying" else "Payments to confirm",
                if (popUp) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT
            ).apply { setSound(null, null) })
        }
        val back = PendingIntent.getActivity(ctx, 0, openKarmify(ctx),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return NotificationCompat.Builder(ctx, channel)
            .setSmallIcon(R.drawable.ic_note)
            .setColor(0xFF1D43C6.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(back)
            .setPriority(if (popUp) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            // Amounts and names stay off the lock screen and other devices.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setLocalOnly(true)
            .setAutoCancel(true)
    }

    private fun copyButtons(ctx: Context, b: NotificationCompat.Builder, note: PayNote) {
        for ((i, pair) in listOf("Copy UPI ID" to note.vpa, "Copy amount" to note.amount).withIndex()) {
            val (label, value) = pair
            if (value == null) continue
            b.addAction(0, label, PendingIntent.getBroadcast(ctx, 10 + i,
                Intent(ctx, CopyReceiver::class.java).putExtra("value", value),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
    }
}

/** Copies a payment detail from the notification's buttons. */
class CopyReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val value = intent.getStringExtra("value") ?: return
        ctx.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Karmify", value))
    }
}

/**
 * Brings Karmify back after you pay in a UPI app. Runs only while a payment
 * started here is open, for three minutes at most, and needs "Usage access",
 * which tells it which screen is open but nothing about what's on it. Nothing
 * it sees is stored or sent, and it never draws over the payment app.
 */
class ReturnWatch : Service() {
    private var worker: HandlerThread? = null
    private var note = PayNote("", "", null, null)
    @Volatile private var stay = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STAY) { // "Stay here", or swiped the notice away
            Reminder.clearPopUp(this)
            if (worker == null) stopSelf() else stay = true
            return START_NOT_STICKY
        }
        val payApp = intent?.getStringExtra(PAY_APP)
        note = PayNote.from(intent?.getBundleExtra(NOTE))
        if (payApp == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            ServiceCompat.startForeground(this, Reminder.ID, Reminder.quiet(this, note),
                if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE else 0)
        } catch (e: Exception) {
            Log.w(TAG, "can't watch: ${e.javaClass.simpleName}")
            Reminder.show(this, note)
            stopSelf()
            return START_NOT_STICKY
        }
        stay = false
        worker?.quit()
        val thread = HandlerThread("return-watch").also { it.start(); worker = it }
        val since = System.currentTimeMillis()
        // Typing a payment in by hand takes longer than a filled-in one.
        val rule = ReturnRule(payApp, packageName, intent.getLongExtra(SETTLE, 7000), since, if (note.vpa == null) 30_000 else 90_000)
        val handler = Handler(thread.looper)
        handler.postDelayed(Look(handler, rule, since), EVERY_MS)
        return START_NOT_STICKY
    }

    private inner class Look(private val handler: Handler, private val rule: ReturnRule, private val since: Long) : Runnable {
        private var noticed = false
        private var reminded = false
        private var cameAt = 0L

        override fun run() {
            val now = System.currentTimeMillis()
            // Read from the start every time: events can arrive late.
            val step = rule.step(screenEvents(this@ReturnWatch, since, now + 1000), now)
            when {
                step == ReturnRule.Step.ALREADY_BACK -> { finish(keep = false); return }
                stay -> { finish(keep = true); return }
                step == ReturnRule.Step.NOTICE && !noticed -> {
                    noticed = true
                    if (canComeForward(this@ReturnWatch)) Reminder.popUpReturning(this@ReturnWatch)
                }
                step == ReturnRule.Step.COME_BACK && cameAt == 0L -> {
                    if (!canComeForward(this@ReturnWatch)) { done(); return }
                    cameAt = now
                    comeForward()
                }
                // Android didn't allow it, or the payment app is still on top.
                step == ReturnRule.Step.COME_BACK && now - cameAt > 2500 -> { done(); return }
                step == ReturnRule.Step.REMIND && !reminded -> {
                    reminded = true
                    Reminder.popUpDone(this@ReturnWatch, note)
                }
                // The PIN was asked again: the notice no longer holds.
                step == ReturnRule.Step.WAIT && noticed && cameAt == 0L -> {
                    noticed = false
                    Reminder.clearPopUp(this@ReturnWatch)
                }
            }
            if (now - since > LIMIT_MS) {
                // Don't leave "Taking you back" standing when that won't happen.
                if (step == ReturnRule.Step.NOTICE || step == ReturnRule.Step.COME_BACK) done() else finish(keep = true)
                return
            }
            handler.postDelayed(this, EVERY_MS)
        }

        private fun done() {
            Reminder.popUpDone(this@ReturnWatch, note)
            finish(keep = false)
        }
    }

    /** Same as tapping Karmify's icon: shows it exactly as you left it. */
    private fun comeForward() {
        try {
            startActivity(openKarmify(this))
        } catch (e: Exception) {
            Log.w(TAG, "couldn't come forward: ${e.javaClass.simpleName}")
        }
    }

    private fun finish(keep: Boolean) {
        ServiceCompat.stopForeground(this,
            if (keep) ServiceCompat.STOP_FOREGROUND_DETACH else ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Android's own three-minute limit. The notification stays. */
    override fun onTimeout(startId: Int) = finish(keep = true)

    override fun onDestroy() {
        worker?.quit()
        worker = null
        super.onDestroy()
    }

    companion object {
        const val STAY = "app.karmify.STAY"
        private const val TAG = "Karmify"
        private const val EVERY_MS = 500L
        private const val LIMIT_MS = 170_000L
        private const val PAY_APP = "app"
        private const val NOTE = "note"
        private const val SETTLE = "settle"

        fun canSeeScreens(ctx: Context): Boolean {
            val ops = ctx.getSystemService(AppOpsManager::class.java)
            @Suppress("DEPRECATION")
            return ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), ctx.packageName) ==
                AppOpsManager.MODE_ALLOWED
        }

        /** Android 10+ only lets an app come forward with "Appear on top". */
        fun canComeForward(ctx: Context) =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Settings.canDrawOverlays(ctx)

        /** Call while Karmify is in front, right before opening [payApp]. */
        fun start(ctx: Context, payApp: String, note: PayNote, settleMs: Long) {
            // Not startForegroundService: that crashes if you're back (and it's
            // stopped) before it gets going. Plain start is fine from the front.
            ctx.startService(Intent(ctx, ReturnWatch::class.java)
                .putExtra(PAY_APP, payApp).putExtra(NOTE, note.toBundle()).putExtra(SETTLE, settleMs))
        }

        fun stop(ctx: Context) = ctx.stopService(Intent(ctx, ReturnWatch::class.java))
    }
}
