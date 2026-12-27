package com.example.finance

import java.math.BigDecimal

data class IncomeBracket(val upperCad: Long?, val ratePercent: BigDecimal)

/** Published statutory base brackets only. No effective rate, total tax, credits or payroll estimates. */
object CanadianIncomeTax {
    const val YEAR = 2026
    const val VERIFIED_ON = "2026-12-19"
    const val CRA_URL = "https://www.canada.ca/en/revenue-agency/services/tax/individuals/tax-rates-brackets/current-year.html"
    const val QUEBEC_URL = "https://www.revenuquebec.ca/en/citizens/income-tax-return/completing-your-income-tax-return/income-tax-rates/"

    const val CRA_FR_URL = "https://www.canada.ca/fr/agence-revenu/services/impot/particuliers/taux-imposition-tranches-revenu/annee-en-cours.html"
    const val QUEBEC_FR_URL = "https://www.revenuquebec.ca/fr/citoyens/declaration-de-revenus/produire-votre-declaration-de-revenus/taux-dimposition/"

    private fun brackets(upper: List<Long>, rates: List<String>): List<IncomeBracket> {
        require(rates.size == upper.size + 1)
        return rates.mapIndexed { i, rate -> IncomeBracket(upper.getOrNull(i), rate.toBigDecimal()) }
    }

    private val federal = brackets(listOf(58523, 117045, 181440, 258482), listOf("14", "20.5", "26", "29", "33"))
    private val regional = mapOf(
        CanadianProvince.AB to brackets(listOf(61200, 154259, 185111, 246813, 370220), listOf("8", "10", "12", "13", "14", "15")),
        CanadianProvince.BC to brackets(listOf(50363, 100728, 115648, 140430, 190405, 265545), listOf("5.6", "7.7", "10.5", "12.29", "14.7", "16.8", "20.5")),
        CanadianProvince.MB to brackets(listOf(47564, 101200), listOf("10.8", "12.75", "17.4")),
        CanadianProvince.NB to brackets(listOf(52333, 104666, 193861), listOf("9.4", "14", "16", "19.5")),
        CanadianProvince.NL to brackets(listOf(44678, 89354, 159528, 223340, 285319, 570638, 1141275), listOf("8.7", "14.5", "15.8", "17.8", "19.8", "20.8", "21.3", "21.8")),
        CanadianProvince.NT to brackets(listOf(53003, 106009, 172346), listOf("5.9", "8.6", "12.2", "14.05")),
        CanadianProvince.NS to brackets(listOf(30995, 61991, 97417, 157124), listOf("8.79", "14.95", "16.67", "17.5", "21")),
        CanadianProvince.NU to brackets(listOf(55801, 111602, 181439), listOf("4", "7", "9", "11.5")),
        CanadianProvince.ON to brackets(listOf(53891, 107785, 150000, 220000), listOf("5.05", "9.15", "11.16", "12.16", "13.16")),
        CanadianProvince.PE to brackets(listOf(33928, 65820, 106890, 142520, 200000), listOf("9.5", "13.47", "16.6", "17.62", "19", "20")),
        CanadianProvince.QC to brackets(listOf(54345, 108680, 132245), listOf("14", "19", "24", "25.75")),
        CanadianProvince.SK to brackets(listOf(54532, 155805), listOf("10.5", "12.5", "14.5")),
        CanadianProvince.YT to brackets(listOf(58523, 117045, 181440, 500000), listOf("6.4", "9", "10.9", "12.8", "15"))
    )

    fun federalBrackets(year: Int): List<IncomeBracket>? = federal.takeIf { year == YEAR }
    fun regionalBrackets(province: CanadianProvince, year: Int): List<IncomeBracket>? = regional[province].takeIf { year == YEAR }

    fun rateAt(brackets: List<IncomeBracket>, taxableCents: Long): BigDecimal? {
        if (taxableCents < 0) return null
        return brackets.firstOrNull { it.upperCad == null || taxableCents <= it.upperCad * 100L }?.ratePercent
    }
}
