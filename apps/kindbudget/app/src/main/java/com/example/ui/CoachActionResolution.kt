package com.example.ui

import com.example.data.*

/** Resolve only exact, unique existing destinations. This object is also the data shown by the card. */
fun resolveCoachAction(
    message: CoachChatMessage,
    state: KindBudgetUiState.Ready,
    selectedAccount: CashAccount? = null
): CoachConfirmation? {
    val action = message.suggestedAction ?: return null
    if (message.isUser || !message.isPersisted || message.actionExecuted || state.syncStatus != FinancialSyncStatus.CONFIRMED) return null
    val amount = exactCoachCents(action.amountCents) ?: return null
    val target = when (action.type) {
        CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE -> {
            val candidates = listOf(CoachTarget("general", "General")) + state.budgets.filter { it.id != "general" }
                .map { CoachTarget(it.id, it.name) }
            uniqueCoachTarget(candidates, action.categoryName)
        }
        CoachActionType.SAVINGS_DEPOSIT -> {
            val goals = state.savingsGoals.map { goal ->
                CoachTarget(goal.id, goal.name, exactStoredCoachCents(goal.currentAmountCents)
                    .takeIf { (exactStoredCoachCents(goal.targetAmountCents) ?: 0L) > 0L })
            }
            val named = uniqueCoachTarget(goals, action.title)
            val isGenericSavingsLabel = action.categoryName.trim().equals("Savings", ignoreCase = true)
            val categoryMatches = if (isGenericSavingsLabel) {
                emptyList()
            } else {
                goals.filter { it.name.equals(action.categoryName.trim(), ignoreCase = true) }
            }
            named?.takeIf { goal -> categoryMatches.all { it.id == goal.id } }
        }
        CoachActionType.UPDATE_BUCKET_LIMIT -> uniqueCoachTarget(state.budgets.map {
            CoachTarget(it.id, it.name, exactStoredCoachCents(it.monthlyLimitCents))
        }, action.title)?.takeIf { it.name.equals(action.categoryName, ignoreCase = true) }
        CoachActionType.UPDATE_MONTHLY_BUDGET ->
            CoachTarget("incomeBaselineMonthly", "Monthly income", exactStoredCoachCents(state.profile.incomeBaselineMonthlyCents))
    } ?: return null
    val chosenAccount = if (action.type == CoachActionType.LOG_SPEND) selectedAccount else null
    return runCatching {
        CoachConfirmation(
            messageId = message.id,
            type = action.type,
            title = action.title,
            amountCents = amount,
            proposedCategory = action.categoryName,
            target = target,
            coolingHours = state.profile.defaultCoolingHours,
            accountId = chosenAccount?.id,
            accountName = chosenAccount?.name
        ).validate()
    }.getOrNull()
}
