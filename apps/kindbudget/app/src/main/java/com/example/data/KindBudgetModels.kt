package com.example.data

import androidx.annotation.Keep
import com.example.finance.BudgetMoney
import com.google.firebase.Timestamp
import com.google.firebase.firestore.DocumentId
import com.google.firebase.firestore.Exclude
import com.google.firebase.firestore.IgnoreExtraProperties
import com.google.firebase.firestore.PropertyName
import com.google.firebase.firestore.ServerTimestamp

enum class MoodTag(val label: String, val gentleHint: String) {
    PLANNED("Planned", "Right on track"),
    ESSENTIAL("Essential", "Taking care of basics"),
    TREAT("Treat", "Joyful intentional spend"),
    IMPULSE("Impulse", "Noticed with kindness — no shame");

    companion object {
        fun fromRaw(raw: String): MoodTag =
            entries.firstOrNull { it.name == raw } ?: PLANNED
    }
}

enum class ImpulseStatus {
    COOLING,
    RESISTED,
    PURCHASED;

    companion object {
        fun fromRaw(raw: String): ImpulseStatus =
            entries.firstOrNull { it.name == raw } ?: COOLING
    }
}

enum class DebtStrategy(val label: String, val subtitle: String) {
    SNOWBALL("ADHD Snowball", "Smallest balance first for fast momentum wins"),
    AVALANCHE("Interest Avalanche", "Highest APR first to minimize total interest")
}

enum class CalmPalette(val label: String, val description: String, val moodTag: String) {
    SAGE("Soft Sage", "Classic botanical green & warm linen", "Botanical"),
    SAND("Warm Sand", "Sun-warmed oat, clay & honey", "Warm Oat"),
    MIST("Cool Mist", "Quiet sea-glass slate & soft cloud", "Sea-Glass"),
    LAVENDER("Dusk Lavender", "Calming twilight violet & lilac linen", "Twilight"),
    TERRACOTTA("Sunset Clay", "Cozy spiced terracotta & apricot parchment", "Cozy Clay"),
    FOREST("Midnight Cedar", "Deep evergreen cedar & sunlit eucalyptus", "Deep Cedar");

    companion object {
        fun fromRaw(raw: String): CalmPalette =
            entries.firstOrNull { it.name == raw } ?: SAGE
    }
}

enum class ThemeMode(val label: String) {
    SYSTEM("Auto"),
    LIGHT("Light"),
    DARK("Dark");

    companion object {
        fun fromRaw(raw: String): ThemeMode =
            entries.firstOrNull { it.name == raw } ?: SYSTEM
    }
}

enum class TransactionEntryType(val label: String) {
    EXPENSE("Expense"),
    REFUND("Refund"),
    INCOME("Income"),
    TRANSFER("Transfer");

    companion object {
        fun fromRaw(raw: String): TransactionEntryType =
            entries.firstOrNull { it.name == raw } ?: EXPENSE
    }
}

object TaxCategoryOptions {
    val presets: List<String> = listOf(
        "Home Office",
        "Software & Tools",
        "Medical & Health",
        "Travel & Mileage",
        "Supplies & Gear",
        "Education",
        "Charity & Giving"
    )
}

enum class PaydayCadence(val label: String, val hint: String, val paydaysPerMonth: Double) {
    MONTHLY("Monthly", "Steady once-a-month budget rhythm", 1.0),
    BIWEEKLY("Biweekly", "Every two weeks — smooth bill buffer", 2.167),
    WEEKLY("Weekly", "Weekly check-ins & quick pacing", 4.333),
    VARIABLE("Variable", "Freelance or irregular income — flexible baseline", 2.0);

    companion object {
        fun fromRaw(raw: String): PaydayCadence =
            entries.firstOrNull { it.name == raw } ?: MONTHLY
    }
}

fun currentCalendarMonthKey(nowMillis: Long = System.currentTimeMillis()): String {
    val cal = java.util.Calendar.getInstance().apply { timeInMillis = nowMillis }
    val year = cal.get(java.util.Calendar.YEAR)
    val month = cal.get(java.util.Calendar.MONTH) + 1
    return "%04d-%02d".format(java.util.Locale.US, year, month)
}

enum class RewardAnimation(
    val title: String,
    val description: String,
    val costTokens: Long
) {
    STARBURST(
        title = "Golden Starburst",
        description = "Warm golden stars radiating gently from the center",
        costTokens = 0L
    ),
    LEAF_SHOWER(
        title = "Botanical Leaf Drift",
        description = "Soothing sage & eucalyptus leaves floating softly",
        costTokens = 40L
    ),
    FIREFLY_GLOW(
        title = "Calm Firefly Lanterns",
        description = "Soft glowing amber fireflies drifting upward",
        costTokens = 80L
    ),
    AURORA_RIPPLE(
        title = "Serene Aurora Waves",
        description = "Expanding concentric sage, amber, and lavender ripples",
        costTokens = 120L
    ),
    CONFETTI_BLOOM(
        title = "Joyful Pastel Confetti",
        description = "Playful tactile confetti burst for big dopamine wins",
        costTokens = 160L
    );

    companion object {
        fun fromRaw(raw: String): RewardAnimation =
            entries.firstOrNull { it.name == raw } ?: STARBURST
    }
}

enum class FreshStartMode {
    ROUTINE_ONLY,
    RESET_MONTH_CYCLE,
    RESET_ALL_NUMBERS
}

@Keep
@IgnoreExtraProperties
data class UserProfile(
    @DocumentId val id: String = "",
    val userId: String = "",
    val displayName: String = "",
    val monthlyIncomeCents: Long = 0L,
    val incomeBaselineMonthlyCents: Long = 0L,
    val sparkTokens: Long = 25L,
    val totalTokensEarned: Long = 25L,
    val totalImpulseSavedCents: Long = 0L,
    val activeAnimation: String = RewardAnimation.STARBURST.name,
    val unlockedAnimations: List<String> = listOf(RewardAnimation.STARBURST.name),
    val lowStimMode: Boolean = false,
    val focusMode: Boolean = true,
    // Personal-first home upgrade: legacy profiles without this field receive Focus.
    val personalHomeMode: String = "FOCUS",
    val showRewardFeedback: Boolean = false,
    val defaultCoolingHours: Long = 24L,
    val calmPalette: String = CalmPalette.SAGE.name,
    val themeMode: String = ThemeMode.SYSTEM.name,
    val dyslexiaSpacing: Boolean = false,
    val textScaleLevel: Long = 0L,
    val hapticsEnabled: Boolean = true,
    val onboardingCompleted: Boolean = false,
    val freshStartMillis: Long = 0L,
    val freshStartResetsNumbers: Boolean = false,
    val paydayCadence: String = PaydayCadence.MONTHLY.name,
    val showLoggingStrip: Boolean = true,
    val showImpulseCard: Boolean = true,
    val showSnapshotTrio: Boolean = true,
    val showRecentMoments: Boolean = true,
    val showSavingsReminderCard: Boolean = true,
    val showStreakCalendar: Boolean = true,
    val reserveBillsInSafeToSpend: Boolean = true,
    val recentCheckInDays: List<String> = emptyList(),
    val gentleRemindersEnabled: Boolean = false,
    val taxAwareEnabled: Boolean = false,
    val taxSetAsideBasisPoints: Long = 2_500L,
    // An unset province is intentionally unknown, never inferred from device location.
    val canadianProvinceCode: String = "",
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun currentAnimation(): RewardAnimation = RewardAnimation.fromRaw(activeAnimation)
    fun currentPalette(): CalmPalette = CalmPalette.fromRaw(calmPalette)
    fun currentThemeMode(): ThemeMode = ThemeMode.fromRaw(themeMode)
    fun currentPaydayCadence(): PaydayCadence = PaydayCadence.fromRaw(paydayCadence)

    fun textScaleMultiplier(): Float = when (textScaleLevel) {
        1L -> 1.10f
        2L -> 1.22f
        else -> 1.0f
    }

    fun levelTitle(): String = when {
        totalTokensEarned >= 500 -> "Golden Canopy"
        totalTokensEarned >= 250 -> "Calm Sage"
        totalTokensEarned >= 120 -> "Steady Oak"
        totalTokensEarned >= 50 -> "Growing Sprout"
        else -> "Gentle Seedling"
    }

    fun nextLevelThreshold(): Long = when {
        totalTokensEarned >= 500 -> 1000L
        totalTokensEarned >= 250 -> 500L
        totalTokensEarned >= 120 -> 250L
        totalTokensEarned >= 50 -> 120L
        else -> 50L
    }
}

@Keep
@IgnoreExtraProperties
data class BudgetCategory(
    @DocumentId val id: String = "",
    val userId: String = "",
    val name: String = "",
    val iconKey: String = "groceries",
    val colorKey: String = "sage",
    val monthlyLimitCents: Long = 30_000L,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
}

@Keep
@IgnoreExtraProperties
data class SpendTransaction(
    @DocumentId val id: String = "",
    val userId: String = "",
    val title: String = "",
    val amountCents: Long = 0L,
    val categoryId: String = "",
    val categoryName: String = "",
    val moodTag: String = MoodTag.PLANNED.name,
    val note: String? = null,
    val occurredAtMillis: Long = 0L,
    val entryType: String = TransactionEntryType.EXPENSE.name,
    @get:PropertyName("isPreTaxIncome")
    val isPreTaxIncome: Boolean = false,
    @get:PropertyName("isTaxDeductible")
    val isTaxDeductible: Boolean = false,
    val taxCategory: String? = null,
    val accountId: String? = null,
    val accountBalanceDeltaCents: Long? = null,
    val linkedDebtId: String? = null,
    val debtBalanceReductionCents: Long? = null,
    val transferToAccountId: String? = null,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    @Exclude
    fun parsedMoodTag(): MoodTag = MoodTag.fromRaw(moodTag)

    @Exclude
    fun parsedEntryType(): TransactionEntryType = TransactionEntryType.fromRaw(entryType)

    /**
     * Exact signed cent impact on net spending totals: expenses add, refunds subtract,
     * and income/transfers do not alter spending totals.
     */
    @Exclude
    fun signedBudgetImpactCents(): Long = when (parsedEntryType()) {
        TransactionEntryType.EXPENSE -> amountCents
        TransactionEntryType.REFUND -> -amountCents
        TransactionEntryType.INCOME, TransactionEntryType.TRANSFER -> 0L
    }
}

@Keep
@IgnoreExtraProperties
data class SavingsGoal(
    @DocumentId val id: String = "",
    val userId: String = "",
    val name: String = "",
    val iconKey: String = "savings",
    val targetAmountCents: Long = 50_000L,
    val currentAmountCents: Long = 0L,
    val highestMilestonePct: Long = 0L,
    val targetDateMillis: Long = 0L,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    @Exclude
    fun remainingAmountCents(): Long =
        (targetAmountCents - currentAmountCents).coerceAtLeast(0L)

    @Exclude
    fun hasReachedTarget(): Boolean =
        targetAmountCents > 0L && currentAmountCents >= targetAmountCents

    fun progressFraction(): Float =
        if (targetAmountCents <= 0L || currentAmountCents <= 0L) 0f
        else (currentAmountCents.toDouble() / targetAmountCents.toDouble()).toFloat().coerceIn(0f, 1f)

    fun progressPercentInt(): Int {
        if (targetAmountCents <= 0L || currentAmountCents <= 0L) return 0
        return BudgetMoney.percentFloor(currentAmountCents, targetAmountCents).coerceIn(0, 100)
    }

    fun milestonePercent(): Long {
        val pct = progressPercentInt()
        return when {
            pct >= 100 -> 100L
            pct >= 75 -> 75L
            pct >= 50 -> 50L
            pct >= 25 -> 25L
            else -> 0L
        }
    }

    /**
     * Calculates the exact calm per-payday amount needed to hit [targetDateMillis],
     * or null if no target date is set or the jar is already funded.
     */
    fun suggestedPerPaydayCents(cadence: PaydayCadence, nowMillis: Long = System.currentTimeMillis()): Long? {
        if (targetDateMillis <= 0L) return null
        val remainingCents = remainingAmountCents()
        if (remainingCents <= 0L) return 0L
        val daysLeft = ((targetDateMillis - nowMillis) / 86_400_000.0).coerceAtLeast(1.0)
        val paydaysLeft = when (cadence) {
            PaydayCadence.WEEKLY -> (daysLeft / 7.0)
            PaydayCadence.BIWEEKLY -> (daysLeft / 14.0)
            PaydayCadence.MONTHLY -> (daysLeft / 30.44)
            PaydayCadence.VARIABLE -> (daysLeft / 15.0)
        }.coerceAtLeast(1.0)
        return kotlin.math.ceil(remainingCents / paydaysLeft).toLong()
    }

    fun daysUntilTarget(nowMillis: Long = System.currentTimeMillis()): Int? {
        if (targetDateMillis <= 0L) return null
        if (targetDateMillis <= nowMillis) return 0
        return localDayDifference(startOfLocalDayMillis(nowMillis), startOfLocalDayMillis(targetDateMillis)).coerceAtLeast(1)
    }
}

@Keep
@IgnoreExtraProperties
data class DebtItem(
    @DocumentId val id: String = "",
    val userId: String = "",
    val name: String = "",
    val originalBalanceCents: Long = 100_000L,
    val currentBalanceCents: Long = 100_000L,
    val aprBasisPoints: Long = 1_800L,
    val minimumPaymentCents: Long = 3_500L,
    val dueDayOfMonth: Long = 15L,
    val statementClosedEpochDay: Long? = null,
    val statementDueEpochDay: Long? = null,
    val paidOff: Boolean = false,
    val lastPaidMonthKey: String = "",
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun isPaidForMonth(monthKey: String = currentCalendarMonthKey()): Boolean =
        paidOff || (lastPaidMonthKey.isNotBlank() && lastPaidMonthKey == monthKey)

    fun paidFraction(): Float =
        if (originalBalanceCents <= 0L) 0f
        else ((originalBalanceCents - currentBalanceCents).toDouble() / originalBalanceCents.toDouble()).toFloat().coerceIn(0f, 1f)
}

@Keep
@IgnoreExtraProperties
data class ImpulseItem(
    @DocumentId val id: String = "",
    val userId: String = "",
    val itemName: String = "",
    val estimatedPriceCents: Long = 0L,
    val categoryName: String = "Fun & Dopamine",
    val reasonOne: String = "",
    val reasonTwo: String = "",
    val reasonThree: String = "",
    val coolingHours: Long = 24L,
    val startedAtMillis: Long = 0L,
    val unlockAtMillis: Long = 0L,
    val status: String = ImpulseStatus.COOLING.name,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun parsedStatus(): ImpulseStatus = ImpulseStatus.fromRaw(status)
}

@Keep
@IgnoreExtraProperties
data class SubscriptionReminder(
    @DocumentId val id: String = "",
    val userId: String = "",
    val name: String = "",
    val amountCents: Long = 0L,
    val dueDayOfMonth: Long = 1L,
    @get:PropertyName("isFreeTrial")
    val isFreeTrial: Boolean = false,
    val trialEndMillis: Long = 0L,
    val handled: Boolean = false,
    val lastHandledMonthKey: String = "",
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    /**
     * Free trials stay handled once resolved. Recurring monthly bills automatically
     * reset to unhandled at the start of every new calendar month!
     */
    fun isHandledForMonth(monthKey: String = currentCalendarMonthKey()): Boolean {
        if (isFreeTrial) return handled
        if (lastHandledMonthKey.isNotBlank()) return lastHandledMonthKey == monthKey
        return handled
    }
}

enum class CoachActionType {
    LOG_SPEND,
    IMPULSE_PAUSE,
    SAVINGS_DEPOSIT,
    UPDATE_BUCKET_LIMIT,
    UPDATE_MONTHLY_BUDGET;

    companion object {
        fun fromRaw(raw: String?): CoachActionType? =
            entries.firstOrNull { it.name.equals(raw, ignoreCase = true) }
    }
}

@Keep
@IgnoreExtraProperties
data class CoachChatEntry(
    @DocumentId val id: String = "",
    val userId: String = "",
    @get:PropertyName("isUser")
    val isUser: Boolean = false,
    val text: String = "",
    val actionType: String? = null,
    val actionTitle: String? = null,
    val actionAmountCents: Long? = null,
    val actionCategory: String? = null,
    val actionExecuted: Boolean = false,
    val sentAtMillis: Long = 0L,
    @ServerTimestamp val createdAt: Timestamp? = null,
    @ServerTimestamp val updatedAt: Timestamp? = null
) {
    fun parsedActionType(): CoachActionType? = CoachActionType.fromRaw(actionType)
}

enum class CelebrationKind {
    SAVINGS,
    UNDER_BUDGET,
    MILESTONE,
    GENERAL
}

data class DopamineCelebration(
    val id: Long = System.nanoTime(),
    val title: String,
    val subtitle: String,
    val tokensEarned: Long,
    val animation: RewardAnimation,
    val milestoneHighlight: Boolean = false,
    val affirmation: String? = null,
    val kind: CelebrationKind = CelebrationKind.GENERAL,
    val microReward: Boolean = false,
    val badgeLabel: String? = null
)
