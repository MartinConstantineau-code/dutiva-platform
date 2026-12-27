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
        profile: UserProfile = UserProfile(monthlyIncome = 3000.0, reserveBillsInSafeToSpend = true),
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

        val groceries = BudgetCategory(id = "b_groc", name = "Groceries", monthlyLimit = 500.0)
        val dining = BudgetCategory(id = "b_dine", name = "Dining", monthlyLimit = 300.0)

        val txs = listOf(
            // Groceries expense $200 + refund $40 -> net $160
            SpendTransaction(
                id = "t1", title = "Trader Joe's", amount = 200.0,
                categoryId = "b_groc", categoryName = "Groceries",
                entryType = TransactionEntryType.EXPENSE.name,
                occurredAtMillis = now
            ),
            SpendTransaction(
                id = "t2", title = "Returned Coffee Beans", amount = 40.0,
                categoryId = "b_groc", categoryName = "Groceries",
                entryType = TransactionEntryType.REFUND.name,
                occurredAtMillis = now
            ),
            // Dining expense matched by categoryName case-insensitively ($240 = 80% -> APPROACHING)
            SpendTransaction(
                id = "t3", title = "Sushi Night", amount = 240.0,
                categoryId = "", categoryName = "dining",
                entryType = TransactionEntryType.EXPENSE.name,
                occurredAtMillis = now
            ),
            // Freelance pre-tax income $400 (with 25% tax set-aside -> $100 reserved)
            SpendTransaction(
                id = "t4", title = "Design Gig", amount = 400.0,
                categoryName = "Income",
                entryType = TransactionEntryType.INCOME.name,
                isPreTaxIncome = true,
                occurredAtMillis = now
            ),
            // After-tax bonus $100
            SpendTransaction(
                id = "t5", title = "Birthday Gift", amount = 100.0,
                categoryName = "Income",
                entryType = TransactionEntryType.INCOME.name,
                isPreTaxIncome = false,
                occurredAtMillis = now
            )
        )

        val reminders = listOf(
            // Unhandled bill due today -> included in reservedUpcomingBills ($60)
            SubscriptionReminder(
                id = "r1", name = "Phone", amount = 60.0,
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = false
            ),
            // Already handled THIS month -> NOT reserved
            SubscriptionReminder(
                id = "r2", name = "Internet", amount = 80.0,
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = true,
                lastHandledMonthKey = monthKey
            ),
            // Handled LAST month -> auto-resets, so INCLUDED ($20)
            SubscriptionReminder(
                id = "r3", name = "Cloud Storage", amount = 20.0,
                dueDayOfMonth = todayDom, isFreeTrial = false, handled = true,
                lastHandledMonthKey = "2020-01"
            ),
            // Free trial -> excluded from reserved bills
            SubscriptionReminder(
                id = "r4", name = "Trial App", amount = 15.0,
                dueDayOfMonth = todayDom, isFreeTrial = true, handled = false
            )
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncome = 2000.0,
                reserveBillsInSafeToSpend = true,
                taxAwareEnabled = true,
                taxSetAsidePercent = 25.0
            ),
            budgets = listOf(groceries, dining),
            transactions = txs,
            reminders = reminders
        )

        // Bucket sum (500 + 300 = 800) overrides monthlyIncome
        assertEquals(800.0, state.totalMonthlyBudget, 0.01)
        assertEquals(440.0, state.thisMonthExpenses, 0.01)
        assertEquals(40.0, state.thisMonthRefunds, 0.01)
        assertEquals(400.0, state.totalSpentThisMonth, 0.01) // 440 - 40
        assertEquals(500.0, state.thisMonthIncome, 0.01) // 400 + 100
        assertEquals(400.0, state.thisMonthPreTaxIncome, 0.01)
        assertEquals(100.0, state.taxSetAsideThisMonth, 0.01) // 25% of 400
        assertEquals(80.0, state.reservedUpcomingBills, 0.01) // 60 + 20

        // Recorded income is separate. 800 - 400 - 80 - 100 = 220.
        assertEquals(220.0, state.remainingThisMonth, 0.01)
        assertEquals((22000L / state.daysLeftInMonth) / 100.0, state.safeToSpendToday, 0.001)

        // Category net spent & unspent room
        assertEquals(160.0, state.spentForCategory(groceries), 0.01)
        assertEquals(240.0, state.spentForCategory(dining), 0.01)
        assertEquals(220.0, state.unspentBucketRoom, 0.01) // capped by whole-plan room

        // Budget limit cues surface Dining (80% -> APPROACHING), not Groceries (32%)
        assertEquals(1, state.budgetLimitCues.size)
        assertEquals("b_dine", state.budgetLimitCues.first().bucket.id)
        assertEquals(BudgetLimitTier.APPROACHING, state.budgetLimitCues.first().tier)

        // Disabling taxAwareEnabled and reserveBillsInSafeToSpend frees those reserves
        val relaxed = state.copy(
            profile = state.profile.copy(taxAwareEnabled = false, reserveBillsInSafeToSpend = false)
        )
        assertEquals(0.0, relaxed.taxSetAsideThisMonth, 0.01)
        assertEquals(0.0, relaxed.reservedUpcomingBills, 0.01)
        assertEquals(400.0, relaxed.remainingThisMonth, 0.01)
    }

    @Test
    fun categoryIdsDoNotDoubleCountAndFutureTaxFlagsAreExcluded() {
        val now = System.currentTimeMillis()
        val a = BudgetCategory(id = "a", name = "Food", monthlyLimit = 20.0)
        val b = BudgetCategory(id = "b", name = "Food", monthlyLimit = 30.0)
        val state = baseReadyState(budgets = listOf(a, b), transactions = listOf(
            SpendTransaction(categoryId = "a", categoryName = "Food", amount = 0.10, occurredAtMillis = now),
            SpendTransaction(categoryId = "a", categoryName = "Food", amount = 0.20, occurredAtMillis = now),
            SpendTransaction(categoryId = "", categoryName = "Food", amount = 1.0, occurredAtMillis = now),
            SpendTransaction(amount = 100.0, isTaxDeductible = true, occurredAtMillis = now + 60_000)
        )).copy(asOfMillis = now)
        assertEquals(0.30, state.spentForCategory(a), 0.0)
        assertEquals(0.0, state.spentForCategory(b), 0.0)
        assertEquals(1.30, state.totalSpentThisMonth, 0.0)
        assertEquals(0.0, state.ytdTaxDeductibleTotal, 0.0)

        val recreated = baseReadyState(budgets = listOf(a.copy(id = "new-a")), transactions = listOf(
            SpendTransaction(categoryId = "deleted-a", categoryName = "Food", amount = 2.0, occurredAtMillis = now)
        )).copy(asOfMillis = now)
        assertEquals(2.0, recreated.spentForCategory(recreated.budgets.single()), 0.0)
    }

    @Test
    fun malformedMoneyCannotProduceAConfirmedEstimate() {
        val state = baseReadyState(budgets = listOf(BudgetCategory(id = "a", monthlyLimit = Double.NaN)))
        assertFalse(state.hasValidEstimate)
        assertFalse(state.confirmedEstimate)
        assertTrue(state.remainingThisMonth.isNaN())
    }

    @Test
    fun futureIncomeDoesNotIncreaseTodaysBudgetAndUnhandledBillsStayReserved() {
        val now = System.currentTimeMillis()
        val state = baseReadyState(
            transactions = listOf(SpendTransaction(id = "future", title = "Expected pay", amount = 500.0,
                entryType = TransactionEntryType.INCOME.name, occurredAtMillis = now + TimeUnit.DAYS.toMillis(2))),
            reminders = listOf(SubscriptionReminder(id = "bill", name = "Phone", amount = 75.0, dueDayOfMonth = 1))
        )
        assertEquals(0.0, state.thisMonthIncome, 0.01)
        assertEquals(75.0, state.reservedUpcomingBills, 0.01)
    }

    @Test
    fun fallbackBudget_usesMonthlyIncomeWhenNoBucketsAndClampsSafeToSpendAtZero() {
        val now = System.currentTimeMillis()
        val hugeExpense = SpendTransaction(
            id = "t1", title = "Emergency Repair", amount = 4000.0,
            entryType = TransactionEntryType.EXPENSE.name,
            occurredAtMillis = now
        )
        val state = baseReadyState(
            profile = UserProfile(monthlyIncome = 2500.0),
            budgets = emptyList(),
            transactions = listOf(hugeExpense)
        )
        assertEquals(2500.0, state.totalMonthlyBudget, 0.01)
        assertEquals(-1500.0, state.remainingThisMonth, 0.01)
        assertEquals(0.0, state.safeToSpendToday, 0.001)
        assertTrue(state.shouldShowWelcomeBackBanner)
    }

    @Test
    fun freshStart_preservesCurrentMonthAndYtdHistory() {
        val now = Calendar.getInstance().apply { set(2026, Calendar.MAY, 10, 12, 0, 0) }.timeInMillis
        val twoHoursAgo = now - TimeUnit.HOURS.toMillis(2)
        val oneHourAgo = now - TimeUnit.HOURS.toMillis(1)

        val beforeReset = SpendTransaction(
            id = "t_old", title = "Figma License", amount = 45.0,
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Software & Tools",
            occurredAtMillis = twoHoursAgo
        )
        val afterReset = SpendTransaction(
            id = "t_new", title = "Desk Lamp", amount = 35.0,
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = null, // defaults to "General tax review"
            occurredAtMillis = now
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncome = 1000.0,
                freshStartMillis = oneHourAgo,
                taxAwareEnabled = true
            ),
            transactions = listOf(beforeReset, afterReset),
            asOfMillis = now
        )

        // Fresh Start changes the routine, not financial history.
        assertEquals(2, state.thisMonthTransactions.size)
        assertEquals(80.0, state.totalSpentThisMonth, 0.01)

        // Both still count in YTD tax deductions (when both are within current year)
        if (twoHoursAgo >= state.yearStartMillis) {
            assertEquals(80.0, state.ytdTaxDeductibleTotal, 0.01)
            assertEquals(45.0, state.ytdDeductibleByCategory["Software & Tools"]!!, 0.01)
            assertEquals(35.0, state.ytdDeductibleByCategory["General tax review"]!!, 0.01)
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
            profile = UserProfile(monthlyIncome = 1000.0, freshStartMillis = 0L),
            transactions = listOf(
                SpendTransaction(id = "t1", title = "Groceries", amount = 50.0, occurredAtMillis = fiveDaysAgo)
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
        assertEquals(50.0, afterFreshStart.totalSpentThisMonth, 0.01)

        val overBudgetAfterFreshStart = afterFreshStart.copy(
            profile = afterFreshStart.profile.copy(monthlyIncome = 20.0)
        )
        assertTrue(overBudgetAfterFreshStart.shouldShowWelcomeBackBanner)
    }

    @Test
    fun freshStart_resetMonthNumbersOptIn_resetsCurrentMonthTotalsWhilePreservingYtdHistory() {
        val now = Calendar.getInstance().apply { set(2026, Calendar.MAY, 15, 12, 0, 0) }.timeInMillis
        val twoHoursAgo = now - TimeUnit.HOURS.toMillis(2)
        val oneHourAgo = now - TimeUnit.HOURS.toMillis(1)

        val beforeReset = SpendTransaction(
            id = "t_old", title = "Groceries", amount = 120.0,
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Supplies",
            occurredAtMillis = twoHoursAgo
        )
        val afterReset = SpendTransaction(
            id = "t_new", title = "Coffee", amount = 10.0,
            entryType = TransactionEntryType.EXPENSE.name,
            isTaxDeductible = true,
            taxCategory = "Supplies",
            occurredAtMillis = now
        )

        val state = baseReadyState(
            profile = UserProfile(
                monthlyIncome = 1000.0,
                freshStartMillis = oneHourAgo,
                freshStartResetsNumbers = true,
                taxAwareEnabled = true
            ),
            transactions = listOf(beforeReset, afterReset),
            asOfMillis = now
        )

        // Opt-in monthly reset counts only activity from freshStartMillis forward in this month's budget
        assertEquals(1, state.thisMonthTransactions.size)
        assertEquals(10.0, state.totalSpentThisMonth, 0.01)
        assertEquals(990.0, state.remainingThisMonth, 0.01)

        // Past logs remain intact in full history and YTD tax totals
        assertEquals(2, state.transactions.size)
        assertEquals(130.0, state.ytdTaxDeductibleTotal, 0.01)
    }

    @Test
    fun favoriteSpends_groupsExpensesRanksByFrequencyAndCapsAtFive() {
        val now = System.currentTimeMillis()
        val txs = listOf(
            SpendTransaction(id = "1", title = "Iced Matcha", amount = 6.50, categoryName = "Treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 5000),
            SpendTransaction(id = "2", title = "iced matcha ", amount = 7.00, categoryName = "treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 1000),
            SpendTransaction(id = "3", title = "Iced Matcha", amount = 6.75, categoryName = "Treats", moodTag = MoodTag.TREAT.name, occurredAtMillis = now - 3000),
            SpendTransaction(id = "4", title = "Bus Pass", amount = 3.00, categoryName = "Transit", occurredAtMillis = now - 2000),
            SpendTransaction(id = "5", title = "Bus Pass", amount = 3.00, categoryName = "Transit", occurredAtMillis = now - 4000),
            // Refund should never become a favorite spend
            SpendTransaction(id = "6", title = "Refund Item", amount = 25.0, categoryName = "Treats", entryType = TransactionEntryType.REFUND.name, occurredAtMillis = now),
            SpendTransaction(id = "7", title = "A", amount = 5.0, categoryName = "Misc", occurredAtMillis = now - 10),
            SpendTransaction(id = "8", title = "B", amount = 5.0, categoryName = "Misc", occurredAtMillis = now - 20),
            SpendTransaction(id = "9", title = "C", amount = 5.0, categoryName = "Misc", occurredAtMillis = now - 30),
            SpendTransaction(id = "10", title = "D", amount = 5.0, categoryName = "Misc", occurredAtMillis = now - 40)
        )

        val favorites = baseReadyState(transactions = txs).favoriteSpends
        assertEquals(5, favorites.size)
        // Most frequent is Iced Matcha (3x) using the latest logged amount ($7.00)
        assertEquals("iced matcha", favorites[0].title)
        assertEquals(3, favorites[0].count)
        assertEquals(7.00, favorites[0].amount, 0.001)
        assertEquals("Bus Pass", favorites[1].title)
        assertEquals(2, favorites[1].count)
        assertFalse(favorites.any { it.title == "Refund Item" })
    }

    @Test
    fun sortedDebts_respectsSnowballAvalancheAndPlacesPaidOffLast() {
        val debts = listOf(
            DebtItem(id = "paid", name = "Paid Loan", currentBalance = 0.0, aprPercent = 29.0, paidOff = true),
            DebtItem(id = "big_high", name = "Card A", currentBalance = 4000.0, aprPercent = 24.9, paidOff = false),
            DebtItem(id = "small_low", name = "Card B", currentBalance = 600.0, aprPercent = 12.0, paidOff = false),
            DebtItem(id = "med_mid", name = "Card C", currentBalance = 1800.0, aprPercent = 19.5, paidOff = false)
        )

        val snowball = baseReadyState(debts = debts, debtStrategy = DebtStrategy.SNOWBALL)
        assertEquals(listOf("small_low", "med_mid", "big_high", "paid"), snowball.sortedDebts.map { it.id })
        assertEquals(6400.0, snowball.totalDebtRemaining, 0.01)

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
                SpendTransaction(id = "t1", title = "Coffee", amount = 5.0, occurredAtMillis = fiveDaysAgo)
            ),
            impulseItems = listOf(
                ImpulseItem(id = "i1", itemName = "Headphones", status = ImpulseStatus.COOLING.name, startedAtMillis = now),
                ImpulseItem(id = "i2", itemName = "Jacket", status = ImpulseStatus.RESISTED.name, startedAtMillis = fiveDaysAgo)
            ),
            savingsGoals = listOf(
                SavingsGoal(id = "s1", targetAmount = 1000.0, currentAmount = 250.0),
                SavingsGoal(id = "s2", targetAmount = 500.0, currentAmount = 100.0)
            )
        )

        assertEquals(1, state.activeCoolingItems.size)
        assertEquals(1, state.pastImpulseItems.size)
        assertEquals(350.0, state.totalSavedAcrossJars, 0.01)
        assertEquals(1500.0, state.totalSavingsTarget, 0.01)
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
