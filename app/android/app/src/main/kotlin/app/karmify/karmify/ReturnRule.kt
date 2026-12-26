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
class ReturnRule(private val payApp: String, private val self: String, private val settleMs: Long) {
    enum class Step { WAIT, COME_BACK, ALREADY_BACK }

    /** [events] is everything since the payment was handed over, oldest first. */
    fun step(events: List<ScreenEvent>, now: Long): Step {
        var front: ScreenEvent? = null
        var sawPayApp = false
        var pinOpen = false
        var pinClosedAt = 0L
        for (e in events) {
            val pin = e.app == payApp && e.screen == PIN_SCREEN
            if (e.opened) {
                front = e
                if (e.app == payApp) sawPayApp = true
                // Asked again, for example after a wrong PIN: start over.
                if (pin) { pinOpen = true; pinClosedAt = 0 }
            } else {
                if (front?.app == e.app && front?.screen == e.screen) front = null
                if (pin && pinOpen) { pinOpen = false; pinClosedAt = e.at }
            }
        }
        return when {
            sawPayApp && front?.app == self -> Step.ALREADY_BACK
            pinClosedAt > 0 && front?.app == payApp && now - pinClosedAt >= settleMs -> Step.COME_BACK
            else -> Step.WAIT
        }
    }

    companion object {
        const val PIN_SCREEN = "org.npci.upi.security.pinactivitycomponent.GetCredential"
    }
}
