package com.example.data

import kotlinx.coroutines.flow.Flow

data class DebtPaymentOutcome(
    val paidOff: Boolean,
    val createdTransactionId: String? = null,
    val previousLastPaidMonthKey: String = "",
    val balanceReductionAmountCents: Long = 0L
)

data class BillHandlingResult(val changed: Boolean, val expense: SpendTransaction? = null)

/**
 * Core ledger repository contract matching the production Firestore API and implemented by
 * the local-first repository. Default values live here so implementations do not duplicate
 * divergent call-site conveniences; callers that depend on defaults should use this contract type.
 */
interface KindBudgetCoreRepository {
    suspend fun reconnect()
    fun isSignedInAs(expectedUserId: String): Boolean

    fun observeUserProfile(userId: String): Flow<FinancialSnapshot<UserProfile?>>
    fun observeBudgets(userId: String): Flow<FinancialSnapshot<List<BudgetCategory>>>
    fun observeReminders(userId: String): Flow<FinancialSnapshot<List<SubscriptionReminder>>>
    fun observeTransactions(userId: String): Flow<FinancialSnapshot<List<SpendTransaction>>>
    fun observeSavingsGoals(userId: String): Flow<FinancialSnapshot<List<SavingsGoal>>>
    fun observeDebts(userId: String): Flow<FinancialSnapshot<List<DebtItem>>>
    fun observeImpulseItems(userId: String): Flow<FinancialSnapshot<List<ImpulseItem>>>
    fun observeCoachMessages(userId: String, limit: Long = 80): Flow<CoachHistorySnapshot>

    suspend fun ensureUserProfile(userId: String, displayName: String): Result<Unit>

    suspend fun updatePreferences(
        userId: String,
        monthlyIncomeCents: Long? = null,
        incomeBaselineMonthlyCents: Long? = null,
        lowStimMode: Boolean? = null,
        focusMode: Boolean? = null,
        defaultCoolingHours: Long? = null,
        calmPalette: CalmPalette? = null,
        themeMode: ThemeMode? = null,
        dyslexiaSpacing: Boolean? = null,
        textScaleLevel: Long? = null,
        hapticsEnabled: Boolean? = null,
        onboardingCompleted: Boolean? = null,
        freshStartMillis: Long? = null,
        freshStartResetsNumbers: Boolean? = null,
        paydayCadence: PaydayCadence? = null,
        showLoggingStrip: Boolean? = null,
        showImpulseCard: Boolean? = null,
        showSnapshotTrio: Boolean? = null,
        showRecentMoments: Boolean? = null,
        showSavingsReminderCard: Boolean? = null,
        showStreakCalendar: Boolean? = null,
        reserveBillsInSafeToSpend: Boolean? = null,
        recentCheckInDays: List<String>? = null,
        gentleRemindersEnabled: Boolean? = null,
        taxAwareEnabled: Boolean? = null,
        taxSetAsideBasisPoints: Long? = null,
        canadianProvinceCode: String? = null,
        showRewardFeedback: Boolean? = null
    ): Result<Unit>

    suspend fun awardTokens(userId: String, deltaTokens: Long, extraImpulseSavedCents: Long = 0L): Result<Unit>
    suspend fun unlockAndEquipAnimation(userId: String, animation: RewardAnimation, currentProfile: UserProfile): Result<Unit>

    suspend fun addBudgetCategory(userId: String, name: String, iconKey: String, colorKey: String, monthlyLimitCents: Long): Result<String>
    suspend fun seedCalmStarterBuckets(userId: String): Result<Unit>
    suspend fun updateBudgetLimit(userId: String, budgetId: String, monthlyLimitCents: Long): Result<Unit>
    suspend fun transferBudgetBetweenBuckets(userId: String, fromBucket: BudgetCategory, toBucket: BudgetCategory, amountCents: Long): Result<Unit>
    suspend fun deleteBudgetCategory(userId: String, budgetId: String): Result<Unit>

    suspend fun addTransaction(
        userId: String,
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        occurredAtMillis: Long = System.currentTimeMillis(),
        entryType: TransactionEntryType = TransactionEntryType.EXPENSE,
        isPreTaxIncome: Boolean = false,
        isTaxDeductible: Boolean = false,
        taxCategory: String? = null,
        accountId: String? = null,
        recurringRuleId: String? = null,
        recurringPeriodKey: String? = null,
        recurringNextDueAtMillis: Long? = null,
        recurringExpectedDueAtMillis: Long? = null,
        accountBalanceDeltaOverrideCents: Long? = null
    ): Result<String>

    suspend fun updateTransaction(
        userId: String,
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
    ): Result<Unit>

    suspend fun deleteTransaction(userId: String, transactionId: String): Result<Unit>

    suspend fun addSavingsGoal(
        userId: String,
        name: String,
        iconKey: String,
        targetAmountCents: Long,
        initialAmountCents: Long,
        targetDateMillis: Long = 0L
    ): Result<String>

    suspend fun contributeToSavingsGoal(userId: String, goal: SavingsGoal, depositAmountCents: Long): Result<Long>
    suspend fun revertSavingsContribution(userId: String, goalId: String, amountToSubtractCents: Long): Result<Unit>
    suspend fun deleteSavingsGoal(userId: String, goalId: String): Result<Unit>

    suspend fun addDebt(
        userId: String,
        name: String,
        originalBalanceCents: Long,
        currentBalanceCents: Long,
        aprBasisPoints: Long,
        minimumPaymentCents: Long,
        dueDayOfMonth: Long
    ): Result<String>

    suspend fun logDebtPayment(
        userId: String,
        debt: DebtItem,
        paymentAmountCents: Long,
        fromAccountId: String? = null,
        budgetCategoryId: String? = null,
        budgetCategoryName: String? = null,
        balanceReductionAmountCents: Long? = null
    ): Result<DebtPaymentOutcome>

    suspend fun recordDebtStatement(
        userId: String,
        debt: DebtItem,
        statementClosedEpochDay: Long,
        statementDueEpochDay: Long,
        minimumPaymentCents: Long
    ): Result<Unit>

    suspend fun revertDebtPayment(
        userId: String,
        debtId: String,
        amountToAddBackCents: Long,
        linkedTransactionId: String? = null,
        previousLastPaidMonthKey: String = ""
    ): Result<Unit>

    suspend fun deleteDebt(userId: String, debtId: String): Result<Unit>

    suspend fun createImpulsePause(
        userId: String,
        itemName: String,
        estimatedPriceCents: Long,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long,
        startedAtMillis: Long? = null,
        unlockAtMillis: Long? = null,
        status: ImpulseStatus = ImpulseStatus.COOLING
    ): Result<String>

    suspend fun resolveImpulseItem(userId: String, impulseId: String, newStatus: ImpulseStatus): Result<Unit>
    suspend fun extendImpulseCooling(userId: String, item: ImpulseItem, additionalHours: Long): Result<Unit>
    suspend fun deleteImpulseItem(userId: String, impulseId: String): Result<Unit>

    suspend fun addSubscriptionReminder(
        userId: String,
        name: String,
        amountCents: Long,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long,
        handled: Boolean = false,
        lastHandledMonthKey: String = ""
    ): Result<String>

    suspend fun handleBill(
        userId: String,
        reminder: SubscriptionReminder,
        logExpense: Boolean,
        categoryId: String,
        categoryName: String
    ): Result<BillHandlingResult>

    suspend fun setReminderHandled(userId: String, reminderId: String, handled: Boolean): Result<Unit>
    suspend fun deleteSubscriptionReminder(userId: String, reminderId: String): Result<Unit>

    suspend fun addCoachMessage(
        userId: String,
        isUser: Boolean,
        text: String,
        actionType: CoachActionType? = null,
        actionTitle: String? = null,
        actionAmountCents: Long? = null,
        actionCategory: String? = null,
        sentAtMillis: Long = System.currentTimeMillis(),
        messageId: String? = null
    ): Result<String>

    suspend fun confirmCoachAction(userId: String, confirmation: CoachConfirmation): Result<CoachActionReceipt>
    suspend fun reverseCoachAction(userId: String, confirmation: CoachConfirmation, receipt: CoachActionReceipt, undo: Boolean): Result<Unit>
    suspend fun clearCoachMessages(userId: String): Result<Unit>
    suspend fun resetAllFinancialNumbers(userId: String, nowMillis: Long, newBaselineBudgetCents: Long? = null): Result<Unit>
}
