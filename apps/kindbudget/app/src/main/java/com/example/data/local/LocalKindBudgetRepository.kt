package com.example.data.local

import android.content.Context
import com.example.data.BillHandlingResult
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CoachActionReceipt
import com.example.data.CoachActionType
import com.example.data.CoachChatEntry
import com.example.data.CoachConfirmation
import com.example.data.CoachHistorySnapshot
import com.example.data.DebtItem
import com.example.data.DebtPaymentOutcome
import com.example.data.FinancialSnapshot
import com.example.data.ImpulseItem
import com.example.data.ImpulseStatus
import com.example.data.KindBudgetCoreRepository
import com.example.data.MoodTag
import com.example.data.PaydayCadence
import com.example.data.RecurringRule
import com.example.data.RewardAnimation
import com.example.data.SavingsGoal
import com.example.data.SavingsMilestones
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.ThemeMode
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.data.currentCalendarMonthKey
import com.example.data.exactCoachCents
import com.example.data.exactStoredCoachCents
import com.example.data.planEditedTransactionAccountState
import com.example.data.reverseTransactionAccountDelta
import com.example.data.transactionAccountBalanceDeltaCents
import com.example.data.transactionHasPostReconciliationBalanceEffect
import com.example.finance.BudgetMoney
import com.example.finance.CanadianProvince
import com.example.finance.PersonalCashPlan
import com.google.firebase.Timestamp
import java.util.Date
import kotlin.math.abs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONObject

/**
 * Local system-of-record implementation of KindBudget's core repository behavior.
 *
 * This mirrors the Firestore repository's validation and multi-record invariants while keeping
 * every committed write in [LocalFinanceStore]'s same-transaction document+outbox format.
 */
class LocalKindBudgetRepository(
    private val store: LocalFinanceStore,
    private val activeOwnerId: () -> String? = { null },
) : KindBudgetCoreRepository {
    constructor(context: Context) : this(
        LocalFinanceStore.get(context),
        activeOwnerId = context.applicationContext.let { appContext ->
            { LocalIdentityStore(appContext).currentAccount()?.ownerId }
        },
    )

    override suspend fun reconnect() = Unit

    /** Local access does not require Google sign-in; access is valid only for the active local owner. */
    override fun isSignedInAs(expectedUserId: String): Boolean =
        expectedUserId.matches(Regex("local_[a-f0-9]{32}")) && activeOwnerId() == expectedUserId

    fun observePendingSyncCount(userId: String): Flow<Long> = store.observePendingMutationCount(userId)

    override fun observeUserProfile(userId: String): Flow<FinancialSnapshot<UserProfile?>> =
        store.observeDocuments(userId, LocalFinanceCollections.PROFILE).map { docs ->
            val value = docs.firstOrNull { it.documentId == userId }?.let(::decodeProfile)
            FinancialSnapshot(value, fromCache = false, pendingWrites = false)
        }

    override fun observeBudgets(userId: String): Flow<FinancialSnapshot<List<BudgetCategory>>> =
        store.observeDocuments(userId, LocalFinanceCollections.BUDGETS).map { docs ->
            FinancialSnapshot(
                docs.map(::decodeBudget).sortedBy { it.name.lowercase() },
                fromCache = false,
                pendingWrites = false,
            )
        }

    override fun observeReminders(userId: String): Flow<FinancialSnapshot<List<SubscriptionReminder>>> =
        store.observeDocuments(userId, LocalFinanceCollections.REMINDERS).map { docs ->
            FinancialSnapshot(
                docs.map(::decodeReminder).sortedWith(compareBy<SubscriptionReminder> { it.handled }.thenBy { it.dueDayOfMonth }),
                fromCache = false,
                pendingWrites = false,
            )
        }

    override fun observeTransactions(userId: String): Flow<FinancialSnapshot<List<SpendTransaction>>> =
        store.observeDocuments(userId, LocalFinanceCollections.TRANSACTIONS).map { docs ->
            FinancialSnapshot(
                docs.map(::decodeTransaction).sortedByDescending { it.occurredAtMillis },
                fromCache = false,
                pendingWrites = false,
            )
        }

    override fun observeSavingsGoals(userId: String): Flow<FinancialSnapshot<List<SavingsGoal>>> =
        store.observeDocuments(userId, LocalFinanceCollections.SAVINGS_GOALS).map { docs ->
            FinancialSnapshot(
                docs.map(::decodeSavingsGoal).sortedByDescending { it.progressFraction() },
                fromCache = false,
                pendingWrites = false,
            )
        }

    override fun observeDebts(userId: String): Flow<FinancialSnapshot<List<DebtItem>>> =
        store.observeDocuments(userId, LocalFinanceCollections.DEBTS).map { docs ->
            FinancialSnapshot(docs.map(::decodeDebt), fromCache = false, pendingWrites = false)
        }

    override fun observeImpulseItems(userId: String): Flow<FinancialSnapshot<List<ImpulseItem>>> =
        store.observeDocuments(userId, LocalFinanceCollections.IMPULSE_ITEMS).map { docs ->
            FinancialSnapshot(
                docs.map(::decodeImpulse).sortedByDescending { it.startedAtMillis },
                fromCache = false,
                pendingWrites = false,
            )
        }

    override fun observeCoachMessages(userId: String, limit: Long): Flow<CoachHistorySnapshot> =
        store.observeDocuments(userId, LocalFinanceCollections.COACH_MESSAGES).map { docs ->
            val entries = docs.map(::decodeCoachMessage)
                .sortedByDescending { it.sentAtMillis }
                .take(limit.coerceIn(1L, 500L).toInt())
                .sortedBy { it.sentAtMillis }
            CoachHistorySnapshot(entries, fromCache = false, pendingIds = emptySet())
        }

    override suspend fun ensureUserProfile(userId: String, displayName: String): Result<Unit> = guard {
        store.transact(userId) { tx ->
            if (tx.getDocument(LocalFinanceCollections.PROFILE, userId) == null) {
                val now = timestampNow()
                writeProfile(tx, UserProfile(
                    id = userId,
                    userId = userId,
                    displayName = displayName.trim().take(60),
                    monthlyIncome = 0.0,
                    incomeBaselineMonthly = 0.0,
                    sparkTokens = 25L,
                    totalTokensEarned = 25L,
                    totalImpulseSaved = 0.0,
                    activeAnimation = RewardAnimation.STARBURST.name,
                    unlockedAnimations = listOf(RewardAnimation.STARBURST.name),
                    lowStimMode = false,
                    focusMode = true,
                    personalHomeMode = "FOCUS",
                    showRewardFeedback = false,
                    defaultCoolingHours = 24L,
                    calmPalette = com.example.data.CalmPalette.SAGE.name,
                    themeMode = ThemeMode.SYSTEM.name,
                    dyslexiaSpacing = false,
                    textScaleLevel = 0L,
                    hapticsEnabled = true,
                    onboardingCompleted = false,
                    freshStartMillis = 0L,
                    freshStartResetsNumbers = false,
                    paydayCadence = PaydayCadence.MONTHLY.name,
                    showLoggingStrip = true,
                    showImpulseCard = true,
                    showSnapshotTrio = true,
                    showRecentMoments = true,
                    showSavingsReminderCard = true,
                    showStreakCalendar = true,
                    reserveBillsInSafeToSpend = true,
                    recentCheckInDays = emptyList(),
                    gentleRemindersEnabled = false,
                    taxAwareEnabled = false,
                    taxSetAsidePercent = 25.0,
                    canadianProvinceCode = "",
                    createdAt = now,
                    updatedAt = now,
                ))
            }
        }
    }

    override suspend fun updatePreferences(
        userId: String,
        monthlyIncome: Double?,
        incomeBaselineMonthly: Double?,
        lowStimMode: Boolean?,
        focusMode: Boolean?,
        defaultCoolingHours: Long?,
        calmPalette: com.example.data.CalmPalette?,
        themeMode: ThemeMode?,
        dyslexiaSpacing: Boolean?,
        textScaleLevel: Long?,
        hapticsEnabled: Boolean?,
        onboardingCompleted: Boolean?,
        freshStartMillis: Long?,
        freshStartResetsNumbers: Boolean?,
        paydayCadence: PaydayCadence?,
        showLoggingStrip: Boolean?,
        showImpulseCard: Boolean?,
        showSnapshotTrio: Boolean?,
        showRecentMoments: Boolean?,
        showSavingsReminderCard: Boolean?,
        showStreakCalendar: Boolean?,
        reserveBillsInSafeToSpend: Boolean?,
        recentCheckInDays: List<String>?,
        gentleRemindersEnabled: Boolean?,
        taxAwareEnabled: Boolean?,
        taxSetAsidePercent: Double?,
        canadianProvinceCode: String?,
        showRewardFeedback: Boolean?
    ): Result<Unit> = guard {
        store.transact(userId) { tx ->
            val existing = tx.profile(userId) ?: defaultProfile(userId, "Friend")
            if (monthlyIncome != null) {
                val cents = BudgetMoney.nonNegativeCents(monthlyIncome)
                require(cents <= 1_000_000_000L) { "Monthly budget must be between 0 and 10,000,000" }
            }
            if (incomeBaselineMonthly != null) {
                val cents = BudgetMoney.nonNegativeCents(incomeBaselineMonthly)
                require(cents <= 1_000_000_000L) { "Monthly income baseline must be between 0 and 10,000,000" }
            }
            if (defaultCoolingHours != null) require(defaultCoolingHours in 1L..168L) { "Cooling hours must be between 1 and 168" }
            if (textScaleLevel != null) require(textScaleLevel in 0L..2L) { "Text scale level must be 0..2" }
            if (freshStartMillis != null) require(freshStartMillis >= 0L) { "Fresh start millis must be non-negative" }
            if (canadianProvinceCode != null) {
                require(canadianProvinceCode.isEmpty() || CanadianProvince.fromCode(canadianProvinceCode) != null)
            }
            writeProfile(tx, existing.copy(
                monthlyIncome = monthlyIncome?.let { BudgetMoney.dollars(BudgetMoney.nonNegativeCents(it)) } ?: existing.monthlyIncome,
                incomeBaselineMonthly = incomeBaselineMonthly?.let { BudgetMoney.dollars(BudgetMoney.nonNegativeCents(it)) } ?: existing.incomeBaselineMonthly,
                lowStimMode = lowStimMode ?: existing.lowStimMode,
                focusMode = focusMode ?: existing.focusMode,
                personalHomeMode = focusMode?.let { if (it) "FOCUS" else "DETAIL" } ?: existing.personalHomeMode,
                showRewardFeedback = showRewardFeedback ?: existing.showRewardFeedback,
                defaultCoolingHours = defaultCoolingHours ?: existing.defaultCoolingHours,
                calmPalette = calmPalette?.name ?: existing.calmPalette,
                themeMode = themeMode?.name ?: existing.themeMode,
                dyslexiaSpacing = dyslexiaSpacing ?: existing.dyslexiaSpacing,
                textScaleLevel = textScaleLevel ?: existing.textScaleLevel,
                hapticsEnabled = hapticsEnabled ?: existing.hapticsEnabled,
                onboardingCompleted = onboardingCompleted ?: existing.onboardingCompleted,
                freshStartMillis = freshStartMillis ?: existing.freshStartMillis,
                freshStartResetsNumbers = freshStartResetsNumbers ?: existing.freshStartResetsNumbers,
                paydayCadence = paydayCadence?.name ?: existing.paydayCadence,
                showLoggingStrip = showLoggingStrip ?: existing.showLoggingStrip,
                showImpulseCard = showImpulseCard ?: existing.showImpulseCard,
                showSnapshotTrio = showSnapshotTrio ?: existing.showSnapshotTrio,
                showRecentMoments = showRecentMoments ?: existing.showRecentMoments,
                showSavingsReminderCard = showSavingsReminderCard ?: existing.showSavingsReminderCard,
                showStreakCalendar = showStreakCalendar ?: existing.showStreakCalendar,
                reserveBillsInSafeToSpend = reserveBillsInSafeToSpend ?: existing.reserveBillsInSafeToSpend,
                recentCheckInDays = recentCheckInDays?.map { it.trim().take(12) }?.filter { it.isNotEmpty() }?.distinct()?.takeLast(35) ?: existing.recentCheckInDays,
                gentleRemindersEnabled = gentleRemindersEnabled ?: existing.gentleRemindersEnabled,
                taxAwareEnabled = taxAwareEnabled ?: existing.taxAwareEnabled,
                taxSetAsidePercent = taxSetAsidePercent?.coerceIn(0.0, 60.0) ?: existing.taxSetAsidePercent,
                canadianProvinceCode = canadianProvinceCode ?: existing.canadianProvinceCode,
                updatedAt = timestampNow(),
            ))
        }
    }

    override suspend fun awardTokens(userId: String, deltaTokens: Long, extraImpulseSaved: Double): Result<Unit> = guard {
        require(deltaTokens >= 0L) { "Delta tokens must be non-negative" }
        require(extraImpulseSaved >= 0.0) { "Impulse saved must be non-negative" }
        store.transact(userId) { tx ->
            val profile = tx.profile(userId) ?: defaultProfile(userId, "Friend")
            writeProfile(tx, profile.copy(
                sparkTokens = profile.sparkTokens + deltaTokens,
                totalTokensEarned = profile.totalTokensEarned + deltaTokens,
                totalImpulseSaved = if (extraImpulseSaved > 0.0) profile.totalImpulseSaved + extraImpulseSaved else profile.totalImpulseSaved,
                updatedAt = timestampNow(),
            ))
        }
    }

    override suspend fun unlockAndEquipAnimation(userId: String, animation: RewardAnimation, currentProfile: UserProfile): Result<Unit> = guard {
        store.transact(userId) { tx ->
            val profile = tx.profile(userId) ?: currentProfile
            val alreadyUnlocked = profile.unlockedAnimations.contains(animation.name)
            val newBalance = if (alreadyUnlocked) profile.sparkTokens else {
                require(profile.sparkTokens >= animation.costTokens) { "Need ${animation.costTokens} Spark Tokens to unlock ${animation.title}" }
                profile.sparkTokens - animation.costTokens
            }
            val newUnlocked = if (alreadyUnlocked) profile.unlockedAnimations else (profile.unlockedAnimations + animation.name).distinct().take(10)
            writeProfile(tx, profile.copy(sparkTokens = newBalance, activeAnimation = animation.name, unlockedAnimations = newUnlocked, updatedAt = timestampNow()))
        }
    }

    override suspend fun addBudgetCategory(userId: String, name: String, iconKey: String, colorKey: String, monthlyLimit: Double): Result<String> = guard {
        val cleanName = name.trim().take(40)
        require(cleanName.isNotEmpty()) { "Bucket name cannot be empty" }
        val limitCents = BudgetMoney.positiveCents(monthlyLimit)
        require(limitCents <= 100_000_000L) { "Limit must be positive" }
        val id = LocalFinanceStore.newDocumentId()
        val now = timestampNow()
        store.transact(userId) { tx ->
            writeBudget(tx, BudgetCategory(
                id = id,
                userId = userId,
                name = cleanName,
                iconKey = iconKey.trim().ifEmpty { "groceries" }.take(30),
                colorKey = colorKey.trim().ifEmpty { "sage" }.take(20),
                monthlyLimit = BudgetMoney.dollars(limitCents),
                createdAt = now,
                updatedAt = now,
            ))
        }
        id
    }

    override suspend fun seedCalmStarterBuckets(userId: String): Result<Unit> = guard {
        val french = java.util.Locale.getDefault().language == "fr"
        val starters = listOf(
            Triple(if (french) "Essentiels et factures" else "Essentials & Bills", "home", 1100.0) to "sage",
            Triple(if (french) "Épicerie et alimentation" else "Groceries & Food", "groceries", 450.0) to "honey",
            Triple(if (french) "Plaisir et dopamine" else "Fun & Dopamine", "sparkles", 200.0) to "lavender",
            Triple(if (french) "Santé et soins" else "Health & Care", "heart", 150.0) to "terracotta",
            Triple(if (french) "Réserve flexible" else "Flexible Buffer", "umbrella", 200.0) to "sage"
        )
        store.transact(userId) { tx ->
            starters.forEach { (triple, color) ->
                val now = timestampNow()
                writeBudget(tx, BudgetCategory(
                    id = LocalFinanceStore.newDocumentId(), userId = userId, name = triple.first,
                    iconKey = triple.second, colorKey = color, monthlyLimit = triple.third,
                    createdAt = now, updatedAt = now,
                ))
            }
        }
    }

    override suspend fun updateBudgetLimit(userId: String, budgetId: String, monthlyLimit: Double): Result<Unit> = guard {
        require(budgetId.isNotBlank()) { "Budget ID is required" }
        val limitCents = BudgetMoney.positiveCents(monthlyLimit)
        require(limitCents <= 100_000_000L) { "Limit must be positive" }
        store.transact(userId) { tx ->
            val budget = tx.budget(budgetId) ?: throw IllegalStateException("Budget no longer exists.")
            writeBudget(tx, budget.copy(monthlyLimit = BudgetMoney.dollars(limitCents), updatedAt = timestampNow()))
        }
    }

    override suspend fun transferBudgetBetweenBuckets(userId: String, fromBucket: BudgetCategory, toBucket: BudgetCategory, amount: Double): Result<Unit> = guard {
        require(fromBucket.id.isNotBlank() && toBucket.id.isNotBlank()) { "Both buckets must be valid." }
        require(fromBucket.id != toBucket.id) { "Pick two different buckets to transfer between." }
        val moved = BudgetMoney.positiveCents(amount)
        store.transact(userId) { tx ->
            val from = tx.budget(fromBucket.id) ?: throw IllegalStateException("Source bucket no longer exists.")
            val to = tx.budget(toBucket.id) ?: throw IllegalStateException("Receiving bucket no longer exists.")
            val fromCents = BudgetMoney.cents(from.monthlyLimit)
            val toCents = BudgetMoney.cents(to.monthlyLimit)
            require(fromCents - moved >= 1L) { "Leave at least one cent in the source bucket." }
            require(toCents <= 100_000_000L - moved) { "The receiving bucket would exceed its limit." }
            writeBudget(tx, from.copy(monthlyLimit = BudgetMoney.dollars(fromCents - moved), updatedAt = timestampNow()))
            writeBudget(tx, to.copy(monthlyLimit = BudgetMoney.dollars(toCents + moved), updatedAt = timestampNow()))
        }
    }

    override suspend fun deleteBudgetCategory(userId: String, budgetId: String): Result<Unit> = guard {
        require(budgetId.isNotBlank()) { "Budget ID is required" }
        store.transact(userId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.BUDGETS, budgetId)
        }
    }

    override suspend fun addTransaction(
        userId: String,
        title: String,
        amount: Double,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        occurredAtMillis: Long,
        entryType: TransactionEntryType,
        isPreTaxIncome: Boolean,
        isTaxDeductible: Boolean,
        taxCategory: String?,
        accountId: String?,
        recurringRuleId: String?,
        recurringPeriodKey: String?,
        recurringNextDueAtMillis: Long?,
        recurringExpectedDueAtMillis: Long?,
        accountBalanceDeltaOverrideCents: Long?
    ): Result<String> = guard {
        val cleanTitle = title.trim().take(80)
        require(cleanTitle.isNotEmpty()) { "Title cannot be empty" }
        val amountCents = BudgetMoney.positiveCents(amount)
        require(amountCents <= 100_000_000L) { "Amount must be positive" }
        val exactAmount = BudgetMoney.dollars(amountCents)
        val safeOccurredAt = occurredAtMillis.takeIf { it > 0L } ?: System.currentTimeMillis()
        val id = LocalFinanceStore.newDocumentId()
        val cleanNote = note?.trim()?.take(200)?.takeIf { it.isNotEmpty() }
        val cleanTaxCat = if (isTaxDeductible) taxCategory?.trim()?.take(40)?.takeIf { it.isNotEmpty() } else null
        val cleanCategoryId = categoryId.ifBlank { "general" }.take(128)
        val cleanCategoryName = categoryName.trim().ifEmpty { "General" }.take(40)
        store.transact(userId) { tx ->
            require(tx.getDocument(LocalFinanceCollections.TRANSACTIONS, id) == null) { "This entry already exists." }
            val account = accountId?.takeIf { it.isNotBlank() }?.let { accountIdClean ->
                tx.cashAccount(accountIdClean) ?: throw IllegalStateException("Selected account no longer exists.")
            }
            val recurring = recurringRuleId?.takeIf { it.isNotBlank() }?.let { ruleId ->
                val rule = tx.recurringRule(ruleId) ?: throw IllegalStateException("Schedule no longer exists.")
                require(rule.active) { "This schedule is paused." }
                require(!recurringPeriodKey.isNullOrBlank()) { "Schedule period is required." }
                require(recurringExpectedDueAtMillis != null && rule.nextDueAtMillis == recurringExpectedDueAtMillis) {
                    "This schedule changed. Review it again."
                }
                require(rule.title == cleanTitle && rule.amount == exactAmount && rule.entryType == entryType.name &&
                    rule.categoryId == cleanCategoryId && rule.categoryName == cleanCategoryName && rule.accountId == accountId.orEmpty()) {
                    "This schedule changed. Review it again."
                }
                require(rule.lastLoggedPeriodKey != recurringPeriodKey) { "This scheduled occurrence was already logged." }
                rule
            }
            val requestedAccountDelta = account?.let { accountBalanceDeltaOverrideCents ?: transactionAccountBalanceDeltaCents(it, exactAmount, entryType) }
            val accountDelta = if (account != null && safeOccurredAt > account.lastReconciledAtMillis) {
                requestedAccountDelta
            } else {
                null
            }
            val now = timestampNow()
            writeTransaction(tx, SpendTransaction(
                id = id,
                userId = userId,
                title = cleanTitle,
                amount = exactAmount,
                categoryId = cleanCategoryId,
                categoryName = cleanCategoryName,
                moodTag = moodTag.name,
                note = cleanNote,
                occurredAtMillis = safeOccurredAt,
                entryType = entryType.name,
                isPreTaxIncome = entryType == TransactionEntryType.INCOME && isPreTaxIncome,
                isTaxDeductible = entryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                taxCategory = cleanTaxCat,
                accountId = accountId?.takeIf { it.isNotBlank() },
                accountBalanceDeltaCents = accountDelta,
                createdAt = now,
                updatedAt = now,
            ))
            if (account != null && accountDelta != null) {
                writeCashAccount(tx, account.copy(
                    balance = BudgetMoney.dollars(BudgetMoney.signedCents(account.balance) + accountDelta),
                    updatedAt = now,
                ))
            }
            if (recurring != null && recurringPeriodKey != null) {
                writeRecurringRule(tx, recurring.copy(
                    lastLoggedPeriodKey = recurringPeriodKey,
                    nextDueAtMillis = (recurringNextDueAtMillis ?: System.currentTimeMillis()).coerceAtLeast(1L),
                    updatedAt = now,
                ))
            }
        }
        id
    }

    override suspend fun updateTransaction(
        userId: String,
        transactionId: String,
        title: String,
        amount: Double,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType,
        isPreTaxIncome: Boolean,
        isTaxDeductible: Boolean,
        taxCategory: String?,
        occurredAtMillis: Long?
    ): Result<Unit> = guard {
        val cleanTitle = title.trim().take(80)
        require(transactionId.isNotBlank()) { "Transaction ID is required" }
        require(cleanTitle.isNotEmpty()) { "Title cannot be empty" }
        val amountCents = BudgetMoney.positiveCents(amount)
        require(amountCents <= 100_000_000L) { "Amount must be positive" }
        val exactAmount = BudgetMoney.dollars(amountCents)
        val cleanNote = note?.trim()?.take(200)?.takeIf { it.isNotEmpty() }
        val cleanTaxCat = if (isTaxDeductible && entryType == TransactionEntryType.EXPENSE) taxCategory?.trim()?.take(40)?.takeIf { it.isNotEmpty() } else null
        store.transact(userId) { tx ->
            val existing = tx.transaction(transactionId) ?: throw IllegalStateException("This entry no longer exists.")
            val account = existing.accountId?.takeIf { it.isNotBlank() }?.let { tx.cashAccount(it) }
            val transferAccount = existing.transferToAccountId?.takeIf { it.isNotBlank() }?.let { tx.cashAccount(it) }
            val now = timestampNow()
            var nextDelta = existing.accountBalanceDeltaCents
            if (!existing.transferToAccountId.isNullOrBlank()) {
                require(existing.entryType == TransactionEntryType.TRANSFER.name && entryType == TransactionEntryType.TRANSFER) {
                    "Linked card payments must stay transfers. Reverse or reconcile the payment instead."
                }
                require(account != null && transferAccount != null) {
                    "A linked payment account is missing. Reconcile it manually instead of editing."
                }
                val accountState = planEditedTransactionAccountState(account, existing, exactAmount, entryType, occurredAtMillis)
                val transferState = planEditedTransactionAccountState(transferAccount, existing, exactAmount, entryType, occurredAtMillis)
                require(accountState.nextDeltaCents == transferState.nextDeltaCents) {
                    "This payment crosses different reconciliation dates. Reconcile the accounts instead of editing it."
                }
                nextDelta = accountState.nextDeltaCents
                accountState.nextBalance?.let { balance ->
                    writeCashAccount(tx, account.copy(balance = balance, updatedAt = now))
                }
                transferState.nextBalance?.let { balance ->
                    writeCashAccount(tx, transferAccount.copy(balance = balance, updatedAt = now))
                }
            } else if (account != null) {
                val accountState = planEditedTransactionAccountState(account, existing, exactAmount, entryType, occurredAtMillis)
                nextDelta = accountState.nextDeltaCents
                accountState.nextBalance?.let { balance ->
                    writeCashAccount(tx, account.copy(balance = balance, updatedAt = now))
                }
            }
            writeTransaction(tx, existing.copy(
                title = cleanTitle,
                amount = exactAmount,
                categoryId = categoryId.ifBlank { "general" }.take(128),
                categoryName = categoryName.trim().ifEmpty { "General" }.take(40),
                moodTag = moodTag.name,
                note = cleanNote,
                occurredAtMillis = occurredAtMillis?.takeIf { it > 0L } ?: existing.occurredAtMillis,
                entryType = entryType.name,
                isPreTaxIncome = entryType == TransactionEntryType.INCOME && isPreTaxIncome,
                isTaxDeductible = entryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                taxCategory = cleanTaxCat,
                accountBalanceDeltaCents = nextDelta,
                updatedAt = now,
            ))
        }
    }

    override suspend fun deleteTransaction(userId: String, transactionId: String): Result<Unit> = guard {
        require(transactionId.isNotBlank()) { "Transaction ID is required" }
        store.transact(userId) { tx ->
            val existing = tx.transaction(transactionId) ?: throw IllegalStateException("This entry no longer exists.")
            val account = existing.accountId?.takeIf { it.isNotBlank() }?.let { tx.cashAccount(it) }
            val transferAccount = existing.transferToAccountId?.takeIf { it.isNotBlank() }?.let { tx.cashAccount(it) }
            val now = timestampNow()
            tx.deleteDocument(LocalFinanceCollections.TRANSACTIONS, transactionId)
            val delta = existing.accountBalanceDeltaCents
            if (!existing.transferToAccountId.isNullOrBlank()) {
                require(account != null && transferAccount != null) {
                    "A linked payment account is missing. Reconcile it manually instead of deleting."
                }
                val accountHasEffect = transactionHasPostReconciliationBalanceEffect(account, existing)
                val transferHasEffect = transactionHasPostReconciliationBalanceEffect(transferAccount, existing)
                require(accountHasEffect == transferHasEffect) {
                    "This payment crosses different reconciliation dates. Reconcile the accounts instead of deleting it."
                }
                if (accountHasEffect && delta != null) {
                    writeCashAccount(tx, account.copy(balance = reverseTransactionAccountDelta(account, delta), updatedAt = now))
                    writeCashAccount(tx, transferAccount.copy(balance = reverseTransactionAccountDelta(transferAccount, delta), updatedAt = now))
                }
            } else if (account != null && delta != null && transactionHasPostReconciliationBalanceEffect(account, existing)) {
                writeCashAccount(tx, account.copy(balance = reverseTransactionAccountDelta(account, delta), updatedAt = now))
            }
        }
    }

    override suspend fun addSavingsGoal(
        userId: String,
        name: String,
        iconKey: String,
        targetAmount: Double,
        initialAmount: Double,
        targetDateMillis: Long
    ): Result<String> = guard {
        val cleanName = name.trim().take(60)
        require(cleanName.isNotEmpty()) { "Goal name cannot be empty" }
        val targetCents = BudgetMoney.positiveCents(targetAmount)
        require(targetCents <= 1_000_000_000L) { "Target must be positive" }
        val initialCents = BudgetMoney.nonNegativeCents(initialAmount)
        require(initialCents <= targetCents) { "Starting savings cannot exceed the goal target." }
        val pct = ((initialCents * 100L) / targetCents).toInt()
        val initialMilestone = when {
            pct >= 100 -> 100L
            pct >= 75 -> 75L
            pct >= 50 -> 50L
            pct >= 25 -> 25L
            else -> 0L
        }
        val id = LocalFinanceStore.newDocumentId()
        val now = timestampNow()
        store.transact(userId) { tx ->
            writeSavingsGoal(tx, SavingsGoal(
                id = id, userId = userId, name = cleanName,
                iconKey = iconKey.trim().ifEmpty { "savings" }.take(30),
                targetAmount = BudgetMoney.dollars(targetCents), currentAmount = BudgetMoney.dollars(initialCents),
                highestMilestonePct = initialMilestone, targetDateMillis = targetDateMillis.coerceAtLeast(0L),
                createdAt = now, updatedAt = now,
            ))
        }
        id
    }

    override suspend fun contributeToSavingsGoal(userId: String, goal: SavingsGoal, depositAmount: Double): Result<Long> = guard {
        require(goal.id.isNotBlank()) { "Goal ID is required" }
        val deposit = BudgetMoney.positiveCents(depositAmount)
        require(deposit <= 100_000_000L)
        store.transact(userId) { tx ->
            val latest = tx.savingsGoal(goal.id) ?: throw IllegalStateException("Savings goal no longer exists.")
            val current = BudgetMoney.cents(latest.currentAmount)
            val target = BudgetMoney.cents(latest.targetAmount)
            require(current <= 1_000_000_000L - deposit) { "Deposit would exceed the savings limit." }
            val updated = current + deposit
            val reached = milestone(updated, target)
            val previous = latest.highestMilestonePct
            writeSavingsGoal(tx, latest.copy(
                currentAmount = BudgetMoney.dollars(updated),
                highestMilestonePct = maxOf(previous, reached),
                updatedAt = timestampNow(),
            ))
            if (reached > previous) reached else 0L
        }
    }

    override suspend fun revertSavingsContribution(userId: String, goalId: String, amountToSubtract: Double): Result<Unit> = guard {
        val subtract = BudgetMoney.positiveCents(amountToSubtract)
        store.transact(userId) { tx ->
            val latest = tx.savingsGoal(goalId) ?: throw IllegalStateException("Savings goal no longer exists.")
            val current = BudgetMoney.cents(latest.currentAmount)
            val target = BudgetMoney.cents(latest.targetAmount)
            require(current >= subtract) { "Savings balance has changed; this undo cannot be applied." }
            val updated = current - subtract
            writeSavingsGoal(tx, latest.copy(
                currentAmount = BudgetMoney.dollars(updated),
                highestMilestonePct = milestone(updated, target),
                updatedAt = timestampNow(),
            ))
        }
    }

    override suspend fun deleteSavingsGoal(userId: String, goalId: String): Result<Unit> = guard {
        require(goalId.isNotBlank()) { "Goal ID is required" }
        store.transact(userId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.SAVINGS_GOALS, goalId)
        }
    }

    override suspend fun addDebt(
        userId: String,
        name: String,
        originalBalance: Double,
        currentBalance: Double,
        aprPercent: Double,
        minimumPayment: Double,
        dueDayOfMonth: Long
    ): Result<String> = guard {
        val cleanName = name.trim().take(60)
        require(cleanName.isNotEmpty()) { "Debt name cannot be empty" }
        val originalCents = BudgetMoney.positiveCents(originalBalance)
        require(originalCents <= 1_000_000_000L) { "Balance must be positive" }
        val currentCents = BudgetMoney.nonNegativeCents(currentBalance)
        require(currentCents <= originalCents) { "Current balance cannot exceed the original balance." }
        val minCents = BudgetMoney.nonNegativeCents(minimumPayment)
        require(minCents <= 100_000_000L) { "Minimum payment is too large." }
        val id = LocalFinanceStore.newDocumentId()
        val now = timestampNow()
        val safeCurrent = BudgetMoney.dollars(currentCents)
        store.transact(userId) { tx ->
            writeDebt(tx, DebtItem(
                id = id, userId = userId, name = cleanName,
                originalBalance = BudgetMoney.dollars(originalCents), currentBalance = safeCurrent,
                aprPercent = aprPercent.coerceIn(0.0, 100.0), minimumPayment = BudgetMoney.dollars(minCents),
                dueDayOfMonth = dueDayOfMonth.coerceIn(1L, 31L), paidOff = safeCurrent <= 0.0,
                createdAt = now, updatedAt = now,
            ))
        }
        id
    }

    override suspend fun logDebtPayment(
        userId: String,
        debt: DebtItem,
        paymentAmount: Double,
        fromAccountId: String?,
        budgetCategoryId: String?,
        budgetCategoryName: String?,
        balanceReductionAmount: Double?
    ): Result<DebtPaymentOutcome> = guard {
        require(debt.id.isNotBlank()) { "Debt ID is required" }
        val paid = BudgetMoney.positiveCents(paymentAmount)
        require(paid <= 100_000_000L)
        val requestedReduction = balanceReductionAmount?.let { BudgetMoney.nonNegativeCents(it) }
        val reduction = PersonalCashPlan.debtReductionCents(paid, requestedReduction)
        val cleanAccountId = fromAccountId?.trim()?.takeIf { it.isNotEmpty() }
        val cleanBudgetId = budgetCategoryId?.trim()?.takeIf { it.isNotEmpty() }
        val cleanBudgetName = budgetCategoryName?.trim()?.takeIf { it.isNotEmpty() }
        val hasBudget = cleanBudgetId != null && cleanBudgetName != null
        val transactionId = LocalFinanceStore.newDocumentId()
        val paidMonthKey = currentCalendarMonthKey()
        store.transact(userId) { tx ->
            val latest = tx.debt(debt.id) ?: throw IllegalStateException("Debt no longer exists.")
            val current = BudgetMoney.cents(latest.currentBalance)
            require(reduction <= current) { "Balance reduction exceeds the latest debt balance. Review the amount." }
            val account = cleanAccountId?.let {
                val loaded = tx.cashAccount(it) ?: throw IllegalStateException("Selected account no longer exists.")
                require(!loaded.parsedType().isLiability) { "Choose a chequing, savings, or cash account to pay this debt." }
                loaded
            }
            val updatedAccountCents = account?.let {
                val nextCents = BudgetMoney.signedCents(it.balance) - paid
                require(abs(nextCents) <= 1_000_000_000L) { "Account balance is too large." }
                nextCents
            }
            val updated = current - reduction
            val now = timestampNow()
            writeDebt(tx, latest.copy(
                currentBalance = BudgetMoney.dollars(updated), paidOff = updated == 0L,
                lastPaidMonthKey = paidMonthKey, updatedAt = now,
            ))
            if (account != null && updatedAccountCents != null) {
                writeCashAccount(tx, account.copy(balance = BudgetMoney.dollars(updatedAccountCents), updatedAt = now))
            }
            writeTransaction(tx, SpendTransaction(
                id = transactionId, userId = userId, title = "Debt payment: ${latest.name}".take(80),
                amount = BudgetMoney.dollars(paid),
                categoryId = if (hasBudget) cleanBudgetId.take(128) else "transfer",
                categoryName = if (hasBudget) cleanBudgetName.take(40) else "Transfer",
                moodTag = MoodTag.PLANNED.name, note = "Logged from Debt Plan", occurredAtMillis = System.currentTimeMillis(),
                entryType = (if (hasBudget) TransactionEntryType.EXPENSE else TransactionEntryType.TRANSFER).name,
                isPreTaxIncome = false, isTaxDeductible = false,
                accountId = cleanAccountId, accountBalanceDeltaCents = if (cleanAccountId != null) -paid else null,
                linkedDebtId = debt.id, debtBalanceReductionCents = reduction,
                createdAt = now, updatedAt = now,
            ))
            DebtPaymentOutcome(
                paidOff = updated == 0L,
                createdTransactionId = transactionId,
                previousLastPaidMonthKey = latest.lastPaidMonthKey,
                balanceReductionAmount = BudgetMoney.dollars(reduction),
            )
        }
    }

    override suspend fun recordDebtStatement(
        userId: String,
        debt: DebtItem,
        statementClosedEpochDay: Long,
        statementDueEpochDay: Long,
        minimumPayment: Double
    ): Result<Unit> = guard {
        require(debt.id.isNotBlank()) { "Debt ID is required" }
        val todayEpochDay = java.time.LocalDate.now().toEpochDay()
        require(statementClosedEpochDay in 10_957L..todayEpochDay) { "Statement close date must be today or earlier." }
        require(statementDueEpochDay > statementClosedEpochDay && statementDueEpochDay <= statementClosedEpochDay + 90L) {
            "Statement due date must be within 90 days after the closing date."
        }
        val minCents = BudgetMoney.nonNegativeCents(minimumPayment)
        require(minCents <= 100_000_000L) { "Minimum payment must be valid." }
        store.transact(userId) { tx ->
            val latest = tx.debt(debt.id) ?: throw IllegalStateException("Debt no longer exists.")
            writeDebt(tx, latest.copy(
                statementClosedEpochDay = statementClosedEpochDay,
                statementDueEpochDay = statementDueEpochDay,
                minimumPayment = BudgetMoney.dollars(minCents),
                updatedAt = timestampNow(),
            ))
        }
    }

    override suspend fun revertDebtPayment(
        userId: String,
        debtId: String,
        amountToAddBack: Double,
        linkedTransactionId: String?,
        previousLastPaidMonthKey: String
    ): Result<Unit> = guard {
        val add = BudgetMoney.nonNegativeCents(amountToAddBack)
        store.transact(userId) { tx ->
            val latest = tx.debt(debtId) ?: throw IllegalStateException("Debt no longer exists.")
            val current = BudgetMoney.cents(latest.currentBalance)
            require(current <= 1_000_000_000L - add) { "Undo would exceed the debt balance limit." }
            val linkedTx = linkedTransactionId?.trim()?.takeIf { it.isNotEmpty() }?.let { tx.transaction(it) }
            val linkedAccount = linkedTx?.accountId?.takeIf { it.isNotBlank() }?.let { tx.cashAccount(it) }
            val updated = current + add
            val now = timestampNow()
            writeDebt(tx, latest.copy(
                currentBalance = BudgetMoney.dollars(updated), paidOff = updated == 0L,
                lastPaidMonthKey = previousLastPaidMonthKey.take(10), updatedAt = now,
            ))
            if (linkedTransactionId != null) tx.deleteDocument(LocalFinanceCollections.TRANSACTIONS, linkedTransactionId)
            val linkedDelta = linkedTx?.accountBalanceDeltaCents
            if (linkedAccount != null && linkedDelta != null) {
                writeCashAccount(tx, linkedAccount.copy(balance = reverseTransactionAccountDelta(linkedAccount, linkedDelta), updatedAt = now))
            }
        }
    }

    override suspend fun deleteDebt(userId: String, debtId: String): Result<Unit> = guard {
        require(debtId.isNotBlank()) { "Debt ID is required" }
        store.transact(userId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.DEBTS, debtId)
        }
    }

    override suspend fun createImpulsePause(
        userId: String,
        itemName: String,
        estimatedPrice: Double,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long,
        startedAtMillis: Long?,
        unlockAtMillis: Long?,
        status: ImpulseStatus
    ): Result<String> = guard {
        val cleanName = itemName.trim().take(80)
        val r1 = reasonOne.trim().take(160)
        val r2 = reasonTwo.trim().take(160)
        val r3 = reasonThree.trim().take(160)
        val safeHours = coolingHours.coerceIn(1L, 168L)
        require(cleanName.isNotEmpty()) { "Item name cannot be empty" }
        val priceCents = BudgetMoney.positiveCents(estimatedPrice)
        require(priceCents <= 100_000_000L) { "Estimated price must be positive" }
        require(r1.isNotEmpty() && r2.isNotEmpty() && r3.isNotEmpty()) {
            "Please enter all three reasons before starting the cooling timer"
        }
        val nowMillis = startedAtMillis?.takeIf { it > 0L } ?: System.currentTimeMillis()
        val unlockAt = unlockAtMillis?.takeIf { it > 0L } ?: (nowMillis + safeHours * 3_600_000L)
        val id = LocalFinanceStore.newDocumentId()
        val now = timestampNow()
        store.transact(userId) { tx ->
            writeImpulse(tx, ImpulseItem(
                id = id, userId = userId, itemName = cleanName,
                estimatedPrice = BudgetMoney.dollars(priceCents),
                categoryName = categoryName.trim().ifEmpty { "Fun & Dopamine" }.take(40),
                reasonOne = r1, reasonTwo = r2, reasonThree = r3,
                coolingHours = safeHours, startedAtMillis = nowMillis, unlockAtMillis = unlockAt,
                status = status.name, createdAt = now, updatedAt = now,
            ))
        }
        id
    }

    override suspend fun resolveImpulseItem(userId: String, impulseId: String, newStatus: ImpulseStatus): Result<Unit> = guard {
        require(impulseId.isNotBlank()) { "Impulse ID is required" }
        require(newStatus == ImpulseStatus.RESISTED || newStatus == ImpulseStatus.PURCHASED) {
            "Terminal status must be RESISTED or PURCHASED"
        }
        store.transact(userId) { tx ->
            val item = tx.impulse(impulseId) ?: throw IllegalStateException("Impulse item no longer exists.")
            writeImpulse(tx, item.copy(status = newStatus.name, updatedAt = timestampNow()))
        }
    }

    override suspend fun extendImpulseCooling(userId: String, item: ImpulseItem, additionalHours: Long): Result<Unit> = guard {
        require(item.id.isNotBlank()) { "Impulse ID is required" }
        val newHours = (item.coolingHours + additionalHours).coerceIn(1L, 168L)
        val newUnlock = maxOf(item.unlockAtMillis, System.currentTimeMillis()) + additionalHours * 3_600_000L
        store.transact(userId) { tx ->
            val latest = tx.impulse(item.id) ?: throw IllegalStateException("Impulse item no longer exists.")
            writeImpulse(tx, latest.copy(coolingHours = newHours, unlockAtMillis = newUnlock, updatedAt = timestampNow()))
        }
    }

    override suspend fun deleteImpulseItem(userId: String, impulseId: String): Result<Unit> = guard {
        require(impulseId.isNotBlank()) { "Impulse ID is required" }
        store.transact(userId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.IMPULSE_ITEMS, impulseId)
        }
    }

    override suspend fun addSubscriptionReminder(
        userId: String,
        name: String,
        amount: Double,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long,
        handled: Boolean,
        lastHandledMonthKey: String
    ): Result<String> = guard {
        val cleanName = name.trim().take(60)
        require(cleanName.isNotEmpty()) { "Reminder name cannot be empty" }
        require(amount in 0.0..1_000_000.0) { "Amount must be non-negative" }
        val id = LocalFinanceStore.newDocumentId()
        val now = timestampNow()
        store.transact(userId) { tx ->
            writeReminder(tx, SubscriptionReminder(
                id = id, userId = userId, name = cleanName, amount = amount,
                dueDayOfMonth = dueDayOfMonth.coerceIn(1L, 31L), isFreeTrial = isFreeTrial,
                trialEndMillis = trialEndMillis.coerceAtLeast(0L), handled = handled,
                lastHandledMonthKey = lastHandledMonthKey.take(10), createdAt = now, updatedAt = now,
            ))
        }
        id
    }

    override suspend fun handleBill(
        userId: String,
        reminder: SubscriptionReminder,
        logExpense: Boolean,
        categoryId: String,
        categoryName: String
    ): Result<BillHandlingResult> = guard {
        require(reminder.id.isNotBlank())
        val nowMillis = System.currentTimeMillis()
        val month = currentCalendarMonthKey(nowMillis)
        store.transact(userId) { tx ->
            val current = tx.reminder(reminder.id) ?: throw IllegalStateException("Reminder no longer exists")
            if (current.isHandledForMonth(month)) return@transact BillHandlingResult(false)
            check(current.name == reminder.name && current.amount == reminder.amount &&
                current.dueDayOfMonth == reminder.dueDayOfMonth && current.isFreeTrial == reminder.isFreeTrial &&
                current.trialEndMillis == reminder.trialEndMillis) { "Reminder changed; review it again" }
            var expense: SpendTransaction? = null
            if (logExpense) {
                require(!current.isFreeTrial && current.amount > 0.0 && current.amount <= 1_000_000.0)
                val id = LocalFinanceStore.newDocumentId()
                val now = timestampNow()
                val item = SpendTransaction(
                    id = id, userId = userId, title = current.name.trim().take(80),
                    amount = current.amount, categoryId = categoryId.ifBlank { "general" }.take(128),
                    categoryName = categoryName.trim().ifEmpty { "General" }.take(40),
                    moodTag = MoodTag.ESSENTIAL.name, note = "Payment recorded from bill reminder",
                    occurredAtMillis = nowMillis, entryType = TransactionEntryType.EXPENSE.name,
                    isPreTaxIncome = false, isTaxDeductible = false, createdAt = now, updatedAt = now,
                )
                expense = item
                writeTransaction(tx, item)
            }
            writeReminder(tx, current.copy(handled = true, lastHandledMonthKey = month, updatedAt = timestampNow()))
            BillHandlingResult(true, expense)
        }
    }

    override suspend fun setReminderHandled(userId: String, reminderId: String, handled: Boolean): Result<Unit> = guard {
        require(reminderId.isNotBlank()) { "Reminder ID is required" }
        val monthKey = if (handled) currentCalendarMonthKey() else ""
        store.transact(userId) { tx ->
            val reminder = tx.reminder(reminderId) ?: throw IllegalStateException("Reminder no longer exists.")
            writeReminder(tx, reminder.copy(handled = handled, lastHandledMonthKey = monthKey, updatedAt = timestampNow()))
        }
    }

    override suspend fun deleteSubscriptionReminder(userId: String, reminderId: String): Result<Unit> = guard {
        require(reminderId.isNotBlank()) { "Reminder ID is required" }
        store.transact(userId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.REMINDERS, reminderId)
        }
    }

    override suspend fun addCoachMessage(
        userId: String,
        isUser: Boolean,
        text: String,
        actionType: CoachActionType?,
        actionTitle: String?,
        actionAmount: Double?,
        actionCategory: String?,
        sentAtMillis: Long,
        messageId: String?
    ): Result<String> = guard {
        val cleanText = text.trim().take(4000)
        require(cleanText.isNotEmpty()) { "Chat message cannot be empty" }
        val id = messageId ?: LocalFinanceStore.newDocumentId()
        require(id.isNotBlank() && '/' !in id) { "Invalid Coach message ID" }
        val validAction = !isUser && actionType != null && actionAmount != null &&
            exactCoachCents(actionAmount) != null && !actionTitle.isNullOrBlank() &&
            actionTitle.length <= 80 && !actionCategory.isNullOrBlank() && actionCategory.length <= 40
        val now = timestampNow()
        val proposed = CoachChatEntry(
            id = id, userId = userId, isUser = isUser, text = cleanText,
            actionType = if (validAction) actionType.name else null,
            actionTitle = if (validAction) actionTitle.trim() else null,
            actionAmount = if (validAction) actionAmount else null,
            actionCategory = if (validAction) actionCategory.trim() else null,
            actionExecuted = false,
            sentAtMillis = sentAtMillis.coerceAtLeast(1L),
            createdAt = now, updatedAt = now,
        )
        store.transact(userId) { tx ->
            val existing = tx.coachMessage(id)
            if (existing != null) {
                require(existing.copy(createdAt = null, updatedAt = null, actionExecuted = false) ==
                    proposed.copy(createdAt = null, updatedAt = null, actionExecuted = false)) {
                    "Coach message ID is already in use."
                }
            } else {
                writeCoachMessage(tx, proposed)
            }
        }
        id
    }

    override suspend fun confirmCoachAction(userId: String, confirmation: CoachConfirmation): Result<CoachActionReceipt> = guard {
        val draft = confirmation.validate()
        val actionId = "coach_${draft.messageId}"
        val nowMillis = System.currentTimeMillis()
        store.transact(userId) { tx ->
            val message = tx.coachMessage(draft.messageId)
            require(message != null && !message.isUser && message.actionType == draft.type.name &&
                message.actionTitle == draft.title && message.actionCategory == draft.proposedCategory &&
                message.actionAmount?.let(::exactCoachCents) == draft.amountCents) {
                "This Coach action is no longer available."
            }
            check(!message.actionExecuted) { "This Coach action was already confirmed." }

            var savingsMajor = 0L
            var savingsGoalCents: Long? = null
            var reward = when (draft.type) {
                CoachActionType.LOG_SPEND -> 15L
                CoachActionType.SAVINGS_DEPOSIT -> 20L
                CoachActionType.IMPULSE_PAUSE -> 30L
                else -> 0L
            }
            val profile = if (reward > 0 || draft.type == CoachActionType.IMPULSE_PAUSE || draft.type == CoachActionType.UPDATE_MONTHLY_BUDGET) tx.profile(userId) else null
            val target = draft.target
            val category = if (draft.type in listOf(CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE)) {
                if (target.id == "general") {
                    require(target.name == "General")
                    "General"
                } else {
                    val budget = tx.budget(target.id)
                    require(budget != null && budget.name == target.name) { "The category changed. Please review again." }
                    target.name
                }
            } else target.name

            var accountBalanceDeltaCents: Long? = null
            val now = timestampNow()
            when (draft.type) {
                CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE -> {
                    if (draft.type == CoachActionType.LOG_SPEND) {
                        require(tx.transaction(actionId) == null) { "This Coach record already exists." }
                    } else {
                        require(tx.impulse(actionId) == null) { "This Coach record already exists." }
                        require(profile != null && profile.defaultCoolingHours == draft.coolingHours) {
                            "The pause duration changed. Review again."
                        }
                    }
                    val account = if (draft.type == CoachActionType.LOG_SPEND && draft.accountId != null) {
                        val loaded = tx.cashAccount(draft.accountId)
                        require(loaded != null && loaded.name == draft.accountName) { "The selected account changed. Review again." }
                        loaded
                    } else null
                    if (account != null) {
                        val delta = transactionAccountBalanceDeltaCents(account, draft.amount, TransactionEntryType.EXPENSE)
                        accountBalanceDeltaCents = delta
                        writeCashAccount(tx, account.copy(
                            balance = BudgetMoney.dollars(BudgetMoney.signedCents(account.balance) + delta),
                            updatedAt = now,
                        ))
                    }
                    if (draft.type == CoachActionType.LOG_SPEND) {
                        writeTransaction(tx, coachTransaction(userId, draft, category, nowMillis, accountBalanceDeltaCents, now))
                    } else {
                        writeImpulse(tx, coachImpulse(userId, draft, category, nowMillis, now))
                    }
                }
                CoachActionType.SAVINGS_DEPOSIT -> {
                    val latest = tx.savingsGoal(target.id)
                    require(latest != null && latest.name == target.name) { "The goal changed. Review again." }
                    val prior = requireNotNull(exactStoredCoachCents(latest.currentAmount))
                    val goal = requireNotNull(exactStoredCoachCents(latest.targetAmount))
                    require(prior == target.expectedCents) { "The savings amount changed. Review again." }
                    require(prior <= 1_000_000_000L - draft.amountCents) { "Deposit would exceed the savings limit." }
                    val next = prior + draft.amountCents
                    val previousMilestone = latest.highestMilestonePct
                    val nextMilestone = maxOf(previousMilestone, milestone(next, goal))
                    savingsMajor = nextMilestone.takeIf { it > previousMilestone } ?: 0L
                    savingsGoalCents = goal
                    val micro = SavingsMilestones.newlyCrossed(
                        (prior.toDouble() / goal).toFloat().coerceIn(0f, 1f),
                        (next.toDouble() / goal).toFloat().coerceIn(0f, 1f),
                    )
                    reward += when (savingsMajor) {
                        100L -> 100L
                        25L, 50L, 75L -> 50L
                        else -> micro?.bonusTokens ?: 0L
                    }
                    writeSavingsGoal(tx, latest.copy(
                        currentAmount = BudgetMoney.dollars(next), highestMilestonePct = nextMilestone, updatedAt = now,
                    ))
                }
                CoachActionType.UPDATE_BUCKET_LIMIT -> {
                    val latest = tx.budget(target.id)
                    require(latest != null && latest.name == target.name &&
                        exactStoredCoachCents(latest.monthlyLimit) == target.expectedCents) {
                        "The budget limit changed. Review again."
                    }
                    writeBudget(tx, latest.copy(monthlyLimit = draft.amount, updatedAt = now))
                }
                CoachActionType.UPDATE_MONTHLY_BUDGET -> {
                    require(target.id == "incomeBaselineMonthly")
                    val latest = profile
                    require(latest != null && exactStoredCoachCents(latest.incomeBaselineMonthly) == target.expectedCents) {
                        "The monthly income baseline changed. Review again."
                    }
                    writeProfile(tx, latest.copy(incomeBaselineMonthly = draft.amount, updatedAt = now))
                }
            }

            if (profile != null && reward > 0L) {
                val spark = profile.sparkTokens
                val total = profile.totalTokensEarned
                if (spark in 0L..10_000_000L && total in 0L..10_000_000L) {
                    val earned = minOf(reward, 10_000_000L - spark, 10_000_000L - total)
                    if (earned > 0L) {
                        writeProfile(tx, profile.copy(
                            sparkTokens = spark + earned,
                            totalTokensEarned = total + earned,
                            updatedAt = now,
                        ))
                    }
                }
            }
            writeCoachMessage(tx, message.copy(actionExecuted = true, updatedAt = now))
            CoachActionReceipt(actionId, nowMillis, savingsMajor, savingsGoalCents, accountBalanceDeltaCents)
        }
    }

    override suspend fun reverseCoachAction(
        userId: String,
        confirmation: CoachConfirmation,
        receipt: CoachActionReceipt,
        undo: Boolean
    ): Result<Unit> = guard {
        val draft = confirmation.validate()
        val target = draft.target
        require(receipt.id == "coach_${draft.messageId}")
        store.transact(userId) { tx ->
            val changed = "This record changed since confirmation. Review it in KindBudget instead."
            when (draft.type) {
                CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE -> {
                    val now = Timestamp(Date(receipt.occurredAtMillis))
                    val expectedTransaction = if (draft.type == CoachActionType.LOG_SPEND) {
                        coachTransaction(userId, draft, target.name, receipt.occurredAtMillis, receipt.accountBalanceDeltaCents, now)
                    } else null
                    val expectedImpulse = if (draft.type == CoachActionType.IMPULSE_PAUSE) {
                        coachImpulse(userId, draft, target.name, receipt.occurredAtMillis, now)
                    } else null
                    val existingTx = expectedTransaction?.let { tx.transaction(it.id) }
                    val existingImpulse = expectedImpulse?.let { tx.impulse(it.id) }
                    val account = if (draft.type == CoachActionType.LOG_SPEND && draft.accountId != null && receipt.accountBalanceDeltaCents != null) {
                        tx.cashAccount(draft.accountId)
                    } else null
                    if (undo) {
                        if (expectedTransaction != null) {
                            require(existingTx != null && sameCoreTransaction(existingTx, expectedTransaction)) { changed }
                            tx.deleteDocument(LocalFinanceCollections.TRANSACTIONS, expectedTransaction.id)
                        }
                        if (expectedImpulse != null) {
                            require(existingImpulse != null && sameCoreImpulse(existingImpulse, expectedImpulse)) { changed }
                            tx.deleteDocument(LocalFinanceCollections.IMPULSE_ITEMS, expectedImpulse.id)
                        }
                        if (account != null && receipt.accountBalanceDeltaCents != null) {
                            writeCashAccount(tx, account.copy(
                                balance = reverseTransactionAccountDelta(account, receipt.accountBalanceDeltaCents),
                                updatedAt = timestampNow(),
                            ))
                        }
                    } else {
                        if (expectedTransaction != null) {
                            require(existingTx == null) { changed }
                            writeTransaction(tx, expectedTransaction)
                        }
                        if (expectedImpulse != null) {
                            require(existingImpulse == null) { changed }
                            writeImpulse(tx, expectedImpulse)
                        }
                        if (target.id != "general") {
                            val category = tx.budget(target.id)
                            require(category != null && category.name == target.name) { changed }
                        }
                        if (draft.type == CoachActionType.LOG_SPEND && draft.accountId != null && receipt.accountBalanceDeltaCents != null) {
                            require(account != null && account.name == draft.accountName) { changed }
                            writeCashAccount(tx, account.copy(
                                balance = BudgetMoney.dollars(BudgetMoney.signedCents(account.balance) + receipt.accountBalanceDeltaCents),
                                updatedAt = timestampNow(),
                            ))
                        }
                    }
                }
                CoachActionType.SAVINGS_DEPOSIT, CoachActionType.UPDATE_BUCKET_LIMIT, CoachActionType.UPDATE_MONTHLY_BUDGET -> {
                    val before = requireNotNull(target.expectedCents)
                    val after = if (draft.type == CoachActionType.SAVINGS_DEPOSIT) before + draft.amountCents else draft.amountCents
                    val expectedLive = if (undo) after else before
                    val amount = if (undo) before else after
                    when (draft.type) {
                        CoachActionType.SAVINGS_DEPOSIT -> {
                            val latest = tx.savingsGoal(target.id)
                            require(latest != null && latest.name == target.name && exactStoredCoachCents(latest.currentAmount) == expectedLive) { changed }
                            val goal = requireNotNull(exactStoredCoachCents(latest.targetAmount))
                            writeSavingsGoal(tx, latest.copy(
                                currentAmount = BudgetMoney.dollars(amount),
                                highestMilestonePct = maxOf(latest.highestMilestonePct, milestone(amount, goal)),
                                updatedAt = timestampNow(),
                            ))
                        }
                        CoachActionType.UPDATE_BUCKET_LIMIT -> {
                            val latest = tx.budget(target.id)
                            require(latest != null && latest.name == target.name && exactStoredCoachCents(latest.monthlyLimit) == expectedLive) { changed }
                            writeBudget(tx, latest.copy(monthlyLimit = BudgetMoney.dollars(amount), updatedAt = timestampNow()))
                        }
                        else -> {
                            val latest = tx.profile(userId)
                            require(latest != null && exactStoredCoachCents(latest.incomeBaselineMonthly) == expectedLive) { changed }
                            writeProfile(tx, latest.copy(incomeBaselineMonthly = BudgetMoney.dollars(amount), updatedAt = timestampNow()))
                        }
                    }
                }
            }
        }
    }

    override suspend fun clearCoachMessages(userId: String): Result<Unit> = guard {
        store.transact(userId) { tx ->
            tx.listDocuments(LocalFinanceCollections.COACH_MESSAGES).forEach {
                tx.deleteDocument(LocalFinanceCollections.COACH_MESSAGES, it.documentId)
            }
        }
    }

    override suspend fun resetAllFinancialNumbers(userId: String, nowMillis: Long, newBaselineBudget: Double?): Result<Unit> = guard {
        require(nowMillis >= 0L) { "Fresh start millis must be non-negative" }
        val normalizedBaseline = newBaselineBudget?.let {
            val cents = BudgetMoney.nonNegativeCents(it)
            require(cents <= 1_000_000_000L) { "Monthly budget must be between 0 and 10,000,000" }
            BudgetMoney.dollars(cents)
        }
        store.transact(userId) { tx ->
            listOf(
                LocalFinanceCollections.TRANSACTIONS,
                LocalFinanceCollections.DEBTS,
                LocalFinanceCollections.IMPULSE_ITEMS,
                LocalFinanceCollections.REMINDERS,
                LocalFinanceCollections.RECURRING_RULES,
                "plannedEvents",
                "paydayPlans",
            ).forEach { collection ->
                tx.listDocuments(collection).forEach { tx.deleteDocument(collection, it.documentId) }
            }
            val now = timestampNow()
            tx.listDocuments(LocalFinanceCollections.SAVINGS_GOALS).forEach { doc ->
                val goal = decodeSavingsGoal(doc)
                writeSavingsGoal(tx, goal.copy(currentAmount = 0.0, highestMilestonePct = 0L, updatedAt = now))
            }
            tx.listDocuments(LocalFinanceCollections.CASH_ACCOUNTS).forEach { doc ->
                val account = decodeCashAccount(doc)
                writeCashAccount(tx, account.copy(balance = 0.0, lastReconciledAtMillis = nowMillis, updatedAt = now))
            }
            val profile = tx.profile(userId) ?: defaultProfile(userId, "Friend")
            writeProfile(tx, profile.copy(
                monthlyIncome = normalizedBaseline ?: profile.monthlyIncome,
                freshStartMillis = nowMillis,
                freshStartResetsNumbers = false,
                updatedAt = now,
            ))
        }
    }

    private fun coachTransaction(
        userId: String,
        draft: CoachConfirmation,
        category: String,
        occurredAtMillis: Long,
        accountBalanceDeltaCents: Long?,
        timestamp: Timestamp,
    ): SpendTransaction = SpendTransaction(
        id = "coach_${draft.messageId}",
        userId = userId,
        title = draft.title.trim(),
        amount = draft.amount,
        categoryId = draft.target.id,
        categoryName = category,
        moodTag = MoodTag.PLANNED.name,
        note = "Logged from Calm Coach",
        occurredAtMillis = occurredAtMillis,
        entryType = TransactionEntryType.EXPENSE.name,
        isPreTaxIncome = false,
        isTaxDeductible = false,
        accountId = draft.accountId,
        accountBalanceDeltaCents = accountBalanceDeltaCents,
        createdAt = timestamp,
        updatedAt = timestamp,
    )

    private fun coachImpulse(
        userId: String,
        draft: CoachConfirmation,
        category: String,
        occurredAtMillis: Long,
        timestamp: Timestamp,
    ): ImpulseItem = ImpulseItem(
        id = "coach_${draft.messageId}",
        userId = userId,
        itemName = draft.title.trim(),
        estimatedPrice = draft.amount,
        categoryName = category,
        reasonOne = "Paused from Calm Coach",
        reasonTwo = "Time to consider the purchase",
        reasonThree = "Review after the timer",
        coolingHours = draft.coolingHours,
        startedAtMillis = occurredAtMillis,
        unlockAtMillis = occurredAtMillis + draft.coolingHours * 3_600_000L,
        status = ImpulseStatus.COOLING.name,
        createdAt = timestamp,
        updatedAt = timestamp,
    )

    private fun sameCoreTransaction(a: SpendTransaction, b: SpendTransaction): Boolean =
        a.copy(createdAt = null, updatedAt = null) == b.copy(createdAt = null, updatedAt = null)

    private fun sameCoreImpulse(a: ImpulseItem, b: ImpulseItem): Boolean =
        a.copy(createdAt = null, updatedAt = null) == b.copy(createdAt = null, updatedAt = null)

    private fun milestone(current: Long, target: Long): Long {
        require(target > 0L)
        return listOf(100L, 75L, 50L, 25L).firstOrNull { current * 100 >= target * it } ?: 0L
    }

    private suspend fun <T> guard(block: suspend () -> T): Result<T> = try {
        Result.success(block())
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Result.failure(e)
    }

    private fun timestampNow(): Timestamp = Timestamp(Date())

    private fun defaultProfile(userId: String, displayName: String): UserProfile {
        val now = timestampNow()
        return UserProfile(
            id = userId, userId = userId, displayName = displayName.trim().take(60),
            monthlyIncome = 0.0, incomeBaselineMonthly = 0.0, sparkTokens = 25L, totalTokensEarned = 25L,
            totalImpulseSaved = 0.0, activeAnimation = RewardAnimation.STARBURST.name,
            unlockedAnimations = listOf(RewardAnimation.STARBURST.name), focusMode = true,
            personalHomeMode = "FOCUS", defaultCoolingHours = 24L,
            calmPalette = com.example.data.CalmPalette.SAGE.name, themeMode = ThemeMode.SYSTEM.name,
            paydayCadence = PaydayCadence.MONTHLY.name, createdAt = now, updatedAt = now,
        )
    }

    private fun json(document: LocalDocumentEntity): JSONObject = JSONObject(document.payloadJson)
    private fun decodeProfile(document: LocalDocumentEntity): UserProfile = LocalFinanceSerialization.decodeProfile(json(document))
    private fun decodeBudget(document: LocalDocumentEntity): BudgetCategory = LocalFinanceSerialization.decodeBudget(json(document))
    private fun decodeTransaction(document: LocalDocumentEntity): SpendTransaction = LocalFinanceSerialization.decodeTransaction(json(document))
    private fun decodeSavingsGoal(document: LocalDocumentEntity): SavingsGoal = LocalFinanceSerialization.decodeSavingsGoal(json(document))
    private fun decodeDebt(document: LocalDocumentEntity): DebtItem = LocalFinanceSerialization.decodeDebt(json(document))
    private fun decodeImpulse(document: LocalDocumentEntity): ImpulseItem = LocalFinanceSerialization.decodeImpulse(json(document))
    private fun decodeReminder(document: LocalDocumentEntity): SubscriptionReminder = LocalFinanceSerialization.decodeReminder(json(document))
    private fun decodeCoachMessage(document: LocalDocumentEntity): CoachChatEntry = LocalFinanceSerialization.decodeCoachMessage(json(document))
    private fun decodeCashAccount(document: LocalDocumentEntity): CashAccount = LocalFinanceSerialization.decodeCashAccount(json(document))
    private fun decodeRecurringRule(document: LocalDocumentEntity): RecurringRule = LocalFinanceSerialization.decodeRecurringRule(json(document))

    private suspend fun LocalFinanceTransaction.profile(userId: String): UserProfile? =
        getDocument(LocalFinanceCollections.PROFILE, userId)?.let(::decodeProfile)
    private suspend fun LocalFinanceTransaction.budget(id: String): BudgetCategory? =
        getDocument(LocalFinanceCollections.BUDGETS, id)?.let(::decodeBudget)
    private suspend fun LocalFinanceTransaction.transaction(id: String): SpendTransaction? =
        getDocument(LocalFinanceCollections.TRANSACTIONS, id)?.let(::decodeTransaction)
    private suspend fun LocalFinanceTransaction.savingsGoal(id: String): SavingsGoal? =
        getDocument(LocalFinanceCollections.SAVINGS_GOALS, id)?.let(::decodeSavingsGoal)
    private suspend fun LocalFinanceTransaction.debt(id: String): DebtItem? =
        getDocument(LocalFinanceCollections.DEBTS, id)?.let(::decodeDebt)
    private suspend fun LocalFinanceTransaction.impulse(id: String): ImpulseItem? =
        getDocument(LocalFinanceCollections.IMPULSE_ITEMS, id)?.let(::decodeImpulse)
    private suspend fun LocalFinanceTransaction.reminder(id: String): SubscriptionReminder? =
        getDocument(LocalFinanceCollections.REMINDERS, id)?.let(::decodeReminder)
    private suspend fun LocalFinanceTransaction.coachMessage(id: String): CoachChatEntry? =
        getDocument(LocalFinanceCollections.COACH_MESSAGES, id)?.let(::decodeCoachMessage)
    private suspend fun LocalFinanceTransaction.cashAccount(id: String): CashAccount? =
        getDocument(LocalFinanceCollections.CASH_ACCOUNTS, id)?.let(::decodeCashAccount)
    private suspend fun LocalFinanceTransaction.recurringRule(id: String): RecurringRule? =
        getDocument(LocalFinanceCollections.RECURRING_RULES, id)?.let(::decodeRecurringRule)

    private suspend fun writeProfile(tx: LocalFinanceTransaction, value: UserProfile) {
        tx.upsertDocument(LocalFinanceCollections.PROFILE, value.id, LocalFinanceSerialization.encodeProfile(value))
    }
    private suspend fun writeBudget(tx: LocalFinanceTransaction, value: BudgetCategory) {
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, value.id, LocalFinanceSerialization.encodeBudget(value))
    }
    private suspend fun writeTransaction(tx: LocalFinanceTransaction, value: SpendTransaction) {
        tx.upsertDocument(LocalFinanceCollections.TRANSACTIONS, value.id, LocalFinanceSerialization.encodeTransaction(value))
    }
    private suspend fun writeSavingsGoal(tx: LocalFinanceTransaction, value: SavingsGoal) {
        tx.upsertDocument(LocalFinanceCollections.SAVINGS_GOALS, value.id, LocalFinanceSerialization.encodeSavingsGoal(value))
    }
    private suspend fun writeDebt(tx: LocalFinanceTransaction, value: DebtItem) {
        tx.upsertDocument(LocalFinanceCollections.DEBTS, value.id, LocalFinanceSerialization.encodeDebt(value))
    }
    private suspend fun writeImpulse(tx: LocalFinanceTransaction, value: ImpulseItem) {
        tx.upsertDocument(LocalFinanceCollections.IMPULSE_ITEMS, value.id, LocalFinanceSerialization.encodeImpulse(value))
    }
    private suspend fun writeReminder(tx: LocalFinanceTransaction, value: SubscriptionReminder) {
        tx.upsertDocument(LocalFinanceCollections.REMINDERS, value.id, LocalFinanceSerialization.encodeReminder(value))
    }
    private suspend fun writeCoachMessage(tx: LocalFinanceTransaction, value: CoachChatEntry) {
        tx.upsertDocument(LocalFinanceCollections.COACH_MESSAGES, value.id, LocalFinanceSerialization.encodeCoachMessage(value))
    }
    private suspend fun writeCashAccount(tx: LocalFinanceTransaction, value: CashAccount) {
        tx.upsertDocument(LocalFinanceCollections.CASH_ACCOUNTS, value.id, LocalFinanceSerialization.encodeCashAccount(value))
    }
    private suspend fun writeRecurringRule(tx: LocalFinanceTransaction, value: RecurringRule) {
        tx.upsertDocument(LocalFinanceCollections.RECURRING_RULES, value.id, LocalFinanceSerialization.encodeRecurringRule(value))
    }

}
