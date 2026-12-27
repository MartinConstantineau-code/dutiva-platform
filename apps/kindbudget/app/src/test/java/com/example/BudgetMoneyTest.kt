package com.example

import com.example.data.FinancialSnapshot
import com.example.data.FinancialSyncStatus
import com.example.finance.BudgetMoney
import org.junit.Assert.*
import org.junit.Test

class BudgetMoneyTest {
    @Test fun decimalRecordsAndConservativeDailyRounding() {
        assertEquals(30L, BudgetMoney.sum(listOf(0.10, 0.20)))
        assertEquals(101L, BudgetMoney.cents(1.005))
        assertEquals(33L, BudgetMoney.daily(100L, 3))
        assertEquals(1L, BudgetMoney.reserve(1L, 25.0))
        assertEquals(500L, BudgetMoney.remainder(1000, 300, 100, 200, 100))
        assertEquals(1000L, BudgetMoney.remainder(1000, 200, 400, 0, 0))
    }

    @Test fun malformedAmountsAndFractionalCentWritesAreRejected() {
        listOf(Double.NaN, Double.POSITIVE_INFINITY, -0.01).forEach {
            assertTrue(runCatching { BudgetMoney.cents(it) }.isFailure)
        }
        assertTrue(runCatching { BudgetMoney.positiveCents(1.001) }.isFailure)
        assertEquals(1L, BudgetMoney.positiveCents(0.01))
        assertEquals(0L, BudgetMoney.nonNegativeCents(0.0))
        assertEquals(-125L, BudgetMoney.exactSignedCents(-1.25))
        assertEquals(-101L, BudgetMoney.signedCents(-1.005))
        assertTrue(runCatching { BudgetMoney.exactSignedCents(-1.251) }.isFailure)
        assertTrue(runCatching { BudgetMoney.nonNegativeCents(-0.01) }.isFailure)
    }

    @Test fun pendingAndCachedDataAreNeverConfirmed() {
        val fresh = FinancialSnapshot(Unit, false, false)
        val cached = FinancialSnapshot(Unit, true, false)
        val pending = FinancialSnapshot(Unit, false, true)
        assertEquals(FinancialSyncStatus.CONFIRMED, FinancialSnapshot.status(fresh))
        assertEquals(FinancialSyncStatus.CACHED, FinancialSnapshot.status(fresh, cached))
        assertEquals(FinancialSyncStatus.PENDING, FinancialSnapshot.status(cached, pending))
    }
}
