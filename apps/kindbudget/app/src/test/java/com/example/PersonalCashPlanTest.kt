package com.example

import com.example.data.*
import com.example.finance.PersonalCashPlan
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId

class PersonalCashPlanTest {
    private val day = LocalDate.of(2026, 12, 15)
    private val asOf = day.atTime(15, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
    private fun time(date: LocalDate) = date.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()

    @Test fun latestConfirmedCashExcludesSavingsAndReservesCardBalance() {
        val accounts = listOf(
            CashAccount(id = "cash", balanceCents = testCents(1000.00), lastReconciledAtMillis = asOf),
            CashAccount(id = "card", accountType = "CREDIT_CARD", balanceCents = testCents(300.00), lastReconciledAtMillis = asOf),
            CashAccount(id = "savings", accountType = "SAVINGS", balanceCents = testCents(5000.00), lastReconciledAtMillis = asOf)
        )
        assertEquals(70000L, PersonalCashPlan.liquidCents(accounts, FinancialSyncStatus.CONFIRMED, asOf))
        assertNull(PersonalCashPlan.liquidCents(accounts, FinancialSyncStatus.CACHED, asOf))
        assertNull(PersonalCashPlan.liquidCents(accounts.map { it.copy(lastReconciledAtMillis = time(day.minusDays(8))) },
            FinancialSyncStatus.CONFIRMED, asOf))
        assertNull(PersonalCashPlan.liquidCents(accounts.filter { it.id != "cash" }, FinancialSyncStatus.CONFIRMED, asOf))
    }

    @Test fun planAndCashConstraintsAreIndependent() {
        val cash = PersonalCashPlan.Position(40000L, 30000L, 20000L, 10)
        assertEquals(10000L, cash.availableCents)
        assertEquals(1000L, cash.dailyCents)
        assertEquals(true, cash.purchaseFits(10000L))
        assertEquals(false, cash.purchaseFits(10001L))
        assertNull(cash.copy(protectedCashCents = null).purchaseFits(10000L))
        assertEquals(false, cash.copy(protectedCashCents = null).purchaseFits(40001L))
        assertEquals(0L, cash.copy(protectedCashCents = 40000L).dailyCents)
    }

    @Test fun exactUniqueBillOccurrenceAvoidsDoubleReservation() {
        val bill = SubscriptionReminder(id = "phone", name = "Phone", amountCents = testCents(50.00), dueDayOfMonth = 15)
        val tx = SpendTransaction(id = "paid", title = "Phone", amountCents = testCents(50.00), occurredAtMillis = time(day))
        assertTrue(PersonalCashPlan.unhandledBills(listOf(bill), listOf(tx), asOf).isEmpty())
        assertEquals(listOf(bill), PersonalCashPlan.unhandledBills(listOf(bill), listOf(tx.copy(amountCents = testCents(49.99))), asOf))
        assertEquals(listOf(bill), PersonalCashPlan.unhandledBills(listOf(bill), listOf(tx, tx.copy(id = "duplicate")), asOf))
    }

    @Test fun monthlyDebtMinimumOnlyReducedByLinkedRecordedPayments() {
        val debt = DebtItem(id = "loan", currentBalanceCents = testCents(200.00), minimumPaymentCents = testCents(50.00))
        val payment = SpendTransaction(id = "payment", title = "Debt Payment", amountCents = testCents(20.00),
            linkedDebtId = "loan", occurredAtMillis = time(day), entryType = TransactionEntryType.TRANSFER.name)
        assertEquals(3000L, PersonalCashPlan.outstandingMinimum(debt, listOf(payment), asOf))
        assertEquals(5000L, PersonalCashPlan.outstandingMinimum(debt, listOf(payment.copy(linkedDebtId = null)), asOf))
        assertEquals(5000L, PersonalCashPlan.outstandingMinimum(debt, listOf(payment.copy(occurredAtMillis = time(day.minusMonths(1)))), asOf))
    }

    @Test fun statementCrossesCalendarMonthAndUsesEntireCashPaymentForMinimum() {
        val debt = DebtItem(id = "loan", currentBalanceCents = testCents(400.0), minimumPaymentCents = testCents(100.0),
            dueDayOfMonth = 20, statementClosedEpochDay = day.minusDays(20).toEpochDay(),
            statementDueEpochDay = day.plusDays(5).toEpochDay())
        val earlierMonthPayment = SpendTransaction(id = "p1", title = "Payment", amountCents = testCents(60.0),
            linkedDebtId = debt.id, debtBalanceReductionCents = 4000L,
            occurredAtMillis = time(day.minusDays(18)), entryType = TransactionEntryType.TRANSFER.name)
        val beforeClose = earlierMonthPayment.copy(id = "p0", amountCents = testCents(100.0), occurredAtMillis = time(day.minusDays(21)))
        val result = requireNotNull(PersonalCashPlan.debtMinimum(debt, listOf(earlierMonthPayment, beforeClose), asOf))
        assertEquals(4000L, result.remainingCents)
        assertEquals(day.plusDays(5), result.due)
        assertTrue(result.statementBased)
        assertEquals(4000L, PersonalCashPlan.debtReductionCents(6000L, 4000L))
        assertEquals(6000L, PersonalCashPlan.debtReductionCents(6000L, null))
        assertTrue(runCatching { PersonalCashPlan.debtReductionCents(6000L, 6001L) }.isFailure)
        val reference = PersonalCashPlan.debtReferences(listOf(debt), listOf(earlierMonthPayment), asOf, day.plusDays(15)).single()
        assertEquals(4000L, reference.source.amountCents)
        assertEquals(day.plusDays(5), reference.date)
    }

    @Test fun expiredPaidStatementNeverCertifiesNextStatementPaid() {
        val debt = DebtItem(id = "debt", currentBalanceCents = testCents(400.0), minimumPaymentCents = testCents(50.0),
            dueDayOfMonth = 10, statementClosedEpochDay = day.minusDays(25).toEpochDay(),
            statementDueEpochDay = day.minusDays(5).toEpochDay())
        val payment = SpendTransaction(id = "paid", title = "Payment", amountCents = testCents(50.0),
            linkedDebtId = debt.id, occurredAtMillis = time(day.minusDays(8)))
        val minimum = requireNotNull(PersonalCashPlan.debtMinimum(debt, listOf(payment), asOf))
        assertTrue(minimum.refreshNeeded)
        assertFalse(minimum.statementBased)
        assertEquals(5000L, minimum.remainingCents)
    }

    @Test fun uncoveredSavingsProtectsCashWithoutCountingSavingsAccountsTwice() {
        val goals = listOf(SavingsGoal(id = "g1", currentAmountCents = testCents(200.0)), SavingsGoal(id = "g2", currentAmountCents = testCents(100.0)))
        val savings = CashAccount(id = "savings", accountType = "SAVINGS", balanceCents = testCents(250.0), lastReconciledAtMillis = asOf)
        assertEquals(5000L, PersonalCashPlan.uncoveredSavingsCents(goals, listOf(savings), asOf))
        assertEquals(30000L, PersonalCashPlan.uncoveredSavingsCents(goals,listOf(savings.copy(lastReconciledAtMillis = time(day.minusDays(8)))),asOf))
        assertEquals(0L, PersonalCashPlan.uncoveredSavingsCents(goals,listOf(savings.copy(balanceCents = testCents(400.0))),asOf))
        val position = PersonalCashPlan.Position(30000L,20000L,5000L,10,earmarkedCents = 5000L)
        assertEquals(15000L, position.availableCents)
        assertEquals(15000L, position.openingSpendableCents)
    }
}
