package com.example.finance

import java.math.BigDecimal
import java.math.RoundingMode

/** Exact fixed-point money helpers. Runtime monetary values are integer cents or basis points. */
object BudgetMoney {
    /** Exact signed cents for decimal input that does not fit in a Kotlin floating-point literal. */
    fun exactSignedCents(amount: BigDecimal): Long {
        val scaled = amount.movePointRight(2)
        require(scaled.stripTrailingZeros().scale() <= 0) { "Enter an amount with at most two decimal places." }
        return scaled.longValueExact()
    }

    fun nonNegativeCents(amount: BigDecimal): Long = exactSignedCents(amount).also {
        require(it >= 0L) { "Enter an amount of zero or more." }
    }

    fun positiveCents(amount: BigDecimal): Long = nonNegativeCents(amount).also {
        require(it > 0L) { "Enter a positive amount with at most two decimal places." }
    }

    /** Exact basis points: 25.25% is 2525 basis points. */
    fun exactBasisPoints(percent: BigDecimal): Long {
        val scaled = percent.movePointRight(2)
        require(scaled.stripTrailingZeros().scale() <= 0) { "Enter a percentage with at most two decimal places." }
        return scaled.longValueExact()
    }

    fun percentFromBasisPoints(basisPoints: Long): Double = basisPoints / 100.0

    fun dollars(cents: Long): Double = cents / 100.0
    /** Integer-exact floor percentage, avoiding floating-point truncation artifacts. */
    fun percentFloor(numeratorCents: Long, denominatorCents: Long): Int {
        if (denominatorCents <= 0L || numeratorCents <= 0L) return 0
        val pct = BigDecimal.valueOf(numeratorCents)
            .multiply(BigDecimal.valueOf(100L))
            .divideToIntegralValue(BigDecimal.valueOf(denominatorCents))
            .longValueExact()
        return pct.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    fun reserve(cents: Long, basisPoints: Long): Long {
        require(basisPoints in 0L..10_000L) { "Invalid tax reserve percentage." }
        return BigDecimal.valueOf(cents).multiply(BigDecimal.valueOf(basisPoints)).movePointLeft(4)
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
