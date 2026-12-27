package com.example.finance

import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.Locale

/** A dated assumption, never a real transaction, bank balance, tax assessment or trade. */
enum class ForecastKind {
    EXPENSE, INCOME, TAX_RESERVE, SAVINGS, TFSA, FHSA, RRSP;

    val accountType: CanadianAccountType? get() = when (this) {
        TFSA -> CanadianAccountType.TFSA
        FHSA -> CanadianAccountType.FHSA
        RRSP -> CanadianAccountType.RRSP
        else -> null
    }
}

data class ForecastEvent(
    val id: String,
    val title: String,
    val date: LocalDate,
    val kind: ForecastKind,
    val amountCents: Long,
    val reviewed: Boolean = false
) {
    init {
        require(id.matches(Regex("[a-zA-Z0-9_-]{1,128}")))
        require(title.isNotBlank() && title == title.trim() && title.length <= 80 && title.none { it.isISOControl() })
        require(date.year in 2000..2100)
        require(amountCents in 1..MAX_PAYDAY_CENTS)
    }
}

data class ForecastFlow(val key: String, val date: LocalDate, val amountCents: Long, val incoming: Boolean) {
    init { require(key.isNotBlank() && amountCents in 1..MAX_PAYDAY_CENTS) }
}

data class ForecastDay(
    val date: LocalDate,
    val incomingCents: Long,
    val outgoingCents: Long,
    val lowCents: Long,
    val closingCents: Long
)

data class ForecastResult(
    val days: List<ForecastDay>,
    val lowestCents: Long,
    val endingCents: Long,
    val firstShortfall: LocalDate?,
    val totalIncomingCents: Long,
    val totalOutgoingCents: Long,
    val endingWithoutIncomeCents: Long,
    val firstShortfallWithoutIncome: LocalDate?
)

fun parseOpeningCents(raw: String, locale: Locale = CanadianLocale.current()): Long? {
    val input = raw.trim()
    if (input.startsWith("-")) {
        val magnitude = input.drop(1)
        if (magnitude != magnitude.trim()) return null
        return parsePaydayCents(magnitude, locale)?.let { -it }
    }
    return parsePaydayCents(input, locale)
}

/** Deterministic, exact cents. Outflows precede same-day expected receipts as a conservative timing assumption. */
object PersonalForecast {
    val horizons = listOf(7, 30, 60)

    fun through(today: LocalDate, days: Int): LocalDate {
        require(days in horizons)
        return today.plusDays(days.toLong() - 1L)
    }

    fun upcoming(events: List<ForecastEvent>, today: LocalDate, days: Int): List<ForecastEvent> {
        val end = through(today, days)
        return events.filter { it.date in today..end }.sortedWith(compareBy<ForecastEvent> { it.date }.thenBy { it.id })
    }

    /** A review is a voluntary reminder only. Never infer payment, contribution or lateness. */
    fun reviewDue(events: List<ForecastEvent>, today: LocalDate): Boolean =
        events.any { !it.reviewed && it.kind != ForecastKind.INCOME && it.date in today..today.plusDays(3) }

    fun eventFlow(event: ForecastEvent) = ForecastFlow("event:${event.id}", event.date, event.amountCents, event.kind == ForecastKind.INCOME)

    fun referenceFlow(ref: DatedObligation, today: LocalDate) =
        ForecastFlow("reference:${ref.key}", maxOf(today, ref.date), ref.source.amountCents, false)

    fun calculate(today: LocalDate, days: Int, openingCents: Long, flows: List<ForecastFlow>): ForecastResult {
        val end = through(today, days)
        require(openingCents in -MAX_PAYDAY_CENTS..MAX_PAYDAY_CENTS)
        require(flows.map { it.key }.toSet().size == flows.size) { "Duplicate forecast assumption." }
        require(flows.all { it.date in today..end }) { "Assumption outside forecast." }
        val byDay = flows.groupBy { it.date }
        var balance = openingCents
        var withoutIncome = openingCents
        var lowest = openingCents
        var firstShortfall = today.takeIf { openingCents < 0L }
        var stressShortfall = firstShortfall
        var totalIn = 0L
        var totalOut = 0L
        val timeline = (0 until days).map { offset ->
            val date = today.plusDays(offset.toLong())
            val items = byDay[date].orEmpty()
            val incoming = items.filter { it.incoming }.fold(0L) { sum, item -> Math.addExact(sum, item.amountCents) }
            val outgoing = items.filterNot { it.incoming }.fold(0L) { sum, item -> Math.addExact(sum, item.amountCents) }
            totalIn = Math.addExact(totalIn, incoming)
            totalOut = Math.addExact(totalOut, outgoing)
            val low = Math.subtractExact(balance, outgoing)
            lowest = minOf(lowest, low)
            if (low < 0L && firstShortfall == null) firstShortfall = date
            balance = Math.addExact(low, incoming)
            withoutIncome = Math.subtractExact(withoutIncome, outgoing)
            if (withoutIncome < 0L && stressShortfall == null) stressShortfall = date
            ForecastDay(date, incoming, outgoing, low, balance)
        }
        return ForecastResult(timeline, lowest, balance, firstShortfall, totalIn, totalOut, withoutIncome, stressShortfall)
    }
}

/** Aggregate same-type planned contributions across every account; no future-year room forecast. */
data class ForecastRoomCheck(val type: CanadianAccountType, val amountCents: Long, val status: PlannedRoomStatus)

fun forecastRoomChecks(events: List<ForecastEvent>, today: LocalDate, snapshots: List<RoomSnapshot>,
                       entries: List<RegisteredEntry>, serverConfirmed: Boolean): List<ForecastRoomCheck> =
    trackedRegisteredTypes.mapNotNull { type ->
        val planned = events.filter { it.kind.accountType == type && it.date >= today }
        if (planned.isEmpty()) return@mapNotNull null
        val amount = planned.fold(0L) { sum, event -> Math.addExact(sum, event.amountCents) }
        val room = RegisteredRoomEstimator.estimate(type, snapshots.singleOrNull { it.type == type }, entries, today)
        ForecastRoomCheck(type, amount, plannedRoomStatus(amount, planned.maxOf { it.date }, today, room, serverConfirmed))
    }

data class GoalPace(val gapCents: Long, val target: LocalDate?, val weeklyCents: Long?)

/** A mathematical pace to a chosen deadline, not a recommendation to transfer money or a return forecast. */
fun goalPace(targetAmount: Double, saved: Double, target: LocalDate?, today: LocalDate): GoalPace? = runCatching {
    val targetCents = BudgetMoney.cents(targetAmount)
    val savedCents = BudgetMoney.cents(saved)
    require(targetCents > 0L)
    val gap = (targetCents - savedCents).coerceAtLeast(0L)
    val days = target?.let { ChronoUnit.DAYS.between(today, it) }
    val weekly = if (gap > 0 && days != null && days > 0) {
        // Round up; if the deadline is less than a week away, the entire gap is the pace.
        if (days <= 7L) gap else {
            val scaled = Math.multiplyExact(gap, 7L)
            (scaled / days) + if (scaled % days == 0L) 0L else 1L
        }
    } else null
    GoalPace(gap, target, weekly)
}.getOrNull()
