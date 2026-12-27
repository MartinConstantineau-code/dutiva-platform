package com.example.finance

import java.math.BigDecimal
import java.text.NumberFormat
import java.time.LocalDate
import java.util.Locale

/** Manually recorded room, not a CRA calculation or account balance. */
val trackedRegisteredTypes = listOf(CanadianAccountType.TFSA, CanadianAccountType.FHSA, CanadianAccountType.RRSP)
const val MAX_REGISTERED_CENTS = 100_000_000_000L

/** Strict decimal entry: no grouping, expression, rounding or ambiguous thousands separators. */
fun parseRegisteredCents(raw: String, locale: Locale = CanadianLocale.current()): Long? {
    val value = raw.trim()
    val pattern = if (locale.language == "fr") Regex("[0-9]+(?:[.,][0-9]{1,2})?") else Regex("[0-9]+(?:\\.[0-9]{1,2})?")
    if (!pattern.matches(value)) return null
    return runCatching { BigDecimal(value.replace(',', '.')).movePointRight(2).longValueExact() }
        .getOrNull()?.takeIf { it in 0..MAX_REGISTERED_CENTS }
}

fun registeredCurrency(cents: Long, locale: Locale = CanadianLocale.current()): String =
    NumberFormat.getCurrencyInstance(CanadianLocale.current(locale)).format(BigDecimal.valueOf(cents, 2))

data class RegisteredAccount(val id: String, val name: String, val type: CanadianAccountType)

enum class RegisteredEntryKind {
    CONTRIBUTION,
    WITHDRAWAL,
    DIRECT_SAME_TYPE_TRANSFER,
    RRSP_TO_FHSA_TRANSFER,
    NEEDS_REVIEW;

    fun validFor(type: CanadianAccountType): Boolean =
        type in trackedRegisteredTypes && (this != RRSP_TO_FHSA_TRANSFER || type == CanadianAccountType.FHSA)
}

data class RegisteredEntry(
    val id: String,
    val accountId: String,
    val type: CanadianAccountType,
    val kind: RegisteredEntryKind,
    val amountCents: Long,
    val date: LocalDate
)

/** The user confirms their available room across every account of that type through asOf, inclusive. */
data class RoomSnapshot(val type: CanadianAccountType, val amountCents: Long, val asOf: LocalDate)

enum class RoomStatus { NEEDS_SNAPSHOT, NEEDS_REVIEW, ESTIMATE, POTENTIAL_EXCESS }

data class RegisteredRoom(
    val status: RoomStatus,
    val remainingCents: Long? = null,
    val countedContributionsCents: Long = 0L
)

object RegisteredRoomEstimator {
    fun estimate(
        type: CanadianAccountType,
        snapshot: RoomSnapshot?,
        entries: List<RegisteredEntry>,
        today: LocalDate
    ): RegisteredRoom {
        if (type !in trackedRegisteredTypes || snapshot == null || snapshot.type != type ||
            snapshot.asOf.year != today.year || snapshot.asOf > today ||
            snapshot.amountCents !in 0..MAX_REGISTERED_CENTS
        ) return RegisteredRoom(RoomStatus.NEEDS_SNAPSHOT)

        if (entries.any { it.type == type && it.date > today }) return RegisteredRoom(RoomStatus.NEEDS_REVIEW)
        val relevant = entries.filter { it.type == type && it.date > snapshot.asOf }
        // Complex/corrective withdrawals, HBP/LLP, spouse plans, eligibility changes, and
        // early-year RRSP deduction allocation require a refreshed manually confirmed snapshot.
        if (relevant.any {
            !it.kind.validFor(type) || it.amountCents !in 1..MAX_REGISTERED_CENTS ||
                it.kind == RegisteredEntryKind.NEEDS_REVIEW ||
                (type == CanadianAccountType.FHSA && it.kind == RegisteredEntryKind.WITHDRAWAL) ||
                (type == CanadianAccountType.RRSP && it.kind == RegisteredEntryKind.CONTRIBUTION && it.date.dayOfYear <= 60)
        }) return RegisteredRoom(RoomStatus.NEEDS_REVIEW)

        val counted = runCatching {
            relevant.filter { it.kind == RegisteredEntryKind.CONTRIBUTION || it.kind == RegisteredEntryKind.RRSP_TO_FHSA_TRANSFER }
                .fold(0L) { sum, entry -> Math.addExact(sum, entry.amountCents) }
        }.getOrNull() ?: return RegisteredRoom(RoomStatus.NEEDS_REVIEW)
        val remaining = snapshot.amountCents - counted
        return RegisteredRoom(if (remaining < 0) RoomStatus.POTENTIAL_EXCESS else RoomStatus.ESTIMATE, remaining, counted)
    }
}
