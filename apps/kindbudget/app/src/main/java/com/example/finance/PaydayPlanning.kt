package com.example.finance

import java.math.BigDecimal
import java.math.RoundingMode
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.ChronoUnit
import java.util.Locale

/** A plan is a snapshot of money manually available for allocation, not a bank balance. */
const val MAX_PAYDAY_CENTS = 1_000_000_000L
const val MAX_PAYDAY_DAYS = 62L
private val FIRST_PLAN_DATE = LocalDate.of(2000, 1, 1)
private val LAST_PLAN_DATE = LocalDate.of(2100, 12, 31)

enum class PaydayAllocation(val field: String) {
    BILLS("billsCents"), DEBT("debtCents"), ESSENTIALS("essentialsCents"), TAX_RESERVE("taxCents"),
    BUFFER("bufferCents"), SAVINGS("savingsCents"), TFSA("tfsaCents"), FHSA("fhsaCents"),
    RRSP("rrspCents"), OTHER_INVESTMENTS("otherInvestmentsCents");

    val accountType: CanadianAccountType? get() = when (this) {
        TFSA -> CanadianAccountType.TFSA
        FHSA -> CanadianAccountType.FHSA
        RRSP -> CanadianAccountType.RRSP
        else -> null
    }
}

data class PaydayPlan(
    val start: LocalDate,
    val through: LocalDate,
    val cashCents: Long,
    val allocations: Map<PaydayAllocation, Long>
) {
    init {
        require(validDates(start, through))
        require(cashCents in 0..MAX_PAYDAY_CENTS)
        require(allocations.values.all { it in 0..MAX_PAYDAY_CENTS })
    }
    fun amount(type: PaydayAllocation): Long = allocations[type] ?: 0L
    val allocatedCents: Long get() = PaydayAllocation.entries.sumOf { amount(it) }
    val remainderCents: Long get() = cashCents - allocatedCents
    val isShortfall: Boolean get() = remainderCents < 0

    companion object {
        fun validDates(start: LocalDate, through: LocalDate): Boolean =
            start >= FIRST_PLAN_DATE && through <= LAST_PLAN_DATE &&
                ChronoUnit.DAYS.between(start, through) in 0..MAX_PAYDAY_DAYS
    }
}

fun parsePaydayCents(raw: String, locale: Locale = CanadianLocale.current()): Long? =
    parseRegisteredCents(raw, locale)?.takeIf { it <= MAX_PAYDAY_CENTS }

/** Existing expense records are Double, while new plans use exact integer cents. */
fun existingAmountCents(amount: Double): Long? = if (!amount.isFinite() || amount <= 0.0) null else
    runCatching { BigDecimal.valueOf(amount).movePointRight(2).setScale(0, RoundingMode.HALF_UP).longValueExact() }
        .getOrNull()?.takeIf { it in 1..MAX_PAYDAY_CENTS }

fun paydayAmountInput(cents: Long): String = BigDecimal.valueOf(cents, 2).toPlainString().let {
    if (CanadianLocale.current().language == "fr") it.replace('.', ',') else it
}

enum class ObligationKind { BILL, DEBT_MINIMUM }

data class RecurringObligation(
    val id: String,
    val name: String,
    val kind: ObligationKind,
    val dueDay: Int,
    val amountCents: Long,
    /** Known handled calendar months only; never assume future payments are complete. */
    val handledMonths: Set<YearMonth> = emptySet()
)

data class DatedObligation(
    val source: RecurringObligation,
    val date: LocalDate,
    val pastDueDate: Boolean
) {
    val key: String get() = "${source.kind}:${source.id}:$date"
}

object PaydayObligations {
    fun dueDate(month: YearMonth, dueDay: Int): LocalDate = month.atDay(dueDay.coerceIn(1, month.lengthOfMonth()))

    fun daysUntilNextDue(today: LocalDate, dueDay: Int): Int {
        val month = YearMonth.from(today)
        val current = dueDate(month, dueDay)
        val next = if (current >= today) current else dueDate(month.plusMonths(1), dueDay)
        return ChronoUnit.DAYS.between(today, next).toInt()
    }

    /**
     * Current-month earlier due dates are review candidates, not verified overdue charges.
     * All future occurrences through the end date are included, using each month's actual length.
     * Explicit selection is required; a debt minimum may already have been paid.
     */
    fun references(today: LocalDate, through: LocalDate, sources: List<RecurringObligation>): List<DatedObligation> {
        if (!PaydayPlan.validDates(today, through)) return emptyList()
        val first = YearMonth.from(today)
        val last = YearMonth.from(through)
        val result = mutableListOf<DatedObligation>()
        var month = first
        while (month <= last) {
            for (source in sources) {
                if (source.amountCents !in 1..MAX_PAYDAY_CENTS || source.dueDay !in 1..31 || month in source.handledMonths) continue
                val date = dueDate(month, source.dueDay)
                if (date <= through) result += DatedObligation(source, date, date < today)
            }
            month = month.plusMonths(1)
        }
        return result.distinctBy { it.key }.sortedWith(compareBy<DatedObligation> { it.date }.thenBy { it.source.name }.thenBy { it.key })
    }

    fun selectedTotal(references: List<DatedObligation>, keys: Set<String>, kind: ObligationKind): Long? =
        runCatching {
            references.filter { it.key in keys && it.source.kind == kind }.distinctBy { it.key }
                .fold(0L) { total, item -> Math.addExact(total, item.source.amountCents) }
        }.getOrNull()?.takeIf { it <= MAX_PAYDAY_CENTS }
}

enum class PlannedRoomStatus { NOT_ALLOCATED, VERIFY_ROOM, EXCEEDS_RECORDED_ROOM, WITHIN_RECORDED_ESTIMATE }

/** No contribution is performed. Never infer room from national limits or future-year room. */
fun plannedRoomStatus(amountCents: Long, through: LocalDate, today: LocalDate, room: RegisteredRoom?, serverConfirmed: Boolean): PlannedRoomStatus =
    when {
        amountCents == 0L -> PlannedRoomStatus.NOT_ALLOCATED
        amountCents < 0L || through.year != today.year || !serverConfirmed || room == null -> PlannedRoomStatus.VERIFY_ROOM
        room.status == RoomStatus.POTENTIAL_EXCESS -> PlannedRoomStatus.EXCEEDS_RECORDED_ROOM
        room.status != RoomStatus.ESTIMATE || room.remainingCents == null -> PlannedRoomStatus.VERIFY_ROOM
        amountCents > room.remainingCents -> PlannedRoomStatus.EXCEEDS_RECORDED_ROOM
        else -> PlannedRoomStatus.WITHIN_RECORDED_ESTIMATE
    }
