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

/**
 * Whether [events], since a payment was handed to [payApp], show that you
 * entered your UPI PIN for it: the PIN screen closed and the app itself went on
 * to its next screen, instead of asking again or dropping you straight back. A
 * call, the home screen or a locked phone closes the PIN screen too, but then
 * something else, or nothing, comes next. It says nothing about the bank's
 * answer: a payment can still fail after the PIN.
 *
 * Only looks up to your return to Karmify ([self]), so a later payment made in
 * the same app isn't mistaken for this one.
 */
fun pinEntered(events: List<ScreenEvent>, payApp: String, self: String, now: Long): Boolean {
    var inPayApp = false
    var openedAt = 0L
    var closedAt = 0L
    var next: String? = null // the app that opened first after the PIN screen
    var end = now
    for (e in events) {
        if (e.opened && e.app == self && inPayApp) { end = e.at; break }
        if (e.opened && e.app == payApp) inPayApp = true
        val pin = e.app == payApp && e.screen == ReturnRule.PIN_SCREEN
        when {
            pin && e.opened -> { openedAt = e.at; closedAt = 0; next = null }
            pin -> if (closedAt == 0L) closedAt = e.at
            e.opened && closedAt > 0 && next == null -> next = e.app
        }
    }
    // Too short to have typed a PIN, or left at once: backed out.
    return next == payApp && openedAt > 0 && closedAt - openedAt >= PIN_TYPING_MS && end - closedAt >= PIN_RESULT_MS
}

private const val PIN_TYPING_MS = 1000L
private const val PIN_RESULT_MS = 2500L
