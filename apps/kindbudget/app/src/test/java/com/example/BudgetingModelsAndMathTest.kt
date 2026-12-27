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
import com.example.ui.components.evaluateAmountExpressionCents
import com.example.ui.components.scaledAmountCents
import com.example.ui.components.suggestedRolloverCents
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
            targetAmountCents = testCents(1000.0),
            currentAmountCents = testCents(600.0),
            targetDateMillis = in28Days
        )
        assertEquals(0.6f, goal.progressFraction(), 0.001f)
        assertEquals(50L, goal.milestonePercent())
        assertEquals(28, goal.daysUntilTarget(now))

        // Remaining $400 across 28 days: 4 weekly paydays -> $100/wk; 2 biweekly paydays -> $200/payday
        assertEquals(10_000L, goal.suggestedPerPaydayCents(PaydayCadence.WEEKLY, now)!!)
        assertEquals(20_000L, goal.suggestedPerPaydayCents(PaydayCadence.BIWEEKLY, now)!!)
        // Monthly: 28/30.44 < 1 so clamped to 1 payday -> $400
        assertEquals(40_000L, goal.suggestedPerPaydayCents(PaydayCadence.MONTHLY, now)!!)

        // No target date -> null
        assertNull(goal.copy(targetDateMillis = 0L).suggestedPerPaydayCents(PaydayCadence.BIWEEKLY, now))
        assertNull(goal.copy(targetDateMillis = 0L).daysUntilTarget(now))

        // Already funded -> 0.0 per payday and clamped 1.0f progress
        val funded = goal.copy(currentAmountCents = testCents(1200.0))
        assertEquals(1.0f, funded.progressFraction(), 0.001f)
        assertEquals(100L, funded.milestonePercent())
        assertEquals(0L, funded.suggestedPerPaydayCents(PaydayCadence.WEEKLY, now)!!)

        // Past target date -> daysUntilTarget = 0, suggestedPerPaydayCents = full remaining
        val pastDue = goal.copy(targetDateMillis = now - TimeUnit.DAYS.toMillis(3))
        assertEquals(0, pastDue.daysUntilTarget(now))
        assertEquals(40_000L, pastDue.suggestedPerPaydayCents(PaydayCadence.WEEKLY, now)!!)

        // Zero target amount safe guard
        assertEquals(0f, goal.copy(targetAmountCents = testCents(0.0)).progressFraction(), 0.001f)
    }

    // ---- DebtItem paidFraction ----

    @Test
    fun debtItem_paidFractionHandlesEdgeCases() {
        assertEquals(0.25f, DebtItem(originalBalanceCents = testCents(1000.0), currentBalanceCents = testCents(750.0)).paidFraction(), 0.001f)
        assertEquals(1.0f, DebtItem(originalBalanceCents = testCents(500.0), currentBalanceCents = testCents(0.0)).paidFraction(), 0.001f)
        assertEquals(0.0f, DebtItem(originalBalanceCents = testCents(500.0), currentBalanceCents = testCents(600.0)).paidFraction(), 0.001f)
        assertEquals(0.0f, DebtItem(originalBalanceCents = testCents(0.0), currentBalanceCents = testCents(0.0)).paidFraction(), 0.001f)
    }

    // ---- SubscriptionReminder auto-resetting monthly bills vs free trials ----

    @Test
    fun subscriptionReminder_monthlyBillAutoResetsEachNewMonthWhileFreeTrialStaysHandled() {
        val monthlyBill = SubscriptionReminder(
            id = "bill1",
            name = "Internet",
            amountCents = testCents(65.0),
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
            amountCents = testCents(14.99),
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
        val goal = SavingsGoal(targetAmountCents = testCents(500.0), currentAmountCents = testCents(120.20))
        val milestone25 = SavingsMilestones.all.first { it.percent == 25 } // $125 target
        assertEquals(500L, SavingsMilestones.amountNeededCentsFor(goal, milestone25))

        // Already past milestone returns 0.0
        val milestone15 = SavingsMilestones.all.first { it.percent == 15 } // $75 target
        assertEquals(0L, SavingsMilestones.amountNeededCentsFor(goal, milestone15))

        // Affirmation lookup handles negative seeds safely
        assertTrue(SavingsMilestones.depositAffirmationFor(-7).isNotBlank())
        assertTrue(SavingsMilestones.depositAffirmationFor(0).isNotBlank())
    }

    // ---- BudgetLimitCues ----

    @Test
    fun budgetLimitCues_tierBoundariesAndPrioritySorting() {
        val groceries = BudgetCategory(id = "b1", name = "Groceries", monthlyLimitCents = testCents(400.0))
        val funBucket = BudgetCategory(id = "b2", name = "Fun", monthlyLimitCents = testCents(100.0))
        val transit = BudgetCategory(id = "b3", name = "Transit", monthlyLimitCents = testCents(200.0))
        val dining = BudgetCategory(id = "b4", name = "Dining", monthlyLimitCents = testCents(100.0))
        val zeroBucket = BudgetCategory(id = "b5", name = "Flex", monthlyLimitCents = testCents(0.0))

        // Below 75% or zero -> null
        assertNull(evaluateBudgetLimitCue(groceries, testCents(299.0)))
        assertNull(evaluateBudgetLimitCue(groceries, testCents(0.0)))
        assertNull(evaluateBudgetLimitCue(zeroBucket, testCents(50.0)))

        // 75% -> APPROACHING
        val approaching = evaluateBudgetLimitCue(groceries, testCents(300.0))
        assertNotNull(approaching)
        assertEquals(BudgetLimitTier.APPROACHING, approaching!!.tier)
        assertEquals(75, approaching.percent)
        assertEquals(10_000L, approaching.remainingCents)

        // 95% -> NEAR_CAP
        val nearCap = evaluateBudgetLimitCue(transit, testCents(190.0))
        assertNotNull(nearCap)
        assertEquals(BudgetLimitTier.NEAR_CAP, nearCap!!.tier)
        assertEquals(95, nearCap.percent)

        // 100% exactly -> still NEAR_CAP (not shifted yet)
        assertEquals(BudgetLimitTier.NEAR_CAP, evaluateBudgetLimitCue(transit, testCents(200.0))?.tier)

        // > 100% -> SHIFTED
        val shifted = evaluateBudgetLimitCue(funBucket, testCents(125.0))
        assertNotNull(shifted)
        assertEquals(BudgetLimitTier.SHIFTED, shifted!!.tier)
        assertEquals(-2_500L, shifted.remainingCents)
        assertTrue(shifted.gentleMessage.contains("zero guilt", ignoreCase = true))

        // Sorting order: SHIFTED -> NEAR_CAP -> APPROACHING (and higher ratio first within same tier)
        val spentMap = mapOf(
            "b1" to testCents(300.0), // 75% APPROACHING
            "b2" to testCents(125.0), // 125% SHIFTED
            "b3" to testCents(192.0), // 96% NEAR_CAP
            "b4" to testCents(88.0),  // 88% APPROACHING
            "b5" to testCents(40.0)   // ignored (limit 0)
        )
        val cues = computeBudgetLimitCues(listOf(groceries, funBucket, transit, dining, zeroBucket)) {
            spentMap[it.id] ?: 0L
        }
        assertEquals(listOf("b2", "b3", "b4", "b1"), cues.map { it.bucket.id })
    }

    // ---- AmountMathUtils ----

    @Test
    fun amountMathUtils_rolloverSuggestionNeverExceedsExactUnspentRoom() {
        assertEquals(2_500L, suggestedRolloverCents(5_000L))
        assertEquals(1_000L, suggestedRolloverCents(1_500L))
        assertEquals(499L, suggestedRolloverCents(499L))
        assertEquals(0L, suggestedRolloverCents(0L))
    }

    @Test
    fun amountMathUtils_quickHelpersScaleExactCents() {
        assertEquals(1_125L, scaledAmountCents(2_250L, 1L, 2L))
        assertEquals(51L, scaledAmountCents(101L, 1L, 2L))
        assertEquals(2_475L, scaledAmountCents(2_250L, 110L, 100L))
        assertEquals(2_588L, scaledAmountCents(2_250L, 115L, 100L))
        assertEquals(2_700L, scaledAmountCents(2_250L, 120L, 100L))
    }

    @Test
    fun amountMathUtils_evaluatesExpressionsPrecedenceAndEdgeCases() {
        assertEquals(1_675L, evaluateAmountExpressionCents("12.50 + 4.25")!!)
        assertEquals(2_250L, evaluateAmountExpressionCents("$45 / 2")!!)
        assertEquals(2_146L, evaluateAmountExpressionCents("18.99 * 1.13")!!)
        // Standard precedence: 10 + 5 * 2 = 20 (not 30)
        assertEquals(2_000L, evaluateAmountExpressionCents("10 + 5 * 2")!!)
        // Unicode operators, x/X, commas, spaces
        assertEquals(150_000L, evaluateAmountExpressionCents("$1,000 + 250 × 2")!!)
        assertEquals(1_500L, evaluateAmountExpressionCents("60 ÷ 4")!!)
        assertEquals(1_200L, evaluateAmountExpressionCents("4x3")!!)
        // Unary minus
        assertEquals(750L, evaluateAmountExpressionCents("-2.5 + 10")!!)
        // Plain number fast path
        assertNull(evaluateAmountExpressionCents("42.994"))

        // Invalid & divide-by-zero inputs return null
        assertNull(evaluateAmountExpressionCents(""))
        assertNull(evaluateAmountExpressionCents("   "))
        assertNull(evaluateAmountExpressionCents("10 / 0"))
        assertNull(evaluateAmountExpressionCents("12 +"))
        assertNull(evaluateAmountExpressionCents("12 ++ 4"))
        assertNull(evaluateAmountExpressionCents("abc + 5"))

        // isMathExpression detection
        assertTrue(isMathExpression("12 + 4"))
        assertTrue(isMathExpression("45÷2"))
        assertFalse(isMathExpression("12.50"))
        assertFalse(isMathExpression("-12.50")) // leading minus alone is not a binary math expression
        assertFalse(isMathExpression(""))

        assertEquals("= $16.75", formatExpressionPreview(1_675L))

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
        assertEquals("$1,234.56", formatCurrency(123_456L, showCents = true))
        assertEquals("$1,235", formatCurrency(123_456L, showCents = false))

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

        assertEquals("Flexible bucket", shameFreeBudgetStatus(remainingCents = 0L, limitCents = 0L))
        assertTrue(shameFreeBudgetStatus(remainingCents = 4_500L, limitCents = 10_000L).contains("$45.00 left"))
        assertTrue(shameFreeBudgetStatus(remainingCents = -1_500L, limitCents = 10_000L).contains("Shifted by $15.00"))
    }

    // ---- Debt Payoff Simulator ----

    @Test
    fun simulateDebtPayoff_extraPaymentsAndAvalancheVsSnowballMath() {
        // Empty or all paid off returns 0 months, 0 interest
        val paidOnly = listOf(DebtItem(id = "d0", currentBalanceCents = testCents(500.0), paidOff = true))
        val emptyResult = simulateDebtPayoff(paidOnly, DebtStrategy.SNOWBALL, 10_000L)
        assertEquals(0, emptyResult.months)
        assertEquals(0L, emptyResult.totalInterestCents)
        assertFalse(emptyResult.hitCap)

        // Two debts: smaller balance with low APR vs larger balance with high APR
        val debts = listOf(
            DebtItem(id = "small", name = "Store Card", currentBalanceCents = testCents(800.0), aprBasisPoints = testBasisPoints(8.0), minimumPaymentCents = testCents(40.0)),
            DebtItem(id = "big", name = "High APR Card", currentBalanceCents = testCents(3000.0), aprBasisPoints = testBasisPoints(24.0), minimumPaymentCents = testCents(80.0))
        )

        val baselineSnowball = simulateDebtPayoff(debts, DebtStrategy.SNOWBALL, 0L)
        val boostedSnowball = simulateDebtPayoff(debts, DebtStrategy.SNOWBALL, 15_000L)
        val boostedAvalanche = simulateDebtPayoff(debts, DebtStrategy.AVALANCHE, 15_000L)

        assertFalse(baselineSnowball.hitCap)
        assertTrue("Extra payment should finish sooner", boostedSnowball.months < baselineSnowball.months)
        assertTrue("Extra payment should save interest", boostedSnowball.totalInterestCents < baselineSnowball.totalInterestCents)
        assertTrue(
            "Avalanche should pay less total interest than Snowball when higher-APR balance is larger",
            boostedAvalanche.totalInterestCents < boostedSnowball.totalInterestCents
        )

        // Underwater debt whose minimum payment is less than monthly interest hits the 360-month cap
        val underwater = listOf(
            DebtItem(id = "u1", currentBalanceCents = testCents(100_000.0), aprBasisPoints = testBasisPoints(30.0), minimumPaymentCents = testCents(100.0))
        )
        val capResult = simulateDebtPayoff(underwater, DebtStrategy.AVALANCHE, 0L)
        assertTrue(capResult.hitCap)
        assertEquals(360, capResult.months)
    }
}
