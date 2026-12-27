package com.example

import com.example.ai.KindBudgetAiService
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.CoachActionType
import com.example.data.DebtItem
import com.example.data.HomeQuickPin
import com.example.data.HomeQuickPinStore
import com.example.data.InteracTextParser
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.TransactionEntryType
import com.example.data.advanceNextDueMillis
import com.example.data.applyTransactionToAccountBalance
import com.example.data.reverseTransactionAccountDelta
import com.example.data.transactionAccountBalanceDeltaCents
import com.example.data.computeAccountSummary
import com.example.data.SubscriptionReminder
import com.example.data.findDueAutoLogRules
import com.example.data.findExactBillReminderMatch
import com.example.data.findNextPayday
import com.example.data.localDayDifference
import com.example.data.planEditedTransactionAccountState
import com.example.data.recurringPeriodKey
import com.example.data.SpendTransaction
import com.example.data.startOfLocalDayMillis
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.Calendar
import java.util.TimeZone

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class PersonalMoneyFeaturesTest {

    @Test
    fun accountSummary_computesLiquidCashAndCreditCardPayoffReserve() {
        val covered = computeAccountSummary(
            listOf(
                CashAccount(id = "a1", name = "TD Chequing", accountType = CashAccountType.CHEQUING.name, balance = 1400.0),
                CashAccount(id = "a2", name = "Wallet Cash", accountType = CashAccountType.CASH.name, balance = 100.0),
                CashAccount(id = "a3", name = "RBC Visa", accountType = CashAccountType.CREDIT_CARD.name, balance = 450.0, creditLimit = 3000.0),
                CashAccount(id = "a4", name = "EQ Savings", accountType = CashAccountType.SAVINGS.name, balance = 2500.0)
            )
        )
        assertEquals(1500.0, covered.totalLiquidCash, 0.01)
        assertEquals(450.0, covered.totalCreditCardOwed, 0.01)
        assertEquals(2500.0, covered.totalSavingsCash, 0.01)
        assertEquals(1050.0, covered.netSpendableCash, 0.01)
        assertTrue(covered.isCreditCardCovered)
        assertEquals(0.0, covered.creditCardShortfall, 0.01)
        assertEquals(1f, covered.coverageFraction, 0.001f)

        val shortfall = computeAccountSummary(
            listOf(
                CashAccount(id = "a1", name = "Chequing", accountType = CashAccountType.CHEQUING.name, balance = 200.0),
                CashAccount(id = "a2", name = "Mastercard", accountType = CashAccountType.CREDIT_CARD.name, balance = 500.0)
            )
        )
        assertFalse(shortfall.isCreditCardCovered)
        assertEquals(300.0, shortfall.creditCardShortfall, 0.01)
        assertEquals(0.4f, shortfall.coverageFraction, 0.01f)
    }

    @Test
    fun applyTransactionToAccountBalance_handlesAssetsAndCreditCardsCorrectly() {
        val chequing = CashAccount(id = "c1", accountType = CashAccountType.CHEQUING.name, balance = 100.0)
        // Chequing decreases on expense, increases on income & refund
        assertEquals(85.0, applyTransactionToAccountBalance(chequing, 15.0, TransactionEntryType.EXPENSE), 0.01)
        assertEquals(350.0, applyTransactionToAccountBalance(chequing, 250.0, TransactionEntryType.INCOME), 0.01)
        assertEquals(120.0, applyTransactionToAccountBalance(chequing, 20.0, TransactionEntryType.REFUND), 0.01)

        // Credit card signed balance increases on expense and decreases through zero on refund,
        // preserving an issuer credit instead of erasing an over-refund.
        val visa = CashAccount(id = "v1", accountType = CashAccountType.CREDIT_CARD.name, balance = 120.0)
        val smallVisa = CashAccount(id = "v2", accountType = CashAccountType.CREDIT_CARD.name, balance = 20.0)
        assertEquals(165.0, applyTransactionToAccountBalance(visa, 45.0, TransactionEntryType.EXPENSE), 0.01)
        assertEquals(90.0, applyTransactionToAccountBalance(visa, 30.0, TransactionEntryType.REFUND), 0.01)
        assertEquals(-30.0, applyTransactionToAccountBalance(smallVisa, 50.0, TransactionEntryType.REFUND), 0.01)
    }


    @Test
    fun transactionAccountDeltas_supportExactAtomicReversalIncludingCreditCardCredits() {
        val chequing = CashAccount(id = "c1", accountType = CashAccountType.CHEQUING.name, balance = 100.0)
        val expenseDelta = transactionAccountBalanceDeltaCents(chequing, 15.25, TransactionEntryType.EXPENSE)
        assertEquals(-1525L, expenseDelta)
        val afterExpense = chequing.copy(balance = 84.75)
        assertEquals(100.0, reverseTransactionAccountDelta(afterExpense, expenseDelta), 0.0001)

        val visa = CashAccount(id = "v1", accountType = CashAccountType.CREDIT_CARD.name, balance = 20.0)
        val signedRefundDelta = transactionAccountBalanceDeltaCents(visa, 50.0, TransactionEntryType.REFUND)
        assertEquals(-5000L, signedRefundDelta)
        val afterRefund = visa.copy(balance = -30.0)
        assertEquals(20.0, reverseTransactionAccountDelta(afterRefund, signedRefundDelta), 0.0001)

        val legacy = CashAccount(id = "legacy", accountType = CashAccountType.CHEQUING.name, balance = 10.005)
        assertEquals(-99L, transactionAccountBalanceDeltaCents(legacy, 0.99, TransactionEntryType.EXPENSE))

        // Transfer debits chequing/asset accounts and reduces credit card balances owed
        assertEquals(-12500L, transactionAccountBalanceDeltaCents(chequing, 125.0, TransactionEntryType.TRANSFER))
        assertEquals(-2500L, transactionAccountBalanceDeltaCents(visa, 25.0, TransactionEntryType.TRANSFER))
        assertEquals(TransactionEntryType.TRANSFER, TransactionEntryType.fromRaw("TRANSFER"))
    }

    @Test
    fun editedTransactionAccountState_respectsReconciliationCutoffWhenDateMoves() {
        val accountAfterExpense = CashAccount(
            id = "c1",
            accountType = CashAccountType.CHEQUING.name,
            balance = 80.0,
            lastReconciledAtMillis = 2_000L
        )
        val postCutoffExpense = SpendTransaction(
            id = "t1",
            amount = 20.0,
            entryType = TransactionEntryType.EXPENSE.name,
            occurredAtMillis = 3_000L,
            accountId = "c1",
            accountBalanceDeltaCents = -2_000L
        )

        val movedBeforeCutoff = planEditedTransactionAccountState(
            account = accountAfterExpense,
            existing = postCutoffExpense,
            exactAmount = 20.0,
            entryType = TransactionEntryType.EXPENSE,
            requestedOccurredAtMillis = 1_000L
        )
        assertNull(movedBeforeCutoff.nextDeltaCents)
        assertEquals(100.0, movedBeforeCutoff.nextBalance!!, 0.0001)

        val accountAtCutoff = accountAfterExpense.copy(balance = 100.0)
        val preCutoffExpense = postCutoffExpense.copy(
            occurredAtMillis = 1_000L,
            accountBalanceDeltaCents = null
        )
        val movedAfterCutoff = planEditedTransactionAccountState(
            account = accountAtCutoff,
            existing = preCutoffExpense,
            exactAmount = 20.0,
            entryType = TransactionEntryType.EXPENSE,
            requestedOccurredAtMillis = 3_000L
        )
        assertEquals(-2_000L, movedAfterCutoff.nextDeltaCents)
        assertEquals(80.0, movedAfterCutoff.nextBalance!!, 0.0001)

        val amountEdited = planEditedTransactionAccountState(
            account = accountAfterExpense,
            existing = postCutoffExpense,
            exactAmount = 10.0,
            entryType = TransactionEntryType.EXPENSE,
            requestedOccurredAtMillis = 3_000L
        )
        assertEquals(-1_000L, amountEdited.nextDeltaCents)
        assertEquals(90.0, amountEdited.nextBalance!!, 0.0001)

        val legacyPostCutoff = postCutoffExpense.copy(accountBalanceDeltaCents = null)
        val legacyNotInferred = planEditedTransactionAccountState(
            account = accountAfterExpense,
            existing = legacyPostCutoff,
            exactAmount = 20.0,
            entryType = TransactionEntryType.EXPENSE,
            requestedOccurredAtMillis = 3_000L
        )
        assertNull(legacyNotInferred.nextDeltaCents)
        assertNull(legacyNotInferred.nextBalance)
    }

    @Test
    fun advanceNextDueMillis_supportsWeeklyBiweeklySemiMonthlyAndMonthlyEdgeDates() {
        val jan1 = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 1, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

        val afterWeekly = Calendar.getInstance().apply { timeInMillis = advanceNextDueMillis(jan1, RecurringCadence.WEEKLY) }
        assertEquals(8, afterWeekly.get(Calendar.DAY_OF_MONTH))

        val afterBiweekly = Calendar.getInstance().apply { timeInMillis = advanceNextDueMillis(jan1, RecurringCadence.BIWEEKLY) }
        assertEquals(15, afterBiweekly.get(Calendar.DAY_OF_MONTH))

        val afterSemiFirst = Calendar.getInstance().apply { timeInMillis = advanceNextDueMillis(jan1, RecurringCadence.SEMIMONTHLY) }
        assertEquals(Calendar.JANUARY, afterSemiFirst.get(Calendar.MONTH))
        assertEquals(15, afterSemiFirst.get(Calendar.DAY_OF_MONTH))

        val afterSemiSecond = Calendar.getInstance().apply {
            timeInMillis = advanceNextDueMillis(afterSemiFirst.timeInMillis, RecurringCadence.SEMIMONTHLY)
        }
        assertEquals(Calendar.FEBRUARY, afterSemiSecond.get(Calendar.MONTH))
        assertEquals(1, afterSemiSecond.get(Calendar.DAY_OF_MONTH))

        // Jan 31 -> Feb 28 -> Mar 31 when the original monthly anchor is retained.
        val jan31 = Calendar.getInstance().apply {
            set(2026, Calendar.JANUARY, 31, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val febDue = advanceNextDueMillis(jan31, RecurringCadence.MONTHLY, anchorDayOfMonth = 31)
        val afterMonthly = Calendar.getInstance().apply { timeInMillis = febDue }
        assertEquals(Calendar.FEBRUARY, afterMonthly.get(Calendar.MONTH))
        assertEquals(28, afterMonthly.get(Calendar.DAY_OF_MONTH))
        val marchDue = Calendar.getInstance().apply {
            timeInMillis = advanceNextDueMillis(febDue, RecurringCadence.MONTHLY, anchorDayOfMonth = 31)
        }
        assertEquals(Calendar.MARCH, marchDue.get(Calendar.MONTH))
        assertEquals(31, marchDue.get(Calendar.DAY_OF_MONTH))
    }

    @Test
    fun localDayDifference_countsCalendarDaysAcrossDst() {
        val original = TimeZone.getDefault()
        try {
            TimeZone.setDefault(TimeZone.getTimeZone("America/Toronto"))
            val march7 = Calendar.getInstance().apply {
                set(2026, Calendar.MARCH, 7, 0, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            val march9 = Calendar.getInstance().apply {
                set(2026, Calendar.MARCH, 9, 0, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            assertEquals(2, localDayDifference(march7, march9))
        } finally {
            TimeZone.setDefault(original)
        }
    }

    @Test
    fun paydayCountdownAndAutoLogDedupe_workDeterministically() {
        val now = Calendar.getInstance().apply {
            set(2026, Calendar.MAY, 10, 10, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val inFiveDays = now + 5L * 86_400_000L
        val yesterday = now - 86_400_000L

        val paycheck = RecurringRule(
            id = "r1",
            title = "Paycheck",
            amount = 2100.0,
            entryType = TransactionEntryType.INCOME.name,
            cadence = RecurringCadence.BIWEEKLY.name,
            nextDueAtMillis = inFiveDays,
            autoLogEnabled = true,
            active = true
        )
        val dueBill = RecurringRule(
            id = "r2",
            title = "Rogers Internet",
            amount = 79.0,
            entryType = TransactionEntryType.EXPENSE.name,
            cadence = RecurringCadence.MONTHLY.name,
            nextDueAtMillis = yesterday,
            autoLogEnabled = true,
            active = true
        )
        val alreadyLoggedBill = dueBill.copy(
            id = "r3",
            lastLoggedPeriodKey = recurringPeriodKey(yesterday)
        )

        val nextPayday = findNextPayday(listOf(paycheck, dueBill), nowMillis = now)
        assertNotNull(nextPayday)
        assertEquals("Paycheck", nextPayday!!.title)
        assertEquals(5, nextPayday.daysUntil)

        val overduePaycheck = paycheck.copy(nextDueAtMillis = now - 20L * 86_400_000L)
        val advancedPayday = findNextPayday(listOf(overduePaycheck), nowMillis = now)
        assertNotNull(advancedPayday)
        assertTrue(advancedPayday!!.dueAtMillis >= startOfLocalDayMillis(now))

        val dueRules = findDueAutoLogRules(listOf(paycheck, dueBill, alreadyLoggedBill), nowMillis = now)
        assertEquals(listOf("r2"), dueRules.map { it.id })
    }

    @Test
    fun exactBillReminderMatch_requiresOneExactNameAmountAndDueDay() {
        val dueAt = Calendar.getInstance().apply {
            set(2026, Calendar.MAY, 15, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val reminder = SubscriptionReminder(
            id = "bill1",
            name = "Rogers Internet",
            amount = 79.99,
            dueDayOfMonth = 15L
        )

        assertEquals("bill1", findExactBillReminderMatch(listOf(reminder), " rogers   internet ", 79.99, dueAt)?.id)
        assertNull(findExactBillReminderMatch(listOf(reminder.copy(amount = 79.98)), "Rogers Internet", 79.99, dueAt))
        assertNull(findExactBillReminderMatch(listOf(reminder.copy(dueDayOfMonth = 16L)), "Rogers Internet", 79.99, dueAt))
        assertNull(findExactBillReminderMatch(listOf(reminder.copy(isFreeTrial = true)), "Rogers Internet", 79.99, dueAt))
        assertNull(findExactBillReminderMatch(listOf(reminder, reminder.copy(id = "bill2")), "Rogers Internet", 79.99, dueAt))
    }

    @Test
    fun exactDebtMinimumSchedule_requiresNameAmountCadenceAndDueDay() {
        val dueAt = Calendar.getInstance().apply {
            set(2026, Calendar.MAY, 15, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val debt = DebtItem(
            id = "debt1",
            name = "RBC Visa",
            currentBalance = 1200.0,
            minimumPayment = 45.0,
            dueDayOfMonth = 15L
        )
        val rule = RecurringRule(
            id = "rule1",
            title = " rbc   visa ",
            amount = 45.0,
            entryType = TransactionEntryType.EXPENSE.name,
            cadence = RecurringCadence.MONTHLY.name,
            nextDueAtMillis = dueAt,
            anchorDayOfMonth = 15,
            active = true
        )

        assertTrue(com.example.finance.PersonalCashPlan.isExactDebtMinimumSchedule(rule, debt, emptyList(), dueAt - 1L))
        assertFalse(com.example.finance.PersonalCashPlan.isExactDebtMinimumSchedule(rule.copy(amount = 44.99), debt, emptyList(), dueAt - 1L))
        assertFalse(com.example.finance.PersonalCashPlan.isExactDebtMinimumSchedule(rule.copy(title = "Visa payment"), debt, emptyList(), dueAt - 1L))
        assertFalse(com.example.finance.PersonalCashPlan.isExactDebtMinimumSchedule(rule.copy(cadence = RecurringCadence.WEEKLY.name), debt, emptyList(), dueAt - 1L))
        assertFalse(com.example.finance.PersonalCashPlan.isExactDebtMinimumSchedule(rule.copy(anchorDayOfMonth = 16), debt, emptyList(), dueAt - 1L))
    }

    @Test
    fun interacTextParser_parsesCanadianETransfersBankAlertsAndRefunds() {
        val buckets = listOf("Groceries", "Dining & Coffee", "Bills & Housing", "Fun & Dopamine")

        val sentText = "Interac e-Transfer: You sent $64.50 to Alex Chen from your TD Chequing account."
        assertTrue(InteracTextParser.looksLikeBankOrInteracAlert(sentText))
        val sent = InteracTextParser.parse(sentText, buckets)
        assertNotNull(sent)
        assertEquals(64.50, sent!!.amount, 0.01)
        assertEquals(TransactionEntryType.EXPENSE, sent.entryType)
        assertEquals(CashAccountType.CHEQUING, sent.suggestedAccountType)

        val receivedText = "INTERAC e-Transfer: Maya Patel sent you $120.00. Auto-deposited into your RBC account."
        assertTrue(InteracTextParser.looksLikeBankOrInteracAlert(receivedText))
        val received = InteracTextParser.parse(receivedText, buckets)
        assertNotNull(received)
        assertEquals(120.0, received!!.amount, 0.01)
        assertEquals(TransactionEntryType.INCOME, received.entryType)

        val cardAlert = "Scotiabank Alert: A purchase of $18.75 at Tim Hortons was charged to your Visa card ending in 4321."
        assertTrue(InteracTextParser.looksLikeBankOrInteracAlert(cardAlert))
        val card = InteracTextParser.parse(cardAlert, buckets)
        assertNotNull(card)
        assertEquals(18.75, card!!.amount, 0.01)
        assertEquals(TransactionEntryType.EXPENSE, card.entryType)
        assertEquals(CashAccountType.CREDIT_CARD, card.suggestedAccountType)
        assertEquals("Dining & Coffee", card.suggestedCategory)

        assertFalse(InteracTextParser.looksLikeBankOrInteracAlert("Hey want to grab coffee later?"))
        assertNull(InteracTextParser.parse("Just saying hello", buckets))
    }

    @Test
    fun coachReplyParser_supportsBucketLimitAndMonthlyBudgetEdits() {
        val ai = KindBudgetAiService()

        val bucketReply = ai.parseCoachReply(
            "Let's give Groceries a bit more breathing room this month.\n" +
                "[[ACTION:UPDATE_BUCKET_LIMIT|Groceries|650.00|Groceries]]"
        )
        val bucketAction = bucketReply.suggestedAction
        assertNotNull(bucketAction)
        assertEquals(CoachActionType.UPDATE_BUCKET_LIMIT, bucketAction!!.type)
        assertEquals("Groceries", bucketAction.title)
        assertEquals(650.0, bucketAction.amount, 0.01)
        assertFalse(bucketReply.replyText.contains("[[ACTION:"))

        val monthlyReply = ai.parseCoachReply(
            "Adjusting your monthly plan to match your new net pay.\n" +
                "[[ACTION:UPDATE_MONTHLY_BUDGET|Monthly Budget|3400.00|General]]"
        )
        val monthlyAction = monthlyReply.suggestedAction
        assertNotNull(monthlyAction)
        assertEquals(CoachActionType.UPDATE_MONTHLY_BUDGET, monthlyAction!!.type)
        assertEquals(3400.0, monthlyAction.amount, 0.01)

        assertEquals(
            "Here is your reply",
            ai.stripCoachActionTail("Here is your reply [[ACTION:UPDATE_BUCKET_LIMIT|Groceries|500|Groceries]]")
        )
    }

    @Test
    fun homeQuickPinStore_persistsFourCustomPinsAndDefaultAccountPerUser() {
        val context = RuntimeEnvironment.getApplication()
        val store = HomeQuickPinStore(context)

        assertEquals(HomeQuickPin.defaultPins, store.loadPins("user_alpha"))
        val custom = listOf(
            HomeQuickPin.INSTANT_TEXT,
            HomeQuickPin.ACCOUNTS,
            HomeQuickPin.RECURRING,
            HomeQuickPin.VOICE
        )
        store.savePins("user_alpha", custom)
        assertEquals(custom, store.loadPins("user_alpha"))
        // Different user remains isolated
        assertEquals(HomeQuickPin.defaultPins, store.loadPins("user_beta"))

        store.saveDefaultAccountId("user_alpha", "acct_chequing_1")
        assertEquals("acct_chequing_1", store.loadDefaultAccountId("user_alpha"))
        store.saveDefaultAccountId("user_alpha", null)
        assertNull(store.loadDefaultAccountId("user_alpha"))
    }
}
