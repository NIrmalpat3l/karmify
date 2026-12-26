package app.karmify.karmify

import android.app.AppOpsManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Process
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/** The "Paid ₹300 to Shop?" notification that leads back to Karmify. */
object Reminder {
    const val ID = 1

    /** [popUp] shows it over the app in front instead of only in the shade. */
    fun build(ctx: Context, title: String, text: String, popUp: Boolean = false): Notification {
        val channel = if (popUp) "payments_now" else "payments"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ctx.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channel,
                    if (popUp) "Payment finished" else "Payments to confirm",
                    if (popUp) NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT
                ).apply { setSound(null, null) })
        }
        val back = PendingIntent.getActivity(ctx, 0,
            Intent(ctx, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return NotificationCompat.Builder(ctx, channel)
            .setSmallIcon(R.drawable.ic_note)
            .setColor(0xFFD4FF3A.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(back)
            .setPriority(if (popUp) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .build()
    }

    fun show(ctx: Context, title: String, text: String, popUp: Boolean = false) =
        ctx.getSystemService(NotificationManager::class.java).notify(ID, build(ctx, title, text, popUp))
}

/**
 * Brings Karmify back after you pay in a UPI app. Runs only while a payment
 * started here is open, for three minutes at most, and needs "Usage access",
 * which tells it which screen is open but nothing about what's on it. Nothing
 * it sees is stored or sent, and it never draws over the payment app.
 */
class ReturnWatch : Service() {
    private var worker: HandlerThread? = null
    private lateinit var handler: Handler
    private var title = ""
    private var text = ""

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val payApp = intent?.getStringExtra(PAY_APP)
        title = intent?.getStringExtra(TITLE) ?: ""
        text = intent?.getStringExtra(TEXT) ?: ""
        if (payApp == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            ServiceCompat.startForeground(this, Reminder.ID, Reminder.build(this, title, text),
                if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE else 0)
        } catch (e: Exception) {
            Log.w(TAG, "can't watch: ${e.javaClass.simpleName}")
            Reminder.show(this, title, text)
            stopSelf()
            return START_NOT_STICKY
        }
        worker?.quit()
        worker = HandlerThread("return-watch").also { it.start(); handler = Handler(it.looper) }
        val rule = ReturnRule(payApp, packageName, intent.getLongExtra(SETTLE, 5000))
        val since = System.currentTimeMillis()
        handler.postDelayed(Look(rule, since), EVERY_MS)
        return START_NOT_STICKY
    }

    private inner class Look(private val rule: ReturnRule, private val since: Long) : Runnable {
        private var askedAt = 0L

        override fun run() {
            val now = System.currentTimeMillis()
            // Read from the start every time: events can arrive late.
            when (rule.step(events(since, now), now)) {
                ReturnRule.Step.ALREADY_BACK -> { finish(null); return }
                ReturnRule.Step.COME_BACK -> {
                    if (askedAt == 0L) {
                        askedAt = now
                        Log.i(TAG, "PIN screen closed, coming back")
                        if (!canComeForward(this@ReturnWatch)) { popUp(); return }
                        comeForward()
                    } else if (now - askedAt > 2500) { // Android didn't allow it
                        Log.i(TAG, "couldn't come forward, showing a notification")
                        popUp()
                        return
                    }
                }
                ReturnRule.Step.WAIT -> {}
            }
            if (now - since > LIMIT_MS) { finish(keep = true); return }
            handler.postDelayed(this, EVERY_MS)
        }

        private fun popUp() = finish(Reminder.build(this@ReturnWatch, title, text, popUp = true))
    }

    /** Same as tapping Karmify's icon: shows it exactly as you left it. */
    private fun comeForward() {
        try {
            startActivity(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .setClass(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            Log.w(TAG, "couldn't come forward: ${e.javaClass.simpleName}")
        }
    }

    private fun events(from: Long, to: Long): List<ScreenEvent> {
        val out = ArrayList<ScreenEvent>()
        val all = try {
            getSystemService(UsageStatsManager::class.java).queryEvents(from, to)
        } catch (e: Exception) { null } ?: return out
        val e = UsageEvents.Event()
        while (all.hasNextEvent()) {
            all.getNextEvent(e)
            val opened = when (e.eventType) {
                RESUMED -> true
                PAUSED, STOPPED -> false
                else -> continue
            }
            out.add(ScreenEvent(e.timeStamp, e.packageName ?: "", e.className ?: "", opened))
        }
        return out
    }

    private fun finish(replacement: Notification?) = finish(keep = false, replacement = replacement)

    private fun finish(keep: Boolean, replacement: Notification? = null) {
        ServiceCompat.stopForeground(this,
            if (keep) ServiceCompat.STOP_FOREGROUND_DETACH else ServiceCompat.STOP_FOREGROUND_REMOVE)
        if (replacement != null) getSystemService(NotificationManager::class.java).notify(Reminder.ID, replacement)
        stopSelf()
    }

    /** Android's own three-minute limit. The notification stays. */
    override fun onTimeout(startId: Int) = finish(keep = true)

    override fun onDestroy() {
        worker?.quit()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "Karmify"
        private const val EVERY_MS = 500L
        private const val LIMIT_MS = 170_000L
        private const val RESUMED = 1 // UsageEvents.Event.ACTIVITY_RESUMED
        private const val PAUSED = 2
        private const val STOPPED = 23
        private const val PAY_APP = "app"
        private const val TITLE = "title"
        private const val TEXT = "text"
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
        fun start(ctx: Context, payApp: String, title: String, text: String, settleMs: Long) {
            // Not startForegroundService: that crashes if you're back (and it's
            // stopped) before it gets going. Plain start is fine from the front.
            ctx.startService(Intent(ctx, ReturnWatch::class.java)
                .putExtra(PAY_APP, payApp).putExtra(TITLE, title).putExtra(TEXT, text).putExtra(SETTLE, settleMs))
        }

        fun stop(ctx: Context) = ctx.stopService(Intent(ctx, ReturnWatch::class.java))
    }
}
