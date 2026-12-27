package com.example.ui

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.util.Log
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.R
import com.example.ai.AdhdPatternDetector
import com.example.ai.AdhdSpendingPattern
import com.example.ai.AdhdTaxRadarEngine
import com.example.ai.AdhdTaxRadarSummary
import com.example.ai.AiInferenceSource
import com.example.ai.CoachChatTurn
import com.example.ai.CoachSuggestedAction
import com.example.ai.KindBudgetAiService
import com.example.ai.LocalAiStatus
import com.example.ai.OnDeviceReceiptOcr
import com.example.ai.ParsedReceiptDraft
import com.example.ai.ParsedSpendDraft
import com.example.ai.SmartDropAiSorter
import com.example.ai.SmartDropApplySummary
import com.example.ai.SmartDropBatchRecord
import com.example.ai.SmartDropDeltaRecord
import com.example.ai.SmartDropHistoryStore
import com.example.ai.SmartDropPlan
import com.example.ai.UniversalDropPayload
import com.example.ai.UniversalMediaExtractor
import com.example.ai.isCompleteForCoach
import com.example.finance.BudgetMoney
import com.example.finance.PersonalCashPlan
import com.example.data.FinancialSnapshot
import com.example.data.FinancialSyncStatus
import com.example.data.FreshStartMode
import com.example.finance.CanadianDocumentRecognition
import com.example.finance.CanadianDocumentType
import com.example.coach.ScreenGlanceSnapshot
import com.example.coach.ScreenGlanceStateHolder
import com.example.data.AccountSummary
import com.example.data.AppearancePreferences
import com.example.data.AppearancePreferencesStore
import com.example.data.BudgetCategory
import com.example.data.CalmPalette
import com.example.data.CashAccount
import com.example.data.CashAccountStore
import com.example.data.CashAccountType
import com.example.data.CelebrationKind
import com.example.data.CoachActionType
import com.example.data.CoachConfirmation
import com.example.data.CoachHistorySnapshot
import com.example.data.exactCoachCents
import com.example.data.CoachChatEntry
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.DopamineCelebration
import com.example.data.HomeQuickPin
import com.example.data.HomeQuickPinStore
import com.example.data.ImpulseItem
import com.example.data.ImpulseStatus
import com.example.data.KindBudgetCoreRepository
import com.example.data.MoodTag
import com.example.data.ParsedInteracEntry
import com.example.data.PaydayCadence
import com.example.finance.CanadianLocale
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.RecurringRuleStore
import com.example.data.RewardAnimation
import com.example.data.SavingsGoal
import com.example.data.SavingsMicroMilestone
import com.example.data.SavingsMilestones
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.ThemeMode
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.data.advanceNextDueMillis
import com.example.data.currentCalendarMonthKey
import com.example.data.findDueAutoLogRules
import com.example.data.recurrenceAnchorDay
import com.example.data.recurringPeriodKey
import com.example.notifications.RecurringAutoLogScheduler
import com.example.ui.components.BudgetLimitCue
import com.example.ui.components.computeBudgetLimitCues
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.util.Calendar
import java.util.UUID

data class CoachChatMessage(
    val id: String = UUID.randomUUID().toString(),
    val isUser: Boolean,
    val text: String,
    val isStreaming: Boolean = false,
    val isError: Boolean = false,
    val retryPrompt: String? = null,
    val retryUserMessageId: String? = null,
    val suggestedAction: CoachSuggestedAction? = null,
    val actionExecuted: Boolean = false,
    val isExecutingAction: Boolean = false,
    val isPersisted: Boolean = false,
    val saveUnconfirmed: Boolean = false,
    val sentAtMillis: Long = 0L
)

data class CoachFailedDraft(
    val id: String = UUID.randomUUID().toString(),
    val text: String,
    val attachments: List<Uri>
)

/** Firestore may echo a write before the awaiting coroutine resumes, or much later. */
internal fun mergeCoachMessages(
    persisted: List<CoachChatMessage>,
    pending: List<CoachChatMessage>
): List<CoachChatMessage> = (persisted.filter { it.isPersisted } + pending + persisted)
    .distinctBy { it.id }
    .sortedWith(compareBy<CoachChatMessage> { it.sentAtMillis }.thenBy { it.id })

/**
 * Single-flight execution guard for Calm Coach 1-tap action cards.
 * Prevents rapid repeated taps from launching duplicate nested Firestore writes
 * while awaiting persistence and before the Firestore listener echoes `actionExecuted = true`.
 */
internal class CoachActionExecutionGuard {
    private val lock = Any()
    private val _inFlightIds = MutableStateFlow<Set<String>>(emptySet())
    val inFlightIds: StateFlow<Set<String>> = _inFlightIds.asStateFlow()

    private val _completedIds = MutableStateFlow<Set<String>>(emptySet())
    val completedIds: StateFlow<Set<String>> = _completedIds.asStateFlow()

    fun tryStart(messageId: String, alreadyExecuted: Boolean): Boolean = synchronized(lock) {
        if (messageId.isBlank() || alreadyExecuted) return false
        if (messageId in _inFlightIds.value || messageId in _completedIds.value) return false
        _inFlightIds.value = _inFlightIds.value + messageId
        true
    }

    fun finish(messageId: String, succeeded: Boolean) = synchronized(lock) {
        _inFlightIds.value = _inFlightIds.value - messageId
        if (succeeded) {
            _completedIds.value = _completedIds.value + messageId
        }
    }

    fun reset() = synchronized(lock) {
        _inFlightIds.value = emptySet()
        _completedIds.value = emptySet()
    }
}

data class ReceiptSplitEntry(
    val categoryId: String,
    val categoryName: String,
    val amountCents: Long
)

data class FavoriteSpendTemplate(
    val title: String,
    val amountCents: Long,
    val categoryId: String,
    val categoryName: String,
    val moodTag: MoodTag,
    val count: Int
)

sealed interface AiTextState {
    data object Idle : AiTextState
    data object Loading : AiTextState
    data class Streaming(val text: String) : AiTextState
    data class Success(val text: String) : AiTextState
    data class Error(val message: String) : AiTextState
}

sealed interface BrainDumpUiState {
    data object Idle : BrainDumpUiState
    data object Parsing : BrainDumpUiState
    data object Saving : BrainDumpUiState
    data object Completed : BrainDumpUiState
    data class Parsed(
        val cleanedTranscript: String,
        val drafts: List<ParsedSpendDraft>
    ) : BrainDumpUiState
    data class Error(val message: String) : BrainDumpUiState
}

sealed interface ReceiptScanUiState {
    data object Idle : ReceiptScanUiState
    data class Scanning(val stepLabel: String) : ReceiptScanUiState
    data class Ready(val ocrText: String, val draft: ParsedReceiptDraft) : ReceiptScanUiState
    data class DocumentReview(val documentTypes: List<CanadianDocumentType>) : ReceiptScanUiState
    data class Error(val message: String) : ReceiptScanUiState
}

sealed interface SmartDropUiState {
    data object Idle : SmartDropUiState
    data class Analyzing(val stepLabel: String, val sourceHint: String = "") : SmartDropUiState
    data class ReviewReady(val plan: SmartDropPlan) : SmartDropUiState
    data class DocumentReview(val documentTypes: List<CanadianDocumentType>) : SmartDropUiState
    data class Applying(val totalCount: Int) : SmartDropUiState
    data class Completed(val plan: SmartDropPlan, val summary: SmartDropApplySummary) : SmartDropUiState
    data class Error(val message: String) : SmartDropUiState
}

sealed interface KindBudgetUiState {
    data object Loading : KindBudgetUiState
    data class Error(val message: String) : KindBudgetUiState
    data class Ready(
        val profile: UserProfile,
        val budgets: List<BudgetCategory>,
        val transactions: List<SpendTransaction>,
        val savingsGoals: List<SavingsGoal>,
        val debts: List<DebtItem>,
        val impulseItems: List<ImpulseItem>,
        val reminders: List<SubscriptionReminder>,
        val debtStrategy: DebtStrategy,
        val syncStatus: FinancialSyncStatus = FinancialSyncStatus.CONFIRMED,
        val asOfMillis: Long = System.currentTimeMillis(),
        val accounts: List<CashAccount> = emptyList(),
        val accountSyncStatus: FinancialSyncStatus = FinancialSyncStatus.CONFIRMED,
        val schedules: List<RecurringRule> = emptyList(),
        val scheduleSyncStatus: FinancialSyncStatus = FinancialSyncStatus.CONFIRMED
    ) : KindBudgetUiState {

        val radarSummary: AdhdTaxRadarSummary
            get() = AdhdTaxRadarEngine.analyze(reminders, debts, transactions, nowMillis = asOfMillis)

        val monthStartMillis: Long
            get() {
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                cal.set(Calendar.DAY_OF_MONTH, 1)
                cal.set(Calendar.HOUR_OF_DAY, 0)
                cal.set(Calendar.MINUTE, 0)
                cal.set(Calendar.SECOND, 0)
                cal.set(Calendar.MILLISECOND, 0)
                return cal.timeInMillis
            }

        val activeCycleStartMillis: Long
            get() = maxOf(monthStartMillis, profile.freshStartMillis)

        val thisMonthTransactions: List<SpendTransaction>
            get() {
                val start = if (profile.freshStartResetsNumbers) activeCycleStartMillis else monthStartMillis
                val now = asOfMillis
                return transactions.filter { it.occurredAtMillis in start..now }
            }

        val daysSinceLastLog: Int?
            get() {
                val latest = transactions.filter { it.occurredAtMillis <= asOfMillis }.maxOfOrNull { it.occurredAtMillis } ?: return null
                val diff = (asOfMillis - latest).coerceAtLeast(0L)
                return (diff / 86_400_000L).toInt()
            }

        val isFreshStartActiveThisMonth: Boolean
            get() = profile.freshStartMillis in monthStartMillis..asOfMillis

        val shouldShowWelcomeBackBanner: Boolean
            get() {
                val gapDays = daysSinceLastLog
                val freshStartRecently = profile.freshStartMillis > 0L &&
                    (asOfMillis - profile.freshStartMillis) in 0L until (3L * 86_400_000L)
                val hadGap = gapDays != null && gapDays >= 3 && !freshStartRecently
                val shiftedPastBudget = (totalMonthlyBudgetCents ?: 0L) > 0L && (remainingThisMonthCents ?: 0L) < 0L
                return hadGap || shiftedPastBudget
            }

        private fun sumCents(amounts: Iterable<Long>): Long =
            amounts.fold(0L) { total, amount -> Math.addExact(total, amount) }
        private fun exactOrUnavailable(block: () -> Long): Long? = runCatching(block).getOrNull()

        private val planCents: Long get() =
            if (budgets.isNotEmpty()) sumCents(budgets.map { it.monthlyLimitCents })
            else profile.monthlyIncomeCents

        private fun entryCents(type: TransactionEntryType, preTaxOnly: Boolean = false): Long =
            sumCents(thisMonthTransactions.filter {
                it.parsedEntryType() == type && (!preTaxOnly || it.isPreTaxIncome)
            }.map { it.amountCents })

        val totalMonthlyBudgetCents: Long? get() = exactOrUnavailable { planCents }
        val thisMonthExpensesCents: Long? get() = exactOrUnavailable { entryCents(TransactionEntryType.EXPENSE) }
        val thisMonthRefundsCents: Long? get() = exactOrUnavailable { entryCents(TransactionEntryType.REFUND) }
        val thisMonthIncomeCents: Long? get() = exactOrUnavailable { entryCents(TransactionEntryType.INCOME) }
        val thisMonthPreTaxIncomeCents: Long? get() = exactOrUnavailable { entryCents(TransactionEntryType.INCOME, true) }

        private val taxCents: Long get() = if (profile.taxAwareEnabled)
            BudgetMoney.reserve(entryCents(TransactionEntryType.INCOME, true), profile.taxSetAsideBasisPoints)
            else 0L

        val taxSetAsideThisMonthCents: Long? get() = exactOrUnavailable { taxCents }

        val yearStartMillis: Long
            get() {
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                cal.set(Calendar.MONTH, Calendar.JANUARY)
                cal.set(Calendar.DAY_OF_MONTH, 1)
                cal.set(Calendar.HOUR_OF_DAY, 0)
                cal.set(Calendar.MINUTE, 0)
                cal.set(Calendar.SECOND, 0)
                cal.set(Calendar.MILLISECOND, 0)
                return cal.timeInMillis
            }

        val ytdTaxDeductibleTransactions: List<SpendTransaction>
            get() = transactions.filter {
                it.occurredAtMillis in yearStartMillis..asOfMillis &&
                    it.parsedEntryType() == TransactionEntryType.EXPENSE &&
                    it.isTaxDeductible
            }

        val ytdTaxDeductibleTotalCents: Long?
            get() = exactOrUnavailable { sumCents(ytdTaxDeductibleTransactions.map { it.amountCents }) }

        val ytdDeductibleByCategoryCents: Map<String, Long>
            get() = ytdTaxDeductibleTransactions
                .groupBy { it.taxCategory?.takeIf { c -> c.isNotBlank() } ?: "General tax review" }
                .mapValues { (_, list) -> sumCents(list.map { it.amountCents }) }

        private val ytdPreTaxCents: Long get() = sumCents(transactions.filter {
            it.occurredAtMillis in yearStartMillis..asOfMillis &&
                it.parsedEntryType() == TransactionEntryType.INCOME && it.isPreTaxIncome
        }.map { it.amountCents })

        val ytdPreTaxIncomeTotalCents: Long? get() = exactOrUnavailable { ytdPreTaxCents }

        val ytdEstimatedTaxReserveCents: Long? get() =
            exactOrUnavailable { BudgetMoney.reserve(ytdPreTaxCents, profile.taxSetAsideBasisPoints) }

        /** Net spending this cycle (expenses minus any refunds logged). */
        val totalSpentThisMonthCents: Long?
            get() = exactOrUnavailable { (entryCents(TransactionEntryType.EXPENSE) - entryCents(TransactionEntryType.REFUND)).coerceAtLeast(0L) }

        /**
         * Unhandled recurring bills (excluding free trials) for this month, including earlier due dates.
         * An unhandled earlier reminder is not proof of non-payment, so the user can mark it handled.
         * Automatically resets each new calendar month via [SubscriptionReminder.isHandledForMonth].
         */
        val upcomingBillsThisMonth: List<SubscriptionReminder>
            get() = PersonalCashPlan.unhandledBills(reminders, transactions, asOfMillis)

        private val billCents: Long get() = if (profile.reserveBillsInSafeToSpend)
            sumCents(upcomingBillsThisMonth.map { it.amountCents }) else 0L

        val reservedUpcomingBillsCents: Long? get() = exactOrUnavailable { billCents }

        private val remainderCents: Long? by lazy {
            runCatching {
                require(monthStartMillis <= asOfMillis)
                BudgetMoney.remainder(planCents, entryCents(TransactionEntryType.EXPENSE),
                    entryCents(TransactionEntryType.REFUND), billCents, taxCents)
            }.getOrNull()
        }
        val remainingThisMonthCents: Long? get() = remainderCents
        val hasValidEstimate: Boolean get() = planCentsOrNull()?.let { it > 0 } == true && remainderCents != null
        private fun planCentsOrNull(): Long? = runCatching { planCents }.getOrNull()
        val confirmedEstimate: Boolean get() = hasValidEstimate && syncStatus == FinancialSyncStatus.CONFIRMED

        val daysLeftInMonth: Int
            get() {
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                val maxDay = cal.getActualMaximum(Calendar.DAY_OF_MONTH)
                val today = cal.get(Calendar.DAY_OF_MONTH)
                return (maxDay - today + 1).coerceAtLeast(1)
            }

        val monthProgressFraction: Float
            get() {
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                val maxDay = cal.getActualMaximum(Calendar.DAY_OF_MONTH).coerceAtLeast(1)
                val today = cal.get(Calendar.DAY_OF_MONTH).coerceIn(1, maxDay)
                return (today.toFloat() / maxDay.toFloat()).coerceIn(0f, 1f)
            }

        val cashPosition: PersonalCashPlan.Position by lazy {
            val observedLiquid = PersonalCashPlan.liquidCents(accounts, accountSyncStatus, asOfMillis)
            val earmarked = runCatching {
                PersonalCashPlan.uncoveredSavingsCents(savingsGoals, accounts, asOfMillis)
            }.getOrNull()
            val protectedCash = if (syncStatus == FinancialSyncStatus.CONFIRMED && earmarked != null) {
                runCatching {
                    val bills = sumCents(upcomingBillsThisMonth.map { it.amountCents })
                    var debtMins = 0L
                    for (debt in debts) {
                        if (!debt.paidOff && debt.currentBalanceCents > 0L) {
                            val min = requireNotNull(PersonalCashPlan.outstandingMinimum(debt, transactions, asOfMillis))
                            debtMins = Math.addExact(debtMins, min)
                        }
                    }
                    Math.addExact(Math.addExact(bills, debtMins), Math.addExact(taxCents, earmarked))
                }.getOrNull()
            } else null
            PersonalCashPlan.Position(
                monthlyRoomCents = remainderCents,
                observedLiquidCents = observedLiquid,
                protectedCashCents = protectedCash,
                days = daysLeftInMonth,
                earmarkedCents = earmarked ?: 0L
            )
        }

        val safeToSpendTodayCents: Long?
            get() = cashPosition.dailyCents

        val unspentBucketRoomCents: Long
            get() {
                val totalRoomCents = budgets.fold(0L) { total, bucket ->
                    val spentCents = spentForCategoryCents(bucket) ?: 0L
                    Math.addExact(total, (bucket.monthlyLimitCents - spentCents).coerceAtLeast(0L))
                }
                val wholePlanCap = remainderCents?.coerceAtLeast(0L) ?: 0L
                return minOf(totalRoomCents, wholePlanCap)
            }

        val adhdPatterns: List<AdhdSpendingPattern>
            get() = AdhdPatternDetector.analyze(transactions, profile.taxAwareEnabled, asOfMillis = asOfMillis)

        /**
         * Top 5 frequent purchases learned automatically from logged expenses for 1-tap re-logging.
         */
        val favoriteSpends: List<FavoriteSpendTemplate>
            get() {
                val expenses = transactions.filter {
                    it.occurredAtMillis in 1L..asOfMillis && it.parsedEntryType() == TransactionEntryType.EXPENSE
                }
                if (expenses.isEmpty()) return emptyList()
                val grouped = expenses.groupBy {
                    it.title.trim().lowercase() + "|" + it.categoryName.trim().lowercase()
                }
                return grouped.values
                    .mapNotNull { list ->
                        val latest = list.maxByOrNull { it.occurredAtMillis } ?: return@mapNotNull null
                        if (latest.title.isBlank() || latest.amountCents <= 0L) return@mapNotNull null
                        FavoriteSpendTemplate(
                            title = latest.title.trim(),
                            amountCents = latest.amountCents,
                            categoryId = latest.categoryId,
                            categoryName = latest.categoryName,
                            moodTag = latest.parsedMoodTag(),
                            count = list.size
                        ) to latest.occurredAtMillis
                    }
                    .sortedWith(
                        compareByDescending<Pair<FavoriteSpendTemplate, Long>> { it.first.count }
                            .thenByDescending { it.second }
                    )
                    .map { it.first }
                    .take(5)
            }

        /**
         * Calendar day keys ("YYYY-MM-DD") where the user showed up (logged a spend,
         * completed a 60s check-in, boosted a savings jar, or paused an impulse).
         */
        val activeCheckInDayKeys: Set<String>
            get() {
                val days = linkedSetOf<String>()
                days.addAll(profile.recentCheckInDays)
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                fun addMillis(millis: Long) {
                    if (millis <= 0L || millis > asOfMillis) return
                    cal.timeInMillis = millis
                    val y = cal.get(Calendar.YEAR)
                    val m = cal.get(Calendar.MONTH) + 1
                    val d = cal.get(Calendar.DAY_OF_MONTH)
                    days.add("%04d-%02d-%02d".format(y, m, d))
                }
                transactions.forEach { addMillis(it.occurredAtMillis) }
                impulseItems.forEach { addMillis(it.startedAtMillis) }
                savingsGoals.forEach { goal ->
                    goal.updatedAt?.toDate()?.time?.let(::addMillis)
                }
                return days
            }

        val todayDayKey: String
            get() {
                val cal = Calendar.getInstance().apply { timeInMillis = asOfMillis }
                return "%04d-%02d-%02d".format(
                    cal.get(Calendar.YEAR),
                    cal.get(Calendar.MONTH) + 1,
                    cal.get(Calendar.DAY_OF_MONTH)
                )
            }

        val checkedInToday: Boolean
            get() = profile.recentCheckInDays.contains(todayDayKey)

        val totalSavedAcrossJarsCents: Long?
            get() = exactOrUnavailable { sumCents(savingsGoals.map { it.currentAmountCents }) }

        val totalSavingsTargetCents: Long?
            get() = exactOrUnavailable { sumCents(savingsGoals.map { it.targetAmountCents }) }

        val totalDebtRemainingCents: Long?
            get() = exactOrUnavailable { sumCents(debts.filter { !it.paidOff }.map { it.currentBalanceCents }) }

        val activeCoolingItems: List<ImpulseItem>
            get() = impulseItems.filter { it.parsedStatus() == ImpulseStatus.COOLING }

        val pastImpulseItems: List<ImpulseItem>
            get() = impulseItems.filter { it.parsedStatus() != ImpulseStatus.COOLING }

        val sortedDebts: List<DebtItem>
            get() = debts.sortedWith(
                compareBy<DebtItem> { it.paidOff }
                    .thenBy { debt ->
                        when (debtStrategy) {
                            DebtStrategy.SNOWBALL -> debt.currentBalanceCents
                            DebtStrategy.AVALANCHE -> -debt.aprBasisPoints
                        }
                    }
            )

        fun spentForCategoryCents(budget: BudgetCategory): Long? {
            val matching = thisMonthTransactions.filter {
                it.categoryId == budget.id ||
                    ((it.categoryId.isBlank() || budgets.none { b -> b.id == it.categoryId }) &&
                        budgets.count { b -> b.name.equals(it.categoryName, ignoreCase = true) } == 1 &&
                        it.categoryName.equals(budget.name, ignoreCase = true))
            }
            return exactOrUnavailable {
                val expenses = sumCents(matching.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.map { it.amountCents })
                val refunds = sumCents(matching.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.map { it.amountCents })
                (expenses - refunds).coerceAtLeast(0L)
            }
        }

        val budgetLimitCues: List<BudgetLimitCue>
            get() = computeBudgetLimitCues(budgets) { spentForCategoryCents(it) ?: 0L }
    }
}

class KindBudgetViewModel(
    private val repository: KindBudgetCoreRepository,
    private val currentUserId: String,
    initialDisplayName: String,
    private val aiService: KindBudgetAiService = KindBudgetAiService(),
    private val smartDropSorter: SmartDropAiSorter = SmartDropAiSorter(),
    private val smartDropHistoryStore: SmartDropHistoryStore? = null,
    private val appearanceStore: AppearancePreferencesStore? = null,
    private val cashAccountRepository: CashAccountStore? = null,
    private val recurringRuleRepository: RecurringRuleStore? = null,
    private val homeQuickPinStore: HomeQuickPinStore? = null,
    coachContext: Context? = null
) : ViewModel() {

    @SuppressLint("StaticFieldLeak")
    private val coachAppContext = coachContext?.applicationContext

    private val _appearanceOverrides = MutableStateFlow(
        appearanceStore?.loadForUser(currentUserId) ?: AppearancePreferences()
    )
    val appearanceOverrides: StateFlow<AppearancePreferences> = _appearanceOverrides.asStateFlow()

    private val _homeQuickPins = MutableStateFlow(
        homeQuickPinStore?.loadPins(currentUserId) ?: HomeQuickPin.defaultPins
    )
    val homeQuickPins: StateFlow<List<HomeQuickPin>> = _homeQuickPins.asStateFlow()

    private val _defaultAccountId = MutableStateFlow(
        homeQuickPinStore?.loadDefaultAccountId(currentUserId)
    )
    val defaultAccountId: StateFlow<String?> = _defaultAccountId.asStateFlow()

    private val processedRecurringKeys = mutableSetOf<String>()

    private val initialDisplayNameValue = initialDisplayName
    private val _syncAttempt = MutableStateFlow(0)
    private var brainDumpJob: Job? = null
    private var coachChatJob: Job? = null
    private var coachRequestGeneration = 0L
    private val _isClearingCoachChat = MutableStateFlow(false)
    val clearingCoachChat: StateFlow<Boolean> = _isClearingCoachChat.asStateFlow()
    private val isClearingCoachChat: Boolean get() = _isClearingCoachChat.value
    private var sharedCoachJob: Job? = null
    private var smartDropJob: Job? = null

    private val _debtStrategy = MutableStateFlow(DebtStrategy.SNOWBALL)
    private val _celebration = MutableStateFlow<DopamineCelebration?>(null)
    val celebration: StateFlow<DopamineCelebration?> = _celebration.asStateFlow()

    private val _snackbarMessage = MutableStateFlow<String?>(null)
    val snackbarMessage: StateFlow<String?> = _snackbarMessage.asStateFlow()

    private val _snackbarEvent = MutableStateFlow<SnackbarEvent?>(null)
    val snackbarEvent: StateFlow<SnackbarEvent?> = _snackbarEvent.asStateFlow()

    private val _undoStack = MutableStateFlow<List<UndoRecord>>(emptyList())
    val undoStack: StateFlow<List<UndoRecord>> = _undoStack.asStateFlow()

    private val _redoStack = MutableStateFlow<List<UndoRecord>>(emptyList())
    val redoStack: StateFlow<List<UndoRecord>> = _redoStack.asStateFlow()

    private val _isApplyingUndoRedo = MutableStateFlow(false)
    val isApplyingUndoRedo: StateFlow<Boolean> = _isApplyingUndoRedo.asStateFlow()

    private val _brainDumpState = MutableStateFlow<BrainDumpUiState>(BrainDumpUiState.Idle)
    val brainDumpState: StateFlow<BrainDumpUiState> = _brainDumpState.asStateFlow()

    private val _receiptScanState = MutableStateFlow<ReceiptScanUiState>(ReceiptScanUiState.Idle)
    val receiptScanState: StateFlow<ReceiptScanUiState> = _receiptScanState.asStateFlow()

    private val _smartDropState = MutableStateFlow<SmartDropUiState>(SmartDropUiState.Idle)
    val smartDropState: StateFlow<SmartDropUiState> = _smartDropState.asStateFlow()

    private val _smartDropAutoApply = MutableStateFlow(false)
    val smartDropAutoApply: StateFlow<Boolean> = _smartDropAutoApply.asStateFlow()

    private val _smartDropHistory = MutableStateFlow(
        smartDropHistoryStore?.loadForUser(currentUserId).orEmpty()
    )
    val smartDropHistory: StateFlow<List<SmartDropBatchRecord>> = _smartDropHistory.asStateFlow()

    private val _undoingBatchId = MutableStateFlow<String?>(null)
    val undoingBatchId: StateFlow<String?> = _undoingBatchId.asStateFlow()

    private val _kindMirrorMap = MutableStateFlow<Map<String, AiTextState>>(emptyMap())
    val kindMirrorMap: StateFlow<Map<String, AiTextState>> = _kindMirrorMap.asStateFlow()

    private val _weeklyStoryState = MutableStateFlow<AiTextState>(AiTextState.Idle)
    val weeklyStoryState: StateFlow<AiTextState> = _weeklyStoryState.asStateFlow()

    private val _pendingCoachMessages = MutableStateFlow<List<CoachChatMessage>>(emptyList())

    private val _isCoachResponding = MutableStateFlow(false)
    val isCoachResponding: StateFlow<Boolean> = _isCoachResponding.asStateFlow()

    private val _localAiStatus = MutableStateFlow<LocalAiStatus>(LocalAiStatus.Checking)
    val localAiStatus: StateFlow<LocalAiStatus> = _localAiStatus.asStateFlow()

    private val _preferOnDeviceAi = MutableStateFlow(true)
    val preferOnDeviceAi: StateFlow<Boolean> = _preferOnDeviceAi.asStateFlow()

    private val _lastCoachInferenceSource = MutableStateFlow<AiInferenceSource?>(null)
    val lastCoachInferenceSource: StateFlow<AiInferenceSource?> = _lastCoachInferenceSource.asStateFlow()

    private var localAiDownloadJob: Job? = null

    private val coachActionGuard = CoachActionExecutionGuard()
    private val coachHistoryLimit = MutableStateFlow(80L)
    private val coachHistoryRefresh = MutableStateFlow(0)
    private var coachHistoryResetPending = false
    private var lastCoachHistory = CoachHistorySnapshot(emptyList(), true, emptySet())
    private val acknowledgedCoachIds = mutableSetOf<String>()
    private val _coachHistoryUnavailable = MutableStateFlow(true)
    val coachHistoryUnavailable: StateFlow<Boolean> = _coachHistoryUnavailable.asStateFlow()
    private val _coachHasEarlier = MutableStateFlow(false)
    val coachHasEarlier: StateFlow<Boolean> = _coachHasEarlier.asStateFlow()
    private val _coachDraftToRestore = MutableStateFlow<CoachFailedDraft?>(null)
    val coachDraftToRestore: StateFlow<CoachFailedDraft?> = _coachDraftToRestore.asStateFlow()

    fun consumeCoachDraftToRestore() {
        _coachDraftToRestore.value = null
    }

    fun loadEarlierCoachMessages() {
        if (_coachHasEarlier.value && !_coachHistoryUnavailable.value && !isClearingCoachChat) {
            _coachHasEarlier.value = false
            coachHistoryLimit.value += 80
        }
    }

    fun retryCoachHistory() { coachHistoryRefresh.value += 1 }

    @OptIn(ExperimentalCoroutinesApi::class)
    val coachMessages: StateFlow<List<CoachChatMessage>> =
        combine(_syncAttempt, coachHistoryLimit, coachHistoryRefresh) { _, limit, refresh -> limit to refresh }
        .flatMapLatest { (limit, refresh) ->
        combine(
            repository.observeCoachMessages(currentUserId, limit).map { snapshot ->
                if (refresh != coachHistoryRefresh.value ||
                    !repository.isSignedInAs(currentUserId) || (coachHistoryResetPending && snapshot.fromCache)) {
                    _coachHistoryUnavailable.value = true
                    return@map CoachHistorySnapshot(emptyList(), true, emptySet())
                }
                if (!snapshot.fromCache) coachHistoryResetPending = false
                if (!snapshot.fromCache || snapshot.entries.isNotEmpty()) lastCoachHistory = snapshot
                _coachHistoryUnavailable.value = snapshot.fromCache
                _coachHasEarlier.value = !snapshot.fromCache && snapshot.entries.size.toLong() >= limit
                if (snapshot.fromCache && snapshot.entries.isEmpty()) lastCoachHistory.copy(fromCache = true) else snapshot
            }.catch {
                _coachHistoryUnavailable.value = true
                _coachHasEarlier.value = false
                emit(lastCoachHistory.copy(fromCache = true))
            },
            _pendingCoachMessages,
            coachActionGuard.inFlightIds,
            coachActionGuard.completedIds
        ) { persisted, pending, inFlightIds, completedIds ->
            val greeting = createCoachGreeting(
                (uiState.value as? KindBudgetUiState.Ready)?.profile?.displayName ?: initialDisplayNameValue
            )
            val mapped = persisted.entries.map { entry ->
                val actionType = entry.parsedActionType()
                val action = if (!entry.isUser && actionType != null && !entry.actionTitle.isNullOrBlank() && entry.actionAmountCents != null) {
                    CoachSuggestedAction(
                        type = actionType,
                        title = entry.actionTitle,
                        amountCents = entry.actionAmountCents,
                        categoryName = entry.actionCategory ?: "General"
                    )
                } else null
                CoachChatMessage(
                    id = entry.id,
                    isUser = entry.isUser,
                    text = entry.text,
                    suggestedAction = action,
                    actionExecuted = entry.actionExecuted || entry.id in completedIds,
                    isExecutingAction = entry.id in inFlightIds,
                    isPersisted = !persisted.fromCache && entry.id !in persisted.pendingIds,
                    sentAtMillis = entry.sentAtMillis
                )
            }
            // Acknowledge only in the same combine emission that includes the server copy.
            // Never remove an optimistic bubble before that copy is ready to render.
            if (!persisted.fromCache && refresh == coachHistoryRefresh.value) {
                val pendingIds = pending.mapTo(mutableSetOf()) { it.id }
                acknowledgedCoachIds.retainAll(pendingIds)
                acknowledgedCoachIds.addAll(persisted.entries.map { it.id }.filter {
                    it in pendingIds && it !in persisted.pendingIds
                })
            }
            val mappedPending = pending.filterNot { it.id in acknowledgedCoachIds }.map { msg ->
                msg.copy(
                    actionExecuted = msg.actionExecuted || msg.id in completedIds,
                    isExecutingAction = msg.id in inFlightIds
                )
            }
            if (refresh != coachHistoryRefresh.value || !repository.isSignedInAs(currentUserId)) listOf(greeting)
            else listOf(greeting) + mergeCoachMessages(mapped, mappedPending)
        }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = listOf(createCoachGreeting(initialDisplayName))
    )

    @OptIn(ExperimentalCoroutinesApi::class)
    val cashAccounts: StateFlow<List<CashAccount>> = _syncAttempt.flatMapLatest {
        cashAccountRepository?.observeAccounts(currentUserId) ?: flow { emit(emptyList()) }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = emptyList()
    )

    @OptIn(ExperimentalCoroutinesApi::class)
    val recurringRules: StateFlow<List<RecurringRule>> = _syncAttempt.flatMapLatest {
        recurringRuleRepository?.observeRules(currentUserId) ?: flow { emit(emptyList()) }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = emptyList()
    )

    init {
        ensureProfileSynced()
        refreshLocalAiStatus()
        observeAutoLogRecurringRules()
    }

    private fun observeAutoLogRecurringRules() {
        if (recurringRuleRepository == null) return
        viewModelScope.launch {
            recurringRules.collect { rules ->
                coachAppContext?.let { RecurringAutoLogScheduler.sync(it, rules) }
                val dueRules = findDueAutoLogRules(rules)
                if (dueRules.isEmpty()) return@collect
                var loggedCount = 0
                for (rule in dueRules) {
                    val periodKey = recurringPeriodKey(rule.nextDueAtMillis)
                    val dedupeKey = "${rule.id}:$periodKey"
                    if (!processedRecurringKeys.add(dedupeKey)) continue
                    val nextDue = advanceNextDueMillis(rule.nextDueAtMillis, rule.parsedCadence(), recurrenceAnchorDay(rule))
                    try {
                        val ok = logTransactionInternal(
                            title = rule.title,
                            amountCents = rule.amountCents,
                            categoryId = rule.categoryId.ifBlank { "general" },
                            categoryName = rule.categoryName.ifBlank { "General" },
                            moodTag = MoodTag.ESSENTIAL,
                            note = "Auto-logged on schedule (${rule.parsedCadence().shortLabel})",
                            entryType = rule.parsedEntryType(),
                            occurredAtMillis = System.currentTimeMillis(),
                            accountId = rule.accountId.takeIf { it.isNotBlank() },
                            recurringRuleId = rule.id,
                            recurringPeriodKey = periodKey,
                            recurringNextDueAtMillis = nextDue,
                            recurringExpectedDueAtMillis = rule.nextDueAtMillis,
                            silentFailure = true
                        )
                        if (ok) {
                            loggedCount += 1
                        } else {
                            processedRecurringKeys.remove(dedupeKey)
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        processedRecurringKeys.remove(dedupeKey)
                        Log.w(TAG, "Auto-log deferred for rule ${rule.id}", e)
                    }
                }
                if (loggedCount > 1) {
                    emitToast("Auto-logged $loggedCount scheduled items on time.")
                }
            }
        }
    }

    fun updateHomeQuickPins(pins: List<HomeQuickPin>) {
        val normalized = (pins.distinct() + HomeQuickPin.defaultPins).distinct().take(4)
        _homeQuickPins.value = normalized
        homeQuickPinStore?.savePins(currentUserId, normalized)
        emitToast("Updated your Home quick pins.")
    }

    fun setDefaultAccountId(accountId: String?) {
        _defaultAccountId.value = accountId
        homeQuickPinStore?.saveDefaultAccountId(currentUserId, accountId)
    }

    fun addCashAccount(
        name: String,
        type: CashAccountType,
        balanceCents: Long,
        creditLimitCents: Long = 0L
    ) {
        val repo = cashAccountRepository ?: return
        viewModelScope.launch {
            try {
                val isFirst = cashAccounts.value.isEmpty()
                val newId = repo.addAccount(
                    name = name,
                    type = type,
                    balanceCents = balanceCents,
                    creditLimitCents = creditLimitCents,
                    defaultAccount = isFirst
                )
                if (isFirst || _defaultAccountId.value.isNullOrBlank()) {
                    setDefaultAccountId(newId)
                }
                emitToast("Added ${name.trim()} (${type.shortLabel}).")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun reconcileCashAccount(
        account: CashAccount,
        actualBalanceCents: Long,
        logAdjustment: Boolean
    ) {
        val repo = cashAccountRepository ?: return
        viewModelScope.launch {
            try {
                val deltaCents = repo.reconcileBalance(account.id, actualBalanceCents)
                val absDeltaCents = kotlin.math.abs(deltaCents)
                if (logAdjustment && absDeltaCents > 0L) {
                    val isExpense = if (account.parsedType().isLiability) deltaCents > 0L else deltaCents < 0L
                    logTransactionInternal(
                        title = "${account.name} Balance Check-In",
                        amountCents = absDeltaCents,
                        categoryId = "general",
                        categoryName = "General",
                        moodTag = MoodTag.PLANNED,
                        note = "1-tap balance reconciliation adjustment",
                        entryType = if (isExpense) TransactionEntryType.EXPENSE else TransactionEntryType.INCOME,
                        occurredAtMillis = System.currentTimeMillis(),
                        accountId = null // Balance already reconciled to exact figure
                    )
                } else {
                    emitToast("Matched ${account.name} to ${CanadianLocale.formatCurrency(actualBalanceCents)}.")
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun recordCreditCardPayment(
        fromLiquidAccount: CashAccount,
        toCreditCard: CashAccount,
        amountCents: Long
    ) {
        val repo = cashAccountRepository ?: return
        if (amountCents <= 0L) return
        viewModelScope.launch {
            try {
                repo.recordCreditCardPayment(fromLiquidAccount.id, toCreditCard.id, amountCents)
                repository.awardTokens(currentUserId, TOKENS_DEBT_PAYMENT)
                triggerCelebration(
                    title = "Card Payment Recorded!",
                    subtitle = "Moved $${"%.2f".format(amountCents / 100.0)} from ${fromLiquidAccount.name} to ${toCreditCard.name}.",
                    tokens = TOKENS_DEBT_PAYMENT
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun deleteCashAccount(accountId: String) {
        val repo = cashAccountRepository ?: return
        viewModelScope.launch {
            try {
                val linkedRuleIds = recurringRules.value
                    .filter { it.accountId == accountId }
                    .map { it.id }
                repo.deleteAccount(accountId, linkedRuleIds)
                if (_defaultAccountId.value == accountId) {
                    setDefaultAccountId(cashAccounts.value.firstOrNull { it.id != accountId }?.id)
                }
                emitToast("Account removed.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun addRecurringRule(
        title: String,
        amountCents: Long,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean = true
    ) {
        val repo = recurringRuleRepository ?: return
        viewModelScope.launch {
            try {
                repo.addRule(
                    title = title,
                    amountCents = amountCents,
                    entryType = entryType,
                    categoryId = categoryId,
                    categoryName = categoryName,
                    accountId = accountId,
                    cadence = cadence,
                    nextDueAtMillis = nextDueAtMillis,
                    autoLogEnabled = autoLogEnabled
                )
                emitToast("Scheduled ${title.trim()} (${cadence.shortLabel}).")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun logRecurringRuleNow(rule: RecurringRule) {
        if (recurringRuleRepository == null) return
        viewModelScope.launch {
            try {
                val periodKey = recurringPeriodKey(rule.nextDueAtMillis)
                val nextDue = advanceNextDueMillis(rule.nextDueAtMillis, rule.parsedCadence(), recurrenceAnchorDay(rule))
                logTransactionInternal(
                    title = rule.title,
                    amountCents = rule.amountCents,
                    categoryId = rule.categoryId.ifBlank { "general" },
                    categoryName = rule.categoryName.ifBlank { "General" },
                    moodTag = MoodTag.ESSENTIAL,
                    note = "Logged from recurring schedule",
                    entryType = rule.parsedEntryType(),
                    occurredAtMillis = System.currentTimeMillis(),
                    accountId = rule.accountId.takeIf { it.isNotBlank() },
                    recurringRuleId = rule.id,
                    recurringPeriodKey = periodKey,
                    recurringNextDueAtMillis = nextDue,
                    recurringExpectedDueAtMillis = rule.nextDueAtMillis
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun skipRecurringRule(rule: RecurringRule) {
        val repo = recurringRuleRepository ?: return
        viewModelScope.launch {
            try {
                val nextDue = advanceNextDueMillis(rule.nextDueAtMillis, rule.parsedCadence(), recurrenceAnchorDay(rule))
                repo.skipNextOccurrence(rule.id, nextDue)
                emitToast("Skipped this occurrence of ${rule.title}.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun toggleRecurringAutoLog(rule: RecurringRule, enabled: Boolean) {
        val repo = recurringRuleRepository ?: return
        viewModelScope.launch {
            try {
                repo.setAutoLogEnabled(rule.id, enabled)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun deleteRecurringRule(ruleId: String) {
        val repo = recurringRuleRepository ?: return
        viewModelScope.launch {
            try {
                repo.deleteRule(ruleId)
                emitToast("Recurring schedule removed.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            }
        }
    }

    fun logParsedInteracEntry(
        entry: ParsedInteracEntry,
        overrideTitle: String = entry.title,
        overrideAmountCents: Long = entry.amountCents,
        overrideEntryType: TransactionEntryType = entry.entryType,
        overrideCategoryId: String? = null,
        overrideCategoryName: String? = null,
        accountId: String? = null
    ) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val matchedBucket = ready?.budgets?.firstOrNull {
            it.id == overrideCategoryId ||
                it.name.equals(overrideCategoryName ?: entry.suggestedCategory, ignoreCase = true)
        }
        val resolvedAccountId = accountId ?: cashAccounts.value.firstOrNull {
            it.parsedType() == entry.suggestedAccountType
        }?.id ?: _defaultAccountId.value
        logTransaction(
            title = overrideTitle.trim().ifBlank { entry.title },
            amountCents = overrideAmountCents,
            categoryId = matchedBucket?.id ?: overrideCategoryId ?: "general",
            categoryName = matchedBucket?.name ?: overrideCategoryName ?: entry.suggestedCategory,
            moodTag = entry.moodTag,
            note = "Logged via ${entry.sourceLabel}",
            entryType = overrideEntryType,
            occurredAtMillis = System.currentTimeMillis(),
            accountId = resolvedAccountId
        )
    }

    fun refreshLocalAiStatus() {
        viewModelScope.launch {
            _localAiStatus.value = aiService.checkLocalAiStatus()
        }
    }

    fun togglePreferOnDeviceAi(enabled: Boolean) {
        _preferOnDeviceAi.value = enabled
        _snackbarMessage.value = if (enabled) {
            "On-device AI preferred when available on this phone."
        } else {
            "Using cloud AI for Coach and reflections."
        }
    }

    fun downloadLocalAiModel() {
        if (_localAiStatus.value is LocalAiStatus.Downloading || _localAiStatus.value is LocalAiStatus.Ready) {
            return
        }
        localAiDownloadJob?.cancel()
        localAiDownloadJob = viewModelScope.launch {
            aiService.downloadLocalAiModel().collect { status ->
                _localAiStatus.value = status
                if (status is LocalAiStatus.Ready) {
                    _snackbarMessage.value = "Local on-device AI is ready!"
                }
            }
        }
    }

    private fun ensureProfileSynced() {
        viewModelScope.launch {
            repository.ensureUserProfile(currentUserId, initialDisplayNameValue)
                .onFailure { err ->
                    _snackbarMessage.value = err.localizedMessage ?: "Couldn't sync your profile just yet."
                }
        }
    }

    fun retrySync() {
        viewModelScope.launch {
            repository.reconnect()
            _syncAttempt.value += 1
            repository.ensureUserProfile(currentUserId, initialDisplayNameValue)
                .onFailure { err ->
                    _snackbarMessage.value = err.localizedMessage ?: "Still having trouble syncing right now."
                }
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private val combinedDataFlow: Flow<KindBudgetUiState> = _syncAttempt.flatMapLatest {
        combine(
            repository.observeUserProfile(currentUserId),
            repository.observeBudgets(currentUserId),
            repository.observeTransactions(currentUserId),
            repository.observeSavingsGoals(currentUserId),
            repository.observeDebts(currentUserId)
        ) { profile, budgets, transactions, savings, debts ->
            Quintet(profile, budgets, transactions, savings, debts)
        }.combine(
            combine(
                repository.observeImpulseItems(currentUserId),
                repository.observeReminders(currentUserId),
                _debtStrategy,
                cashAccountRepository?.observeAccountsSnapshot(currentUserId)
                    ?: flow { emit(FinancialSnapshot(emptyList(), fromCache = false, pendingWrites = false)) },
                recurringRuleRepository?.observeRulesSnapshot(currentUserId)
                    ?: flow { emit(FinancialSnapshot(emptyList(), fromCache = false, pendingWrites = false)) }
            ) { impulses, reminders, strategy, accountsSnap, schedulesSnap ->
                AuxStreams(impulses, reminders, strategy, accountsSnap, schedulesSnap)
            }
        ) { q, aux ->
            KindBudgetUiState.Ready(
                profile = q.profile.value ?: return@combine KindBudgetUiState.Loading,
                budgets = q.budgets.value,
                transactions = q.transactions.value,
                savingsGoals = q.savings.value,
                debts = q.debts.value,
                impulseItems = aux.impulses.value,
                reminders = aux.reminders.value,
                debtStrategy = aux.strategy,
                syncStatus = FinancialSnapshot.status(q.profile, q.budgets, q.transactions, q.savings, q.debts, aux.impulses, aux.reminders),
                accounts = aux.accounts.value,
                accountSyncStatus = FinancialSnapshot.status(aux.accounts),
                schedules = aux.schedules.value,
                scheduleSyncStatus = FinancialSnapshot.status(aux.schedules)
            ) as KindBudgetUiState
        }.combine(_appearanceOverrides) { state, overrides ->
            if (state is KindBudgetUiState.Ready) {
                val p = state.profile
                val mergedProfile = p.copy(
                    calmPalette = overrides.calmPalette?.name ?: p.calmPalette,
                    themeMode = overrides.themeMode?.name ?: p.themeMode,
                    lowStimMode = overrides.lowStimMode ?: p.lowStimMode,
                    dyslexiaSpacing = overrides.dyslexiaSpacing ?: p.dyslexiaSpacing,
                    textScaleLevel = overrides.textScaleLevel ?: p.textScaleLevel,
                    hapticsEnabled = overrides.hapticsEnabled ?: p.hapticsEnabled
                )
                state.copy(profile = mergedProfile)
            } else {
                state
            }
        }.combine(flow {
            while (true) {
                emit(System.currentTimeMillis())
                delay(30_000L)
            }
        }) { state, _ ->
            if (state is KindBudgetUiState.Ready) state.copy(asOfMillis = System.currentTimeMillis()) else state
        }.catch { error ->
            val firestoreError = generateSequence(error) { it.cause }
                .filterIsInstance<FirebaseFirestoreException>()
                .firstOrNull()
            if (firestoreError == null && error is CancellationException) throw error
            val rootError = firestoreError ?: error
            Log.w(TAG, "Error observing KindBudget streams", rootError)
            emit(KindBudgetUiState.Error(rootError.message ?: "Unable to sync your budget data."))
        }
    }

    val uiState: StateFlow<KindBudgetUiState> = combinedDataFlow.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(STOP_TIMEOUT_MILLIS),
        initialValue = KindBudgetUiState.Loading
    )

    private fun currentAnimation(): RewardAnimation {
        val state = uiState.value as? KindBudgetUiState.Ready
        return state?.profile?.currentAnimation() ?: RewardAnimation.STARBURST
    }

    fun dismissCelebration() {
        _celebration.value = null
    }

    fun clearSnackbar() {
        _snackbarMessage.value = null
        _snackbarEvent.value = null
    }

    private fun emitToast(
        message: String,
        actionType: SnackbarActionType = SnackbarActionType.NONE
    ) {
        val label = when (actionType) {
            SnackbarActionType.UNDO -> "Undo"
            SnackbarActionType.REDO -> "Redo"
            SnackbarActionType.NONE -> null
        }
        _snackbarEvent.value = SnackbarEvent(
            message = message,
            actionLabel = label,
            actionType = actionType
        )
    }

    private fun recordUndo(
        label: String,
        action: UndoAction,
        showUndoToast: Boolean = true
    ) {
        val record = UndoRecord(label = label, action = action)
        _undoStack.value = (_undoStack.value + record).takeLast(MAX_UNDO_HISTORY)
        _redoStack.value = emptyList()
        if (showUndoToast) {
            emitToast(label, SnackbarActionType.UNDO)
        }
    }

    fun clearUndoHistory() {
        _undoStack.value = emptyList()
        _redoStack.value = emptyList()
        emitToast("Cleared recent action history.")
    }

    fun setDebtStrategy(strategy: DebtStrategy) {
        _debtStrategy.value = strategy
    }

    fun toggleLowStimMode(enabled: Boolean) {
        _appearanceOverrides.value = _appearanceOverrides.value.copy(lowStimMode = enabled)
        appearanceStore?.saveForUser(currentUserId, lowStimMode = enabled)
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, lowStimMode = enabled)
                .onFailure { Log.w(TAG, "Low-stim preference saved locally; cloud sync deferred", it) }
        }
    }

    fun toggleFocusMode(enabled: Boolean) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, focusMode = enabled)
                .onFailure { showError(it) }
        }
    }

    fun updateRewardFeedback(enabled: Boolean) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, showRewardFeedback = enabled)
                .onSuccess { if (!enabled) dismissCelebration() }
                .onFailure { showError(it) }
        }
    }

    fun updateMonthlyIncome(amountCents: Long) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, monthlyIncomeCents = amountCents)
                .onSuccess { _snackbarMessage.value = "Monthly baseline updated." }
                .onFailure { showError(it) }
        }
    }

    fun updateIncomeBaseline(amountCents: Long) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, incomeBaselineMonthlyCents = amountCents)
                .onSuccess { _snackbarMessage.value = "Monthly income baseline updated." }
                .onFailure { showError(it) }
        }
    }

    fun updateDefaultCoolingHours(hours: Long) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, defaultCoolingHours = hours)
                .onSuccess { _snackbarMessage.value = "Default Impulse Shield timer set to ${hours}h." }
                .onFailure { showError(it) }
        }
    }

    fun updateCalmPalette(palette: CalmPalette) {
        val currentLowStim = _appearanceOverrides.value.lowStimMode
            ?: (uiState.value as? KindBudgetUiState.Ready)?.profile?.lowStimMode
            ?: false
        val disableLowStim = if (currentLowStim) false else null
        _appearanceOverrides.value = _appearanceOverrides.value.copy(
            calmPalette = palette,
            lowStimMode = disableLowStim ?: _appearanceOverrides.value.lowStimMode
        )
        appearanceStore?.saveForUser(
            userId = currentUserId,
            calmPalette = palette,
            lowStimMode = disableLowStim
        )
        if (currentLowStim) {
            _snackbarMessage.value = "Switched to ${palette.label} — Low-Stimulation Mode paused so you can see your colours."
        }
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                calmPalette = palette,
                lowStimMode = disableLowStim
            ).onFailure { Log.w(TAG, "Palette preference saved locally; cloud sync deferred", it) }
        }
    }

    fun updateThemeMode(mode: ThemeMode) {
        _appearanceOverrides.value = _appearanceOverrides.value.copy(themeMode = mode)
        appearanceStore?.saveForUser(currentUserId, themeMode = mode)
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, themeMode = mode)
                .onFailure { Log.w(TAG, "Theme mode saved locally; cloud sync deferred", it) }
        }
    }

    fun updateCanadianProvince(code: String) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, canadianProvinceCode = code)
                .onFailure { showError(it) }
        }
    }

    fun updateTaxSettings(enabled: Boolean? = null, setAsideBasisPoints: Long? = null) {
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                taxAwareEnabled = enabled,
                taxSetAsideBasisPoints = setAsideBasisPoints
            ).onSuccess {
                if (enabled != null) {
                    _snackbarMessage.value = if (enabled) {
                        "Tax review enabled — tag receipts and set aside a planning reserve."
                    } else {
                        "Tax-Aware mode paused."
                    }
                }
            }.onFailure { showError(it) }
        }
    }

    fun sweepUnspentRoomToSavings(goal: SavingsGoal, amountCents: Long) {
        if (amountCents <= 0L) return
        viewModelScope.launch {
            val previousFraction = goal.progressFraction()
            val newAmountCents = (goal.currentAmountCents + amountCents).coerceAtMost(1_000_000_000L)
            val newFraction = if (goal.targetAmountCents > 0L) (newAmountCents.toDouble() / goal.targetAmountCents).toFloat().coerceIn(0f, 1f) else 0f
            val crossedMicro = SavingsMilestones.newlyCrossed(previousFraction, newFraction)
            repository.contributeToSavingsGoal(currentUserId, goal, amountCents)
                .onSuccess {
                    val bonus = 30L + (crossedMicro?.bonusTokens ?: 0L)
                    repository.awardTokens(currentUserId, bonus)
                    recordUndo(
                        label = "Swept $${"%.2f".format(amountCents / 100.0)} into ${goal.name}",
                        action = UndoAction.SavingsContributed(goal = goal, amountCents = amountCents),
                        showUndoToast = true
                    )
                    triggerCelebration(
                        title = "End-of-Month Savings Sweep!",
                        subtitle = "Swept $${"%.2f".format(amountCents / 100.0)} of unspent room into ${goal.name}!",
                        tokens = bonus,
                        milestoneHighlight = true,
                        affirmation = "Turning leftover cushion into future peace is a massive win.",
                        animationOverride = RewardAnimation.CONFETTI_BLOOM,
                        kind = CelebrationKind.SAVINGS,
                        microReward = true,
                        badgeLabel = "+${CanadianLocale.formatCurrency(amountCents)} saved"
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun rolloverSurplusToBucket(targetBucket: BudgetCategory, amountCents: Long) {
        if (amountCents <= 0L) return
        val oldLimitCents = targetBucket.monthlyLimitCents
        val newLimitCents = (oldLimitCents + amountCents).coerceAtMost(100_000_000L)
        viewModelScope.launch {
            repository.updateBudgetLimit(currentUserId, targetBucket.id, newLimitCents)
                .onSuccess {
                    repository.awardTokens(currentUserId, 15L)
                    recordUndo(
                        label = "Rolled +${CanadianLocale.formatCurrency(amountCents)} into ${targetBucket.name}",
                        action = UndoAction.BucketLimitChanged(
                            bucketId = targetBucket.id,
                            bucketName = targetBucket.name,
                            oldLimitCents = oldLimitCents,
                            newLimitCents = newLimitCents
                        ),
                        showUndoToast = true
                    )
                    triggerCelebration(
                        title = "Bucket Cushion Rolled Over!",
                        subtitle = "Added +${CanadianLocale.formatCurrency(amountCents)} cushion to ${targetBucket.name} (now ${CanadianLocale.formatCurrency(newLimitCents)}).",
                        tokens = 15L
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun updateDyslexiaSpacing(enabled: Boolean) {
        _appearanceOverrides.value = _appearanceOverrides.value.copy(dyslexiaSpacing = enabled)
        appearanceStore?.saveForUser(currentUserId, dyslexiaSpacing = enabled)
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, dyslexiaSpacing = enabled)
                .onFailure { Log.w(TAG, "Dyslexia spacing saved locally; cloud sync deferred", it) }
        }
    }

    fun updateTextScaleLevel(level: Long) {
        val clamped = level.coerceIn(0L, 2L)
        _appearanceOverrides.value = _appearanceOverrides.value.copy(textScaleLevel = clamped)
        appearanceStore?.saveForUser(currentUserId, textScaleLevel = clamped)
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, textScaleLevel = clamped)
                .onFailure { Log.w(TAG, "Text scale saved locally; cloud sync deferred", it) }
        }
    }

    fun updateHapticsEnabled(enabled: Boolean) {
        _appearanceOverrides.value = _appearanceOverrides.value.copy(hapticsEnabled = enabled)
        appearanceStore?.saveForUser(currentUserId, hapticsEnabled = enabled)
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, hapticsEnabled = enabled)
                .onFailure { Log.w(TAG, "Haptics saved locally; cloud sync deferred", it) }
        }
    }

    fun updateGentleRemindersEnabled(enabled: Boolean) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, gentleRemindersEnabled = enabled)
                .onSuccess {
                    _snackbarMessage.value = if (enabled) {
                        "Gentle opt-in reminders enabled."
                    } else {
                        "Gentle reminders paused."
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun updatePaydayCadence(cadence: PaydayCadence) {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, paydayCadence = cadence)
                .onFailure { showError(it) }
        }
    }

    fun updateOverviewVisibility(
        showLoggingStrip: Boolean? = null,
        showImpulseCard: Boolean? = null,
        showSnapshotTrio: Boolean? = null,
        showRecentMoments: Boolean? = null,
        showSavingsReminderCard: Boolean? = null,
        showStreakCalendar: Boolean? = null
    ) {
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                showLoggingStrip = showLoggingStrip,
                showImpulseCard = showImpulseCard,
                showSnapshotTrio = showSnapshotTrio,
                showRecentMoments = showRecentMoments,
                showSavingsReminderCard = showSavingsReminderCard,
                showStreakCalendar = showStreakCalendar
            ).onFailure { showError(it) }
        }
    }

    fun updateReserveBillsInSafeToSpend(enabled: Boolean) {
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                reserveBillsInSafeToSpend = enabled
            ).onSuccess {
                _snackbarMessage.value = if (enabled) {
                    "Upcoming Radar bills are now reserved from Safe-to-Spend."
                } else {
                    "Safe-to-Spend now shows your full unreserved balance."
                }
            }.onFailure { showError(it) }
        }
    }

    fun completeDailyCheckIn(noSpendDay: Boolean = false) {
        val ready = uiState.value as? KindBudgetUiState.Ready ?: return
        val todayKey = ready.todayDayKey
        val alreadyDone = ready.profile.recentCheckInDays.contains(todayKey)
        val updatedDays = (ready.profile.recentCheckInDays + todayKey).distinct().takeLast(35)
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                recentCheckInDays = updatedDays
            ).onSuccess {
                val reward = if (alreadyDone) 10L else 25L
                repository.awardTokens(currentUserId, reward)
                val underBudget = (ready.totalMonthlyBudgetCents ?: 0L) > 0L && (ready.remainingThisMonthCents ?: -1L) >= 0L
                val isUnderBudgetWin = noSpendDay || underBudget
                triggerCelebration(
                    title = when {
                        noSpendDay -> coachText(R.string.reward_no_spend_checkin_title, "No-Spend Check-In Win!")
                        underBudget -> coachText(R.string.reward_under_budget_checkin_title, "Under Budget & Checked In!")
                        else -> coachText(R.string.reward_checkin_complete_title, "60-Second Check-In Complete!")
                    },
                    subtitle = when {
                        noSpendDay -> coachText(
                            R.string.reward_no_spend_checkin_subtitle,
                            "Showing up on a $0 spend day is a huge consistency win."
                        )
                        underBudget -> {
                            val remaining = "$${"%.2f".format((ready.remainingThisMonthCents ?: 0L) / 100.0)}"
                            coachText(
                                R.string.reward_under_budget_checkin_subtitle,
                                "$remaining still open in your monthly plan.",
                                remaining
                            )
                        }
                        else -> coachText(
                            R.string.reward_checkin_complete_subtitle,
                            "You checked in calmly and stayed in sync with your money."
                        )
                    },
                    tokens = reward,
                    milestoneHighlight = !alreadyDone,
                    affirmation = coachText(
                        R.string.reward_checkin_affirmation,
                        "Consistency is about coming back kindly, never about being perfect."
                    ),
                    animationOverride = if (isUnderBudgetWin) RewardAnimation.CONFETTI_BLOOM else null,
                    kind = if (isUnderBudgetWin) CelebrationKind.UNDER_BUDGET else CelebrationKind.GENERAL,
                    microReward = isUnderBudgetWin,
                    badgeLabel = when {
                        noSpendDay -> coachText(R.string.reward_badge_zero_spend, "$0 spend")
                        underBudget -> coachText(R.string.reward_badge_under_budget, "Under budget")
                        else -> null
                    }
                )
            }.onFailure { showError(it) }
        }
    }

    fun triggerFreshStartReset(
        newBaselineBudgetCents: Long? = null,
        mode: FreshStartMode = FreshStartMode.ROUTINE_ONLY
    ) {
        viewModelScope.launch {
            val now = System.currentTimeMillis()
            val ready = uiState.value as? KindBudgetUiState.Ready
            val previousFreshStart = ready?.profile?.freshStartMillis ?: 0L
            val sameDayAsPrevious = previousFreshStart > 0L && run {
                val prevCal = Calendar.getInstance().apply { timeInMillis = previousFreshStart }
                val nowCal = Calendar.getInstance().apply { timeInMillis = now }
                prevCal.get(Calendar.YEAR) == nowCal.get(Calendar.YEAR) &&
                    prevCal.get(Calendar.DAY_OF_YEAR) == nowCal.get(Calendar.DAY_OF_YEAR)
            }
            val result = when (mode) {
                FreshStartMode.ROUTINE_ONLY -> repository.updatePreferences(
                    userId = currentUserId,
                    monthlyIncomeCents = newBaselineBudgetCents,
                    freshStartMillis = now,
                    freshStartResetsNumbers = false
                )
                FreshStartMode.RESET_MONTH_CYCLE -> repository.updatePreferences(
                    userId = currentUserId,
                    monthlyIncomeCents = newBaselineBudgetCents,
                    freshStartMillis = now,
                    freshStartResetsNumbers = true
                )
                FreshStartMode.RESET_ALL_NUMBERS -> repository.resetAllFinancialNumbers(
                    userId = currentUserId,
                    nowMillis = now,
                    newBaselineBudgetCents = newBaselineBudgetCents
                ).onSuccess {
                    _undoStack.value = emptyList()
                    _redoStack.value = emptyList()
                }
            }
            result.onSuccess {
                val tokensToAward = if (sameDayAsPrevious) 0L else 20L
                if (tokensToAward > 0L) {
                    repository.awardTokens(currentUserId, tokensToAward)
                }
                val profile = (uiState.value as? KindBudgetUiState.Ready)?.profile
                val subtitle = when (mode) {
                    FreshStartMode.ROUTINE_ONLY -> if (newBaselineBudgetCents != null) {
                        "Routine restarted from today and fallback budget updated. Existing spending and bills stay in your totals."
                    } else {
                        "Routine restarted from today. Existing spending and commitments remain safely in your monthly totals."
                    }
                    FreshStartMode.RESET_MONTH_CYCLE -> "This month's spending, category bars, and Safe-to-Spend pace reset to $0 from now — past logs stay safely in History."
                    FreshStartMode.RESET_ALL_NUMBERS -> "All financial numbers reset to $0 for a clean slate. Your categories and preferences were kept."
                }
                if (profile != null && profile.showRewardFeedback && !profile.lowStimMode) {
                    triggerCelebration(
                        title = "Fresh Start Activated!",
                        subtitle = subtitle,
                        tokens = tokensToAward,
                        milestoneHighlight = tokensToAward > 0L,
                        affirmation = "Starting fresh takes courage. Yesterday never disqualifies today."
                    )
                } else {
                    emitToast(subtitle)
                }
            }.onFailure { showError(it) }
        }
    }

    fun completeOnboardingWizard(
        palette: CalmPalette,
        dyslexiaSpacing: Boolean,
        lowStimMode: Boolean,
        monthlyIncomeCents: Long,
        incomeBaselineMonthlyCents: Long = 0L,
        paydayCadence: PaydayCadence,
        defaultCoolingHours: Long,
        loadStarterBuckets: Boolean,
        starterJarName: String?,
        starterJarTargetCents: Long
    ) {
        _appearanceOverrides.value = _appearanceOverrides.value.copy(
            calmPalette = palette,
            dyslexiaSpacing = dyslexiaSpacing,
            lowStimMode = lowStimMode
        )
        appearanceStore?.saveForUser(
            userId = currentUserId,
            calmPalette = palette,
            dyslexiaSpacing = dyslexiaSpacing,
            lowStimMode = lowStimMode
        )
        viewModelScope.launch {
            repository.updatePreferences(
                userId = currentUserId,
                monthlyIncomeCents = monthlyIncomeCents,
                incomeBaselineMonthlyCents = incomeBaselineMonthlyCents,
                lowStimMode = lowStimMode,
                defaultCoolingHours = defaultCoolingHours,
                calmPalette = palette,
                dyslexiaSpacing = dyslexiaSpacing,
                paydayCadence = paydayCadence,
                onboardingCompleted = true
            ).onSuccess {
                if (loadStarterBuckets) {
                    val state = uiState.value as? KindBudgetUiState.Ready
                    if (state == null || state.budgets.isEmpty()) {
                        repository.seedCalmStarterBuckets(currentUserId)
                    }
                }
                if (!starterJarName.isNullOrBlank() && starterJarTargetCents > 0L) {
                    repository.addSavingsGoal(
                        userId = currentUserId,
                        name = starterJarName.trim(),
                        iconKey = "savings",
                        targetAmountCents = starterJarTargetCents,
                        initialAmountCents = 0L
                    )
                }
                repository.awardTokens(currentUserId, 25L)
                triggerCelebration(
                    title = "Your Calm Space Is Ready!",
                    subtitle = "Tailored to your sensory rhythm — change anything anytime.",
                    tokens = 25L,
                    milestoneHighlight = true,
                    affirmation = "Small gentle systems beat strict perfection every single time."
                )
            }.onFailure { showError(it) }
        }
    }

    fun skipOnboardingWizard() {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, onboardingCompleted = true)
                .onFailure { showError(it) }
        }
    }

    fun reopenOnboardingWizard() {
        viewModelScope.launch {
            repository.updatePreferences(currentUserId, onboardingCompleted = false)
                .onFailure { showError(it) }
        }
    }

    fun loadStarterBuckets() {
        viewModelScope.launch {
            repository.seedCalmStarterBuckets(currentUserId)
                .onSuccess {
                    repository.awardTokens(currentUserId, 20L)
                    triggerCelebration(
                        title = "Starter Buckets Ready!",
                        subtitle = "5 gentle buckets created — you can tweak them anytime.",
                        tokens = 20L
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun addBudgetBucket(name: String, iconKey: String, colorKey: String, monthlyLimitCents: Long) {
        viewModelScope.launch {
            repository.addBudgetCategory(currentUserId, name, iconKey, colorKey, monthlyLimitCents)
                .onSuccess { newId ->
                    repository.awardTokens(currentUserId, 10L)
                    recordUndo(
                        label = "Created bucket \"$name\"",
                        action = UndoAction.BucketCreated(
                            bucketId = newId,
                            snapshot = BudgetCategory(
                                id = newId,
                                userId = currentUserId,
                                name = name.trim(),
                                iconKey = iconKey,
                                colorKey = colorKey,
                                monthlyLimitCents = monthlyLimitCents
                            )
                        )
                    )
                    triggerCelebration(
                        title = "Bucket Created!",
                        subtitle = "$name is ready to guide your month.",
                        tokens = 10L
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun updateBudgetLimit(budgetId: String, newLimitCents: Long) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val existing = ready?.budgets?.firstOrNull { it.id == budgetId }
        viewModelScope.launch {
            repository.updateBudgetLimit(currentUserId, budgetId, newLimitCents)
                .onSuccess {
                    if (existing != null) {
                        recordUndo(
                            label = "Updated ${existing.name} limit to ${CanadianLocale.formatCurrency(newLimitCents)}",
                            action = UndoAction.BucketLimitChanged(
                                bucketId = budgetId,
                                bucketName = existing.name,
                                oldLimitCents = existing.monthlyLimitCents,
                                newLimitCents = newLimitCents
                            )
                        )
                    } else {
                        emitToast("Bucket target adjusted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun transferBudgetBetweenBuckets(
        fromBucket: BudgetCategory,
        toBucket: BudgetCategory,
        amountCents: Long
    ) {
        viewModelScope.launch {
            repository.transferBudgetBetweenBuckets(currentUserId, fromBucket, toBucket, amountCents)
                .onSuccess {
                    repository.awardTokens(currentUserId, 10L)
                    recordUndo(
                        label = "Moved ${CanadianLocale.formatCurrency(amountCents)} from ${fromBucket.name} to ${toBucket.name}",
                        action = UndoAction.BucketTransfer(
                            fromBucket = fromBucket,
                            toBucket = toBucket,
                            amountCents = amountCents
                        )
                    )
                    triggerCelebration(
                        title = "Flexible Bucket Rebalance!",
                        subtitle = "Moved ${CanadianLocale.formatCurrency(amountCents)} from ${fromBucket.name} to ${toBucket.name} — zero guilt.",
                        tokens = 10L,
                        affirmation = "Adjusting your plan to fit real life is smart budgeting, never failure."
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun logFavoriteSpend(template: FavoriteSpendTemplate) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val matchedBucket = ready?.budgets?.firstOrNull {
            it.id == template.categoryId || it.name.equals(template.categoryName, ignoreCase = true)
        }
        val catId = matchedBucket?.id ?: template.categoryId.ifBlank { "general" }
        val catName = matchedBucket?.name ?: template.categoryName.ifBlank { "General" }
        logTransaction(
            title = template.title,
            amountCents = template.amountCents,
            categoryId = catId,
            categoryName = catName,
            moodTag = template.moodTag,
            note = "1-tap favorite"
        )
    }

    fun deleteBudgetBucket(budgetId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.budgets?.firstOrNull { it.id == budgetId }
        viewModelScope.launch {
            repository.deleteBudgetCategory(currentUserId, budgetId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Deleted bucket \"${snapshot.name}\"",
                            action = UndoAction.BucketDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Bucket deleted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun logTransaction(
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType = TransactionEntryType.EXPENSE,
        isPreTaxIncome: Boolean = false,
        isTaxDeductible: Boolean = false,
        taxCategory: String? = null,
        occurredAtMillis: Long = System.currentTimeMillis(),
        accountId: String? = null
    ) {
        viewModelScope.launch {
            logTransactionInternal(
                title = title,
                amountCents = amountCents,
                categoryId = categoryId,
                categoryName = categoryName,
                moodTag = moodTag,
                note = note,
                entryType = entryType,
                isPreTaxIncome = isPreTaxIncome,
                isTaxDeductible = isTaxDeductible,
                taxCategory = taxCategory,
                occurredAtMillis = occurredAtMillis,
                accountId = accountId
            )
        }
    }

    private suspend fun logTransactionInternal(
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType = TransactionEntryType.EXPENSE,
        isPreTaxIncome: Boolean = false,
        isTaxDeductible: Boolean = false,
        taxCategory: String? = null,
        occurredAtMillis: Long = System.currentTimeMillis(),
        accountId: String? = null,
        recurringRuleId: String? = null,
        recurringPeriodKey: String? = null,
        recurringNextDueAtMillis: Long? = null,
        recurringExpectedDueAtMillis: Long? = null,
        silentFailure: Boolean = false
    ): Boolean {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val safeOccurredAt = occurredAtMillis.takeIf { it > 0L } ?: System.currentTimeMillis()
        var succeeded = false
        repository.addTransaction(
            userId = currentUserId,
            title = title,
            amountCents = amountCents,
            categoryId = categoryId,
            categoryName = categoryName,
            moodTag = moodTag,
            note = note,
            occurredAtMillis = safeOccurredAt,
            entryType = entryType,
            isPreTaxIncome = isPreTaxIncome,
            isTaxDeductible = isTaxDeductible,
            taxCategory = taxCategory,
            accountId = accountId,
            recurringRuleId = recurringRuleId,
            recurringPeriodKey = recurringPeriodKey,
            recurringNextDueAtMillis = recurringNextDueAtMillis,
            recurringExpectedDueAtMillis = recurringExpectedDueAtMillis
        ).onSuccess { newId ->
            succeeded = true
            repository.awardTokens(currentUserId, TOKENS_LOG_TRANSACTION)
            val snapshot = SpendTransaction(
                id = newId,
                userId = currentUserId,
                title = title.trim(),
                amountCents = amountCents,
                categoryId = categoryId.ifBlank { "general" },
                categoryName = categoryName.trim().ifEmpty { "General" },
                moodTag = moodTag.name,
                note = note?.trim()?.takeIf { it.isNotEmpty() },
                occurredAtMillis = safeOccurredAt,
                entryType = entryType.name,
                isPreTaxIncome = entryType == TransactionEntryType.INCOME && isPreTaxIncome,
                isTaxDeductible = entryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                taxCategory = if (isTaxDeductible) taxCategory else null,
                accountId = accountId?.takeIf { it.isNotBlank() }
            )
            val typeVerb = when (entryType) {
                TransactionEntryType.REFUND -> "Refund"
                TransactionEntryType.INCOME -> "Income"
                TransactionEntryType.TRANSFER -> "Transfer"
                TransactionEntryType.EXPENSE -> "Logged"
            }
            recordUndo(
                label = "$typeVerb ${snapshot.title} ($${"%.2f".format(amountCents / 100.0)})",
                action = UndoAction.TransactionCreated(transactionId = newId, snapshot = snapshot)
            )
            val startOfCurrentMonthMs = java.util.Calendar.getInstance().apply {
                set(java.util.Calendar.DAY_OF_MONTH, 1)
                set(java.util.Calendar.HOUR_OF_DAY, 0)
                set(java.util.Calendar.MINUTE, 0)
                set(java.util.Calendar.SECOND, 0)
                set(java.util.Calendar.MILLISECOND, 0)
            }.timeInMillis
            val isCurrentMonthExpense = entryType == TransactionEntryType.EXPENSE && safeOccurredAt >= startOfCurrentMonthMs
            val matchedBucket = if (isCurrentMonthExpense) {
                ready?.budgets?.firstOrNull {
                    it.id == categoryId || it.name.equals(categoryName, ignoreCase = true)
                }?.takeIf { it.monthlyLimitCents > 0L }
            } else null
            val bucketRemainingAfterCents = matchedBucket?.let { bucket ->
                val spentCents = ready?.spentForCategoryCents(bucket) ?: return@let null
                bucket.monthlyLimitCents - (spentCents + amountCents)
            }
            val monthRemainingAfterCents = if (isCurrentMonthExpense && ready != null && (ready.totalMonthlyBudgetCents ?: 0L) > 0L) {
                ready.remainingThisMonthCents?.minus(amountCents)
            } else null
            val stayedUnderBudget = isCurrentMonthExpense && (
                (bucketRemainingAfterCents != null && bucketRemainingAfterCents >= 0L && (monthRemainingAfterCents == null || monthRemainingAfterCents >= 0L)) ||
                    (bucketRemainingAfterCents == null && monthRemainingAfterCents != null && monthRemainingAfterCents >= 0L)
                )

            val (headline, sub) = when (entryType) {
                TransactionEntryType.REFUND -> "Refund Credited!" to "Credited +$${"%.2f".format(amountCents / 100.0)} back to $categoryName."
                TransactionEntryType.TRANSFER -> "Transfer Logged!" to "Moved $${"%.2f".format(amountCents / 100.0)} ($title)."
                TransactionEntryType.INCOME -> {
                    val taxNote = if (isPreTaxIncome && ready?.profile?.taxAwareEnabled == true) {
                        val basisPoints = ready.profile.taxSetAsideBasisPoints
                        val reserveCents = BudgetMoney.reserve(amountCents, basisPoints)
                        " ($${"%.2f".format(reserveCents / 100.0)} reserved for taxes at ${"%.2f".format(basisPoints / 100.0).trimEnd('0').trimEnd('.')}%)"
                    } else ""
                    "Income Logged!" to "+$${"%.2f".format(amountCents / 100.0)} added to your month$taxNote."
                }
                TransactionEntryType.EXPENSE -> when {
                    stayedUnderBudget && matchedBucket != null && bucketRemainingAfterCents != null -> {
                        "Still Under Budget!" to "$${"%.2f".format(bucketRemainingAfterCents / 100.0)} left in ${matchedBucket.name} this month."
                    }
                    stayedUnderBudget && monthRemainingAfterCents != null -> {
                        "On Track & Under Budget!" to "$${"%.2f".format(monthRemainingAfterCents / 100.0)} remaining in your monthly plan."
                    }
                    else -> {
                        val taxSub = if (isTaxDeductible) " Flagged for tax review, not confirmed as deductible." else " Tracking builds clarity — zero judgment, pure progress."
                        "Logged! Brain Win!" to taxSub.trim()
                    }
                }
            }
            triggerCelebration(
                title = headline,
                subtitle = sub,
                tokens = TOKENS_LOG_TRANSACTION,
                affirmation = if (stayedUnderBudget) {
                    "Staying inside your plan while logging in real time is a quiet superpower."
                } else null,
                animationOverride = if (stayedUnderBudget) RewardAnimation.CONFETTI_BLOOM else null,
                kind = if (stayedUnderBudget) CelebrationKind.UNDER_BUDGET else CelebrationKind.GENERAL,
                microReward = stayedUnderBudget,
                badgeLabel = if (stayedUnderBudget) "Under budget" else null
            )
        }.onFailure { err ->
            if (silentFailure) {
                Log.w(TAG, "Silent transaction log deferred: ${err.message}")
            } else {
                showError(err)
            }
        }
        return succeeded
    }

    fun duplicateTransaction(tx: SpendTransaction) {
        logTransaction(
            title = tx.title,
            amountCents = tx.amountCents,
            categoryId = tx.categoryId,
            categoryName = tx.categoryName,
            moodTag = tx.parsedMoodTag(),
            note = tx.note,
            entryType = tx.parsedEntryType(),
            isPreTaxIncome = tx.isPreTaxIncome,
            isTaxDeductible = tx.isTaxDeductible,
            taxCategory = tx.taxCategory,
            occurredAtMillis = System.currentTimeMillis()
        )
    }

    fun logRefundForTransaction(tx: SpendTransaction) {
        val cleanTitle = if (tx.title.startsWith("Refund:", ignoreCase = true)) {
            tx.title
        } else {
            "Refund: ${tx.title}".take(80)
        }
        logTransaction(
            title = cleanTitle,
            amountCents = tx.amountCents,
            categoryId = tx.categoryId,
            categoryName = tx.categoryName,
            moodTag = MoodTag.PLANNED,
            note = "Refunded from original entry",
            entryType = TransactionEntryType.REFUND,
            isPreTaxIncome = false,
            isTaxDeductible = false,
            taxCategory = null,
            occurredAtMillis = System.currentTimeMillis()
        )
    }

    fun updateTransaction(
        transactionId: String,
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType = TransactionEntryType.EXPENSE,
        isPreTaxIncome: Boolean = false,
        isTaxDeductible: Boolean = false,
        taxCategory: String? = null,
        occurredAtMillis: Long? = null
    ) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val before = ready?.transactions?.firstOrNull { it.id == transactionId }
        viewModelScope.launch {
            repository.updateTransaction(
                userId = currentUserId,
                transactionId = transactionId,
                title = title,
                amountCents = amountCents,
                categoryId = categoryId,
                categoryName = categoryName,
                moodTag = moodTag,
                note = note,
                entryType = entryType,
                isPreTaxIncome = isPreTaxIncome,
                isTaxDeductible = isTaxDeductible,
                taxCategory = taxCategory,
                occurredAtMillis = occurredAtMillis
            ).onSuccess {
                if (before != null) {
                    val after = before.copy(
                        title = title.trim(),
                        amountCents = amountCents,
                        categoryId = categoryId.ifBlank { "general" },
                        categoryName = categoryName.trim().ifEmpty { "General" },
                        moodTag = moodTag.name,
                        note = note?.trim()?.takeIf { it.isNotEmpty() },
                        entryType = entryType.name,
                        isPreTaxIncome = entryType == TransactionEntryType.INCOME && isPreTaxIncome,
                        isTaxDeductible = entryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                        taxCategory = if (isTaxDeductible && entryType == TransactionEntryType.EXPENSE) taxCategory else null,
                        occurredAtMillis = occurredAtMillis?.takeIf { it > 0L } ?: before.occurredAtMillis
                    )
                    recordUndo(
                        label = "Edited \"${after.title}\"",
                        action = UndoAction.TransactionUpdated(
                            transactionId = transactionId,
                            before = before,
                            after = after
                        )
                    )
                } else {
                    emitToast("Entry updated.")
                }
            }.onFailure { showError(it) }
        }
    }

    fun logSplitReceipt(
        merchant: String,
        splits: List<ReceiptSplitEntry>,
        moodTag: MoodTag,
        note: String?
    ) {
        val validSplits = splits.filter { it.amountCents > 0L }
        if (validSplits.isEmpty()) return
        viewModelScope.launch {
            val created = mutableListOf<Pair<String, SpendTransaction>>()
            var firstError: Throwable? = null
            validSplits.forEachIndexed { idx, split ->
                val splitTitle = if (validSplits.size > 1) {
                    "${merchant.trim().take(55)} (${split.categoryName.take(18)})"
                } else {
                    merchant.trim()
                }
                val splitNote = buildString {
                    if (!note.isNullOrBlank()) append(note.trim())
                    if (validSplits.size > 1) {
                        if (isNotEmpty()) append(" • ")
                        append("Split ${idx + 1}/${validSplits.size}")
                    }
                }.ifBlank { null }
                val now = System.currentTimeMillis()
                val res = repository.addTransaction(
                    userId = currentUserId,
                    title = splitTitle,
                    amountCents = split.amountCents,
                    categoryId = split.categoryId,
                    categoryName = split.categoryName,
                    moodTag = moodTag,
                    note = splitNote,
                    occurredAtMillis = now
                )
                if (res.isSuccess) {
                    val newId = res.getOrThrow()
                    created += newId to SpendTransaction(
                        id = newId,
                        userId = currentUserId,
                        title = splitTitle,
                        amountCents = split.amountCents,
                        categoryId = split.categoryId,
                        categoryName = split.categoryName,
                        moodTag = moodTag.name,
                        note = splitNote,
                        occurredAtMillis = now
                    )
                } else if (firstError == null) {
                    firstError = res.exceptionOrNull()
                }
            }
            if (created.isNotEmpty()) {
                val tokens = TOKENS_LOG_TRANSACTION * created.size
                repository.awardTokens(currentUserId, tokens)
                recordUndo(
                    label = "Logged ${created.size} split ${if (created.size == 1) "entry" else "entries"} for $merchant",
                    action = UndoAction.TransactionsBatchCreated(created)
                )
                triggerCelebration(
                    title = if (created.size > 1) "Split Receipt Logged!" else "Receipt Logged!",
                    subtitle = "Sorted into ${created.size} ${if (created.size == 1) "bucket" else "buckets"} automatically.",
                    tokens = tokens
                )
            } else {
                firstError?.let { showError(it) }
            }
        }
    }

    fun deleteTransaction(transactionId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.transactions?.firstOrNull { it.id == transactionId }
        viewModelScope.launch {
            repository.deleteTransaction(currentUserId, transactionId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Deleted ${snapshot.title} ($${"%.2f".format(snapshot.amountCents / 100.0)})",
                            action = UndoAction.TransactionDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Entry deleted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun bulkDeleteTransactions(transactions: List<SpendTransaction>) {
        if (transactions.isEmpty()) return
        viewModelScope.launch {
            val deleted = mutableListOf<SpendTransaction>()
            var firstError: Throwable? = null
            transactions.forEach { tx ->
                val res = repository.deleteTransaction(currentUserId, tx.id)
                if (res.isSuccess) deleted += tx else if (firstError == null) firstError = res.exceptionOrNull()
            }
            if (deleted.isNotEmpty()) {
                recordUndo(
                    label = "Deleted ${deleted.size} ${if (deleted.size == 1) "entry" else "entries"}",
                    action = UndoAction.TransactionsBulkDeleted(deleted)
                )
            } else {
                firstError?.let { showError(it) }
            }
        }
    }

    fun bulkMoveTransactionsToBucket(transactions: List<SpendTransaction>, targetBucket: BudgetCategory) {
        if (transactions.isEmpty()) return
        viewModelScope.launch {
            val beforeList = mutableListOf<SpendTransaction>()
            val afterList = mutableListOf<SpendTransaction>()
            var firstError: Throwable? = null
            transactions.forEach { tx ->
                val res = repository.updateTransaction(
                    userId = currentUserId,
                    transactionId = tx.id,
                    title = tx.title,
                    amountCents = tx.amountCents,
                    categoryId = targetBucket.id,
                    categoryName = targetBucket.name,
                    moodTag = tx.parsedMoodTag(),
                    note = tx.note,
                    entryType = tx.parsedEntryType(),
                    isPreTaxIncome = tx.isPreTaxIncome,
                    isTaxDeductible = tx.isTaxDeductible,
                    taxCategory = tx.taxCategory,
                    occurredAtMillis = tx.occurredAtMillis
                )
                if (res.isSuccess) {
                    beforeList += tx
                    afterList += tx.copy(categoryId = targetBucket.id, categoryName = targetBucket.name)
                } else if (firstError == null) {
                    firstError = res.exceptionOrNull()
                }
            }
            if (beforeList.isNotEmpty()) {
                recordUndo(
                    label = "Moved ${beforeList.size} ${if (beforeList.size == 1) "entry" else "entries"} to ${targetBucket.name}",
                    action = UndoAction.TransactionsBulkUpdated(beforeList, afterList)
                )
            } else {
                firstError?.let { showError(it) }
            }
        }
    }

    fun bulkToggleTaxDeductible(
        transactions: List<SpendTransaction>,
        isTaxDeductible: Boolean,
        taxCategory: String?
    ) {
        val expenses = transactions.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }
        if (expenses.isEmpty()) {
            emitToast("Select at least one expense to tag for taxes.")
            return
        }
        viewModelScope.launch {
            val beforeList = mutableListOf<SpendTransaction>()
            val afterList = mutableListOf<SpendTransaction>()
            var firstError: Throwable? = null
            expenses.forEach { tx ->
                val resolvedCat = if (isTaxDeductible) {
                    taxCategory?.takeIf { it.isNotBlank() } ?: tx.taxCategory ?: "Business / Freelance"
                } else null
                val res = repository.updateTransaction(
                    userId = currentUserId,
                    transactionId = tx.id,
                    title = tx.title,
                    amountCents = tx.amountCents,
                    categoryId = tx.categoryId,
                    categoryName = tx.categoryName,
                    moodTag = tx.parsedMoodTag(),
                    note = tx.note,
                    entryType = TransactionEntryType.EXPENSE,
                    isPreTaxIncome = false,
                    isTaxDeductible = isTaxDeductible,
                    taxCategory = resolvedCat,
                    occurredAtMillis = tx.occurredAtMillis
                )
                if (res.isSuccess) {
                    beforeList += tx
                    afterList += tx.copy(isTaxDeductible = isTaxDeductible, taxCategory = resolvedCat)
                } else if (firstError == null) {
                    firstError = res.exceptionOrNull()
                }
            }
            if (beforeList.isNotEmpty()) {
                val verb = if (isTaxDeductible) "Tagged" else "Untagged"
                recordUndo(
                    label = "$verb ${beforeList.size} ${if (beforeList.size == 1) "expense" else "expenses"} for taxes",
                    action = UndoAction.TransactionsBulkUpdated(beforeList, afterList)
                )
            } else {
                firstError?.let { showError(it) }
            }
        }
    }

    fun addSavingsGoal(
        name: String,
        iconKey: String,
        targetAmountCents: Long,
        initialAmountCents: Long,
        targetDateMillis: Long = 0L
    ) {
        viewModelScope.launch {
            addSavingsGoalInternal(name, iconKey, targetAmountCents, initialAmountCents, targetDateMillis)
        }
    }

    private suspend fun addSavingsGoalInternal(
        name: String,
        iconKey: String,
        targetAmountCents: Long,
        initialAmountCents: Long,
        targetDateMillis: Long = 0L
    ): Boolean {
        var succeeded = false
        repository.addSavingsGoal(currentUserId, name, iconKey, targetAmountCents, initialAmountCents, targetDateMillis)
            .onSuccess { newId ->
                succeeded = true
                repository.awardTokens(currentUserId, 15L)
                recordUndo(
                    label = "Created savings jar \"$name\"",
                    action = UndoAction.SavingsGoalCreated(
                        goalId = newId,
                        snapshot = SavingsGoal(
                            id = newId,
                            userId = currentUserId,
                            name = name.trim(),
                            iconKey = iconKey,
                            targetAmountCents = targetAmountCents,
                            currentAmountCents = initialAmountCents,
                            targetDateMillis = targetDateMillis
                        )
                    )
                )
                val hasInitialDeposit = initialAmountCents > 0L
                triggerCelebration(
                    title = if (hasInitialDeposit) "Savings Jar Started!" else "New Savings Jar!",
                    subtitle = if (hasInitialDeposit) {
                        "$name planted with $${"%.2f".format(initialAmountCents / 100.0)} already saved."
                    } else {
                        "$name is planted and ready to grow."
                    },
                    tokens = 15L,
                    animationOverride = if (hasInitialDeposit) RewardAnimation.CONFETTI_BLOOM else null,
                    kind = if (hasInitialDeposit) CelebrationKind.SAVINGS else CelebrationKind.GENERAL,
                    microReward = hasInitialDeposit,
                    badgeLabel = if (hasInitialDeposit) "+${CanadianLocale.formatCurrency(initialAmountCents)} saved" else null
                )
            }
            .onFailure { showError(it) }
        return succeeded
    }

    fun contributeToSavings(goal: SavingsGoal, amountCents: Long) {
        viewModelScope.launch {
            contributeToSavingsInternal(goal, amountCents)
        }
    }

    private suspend fun contributeToSavingsInternal(goal: SavingsGoal, amountCents: Long): Boolean {
        val previousFraction = goal.progressFraction()
        val newAmountCents = (goal.currentAmountCents + amountCents).coerceAtMost(1_000_000_000L)
        val newFraction = if (goal.targetAmountCents > 0L) {
            (newAmountCents.toDouble() / goal.targetAmountCents).toFloat().coerceIn(0f, 1f)
        } else 0f
        val crossedMicro = SavingsMilestones.newlyCrossed(previousFraction, newFraction)

        var succeeded = false
        repository.contributeToSavingsGoal(currentUserId, goal, amountCents)
            .onSuccess { crossedMajor ->
                succeeded = true
                val bonusTokens = when {
                    crossedMajor == 100L -> TOKENS_SAVINGS_DEPOSIT + 100L
                    crossedMajor in listOf(25L, 50L, 75L) -> TOKENS_SAVINGS_DEPOSIT + 50L
                    crossedMicro != null -> TOKENS_SAVINGS_DEPOSIT + crossedMicro.bonusTokens
                    else -> TOKENS_SAVINGS_DEPOSIT
                }
                repository.awardTokens(currentUserId, bonusTokens)
                recordUndo(
                    label = "Added $${"%.2f".format(amountCents / 100.0)} to ${goal.name}",
                    action = UndoAction.SavingsContributed(goal = goal, amountCents = amountCents)
                )

                val headline = when {
                    crossedMicro != null -> "${crossedMicro.title} — ${crossedMicro.percent}% Reached!"
                    else -> "Savings Jar Boosted!"
                }
                val detail = when {
                    crossedMicro != null -> "${goal.name} just crossed ${crossedMicro.percent}%!"
                    else -> "Added $${"%.2f".format(amountCents / 100.0)} to ${goal.name}."
                }
                val affirmation = crossedMicro?.affirmation
                    ?: SavingsMilestones.depositAffirmationFor((newAmountCents / 100).toInt())

                val savedBadge = if (amountCents % 100L == 0L) {
                    "+$${"%.0f".format(amountCents / 100.0)} saved"
                } else {
                    "+$${"%.2f".format(amountCents / 100.0)} saved"
                }
                triggerCelebration(
                    title = headline,
                    subtitle = detail,
                    tokens = bonusTokens,
                    milestoneHighlight = crossedMicro != null,
                    affirmation = affirmation,
                    animationOverride = RewardAnimation.CONFETTI_BLOOM,
                    kind = if (crossedMicro != null) CelebrationKind.MILESTONE else CelebrationKind.SAVINGS,
                    microReward = true,
                    badgeLabel = if (crossedMicro != null) "${crossedMicro.percent}% goal" else savedBadge
                )
            }
            .onFailure { showError(it) }
        return succeeded
    }

    fun celebrateSavingsMilestone(goal: SavingsGoal, milestone: SavingsMicroMilestone) {
        triggerCelebration(
            title = "${milestone.title} — ${milestone.percent}%!",
            subtitle = "${goal.name} milestone celebrated — look how far you've come!",
            tokens = 0L,
            milestoneHighlight = true,
            affirmation = milestone.affirmation,
            animationOverride = RewardAnimation.CONFETTI_BLOOM,
            kind = CelebrationKind.MILESTONE,
            microReward = true,
            badgeLabel = "${milestone.percent}% win"
        )
    }

    fun deleteSavingsGoal(goalId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.savingsGoals?.firstOrNull { it.id == goalId }
        viewModelScope.launch {
            repository.deleteSavingsGoal(currentUserId, goalId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Deleted savings jar \"${snapshot.name}\"",
                            action = UndoAction.SavingsGoalDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Savings jar deleted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun addDebt(
        name: String,
        originalBalanceCents: Long,
        currentBalanceCents: Long,
        aprBasisPoints: Long,
        minimumPaymentCents: Long,
        dueDayOfMonth: Long
    ) {
        viewModelScope.launch {
            repository.addDebt(
                userId = currentUserId,
                name = name,
                originalBalanceCents = originalBalanceCents,
                currentBalanceCents = currentBalanceCents,
                aprBasisPoints = aprBasisPoints,
                minimumPaymentCents = minimumPaymentCents,
                dueDayOfMonth = dueDayOfMonth
            ).onSuccess { newId ->
                repository.awardTokens(currentUserId, 15L)
                recordUndo(
                    label = "Added debt \"$name\"",
                    action = UndoAction.DebtCreated(
                        debtId = newId,
                        snapshot = DebtItem(
                            id = newId,
                            userId = currentUserId,
                            name = name.trim(),
                            originalBalanceCents = originalBalanceCents,
                            currentBalanceCents = currentBalanceCents,
                            aprBasisPoints = aprBasisPoints,
                            minimumPaymentCents = minimumPaymentCents,
                            dueDayOfMonth = dueDayOfMonth,
                            paidOff = currentBalanceCents <= 0L
                        )
                    )
                )
                triggerCelebration(
                    title = "Debt Mapped Out!",
                    subtitle = "Seeing it clearly shrinks the overwhelm.",
                    tokens = 15L
                )
            }.onFailure { showError(it) }
        }
    }

    fun logDebtPayment(
        debt: DebtItem,
        paymentAmountCents: Long,
        fromAccountId: String? = null,
        budgetCategoryId: String? = null,
        budgetCategoryName: String? = null,
        balanceReductionAmountCents: Long? = null
    ) {
        viewModelScope.launch {
            repository.logDebtPayment(
                userId = currentUserId,
                debt = debt,
                paymentAmountCents = paymentAmountCents,
                fromAccountId = fromAccountId,
                budgetCategoryId = budgetCategoryId,
                budgetCategoryName = budgetCategoryName,
                balanceReductionAmountCents = balanceReductionAmountCents
            )
                .onSuccess { outcome ->
                    val paidOff = outcome.paidOff
                    val tokens = if (paidOff) TOKENS_DEBT_PAYMENT + 100L else TOKENS_DEBT_PAYMENT
                    repository.awardTokens(currentUserId, tokens)
                    recordUndo(
                        label = "Logged $${"%.2f".format(paymentAmountCents / 100.0)} payment on ${debt.name}",
                        action = UndoAction.DebtPaymentLogged(
                            debt = debt,
                            paymentAmountCents = paymentAmountCents,
                            fromAccountId = fromAccountId,
                            budgetCategoryId = budgetCategoryId,
                            budgetCategoryName = budgetCategoryName,
                            createdTransactionId = outcome.createdTransactionId,
                            previousLastPaidMonthKey = outcome.previousLastPaidMonthKey,
                            balanceReductionAmountCents = outcome.balanceReductionAmountCents
                        )
                    )
                    triggerCelebration(
                        title = if (paidOff) "${debt.name} PAID OFF!" else "Debt Chipped Away!",
                        subtitle = if (paidOff) "Massive win! One less weight on your shoulders!"
                        else "Steady steps win the race — great job paying ${debt.name}.",
                        tokens = tokens,
                        milestoneHighlight = paidOff
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun recordDebtStatement(
        debt: DebtItem,
        statementClosedEpochDay: Long,
        statementDueEpochDay: Long,
        minimumPaymentCents: Long
    ) {
        viewModelScope.launch {
            repository.recordDebtStatement(
                userId = currentUserId,
                debt = debt,
                statementClosedEpochDay = statementClosedEpochDay,
                statementDueEpochDay = statementDueEpochDay,
                minimumPaymentCents = minimumPaymentCents
            )
                .onSuccess { emitToast("Updated statement dates for ${debt.name}.") }
                .onFailure { showError(it) }
        }
    }

    fun deleteDebt(debtId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.debts?.firstOrNull { it.id == debtId }
        viewModelScope.launch {
            repository.deleteDebt(currentUserId, debtId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Deleted debt \"${snapshot.name}\"",
                            action = UndoAction.DebtDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Debt deleted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun startImpulsePause(
        itemName: String,
        estimatedPriceCents: Long,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long
    ) {
        viewModelScope.launch {
            startImpulsePauseInternal(
                itemName = itemName,
                estimatedPriceCents = estimatedPriceCents,
                categoryName = categoryName,
                reasonOne = reasonOne,
                reasonTwo = reasonTwo,
                reasonThree = reasonThree,
                coolingHours = coolingHours
            )
        }
    }

    private suspend fun startImpulsePauseInternal(
        itemName: String,
        estimatedPriceCents: Long,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long
    ): Boolean {
        var succeeded = false
        repository.createImpulsePause(
            userId = currentUserId,
            itemName = itemName,
            estimatedPriceCents = estimatedPriceCents,
            categoryName = categoryName,
            reasonOne = reasonOne,
            reasonTwo = reasonTwo,
            reasonThree = reasonThree,
            coolingHours = coolingHours
        ).onSuccess {
            succeeded = true
            repository.awardTokens(currentUserId, TOKENS_PAUSE_IMPULSE)
            triggerCelebration(
                title = "Impulse Shield Active!",
                subtitle = "${coolingHours}h cooling timer started — pausing is a superpower.",
                tokens = TOKENS_PAUSE_IMPULSE
            )
        }.onFailure { showError(it) }
        return succeeded
    }

    fun resistImpulsePurchase(item: ImpulseItem, optionalSavingsGoal: SavingsGoal? = null) {
        viewModelScope.launch {
            repository.resolveImpulseItem(currentUserId, item.id, ImpulseStatus.RESISTED)
                .onSuccess {
                    var totalTokens = TOKENS_RESIST_IMPULSE
                    var rolledAffirmation: String? = null
                    if (optionalSavingsGoal != null) {
                        val oldFrac = optionalSavingsGoal.progressFraction()
                        val newFrac = if (optionalSavingsGoal.targetAmountCents > 0L) {
                            ((optionalSavingsGoal.currentAmountCents + item.estimatedPriceCents).toDouble() / optionalSavingsGoal.targetAmountCents)
                                .toFloat().coerceIn(0f, 1f)
                        } else 0f
                        val micro = SavingsMilestones.newlyCrossed(oldFrac, newFrac)
                        val milestone = repository.contributeToSavingsGoal(
                            currentUserId,
                            optionalSavingsGoal,
                            item.estimatedPriceCents
                        ).getOrNull() ?: 0L
                        if (milestone > 0L) {
                            totalTokens += 50L
                        } else if (micro != null) {
                            totalTokens += micro.bonusTokens
                        }
                        rolledAffirmation = micro?.affirmation
                            ?: "Turning a paused impulse into savings is a quiet superpower."
                    }
                    repository.awardTokens(
                        userId = currentUserId,
                        deltaTokens = totalTokens,
                        extraImpulseSavedCents = item.estimatedPriceCents
                    )
                    triggerCelebration(
                        title = "Impulse Shield Victory!",
                        subtitle = if (optionalSavingsGoal != null) {
                            "Saved $${"%.2f".format(item.estimatedPriceCents / 100.0)} & rolled it into ${optionalSavingsGoal.name}!"
                        } else {
                            "You kept $${"%.2f".format(item.estimatedPriceCents / 100.0)} in your pocket!"
                        },
                        tokens = totalTokens,
                        milestoneHighlight = true,
                        affirmation = rolledAffirmation,
                        animationOverride = RewardAnimation.CONFETTI_BLOOM,
                        kind = CelebrationKind.SAVINGS,
                        microReward = true,
                        badgeLabel = "+${CanadianLocale.formatCurrency(item.estimatedPriceCents)} saved"
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun proceedToBuyImpulse(item: ImpulseItem) {
        viewModelScope.launch {
            repository.resolveImpulseItem(currentUserId, item.id, ImpulseStatus.PURCHASED)
                .onSuccess {
                    val state = uiState.value as? KindBudgetUiState.Ready
                    val matchedCategory = state?.budgets?.firstOrNull {
                        it.name.equals(item.categoryName, ignoreCase = true)
                    }
                    repository.addTransaction(
                        userId = currentUserId,
                        title = item.itemName,
                        amountCents = item.estimatedPriceCents,
                        categoryId = matchedCategory?.id ?: "general",
                        categoryName = matchedCategory?.name ?: item.categoryName,
                        moodTag = MoodTag.PLANNED,
                        note = "Thought through via Impulse Shield"
                    )
                    repository.awardTokens(currentUserId, 10L)
                    triggerCelebration(
                        title = "Mindful Purchase Logged",
                        subtitle = "You waited, reflected, and logged it consciously.",
                        tokens = 10L
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun extendImpulseTimer(item: ImpulseItem, extraHours: Long = 24L) {
        viewModelScope.launch {
            repository.extendImpulseCooling(currentUserId, item, extraHours)
                .onSuccess {
                    repository.awardTokens(currentUserId, 10L)
                    _snackbarMessage.value = "Extended ${item.itemName} timer by +${extraHours}h (+10 Spark Tokens!)."
                }
                .onFailure { showError(it) }
        }
    }

    fun deleteImpulseItem(impulseId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.impulseItems?.firstOrNull { it.id == impulseId }
        viewModelScope.launch {
            repository.deleteImpulseItem(currentUserId, impulseId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Removed \"${snapshot.itemName}\" from Shield",
                            action = UndoAction.ImpulseDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Removed paused item.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    fun unlockOrEquipAnimation(animation: RewardAnimation) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        viewModelScope.launch {
            val wasUnlocked = state.profile.unlockedAnimations.contains(animation.name)
            repository.unlockAndEquipAnimation(currentUserId, animation, state.profile)
                .onSuccess {
                    if (!state.profile.showRewardFeedback || state.profile.lowStimMode) {
                        _snackbarMessage.value = if (wasUnlocked) "Animation equipped." else "Animation unlocked."
                        return@onSuccess
                    }
                    _celebration.value = DopamineCelebration(
                        title = if (wasUnlocked) "${animation.title} Equipped" else "Unlocked ${animation.title}!",
                        subtitle = animation.description,
                        tokensEarned = 0L,
                        animation = animation,
                        milestoneHighlight = !wasUnlocked
                    )
                }
                .onFailure { showError(it) }
        }
    }

    fun previewAnimation(animation: RewardAnimation) {
        val profile = (uiState.value as? KindBudgetUiState.Ready)?.profile ?: return
        if (!profile.showRewardFeedback || profile.lowStimMode) return
        _celebration.value = DopamineCelebration(
            title = animation.title,
            subtitle = "Animation preview",
            tokensEarned = 0L,
            animation = animation,
            milestoneHighlight = false
        )
    }

    // --- VOICE BRAIN-DUMP SPEND PARSER ---

    fun resetBrainDump() {
        brainDumpJob?.cancel()
        brainDumpJob = null
        _brainDumpState.value = BrainDumpUiState.Idle
    }

    fun cancelBrainDump() {
        brainDumpJob?.cancel()
        brainDumpJob = null
        _brainDumpState.value = BrainDumpUiState.Idle
    }

    fun parseBrainDump(transcript: String, speechAlternatives: List<String> = emptyList()) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        brainDumpJob?.cancel()
        brainDumpJob = viewModelScope.launch {
            _brainDumpState.value = BrainDumpUiState.Parsing
            try {
                val buckets = state.budgets.map { it.name }
                val parsed = aiService.parseBrainDumpSpend(transcript, buckets, speechAlternatives)
                if (parsed.items.isEmpty()) {
                    _brainDumpState.value = BrainDumpUiState.Error(
                        "No dollar amounts were found. Try something like \"6 50 ice matcha and 40 groceries\"."
                    )
                } else {
                    _brainDumpState.value = BrainDumpUiState.Parsed(
                        cleanedTranscript = parsed.cleanedTranscript,
                        drafts = parsed.items
                    )
                }
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Brain dump parsing timed out", e)
                _brainDumpState.value = BrainDumpUiState.Error(
                    "Sorting timed out waiting for a reply. Check your connection and tap Try Again."
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Brain dump parsing failed", e)
                _brainDumpState.value = BrainDumpUiState.Error(
                    e.localizedMessage ?: "Couldn't sort that brain-dump right now."
                )
            }
        }
    }

    fun logBrainDumpDrafts(drafts: List<ParsedSpendDraft>) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        if (drafts.isEmpty() || _brainDumpState.value is BrainDumpUiState.Saving) return
        viewModelScope.launch {
            _brainDumpState.value = BrainDumpUiState.Saving
            val created = mutableListOf<Pair<String, SpendTransaction>>()
            var firstError: Throwable? = null
            drafts.forEach { draft ->
                val matched = state.budgets.firstOrNull {
                    it.name.equals(draft.categoryName, ignoreCase = true)
                }
                val now = System.currentTimeMillis()
                val catId = matched?.id ?: "general"
                val catName = matched?.name ?: draft.categoryName
                val result = repository.addTransaction(
                    userId = currentUserId,
                    title = draft.title,
                    amountCents = draft.amountCents,
                    categoryId = catId,
                    categoryName = catName,
                    moodTag = draft.moodTag,
                    note = draft.note,
                    occurredAtMillis = now
                )
                if (result.isSuccess) {
                    val newId = result.getOrThrow()
                    created += newId to SpendTransaction(
                        id = newId,
                        userId = currentUserId,
                        title = draft.title,
                        amountCents = draft.amountCents,
                        categoryId = catId,
                        categoryName = catName,
                        moodTag = draft.moodTag.name,
                        note = draft.note,
                        occurredAtMillis = now
                    )
                } else if (firstError == null) {
                    firstError = result.exceptionOrNull()
                }
            }
            if (created.isNotEmpty()) {
                val tokens = TOKENS_LOG_TRANSACTION * created.size
                repository.awardTokens(currentUserId, tokens)
                recordUndo(
                    label = "VoiceDump logged ${created.size} ${if (created.size == 1) "spend" else "spends"}",
                    action = UndoAction.TransactionsBatchCreated(created)
                )
                triggerCelebration(
                    title = "Logged ${created.size} ${if (created.size == 1) "Spend" else "Spends"}!",
                    subtitle = "Brain-dump cleared — zero typing overwhelm.",
                    tokens = tokens,
                    affirmation = "Offloading mental clutter counts as real executive-function care."
                )
                _brainDumpState.value = BrainDumpUiState.Completed
            } else {
                val msg = firstError?.localizedMessage
                    ?: "Couldn't save those items right now. Please check your connection and try again."
                _brainDumpState.value = BrainDumpUiState.Error(msg)
                emitToast(msg)
            }
        }
    }

    // --- SNAP-A-RECEIPT PRIVATE ON-DEVICE OCR + PARSER ---

    fun resetReceiptScan() {
        _receiptScanState.value = ReceiptScanUiState.Idle
    }

    fun scanReceiptUri(context: Context, uri: Uri) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        viewModelScope.launch {
            _receiptScanState.value = ReceiptScanUiState.Scanning("Reading receipt privately on-device...")
            try {
                val name = UniversalMediaExtractor.queryDisplayName(context, uri).orEmpty()
                val filenameTypes = CanadianDocumentRecognition.detect("", name)
                if (filenameTypes.isNotEmpty()) {
                    _receiptScanState.value = ReceiptScanUiState.DocumentReview(filenameTypes)
                    return@launch
                }
                val ocr = OnDeviceReceiptOcr.recognizeFromUri(context, uri)
                val documentTypes = CanadianDocumentRecognition.detect(ocr.extractedText, name)
                if (documentTypes.isNotEmpty()) {
                    _receiptScanState.value = ReceiptScanUiState.DocumentReview(documentTypes)
                    return@launch
                }
                _receiptScanState.value = ReceiptScanUiState.Scanning("Matching store, total & budget bucket...")
                val draft = aiService.parseReceipt(
                    onDeviceOcrText = ocr.extractedText,
                    bitmapFallback = ocr.scaledBitmap,
                    bucketNames = state.budgets.map { it.name }
                )
                _receiptScanState.value = ReceiptScanUiState.Ready(ocr.extractedText, draft)
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Receipt parsing timed out", e)
                _receiptScanState.value = ReceiptScanUiState.Error("Receipt scan timed out. Please try again.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Receipt scan failed", e)
                _receiptScanState.value = ReceiptScanUiState.Error(
                    e.localizedMessage ?: "Couldn't scan that receipt."
                )
            }
        }
    }

    fun scanReceiptBitmap(bitmap: Bitmap) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        viewModelScope.launch {
            _receiptScanState.value = ReceiptScanUiState.Scanning("Reading receipt privately on-device...")
            try {
                val ocr = OnDeviceReceiptOcr.recognizeFromBitmap(bitmap)
                val documentTypes = CanadianDocumentRecognition.detect(ocr.extractedText)
                if (documentTypes.isNotEmpty()) {
                    _receiptScanState.value = ReceiptScanUiState.DocumentReview(documentTypes)
                    return@launch
                }
                _receiptScanState.value = ReceiptScanUiState.Scanning("Matching store, total & budget bucket...")
                val draft = aiService.parseReceipt(
                    onDeviceOcrText = ocr.extractedText,
                    bitmapFallback = ocr.scaledBitmap,
                    bucketNames = state.budgets.map { it.name }
                )
                _receiptScanState.value = ReceiptScanUiState.Ready(ocr.extractedText, draft)
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Receipt bitmap parsing timed out", e)
                _receiptScanState.value = ReceiptScanUiState.Error("Receipt scan timed out. Please try again.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Receipt bitmap scan failed", e)
                _receiptScanState.value = ReceiptScanUiState.Error(
                    e.localizedMessage ?: "Couldn't scan that receipt."
                )
            }
        }
    }

    // --- IMPULSE SHIELD "KIND MIRROR" REFLECTION ---

    fun requestKindMirror(item: ImpulseItem) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        viewModelScope.launch {
            updateKindMirror(item.id, AiTextState.Loading)
            try {
                val topGoal = state.savingsGoals.firstOrNull { it.progressFraction() < 1f }
                    ?: state.savingsGoals.firstOrNull()
                val fullText = aiService.streamKindMirrorReflection(
                    itemName = item.itemName,
                    priceCents = item.estimatedPriceCents,
                    reasons = listOf(item.reasonOne, item.reasonTwo, item.reasonThree),
                    safeToSpendTodayCents = if (state.confirmedEstimate) state.safeToSpendTodayCents else null,
                    topSavingsGoal = topGoal,
                    preferOnDevice = _preferOnDeviceAi.value && _localAiStatus.value is LocalAiStatus.Ready,
                    onPartialText = { partial ->
                        updateKindMirror(item.id, AiTextState.Streaming(partial))
                    }
                )
                if (fullText.isNotBlank()) {
                    updateKindMirror(item.id, AiTextState.Success(fullText))
                } else {
                    updateKindMirror(item.id, AiTextState.Error("Kind Mirror returned an empty reflection. Try again."))
                }
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Kind Mirror timed out", e)
                updateKindMirror(item.id, AiTextState.Error("Reflection timed out. Please tap to try again."))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Kind Mirror failed", e)
                updateKindMirror(item.id, AiTextState.Error(e.localizedMessage ?: "Couldn't load Kind Mirror right now."))
            }
        }
    }

    private fun updateKindMirror(impulseId: String, state: AiTextState) {
        _kindMirrorMap.value = _kindMirrorMap.value + (impulseId to state)
    }

    // --- WEEKLY GENTLE MONEY STORY ---

    fun generateWeeklyMoneyStory() {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        viewModelScope.launch {
            _weeklyStoryState.value = AiTextState.Loading
            try {
                val fullText = aiService.streamWeeklyMoneyStory(
                    state = state,
                    preferOnDevice = _preferOnDeviceAi.value && _localAiStatus.value is LocalAiStatus.Ready,
                    onPartialText = { partial ->
                        _weeklyStoryState.value = AiTextState.Streaming(partial)
                    }
                )
                if (fullText.isNotBlank()) {
                    _weeklyStoryState.value = AiTextState.Success(fullText)
                } else {
                    _weeklyStoryState.value = AiTextState.Error("Couldn't generate your story right now. Please try again.")
                }
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Weekly Money Story timed out", e)
                _weeklyStoryState.value = AiTextState.Error("Story generation timed out. Please try again.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Weekly Money Story failed", e)
                _weeklyStoryState.value = AiTextState.Error(
                    e.localizedMessage ?: "Couldn't create your weekly story right now."
                )
            }
        }
    }

    // --- NATIVE CALM MONEY COACH CHATBOT (CLOUD PERSISTED + LIVE SCREEN GLANCE + ACTION CARDS) ---

    private fun coachText(id: Int, fallback: String, vararg args: Any): String =
        coachAppContext?.getString(id, *args) ?: fallback

    fun loadSharedScreenForCoach(
        context: Context,
        uris: List<Uri>,
        sharedText: String?
    ) {
        val appContext = context.applicationContext
        if (!repository.isSignedInAs(currentUserId)) return
        if (uris.size > 1) {
            sharedCoachJob?.cancel()
            ScreenGlanceStateHolder.clearSnapshot()
            ScreenGlanceStateHolder.setStatusNotice(appContext.getString(com.example.R.string.coach_share_multiple))
            return
        }
        sharedCoachJob?.cancel()
        val captureGeneration = ScreenGlanceStateHolder.beginCapture()
        sharedCoachJob = viewModelScope.launch {
            try {
                val payload = UniversalMediaExtractor.extractFromUris(
                    context = appContext,
                    uris = uris,
                    extraSharedText = sharedText
                )
                if (!repository.isSignedInAs(currentUserId) || !ScreenGlanceStateHolder.isCurrentCapture(captureGeneration)) return@launch
                if (payload.detectedCanadianDocuments().isNotEmpty()) {
                    ScreenGlanceStateHolder.clearSnapshot()
                    ScreenGlanceStateHolder.setStatusNotice(appContext.getString(com.example.R.string.plan_doc_coach_blocked))
                    return@launch
                }
                val expectedSources = uris.size + if (sharedText.isNullOrBlank()) 0 else 1
                if (!payload.isCompleteForCoach(expectedSources, 1, 3500)) {
                    ScreenGlanceStateHolder.failCapture(captureGeneration, appContext.getString(com.example.R.string.coach_attachment_incomplete))
                    return@launch
                }
                val firstBitmap = payload.visualBitmaps.firstOrNull()
                val combinedOcr = payload.combinedText.trim()
                if (firstBitmap != null || combinedOcr.isNotBlank()) {
                    ScreenGlanceStateHolder.completeCapture(captureGeneration,
                        ScreenGlanceSnapshot(
                            bitmap = firstBitmap,
                            ocrText = combinedOcr,
                            sourceLabel = if (firstBitmap != null) "Shared Screen" else "Shared Page / Text",
                            capturedAtMillis = System.currentTimeMillis()
                        )
                    )
                } else {
                    ScreenGlanceStateHolder.setStatusNotice(coachText(com.example.R.string.coach_share_unreadable, "Couldn't read that shared item — try attaching a screenshot directly."))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "Failed to load shared content into Calm Coach", e)
                if (ScreenGlanceStateHolder.isCurrentCapture(captureGeneration))
                    ScreenGlanceStateHolder.setStatusNotice(coachText(com.example.R.string.coach_share_unreadable, "Couldn't open that shared screen — try attaching it directly."))
            }
        }
    }

    fun sendCoachMessage(
        rawMessage: String,
        attachmentUris: List<Uri> = emptyList(),
        context: Context? = null,
        screenSnapshot: ScreenGlanceSnapshot? = null,
        skipUserPersistence: Boolean = false,
        retryUserMessageId: String? = null
    ): Boolean {
        val trimmed = rawMessage.trim()
        if (trimmed.length > 3800) return false
        if (screenSnapshot != null && ScreenGlanceStateHolder.latestSnapshot.value?.id != screenSnapshot.id) return false
        if (trimmed.isEmpty() && attachmentUris.isEmpty() && screenSnapshot == null) return false
        val state = uiState.value as? KindBudgetUiState.Ready ?: return false
        if (_isCoachResponding.value || isClearingCoachChat || coachChatJob?.isCompleted == false ||
            !repository.isSignedInAs(currentUserId)) return false
        if (coachHistoryResetPending) {
            emitToast(coachText(com.example.R.string.coach_clearing, "Clearing saved conversation…"))
            return false
        }
        if (attachmentUris.isNotEmpty() && context == null) return false
        if (attachmentUris.size > 4 || (screenSnapshot != null && attachmentUris.isNotEmpty())) return false

        val hasMedia = attachmentUris.isNotEmpty() || screenSnapshot != null
        val canAnswerOfflineOnDevice = !hasMedia && _preferOnDeviceAi.value && _localAiStatus.value is LocalAiStatus.Ready
        if (_coachHistoryUnavailable.value && !canAnswerOfflineOnDevice) {
            emitToast(coachText(com.example.R.string.coach_history_sync_wait, "Waiting for Coach history to sync. Check your connection or tap Try again above."))
            return false
        }

        val currentHistory = coachMessages.value.drop(1).filter { !it.isError && !it.isStreaming && it.text.isNotBlank() }
        val retryTurn = retryUserMessageId?.let { id -> currentHistory.lastOrNull()?.takeIf { it.id == id && it.isUser } }
        if (retryUserMessageId != null && retryTurn == null) return false
        if (skipUserPersistence && (retryTurn == null || retryTurn.saveUnconfirmed)) return false

        val requestGeneration = ++coachRequestGeneration
        val canRetryText = !hasMedia

        val rawHistory = currentHistory
            .filter { it.isPersisted && !it.saveUnconfirmed && it.id != retryUserMessageId }
            .takeLast(42)
            .map { CoachChatTurn(isUser = it.isUser, text = it.text) }

        val priorHistory = rawHistory

        val botId = UUID.randomUUID().toString()
        val now = maxOf(System.currentTimeMillis(), (currentHistory.lastOrNull()?.sentAtMillis ?: 0L)
            .coerceAtMost(Long.MAX_VALUE - 2L) + 1L)
        val userSentAt = retryTurn?.sentAtMillis ?: now
        val effectivePrompt = when {
            trimmed.isNotEmpty() -> trimmed
            screenSnapshot != null -> coachText(com.example.R.string.coach_default_screen_prompt, "Can you look at what's on my screen right now and give me calm, shame-free advice based on my budget?")
            else -> coachText(com.example.R.string.coach_default_file_prompt, "Can you look at what I attached and help me make sense of it calmly?")
        }
        val persistedUserText = buildString {
            if (screenSnapshot != null) {
                append("[Screen Glance] ")
            }
            if (attachmentUris.isNotEmpty()) {
                val tag = if (attachmentUris.size == 1) "[Attached 1 file] " else "[Attached ${attachmentUris.size} files] "
                append(tag)
            }
            append(effectivePrompt)
        }

        val userMessageId = retryUserMessageId ?: UUID.randomUUID().toString()
        val persistedIds = acknowledgedCoachIds.toSet()
        val optimisticEntries = buildList {
            if (!skipUserPersistence) {
                add(
                    CoachChatMessage(
                        id = userMessageId,
                        isUser = true,
                        text = persistedUserText,
                        sentAtMillis = userSentAt,
                        saveUnconfirmed = true
                    )
                )
            }
            add(
                CoachChatMessage(
                    id = botId,
                    isUser = false,
                    text = when {
                        screenSnapshot != null -> coachText(com.example.R.string.coach_preparing_screen, "Looking at your screen calmly...")
                        attachmentUris.isNotEmpty() -> coachText(com.example.R.string.coach_preparing_attachment, "Preparing selected attachment…")
                        else -> ""
                    },
                    isStreaming = true,
                    sentAtMillis = now + 1L
                )
            )
        }
        _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot {
            it.id in persistedIds || it.isError || it.isStreaming || (it.id == retryUserMessageId && !skipUserPersistence)
        } + optimisticEntries
        _isCoachResponding.value = true

        val appContext = context?.applicationContext
        coachChatJob = viewModelScope.launch {
            try {
                val payload = if (attachmentUris.isNotEmpty() && appContext != null) {
                    UniversalMediaExtractor.extractFromUris(
                        context = appContext,
                        uris = attachmentUris,
                        onStepUpdate = { step ->
                            updatePendingCoachMessage(botId) {
                                it.copy(text = step, isStreaming = true, isError = false)
                            }
                        }
                    )
                } else null

                if (coachRequestGeneration != requestGeneration || !repository.isSignedInAs(currentUserId)) return@launch
                if (payload?.detectedCanadianDocuments().orEmpty().isNotEmpty() ||
                    CanadianDocumentRecognition.detect(screenSnapshot?.ocrText.orEmpty()).isNotEmpty() ||
                    CanadianDocumentRecognition.looksLikePrivateDocumentPaste(trimmed)) {
                    _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.id == userMessageId }
                    ScreenGlanceStateHolder.clearSnapshotIfMatches(screenSnapshot?.id)
                    val notice = appContext?.getString(com.example.R.string.plan_doc_coach_blocked)
                        ?: "This attachment may contain a private tax document. Use the local document check instead."
                    updatePendingCoachMessage(botId) {
                        it.copy(text = notice, isStreaming = false, isError = true, retryPrompt = null)
                    }
                    return@launch
                }
                if (payload != null && !payload.isCompleteForCoach(attachmentUris.size, 4, 4000)) {
                    _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.id == userMessageId }
                    _coachDraftToRestore.value = CoachFailedDraft(text = trimmed, attachments = attachmentUris)
                    updatePendingCoachMessage(botId) {
                        it.copy(text = coachText(com.example.R.string.coach_attachment_incomplete, "The selected attachment could not be read completely. Use fewer or smaller files."),
                            isStreaming = false, isError = true)
                    }
                    return@launch
                }
                if (!skipUserPersistence) {
                    val savedUser = repository.addCoachMessage(userId = currentUserId, isUser = true,
                        text = persistedUserText, sentAtMillis = userSentAt, messageId = userMessageId)
                    if (savedUser.isFailure) {
                        if (!canAnswerOfflineOnDevice) {
                            updatePendingCoachMessage(botId) {
                                it.copy(text = coachText(com.example.R.string.coach_user_save_failed, "Could not confirm your message was saved."),
                                    isStreaming = false, isError = true, retryPrompt = effectivePrompt.takeIf { canRetryText },
                                    retryUserMessageId = userMessageId.takeIf { canRetryText })
                            }
                            return@launch
                        }
                    } else {
                        updatePendingCoachMessage(userMessageId) { it.copy(saveUnconfirmed = false, isPersisted = true) }
                    }
                }
                if (coachRequestGeneration != requestGeneration || !repository.isSignedInAs(currentUserId)) return@launch
                val liveState = uiState.value as? KindBudgetUiState.Ready ?: run {
                    updatePendingCoachMessage(botId) {
                        it.copy(text = coachText(com.example.R.string.coach_action_sync, "Records unavailable. Reconnect and retry."),
                            isStreaming = false, isError = true, retryPrompt = effectivePrompt.takeIf { canRetryText },
                            retryUserMessageId = userMessageId.takeIf { canRetryText })
                    }
                    return@launch
                }
                val result = aiService.streamCoachChatReply(
                    history = priorHistory,
                    userMessage = effectivePrompt,
                    state = liveState,
                    preferOnDevice = _preferOnDeviceAi.value,
                    localAiReady = _localAiStatus.value is LocalAiStatus.Ready,
                    attachedPayload = payload,
                    screenSnapshot = screenSnapshot,
                    cashAccounts = cashAccounts.value,
                    recurringRules = recurringRules.value,
                    onPartialText = { partial ->
                        updatePendingCoachMessage(botId) {
                            it.copy(text = partial, isStreaming = true, isError = false)
                        }
                    }
                )
                if (coachRequestGeneration != requestGeneration || !repository.isSignedInAs(currentUserId)) return@launch
                _lastCoachInferenceSource.value = result.inferenceSource
                if (result.replyText.isNotBlank()) {
                    val replyText = if (result.replyText.length > 4000) result.replyText.take(3999) + "…" else result.replyText
                    val action = result.suggestedAction.takeIf { result.replyText.length <= 4000 }
                    updatePendingCoachMessage(botId) {
                        it.copy(text = replyText, isStreaming = false, isError = false, suggestedAction = action, saveUnconfirmed = true)
                    }
                    repository.addCoachMessage(
                        userId = currentUserId,
                        isUser = false,
                        text = replyText,
                        actionType = action?.type,
                        actionTitle = action?.title,
                        actionAmountCents = action?.amountCents,
                        actionCategory = action?.categoryName,
                        sentAtMillis = now + 1L,
                        messageId = botId
                    ).onSuccess {
                        updatePendingCoachMessage(botId) { it.copy(saveUnconfirmed = false, isPersisted = true) }
                    }.onFailure { showError(it) }
                } else {
                    updatePendingCoachMessage(botId) {
                        it.copy(
                            text = if (hasMedia) coachText(com.example.R.string.coach_no_reply_media, "No reply arrived. Reattach the item to ask again.") else coachText(com.example.R.string.coach_no_reply, "No reply arrived. Try again whenever you are ready."),
                            isStreaming = false,
                            isError = true,
                            retryPrompt = effectivePrompt.takeIf { canRetryText },
                            retryUserMessageId = userMessageId.takeIf { canRetryText }
                        )
                    }
                }
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Calm Coach reply timed out", e)
                updatePendingCoachMessage(botId) {
                    it.copy(
                        text = if (hasMedia) coachText(com.example.R.string.coach_timeout_media, "The reply timed out. Check your connection and reattach the item to ask again.") else coachText(com.example.R.string.coach_timeout, "The reply timed out. Check your connection and try again."),
                        isStreaming = false,
                        isError = true,
                        retryPrompt = effectivePrompt.takeIf { canRetryText },
                            retryUserMessageId = userMessageId.takeIf { canRetryText }
                    )
                }
            } catch (e: CancellationException) {
                if (coachRequestGeneration == requestGeneration) {
                    _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.id == botId && it.isStreaming }
                }
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Calm Coach chat failed", e)
                if (attachmentUris.isNotEmpty() && _pendingCoachMessages.value.any { it.id == userMessageId && it.saveUnconfirmed }) {
                    _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.id == userMessageId }
                    _coachDraftToRestore.value = CoachFailedDraft(text = trimmed, attachments = attachmentUris)
                }
                updatePendingCoachMessage(botId) {
                    it.copy(
                        text = if (hasMedia) coachText(com.example.R.string.coach_error_media, "Couldn't reach Coach. Reattach the item to try again.") else coachText(com.example.R.string.coach_error, "Couldn't reach Coach right now."),
                        isStreaming = false,
                        isError = true,
                        retryPrompt = effectivePrompt.takeIf { canRetryText },
                            retryUserMessageId = userMessageId.takeIf { canRetryText }
                    )
                }
            } finally {
                if (coachRequestGeneration == requestGeneration) _isCoachResponding.value = false
            }
        }
        return true
    }

    fun retrySaveCoachReply(messageId: String) {
        if (isClearingCoachChat || coachHistoryResetPending || !repository.isSignedInAs(currentUserId)) return
        val pending = _pendingCoachMessages.value.firstOrNull {
            it.id == messageId && !it.isUser && it.saveUnconfirmed && !it.isStreaming && !it.isError
        } ?: return
        viewModelScope.launch {
            val action = pending.suggestedAction
            repository.addCoachMessage(
                userId = currentUserId,
                isUser = false,
                text = pending.text,
                actionType = action?.type,
                actionTitle = action?.title,
                actionAmountCents = action?.amountCents,
                actionCategory = action?.categoryName,
                sentAtMillis = pending.sentAtMillis.takeIf { it > 0L } ?: System.currentTimeMillis(),
                messageId = pending.id
            ).onSuccess {
                updatePendingCoachMessage(pending.id) { it.copy(saveUnconfirmed = false, isPersisted = true) }
            }.onFailure { showError(it) }
        }
    }

    fun executeCoachAction(message: CoachChatMessage, confirmation: CoachConfirmation) {
        if (isClearingCoachChat || coachHistoryResetPending) return
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        val current = coachMessages.value.firstOrNull { it.id == message.id } ?: return
        val matchedAccount = confirmation.accountId?.let { id ->
            cashAccounts.value.firstOrNull { it.id == id }
        }
        if (resolveCoachAction(current, state, matchedAccount) != confirmation) {
            emitToast(coachText(com.example.R.string.coach_action_changed, "Coach action changed or is not confirmed. Review the card again."))
            return
        }
        if (!coachActionGuard.tryStart(current.id, current.actionExecuted)) return
        viewModelScope.launch {
            var succeeded = false
            try {
                val receipt = repository.confirmCoachAction(currentUserId, confirmation).getOrThrow()
                succeeded = true
                // Maintain the existing undo behavior; the original card stays consumed.
                val label = when (confirmation.type) {
                    CoachActionType.LOG_SPEND -> coachText(com.example.R.string.coach_expense_recorded, "Expense recorded")
                    CoachActionType.SAVINGS_DEPOSIT -> coachText(com.example.R.string.coach_savings_recorded, "Savings deposit recorded")
                    CoachActionType.UPDATE_BUCKET_LIMIT -> coachText(com.example.R.string.coach_bucket_recorded, "Budget limit updated")
                    CoachActionType.IMPULSE_PAUSE -> coachText(com.example.R.string.coach_pause_recorded, "Purchase pause started.")
                    CoachActionType.UPDATE_MONTHLY_BUDGET -> coachText(com.example.R.string.coach_income_recorded, "Monthly income baseline updated.")
                }
                recordUndo(label, UndoAction.CoachConfirmed(confirmation, receipt))
                triggerCoachActionMicroReward(confirmation, receipt, state)
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { showError(e) }
            finally { coachActionGuard.finish(current.id, succeeded = succeeded) }
        }
    }

    private fun triggerCoachActionMicroReward(
        confirmation: CoachConfirmation,
        receipt: com.example.data.CoachActionReceipt,
        state: KindBudgetUiState.Ready
    ) {
        when (confirmation.type) {
            CoachActionType.SAVINGS_DEPOSIT -> {
                val goalCents = receipt.savingsGoalCents ?: 0L
                val afterCents = (confirmation.target.expectedCents ?: 0L) + confirmation.amountCents
                val pct = if (goalCents > 0L) ((afterCents * 100L) / goalCents).coerceIn(0L, 100L) else 0L
                val milestone = receipt.savingsMajorMilestone
                val formatted = "$${"%.2f".format(java.util.Locale.US, confirmation.amountCents / 100.0)}"
                triggerCelebration(
                    title = if (milestone > 0L) "${confirmation.target.name} hit $milestone%!" else "Savings Added!",
                    subtitle = if (goalCents > 0L) {
                        "Added $formatted to ${confirmation.target.name} ($pct% of goal)."
                    } else {
                        "Added $formatted to ${confirmation.target.name}."
                    },
                    tokens = when (milestone) {
                        100L -> 120L
                        25L, 50L, 75L -> 70L
                        else -> 20L
                    },
                    milestoneHighlight = milestone > 0L,
                    animationOverride = RewardAnimation.CONFETTI_BLOOM,
                    kind = if (milestone > 0L) CelebrationKind.MILESTONE else CelebrationKind.SAVINGS,
                    microReward = true,
                    badgeLabel = if (milestone > 0L) "$milestone% goal" else "+$formatted saved"
                )
            }
            CoachActionType.LOG_SPEND -> {
                val matchedBucket = state.budgets.firstOrNull { it.id == confirmation.target.id }
                val underBucket = matchedBucket?.takeIf {
                    it.monthlyLimitCents > 0L &&
                        state.spentForCategoryCents(it)?.let { spent -> spent + confirmation.amountCents <= it.monthlyLimitCents } == true
                }
                val monthUnder = (state.totalMonthlyBudgetCents ?: 0L) > 0L &&
                    state.remainingThisMonthCents?.let { it - confirmation.amountCents >= 0L } == true
                if (underBucket != null || monthUnder) {
                    val leftRoomCents = if (underBucket != null) {
                        val spent = state.spentForCategoryCents(underBucket) ?: 0L
                        (underBucket.monthlyLimitCents - (spent + confirmation.amountCents)).coerceAtLeast(0L)
                    } else {
                        ((state.remainingThisMonthCents ?: 0L) - confirmation.amountCents).coerceAtLeast(0L)
                    }
                    val roomText = CanadianLocale.formatCurrency(leftRoomCents)
                    triggerCelebration(
                        title = if (underBucket != null) "Still Under Budget!" else "On Track & Under Budget!",
                        subtitle = if (underBucket != null) {
                            "${confirmation.title} logged — $roomText left in ${underBucket.name}."
                        } else {
                            "${confirmation.title} logged — $roomText left this month."
                        },
                        tokens = 15L,
                        animationOverride = RewardAnimation.CONFETTI_BLOOM,
                        kind = CelebrationKind.UNDER_BUDGET,
                        microReward = true,
                        badgeLabel = "Under budget"
                    )
                }
            }
            CoachActionType.IMPULSE_PAUSE -> {
                triggerCelebration(
                    title = "Impulse Shield Active!",
                    subtitle = "${confirmation.title} is cooling off for ${confirmation.coolingHours}h.",
                    tokens = 30L,
                    animationOverride = RewardAnimation.CONFETTI_BLOOM,
                    kind = CelebrationKind.SAVINGS,
                    microReward = true,
                    badgeLabel = "Paused ${confirmation.coolingHours}h"
                )
            }
            else -> Unit
        }
    }

    fun retryCoachMessage(errorMessageId: String, prompt: String) {
        if (_isCoachResponding.value || isClearingCoachChat) return
        val failed = _pendingCoachMessages.value.firstOrNull {
            it.id == errorMessageId && it.isError && it.retryPrompt == prompt
        } ?: return
        // Reuse the original user ID and time if the save was unconfirmed. Never
        // silently send a new screen snapshot or substitute a missing attachment.
        val original = coachMessages.value.firstOrNull { it.id == failed.retryUserMessageId && it.isUser }
        if (original != null && sendCoachMessage(rawMessage = failed.retryPrompt ?: return,
                skipUserPersistence = !original.saveUnconfirmed, retryUserMessageId = original.id)) {
            _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.id == errorMessageId }
        } else {
            emitToast(coachText(com.example.R.string.coach_retry_original_unavailable, "The original request is no longer the latest message. Enter it again to retry."))
        }
    }

    fun stopCoachResponse() {
        val generation = ++coachRequestGeneration
        val active = coachChatJob
        active?.cancel()
        _pendingCoachMessages.value = _pendingCoachMessages.value.filterNot { it.isStreaming }
        viewModelScope.launch {
            active?.join()
            if (coachRequestGeneration == generation) {
                coachChatJob = null
                _isCoachResponding.value = false
            }
        }
    }

    fun invalidateCoachOnUserChange() {
        if (repository.isSignedInAs(currentUserId)) return
        ++coachRequestGeneration
        coachChatJob?.cancel()
        sharedCoachJob?.cancel()
        _pendingCoachMessages.value = emptyList()
        lastCoachHistory = CoachHistorySnapshot(emptyList(), true, emptySet())
        acknowledgedCoachIds.clear()
        coachHistoryRefresh.value += 1
        _isCoachResponding.value = false
        coachActionGuard.reset()
    }

    fun clearCoachChat() {
        if (_isCoachResponding.value || isClearingCoachChat || coachActionGuard.inFlightIds.value.isNotEmpty()) return
        _isClearingCoachChat.value = true
        viewModelScope.launch {
            try {
                repository.clearCoachMessages(currentUserId)
                    .onSuccess {
                        _pendingCoachMessages.value = emptyList()
                        lastCoachHistory = CoachHistorySnapshot(emptyList(), true, emptySet())
                        acknowledgedCoachIds.clear()
                        coachHistoryResetPending = true
                        _coachHistoryUnavailable.value = true
                        ScreenGlanceStateHolder.clearSnapshot()
                        coachHistoryLimit.value = 80
                        coachHistoryRefresh.value += 1
                        coachActionGuard.reset()
                        _lastCoachInferenceSource.value = null
                        _snackbarMessage.value = coachText(com.example.R.string.coach_fresh_chat, "Started a fresh Coach conversation.")
                    }
                    .onFailure { showError(it) }
            } finally {
                _isClearingCoachChat.value = false
            }
        }
    }

    private fun updatePendingCoachMessage(id: String, transform: (CoachChatMessage) -> CoachChatMessage) {
        _pendingCoachMessages.update { pending ->
            pending.map { msg -> if (msg.id == id) transform(msg) else msg }
        }
    }

    private fun createCoachGreeting(displayName: String): CoachChatMessage {
        val first = displayName.trim().substringBefore(" ").ifEmpty {
            coachText(com.example.R.string.coach_friend, "friend")
        }
        return CoachChatMessage(id = "coach_welcome", isUser = false,
            text = coachText(com.example.R.string.coach_greeting,
                "Hi $first — ask about your budget, pause an impulse or ask to record an expense.", first))
    }

    // --- ADHD TAX & SUBSCRIPTION RADAR REMINDERS ---

    fun addSubscriptionReminder(
        name: String,
        amountCents: Long,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long
    ) {
        viewModelScope.launch {
            repository.addSubscriptionReminder(
                userId = currentUserId,
                name = name,
                amountCents = amountCents,
                dueDayOfMonth = dueDayOfMonth,
                isFreeTrial = isFreeTrial,
                trialEndMillis = trialEndMillis
            ).onSuccess {
                repository.awardTokens(currentUserId, 15L)
                triggerCelebration(
                    title = "Added to ADHD Tax Radar!",
                    subtitle = "$name is now watched so it won't sneak up on you.",
                    tokens = 15L,
                    affirmation = "Externalizing dates saves your working memory for things that matter."
                )
            }.onFailure { showError(it) }
        }
    }

    fun markReminderHandled(
        reminder: SubscriptionReminder,
        handled: Boolean = true,
        logAsExpense: Boolean = false
    ) {
        val state = uiState.value as? KindBudgetUiState.Ready
        viewModelScope.launch {
            if (!handled) {
                repository.setReminderHandled(currentUserId, reminder.id, false).onSuccess {
                    recordUndo(label = "Reopened ${reminder.name}", action = UndoAction.ReminderHandledToggled(
                        reminderId = reminder.id, reminderName = reminder.name, previousHandled = reminder.isHandledForMonth(),
                        newHandled = false
                    ))
                }.onFailure { showError(it) }
                return@launch
            }
            val essentialsBucket = state?.budgets?.firstOrNull { bucket ->
                val lower = bucket.name.lowercase()
                "essential" in lower || "bill" in lower || "home" in lower || "util" in lower
            } ?: state?.budgets?.firstOrNull()
            repository.handleBill(currentUserId, reminder, logAsExpense,
                essentialsBucket?.id ?: "general", essentialsBucket?.name ?: "Essentials & Bills")
                .onSuccess { result ->
                    if (!result.changed) {
                        _snackbarMessage.value = "Reminder already handled; no additional entry recorded."
                        return@onSuccess
                    }
                    val logged = result.expense != null
                    val bonus = if (logged) 25L else 20L
                    repository.awardTokens(currentUserId, bonus)
                    recordUndo(label = if (logged) "Logged ${reminder.name}" else "Marked ${reminder.name} handled",
                        action = UndoAction.ReminderHandledToggled(
                            reminderId = reminder.id, reminderName = reminder.name, previousHandled = false,
                            newHandled = true, createdExpenseId = result.expense?.id, createdExpenseSnapshot = result.expense
                        ))
                    triggerCelebration(
                        title = if (logged) "Payment recorded" else "Reminder handled",
                        subtitle = if (logged) "Recorded your payment and marked the reminder handled." else "No new transaction was recorded.",
                        tokens = bonus
                    )
                }.onFailure { showError(it) }
        }
    }

    fun deleteSubscriptionReminder(reminderId: String) {
        val ready = uiState.value as? KindBudgetUiState.Ready
        val snapshot = ready?.reminders?.firstOrNull { it.id == reminderId }
        viewModelScope.launch {
            repository.deleteSubscriptionReminder(currentUserId, reminderId)
                .onSuccess {
                    if (snapshot != null) {
                        recordUndo(
                            label = "Deleted bill \"${snapshot.name}\"",
                            action = UndoAction.ReminderDeleted(snapshot = snapshot)
                        )
                    } else {
                        emitToast("Reminder deleted.")
                    }
                }
                .onFailure { showError(it) }
        }
    }

    // --- SMART DROP UNIVERSAL AUTO-SORTER (SCREEN RECORDINGS, SCREENSHOTS, PDFs, CSVs, TEXT) ---

    fun toggleSmartDropAutoApply(enabled: Boolean) {
        _smartDropAutoApply.value = enabled
        _snackbarMessage.value = if (enabled) {
            "Hands-free Auto-Sort ON — future drops will sort straight into KindBudget."
        } else {
            "Quick Preview ON — you'll see a 1-tap summary before saving."
        }
    }

    fun resetSmartDrop() {
        smartDropJob?.cancel()
        smartDropJob = null
        _smartDropState.value = SmartDropUiState.Idle
    }

    fun cancelSmartDrop() {
        smartDropJob?.cancel()
        smartDropJob = null
        _smartDropState.value = SmartDropUiState.Idle
    }

    fun analyzeSmartDropUris(
        context: Context,
        uris: List<Uri>,
        sharedText: String? = null
    ) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        if (uris.isEmpty() && sharedText.isNullOrBlank()) return
        val appContext = context.applicationContext
        val hint = when {
            uris.size > 1 -> "${uris.size} dropped items"
            uris.size == 1 -> "Dropped file"
            else -> "Shared text"
        }
        smartDropJob?.cancel()
        smartDropJob = viewModelScope.launch {
            _smartDropState.value = SmartDropUiState.Analyzing("Preparing your drop privately on-device...", hint)
            try {
                val payload = UniversalMediaExtractor.extractFromUris(
                    context = appContext,
                    uris = uris,
                    extraSharedText = sharedText,
                    onStepUpdate = { step ->
                        _smartDropState.value = SmartDropUiState.Analyzing(step, hint)
                    }
                )
                runSmartDropAnalysis(payload, state)
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Smart Drop timed out", e)
                _smartDropState.value = SmartDropUiState.Error(
                    "Smart Drop timed out waiting for sorting. Try fewer files at once or tap Try Again."
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Smart Drop failed", e)
                _smartDropState.value = SmartDropUiState.Error(
                    e.localizedMessage ?: "Couldn't read that drop. Try a screenshot, screen recording, PDF, or CSV."
                )
            }
        }
    }

    fun analyzeSmartDropBitmap(bitmap: Bitmap) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        smartDropJob?.cancel()
        smartDropJob = viewModelScope.launch {
            _smartDropState.value = SmartDropUiState.Analyzing("Reading photo privately on-device...", "Camera Snap")
            try {
                val payload = UniversalMediaExtractor.extractFromBitmap(
                    bitmap = bitmap,
                    onStepUpdate = { step ->
                        _smartDropState.value = SmartDropUiState.Analyzing(step, "Camera Snap")
                    }
                )
                runSmartDropAnalysis(payload, state)
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Smart Drop bitmap timed out", e)
                _smartDropState.value = SmartDropUiState.Error("Sorting timed out. Please try again.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Smart Drop bitmap failed", e)
                _smartDropState.value = SmartDropUiState.Error(
                    e.localizedMessage ?: "Couldn't read that photo right now."
                )
            }
        }
    }

    fun analyzeSmartDropText(rawText: String) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        smartDropJob?.cancel()
        smartDropJob = viewModelScope.launch {
            _smartDropState.value = SmartDropUiState.Analyzing("Sorting your pasted text across KindBudget...", "Pasted Text")
            try {
                val payload = UniversalMediaExtractor.extractFromPlainText(rawText)
                runSmartDropAnalysis(payload, state)
            } catch (e: TimeoutCancellationException) {
                Log.e(TAG, "Smart Drop text timed out", e)
                _smartDropState.value = SmartDropUiState.Error("Sorting timed out. Please try again.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.e(TAG, "Smart Drop text failed", e)
                _smartDropState.value = SmartDropUiState.Error(
                    e.localizedMessage ?: "Couldn't sort that note right now."
                )
            }
        }
    }

    private suspend fun runSmartDropAnalysis(
        payload: UniversalDropPayload,
        state: KindBudgetUiState.Ready
    ) {
        val documentTypes = payload.detectedCanadianDocuments()
        if (documentTypes.isNotEmpty()) {
            _smartDropState.value = SmartDropUiState.DocumentReview(documentTypes)
            return
        }
        _smartDropState.value = SmartDropUiState.Analyzing(
            stepLabel = "Sorting across Expenses, Radar, Savings & Debt...",
            sourceHint = payload.summaryLabel
        )
        val plan = smartDropSorter.analyzeUniversalDrop(payload, state)
        if (plan.totalDiscoveredCount == 0) {
            _smartDropState.value = SmartDropUiState.Error(
                "No expenses, bills, savings, or debts were spotted in that drop. Try a bank screenshot, screen recording, receipt, PDF, or CSV."
            )
            return
        }
        if (_smartDropAutoApply.value && payload.canAutoApplyShortPastedNote() && plan.selectedCount > 0) {
            commitSmartDropPlanInternal(plan, state)
        } else {
            _smartDropState.value = SmartDropUiState.ReviewReady(plan)
        }
    }

    fun updateSmartDropPlan(transform: (SmartDropPlan) -> SmartDropPlan) {
        val current = _smartDropState.value as? SmartDropUiState.ReviewReady ?: return
        _smartDropState.value = SmartDropUiState.ReviewReady(transform(current.plan))
    }

    fun applySmartDropPlan(plan: SmartDropPlan) {
        val state = uiState.value as? KindBudgetUiState.Ready ?: return
        if (plan.selectedCount == 0) return
        smartDropJob?.cancel()
        smartDropJob = viewModelScope.launch {
            commitSmartDropPlanInternal(plan, state)
        }
    }

    private suspend fun commitSmartDropPlanInternal(
        plan: SmartDropPlan,
        state: KindBudgetUiState.Ready
    ) {
        _smartDropState.value = SmartDropUiState.Applying(plan.selectedCount)
        var bucketsCreated = 0
        var expensesAdded = 0
        var billsAdded = 0
        var savingsUpdated = 0
        var debtsUpdated = 0
        var incomeUpdated = false
        var firstError: Throwable? = null
        var failedOperations = 0

        fun noteFailure(error: Throwable?) {
            failedOperations++
            if (firstError == null) firstError = error
        }

        val availableBuckets = state.budgets.toMutableList()
        val unavailableBucketNames = mutableSetOf<String>()
        val createdBucketIds = mutableListOf<String>()
        val createdTransactionIds = mutableListOf<String>()
        val createdReminderIds = mutableListOf<String>()
        val createdSavingsGoalIds = mutableListOf<String>()
        val createdDebtIds = mutableListOf<String>()
        val savingsDepositDeltas = mutableListOf<SmartDropDeltaRecord>()
        val debtPaymentDeltas = mutableListOf<SmartDropDeltaRecord>()
        var previousMonthlyIncomeCents: Long? = null

        val bucketPaletteCycle = listOf("sage", "honey", "lavender", "terracotta")

        // 1. Create any newly suggested budget buckets first
        plan.suggestedBuckets.filter { it.selected }.forEachIndexed { idx, draft ->
            val exists = availableBuckets.any { it.name.equals(draft.name, ignoreCase = true) }
            if (!exists) {
                val colorKey = bucketPaletteCycle[idx % bucketPaletteCycle.size]
                val res = repository.addBudgetCategory(
                    userId = currentUserId,
                    name = draft.name,
                    iconKey = draft.iconKey,
                    colorKey = colorKey,
                    monthlyLimitCents = draft.monthlyLimitCents
                )
                val createdId = res.getOrNull()
                if (createdId != null) {
                    bucketsCreated++
                    createdBucketIds.add(createdId)
                    availableBuckets += BudgetCategory(
                        id = createdId,
                        userId = currentUserId,
                        name = draft.name,
                        iconKey = draft.iconKey,
                        colorKey = colorKey,
                        monthlyLimitCents = draft.monthlyLimitCents
                    )
                } else {
                    unavailableBucketNames += draft.name.trim().lowercase()
                    noteFailure(res.exceptionOrNull())
                }
            }
        }

        // 2. Log selected expenses/refunds/income with their real dates and tax tags
        plan.expenses.filter { it.selected }.forEach { draft ->
            if (draft.categoryName.trim().lowercase() in unavailableBucketNames) {
                noteFailure(IllegalStateException("The ${draft.categoryName} bucket could not be created, so this item was not saved."))
                return@forEach
            }
            val matched = availableBuckets.firstOrNull {
                it.name.equals(draft.categoryName, ignoreCase = true)
            }
            val res = repository.addTransaction(
                userId = currentUserId,
                title = draft.title,
                amountCents = draft.amountCents,
                categoryId = matched?.id ?: "general",
                categoryName = matched?.name ?: draft.categoryName,
                moodTag = draft.moodTag,
                note = draft.note ?: "Sorted by Smart Drop",
                occurredAtMillis = draft.occurredAtMillis,
                entryType = draft.entryType,
                isPreTaxIncome = draft.isPreTaxIncome,
                isTaxDeductible = draft.isTaxDeductible,
                taxCategory = draft.taxCategory
            )
            val createdId = res.getOrNull()
            if (createdId != null) {
                expensesAdded++
                createdTransactionIds.add(createdId)
            } else {
                noteFailure(res.exceptionOrNull())
            }
        }

        // 3. Add selected recurring bills & free trials to ADHD Tax Radar
        val nowMs = System.currentTimeMillis()
        plan.bills.filter { it.selected }.forEach { draft ->
            val trialEndMs = if (draft.isFreeTrial && draft.trialDaysFromNow != null) {
                nowMs + draft.trialDaysFromNow.toLong() * 86_400_000L
            } else {
                0L
            }
            val res = repository.addSubscriptionReminder(
                userId = currentUserId,
                name = draft.name,
                amountCents = draft.amountCents,
                dueDayOfMonth = draft.dueDayOfMonth,
                isFreeTrial = draft.isFreeTrial,
                trialEndMillis = trialEndMs
            )
            val createdId = res.getOrNull()
            if (createdId != null) {
                billsAdded++
                createdReminderIds.add(createdId)
            } else {
                noteFailure(res.exceptionOrNull())
            }
        }

        // 4. Boost existing savings jars or plant new ones
        plan.savings.filter { it.selected }.forEach { draft ->
            val existingGoal = draft.matchedGoalId?.let { id ->
                state.savingsGoals.firstOrNull { it.id == id }
            } ?: state.savingsGoals.firstOrNull { it.name.equals(draft.jarName, ignoreCase = true) }

            if (existingGoal != null && !draft.isNewJar) {
                val res = repository.contributeToSavingsGoal(currentUserId, existingGoal, draft.amountCents)
                if (res.isSuccess) {
                    savingsUpdated++
                    savingsDepositDeltas.add(SmartDropDeltaRecord(existingGoal.id, draft.amountCents))
                } else {
                    noteFailure(res.exceptionOrNull())
                }
            } else {
                val res = repository.addSavingsGoal(
                    userId = currentUserId,
                    name = draft.jarName,
                    iconKey = "savings",
                    targetAmountCents = maxOf(draft.targetAmountCents ?: (draft.amountCents * 2L), draft.amountCents, 10_000L),
                    initialAmountCents = draft.amountCents
                )
                val createdId = res.getOrNull()
                if (createdId != null) {
                    savingsUpdated++
                    createdSavingsGoalIds.add(createdId)
                } else {
                    noteFailure(res.exceptionOrNull())
                }
            }
        }

        // 5. Log payments on existing debts or map new debts
        plan.debts.filter { it.selected }.forEach { draft ->
            val existingDebt = draft.matchedDebtId?.let { id ->
                state.debts.firstOrNull { it.id == id }
            } ?: state.debts.firstOrNull { it.name.equals(draft.name, ignoreCase = true) }

            if (existingDebt != null && draft.isPaymentOnExisting) {
                val res = repository.logDebtPayment(currentUserId, existingDebt, draft.amountCents)
                if (res.isSuccess) {
                    debtsUpdated++
                    debtPaymentDeltas.add(SmartDropDeltaRecord(existingDebt.id, draft.amountCents))
                } else {
                    noteFailure(res.exceptionOrNull())
                }
            } else {
                val res = repository.addDebt(
                    userId = currentUserId,
                    name = draft.name,
                    originalBalanceCents = draft.amountCents,
                    currentBalanceCents = draft.amountCents,
                    aprBasisPoints = draft.aprBasisPoints,
                    minimumPaymentCents = draft.minimumPaymentCents,
                    dueDayOfMonth = draft.dueDayOfMonth
                )
                val createdId = res.getOrNull()
                if (createdId != null) {
                    debtsUpdated++
                    createdDebtIds.add(createdId)
                } else {
                    noteFailure(res.exceptionOrNull())
                }
            }
        }

        // 6. Optional Monthly Income baseline update
        val incomeDraft = plan.incomeUpdate
        if (incomeDraft != null && incomeDraft.selected && incomeDraft.monthlyAmountCents > 0L) {
            val res = repository.updatePreferences(
                userId = currentUserId,
                monthlyIncomeCents = incomeDraft.monthlyAmountCents
            )
            if (res.isSuccess) {
                incomeUpdated = true
                previousMonthlyIncomeCents = state.profile.monthlyIncomeCents
            } else {
                noteFailure(res.exceptionOrNull())
            }
        }

        val totalApplied = expensesAdded + billsAdded + savingsUpdated + debtsUpdated +
            bucketsCreated + (if (incomeUpdated) 1 else 0)

        if (totalApplied > 0) {
            val tokensEarned = (totalApplied * 15L).coerceIn(20L, 150L)
            repository.awardTokens(currentUserId, tokensEarned)
            val summary = SmartDropApplySummary(
                expensesAdded = expensesAdded,
                billsAdded = billsAdded,
                savingsUpdated = savingsUpdated,
                debtsUpdated = debtsUpdated,
                bucketsCreated = bucketsCreated,
                incomeUpdated = incomeUpdated,
                totalTokensEarned = tokensEarned,
                failedCount = failedOperations,
                failureMessage = firstError?.localizedMessage
            )
            val batchRecord = SmartDropBatchRecord(
                sourceSummary = plan.sourceSummary,
                breakdownLine = summary.buildBreakdownLine(),
                totalItems = totalApplied,
                createdTransactionIds = createdTransactionIds,
                createdReminderIds = createdReminderIds,
                createdBucketIds = createdBucketIds,
                createdSavingsGoalIds = createdSavingsGoalIds,
                createdDebtIds = createdDebtIds,
                savingsDepositDeltas = savingsDepositDeltas,
                debtPaymentDeltas = debtPaymentDeltas,
                previousMonthlyIncomeCents = previousMonthlyIncomeCents
            )
            smartDropHistoryStore?.let { store ->
                _smartDropHistory.value = store.recordBatch(currentUserId, batchRecord)
            }
            _smartDropState.value = SmartDropUiState.Completed(plan = plan, summary = summary)
            if (failedOperations == 0) {
                triggerCelebration(
                    title = "Auto-Sorted $totalApplied ${if (totalApplied == 1) "Item" else "Items"}!",
                    subtitle = summary.buildBreakdownLine(),
                    tokens = tokensEarned,
                    milestoneHighlight = totalApplied >= 3,
                    affirmation = "Zero manual typing — your whole money picture just organized itself."
                )
            }
        } else {
            _smartDropState.value = SmartDropUiState.Error(
                firstError?.localizedMessage ?: "Couldn't save those items right now. Please check your connection and try again."
            )
        }
    }

    fun undoSmartDropBatch(batch: SmartDropBatchRecord) {
        if (_undoingBatchId.value != null) return
        viewModelScope.launch {
            _undoingBatchId.value = batch.id
            try {
                batch.createdTransactionIds.forEach { id ->
                    repository.deleteTransaction(currentUserId, id)
                }
                batch.createdReminderIds.forEach { id ->
                    repository.deleteSubscriptionReminder(currentUserId, id)
                }
                batch.createdBucketIds.forEach { id ->
                    repository.deleteBudgetCategory(currentUserId, id)
                }
                batch.createdSavingsGoalIds.forEach { id ->
                    repository.deleteSavingsGoal(currentUserId, id)
                }
                batch.createdDebtIds.forEach { id ->
                    repository.deleteDebt(currentUserId, id)
                }
                batch.savingsDepositDeltas.forEach { delta ->
                    repository.revertSavingsContribution(currentUserId, delta.id, delta.amountCents)
                }
                batch.debtPaymentDeltas.forEach { delta ->
                    repository.revertDebtPayment(currentUserId, delta.id, delta.amountCents)
                }
                batch.previousMonthlyIncomeCents?.let { prev ->
                    repository.updatePreferences(currentUserId, monthlyIncomeCents = prev)
                }
                smartDropHistoryStore?.let { store ->
                    _smartDropHistory.value = store.removeBatch(currentUserId, batch.id)
                }
                _snackbarMessage.value = "Undid ${batch.totalItems} Smart Drop ${if (batch.totalItems == 1) "item" else "items"} cleanly."
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            } finally {
                _undoingBatchId.value = null
            }
        }
    }

    // --- UNIVERSAL MULTI-STEP UNDO / REDO EXECUTION ---

    fun undoLastAction() {
        val currentStack = _undoStack.value
        if (currentStack.isEmpty() || _isApplyingUndoRedo.value) return
        val record = currentStack.last()
        viewModelScope.launch {
            _isApplyingUndoRedo.value = true
            try {
                val updatedAction = executeUndo(record.action)
                _undoStack.value = currentStack.dropLast(1)
                _redoStack.value = (_redoStack.value + record.copy(action = updatedAction)).takeLast(MAX_UNDO_HISTORY)
                emitToast("Undid: ${record.label}", SnackbarActionType.REDO)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            } finally {
                _isApplyingUndoRedo.value = false
            }
        }
    }

    fun redoLastAction() {
        val currentRedo = _redoStack.value
        if (currentRedo.isEmpty() || _isApplyingUndoRedo.value) return
        val record = currentRedo.last()
        viewModelScope.launch {
            _isApplyingUndoRedo.value = true
            try {
                val updatedAction = executeRedo(record.action)
                _redoStack.value = currentRedo.dropLast(1)
                _undoStack.value = (_undoStack.value + record.copy(action = updatedAction)).takeLast(MAX_UNDO_HISTORY)
                emitToast("Redid: ${record.label}", SnackbarActionType.UNDO)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                showError(e)
            } finally {
                _isApplyingUndoRedo.value = false
            }
        }
    }

    private suspend fun executeUndo(action: UndoAction): UndoAction {
        return when (action) {
            is UndoAction.CoachConfirmed -> {
                repository.reverseCoachAction(currentUserId, action.confirmation, action.receipt, undo = true).getOrThrow()
                action
            }
            is UndoAction.TransactionCreated -> {
                repository.deleteTransaction(currentUserId, action.transactionId).getOrThrow()
                action
            }
            is UndoAction.TransactionDeleted -> {
                val newId = restoreTransaction(action.snapshot).getOrThrow()
                action.copy(snapshot = action.snapshot.copy(id = newId))
            }
            is UndoAction.TransactionsBulkDeleted -> {
                val restored = action.snapshots.map { tx ->
                    val newId = restoreTransaction(tx).getOrThrow()
                    tx.copy(id = newId)
                }
                UndoAction.TransactionsBulkDeleted(restored)
            }
            is UndoAction.TransactionsBatchCreated -> {
                action.items.forEach { (id, _) ->
                    repository.deleteTransaction(currentUserId, id)
                }
                action
            }
            is UndoAction.TransactionUpdated -> {
                applyTransactionSnapshot(action.transactionId, action.before).getOrThrow()
                action
            }
            is UndoAction.TransactionsBulkUpdated -> {
                action.beforeList.forEach { before ->
                    applyTransactionSnapshot(before.id, before)
                }
                action
            }
            is UndoAction.BucketCreated -> {
                repository.deleteBudgetCategory(currentUserId, action.bucketId).getOrThrow()
                action
            }
            is UndoAction.BucketDeleted -> {
                val b = action.snapshot
                val newId = repository.addBudgetCategory(
                    currentUserId, b.name, b.iconKey, b.colorKey, b.monthlyLimitCents
                ).getOrThrow()
                action.copy(snapshot = b.copy(id = newId))
            }
            is UndoAction.BucketLimitChanged -> {
                repository.updateBudgetLimit(currentUserId, action.bucketId, action.oldLimitCents).getOrThrow()
                action
            }
            is UndoAction.BucketTransfer -> {
                val ready = uiState.value as? KindBudgetUiState.Ready
                val currentFrom = ready?.budgets?.firstOrNull { it.id == action.fromBucket.id } ?: action.fromBucket
                val currentTo = ready?.budgets?.firstOrNull { it.id == action.toBucket.id } ?: action.toBucket
                repository.transferBudgetBetweenBuckets(
                    currentUserId,
                    fromBucket = currentTo,
                    toBucket = currentFrom,
                    amountCents = action.amountCents
                ).getOrThrow()
                action
            }
            is UndoAction.SavingsGoalCreated -> {
                repository.deleteSavingsGoal(currentUserId, action.goalId).getOrThrow()
                action
            }
            is UndoAction.SavingsGoalDeleted -> {
                val g = action.snapshot
                val newId = repository.addSavingsGoal(
                    currentUserId, g.name, g.iconKey, g.targetAmountCents, g.currentAmountCents, g.targetDateMillis
                ).getOrThrow()
                action.copy(snapshot = g.copy(id = newId))
            }
            is UndoAction.SavingsContributed -> {
                repository.revertSavingsContribution(currentUserId, action.goal.id, action.amountCents).getOrThrow()
                action
            }
            is UndoAction.DebtCreated -> {
                repository.deleteDebt(currentUserId, action.debtId).getOrThrow()
                action
            }
            is UndoAction.DebtDeleted -> {
                val d = action.snapshot
                val newId = repository.addDebt(
                    currentUserId, d.name, d.originalBalanceCents, d.currentBalanceCents, d.aprBasisPoints, d.minimumPaymentCents, d.dueDayOfMonth
                ).getOrThrow()
                action.copy(snapshot = d.copy(id = newId))
            }
            is UndoAction.DebtPaymentLogged -> {
                repository.revertDebtPayment(
                    userId = currentUserId,
                    debtId = action.debt.id,
                    amountToAddBackCents = action.balanceReductionAmountCents ?: action.paymentAmountCents,
                    linkedTransactionId = action.createdTransactionId,
                    previousLastPaidMonthKey = action.previousLastPaidMonthKey
                ).getOrThrow()
                action
            }
            is UndoAction.ReminderHandledToggled -> {
                repository.setReminderHandled(currentUserId, action.reminderId, action.previousHandled).getOrThrow()
                action.createdExpenseId?.let { txId ->
                    repository.deleteTransaction(currentUserId, txId)
                }
                action
            }
            is UndoAction.ReminderDeleted -> {
                val r = action.snapshot
                val newId = repository.addSubscriptionReminder(
                    currentUserId,
                    r.name,
                    r.amountCents,
                    r.dueDayOfMonth,
                    r.isFreeTrial,
                    r.trialEndMillis,
                    handled = r.handled,
                    lastHandledMonthKey = r.lastHandledMonthKey
                ).getOrThrow()
                action.copy(snapshot = r.copy(id = newId))
            }
            is UndoAction.ImpulseDeleted -> {
                val item = action.snapshot
                val newId = repository.createImpulsePause(
                    userId = currentUserId,
                    itemName = item.itemName,
                    estimatedPriceCents = item.estimatedPriceCents,
                    categoryName = item.categoryName,
                    reasonOne = item.reasonOne.ifBlank { "Restored paused item" },
                    reasonTwo = item.reasonTwo.ifBlank { "Protecting my budget" },
                    reasonThree = item.reasonThree.ifBlank { "Zero-guilt pause" },
                    coolingHours = item.coolingHours.coerceIn(1L, 168L),
                    startedAtMillis = item.startedAtMillis,
                    unlockAtMillis = item.unlockAtMillis,
                    status = item.parsedStatus()
                ).getOrThrow()
                action.copy(snapshot = item.copy(id = newId))
            }
        }
    }

    private suspend fun executeRedo(action: UndoAction): UndoAction {
        return when (action) {
            is UndoAction.CoachConfirmed -> {
                repository.reverseCoachAction(currentUserId, action.confirmation, action.receipt, undo = false).getOrThrow()
                action
            }
            is UndoAction.TransactionCreated -> {
                val newId = restoreTransaction(action.snapshot).getOrThrow()
                action.copy(transactionId = newId, snapshot = action.snapshot.copy(id = newId))
            }
            is UndoAction.TransactionDeleted -> {
                repository.deleteTransaction(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
            is UndoAction.TransactionsBulkDeleted -> {
                action.snapshots.forEach { tx ->
                    repository.deleteTransaction(currentUserId, tx.id)
                }
                action
            }
            is UndoAction.TransactionsBatchCreated -> {
                val recreated = action.items.map { (_, snap) ->
                    val newId = restoreTransaction(snap).getOrThrow()
                    newId to snap.copy(id = newId)
                }
                UndoAction.TransactionsBatchCreated(recreated)
            }
            is UndoAction.TransactionUpdated -> {
                applyTransactionSnapshot(action.transactionId, action.after).getOrThrow()
                action
            }
            is UndoAction.TransactionsBulkUpdated -> {
                action.afterList.forEach { after ->
                    applyTransactionSnapshot(after.id, after)
                }
                action
            }
            is UndoAction.BucketCreated -> {
                val b = action.snapshot
                val newId = repository.addBudgetCategory(
                    currentUserId, b.name, b.iconKey, b.colorKey, b.monthlyLimitCents
                ).getOrThrow()
                action.copy(bucketId = newId, snapshot = b.copy(id = newId))
            }
            is UndoAction.BucketDeleted -> {
                repository.deleteBudgetCategory(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
            is UndoAction.BucketLimitChanged -> {
                repository.updateBudgetLimit(currentUserId, action.bucketId, action.newLimitCents).getOrThrow()
                action
            }
            is UndoAction.BucketTransfer -> {
                val ready = uiState.value as? KindBudgetUiState.Ready
                val currentFrom = ready?.budgets?.firstOrNull { it.id == action.fromBucket.id } ?: action.fromBucket
                val currentTo = ready?.budgets?.firstOrNull { it.id == action.toBucket.id } ?: action.toBucket
                repository.transferBudgetBetweenBuckets(
                    currentUserId,
                    fromBucket = currentFrom,
                    toBucket = currentTo,
                    amountCents = action.amountCents
                ).getOrThrow()
                action
            }
            is UndoAction.SavingsGoalCreated -> {
                val g = action.snapshot
                val newId = repository.addSavingsGoal(
                    currentUserId, g.name, g.iconKey, g.targetAmountCents, g.currentAmountCents, g.targetDateMillis
                ).getOrThrow()
                action.copy(goalId = newId, snapshot = g.copy(id = newId))
            }
            is UndoAction.SavingsGoalDeleted -> {
                repository.deleteSavingsGoal(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
            is UndoAction.SavingsContributed -> {
                val ready = uiState.value as? KindBudgetUiState.Ready
                val currentGoal = ready?.savingsGoals?.firstOrNull { it.id == action.goal.id } ?: action.goal
                val error = repository.contributeToSavingsGoal(currentUserId, currentGoal, action.amountCents).exceptionOrNull()
                if (error != null) throw error
                action
            }
            is UndoAction.DebtCreated -> {
                val d = action.snapshot
                val newId = repository.addDebt(
                    currentUserId, d.name, d.originalBalanceCents, d.currentBalanceCents, d.aprBasisPoints, d.minimumPaymentCents, d.dueDayOfMonth
                ).getOrThrow()
                action.copy(debtId = newId, snapshot = d.copy(id = newId))
            }
            is UndoAction.DebtDeleted -> {
                repository.deleteDebt(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
            is UndoAction.DebtPaymentLogged -> {
                val ready = uiState.value as? KindBudgetUiState.Ready
                val currentDebt = ready?.debts?.firstOrNull { it.id == action.debt.id } ?: action.debt
                val outcome = repository.logDebtPayment(
                    userId = currentUserId,
                    debt = currentDebt,
                    paymentAmountCents = action.paymentAmountCents,
                    fromAccountId = action.fromAccountId,
                    budgetCategoryId = action.budgetCategoryId,
                    budgetCategoryName = action.budgetCategoryName,
                    balanceReductionAmountCents = action.balanceReductionAmountCents
                ).getOrThrow()
                action.copy(
                    createdTransactionId = outcome.createdTransactionId,
                    previousLastPaidMonthKey = outcome.previousLastPaidMonthKey,
                    balanceReductionAmountCents = outcome.balanceReductionAmountCents
                )
            }
            is UndoAction.ReminderHandledToggled -> {
                repository.setReminderHandled(currentUserId, action.reminderId, action.newHandled).getOrThrow()
                var recreatedExpenseId = action.createdExpenseId
                action.createdExpenseSnapshot?.let { snap ->
                    val newId = restoreTransaction(snap).getOrThrow()
                    recreatedExpenseId = newId
                }
                action.copy(createdExpenseId = recreatedExpenseId)
            }
            is UndoAction.ReminderDeleted -> {
                repository.deleteSubscriptionReminder(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
            is UndoAction.ImpulseDeleted -> {
                repository.deleteImpulseItem(currentUserId, action.snapshot.id).getOrThrow()
                action
            }
        }
    }

    private suspend fun restoreTransaction(tx: SpendTransaction): Result<String> {
        return repository.addTransaction(
            userId = currentUserId,
            title = tx.title,
            amountCents = tx.amountCents,
            categoryId = tx.categoryId,
            categoryName = tx.categoryName,
            moodTag = tx.parsedMoodTag(),
            note = tx.note,
            occurredAtMillis = tx.occurredAtMillis,
            entryType = tx.parsedEntryType(),
            isPreTaxIncome = tx.isPreTaxIncome,
            isTaxDeductible = tx.isTaxDeductible,
            taxCategory = tx.taxCategory,
            accountId = tx.accountId
        )
    }

    private suspend fun applyTransactionSnapshot(txId: String, tx: SpendTransaction): Result<Unit> {
        return repository.updateTransaction(
            userId = currentUserId,
            transactionId = txId,
            title = tx.title,
            amountCents = tx.amountCents,
            categoryId = tx.categoryId,
            categoryName = tx.categoryName,
            moodTag = tx.parsedMoodTag(),
            note = tx.note,
            entryType = tx.parsedEntryType(),
            isPreTaxIncome = tx.isPreTaxIncome,
            isTaxDeductible = tx.isTaxDeductible,
            taxCategory = tx.taxCategory,
            occurredAtMillis = tx.occurredAtMillis
        )
    }

    private fun triggerCelebration(
        title: String,
        subtitle: String,
        tokens: Long,
        milestoneHighlight: Boolean = false,
        affirmation: String? = null,
        animationOverride: RewardAnimation? = null,
        kind: CelebrationKind = CelebrationKind.GENERAL,
        microReward: Boolean = false,
        badgeLabel: String? = null
    ) {
        val profile = (uiState.value as? KindBudgetUiState.Ready)?.profile
        val allowDisplay = profile != null && (microReward || (profile.showRewardFeedback && !profile.lowStimMode))
        if (!allowDisplay) {
            if (_snackbarEvent.value == null) _snackbarMessage.value = title.trimEnd('!')
            return
        }
        _celebration.value = DopamineCelebration(
            title = title,
            subtitle = subtitle,
            tokensEarned = tokens,
            animation = animationOverride ?: currentAnimation(),
            milestoneHighlight = milestoneHighlight,
            affirmation = affirmation,
            kind = kind,
            microReward = microReward,
            badgeLabel = badgeLabel
        )
    }

    private fun showError(throwable: Throwable) {
        emitToast(throwable.localizedMessage ?: "Something went wrong. Let's try again.")
    }

    private data class Quintet(
        val profile: FinancialSnapshot<UserProfile?>,
        val budgets: FinancialSnapshot<List<BudgetCategory>>,
        val transactions: FinancialSnapshot<List<SpendTransaction>>,
        val savings: FinancialSnapshot<List<SavingsGoal>>,
        val debts: FinancialSnapshot<List<DebtItem>>
    )

    private data class AuxStreams(
        val impulses: FinancialSnapshot<List<ImpulseItem>>,
        val reminders: FinancialSnapshot<List<SubscriptionReminder>>,
        val strategy: DebtStrategy,
        val accounts: FinancialSnapshot<List<CashAccount>>,
        val schedules: FinancialSnapshot<List<RecurringRule>>
    )

    companion object {
        private const val TAG = "KindBudgetVM"
        private const val STOP_TIMEOUT_MILLIS = 5000L
        private const val MAX_UNDO_HISTORY = 20
        const val TOKENS_LOG_TRANSACTION = 15L
        const val TOKENS_SAVINGS_DEPOSIT = 20L
        const val TOKENS_DEBT_PAYMENT = 25L
        const val TOKENS_PAUSE_IMPULSE = 30L
        const val TOKENS_RESIST_IMPULSE = 50L
    }
}
