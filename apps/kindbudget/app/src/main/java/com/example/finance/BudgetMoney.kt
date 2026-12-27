package com.example.finance

import java.math.BigDecimal
import java.math.RoundingMode

/** Legacy Firestore amounts are CAD doubles. Round each record once, then calculate in cents. */
object BudgetMoney {
    fun cents(amount: Double): Long {
        require(amount.isFinite() && amount >= 0.0) { "Invalid recorded money amount." }
        return BigDecimal.valueOf(amount).movePointRight(2).setScale(0, RoundingMode.HALF_UP).longValueExact()
    }

    /** Signed cents for reading legacy doubles; each record is rounded once before exact-cent arithmetic. */
    fun signedCents(amount: Double): Long {
        require(amount.isFinite()) { "Invalid recorded money amount." }
        return BigDecimal.valueOf(amount).movePointRight(2).setScale(0, RoundingMode.HALF_UP).longValueExact()
    }

    /** Exact signed cents for newly written money; unlike [cents], legacy values are never rounded here. */
    fun exactSignedCents(amount: Double): Long {
        require(amount.isFinite()) { "Invalid recorded money amount." }
        val scaled = BigDecimal.valueOf(amount).movePointRight(2)
        require(scaled.stripTrailingZeros().scale() <= 0) { "Enter an amount with at most two decimal places." }
        return scaled.longValueExact()
    }

    fun nonNegativeCents(amount: Double): Long = exactSignedCents(amount).also {
        require(it >= 0L) { "Enter an amount of zero or more." }
    }

    fun positiveCents(amount: Double): Long = nonNegativeCents(amount).also {
        require(it > 0L) { "Enter a positive amount with at most two decimal places." }
    }

    fun dollars(cents: Long): Double = cents / 100.0
    fun sum(amounts: Iterable<Double>): Long = amounts.fold(0L) { total, amount ->
        Math.addExact(total, cents(amount))
    }


    /** Sums valid finite non-negative amounts in exact cents, skipping malformed legacy values. */
    fun sumSafe(amounts: Iterable<Double>): Long = amounts.fold(0L) { total, amount ->
        if (!amount.isFinite() || amount <= 0.0) total
        else Math.addExact(total, cents(amount))
    }

    /** Integer-exact floor percentage, avoiding floating-point truncation artifacts. */
    fun percentFloor(numeratorCents: Long, denominatorCents: Long): Int {
        if (denominatorCents <= 0L || numeratorCents <= 0L) return 0
        val pct = BigDecimal.valueOf(numeratorCents)
            .multiply(BigDecimal.valueOf(100L))
            .divideToIntegralValue(BigDecimal.valueOf(denominatorCents))
            .longValueExact()
        return pct.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    fun reserve(cents: Long, percent: Double): Long {
        require(percent.isFinite() && percent in 0.0..100.0) { "Invalid tax reserve percentage." }
        return BigDecimal.valueOf(cents).multiply(BigDecimal.valueOf(percent)).movePointLeft(2)
            .setScale(0, RoundingMode.CEILING).longValueExact()
    }

    /** Recorded income is informational: the spending plan already represents intended income. */
    fun remainder(plan: Long, expenses: Long, refunds: Long, bills: Long, tax: Long): Long {
        require(listOf(plan, expenses, refunds, bills, tax).all { it >= 0L })
        val net = (expenses - refunds).coerceAtLeast(0L)
        return Math.subtractExact(Math.subtractExact(Math.subtractExact(plan, net), bills), tax)
    }

    fun daily(remaining: Long, days: Int): Long = remaining.coerceAtLeast(0L) / days.coerceAtLeast(1)
}
