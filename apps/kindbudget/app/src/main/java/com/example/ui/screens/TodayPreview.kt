package com.example.ui.screens

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.Preview
import com.example.data.BudgetCategory
import com.example.data.DebtStrategy
import com.example.data.UserProfile
import com.example.ui.KindBudgetUiState
import com.example.ui.theme.KindBudgetTheme

/** Uses the actual focus home against synthetic data; never opens repositories or auth. */
@Preview(name = "Today – sage", widthDp = 390, heightDp = 844, showBackground = true)
@Composable
private fun TodaySagePreview() = PreviewToday(dark = false)

@Preview(name = "Today – dark / large text", widthDp = 390, heightDp = 844, fontScale = 2f, showBackground = true)
@Composable
private fun TodayAccessiblePreview() = PreviewToday(dark = true)

@Composable
private fun PreviewToday(dark: Boolean) {
    val state = KindBudgetUiState.Ready(
        profile = UserProfile(userId = "preview", displayName = "Preview", onboardingCompleted = true),
        budgets = listOf(BudgetCategory(id = "sample", userId = "preview", name = "Essentials", monthlyLimitCents = 60_000L)),
        transactions = emptyList(), savingsGoals = emptyList(), debts = emptyList(),
        impulseItems = emptyList(), reminders = emptyList(), debtStrategy = DebtStrategy.SNOWBALL
    )
    KindBudgetTheme(darkTheme = dark) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            TodayHomeScreen(
                state = state, onToggleFocusMode = {}, onOpenDailyCheckIn = {},
                onLogNoSpendWin = {}, onLogFavoriteSpend = {}, onOpenQuickLog = {},
                onOpenVoiceDump = {}, onOpenSmartDrop = {}, onOpenAffordabilityCheck = {},
                onOpenTaxRadar = {}, onOpenFreshStart = {}, onOpenImpulsePause = {},
                onOpenRewardsVault = {}, onQuickBoostSavings = { _, _ -> },
                onNavigateToSpend = {}, onNavigateToGoals = {}, onNavigateToShield = {}
            )
        }
    }
}
