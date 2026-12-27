package com.example

import com.example.data.FinancialSnapshot
import com.example.data.FinancialSyncStatus
import com.example.finance.BudgetMoney
import org.junit.Assert.*
import org.junit.Test

class BudgetMoneyTest {
    @Test fun decimalRecordsAndConservativeDailyRounding() {
        assertEquals(33L, BudgetMoney.daily(100L, 3))
        assertEquals(1L, BudgetMoney.reserve(1L, 2_500L))
        assertEquals(500L, BudgetMoney.remainder(1000, 300, 100, 200, 100))
        assertEquals(1000L, BudgetMoney.remainder(1000, 200, 400, 0, 0))
    }

    @Test fun malformedAmountsAndFractionalCentWritesAreRejected() {
        assertTrue(runCatching { BudgetMoney.positiveCents(java.math.BigDecimal("1.001")) }.isFailure)
        assertEquals(1L, BudgetMoney.positiveCents(java.math.BigDecimal("0.01")))
        assertEquals(0L, BudgetMoney.nonNegativeCents(java.math.BigDecimal("0.00")))
        assertEquals(-125L, BudgetMoney.exactSignedCents(java.math.BigDecimal("-1.25")))
        assertTrue(runCatching { BudgetMoney.exactSignedCents(java.math.BigDecimal("-1.251")) }.isFailure)
        assertTrue(runCatching { BudgetMoney.nonNegativeCents(java.math.BigDecimal("-0.01")) }.isFailure)
        assertEquals(2525L, BudgetMoney.exactBasisPoints(java.math.BigDecimal("25.25")))
        assertEquals(25.25, BudgetMoney.percentFromBasisPoints(2525L), 0.0001)
        assertTrue(runCatching { BudgetMoney.exactBasisPoints(java.math.BigDecimal("25.255")) }.isFailure)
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
