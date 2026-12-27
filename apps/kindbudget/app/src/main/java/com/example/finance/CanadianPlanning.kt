package com.example.finance

import java.math.BigDecimal
import java.math.RoundingMode
import kotlin.math.expm1
import kotlin.math.ln1p

object CanadianMortgagePlanning {
    const val RULE_YEAR = 2026
    const val CHECKED_ON = "2026-12-19"
    const val DOWN_PAYMENT_URL = "https://www.canada.ca/en/financial-consumer-agency/services/mortgages/down-payment.html"
    const val QUALIFICATION_URL = "https://www.osfi-bsif.gc.ca/en/supervision/financial-institutions/banks/minimum-qualifying-rate-uninsured-mortgages"
    const val HBP_URL = "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/what-home-buyers-plan.html"

    /** Published standard minimum for a Canadian home purchase; lender/insurer may require more. */
    fun standardMinimumDownPayment(priceCents: Long, ruleYear: Int): Long? {
        if (ruleYear != RULE_YEAR || priceCents !in 1..MAX_REGISTERED_CENTS) return null
        val price = BigDecimal.valueOf(priceCents)
        val boundary = 50_000_000L
        val ceiling = 150_000_000L
        val raw = when {
            priceCents >= ceiling -> price.multiply(BigDecimal("0.20"))
            priceCents <= boundary -> price.multiply(BigDecimal("0.05"))
            else -> BigDecimal.valueOf(boundary).multiply(BigDecimal("0.05"))
                .add(BigDecimal.valueOf(priceCents - boundary).multiply(BigDecimal("0.10")))
        }
        return raw.setScale(0, RoundingMode.CEILING).longValueExact()
    }

    /** Fixed nominal annual rate compounded twice yearly, monthly payments in arrears.
     * No lender, premium, property tax, fees, insurance or renewal assumptions. */
    fun monthlyPrincipalAndInterest(principalCents: Long, annualRatePercent: BigDecimal, amortizationYears: Int): Long? {
        if (principalCents !in 0..MAX_REGISTERED_CENTS || annualRatePercent < BigDecimal.ZERO ||
            annualRatePercent > BigDecimal("30") || amortizationYears !in 1..40
        ) return null
        if (principalCents == 0L) return 0L
        val months = amortizationYears * 12
        val rate = annualRatePercent.toDouble() / 200.0
        val monthly = expm1(ln1p(rate) / 6.0)
        val payment = if (monthly == 0.0) principalCents.toDouble() / months
            else principalCents * monthly / -expm1(-months * ln1p(monthly))
        if (!payment.isFinite() || payment < 0) return null
        return BigDecimal.valueOf(payment).setScale(0, RoundingMode.HALF_UP).longValueExact()
    }
}

data class RetirementResources(val totalCents: Long, val unfilledCents: Long, val aboveTargetCents: Long)

object CanadianRetirementPlanning {
    /** All entries are monthly cash inflows in the same dollar basis, before any tax/benefit adjustment.
     * A missing entry is unknown and excluded, never inferred to be zero personal entitlement. */
    fun compare(targetCents: Long, knownMonthlySources: List<Long?>): RetirementResources? {
        if (targetCents !in 1..MAX_REGISTERED_CENTS || knownMonthlySources.none { it != null } ||
            knownMonthlySources.any { it != null && it !in 0..MAX_REGISTERED_CENTS }) return null
        val total = runCatching { knownMonthlySources.filterNotNull().fold(0L) { sum, value -> Math.addExact(sum, value) } }
            .getOrNull() ?: return null
        return RetirementResources(total, (targetCents - total).coerceAtLeast(0), (total - targetCents).coerceAtLeast(0))
    }
}
