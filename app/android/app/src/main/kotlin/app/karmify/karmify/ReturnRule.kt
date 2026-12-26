package app.karmify.karmify

/** One screen opening or closing, as Android's usage history reports it. */
data class ScreenEvent(val at: Long, val app: String, val screen: String, val opened: Boolean)

/**
 * Decides when to come back after a payment in [payApp]: once the UPI PIN
 * screen has been closed for [settleMs] and that app is still in front.
 *
 * Every UPI app shows NPCI's own PIN screen, so one rule covers them all.
 * Going home, taking a call or locking the phone only pauses the decision:
 * Karmify never interrupts another app.
 */
class ReturnRule(
    private val payApp: String,
    private val self: String,
    private val settleMs: Long,
    private val startedAt: Long = 0,
    private val noPinMs: Long = 30_000,
) {
    enum class Step {
        WAIT,
        /** About to come back: say so. */
        NOTICE,
        COME_BACK,
        /** Probably done, but not sure enough to switch apps: only remind. */
        REMIND,
        ALREADY_BACK
    }

    /** [events] is everything since the payment was handed over, oldest first. */
    fun step(events: List<ScreenEvent>, now: Long): Step {
        var front: ScreenEvent? = null
        var sawPayApp = false
        var pinSeen = false
        var pinClosedAt = 0L
        var movedOn = false // past the PIN, not just interrupted by a call
        var changedAt = startedAt
        for (e in events) {
            val pin = e.app == payApp && e.screen == PIN_SCREEN
            if (e.opened) {
                front = e
                if (e.app == payApp) sawPayApp = true
                // Asked again, for example after a wrong PIN: start over.
                if (pin) { pinSeen = true; pinClosedAt = 0; movedOn = false }
                else if (e.app == payApp && pinClosedAt > 0) movedOn = true
            } else {
                if (front?.app == e.app && front?.screen == e.screen) front = null
                if (pin) pinClosedAt = e.at
            }
            if (e.app == payApp) changedAt = e.at
        }
        if (sawPayApp && front?.app == self) return Step.ALREADY_BACK
        val f = front
        if (f?.app != payApp) {
            // They left the payment app. Don't pull them away from anything.
            val leftAfterPin = movedOn && f != null && now - pinClosedAt >= settleMs
            return if (leftAfterPin) Step.REMIND else Step.WAIT
        }
        if (f.screen == PIN_SCREEN) return Step.WAIT
        if (pinClosedAt > 0) {
            val since = now - pinClosedAt
            return when {
                // A screen that just changed means it's still working on it.
                since >= settleMs && now - changedAt >= QUIET_MS -> Step.COME_BACK
                since >= settleMs - NOTICE_MS -> Step.NOTICE
                else -> Step.WAIT
            }
        }
        // No PIN asked: UPI Lite, a fingerprint, or refused before the PIN.
        return if (!pinSeen && now - startedAt >= noPinMs) Step.REMIND else Step.WAIT
    }

    companion object {
        const val PIN_SCREEN = "org.npci.upi.security.pinactivitycomponent.GetCredential"
        const val QUIET_MS = 2500L
        const val NOTICE_MS = 4000L
    }
}
