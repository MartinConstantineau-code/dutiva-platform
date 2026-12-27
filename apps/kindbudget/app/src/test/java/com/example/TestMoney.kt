package com.example

import com.example.finance.BudgetMoney
import java.math.BigDecimal

internal fun testCents(amount: Double): Long = BudgetMoney.exactSignedCents(BigDecimal(amount.toString()))
internal fun testCents(amount: Int): Long = amount.toLong() * 100L
internal fun testCents(amount: Long): Long = amount * 100L
internal fun testBasisPoints(percent: Double): Long = BudgetMoney.exactBasisPoints(BigDecimal(percent.toString()))
