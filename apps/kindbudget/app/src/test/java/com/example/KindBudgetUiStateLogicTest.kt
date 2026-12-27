package com.example

import com.example.ai.AdhdPatternKind
import com.example.data.BudgetCategory
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.ImpulseItem
import com.example.data.ImpulseStatus
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.data.currentCalendarMonthKey
import com.example.ui.CoachActionExecutionGuard
import com.example.ui.KindBudgetUiState
import com.example.ui.components.BudgetLimitTier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.concurrent.TimeUnit

class KindBudgetUiStateLogicTest {

    private fun baseReadyState(
        profile: UserProfile = UserProfile(monthlyIncomeCents = testCents(3000.0), reserveBillsInSafeToSpend = true),
        budgets: List<BudgetCategory> = emptyList(),
        transactions: List<SpendTransaction> = emptyList(),
        savingsGoals: List<SavingsGoal> = emptyList(),
        debts: List<DebtItem> = emptyList(),
        impulseItems: List<ImpulseItem> = emptyList(),
        reminders: List<SubscriptionReminder> = emptyList(),
        debtStrategy: DebtStrategy = DebtStrategy.SNOWBALL,
        asOfMillis: Long = System.currentTimeMillis()
    ) = KindBudgetUiState.Ready(
        profile = profile,
        budgets = budgets,
        transactions = transactions,
        savingsGoals = savingsGoals,
        debts = debts,
        impulseItems = impulseItems,
        reminders = reminders,
        debtStrategy = debtStrategy,
        asOfMillis = asOfMillis
    )

    @Test
    fun cashflow_expensesRefundsIncomePreTaxAndUpcomingBillsCalculateAccurately() {
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance()
        val todayDom = cal.get(Calendar.DAY_OF_MONTH).toLong()
        val monthKey = currentCalendarMonthKey(now)

        val groceries = BudgetCategory(id = "b_groc", name = "Groceries", monthlyLimitCents = testCents(500.0))
        val dining = BudgetCategory(id = "b_dine", name = "Dining", monthlyLimitCents = testCents(300.0))

        val txs = listOf(
            // Groceries expense $200 + refund $40 -> net $160
            SpendTransaction(
                id = "t1", title = "Trader Joe's", amountCents = testCents(200.0),
                categoryId = "b_groc", categoryName = "Groceries",
                entryType = TransactionEntryType.EXPENSE.name,
                occurredAtMillis = now
            ),
            SpendTransaction(
                id = "t2", title = "Returned Coffee Beans", amountCents = testCents(40.0),
                categoryId = "b_groc", categoryName = "Groceries",
                entryType = TransactionEntryType.REFUND.name,
                occurredAtMillis = now
            ),
            // Dining expense matched by categoryName case-insensitively ($240 = 80% -> APPROACHING)
            SpendTransaction(
                id = "t3", title = "Sushi Night", amountCents = testCents(240.0),
                categoryId = "", categoryName = "dining",
                entryType = TransactionEntryType.EXPENSE.name,
                occurredAtMillis = now
            ),
            // Freelance pre-tax income $400 (with 25% tax set-aside -> $100 reserved)
            SpendTransaction(
                id = "t4", title = "Design Gig", amountCents = testCents(400.0),
                categoryName = "Income",
                entryType = TransactionEntryType.INCOME.name,
                isPreTaxIncome = true,
                occurredAtMillis = now
            ),
            // After-tax bonus $100
            SpendTransaction(
                id = "t5", title = "Birthday Gift", amountCents = testCents(100.0),
                categoryName = "Income",
                entryType = TransactionEntryType.INCOME.name,
                isPreTaxIncome = false,
                occurredAtMillis = now
            )
        )

        val reminders = listOf(
            // Unhandled bill due today -> included in reservedUpcomingBills ($60)
            SubscriptionReminder(
                id = "r1", name = "Phone", amountCents = testCents(60.0),
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = false
            ),
            // Already handled THIS month -> NOT reserved
            SubscriptionReminder(
                id = "r2", name = "Internet", amountCents = testCents(80.0),
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = true,
                lastHandledMonthKey = monthKey
            ),
            // Handled LAST month -> auto-resets, so INCLUDED ($20)
            SubscriptionReminder(
                id = "r3", name = "Cloud Storage", amountCents = testCents(20.0),
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = true,
                lastHandledMonthKey = "2020-01"
            ),
            // Free trial -> excluded from reserved bills
            SubscriptionReminder(
                id = "r4", name = "Trial App", amountCents = testCents(15.0),
                dueDayOfMonth = todayDom, isFreeTrial = true, handled = false
            )
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncomeCents = testCents(2000.0),
                reserveBillsInSafeToSpend = true,
                taxAwareEnabled = true,
                taxSetAsideBasisPoints = testBasisPoints(25.0)
            ),
            budgets = listOf(groceries, dining),
            transactions = txs,
            reminders = reminders
        )

        // Bucket sum (500 + 300 = 800) overrides monthlyIncome
        assertEquals(80_000L, state.totalMonthlyBudgetCents)
        assertEquals(44_000L, state.thisMonthExpensesCents)
        assertEquals(4_000L, state.thisMonthRefundsCents)
        assertEquals(40_000L, state.totalSpentThisMonthCents) // 440 - 40
        assertEquals(50_000L, state.thisMonthIncomeCents) // 400 + 100
        assertEquals(40_000L, state.thisMonthPreTaxIncomeCents)
        assertEquals(10_000L, state.taxSetAsideThisMonthCents) // 25% of 400
        assertEquals(8_000L, state.reservedUpcomingBillsCents) // 60 + 20

        // Recorded income is separate. 800 - 400 - 80 - 100 = 220.
        assertEquals(22_000L, state.remainingThisMonthCents)
        assertEquals(22_000L / state.daysLeftInMonth, state.safeToSpendTodayCents)

        // Category net spent & unspent room
        assertEquals(16_000L, state.spentForCategoryCents(groceries))
        assertEquals(24_000L, state.spentForCategoryCents(dining))
        assertEquals(22_000L, state.unspentBucketRoomCents) // capped by whole-plan room

        // Budget limit cues surface Dining (80% -> APPROACHING), not Groceries (32%)
        assertEquals(1, state.budgetLimitCues.size)
        assertEquals("b_dine", state.budgetLimitCues.first().bucket.id)
        assertEquals(BudgetLimitTier.APPROACHING, state.budgetLimitCues.first().tier)

        // Disabling taxAwareEnabled and reserveBillsInSafeToSpend frees those reserves
        val relaxed = state.copy(
            profile = state.profile.copy(taxAwareEnabled = false, reserveBillsInSafeToSpend = false)
        )
        assertEquals(0L, relaxed.taxSetAsideThisMonthCents)
        assertEquals(0L, relaxed.reservedUpcomingBillsCents)
        assertEquals(40_000L, relaxed.remainingThisMonthCents)
    }

    @Test
    fun categoryIdsDoNotDoubleCountAndFutureTaxFlagsAreExcluded() {
        val now = System.currentTimeMillis()
        val a = BudgetCategory(id = "a", name = "Food", monthlyLimitCents = testCents(20.0))
        val b = BudgetCategory(id = "b", name = "Food", monthlyLimitCents = testCents(30.0))
        val state = baseReadyState(budgets = listOf(a, b), transactions = listOf(
            SpendTransaction(categoryId = "a", categoryName = "Food", amountCents = testCents(0.10), occurredAtMillis = now),
            SpendTransaction(categoryId = "a", categoryName = "Food", amountCents = testCents(0.20), occurredAtMillis = now),
            SpendTransaction(categoryId = "", categoryName = "Food", amountCents = testCents(1.0), occurredAtMillis = now),
            SpendTransaction(amountCents = testCents(100.0), isTaxDeductible = true, occurredAtMillis = now + 60_000)
        )).copy(asOfMillis = now)
        assertEquals(30L, state.spentForCategoryCents(a))
        assertEquals(0L, state.spentForCategoryCents(b))
        assertEquals(130L, state.totalSpentThisMonthCents)
        assertEquals(0L, state.ytdTaxDeductibleTotalCents)

        val recreated = baseReadyState(budgets = listOf(a.copy(id = "new-a")), transactions = listOf(
            SpendTransaction(categoryId = "deleted-a", categoryName = "Food", amountCents = testCents(2.0), occurredAtMillis = now)
        )).copy(asOfMillis = now)
        assertEquals(200L, recreated.spentForCategoryCents(recreated.budgets.single()))
    }

    @Test
    fun zeroPlanCannotProduceAConfirmedEstimate() {
        val state = baseReadyState(
            profile = UserProfile(monthlyIncomeCents = 0L),
            budgets = listOf(BudgetCategory(id = "a", monthlyLimitCents = 0L))
        )
        assertFalse(state.hasValidEstimate)
        assertFalse(state.confirmedEstimate)
        assertEquals(0L, state.remainingThisMonthCents)
    }

    @Test
    fun futureIncomeDoesNotIncreaseTodaysBudgetAndUnhandledBillsStayReserved() {
        val now = System.currentTimeMillis()
        val state = baseReadyState(
            transactions = listOf(SpendTransaction(id = "future", title = "Expected pay", amountCents = testCents(500.0),
                entryType = TransactionEntryType.INCOME.name, occurredAtMillis = now + TimeUnit.DAYS.toMillis(2))),
            reminders = listOf(SubscriptionReminder(id = "bill", name = "Phone", amountCents = testCents(75.0), dueDayOfMonth = 1))
        )
        assertEquals(0L, state.thisMonthIncomeCents)
        assertEquals(7_500L, state.reservedUpcomingBillsCents)
    }

    @Test
    fun fallbackBudget_usesMonthlyIncomeWhenNoBucketsAndClampsSafeToSpendAtZero() {
        val now = System.currentTimeMillis()
        val hugeExpense = SpendTransaction(
            id = "t1", title = "Emergency Repair", amountCents = testCents(4000.0),
            entryType = TransactionEntryType.EXPENSE.name,
            occurredAtMillis = now
        )
        val state = baseReadyState(
            profile = UserProfile(monthlyIncomeCents = testCents(2500.0)),
            budgets = emptyList(),
            transactions = listOf(hugeExpense)
        )
        assertEquals(250_000L, state.totalMonthlyBudgetCents)
        assertEquals(-150_000L, state.remainingThisMonthCents)
        assertEquals(0L, state.safeToSpendTodayCents)
        assertTrue(state.shouldShowWelcomeBackBanner)
    }

    @Test
    fun freshStart_preservesCurrentMonthAndYtdHistory() {
        val now = Calendar.getInstance().apply { set(2026, Calendar.MAY, 10, 12, 0, 0) }.timeInMillis
        val twoHoursAgo = now - TimeUnit.HOURS.toMillis(2)
        val oneHourAgo = now - TimeUnit.HOURS.toMillis(1)

        val beforeReset = SpendTransaction(
            id = "t_old", title = "Figma License", amountCents = testCents(45.0),
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Software & Tools",
            occurredAtMillis = twoHoursAgo
        )
        val afterReset = SpendTransaction(
            id = "t_new", title = "Desk Lamp", amountCents = testCents(35.0),
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = null, // defaults to "General tax review"
            occurredAtMillis = now
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncomeCents = testCents(1000.0),
                freshStartMillis = oneHourAgo,
                taxAwareEnabled = true
            ),
            transactions = listOf(beforeReset, afterReset),
            asOfMillis = now
        )

        // Fresh Start changes the routine, not financial history.
        assertEquals(2, state.thisMonthTransactions.size)
        assertEquals(8_000L, state.totalSpentThisMonthCents)

        // Both still count in YTD tax deductions (when both are within current year)
        if (twoHoursAgo >= state.yearStartMillis) {
            assertEquals(8_000L, state.ytdTaxDeductibleTotalCents)
            assertEquals(4_500L, state.ytdDeductibleByCategoryCents["Software & Tools"]!!)
            assertEquals(3_500L, state.ytdDeductibleByCategoryCents["General tax review"]!!)
            assertTrue(state.adhdPatterns.any { it.kind == AdhdPatternKind.TAX_READY })
        }
        assertTrue(state.isFreshStartActiveThisMonth)
    }

    @Test
    fun freshStart_clearsLoggingGapWelcomeBackWithoutHidingOverBudget() {
        val now = Calendar.getInstance().apply { set(2026, Calendar.MAY, 15, 12, 0, 0) }.timeInMillis
        val fiveDaysAgo = now - TimeUnit.DAYS.toMillis(5)
        val oneHourAgo = now - TimeUnit.HOURS.toMillis(1)

        val gapped = baseReadyState(
            profile = UserProfile(monthlyIncomeCents = testCents(1000.0), freshStartMillis = 0L),
            transactions = listOf(
                SpendTransaction(id = "t1", title = "Groceries", amountCents = testCents(50.0), occurredAtMillis = fiveDaysAgo)
            ),
            asOfMillis = now
        )
        assertTrue(gapped.shouldShowWelcomeBackBanner)
        assertFalse(gapped.isFreshStartActiveThisMonth)

        val afterFreshStart = gapped.copy(
            profile = gapped.profile.copy(freshStartMillis = oneHourAgo)
        )
        assertFalse(afterFreshStart.shouldShowWelcomeBackBanner)
        assertTrue(afterFreshStart.isFreshStartActiveThisMonth)
        assertEquals(5_000L, afterFreshStart.totalSpentThisMonthCents)

        val overBudgetAfterFreshStart = afterFreshStart.copy(
            profile = afterFreshStart.profile.copy(monthlyIncomeCents = testCents(20.0))
        )
        assertTrue(overBudgetAfterFreshStart.shouldShowWelcomeBackBanner)
    }

    @Test
    fun freshStart_resetMonthNumbersOptIn_resetsCurrentMonthTotalsWhilePreservingYtdHistory() {
        val now = Calendar.getInstance().apply { set(2026, Calendar.MAY, 15, 12, 0, 0) }.timeInMillis
        val twoHoursAgo = now - TimeUnit.HOURS.toMillis(2)
        val oneHourAgo = now - TimeUnit.HOURS.toMillis(1)

        val beforeReset = SpendTransaction(
            id = "t_old", title = "Groceries", amountCents = testCents(120.0),
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Supplies",
            occurredAtMillis = twoHoursAgo
        )
        val afterReset = SpendTransaction(
            id = "t_new", title = "Coffee", amountCents = testCents(10.0),
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Supplies",
            occurredAtMillis = now
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncomeCents = testCents(1000.0),
                freshStartMillis = oneHourAgo,
                freshStartResetsNumbers = true,
                taxAwareEnabled = true
            ),
            transactions = listOf(beforeReset, afterReset),
            asOfMillis = now
        )

        // Opt-in monthly reset counts only activity from freshStartMillis forward in this month's budget
        assertEquals(1, state.thisMonthTransactions.size)
        assertEquals(1_000L, state.totalSpentThisMonthCents)
        assertEquals(99_000L, state.remainingThisMonthCents)

        // Past logs remain intact in full history and YTD tax totals
        assertEquals(2, state.transactions.size)
        assertEquals(13_000L, state.ytdTaxDeductibleTotalCents)
    }

    @Test
    fun favoriteSpends_groupsExpensesRanksByFrequencyAndCapsAtFive() {
        val now = System.currentTimeMillis()
        val txs = listOf(
            SpendTransaction(id = "1", title = "Iced Matcha", amountCents = testCents(6.50), categoryName = "Treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 5000),
            SpendTransaction(id = "2", title = "iced matcha ", amountCents = testCents(7.00), categoryName = "treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 1000),
            SpendTransaction(id = "3", title = "Iced Matcha", amountCents = testCents(6.75), categoryName = "Treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 3000),
            SpendTransaction(id = "4", title = "Bus Pass", amountCents = testCents(3.00), categoryName = "Transit", occurredAtMillis = now - 2000),
            SpendTransaction(id = "5", title = "Bus Pass", amountCents = testCents(3.00), categoryName = "Transit", occurredAtMillis = now - 4000),
            // Refund should never become a favorite spend
            SpendTransaction(id = "6", title = "Refund Item", amountCents = testCents(25.0), categoryName = "Treats", entryType = TransactionEntryType.REFUND.name, occurredAtMillis = now),
            SpendTransaction(id = "7", title = "A", amountCents = testCents(5.0), categoryName = "Misc", occurredAtMillis = now - 10),
            SpendTransaction(id = "8", title = "B", amountCents = testCents(5.0), categoryName = "Misc", occurredAtMillis = now - 20),
            SpendTransaction(id = "9", title = "C", amountCents = testCents(5.0), categoryName = "Misc", occurredAtMillis = now - 30),
            SpendTransaction(id = "10", title = "D", amountCents = testCents(5.0), categoryName = "Misc", occurredAtMillis = now - 40)
        )

        val favorites = baseReadyState(transactions = txs).favoriteSpends
        assertEquals(5, favorites.size)
        // Most frequent is Iced Matcha (3x) using the latest logged amount ($7.00)
        assertEquals("iced matcha", favorites[0].title)
        assertEquals(3, favorites[0].count)
        assertEquals(700L, favorites[0].amountCents)
        assertEquals("Bus Pass", favorites[1].title)
        assertEquals(2, favorites[1].count)
        assertFalse(favorites.any { it.title == "Refund Item" })
    }

    @Test
    fun sortedDebts_respectsSnowballAvalancheAndPlacesPaidOffLast() {
        val debts = listOf(
            DebtItem(id = "paid", name = "Paid Loan", currentBalanceCents = testCents(0.0), aprBasisPoints = testBasisPoints(29.0), paidOff = true),
            DebtItem(id = "big_high", name = "Card A", currentBalanceCents = testCents(4000.0), aprBasisPoints = testBasisPoints(24.9), paidOff = false),
            DebtItem(id = "small_low", name = "Card B", currentBalanceCents = testCents(600.0), aprBasisPoints = testBasisPoints(12.0), paidOff = false),
            DebtItem(id = "med_mid", name = "Card C", currentBalanceCents = testCents(1800.0), aprBasisPoints = testBasisPoints(19.5), paidOff = false)
        )

        val snowball = baseReadyState(debts = debts, debtStrategy = DebtStrategy.SNOWBALL)
        assertEquals(listOf("small_low", "med_mid", "big_high", "paid"), snowball.sortedDebts.map { it.id })
        assertEquals(640_000L, snowball.totalDebtRemainingCents)

        val avalanche = baseReadyState(debts = debts, debtStrategy = DebtStrategy.AVALANCHE)
        assertEquals(listOf("big_high", "med_mid", "small_low", "paid"), avalanche.sortedDebts.map { it.id })
    }

    @Test
    fun checkInDaysAndImpulses_trackActivePresenceAndWelcomeBackGap() {
        val now = System.currentTimeMillis()
        val fiveDaysAgo = now - TimeUnit.DAYS.toMillis(5)

        val state = baseReadyState(
            profile = UserProfile(recentCheckInDays = listOf("2026-01-02")),
            transactions = listOf(
                SpendTransaction(id = "t1", title = "Coffee", amountCents = testCents(5.0), occurredAtMillis = fiveDaysAgo)
            ),
            impulseItems = listOf(
                ImpulseItem(id = "i1", itemName = "Headphones", status = ImpulseStatus.COOLING.name, startedAtMillis = now),
                ImpulseItem(id = "i2", itemName = "Jacket", status = ImpulseStatus.RESISTED.name, startedAtMillis = fiveDaysAgo)
            ),
            savingsGoals = listOf(
                SavingsGoal(id = "s1", targetAmountCents = testCents(1000.0), currentAmountCents = testCents(250.0)),
                SavingsGoal(id = "s2", targetAmountCents = testCents(500.0), currentAmountCents = testCents(100.0))
            )
        )

        assertEquals(1, state.activeCoolingItems.size)
        assertEquals(1, state.pastImpulseItems.size)
        assertEquals(35_000L, state.totalSavedAcrossJarsCents)
        assertEquals(150_000L, state.totalSavingsTargetCents)
        assertTrue(state.activeCheckInDayKeys.contains("2026-01-02"))
        assertTrue(state.activeCheckInDayKeys.contains(state.todayDayKey))
        assertFalse(state.checkedInToday)
        assertEquals(5, state.daysSinceLastLog)
        assertTrue(state.shouldShowWelcomeBackBanner)

        val checkedIn = state.copy(
            profile = state.profile.copy(recentCheckInDays = listOf(state.todayDayKey))
        )
        assertTrue(checkedIn.checkedInToday)
    }

    @Test
    fun coachActionExecutionGuard_blocksRapidDuplicateTapsAllowsRetryOnFailureAndLocksOnSuccess() {
        val guard = CoachActionExecutionGuard()

        // Blank IDs and already-executed actions are rejected immediately
        assertFalse(guard.tryStart("", alreadyExecuted = false))
        assertFalse(guard.tryStart("msg_done", alreadyExecuted = true))

        // First tap claims single-flight lock; rapid duplicate taps are blocked
        assertTrue(guard.tryStart("msg_1", alreadyExecuted = false))
        assertTrue("msg_1" in guard.inFlightIds.value)
        assertFalse(guard.tryStart("msg_1", alreadyExecuted = false))
        assertFalse(guard.tryStart("msg_1", alreadyExecuted = false))

        // Separate message IDs can still run independently
        assertTrue(guard.tryStart("msg_2", alreadyExecuted = false))

        // Failed write releases in-flight lock without marking completed so user can retry
        guard.finish("msg_1", succeeded = false)
        assertFalse("msg_1" in guard.inFlightIds.value)
        assertFalse("msg_1" in guard.completedIds.value)
        assertTrue(guard.tryStart("msg_1", alreadyExecuted = false))

        // Successful write moves ID to completed set so subsequent taps before Firestore echo stay blocked
        guard.finish("msg_1", succeeded = true)
        assertFalse("msg_1" in guard.inFlightIds.value)
        assertTrue("msg_1" in guard.completedIds.value)
        assertFalse(guard.tryStart("msg_1", alreadyExecuted = false))

        // Reset clears all tracked IDs (e.g. when starting a fresh chat)
        guard.reset()
        assertTrue(guard.inFlightIds.value.isEmpty())
        assertTrue(guard.completedIds.value.isEmpty())
        assertTrue(guard.tryStart("msg_1", alreadyExecuted = false))
    }
}
