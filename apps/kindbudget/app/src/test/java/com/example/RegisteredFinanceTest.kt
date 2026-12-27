package com.example

import com.example.finance.*
import org.junit.Assert.*
import org.junit.Test
import java.math.BigDecimal
import java.time.LocalDate
import java.util.Locale

class RegisteredFinanceTest {
    private val checked = LocalDate.of(2026, 6, 1)
    private val today = LocalDate.of(2026, 12, 19)
    private val tfsa = CanadianAccountType.TFSA
    private val fhsa = CanadianAccountType.FHSA
    private val rrsp = CanadianAccountType.RRSP

    private fun entry(type: CanadianAccountType, kind: RegisteredEntryKind, cents: Long,
                      date: LocalDate = checked.plusDays(1), account: String = "account") =
        RegisteredEntry("$account-$kind-$date", account, type, kind, cents, date)

    @Test fun noPersonalRoomWithoutCurrentYearCheck() {
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, null, emptyList(), today).status)
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, 700000, checked.minusYears(1)), emptyList(), today).status)
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, 700000, today.plusDays(1)), emptyList(), today).status)
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(fhsa, 700000, checked), emptyList(), today).status)
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, -1, checked), emptyList(), today).status)
    }

    @Test fun aggregatesAcrossAccountsAndExcludesIncludedDatesAndOtherTypes() {
        val entries = listOf(
            entry(tfsa, RegisteredEntryKind.CONTRIBUTION, 200000, account = "one"),
            entry(tfsa, RegisteredEntryKind.CONTRIBUTION, 150000, account = "two"),
            entry(tfsa, RegisteredEntryKind.CONTRIBUTION, 400000, checked),
            entry(fhsa, RegisteredEntryKind.CONTRIBUTION, 500000),
            entry(tfsa, RegisteredEntryKind.WITHDRAWAL, 100000),
            entry(tfsa, RegisteredEntryKind.DIRECT_SAME_TYPE_TRANSFER, 600000)
        )
        val result = RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, 500000, checked), entries, today)
        assertEquals(RoomStatus.ESTIMATE, result.status)
        assertEquals(350000L, result.countedContributionsCents)
        assertEquals(150000L, result.remainingCents)
    }

    @Test fun tfsaWithdrawalDoesNotRestoreRoomAndExcessIsNotHidden() {
        val entries = listOf(entry(tfsa, RegisteredEntryKind.WITHDRAWAL, 20000),
            entry(tfsa, RegisteredEntryKind.CONTRIBUTION, 100001))
        val result = RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, 100000, checked), entries, today)
        assertEquals(RoomStatus.POTENTIAL_EXCESS, result.status)
        assertEquals(-1L, result.remainingCents)
        assertEquals(RoomStatus.NEEDS_SNAPSHOT, RegisteredRoomEstimator.estimate(tfsa, RoomSnapshot(tfsa, 100000, checked), entries, today.plusYears(1)).status)
    }

    @Test fun directRrspToFhsaTransferUsesFhsaRoomAndWithdrawalNeedsReview() {
        val snapshot = RoomSnapshot(fhsa, 600000, checked)
        val transfer = entry(fhsa, RegisteredEntryKind.RRSP_TO_FHSA_TRANSFER, 250000)
        assertEquals(350000L, RegisteredRoomEstimator.estimate(fhsa, snapshot, listOf(transfer), today).remainingCents)
        assertEquals(RoomStatus.NEEDS_REVIEW, RegisteredRoomEstimator.estimate(fhsa, snapshot,
            listOf(transfer, entry(fhsa, RegisteredEntryKind.WITHDRAWAL, 10000)), today).status)
        assertFalse(RegisteredEntryKind.RRSP_TO_FHSA_TRANSFER.validFor(rrsp))
    }

    @Test fun rrspOrdinaryWithdrawalDoesNotAddRoomAndComplexActivityPausesEstimate() {
        val snapshot = RoomSnapshot(rrsp, 400000, checked)
        assertEquals(400000L, RegisteredRoomEstimator.estimate(rrsp, snapshot,
            listOf(entry(rrsp, RegisteredEntryKind.WITHDRAWAL, 200000)), today).remainingCents)
        assertEquals(RoomStatus.NEEDS_REVIEW, RegisteredRoomEstimator.estimate(rrsp, snapshot,
            listOf(entry(rrsp, RegisteredEntryKind.NEEDS_REVIEW, 1)), today).status)
        val january = LocalDate.of(2026, 1, 1)
        assertEquals(RoomStatus.NEEDS_REVIEW, RegisteredRoomEstimator.estimate(rrsp, RoomSnapshot(rrsp, 400000, january),
            listOf(entry(rrsp, RegisteredEntryKind.CONTRIBUTION, 10000, january.plusDays(15))), today).status)
    }

    @Test fun exactCentsRejectAmbiguousInputAndInvalidAmounts() {
        assertEquals(1250L, parseRegisteredCents("12,50", Locale.CANADA_FRENCH))
        assertEquals(1250L, parseRegisteredCents("12.50", Locale.CANADA))
        assertEquals(0L, parseRegisteredCents("0", Locale.CANADA))
        listOf("12,50", "1,234.56", "-1", "1.001", "1e4", "NaN", "1+2", "1000000001").forEach {
            assertNull("must reject $it", parseRegisteredCents(it, Locale.CANADA))
        }
    }

    @Test fun taxBracketsCoverEveryProvinceIncludingQuebecAndExpire() {
        val federal = CanadianIncomeTax.federalBrackets(2026)!!
        for (province in CanadianProvince.entries) {
            val regional = CanadianIncomeTax.regionalBrackets(province, 2026)!!
            assertNull(regional.last().upperCad)
            assertTrue(regional.dropLast(1).map { it.upperCad!! }.zipWithNext().all { (a, b) -> a < b })
            assertNotNull(CanadianIncomeTax.rateAt(regional, 0))
            assertNull(CanadianIncomeTax.regionalBrackets(province, 2027))
        }
        assertEquals(BigDecimal("14"), CanadianIncomeTax.rateAt(federal, 5_852_300))
        assertEquals(BigDecimal("20.5"), CanadianIncomeTax.rateAt(federal, 5_852_301))
        val ontario = CanadianIncomeTax.regionalBrackets(CanadianProvince.ON, 2026)!!
        assertEquals(BigDecimal("5.05"), CanadianIncomeTax.rateAt(ontario, 5_389_100))
        assertEquals(BigDecimal("9.15"), CanadianIncomeTax.rateAt(ontario, 5_389_101))
        val quebec = CanadianIncomeTax.regionalBrackets(CanadianProvince.QC, 2026)!!
        assertEquals(BigDecimal("25.75"), CanadianIncomeTax.rateAt(quebec, 13_224_501))
        assertNull(CanadianIncomeTax.federalBrackets(2027))
        assertNull(CanadianIncomeTax.rateAt(federal, -1))
    }
}
