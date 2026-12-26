package app.karmify.karmify

import app.karmify.karmify.ReturnRule.Step
import org.junit.Assert.assertEquals
import org.junit.Test

class ReturnRuleTest {
    private val pay = "com.google.android.apps.nbu.paisa.user"
    private val me = "app.karmify.karmify"
    private val pin = ReturnRule.PIN_SCREEN
    private val rule = ReturnRule(pay, me, 7000)

    private fun open(at: Long, app: String, screen: String = "Main") = ScreenEvent(at, app, screen, true)
    private fun close(at: Long, app: String, screen: String = "Main") = ScreenEvent(at, app, screen, false)

    /** The order the phone really recorded for a payment in Google Pay. */
    private val paid = listOf(
        close(0, me), open(10, pay, "Share"), close(20, pay, "Share"), open(30, pay),
        close(4000, pay), open(4010, pay, pin), close(7000, pay, pin), open(7010, pay))

    @Test fun saysSoFirstAndThenComesBack() {
        assertEquals(Step.WAIT, rule.step(paid, 9_900))
        assertEquals(Step.NOTICE, rule.step(paid, 10_000))
        assertEquals(Step.NOTICE, rule.step(paid, 13_900))
        assertEquals(Step.COME_BACK, rule.step(paid, 14_000))
    }

    @Test fun waitsWhileThePinScreenIsOpen() = assertEquals(Step.WAIT, rule.step(paid.take(6), 60_000))

    @Test fun waitsLongerWhileThePaymentAppKeepsChangingScreens() {
        val slow = paid + listOf(close(13_000, pay), open(13_010, pay, "Result"))
        assertEquals(Step.NOTICE, rule.step(slow, 14_500))
        assertEquals(Step.COME_BACK, rule.step(slow, 15_600))
    }

    @Test fun aCallDuringThePinIsNotAFinishedPayment() {
        val call = paid.take(6) + listOf(close(6_500, pay, pin), open(6_510, "com.incallui"))
        assertEquals(Step.WAIT, rule.step(call, 60_000))
    }

    @Test fun onlyRemindsWhenNoPinWasAsked() {
        assertEquals(Step.WAIT, rule.step(paid.take(4), 29_000))
        assertEquals(Step.REMIND, rule.step(paid.take(4), 30_100))
    }

    @Test fun aWrongPinStartsTheWaitAgain() {
        val again = paid + listOf(close(9000, pay), open(9010, pay, pin))
        assertEquals(Step.WAIT, rule.step(again, 30_000))
        val done = again + listOf(close(20_000, pay, pin), open(20_010, pay))
        assertEquals(Step.WAIT, rule.step(done, 22_000))
        assertEquals(Step.COME_BACK, rule.step(done, 27_000))
    }

    @Test fun neverInterruptsAnotherApp() {
        val call = paid + listOf(close(8000, pay), open(8010, "com.incallui"))
        assertEquals(Step.REMIND, rule.step(call, 60_000))
        val after = call + listOf(close(61_000, "com.incallui"), open(61_010, pay))
        assertEquals(Step.NOTICE, rule.step(after, 61_500))
        assertEquals(Step.COME_BACK, rule.step(after, 63_600))
    }

    @Test fun waitsWhileThePhoneIsLocked() = assertEquals(Step.WAIT, rule.step(paid + close(8000, pay), 60_000))

    @Test fun stopsOnceYouAreBackYourself() =
        assertEquals(Step.ALREADY_BACK, rule.step(paid + listOf(close(8000, pay), open(8010, me)), 8500))

    @Test fun aPinScreenInAnotherAppDoesNotCount() {
        val other = listOf(close(0, me), open(10, pay), close(20, pay), open(30, "other.upi", pin), close(5000, "other.upi", pin), open(5010, pay))
        assertEquals(Step.WAIT, rule.step(other, 20_000))
    }
}
