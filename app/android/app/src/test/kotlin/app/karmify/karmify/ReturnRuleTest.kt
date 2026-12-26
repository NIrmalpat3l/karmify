package app.karmify.karmify

import app.karmify.karmify.ReturnRule.Step
import org.junit.Assert.assertEquals
import org.junit.Test

class ReturnRuleTest {
    private val pay = "com.google.android.apps.nbu.paisa.user"
    private val me = "app.karmify.karmify"
    private val pin = ReturnRule.PIN_SCREEN
    private val rule = ReturnRule(pay, me, 5000)

    private fun open(at: Long, app: String, screen: String = "Main") = ScreenEvent(at, app, screen, true)
    private fun close(at: Long, app: String, screen: String = "Main") = ScreenEvent(at, app, screen, false)

    /** The order the phone really recorded for a payment in Google Pay. */
    private val paid = listOf(
        close(0, me), open(10, pay, "Share"), close(20, pay, "Share"), open(30, pay),
        close(4000, pay), open(4010, pay, pin), close(4020, pay),
        close(7000, pay, pin), open(7010, pay), close(7020, pay, pin))

    @Test fun comesBackFiveSecondsAfterThePinScreenCloses() {
        assertEquals(Step.WAIT, rule.step(paid, 11_900))
        assertEquals(Step.COME_BACK, rule.step(paid, 12_000))
    }

    @Test fun waitsWhileThePinScreenIsOpen() = assertEquals(Step.WAIT, rule.step(paid.take(7), 60_000))

    @Test fun waitsWhenThePinWasNeverAsked() = assertEquals(Step.WAIT, rule.step(paid.take(4), 60_000))

    @Test fun aWrongPinStartsTheWaitAgain() {
        val again = paid + listOf(close(9000, pay), open(9010, pay, pin))
        assertEquals(Step.WAIT, rule.step(again, 30_000))
        val done = again + listOf(close(20_000, pay, pin), open(20_010, pay))
        assertEquals(Step.WAIT, rule.step(done, 24_000))
        assertEquals(Step.COME_BACK, rule.step(done, 25_000))
    }

    @Test fun neverInterruptsAnotherApp() {
        val call = paid + listOf(close(8000, pay), open(8010, "com.incallui"))
        assertEquals(Step.WAIT, rule.step(call, 60_000))
        assertEquals(Step.COME_BACK, rule.step(call + listOf(close(61_000, "com.incallui"), open(61_010, pay)), 61_500))
    }

    @Test fun waitsWhileThePhoneIsLocked() = assertEquals(Step.WAIT, rule.step(paid + close(8000, pay), 60_000))

    @Test fun stopsOnceYouAreBackYourself() =
        assertEquals(Step.ALREADY_BACK, rule.step(paid + listOf(close(8000, pay), open(8010, me)), 8500))

    @Test fun aPinScreenInAnotherAppDoesNotCount() {
        val other = listOf(close(0, me), open(10, pay), close(20, pay), open(30, "other.upi", pin), close(5000, "other.upi", pin), open(5010, pay))
        assertEquals(Step.WAIT, rule.step(other, 60_000))
    }
}
