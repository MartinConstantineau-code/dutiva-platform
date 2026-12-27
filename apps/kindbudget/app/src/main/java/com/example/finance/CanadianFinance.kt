package com.example.finance

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.NumberFormat
import java.time.LocalDate
import java.util.Currency
import java.util.Locale

/** Stable ISO 3166-2 subdivision suffixes; an unset preference remains unknown. */
enum class CanadianProvince(val englishName: String, val frenchName: String) {
    AB("Alberta", "Alberta"),
    BC("British Columbia", "Colombie-Britannique"),
    MB("Manitoba", "Manitoba"),
    NB("New Brunswick", "Nouveau-Brunswick"),
    NL("Newfoundland and Labrador", "Terre-Neuve-et-Labrador"),
    NS("Nova Scotia", "Nouvelle-Écosse"),
    NT("Northwest Territories", "Territoires du Nord-Ouest"),
    NU("Nunavut", "Nunavut"),
    ON("Ontario", "Ontario"),
    PE("Prince Edward Island", "Île-du-Prince-Édouard"),
    QC("Quebec", "Québec"),
    SK("Saskatchewan", "Saskatchewan"),
    YT("Yukon", "Yukon");

    fun displayName(locale: Locale = CanadianLocale.current()): String =
        if (locale.language == "fr") frenchName else englishName

    companion object {
        fun fromCode(code: String?): CanadianProvince? = entries.firstOrNull { it.name == code }
    }
}

/** Canadian formatting is independent of the device's default currency. */
object CanadianLocale {
    const val BASE_CURRENCY = "CAD"
    val english: Locale = Locale.CANADA
    val french: Locale = Locale.CANADA_FRENCH

    fun current(deviceLocale: Locale = Locale.getDefault()): Locale =
        if (deviceLocale.language == "fr") french else english

    /** Exact-cent presentation boundary; monetary calculations remain integer cents before this point. */
    fun formatCurrency(amountCents: Long, showCents: Boolean = true, locale: Locale = current()): String {
        val digits = if (showCents) 2 else 0
        return NumberFormat.getCurrencyInstance(current(locale)).apply {
            currency = Currency.getInstance(BASE_CURRENCY)
            minimumFractionDigits = digits
            maximumFractionDigits = digits
        }.format(BigDecimal.valueOf(amountCents, 2))
    }
}

/** Product vocabulary, not account eligibility, holdings, or calculated contribution room. */
enum class CanadianAccountType(
    val englishAbbreviation: String,
    val frenchAbbreviation: String,
    val englishName: String,
    val frenchName: String,
    val description: String,
    val frenchDescription: String
) {
    TFSA("TFSA", "CELI", "Tax-Free Savings Account", "Compte d’épargne libre d’impôt",
        "Tax-free savings and qualified investments; contributions are not deductible.",
        "Épargne et placements admissibles à l’abri de l’impôt; les cotisations ne sont pas déductibles."),
    FHSA("FHSA", "CELIAPP", "First Home Savings Account", "Compte d’épargne libre d’impôt pour l’achat d’une première propriété",
        "Eligible first-home savings with generally deductible contributions and qualifying tax-free withdrawals.",
        "Épargne admissible pour une première habitation; cotisations généralement déductibles et retraits admissibles non imposables."),
    RRSP("RRSP", "REER", "Registered Retirement Savings Plan", "Régime enregistré d’épargne-retraite",
        "Retirement savings; deductions depend on personal deduction room. Most withdrawals are taxable.",
        "Épargne-retraite; les déductions dépendent du maximum déductible personnel. La plupart des retraits sont imposables."),
    RESP("RESP", "REEE", "Registered Education Savings Plan", "Régime enregistré d’épargne-études",
        "Education savings with eligible grants and separate rules for withdrawals.",
        "Épargne-études avec subventions admissibles et règles de retrait particulières."),
    RDSP("RDSP", "REEI", "Registered Disability Savings Plan", "Régime enregistré d’épargne-invalidité",
        "Long-term savings for eligible people with disabilities; grants and bonds may be available.",
        "Épargne à long terme pour les personnes handicapées admissibles; des subventions et des bons peuvent être offerts."),
    RRIF("RRIF", "FERR", "Registered Retirement Income Fund", "Fonds enregistré de revenu de retraite",
        "Retirement income with minimum withdrawal requirements.",
        "Revenu de retraite avec exigences de retrait minimal."),
    LIRA("LIRA", "CRI", "Locked-In Retirement Account", "Compte de retraite immobilisé",
        "Locked-in pension savings subject to the applicable pension jurisdiction.",
        "Épargne-retraite immobilisée assujettie aux règles de la juridiction applicable."),
    LIF("LIF", "FRV", "Life Income Fund", "Fonds de revenu viager",
        "Retirement income from locked-in funds; rules depend on pension jurisdiction.",
        "Revenu de retraite provenant de fonds immobilisés; les règles dépendent de la juridiction applicable."),
    NON_REGISTERED("Non-registered", "Non enregistré", "Non-registered investment account", "Compte de placement non enregistré",
        "Taxable investment account; tax treatment depends on the transaction and income type.",
        "Compte de placement imposable; le traitement fiscal dépend de l’opération et du type de revenu."),
    CHEQUING("Chequing", "Chèques", "Chequing account", "Compte-chèques",
        "Everyday banking and payments.",
        "Opérations bancaires et paiements courants."),
    SAVINGS("Savings", "Épargne", "Savings account", "Compte d’épargne",
        "Cash savings; interest may be taxable outside a registered plan.",
        "Épargne en espèces; les intérêts peuvent être imposables hors d’un régime enregistré.");

    fun abbreviation(locale: Locale = CanadianLocale.current()): String =
        if (locale.language == "fr") frenchAbbreviation else englishAbbreviation

    fun displayName(locale: Locale = CanadianLocale.current()): String =
        if (locale.language == "fr") frenchName else englishName

    fun explanation(locale: Locale = CanadianLocale.current()): String =
        if (locale.language == "fr") frenchDescription else description
}

/** Domain foundation only; persistence and full account/contribution tracking are a later phase. */
data class CanadianFinancialAccount(
    val id: String,
    val name: String,
    val type: CanadianAccountType,
    val currencyCode: String = CanadianLocale.BASE_CURRENCY
) {
    init {
        require(id.isNotBlank() && name.isNotBlank())
        Currency.getInstance(currencyCode)
    }
}

data class TaxRuleSource(
    val ruleVersion: String,
    val validFrom: LocalDate,
    val validUntil: LocalDate,
    val verifiedOn: LocalDate,
    val officialUrl: String
) {
    fun covers(date: LocalDate): Boolean = !date.isBefore(validFrom) && !date.isAfter(validUntil)
}

data class StandardSalesTaxRate(
    val gstOrHstPercent: BigDecimal,
    val provincialPercent: BigDecimal,
    val provincialLabel: String?,
    val isHst: Boolean,
    val source: TaxRuleSource
)

data class StandardSalesTaxEstimate(
    val subtotal: BigDecimal,
    val gstOrHst: BigDecimal,
    val provincialTax: BigDecimal,
    val rate: StandardSalesTaxRate
) {
    val total: BigDecimal get() = subtotal + gstOrHst + provincialTax
}

/**
 * Standard-rate consumer purchase estimates only. No item classification, exemptions, rebates,
 * special taxes or place-of-supply determination. Never silently use an expired rate.
 * CRA's table verified 2026-12-19; snapshot intentionally restricted to calendar 2026.
 */
object CanadianSalesTax {
    val source = TaxRuleSource(
        "ca-standard-sales-tax-2026.1", LocalDate.of(2026, 1, 1), LocalDate.of(2026, 12, 31),
        LocalDate.of(2026, 12, 19),
        "https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/gst-hst-businesses/charge-collect-which-rate/calculator.html"
    )

    private fun rate(gst: String, pst: String = "0", label: String? = null, hst: Boolean = false) =
        StandardSalesTaxRate(BigDecimal(gst), BigDecimal(pst), label, hst, source)

    private val rates = mapOf(
        CanadianProvince.AB to rate("5"),
        CanadianProvince.BC to rate("5", "7", "PST"),
        CanadianProvince.MB to rate("5", "7", "RST"),
        CanadianProvince.NB to rate("15", hst = true),
        CanadianProvince.NL to rate("15", hst = true),
        CanadianProvince.NS to rate("14", hst = true),
        CanadianProvince.NT to rate("5"),
        CanadianProvince.NU to rate("5"),
        CanadianProvince.ON to rate("13", hst = true),
        CanadianProvince.PE to rate("15", hst = true),
        CanadianProvince.QC to rate("5", "9.975", "QST"),
        CanadianProvince.SK to rate("5", "6", "PST"),
        CanadianProvince.YT to rate("5")
    )

    fun standardRate(province: CanadianProvince?, date: LocalDate): StandardSalesTaxRate? =
        if (source.covers(date)) province?.let { rates[it] } else null

    fun estimate(subtotal: BigDecimal, province: CanadianProvince?, date: LocalDate): StandardSalesTaxEstimate? {
        require(subtotal.signum() >= 0) { "Subtotal must not be negative" }
        val rate = standardRate(province, date) ?: return null
        val net = subtotal.setScale(2, RoundingMode.HALF_UP)
        fun tax(percent: BigDecimal): BigDecimal =
            net.multiply(percent).movePointLeft(2).setScale(2, RoundingMode.HALF_UP)
        return StandardSalesTaxEstimate(net, tax(rate.gstOrHstPercent), tax(rate.provincialPercent), rate)
    }
}

/** Explicit distinction between statutory limits and a user's verified personal room. */
data class RegisteredPlanAnnualLimit(
    val accountType: CanadianAccountType,
    val amountCents: Long,
    val description: String,
    val source: TaxRuleSource
)

object CanadianRegisteredPlanRules {
    private fun source(version: String, url: String) = TaxRuleSource(
        version, LocalDate.of(2026, 1, 1), LocalDate.of(2026, 12, 31), LocalDate.of(2026, 12, 19), url
    )

    private val limits = listOf(
        RegisteredPlanAnnualLimit(CanadianAccountType.TFSA, 700_000L, "Annual dollar limit, not personal room",
            source("ca-tfsa-2026.1", "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/tax-free-savings-account/contributing/calculate-room.html")),
        RegisteredPlanAnnualLimit(CanadianAccountType.FHSA, 800_000L, "Participation room in the year the first FHSA is opened",
            source("ca-fhsa-2026.1", "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account/contributing-your-fhsa.html")),
        RegisteredPlanAnnualLimit(CanadianAccountType.RRSP, 3_381_000L, "Annual dollar ceiling, not personal deduction limit or contribution room",
            source("ca-rrsp-2026.1", "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/contributing-a-rrsp-prpp/contributions-affect-your-rrsp-prpp-deduction-limit.html"))
    )

    fun limitFor(type: CanadianAccountType, date: LocalDate): RegisteredPlanAnnualLimit? =
        limits.firstOrNull { it.accountType == type && it.source.covers(date) }
}

/** Shared safety/locale contract for both AI paths; reference data is not a personalized assessment. */
object CanadianFinancialContext {
    val coachGuidance = """
        KindBudget is Canadian-first. Use CAD as the base currency and Canadian English or French
        matching the user's language. Do not assume province, residency or disability eligibility.
        Understand TFSA/CELI, FHSA/CELIAPP, RRSP/REER, RESP/REEE, RDSP/REEI, RRIF/FERR,
        LIRA/CRI, LIF/FRV and non-registered accounts. Distinguish account wrappers from securities.
        Track contributions, investment transfers, income, refunds and spending as distinct concepts.
        Understand federal/provincial income tax, GST/HST/PST/QST, CPP/QPP, EI/QPIP,
        CRA and Revenu Québec; T4, T4A, T3, T5, T5008, T2125, T2201 and Relevé slips.
        A tax reserve chosen by the user is a budgeting estimate, not a tax rate or refund forecast.
        Distinguish tax deductions from credits; a tagged receipt is not proof of eligibility.
        Never invent contribution room, current rates, relevant eligibility, returns or foreign exchange.
        When exact or current rules are needed, direct the user to the relevant official CRA,
        Revenu Québec, provincial regulator, CSA/CIRO or benefits source; disclose date and uncertainty.
        Provide financial education, not individualized securities recommendations, tax filing
        decisions, or execution of trades. Explain RDSP and disability benefits only when relevant;
        no diagnosis alone guarantees eligibility. Never treat savings deposits as securities trades.
        Explain investment risk and distinguish CDIC deposit insurance and CIPF insolvency coverage
        from market loss protection. Explain that account wrappers and underlying investments differ;
        check qualified/prohibited investment rules, registration with CSA/provincial regulators,
        CIRO and applicable fees. Do not invent an investment return, registration or protection.
        Understand Canadian fixed-rate mortgage conventions, term vs amortization, mortgage insurance,
        stress-test rules, closing costs and first-home FHSA/HBP eligibility. Do not judge mortgage
        approval or affordability from loan payments alone. Distinguish HBP repayments from contributions.
        Understand CPP, QPP, OAS, GIS, employer pensions, RRSP/RRIF and TFSA withdrawals; never add
        theoretical benefit maximums or assume entitlement, tax-free cash, inflation or sustainable withdrawals.
        Use the user's own confirmed estimates and explicitly distinguish gross resources from take-home cash.
        Refer users to the optional Canadian planning tools; they do not have direct access to saved
        registered contribution activity or private planning inputs. Never request SINs or tax document images.
        Keep guidance calm, plain-language, brief and nonjudgmental. Give one manageable next action;
        offer details only if useful. Ask at most one relevant clarifying question at a time.
    """.trimIndent()

    val importGuidance = """
        Canadian base currency is CAD. Keep exact observed merchant, currency, amount and date.
        Do not convert or import explicitly foreign-currency amounts into a CAD-only ledger without
        a documented CAD amount. Mention omitted foreign/ambiguous items in the review summary.
        Do not infer employment or business expense deductibility from a merchant or category alone.
        A receipt may be marked for user review only, not treated as an approved deduction.
        Recognize Canadian tax slips, Québec relevés, assessments, T2201, T2125, contribution receipts
        and registered-account statements as documents, not transactions: never log their reported amounts
        as spending, contributions or fresh income. If a private tax or account document is detected,
        return no transaction, income, savings, bill, or debt drafts for the identified document and
        explain that it belongs in the local private document check. Do not treat account balances as deposits.
        Registered-account transfers, credit card payments and internal transfers are not expenses.
        If the schema cannot safely represent an item, omit it and explain it in the review summary.
        Set untaxed-income flag only if the document explicitly supports it; otherwise do not assume.
    """.trimIndent()
}
