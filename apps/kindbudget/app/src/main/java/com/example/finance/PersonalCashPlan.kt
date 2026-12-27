package com.example.finance

import com.example.data.*
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId

/**
 * One conservative, deterministic decision model for a manually maintained ledger.
 * A schedule is an expectation, a balance is a dated observation, and a plan is a limit.
 * Never count expected income as available money or infer a live bank balance.
 */
object PersonalCashPlan {
    // Product freshness policy, NOT a research-derived threshold. Stale balances remain visible
    // as records, but must not authorize a purchase estimate.
    const val MAX_BALANCE_AGE_DAYS = 7L

    fun date(millis: Long): LocalDate = Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate()

    fun liquidCents(accounts: List<CashAccount>, status: FinancialSyncStatus, asOf: Long): Long? = runCatching {
        val relevant = accounts.filter { it.parsedType().isLiquidSpendingCash || it.parsedType().isLiability }
        if (status != FinancialSyncStatus.CONFIRMED || relevant.none { it.parsedType().isLiquidSpendingCash } ||
            relevant.any { it.lastReconciledAtMillis <= 0L || it.lastReconciledAtMillis > asOf ||
                date(it.lastReconciledAtMillis).plusDays(MAX_BALANCE_AGE_DAYS) < date(asOf) }) return null
        relevant.fold(0L) { sum, account ->
            val balance = BudgetMoney.signedCents(account.balance)
            Math.addExact(sum, if (account.parsedType().isLiability) -balance.coerceAtLeast(0L) else balance)
        }
    }.getOrNull()

    /** Jars are allocations, not new assets. Protect the part not covered by recently
     * reconciled savings accounts (already excluded from liquid spending cash). */
    fun uncoveredSavingsCents(goals: List<SavingsGoal>, accounts: List<CashAccount>, asOf: Long): Long {
        val allocated = BudgetMoney.sum(goals.map { it.currentAmount })
        val coverage = accounts.filter { it.parsedType() == CashAccountType.SAVINGS &&
            it.lastReconciledAtMillis in 1..asOf &&
            date(it.lastReconciledAtMillis).plusDays(MAX_BALANCE_AGE_DAYS) >= date(asOf) }
            .fold(0L) { total, account -> Math.addExact(total, BudgetMoney.signedCents(account.balance).coerceAtLeast(0L)) }
        return (allocated - coverage).coerceAtLeast(0L)
    }

    /** Never silently assume a plan covers real bills when the amount or status is unknown. */
    fun unhandledBills(reminders: List<SubscriptionReminder>, transactions: List<SpendTransaction>, asOf: Long): List<SubscriptionReminder> {
        val month = YearMonth.from(date(asOf))
        val candidates = reminders.filter { !it.isFreeTrial && !it.isHandledForMonth(month.toString()) }
        // Accept only a unique exact match on name, cents and scheduled day in this month.
        // This is useful even for legacy transactions without an occurrence identifier.
        val matching = transactions.filter {
            it.occurredAtMillis in 1..asOf && it.parsedEntryType() == TransactionEntryType.EXPENSE &&
                YearMonth.from(date(it.occurredAtMillis)) == month
        }.mapNotNull { tx ->
            val day = date(tx.occurredAtMillis)
            val exact = candidates.filter { bill ->
                bill.name.trim().equals(tx.title.trim(), ignoreCase = true) &&
                    existingAmountCents(bill.amount)?.let { it == existingAmountCents(tx.amount) } == true &&
                    PaydayObligations.dueDate(month, bill.dueDayOfMonth.toInt()) == day
            }
            exact.singleOrNull()?.id
        }.groupingBy { it }.eachCount()
        return candidates.filter { matching[it.id] != 1 }.sortedBy { it.dueDayOfMonth }
    }

    data class DebtMinimum(val remainingCents: Long, val due: LocalDate, val statementBased: Boolean, val refreshNeeded: Boolean)

    /** Statement dates override the calendar-month estimate. Same closing-day payments are
     * not automatically credited: the statement may already include them. */
    fun debtMinimum(debt: DebtItem, transactions: List<SpendTransaction>, asOf: Long): DebtMinimum? = runCatching {
        val today = date(asOf)
        val month = YearMonth.from(today)
        val required = BudgetMoney.cents(debt.minimumPayment)
        val balance = BudgetMoney.cents(debt.currentBalance)
        val closed = debt.statementClosedEpochDay?.let(LocalDate::ofEpochDay)
        val due = debt.statementDueEpochDay?.let(LocalDate::ofEpochDay)
        val validStatement = closed != null && due != null && closed < due && closed <= today
        val payments = transactions.filter {
            it.linkedDebtId == debt.id && it.occurredAtMillis in 1..asOf &&
                it.parsedEntryType() in setOf(TransactionEntryType.EXPENSE, TransactionEntryType.TRANSFER) &&
                if (validStatement) date(it.occurredAtMillis) > requireNotNull(closed)
                else YearMonth.from(date(it.occurredAtMillis)) == month
        }
        val unpaid = (required - BudgetMoney.sum(payments.map { it.amount })).coerceAtLeast(0L)
        val refresh = validStatement && today > requireNotNull(due)
        // After a paid statement expires, the next minimum is unknown. Reserve the last minimum
        // as a conservative planning allowance rather than certifying a new statement as paid.
        val remaining = if (refresh && unpaid == 0L) required else unpaid
        val effectiveDue = if (validStatement && !(refresh && unpaid == 0L)) requireNotNull(due)
            else PaydayObligations.dueDate(month, debt.dueDayOfMonth.toInt())
        DebtMinimum(minOf(balance, remaining), effectiveDue, validStatement && !(refresh && unpaid == 0L), refresh)
    }.getOrNull()

    fun outstandingMinimum(debt: DebtItem, transactions: List<SpendTransaction>, asOf: Long): Long? =
        debtMinimum(debt, transactions, asOf)?.remainingCents

    /** Prefer the single actual statement occurrence; later due dates are planning estimates. */
    fun debtReferences(debts: List<DebtItem>, transactions: List<SpendTransaction>, asOf: Long, through: LocalDate): List<DatedObligation> {
        val today = date(asOf)
        if (!PaydayPlan.validDates(today, through)) return emptyList()
        return debts.filter { !it.paidOff && it.currentBalance > 0 }.flatMap { debt ->
            val assessment = debtMinimum(debt, transactions, asOf) ?: return@flatMap emptyList()
            val nominal = minOf(BudgetMoney.cents(debt.minimumPayment), BudgetMoney.cents(debt.currentBalance))
            val base = RecurringObligation(debt.id, debt.name, ObligationKind.DEBT_MINIMUM, debt.dueDayOfMonth.toInt(), nominal)
            val actual = if (assessment.remainingCents > 0L && assessment.due <= through)
                listOf(DatedObligation(base.copy(amountCents = assessment.remainingCents), assessment.due, assessment.due < today))
                else emptyList()
            val subsequent = PaydayObligations.references(today, through, listOf(base)).filter {
                it.date >= today && YearMonth.from(it.date) > YearMonth.from(assessment.due)
            }
            actual + subsequent
        }.sortedBy { it.date }
    }

    /** Legacy linked payments reduced the recorded balance by the full payment. */
    fun debtReductionCents(paymentCents: Long, recordedReduction: Long?): Long =
        (recordedReduction ?: paymentCents).also { require(paymentCents > 0 && it in 0..paymentCents) }

    /**
     * Exact, conservative evidence that a monthly schedule is the same obligation as a tracked
     * debt minimum. Unlike a loose name guess, this requires normalized name, exact nominal
     * minimum cents, and the same due day/date. It prevents double-reserving only unambiguous duplicates.
     */
    fun isExactDebtMinimumSchedule(rule: RecurringRule, debt: DebtItem, transactions: List<SpendTransaction>, asOf: Long): Boolean {
        if (!rule.active || rule.parsedEntryType() != TransactionEntryType.EXPENSE ||
            rule.parsedCadence() != RecurringCadence.MONTHLY || debt.paidOff) return false
        val ruleCents = existingAmountCents(rule.amount) ?: return false
        val balance = runCatching { BudgetMoney.cents(debt.currentBalance) }.getOrNull() ?: return false
        val minimum = runCatching { BudgetMoney.cents(debt.minimumPayment) }.getOrNull() ?: return false
        if (ruleCents != minOf(balance, minimum)) return false
        fun normalized(value: String) = value.trim().lowercase(java.util.Locale.ROOT).replace(Regex("\\s+"), " ")
        if (normalized(rule.title) != normalized(debt.name)) return false
        val assessment = debtMinimum(debt, transactions, asOf)
        return if (assessment?.statementBased == true) {
            date(rule.nextDueAtMillis) == assessment.due || recurrenceAnchorDay(rule) == assessment.due.dayOfMonth
        } else {
            recurrenceAnchorDay(rule) == debt.dueDayOfMonth.toInt()
        }
    }

    /** Enumerate expected occurrences without mutating or posting a transaction. */
    fun scheduledFlows(rules: List<RecurringRule>, today: LocalDate, through: LocalDate): List<ForecastFlow> {
        val flows = mutableListOf<ForecastFlow>()
        for (rule in rules.filter { it.active && it.nextDueAtMillis > 0 && it.parsedEntryType() in setOf(TransactionEntryType.EXPENSE, TransactionEntryType.INCOME) }) {
            val cents = existingAmountCents(rule.amount) ?: continue
            var due = rule.nextDueAtMillis
            var iterations = 0
            while (date(due) <= through && iterations++ < 520) {
                val local = date(due)
                if (local >= today || rule.parsedEntryType() == TransactionEntryType.EXPENSE) {
                    // An overdue expense is still an obligation; overdue income is not cash.
                    flows += ForecastFlow("schedule:${rule.id}:$local", maxOf(local, today), cents, rule.parsedEntryType() == TransactionEntryType.INCOME)
                }
                val next = advanceNextDueMillis(due, rule.parsedCadence(), recurrenceAnchorDay(rule))
                if (next <= due) break
                due = next
            }
        }
        return flows.distinctBy { it.key }
    }

    data class Position(val monthlyRoomCents: Long?, val observedLiquidCents: Long?, val protectedCashCents: Long?, val days: Int,
                        val earmarkedCents: Long = 0L) {
        val openingSpendableCents: Long? get() = observedLiquidCents?.let { it - earmarkedCents }
        val availableCents: Long? get() = if (observedLiquidCents == null || protectedCashCents == null) null
            else (observedLiquidCents - protectedCashCents).coerceAtLeast(0)
        val dailyCents: Long? get() = monthlyRoomCents?.let { plan ->
            val monthlyDaily = BudgetMoney.daily(plan, days)
            availableCents?.let { minOf(monthlyDaily, BudgetMoney.daily(it, days)) } ?: monthlyDaily
        }
        fun purchaseFits(amountCents: Long): Boolean? {
            if (amountCents <= 0 || monthlyRoomCents == null) return null
            if (amountCents > monthlyRoomCents || availableCents?.let { amountCents > it } == true) return false
            return if (availableCents == null) null else true
        }
    }
}
