package com.example.data

import com.example.finance.BudgetMoney
import androidx.annotation.Keep
import com.google.firebase.Timestamp
import com.google.firebase.firestore.DocumentId
import com.google.firebase.firestore.IgnoreExtraProperties
import com.google.firebase.firestore.ServerTimestamp
import java.util.Calendar
import java.util.Locale
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.max
import kotlin.math.min

enum class CashAccountType(val label: String, val shortLabel: String) {
    CHEQUING("Chequing", "Chequing"),
    CREDIT_CARD("Credit Card", "Card"),
    SAVINGS("Savings", "Savings"),
    CASH("Cash", "Cash");

    val isLiability: Boolean
        get() = this == CREDIT_CARD

    val isLiquidSpendingCash: Boolean
        get() = this == CHEQUING || this == CASH

    companion object {
        fun fromRaw(raw: String?): CashAccountType =
            entries.firstOrNull { it.name.equals(raw, ignoreCase = true) } ?: CHEQUING
    }
}

@Keep
@IgnoreExtraProperties
data class CashAccount(
    @DocumentId val id: String = "",
    val userId: String = "",
    val name: String = "",
    val accountType: String = CashAccountType.CHEQUING.name,
    /**
     * For CHEQUING, SAVINGS, CASH: current positive cash balance on hand (may be negative for overdraft).
     * For CREDIT_CARD: positive balance is the amount owed; negative balance is an issuer credit from refunds or overpayment.
     */
    val balance: Double = 0.0,
    val creditLimit: Double = 0.0,
    val defaultAccount: Boolean = false,
    val lastReconciledAtMillis: Long = 0L,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun parsedType(): CashAccountType = CashAccountType.fromRaw(accountType)
}

data class AccountSummary(
    val totalLiquidCash: Double,
    val totalSavingsCash: Double,
    val totalCreditCardOwed: Double,
    val creditCardPayoffReserve: Double,
    val creditCardShortfall: Double,
    val netSpendableCash: Double
) {
    val hasCreditCardBalance: Boolean get() = totalCreditCardOwed > 0.005
    val isCreditCardCovered: Boolean get() = creditCardShortfall <= 0.005
    val coverageFraction: Float
        get() = if (totalCreditCardOwed <= 0.005) 1f
        else (creditCardPayoffReserve / totalCreditCardOwed).toFloat().coerceIn(0f, 1f)
}

fun computeAccountSummary(accounts: List<CashAccount>): AccountSummary {
    var liquidCents = 0L
    var savingsCents = 0L
    var ccOwedCents = 0L
    for (account in accounts) {
        if (!account.balance.isFinite()) continue
        val cents = BudgetMoney.signedCents(account.balance)
        when (account.parsedType()) {
            CashAccountType.CHEQUING, CashAccountType.CASH -> liquidCents += cents
            CashAccountType.SAVINGS -> savingsCents += cents
            CashAccountType.CREDIT_CARD -> ccOwedCents += cents.coerceAtLeast(0L)
        }
    }
    val positiveLiquidCents = liquidCents.coerceAtLeast(0L)
    val reserveCents = min(positiveLiquidCents, ccOwedCents)
    val shortfallCents = (ccOwedCents - positiveLiquidCents).coerceAtLeast(0L)
    val netSpendableCents = liquidCents - ccOwedCents
    return AccountSummary(
        totalLiquidCash = BudgetMoney.dollars(liquidCents),
        totalSavingsCash = BudgetMoney.dollars(savingsCents),
        totalCreditCardOwed = BudgetMoney.dollars(ccOwedCents),
        creditCardPayoffReserve = BudgetMoney.dollars(reserveCents),
        creditCardShortfall = BudgetMoney.dollars(shortfallCents),
        netSpendableCash = BudgetMoney.dollars(netSpendableCents)
    )
}

/**
 * Returns the updated balance for [account] after logging a transaction of [amount] with [entryType].
 * - Liquid/Savings accounts: EXPENSE / TRANSFER decreases balance; INCOME / REFUND increases balance.
 * - Credit Card accounts: EXPENSE increases the signed balance; REFUND / INCOME / TRANSFER decreases it.
 *   Negative credit-card balances are preserved as issuer credits rather than silently erased.
 */
fun transactionAccountBalanceDeltaCents(
    account: CashAccount,
    amount: Double,
    entryType: TransactionEntryType
): Long {
    val amountCents = BudgetMoney.cents(amount)
    val balanceCents = BudgetMoney.signedCents(account.balance)
    val updatedCents = if (account.parsedType().isLiability) {
        when (entryType) {
            TransactionEntryType.EXPENSE -> balanceCents + amountCents
            TransactionEntryType.REFUND, TransactionEntryType.INCOME, TransactionEntryType.TRANSFER ->
                balanceCents - amountCents
        }
    } else {
        when (entryType) {
            TransactionEntryType.EXPENSE, TransactionEntryType.TRANSFER -> balanceCents - amountCents
            TransactionEntryType.REFUND, TransactionEntryType.INCOME -> balanceCents + amountCents
        }
    }
    return updatedCents - balanceCents
}

fun applyTransactionToAccountBalance(
    account: CashAccount,
    amount: Double,
    entryType: TransactionEntryType
): Double = BudgetMoney.dollars(
    BudgetMoney.signedCents(account.balance) + transactionAccountBalanceDeltaCents(account, amount, entryType)
)

fun reverseTransactionAccountDelta(account: CashAccount, deltaCents: Long): Double =
    BudgetMoney.dollars(BudgetMoney.signedCents(account.balance) - deltaCents)

/** Whether a stored entry still participates in the account's post-reconciliation balance. */
fun transactionHasPostReconciliationBalanceEffect(account: CashAccount, transaction: SpendTransaction): Boolean =
    transaction.accountBalanceDeltaCents != null && transaction.occurredAtMillis > account.lastReconciledAtMillis

data class EditedTransactionAccountState(
    val nextDeltaCents: Long?,
    val nextBalance: Double?
)

/**
 * Plans the exact account effect of editing a transaction across a reconciliation cutoff.
 * A missing legacy delta is never inferred. Moving a pre-reconciliation entry into the
 * post-reconciliation period is the one case where a new delta is known to be required.
 */
fun planEditedTransactionAccountState(
    account: CashAccount,
    existing: SpendTransaction,
    exactAmount: Double,
    entryType: TransactionEntryType,
    requestedOccurredAtMillis: Long?
): EditedTransactionAccountState {
    val cutoff = account.lastReconciledAtMillis
    val effectiveOccurredAt = requestedOccurredAtMillis?.takeIf { it > 0L } ?: existing.occurredAtMillis
    val previousDelta = existing.accountBalanceDeltaCents
    val hadBalanceEffect = previousDelta != null && existing.occurredAtMillis > cutoff
    val reversedBalance = if (hadBalanceEffect) {
        reverseTransactionAccountDelta(account, previousDelta)
    } else account.balance
    val reversedAccount = account.copy(balance = reversedBalance)
    val canEstablishEffect = previousDelta != null || existing.occurredAtMillis <= cutoff
    val nextDelta = if (effectiveOccurredAt > cutoff && canEstablishEffect) {
        transactionAccountBalanceDeltaCents(reversedAccount, exactAmount, entryType)
    } else null
    val nextBalance = if (hadBalanceEffect || nextDelta != null) {
        BudgetMoney.dollars(BudgetMoney.signedCents(reversedAccount.balance) + (nextDelta ?: 0L))
    } else null
    return EditedTransactionAccountState(nextDelta, nextBalance)
}

private fun reminderMatchName(raw: String): String =
    raw.trim().lowercase(Locale.US).replace(Regex("\\s+"), " ")

/**
 * Finds one unambiguous monthly Radar reminder for an exact recurring-bill occurrence.
 * Matching is deliberately conservative: same normalized visible name, exact cents,
 * and same calendar due day. Duplicate candidates are never inferred.
 */
fun findExactBillReminderMatch(
    reminders: List<SubscriptionReminder>,
    title: String,
    amount: Double,
    dueAtMillis: Long
): SubscriptionReminder? {
    if (title.isBlank() || dueAtMillis <= 0L) return null
    val amountCents = runCatching { BudgetMoney.exactSignedCents(amount) }.getOrNull()
        ?.takeIf { it > 0L } ?: return null
    val wantedName = reminderMatchName(title)
    val dueDay = localDayOfMonth(dueAtMillis)
    return reminders.filter { reminder ->
        !reminder.isFreeTrial &&
            reminder.dueDayOfMonth.toInt() == dueDay &&
            reminderMatchName(reminder.name) == wantedName &&
            runCatching { BudgetMoney.exactSignedCents(reminder.amount) }.getOrNull() == amountCents
    }.singleOrNull()
}

enum class RecurringCadence(val label: String, val shortLabel: String) {
    WEEKLY("Weekly", "Weekly"),
    BIWEEKLY("Every 2 weeks", "Biweekly"),
    SEMIMONTHLY("Twice a month (1st & 15th)", "Semi-mo"),
    MONTHLY("Monthly", "Monthly");

    companion object {
        fun fromRaw(raw: String?): RecurringCadence =
            entries.firstOrNull { it.name.equals(raw, ignoreCase = true) } ?: MONTHLY
    }
}

@Keep
@IgnoreExtraProperties
data class RecurringRule(
    @DocumentId val id: String = "",
    val userId: String = "",
    val title: String = "",
    val amount: Double = 0.0,
    val entryType: String = TransactionEntryType.EXPENSE.name,
    val categoryId: String = "",
    val categoryName: String = "General",
    val accountId: String = "",
    val cadence: String = RecurringCadence.MONTHLY.name,
    val nextDueAtMillis: Long = 0L,
    val autoLogEnabled: Boolean = false,
    val active: Boolean = true,
    val lastLoggedPeriodKey: String = "",
    val anchorDayOfMonth: Int = 0,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun parsedEntryType(): TransactionEntryType = TransactionEntryType.fromRaw(entryType)
    fun parsedCadence(): RecurringCadence = RecurringCadence.fromRaw(cadence)
}

fun recurringPeriodKey(dueMillis: Long): String {
    val cal = Calendar.getInstance().apply { timeInMillis = dueMillis }
    return "%04d-%02d-%02d".format(
        Locale.US,
        cal.get(Calendar.YEAR),
        cal.get(Calendar.MONTH) + 1,
        cal.get(Calendar.DAY_OF_MONTH)
    )
}

fun startOfLocalDayMillis(timeMillis: Long): Long {
    val cal = Calendar.getInstance().apply {
        timeInMillis = timeMillis
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }
    return cal.timeInMillis
}

fun noonOfLocalDayMillis(year: Int, monthOneBased: Int, dayOfMonth: Int): Long {
    val cal = Calendar.getInstance().apply {
        set(Calendar.YEAR, year)
        set(Calendar.MONTH, (monthOneBased - 1).coerceIn(0, 11))
        val maxDay = getActualMaximum(Calendar.DAY_OF_MONTH)
        set(Calendar.DAY_OF_MONTH, dayOfMonth.coerceIn(1, maxDay))
        set(Calendar.HOUR_OF_DAY, 12)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }
    return cal.timeInMillis
}

fun localDayOfMonth(timeMillis: Long): Int =
    Calendar.getInstance().apply { timeInMillis = timeMillis }.get(Calendar.DAY_OF_MONTH)

fun recurrenceAnchorDay(rule: RecurringRule): Int =
    rule.anchorDayOfMonth.takeIf { it in 1..31 } ?: localDayOfMonth(rule.nextDueAtMillis)

fun localDayDifference(startMillis: Long, endMillis: Long): Int {
    val zone = ZoneId.systemDefault()
    val start = Instant.ofEpochMilli(startMillis).atZone(zone).toLocalDate()
    val end = Instant.ofEpochMilli(endMillis).atZone(zone).toLocalDate()
    return ChronoUnit.DAYS.between(start, end).toInt()
}

/**
 * Advances [currentDueMillis] by one [cadence] interval, preserving local noon to avoid DST drift.
 * Monthly rules keep the original anchor day across short months when it is known.
 */
fun advanceNextDueMillis(currentDueMillis: Long, cadence: RecurringCadence, anchorDayOfMonth: Int = 0): Long {
    val cal = Calendar.getInstance().apply {
        timeInMillis = currentDueMillis
        set(Calendar.HOUR_OF_DAY, 12)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }
    when (cadence) {
        RecurringCadence.WEEKLY -> cal.add(Calendar.DAY_OF_YEAR, 7)
        RecurringCadence.BIWEEKLY -> cal.add(Calendar.DAY_OF_YEAR, 14)
        RecurringCadence.SEMIMONTHLY -> {
            val day = cal.get(Calendar.DAY_OF_MONTH)
            if (day < 15) {
                cal.set(Calendar.DAY_OF_MONTH, 15)
            } else {
                cal.set(Calendar.DAY_OF_MONTH, 1)
                cal.add(Calendar.MONTH, 1)
            }
        }
        RecurringCadence.MONTHLY -> {
            val desiredDay = anchorDayOfMonth.takeIf { it in 1..31 } ?: cal.get(Calendar.DAY_OF_MONTH)
            cal.set(Calendar.DAY_OF_MONTH, 1)
            cal.add(Calendar.MONTH, 1)
            val maxDay = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
            cal.set(Calendar.DAY_OF_MONTH, min(desiredDay, maxDay))
        }
    }
    return cal.timeInMillis
}

data class NextPaydayInfo(
    val title: String,
    val amount: Double,
    val daysUntil: Int,
    val dueAtMillis: Long
)

/**
 * Finds the nearest upcoming active INCOME recurring rule and returns inclusive days until payday
 * (0 = today, 1 = tomorrow, etc.), or null if the user has not scheduled a recurring paycheck.
 */
fun findNextPayday(
    rules: List<RecurringRule>,
    nowMillis: Long = System.currentTimeMillis()
): NextPaydayInfo? {
    val todayStart = startOfLocalDayMillis(nowMillis)
    val paychecks = rules.filter {
        it.active &&
            it.parsedEntryType() == TransactionEntryType.INCOME &&
            it.nextDueAtMillis > 0L
    }
    if (paychecks.isEmpty()) return null
    val nearest = paychecks.mapNotNull { rule ->
        // Missed manual occurrences must not pin the next-payday countdown in the past.
        // Advance to the next occurrence due today or later without mutating the schedule.
        var effectiveDue = rule.nextDueAtMillis
        var iterations = 0
        while (startOfLocalDayMillis(effectiveDue) < todayStart && iterations < 240) {
            effectiveDue = advanceNextDueMillis(effectiveDue, rule.parsedCadence(), recurrenceAnchorDay(rule))
            iterations++
        }
        if (startOfLocalDayMillis(effectiveDue) < todayStart) null else rule to effectiveDue
    }.minByOrNull { (_, dueAtMillis) -> dueAtMillis } ?: return null
    val (nearestRule, nearestDueAtMillis) = nearest
    val dueDayStart = startOfLocalDayMillis(nearestDueAtMillis)
    val daysUntil = max(0, localDayDifference(todayStart, dueDayStart))
    return NextPaydayInfo(
        title = nearestRule.title,
        amount = nearestRule.amount,
        daysUntil = daysUntil,
        dueAtMillis = nearestDueAtMillis
    )
}

/**
 * Returns rules that are due on or before today (local end-of-day) and have not yet logged for their due date.
 */
fun findDueAutoLogRules(
    rules: List<RecurringRule>,
    nowMillis: Long = System.currentTimeMillis()
): List<RecurringRule> {
    return rules.filter { rule ->
        rule.active &&
            rule.autoLogEnabled &&
            rule.amount > 0.0 &&
            rule.nextDueAtMillis > 0L &&
            rule.nextDueAtMillis <= nowMillis &&
            rule.lastLoggedPeriodKey != recurringPeriodKey(rule.nextDueAtMillis)
    }
}
