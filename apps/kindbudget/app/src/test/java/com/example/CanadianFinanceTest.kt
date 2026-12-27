package com.example

import com.example.finance.CanadianAccountType
import com.example.finance.CanadianFinancialAccount
import com.example.finance.CanadianFinancialContext
import com.example.finance.CanadianLocale
import com.example.finance.CanadianProvince
import com.example.finance.CanadianRegisteredPlanRules
import com.example.finance.CanadianSalesTax
import com.example.ui.components.evaluateAmountExpressionCents
import com.example.ui.components.parseCanadianAmountCents
import org.junit.Assert.*
import org.junit.Test
import java.math.BigDecimal
import java.time.LocalDate
import java.util.Locale

class CanadianFinanceTest {
    private val date = LocalDate.of(2026, 12, 19)

    @Test fun standardRatesCoverAllCanadianJurisdictionsAndExpire() {
        val expected = mapOf("AB" to "105.00", "BC" to "112.00", "MB" to "112.00",
            "NB" to "115.00", "NL" to "115.00", "NS" to "114.00", "NT" to "105.00",
            "NU" to "105.00", "ON" to "113.00", "PE" to "115.00", "QC" to "114.98",
            "SK" to "111.00", "YT" to "105.00")
        assertEquals(13, CanadianProvince.entries.size)
        CanadianProvince.entries.forEach { province ->
            val estimate = CanadianSalesTax.estimate(BigDecimal("100.00"), province, date)!!
            assertEquals(expected[province.name], estimate.total.toPlainString())
            assertEquals("ca-standard-sales-tax-2026.1", estimate.rate.source.ruleVersion)
        }
        assertNull(CanadianSalesTax.estimate(BigDecimal.TEN, null, date))
        assertNull(CanadianSalesTax.estimate(BigDecimal.TEN, CanadianProvince.ON, date.plusYears(1)))
        assertNull(CanadianProvince.fromCode("NY"))
        assertNull(CanadianProvince.fromCode(""))
    }

    @Test fun salesTaxRoundsComponentsToCents() {
        val estimate = CanadianSalesTax.estimate(BigDecimal("19.99"), CanadianProvince.QC, date)!!
        assertEquals(BigDecimal("1.00"), estimate.gstOrHst)
        assertEquals(BigDecimal("1.99"), estimate.provincialTax)
        assertEquals(BigDecimal("22.98"), estimate.total)
    }

    @Test fun statutoryReferenceLimitsNeverPretendToBePersonalRoom() {
        assertEquals(700_000L, CanadianRegisteredPlanRules.limitFor(CanadianAccountType.TFSA, date)!!.amountCents)
        assertEquals(800_000L, CanadianRegisteredPlanRules.limitFor(CanadianAccountType.FHSA, date)!!.amountCents)
        assertEquals(3_381_000L, CanadianRegisteredPlanRules.limitFor(CanadianAccountType.RRSP, date)!!.amountCents)
        assertNull(CanadianRegisteredPlanRules.limitFor(CanadianAccountType.TFSA, date.plusYears(1)))
        assertNull(CanadianRegisteredPlanRules.limitFor(CanadianAccountType.RDSP, date))
        assertEquals("CELIAPP", CanadianAccountType.FHSA.abbreviation(Locale.CANADA_FRENCH))
        assertEquals("CAD", CanadianFinancialAccount("a", "First home", CanadianAccountType.FHSA).currencyCode)
    }

    @Test fun cadFormattingAndDecimalParsingAreLocaleAware() {
        assertEquals(Locale.CANADA, CanadianLocale.current(Locale.US))
        assertEquals(Locale.CANADA_FRENCH, CanadianLocale.current(Locale.FRANCE))
        assertEquals("$1,234.56", CanadianLocale.formatCurrency(123456L, locale = Locale.US))
        assertTrue(CanadianLocale.formatCurrency(1250L, locale = Locale.CANADA_FRENCH).contains("12,50"))
        assertEquals(1250L, parseCanadianAmountCents("12,50", Locale.CANADA_FRENCH)!!)
        assertEquals(123456L, parseCanadianAmountCents("1\u202f234,56", Locale.CANADA_FRENCH)!!)
        assertEquals(1675L, evaluateAmountExpressionCents("12,50 + 4,25", Locale.CANADA_FRENCH)!!)
        assertEquals(100050L, parseCanadianAmountCents("1,000.50", Locale.CANADA)!!)
        assertNull(parseCanadianAmountCents("12,50", Locale.CANADA))
        assertNull(parseCanadianAmountCents("12 + 4", Locale.CANADA))
    }

    @Test fun aiContextSetsCanadianBoundaries() {
        assertTrue(CanadianFinancialContext.coachGuidance.contains("RDSP/REEI"))
        assertTrue(CanadianFinancialContext.coachGuidance.contains("not a tax rate"))
        assertTrue(CanadianFinancialContext.importGuidance.contains("foreign-currency"))
        assertTrue(CanadianFinancialContext.importGuidance.contains("not transactions"))
    }
}
