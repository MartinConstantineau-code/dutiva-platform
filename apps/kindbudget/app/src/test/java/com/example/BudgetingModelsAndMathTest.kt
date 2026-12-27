package com.example

import com.example.data.BudgetCategory
import com.example.data.CalmPalette
import com.example.data.CoachActionType
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.ImpulseStatus
import com.example.data.MoodTag
import com.example.data.PaydayCadence
import com.example.data.RewardAnimation
import com.example.data.SavingsGoal
import com.example.data.SavingsMilestones
import com.example.data.SubscriptionReminder
import com.example.data.ThemeMode
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.data.currentCalendarMonthKey
import com.example.ui.components.BudgetLimitTier
import com.example.ui.components.computeBudgetLimitCues
import com.example.ui.components.evaluateAmountExpression
import com.example.ui.components.evaluateBudgetLimitCue
import com.example.ui.components.formatCountdown
import com.example.ui.components.formatCurrency
import com.example.ui.components.formatExpressionPreview
import com.example.ui.components.isMathExpression
import com.example.ui.components.ordinalDay
import com.example.ui.components.shameFreeBudgetStatus
import com.example.ui.components.simulateDebtPayoff
import com.example.ui.components.utcPickerMillisToLocalNoon
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.TimeUnit

class BudgetingModelsAndMathTest {

    // ---- Enum parsing & safe fallbacks ----

    @Test
    fun enumFromRaw_parsesKnownValuesAndFallsBackSafely() {
        assertEquals(MoodTag.TREAT, MoodTag.fromRaw("TREAT"))
        assertEquals(MoodTag.PLANNED, MoodTag.fromRaw("UNKNOWN_MOOD"))

        assertEquals(ImpulseStatus.RESISTED, ImpulseStatus.fromRaw("RESISTED"))
        assertEquals(ImpulseStatus.COOLING, ImpulseStatus.fromRaw("BAD"))

        assertEquals(CalmPalette.MIST, CalmPalette.fromRaw("MIST"))
        assertEquals(CalmPalette.LAVENDER, CalmPalette.fromRaw("LAVENDER"))
        assertEquals(CalmPalette.TERRACOTTA, CalmPalette.fromRaw("TERRACOTTA"))
        assertEquals(CalmPalette.FOREST, CalmPalette.fromRaw("FOREST"))
        assertEquals(CalmPalette.SAGE, CalmPalette.fromRaw(""))
        assertEquals(6, CalmPalette.entries.size)

        assertEquals(ThemeMode.DARK, ThemeMode.fromRaw("DARK"))
        assertEquals(ThemeMode.SYSTEM, ThemeMode.fromRaw("NEON"))

        assertEquals(TransactionEntryType.REFUND, TransactionEntryType.fromRaw("REFUND"))
        assertEquals(TransactionEntryType.INCOME, TransactionEntryType.fromRaw("INCOME"))
        assertEquals(TransactionEntryType.EXPENSE, TransactionEntryType.fromRaw("INVALID"))

        assertEquals(PaydayCadence.BIWEEKLY, PaydayCadence.fromRaw("BIWEEKLY"))
        assertEquals(PaydayCadence.MONTHLY, PaydayCadence.fromRaw("DAILY"))

        assertEquals(RewardAnimation.FIREFLY_GLOW, RewardAnimation.fromRaw("FIREFLY_GLOW"))
        assertEquals(RewardAnimation.STARBURST, RewardAnimation.fromRaw("UNKNOWN"))

        assertEquals(CoachActionType.IMPULSE_PAUSE, CoachActionType.fromRaw("impulse_pause"))
        assertNull(CoachActionType.fromRaw("NOT_AN_ACTION"))
        assertNull(CoachActionType.fromRaw(null))
    }

    // ---- UserProfile progression & accessibility helpers ----

    @Test
    fun userProfile_levelTitlesThresholdsAndTextScale() {
        assertEquals("Gentle Seedling", UserProfile(totalTokensEarned = 0L).levelTitle())
        assertEquals(50L, UserProfile(totalTokensEarned = 49L).nextLevelThreshold())

        assertEquals("Growing Sprout", UserProfile(totalTokensEarned = 50L).levelTitle())
        assertEquals(120L, UserProfile(totalTokensEarned = 50L).nextLevelThreshold())

        assertEquals("Steady Oak", UserProfile(totalTokensEarned = 120L).levelTitle())
        assertEquals(250L, UserProfile(totalTokensEarned = 249L).nextLevelThreshold())

        assertEquals("Calm Sage", UserProfile(totalTokensEarned = 250L).levelTitle())
        assertEquals(500L, UserProfile(totalTokensEarned = 499L).nextLevelThreshold())

        assertEquals("Golden Canopy", UserProfile(totalTokensEarned = 500L).levelTitle())
        assertEquals(1000L, UserProfile(totalTokensEarned = 999L).nextLevelThreshold())

        assertEquals(1.0f, UserProfile(textScaleLevel = 0L).textScaleMultiplier(), 0.001f)
        assertEquals(1.10f, UserProfile(textScaleLevel = 1L).textScaleMultiplier(), 0.001f)
        assertEquals(1.22f, UserProfile(textScaleLevel = 2L).textScaleMultiplier(), 0.001f)
        assertEquals(1.0f, UserProfile(textScaleLevel = 99L).textScaleMultiplier(), 0.001f)
    }

    // ---- SavingsGoal progress, target dates & payday pacing ----

    @Test
    fun savingsGoal_progressMilestonesAndPerPaydayPacing() {
        val now = 1_700_000_000_000L
        val in28Days = now + TimeUnit.DAYS.toMillis(28)

        val goal = SavingsGoal(
            id = "g1",
            name = "Emergency Cushion",
            targetAmount = 1000.0,
            currentAmount = 600.0,
            targetDateMillis = in28Days
        )
        assertEquals(0.6f, goal.progressFraction(), 0.001f)
        assertEquals(50L, goal.milestonePercent())
        assertEquals(28, goal.daysUntilTarget(now))

        // Remaining $400 across 28 days: 4 weekly paydays -> $100/wk; 2 biweekly paydays -> $200/payday
        assertEquals(100.0, goal.suggestedPerPayday(PaydayCadence.WEEKLY, now)!!, 0.01)
        assertEquals(200.0, goal.suggestedPerPayday(PaydayCadence.BIWEEKLY, now)!!, 0.01)
        // Monthly: 28/30.44 < 1 so clamped to 1 payday -> $400
        assertEquals(400.0, goal.suggestedPerPayday(PaydayCadence.MONTHLY, now)!!, 0.01)

        // No target date -> null
        assertNull(goal.copy(targetDateMillis = 0L).suggestedPerPayday(PaydayCadence.BIWEEKLY, now))
        assertNull(goal.copy(targetDateMillis = 0L).daysUntilTarget(now))

        // Already funded -> 0.0 per payday and clamped 1.0f progress
        val funded = goal.copy(currentAmount = 1200.0)
        assertEquals(1.0f, funded.progressFraction(), 0.001f)
        assertEquals(100L, funded.milestonePercent())
        assertEquals(0.0, funded.suggestedPerPayday(PaydayCadence.WEEKLY, now)!!, 0.001)

        // Past target date -> daysUntilTarget = 0, suggestedPerPayday = full remaining
        val pastDue = goal.copy(targetDateMillis = now - TimeUnit.DAYS.toMillis(3))
        assertEquals(0, pastDue.daysUntilTarget(now))
        assertEquals(400.0, pastDue.suggestedPerPayday(PaydayCadence.WEEKLY, now)!!, 0.01)

        // Zero target amount safe guard
        assertEquals(0f, goal.copy(targetAmount = 0.0).progressFraction(), 0.001f)
    }

    // ---- DebtItem paidFraction ----

    @Test
    fun debtItem_paidFractionHandlesEdgeCases() {
        assertEquals(0.25f, DebtItem(originalBalance = 1000.0, currentBalance = 750.0).paidFraction(), 0.001f)
        assertEquals(1.0f, DebtItem(originalBalance = 500.0, currentBalance = 0.0).paidFraction(), 0.001f)
        assertEquals(0.0f, DebtItem(originalBalance = 500.0, currentBalance = 600.0).paidFraction(), 0.001f)
        assertEquals(0.0f, DebtItem(originalBalance = 0.0, currentBalance = 0.0).paidFraction(), 0.001f)
    }

    // ---- SubscriptionReminder auto-resetting monthly bills vs free trials ----

    @Test
    fun subscriptionReminder_monthlyBillAutoResetsEachNewMonthWhileFreeTrialStaysHandled() {
        val monthlyBill = SubscriptionReminder(
            id = "bill1",
            name = "Internet",
            amount = 65.0,
            isFreeTrial = false,
            handled = true,
            lastHandledMonthKey = "2026-11"
        )
        assertTrue(monthlyBill.isHandledForMonth("2026-11"))
        assertFalse(monthlyBill.isHandledForMonth("2026-12"))

        // Legacy bill without lastHandledMonthKey falls back to boolean handled
        val legacyBill = monthlyBill.copy(lastHandledMonthKey = "")
        assertTrue(legacyBill.isHandledForMonth("2026-12"))

        // Free trial stays permanently handled once dismissed/cancelled
        val freeTrial = SubscriptionReminder(
            id = "trial1",
            name = "Streaming Trial",
            amount = 14.99,
            isFreeTrial = true,
            handled = true,
            lastHandledMonthKey = "2026-11"
        )
        assertTrue(freeTrial.isHandledForMonth("2026-12"))
        assertFalse(freeTrial.copy(handled = false).isHandledForMonth("2026-12"))

        // currentCalendarMonthKey formats YYYY-MM cleanly
        val cal = Calendar.getInstance().apply {
            set(2026, Calendar.MARCH, 5, 12, 0, 0)
        }
        assertEquals("2026-03", currentCalendarMonthKey(cal.timeInMillis))
    }

    // ---- SavingsMilestones ----

    @Test
    fun savingsMilestones_progressionNewlyCrossedAndAmountNeeded() {
        assertNull(SavingsMilestones.highestReached(0.04f))
        assertEquals(5, SavingsMilestones.nextUpcoming(0.04f)?.percent)
        assertEquals(0, SavingsMilestones.reachedCount(0.04f))

        assertEquals(25, SavingsMilestones.highestReached(0.39f)?.percent)
        assertEquals(40, SavingsMilestones.nextUpcoming(0.39f)?.percent)
        assertEquals(3, SavingsMilestones.reachedCount(0.39f))

        assertEquals(100, SavingsMilestones.highestReached(1.0f)?.percent)
        assertNull(SavingsMilestones.nextUpcoming(1.0f))
        assertEquals(SavingsMilestones.all.size, SavingsMilestones.reachedCount(1.0f))

        // Crossing multiple milestones in one big deposit returns the highest newly crossed one
        val bigJump = SavingsMilestones.newlyCrossed(previousFraction = 0.10f, newFraction = 0.55f)
        assertNotNull(bigJump)
        assertEquals(50, bigJump?.percent)
        assertTrue(bigJump!!.isMajor)

        // Staying inside the same bucket or going backwards returns null
        assertNull(SavingsMilestones.newlyCrossed(0.16f, 0.24f))
        assertNull(SavingsMilestones.newlyCrossed(0.50f, 0.40f))

        // Amount needed rounds up cleanly to whole dollars
        val goal = SavingsGoal(targetAmount = 500.0, currentAmount = 120.20)
        val milestone25 = SavingsMilestones.all.first { it.percent == 25 } // $125 target
        assertEquals(5.0, SavingsMilestones.amountNeededFor(goal, milestone25), 0.001)

        // Already past milestone returns 0.0
        val milestone15 = SavingsMilestones.all.first { it.percent == 15 } // $75 target
        assertEquals(0.0, SavingsMilestones.amountNeededFor(goal, milestone15), 0.001)

        // Affirmation lookup handles negative seeds safely
        assertTrue(SavingsMilestones.depositAffirmationFor(-7).isNotBlank())
        assertTrue(SavingsMilestones.depositAffirmationFor(0).isNotBlank())
    }

    // ---- BudgetLimitCues ----

    @Test
    fun budgetLimitCues_tierBoundariesAndPrioritySorting() {
        val groceries = BudgetCategory(id = "b1", name = "Groceries", monthlyLimit = 400.0)
        val funBucket = BudgetCategory(id = "b2", name = "Fun", monthlyLimit = 100.0)
        val transit = BudgetCategory(id = "b3", name = "Transit", monthlyLimit = 200.0)
        val dining = BudgetCategory(id = "b4", name = "Dining", monthlyLimit = 100.0)
        val zeroBucket = BudgetCategory(id = "b5", name = "Flex", monthlyLimit = 0.0)

        // Below 75% or zero -> null
        assertNull(evaluateBudgetLimitCue(groceries, 299.0))
        assertNull(evaluateBudgetLimitCue(groceries, 0.0))
        assertNull(evaluateBudgetLimitCue(zeroBucket, 50.0))

        // 75% -> APPROACHING
        val approaching = evaluateBudgetLimitCue(groceries, 300.0)
        assertNotNull(approaching)
        assertEquals(BudgetLimitTier.APPROACHING, approaching!!.tier)
        assertEquals(75, approaching.percent)
        assertEquals(100.0, approaching.remaining, 0.01)

        // 95% -> NEAR_CAP
        val nearCap = evaluateBudgetLimitCue(transit, 190.0)
        assertNotNull(nearCap)
        assertEquals(BudgetLimitTier.NEAR_CAP, nearCap!!.tier)
        assertEquals(95, nearCap.percent)

        // 100% exactly -> still NEAR_CAP (not shifted yet)
        assertEquals(BudgetLimitTier.NEAR_CAP, evaluateBudgetLimitCue(transit, 200.0)?.tier)

        // > 100% -> SHIFTED
        val shifted = evaluateBudgetLimitCue(funBucket, 125.0)
        assertNotNull(shifted)
        assertEquals(BudgetLimitTier.SHIFTED, shifted!!.tier)
        assertEquals(-25.0, shifted.remaining, 0.01)
        assertTrue(shifted.gentleMessage.contains("zero guilt", ignoreCase = true))

        // Sorting order: SHIFTED -> NEAR_CAP -> APPROACHING (and higher ratio first within same tier)
        val spentMap = mapOf(
            "b1" to 300.0, // 75% APPROACHING
            "b2" to 125.0, // 125% SHIFTED
            "b3" to 192.0, // 96% NEAR_CAP
            "b4" to 88.0,  // 88% APPROACHING
            "b5" to 40.0   // ignored (limit 0)
        )
        val cues = computeBudgetLimitCues(listOf(groceries, funBucket, transit, dining, zeroBucket)) {
            spentMap[it.id] ?: 0.0
        }
        assertEquals(listOf("b2", "b3", "b4", "b1"), cues.map { it.bucket.id })
    }

    // ---- AmountMathUtils ----

    @Test
    fun amountMathUtils_evaluatesExpressionsPrecedenceAndEdgeCases() {
        assertEquals(16.75, evaluateAmountExpression("12.50 + 4.25")!!, 0.001)
        assertEquals(22.50, evaluateAmountExpression("$45 / 2")!!, 0.001)
        assertEquals(21.46, evaluateAmountExpression("18.99 * 1.13")!!, 0.001)
        // Standard precedence: 10 + 5 * 2 = 20 (not 30)
        assertEquals(20.0, evaluateAmountExpression("10 + 5 * 2")!!, 0.001)
        // Unicode operators, x/X, commas, spaces
        assertEquals(1500.0, evaluateAmountExpression("$1,000 + 250 × 2")!!, 0.001)
        assertEquals(15.0, evaluateAmountExpression("60 ÷ 4")!!, 0.001)
        assertEquals(12.0, evaluateAmountExpression("4x3")!!, 0.001)
        // Unary minus
        assertEquals(7.5, evaluateAmountExpression("-2.5 + 10")!!, 0.001)
        // Plain number fast path
        assertEquals(42.99, evaluateAmountExpression("42.994")!!, 0.001)

        // Invalid & divide-by-zero inputs return null
        assertNull(evaluateAmountExpression(""))
        assertNull(evaluateAmountExpression("   "))
        assertNull(evaluateAmountExpression("10 / 0"))
        assertNull(evaluateAmountExpression("12 +"))
        assertNull(evaluateAmountExpression("12 ++ 4"))
        assertNull(evaluateAmountExpression("abc + 5"))

        // isMathExpression detection
        assertTrue(isMathExpression("12 + 4"))
        assertTrue(isMathExpression("45÷2"))
        assertFalse(isMathExpression("12.50"))
        assertFalse(isMathExpression("-12.50")) // leading minus alone is not a binary math expression
        assertFalse(isMathExpression(""))

        assertEquals("= $16.75", formatExpressionPreview(16.75))

        // UTC DatePicker midnight -> local noon on the exact same calendar date
        val utcCal = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            set(2026, Calendar.JULY, 4, 0, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val localNoon = utcPickerMillisToLocalNoon(utcCal.timeInMillis)
        val checkCal = Calendar.getInstance().apply { timeInMillis = localNoon }
        assertEquals(2026, checkCal.get(Calendar.YEAR))
        assertEquals(Calendar.JULY, checkCal.get(Calendar.MONTH))
        assertEquals(4, checkCal.get(Calendar.DAY_OF_MONTH))
        assertEquals(12, checkCal.get(Calendar.HOUR_OF_DAY))
    }

    // ---- FormatUtils helpers ----

    @Test
    fun formatUtils_currencyCountdownOrdinalsAndShameFreeStatus() {
        assertEquals("$1,234.56", formatCurrency(1234.56, showCents = true))
        assertEquals("$1,235", formatCurrency(1234.56, showCents = false))

        assertEquals("Ready to decide", formatCountdown(0L))
        assertEquals("Ready to decide", formatCountdown(-5000L))
        assertEquals("02h 05m 09s", formatCountdown((2 * 3600 + 5 * 60 + 9) * 1000L))
        assertEquals("2d 3h 15m", formatCountdown((51 * 3600 + 15 * 60) * 1000L))

        assertEquals("1st", ordinalDay(1))
        assertEquals("2nd", ordinalDay(2))
        assertEquals("3rd", ordinalDay(3))
        assertEquals("4th", ordinalDay(4))
        assertEquals("11th", ordinalDay(11))
        assertEquals("12th", ordinalDay(12))
        assertEquals("13th", ordinalDay(13))
        assertEquals("21st", ordinalDay(21))
        assertEquals("22nd", ordinalDay(22))
        assertEquals("23rd", ordinalDay(23))
        assertEquals("31st", ordinalDay(31))

        assertEquals("Flexible bucket", shameFreeBudgetStatus(remaining = 0.0, limit = 0.0))
        assertTrue(shameFreeBudgetStatus(remaining = 45.0, limit = 100.0).contains("$45.00 left"))
        assertTrue(shameFreeBudgetStatus(remaining = -15.0, limit = 100.0).contains("Shifted by $15.00"))
    }

    // ---- Debt Payoff Simulator ----

    @Test
    fun simulateDebtPayoff_extraPaymentsAndAvalancheVsSnowballMath() {
        // Empty or all paid off returns 0 months, 0 interest
        val paidOnly = listOf(DebtItem(id = "d0", currentBalance = 500.0, paidOff = true))
        val emptyResult = simulateDebtPayoff(paidOnly, DebtStrategy.SNOWBALL, 100.0)
        assertEquals(0, emptyResult.months)
        assertEquals(0.0, emptyResult.totalInterest, 0.001)
        assertFalse(emptyResult.hitCap)

        // Two debts: smaller balance with low APR vs larger balance with high APR
        val debts = listOf(
            DebtItem(id = "small", name = "Store Card", currentBalance = 800.0, aprPercent = 8.0, minimumPayment = 40.0),
            DebtItem(id = "big", name = "High APR Card", currentBalance = 3000.0, aprPercent = 24.0, minimumPayment = 80.0)
        )

        val baselineSnowball = simulateDebtPayoff(debts, DebtStrategy.SNOWBALL, 0.0)
        val boostedSnowball = simulateDebtPayoff(debts, DebtStrategy.SNOWBALL, 150.0)
        val boostedAvalanche = simulateDebtPayoff(debts, DebtStrategy.AVALANCHE, 150.0)

        assertFalse(baselineSnowball.hitCap)
        assertTrue("Extra payment should finish sooner", boostedSnowball.months < baselineSnowball.months)
        assertTrue("Extra payment should save interest", boostedSnowball.totalInterest < baselineSnowball.totalInterest)
        assertTrue(
            "Avalanche should pay less total interest than Snowball when higher-APR balance is larger",
            boostedAvalanche.totalInterest < boostedSnowball.totalInterest
        )

        // Underwater debt whose minimum payment is less than monthly interest hits the 360-month cap
        val underwater = listOf(
            DebtItem(id = "u1", currentBalance = 100_000.0, aprPercent = 30.0, minimumPayment = 100.0)
        )
        val capResult = simulateDebtPayoff(underwater, DebtStrategy.AVALANCHE, 0.0)
        assertTrue(capResult.hitCap)
        assertEquals(360, capResult.months)
    }
}
