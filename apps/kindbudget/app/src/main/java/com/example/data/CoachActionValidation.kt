package com.example.data

import com.example.finance.BudgetMoney
import java.math.BigDecimal
import java.math.RoundingMode

/** Firestore Coach cards have a common $1,000,000 maximum. Never silently clamp or round. */
fun parseCoachAmount(raw: String): Long? {
    val clean = raw.trim().replace(',', '.')
    if (!clean.matches(Regex("[0-9]{1,8}(\\.[0-9]{1,2})?"))) return null
    return runCatching {
        BigDecimal(clean).movePointRight(2).setScale(0, RoundingMode.UNNECESSARY).longValueExact()
    }.getOrNull()?.takeIf { it in 1L..100_000_000L }
}

fun exactCoachCents(amount: Double): Long? = runCatching {
    BigDecimal.valueOf(amount).movePointRight(2).setScale(0, RoundingMode.UNNECESSARY).longValueExact()
}.getOrNull()?.takeIf { it in 1L..100_000_000L }

/** Existing records can be zero or exceed the proposal cap, but must still be exact cents. */
fun exactStoredCoachCents(amount: Double): Long? = runCatching {
    BigDecimal.valueOf(amount).movePointRight(2).setScale(0, RoundingMode.UNNECESSARY).longValueExact()
}.getOrNull()?.takeIf { it in 0L..1_000_000_000L }

data class CoachTarget(val id: String, val name: String, val expectedCents: Long? = null)

data class CoachConfirmation(
    val messageId: String,
    val type: CoachActionType,
    val title: String,
    val amountCents: Long,
    val proposedCategory: String,
    val target: CoachTarget,
    val coolingHours: Long = 24,
    val accountId: String? = null,
    val accountName: String? = null
) {
    val amount: Double get() = BudgetMoney.dollars(amountCents)

    fun validate(): CoachConfirmation {
        require(messageId.matches(Regex("[a-zA-Z0-9_-]{1,122}")))
        require(amountCents in 1L..100_000_000L)
        require(title.isNotBlank() && title.length <= 80)
        require(proposedCategory.isNotBlank() && proposedCategory.length <= 40)
        require(target.id.matches(Regex("[a-zA-Z0-9_-]{1,128}")))
        require(target.name.isNotBlank() && target.name.length <= (if (type == CoachActionType.SAVINGS_DEPOSIT) 60 else 40))
        if (type == CoachActionType.UPDATE_MONTHLY_BUDGET) require(target.id == "incomeBaselineMonthly")
        if (type in listOf(CoachActionType.SAVINGS_DEPOSIT, CoachActionType.UPDATE_BUCKET_LIMIT, CoachActionType.UPDATE_MONTHLY_BUDGET)) {
            require(requireNotNull(target.expectedCents) >= 0)
        }
        if (type == CoachActionType.SAVINGS_DEPOSIT) {
            require(requireNotNull(target.expectedCents) <= 1_000_000_000L - amountCents)
        }
        if (type == CoachActionType.IMPULSE_PAUSE) require(coolingHours in 1L..168L)
        if (accountId != null || accountName != null) {
            require(type == CoachActionType.LOG_SPEND)
            require(accountId != null && accountId.matches(Regex("[a-zA-Z0-9_-]{1,128}")))
            require(!accountName.isNullOrBlank() && accountName.length <= 60)
        }
        return this
    }
}

data class CoachActionReceipt(
    val id: String,
    val occurredAtMillis: Long,
    val savingsMajorMilestone: Long = 0,
    val savingsGoalCents: Long? = null,
    val accountBalanceDeltaCents: Long? = null
)

fun uniqueCoachTarget(targets: List<CoachTarget>, name: String): CoachTarget? =
    targets.filter { it.name.equals(name.trim(), ignoreCase = true) }.distinctBy { it.id }.singleOrNull()
