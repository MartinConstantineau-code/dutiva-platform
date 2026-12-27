package com.example.ai

import com.example.data.MoodTag
import com.example.data.SpendTransaction
import com.example.data.TransactionEntryType
import com.example.finance.BudgetMoney
import java.util.Calendar
import java.util.Locale

enum class AdhdPatternKind {
    LATE_NIGHT,
    WEEKEND_DRIFT,
    DOPAMINE_DRIPS,
    RECURRING_DRAIN,
    TAX_READY
}

data class AdhdSpendingPattern(
    val id: String,
    val kind: AdhdPatternKind,
    val title: String,
    val headlineMetric: String,
    val gentleInsight: String,
    val tinyIdea: String
)

/**
 * 100% On-device deterministic ADHD spending pattern detector.
 * Surfaces shame-free, high-signal observations from real logged transactions
 * (late-night impulses, weekend drift, small dopamine drips, frequent spots, tax wins).
 */
object AdhdPatternDetector {

    fun analyze(
        transactions: List<SpendTransaction>,
        taxAwareEnabled: Boolean = false,
        asOfMillis: Long = System.currentTimeMillis()
    ): List<AdhdSpendingPattern> {
        val cutoff = asOfMillis - java.util.concurrent.TimeUnit.DAYS.toMillis(90)
        val expenses = transactions.filter {
            it.parsedEntryType() == TransactionEntryType.EXPENSE &&
                it.amountCents > 0L && it.occurredAtMillis in cutoff..asOfMillis
        }
        if (expenses.isEmpty()) return emptyList()

        val patterns = mutableListOf<AdhdSpendingPattern>()
        val cal = Calendar.getInstance()

        fun localEpochDay(millis: Long): Long {
            cal.timeInMillis = millis
            return java.time.LocalDate.of(
                cal.get(Calendar.YEAR),
                cal.get(Calendar.MONTH) + 1,
                cal.get(Calendar.DAY_OF_MONTH)
            ).toEpochDay()
        }

        // 1. Late-Night Treats & Impulses (9 PM .. 4:59 AM)
        val lateNight = expenses.filter { tx ->
            if (tx.occurredAtMillis <= 0L) return@filter false
            cal.timeInMillis = tx.occurredAtMillis
            val hour = cal.get(Calendar.HOUR_OF_DAY)
            hour >= 21 || hour < 5
        }
        if (lateNight.size >= 3 && lateNight.map { localEpochDay(it.occurredAtMillis) }.distinct().size >= 2) {
            val lateTotalCents = runCatching { lateNight.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) } }.getOrNull() ?: return emptyList()
            val lateTotal = BudgetMoney.dollars(lateTotalCents)
            val lateImpulseOrTreat = lateNight.count {
                it.parsedMoodTag() == MoodTag.IMPULSE || it.parsedMoodTag() == MoodTag.TREAT
            }
            patterns.add(
                AdhdSpendingPattern(
                    id = "late_night",
                    kind = AdhdPatternKind.LATE_NIGHT,
                    title = "Late-night spending",
                    headlineMetric = "${lateNight.size}x after 9 PM • $${"%.0f".format(Locale.US, lateTotal)}",
                    gentleInsight = if (lateImpulseOrTreat > 0) {
                        "You tagged $lateImpulseOrTreat of these as treats or impulses."
                    } else {
                        "Several recorded purchases occurred late in the evening. This may reflect your schedule."
                    },
                    tinyIdea = "If you want, pause non-essential purchases at times you find difficult."
                )
            )
        }

        // 2. Small Dopamine Drips (under $15)
        val smallDrips = expenses.filter { it.amountCents in 1..1499 &&
            it.parsedMoodTag() in setOf(MoodTag.IMPULSE, MoodTag.TREAT) }
        if (smallDrips.size >= 3) {
            val dripTotal = BudgetMoney.dollars(runCatching { smallDrips.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) } }.getOrNull() ?: return emptyList())
            patterns.add(
                AdhdSpendingPattern(
                    id = "dopamine_drips",
                    kind = AdhdPatternKind.DOPAMINE_DRIPS,
                    title = "Small treats in your records",
                    headlineMetric = "${smallDrips.size} buys under $15 • $${"%.0f".format(Locale.US, dripTotal)}",
                    gentleInsight = "Your tagged treats add up to $${"%.0f".format(Locale.US, dripTotal)}.",
                    tinyIdea = "Give yourself a guilt-free weekly Fun & Dopamine allowance so treats stay joyful."
                )
            )
        }

        // 3. Weekend vs Weekday Drift
        var weekendTotalCents = 0L
        var weekdayTotalCents = 0L
        val weekendDays = mutableSetOf<String>()
        val weekdayDays = mutableSetOf<String>()
        expenses.forEach { tx ->
            if (tx.occurredAtMillis <= 0L) return@forEach
            cal.timeInMillis = tx.occurredAtMillis
            val dow = cal.get(Calendar.DAY_OF_WEEK)
            val dayKey = "${cal.get(Calendar.YEAR)}-${cal.get(Calendar.DAY_OF_YEAR)}"
            val cents = tx.amountCents
            if (dow == Calendar.SATURDAY || dow == Calendar.SUNDAY) {
                weekendTotalCents = Math.addExact(weekendTotalCents, cents)
                weekendDays.add(dayKey)
            } else {
                weekdayTotalCents = Math.addExact(weekdayTotalCents, cents)
                weekdayDays.add(dayKey)
            }
        }
        if (weekendDays.size >= 3 && weekdayDays.size >= 5) {
            val avgWeekendCents = weekendTotalCents / weekendDays.size
            val avgWeekdayCents = weekdayTotalCents / weekdayDays.size
            if (avgWeekendCents * 4 > avgWeekdayCents * 5 && avgWeekendCents >= 2000L) {
                val ratio = avgWeekendCents.toDouble() / avgWeekdayCents.coerceAtLeast(1L).toDouble()
                val avgWeekend = BudgetMoney.dollars(avgWeekendCents)
                val avgWeekday = BudgetMoney.dollars(avgWeekdayCents)
                patterns.add(
                    AdhdSpendingPattern(
                        id = "weekend_drift",
                        kind = AdhdPatternKind.WEEKEND_DRIFT,
                        title = "Weekend Tempo Shift",
                        headlineMetric = "${"%.1f".format(Locale.US, ratio)}x higher on Sat/Sun",
                        gentleInsight = "Your active weekend days average $${"%.0f".format(Locale.US, avgWeekend)} vs. $${"%.0f".format(Locale.US, avgWeekday)} on weekdays.",
                        tinyIdea = "Do a 60-second Check-In on Friday afternoon to pick a calm weekend cushion."
                    )
                )
            }
        }

        // Repeated merchant evidence: at least three distinct dated observations
        // with a consistent approximate cadence. This is a conservative product heuristic;
        // repetition alone is not treated as proof of a subscription or recurring obligation.
        fun hasConsistentCadence(list: List<SpendTransaction>): Boolean {
            val days = list.map { localEpochDay(it.occurredAtMillis) }.distinct().sorted()
            if (days.size < 3) return false
            val gaps = days.zipWithNext().map { (a, b) -> b - a }
            val median = gaps.sorted()[gaps.size / 2]
            return median in 5L..45L && gaps.all { kotlin.math.abs(it - median) <= 3L }
        }
        val topSpot = expenses
            .groupBy { it.title.trim().lowercase(Locale.US) }
            .values
            .filter { it.size >= 3 && hasConsistentCadence(it) }
            .maxByOrNull { list -> list.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) } }
        if (topSpot != null) {
            val spotTotal = BudgetMoney.dollars(runCatching { topSpot.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) } }.getOrNull() ?: return emptyList())
            val displayName = topSpot.first().title
            patterns.add(
                AdhdSpendingPattern(
                    id = "top_spot",
                    kind = AdhdPatternKind.RECURRING_DRAIN,
                    title = "Repeated merchant",
                    headlineMetric = "$displayName • ${topSpot.size}x ($${"%.0f".format(Locale.US, spotTotal)})",
                    gentleInsight = "$displayName appears on a repeated schedule in your records; no reason for the spending is inferred.",
                    tinyIdea = "Keep it in your Favorites or set a mini-cushion so it never feels like a surprise."
                )
            )
        }

        // 5. Tax-review receipt tracking
        if (taxAwareEnabled) {
            val deductibles = expenses.filter { it.isTaxDeductible }
            if (deductibles.isNotEmpty()) {
                val dedTotal = BudgetMoney.dollars(runCatching { deductibles.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) } }.getOrNull() ?: return emptyList())
                patterns.add(
                    AdhdSpendingPattern(
                        id = "tax_wins",
                        kind = AdhdPatternKind.TAX_READY,
                        title = "Tax-Time Peace of Mind",
                        headlineMetric = "${deductibles.size} flagged receipts • $${"%.0f".format(Locale.US, dedTotal)}",
                        gentleInsight = "These entries are flagged for review, not confirmed deductions.",
                        tinyIdea = "Export your Tax-Ready CSV anytime from Insights or Settings."
                    )
                )
            }
        }

        return patterns.take(4)
    }
}
