package com.example

import com.example.finance.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth
import java.util.Locale

class PaydayPlanningTest {
    private val today = LocalDate.of(2026, 12, 19)

    @Test fun explicitCentsAndShortfallAreExact() {
        val plan = PaydayPlan(today, today.plusDays(14), 10_001, mapOf(
            PaydayAllocation.BILLS to 3_999L, PaydayAllocation.ESSENTIALS to 4_001L,
            PaydayAllocation.TFSA to 2_002L))
        assertEquals(10_002L, plan.allocatedCents)
        assertEquals(-1L, plan.remainderCents)
        assertTrue(plan.isShortfall)
        assertEquals(0L, plan.amount(PaydayAllocation.RRSP))
        val empty = PaydayPlan(today, today, 0, emptyMap())
        assertFalse(empty.isShortfall)
        assertEquals(0L, empty.remainderCents)
    }

    @Test fun planInputsAndDateRangesHaveBoundaries() {
        assertEquals(12345L, parsePaydayCents("123.45", Locale.CANADA))
        assertEquals(12345L, parsePaydayCents("123,45", Locale.CANADA_FRENCH))
        assertEquals(MAX_PAYDAY_CENTS, parsePaydayCents("10000000", Locale.CANADA))
        listOf("", "-1", "12.345", "1,234", "1+2", "NaN", "10000000.01").forEach {
            assertNull(parsePaydayCents(it, Locale.CANADA))
        }
        assertTrue(PaydayPlan.validDates(today, today.plusDays(62)))
        assertFalse(PaydayPlan.validDates(today, today.plusDays(63)))
        assertFalse(PaydayPlan.validDates(today, today.minusDays(1)))
        assertFalse(PaydayPlan.validDates(LocalDate.of(1999, 12, 31), today))
        assertTrue(runCatching { PaydayPlan(today, today, -1, emptyMap()) }.isFailure)
        assertTrue(runCatching { PaydayPlan(today, today, 1, mapOf(PaydayAllocation.DEBT to -1L)) }.isFailure)
        assertNull(existingAmountCents(0L))
        assertNull(existingAmountCents(1_000_000_001L))
        assertEquals(100L, existingAmountCents(100L))
    }

    @Test fun billScheduleHandlesLeapYearsMonthEndsAndOverdueReview() {
        assertEquals(LocalDate.of(2026, 2, 28), PaydayObligations.dueDate(YearMonth.of(2026, 2), 31))
        assertEquals(LocalDate.of(2028, 2, 29), PaydayObligations.dueDate(YearMonth.of(2028, 2), 31))
        assertEquals(0, PaydayObligations.daysUntilNextDue(LocalDate.of(2026, 2, 28), 31))
        assertEquals(29, PaydayObligations.daysUntilNextDue(LocalDate.of(2026, 1, 30), 29))
        assertEquals(30, PaydayObligations.daysUntilNextDue(LocalDate.of(2026, 3, 1), 31))
        assertEquals(1, PaydayObligations.daysUntilNextDue(LocalDate.of(2026, 2, 28), 1))
        val start = LocalDate.of(2026, 12, 19)
        val bill = RecurringObligation("rent", "Rent", ObligationKind.BILL, 1, 100_000L)
        val handled = RecurringObligation("phone", "Phone", ObligationKind.BILL, 20, 5_000L, setOf(YearMonth.of(2026, 12)))
        val debt = RecurringObligation("card", "Card", ObligationKind.DEBT_MINIMUM, 31, 1_000L)
        val refs = PaydayObligations.references(start, LocalDate.of(2027, 1, 20), listOf(bill, handled, debt))
        assertEquals(listOf("rent", "card", "rent", "phone"), refs.map { it.source.id })
        assertTrue(refs.first().pastDueDate)
        assertEquals(LocalDate.of(2027, 1, 20), refs.last().date)
        assertEquals(0L, PaydayObligations.selectedTotal(refs, emptySet(), ObligationKind.BILL))
        assertEquals(205_000L, PaydayObligations.selectedTotal(refs, refs.map { it.key }.toSet(), ObligationKind.BILL))
        assertEquals(1_000L, PaydayObligations.selectedTotal(refs, refs.map { it.key }.toSet(), ObligationKind.DEBT_MINIMUM))
    }

    @Test fun registeredRoomReviewNeverAssumesNationalLimitsOrFutureYearRoom() {
        val estimate = RegisteredRoom(RoomStatus.ESTIMATE, 10_000)
        assertEquals(PlannedRoomStatus.NOT_ALLOCATED, plannedRoomStatus(0, today, today, null, false))
        assertEquals(PlannedRoomStatus.VERIFY_ROOM, plannedRoomStatus(100, today, today, null, true))
        assertEquals(PlannedRoomStatus.VERIFY_ROOM, plannedRoomStatus(100, today, today, estimate, false))
        assertEquals(PlannedRoomStatus.VERIFY_ROOM, plannedRoomStatus(100, LocalDate.of(2027, 1, 1), today, estimate, true))
        assertEquals(PlannedRoomStatus.WITHIN_RECORDED_ESTIMATE, plannedRoomStatus(10_000, today, today, estimate, true))
        assertEquals(PlannedRoomStatus.EXCEEDS_RECORDED_ROOM, plannedRoomStatus(10_001, today, today, estimate, true))
        assertEquals(PlannedRoomStatus.VERIFY_ROOM, plannedRoomStatus(100, today, today, RegisteredRoom(RoomStatus.NEEDS_REVIEW), true))
        assertEquals(PlannedRoomStatus.EXCEEDS_RECORDED_ROOM, plannedRoomStatus(100, today, today, RegisteredRoom(RoomStatus.POTENTIAL_EXCESS, -1), true))
    }
}
