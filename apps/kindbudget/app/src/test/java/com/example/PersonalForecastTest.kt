package com.example

import com.example.finance.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth
import java.util.Locale

class PersonalForecastTest {
    private val today = LocalDate.of(2026, 12, 20)
    private fun flow(key: String, day: Long, cents: Long, incoming: Boolean = false) =
        ForecastFlow(key, today.plusDays(day), cents, incoming)
    private fun event(id: String, day: Long, kind: ForecastKind, cents: Long = 500L, reviewed: Boolean = false) =
        ForecastEvent(id, "Planned item", today.plusDays(day), kind, cents, reviewed)

    @Test fun exactCentsAndConservativeSameDayOrder() {
        val result = PersonalForecast.calculate(today, 7, 1000L, listOf(
            flow("expense", 1, 1501L), flow("income", 1, 2000L, true), flow("later", 6, 501L)))
        assertEquals(7, result.days.size)
        assertEquals(-501L, result.lowestCents)
        assertEquals(today.plusDays(1), result.firstShortfall)
        assertEquals(1499L, result.days[1].closingCents)
        assertEquals(998L, result.endingCents)
        assertEquals(2000L, result.totalIncomingCents)
        assertEquals(2002L, result.totalOutgoingCents)
        assertEquals(-1002L, result.endingWithoutIncomeCents)
        assertEquals(today.plusDays(1), result.firstShortfallWithoutIncome)
    }

    @Test fun incomeStressCaseAndOpeningDeficit() {
        val result = PersonalForecast.calculate(today, 30, 0L, listOf(
            flow("income", 0, 100L, true), flow("bill", 1, 100L)))
        assertNull(result.firstShortfall)
        assertEquals(0L, result.endingCents)
        assertEquals(today.plusDays(1), result.firstShortfallWithoutIncome)
        val deficit = PersonalForecast.calculate(today, 7, -1L, emptyList())
        assertEquals(today, deficit.firstShortfall)
        assertEquals(today, deficit.firstShortfallWithoutIncome)
    }

    @Test fun inclusiveHorizonAndReviewAreIndependent() {
        val events = listOf(event("past", -1, ForecastKind.EXPENSE), event("today", 0, ForecastKind.EXPENSE, reviewed = true),
            event("income", 2, ForecastKind.INCOME), event("due", 3, ForecastKind.TFSA),
            event("last", 6, ForecastKind.SAVINGS), event("later", 7, ForecastKind.EXPENSE))
        assertEquals(listOf("today", "income", "due", "last"), PersonalForecast.upcoming(events, today, 7).map { it.id })
        assertTrue(PersonalForecast.reviewDue(events, today))
        assertFalse(PersonalForecast.reviewDue(events.filterNot { it.id == "due" }, today))
        assertEquals(500L, PersonalForecast.eventFlow(events[1]).amountCents)
        assertFalse(PersonalForecast.eventFlow(events[1]).incoming)
        assertEquals(today.plusDays(59), PersonalForecast.through(today, 60))
        assertTrue(runCatching { PersonalForecast.through(today, 31) }.isFailure)
    }

    @Test fun rejectsDuplicateOrOutOfBoundsAssumptionsAndInvalidAmounts() {
        val f = flow("same", 1, 1L)
        assertTrue(runCatching { PersonalForecast.calculate(today, 7, 0L, listOf(f, f)) }.isFailure)
        assertTrue(runCatching { PersonalForecast.calculate(today, 7, 0L, listOf(flow("past", -1, 1L))) }.isFailure)
        assertTrue(runCatching { PersonalForecast.calculate(today, 7, 0L, listOf(flow("future", 7, 1L))) }.isFailure)
        assertTrue(runCatching { event("zero", 0, ForecastKind.INCOME, 0L) }.isFailure)
        assertTrue(runCatching { event("invalid/id", 0, ForecastKind.EXPENSE) }.isFailure)
        assertTrue(runCatching { ForecastEvent("id", "  ", today, ForecastKind.EXPENSE, 1L) }.isFailure)
        assertTrue(runCatching { ForecastEvent("id", "two\nlines", today, ForecastKind.EXPENSE, 1L) }.isFailure)
        assertEquals(-123L, parseOpeningCents("-1.23", Locale.CANADA))
        assertEquals(-123L, parseOpeningCents("-1,23", Locale.CANADA_FRENCH))
        assertEquals(0L, parseOpeningCents("0", Locale.CANADA))
        listOf("- 1", "--1", "1.234", "1,234", "NaN", "-10000000.01").forEach {
            assertNull(parseOpeningCents(it, Locale.CANADA))
        }
    }

    @Test fun billReferenceUsesTodayOnlyWhenSelectedAndPreservesMonthEnd() {
        val source = RecurringObligation("bill", "Bill", ObligationKind.BILL, 15, 123L)
        val refs = PaydayObligations.references(today, today.plusDays(59), listOf(source))
        assertTrue(refs.first().pastDueDate)
        assertEquals(today, PersonalForecast.referenceFlow(refs.first(), today).date)
        assertFalse(PersonalForecast.referenceFlow(refs.first(), today).incoming)
        val handled = source.copy(handledMonths = setOf(YearMonth.from(today)))
        assertFalse(PaydayObligations.references(today, today.plusDays(59), listOf(handled)).first().pastDueDate)
        assertNotEquals(PersonalForecast.referenceFlow(refs[0], today).key, PersonalForecast.referenceFlow(refs[1], today).key)
    }

    @Test fun contributionChecksAggregateAndNeverInventFutureRoom() {
        val type = CanadianAccountType.TFSA
        val snapshot = RoomSnapshot(type, 700L, today)
        val planned = listOf(event("a", 0, ForecastKind.TFSA), event("b", 1, ForecastKind.TFSA, 300L))
        assertEquals(800L, forecastRoomChecks(planned, today, listOf(snapshot), emptyList(), true).single().amountCents)
        assertEquals(PlannedRoomStatus.EXCEEDS_RECORDED_ROOM, forecastRoomChecks(planned, today, listOf(snapshot), emptyList(), true).single().status)
        assertEquals(PlannedRoomStatus.VERIFY_ROOM, forecastRoomChecks(planned, today, listOf(snapshot), emptyList(), false).single().status)
        assertEquals(PlannedRoomStatus.VERIFY_ROOM,
            forecastRoomChecks(listOf(event("next", 20, ForecastKind.TFSA)), today, listOf(snapshot), emptyList(), true).single().status)
        assertEquals(PlannedRoomStatus.WITHIN_RECORDED_ESTIMATE,
            forecastRoomChecks(planned.take(1), today, listOf(snapshot), emptyList(), true).single().status)
    }

    @Test fun goalPaceRoundsUpAndHandlesShortOrMissingDeadline() {
        assertEquals(334L, goalPace(10.0, 0.0, today.plusDays(21), today)?.weeklyCents)
        assertEquals(999L, goalPace(10.0, 0.01, today.plusDays(2), today)?.weeklyCents)
        assertNull(goalPace(10.0, 0.0, today, today)?.weeklyCents)
        assertNull(goalPace(10.0, 0.0, null, today)?.weeklyCents)
        assertEquals(0L, goalPace(10.0, 11.0, today.plusDays(21), today)?.gapCents)
        assertNull(goalPace(Double.NaN, 0.0, today.plusDays(21), today))
    }
}
