package com.example

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.MoodTag
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.ui.KindBudgetUiState
import com.example.ui.screens.AccountsAndRecurringScreen
import com.example.ui.screens.GoalsDebtScreen
import com.example.ui.screens.SpendBudgetScreen
import com.example.ui.screens.TodayHomeScreen
import com.example.ui.theme.KindBudgetTheme
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class VisualRegressionSmokeTest {
    @get:Rule
    val composeRule = createComposeRule()

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun todayHome_rendersAndCapturesLight() {
        captureToday(name = "today-light", dark = false, fontScale = 1f)
    }

    @Test
    @Config(qualifiers = "fr-rCA-w390dp-h844dp")
    fun todayHome_rendersAndCapturesFrenchCanada() {
        captureToday(name = "today-fr-ca", dark = false, fontScale = 1f)
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun todayHome_rendersAndCapturesLowStimulation() {
        captureToday(name = "today-low-stim", dark = false, fontScale = 1f, lowStim = true)
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun todayHome_rendersAndCapturesDarkLargeText() {
        captureToday(name = "today-dark-large-text", dark = true, fontScale = 1.3f)
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun spendBudget_rendersAndCaptures() {
        captureSpendBudget(name = "spend-light")
    }

    @Test
    @Config(qualifiers = "fr-rCA-w390dp-h844dp")
    fun spendBudget_rendersAndCapturesFrenchCanada() {
        captureSpendBudget(name = "spend-fr-ca")
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun spendBudget_rendersAndCapturesLowStimulation() {
        captureSpendBudget(name = "spend-low-stim", lowStim = true)
    }

    private fun captureSpendBudget(name: String, lowStim: Boolean = false) {
        captureScreen(name = name, dark = false, fontScale = 1f, lowStim = lowStim) {
            SpendBudgetScreen(
                state = sampleState(lowStim = lowStim),
                onLoadStarterBuckets = {},
                onAddBucket = { _, _, _, _ -> },
                onUpdateBucketLimit = { _, _ -> },
                onTransferBetweenBuckets = { _, _, _ -> },
                onDeleteBucket = {},
                onOpenLogSpend = {},
                onOpenVoiceDump = {},
                onOpenSmartDrop = {},
                onOpenCalmSettings = {},
                onUpdateTransaction = { _, _, _, _, _, _, _, _, _, _, _, _ -> },
                onDeleteTransaction = {},
                onShowMessage = {}
            )
        }
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun accountsRecurring_deleteConfirmationRendersAndCaptures() {
        captureScreen(
            name = "accounts-delete-confirmation-light",
            dark = false,
            fontScale = 1f,
            beforeCapture = {
                composeRule.onNodeWithTag("accounts_recurring_list", useUnmergedTree = true)
                    .performScrollToNode(hasContentDescription("Delete Chequing"))
                composeRule.onNodeWithContentDescription("Delete Chequing", useUnmergedTree = true).performClick()
                composeRule.waitForIdle()
            }
        ) {
            AccountsAndRecurringScreen(
                accounts = listOf(
                    CashAccount(
                        id = "chequing", userId = "preview", name = "Chequing",
                        accountType = CashAccountType.CHEQUING.name, balanceCents = testCents(842.35),
                        defaultAccount = true
                    ),
                    CashAccount(
                        id = "card", userId = "preview", name = "Credit card",
                        accountType = CashAccountType.CREDIT_CARD.name, balanceCents = testCents(640.0),
                        creditLimitCents = testCents(2000.0)
                    )
                ),
                recurringRules = listOf(
                    RecurringRule(
                        id = "rent", userId = "preview", title = "Rent", amountCents = testCents(1200.0),
                        entryType = TransactionEntryType.EXPENSE.name,
                        categoryId = "essentials", categoryName = "Essentials",
                        accountId = "chequing", cadence = RecurringCadence.MONTHLY.name,
                        nextDueAtMillis = System.currentTimeMillis() + 3 * 86_400_000L,
                        autoLogEnabled = true
                    )
                ),
                reminders = emptyList(),
                budgets = sampleState().budgets,
                onAddAccount = { _, _, _, _ -> },
                onReconcileAccount = { _, _, _ -> },
                onPayCreditCard = { _, _, _ -> },
                onDeleteAccount = {},
                onAddRecurringRule = { _, _, _, _, _, _, _, _, _ -> },
                onLogRecurringNow = {},
                onSkipRecurring = {},
                onToggleRecurringAutoLog = { _, _ -> },
                onDeleteRecurring = {},
                onBack = {}
            )
        }
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun goalsDebt_rendersAndCaptures() {
        captureGoalsDebt(name = "goals-light")
    }

    @Test
    @Config(qualifiers = "fr-rCA-w390dp-h844dp")
    fun goalsDebt_rendersAndCapturesFrenchCanada() {
        captureGoalsDebt(name = "goals-fr-ca")
    }

    @Test
    @Config(qualifiers = "w390dp-h844dp")
    fun goalsDebt_rendersAndCapturesLowStimulation() {
        captureGoalsDebt(name = "goals-low-stim", lowStim = true)
    }

    private fun captureGoalsDebt(name: String, lowStim: Boolean = false) {
        captureScreen(name = name, dark = false, fontScale = 1f, lowStim = lowStim) {
            GoalsDebtScreen(
                state = sampleState(lowStim = lowStim),
                onAddSavingsGoal = { _, _, _, _, _ -> },
                onContributeToSavings = { _, _ -> },
                onCelebrateMilestone = { _, _ -> },
                onDeleteSavingsGoal = {},
                onOpenCalmSettings = {},
                onSelectDebtStrategy = {},
                onAddDebt = { _, _, _, _, _, _ -> },
                onLogDebtPayment = { _, _, _, _, _, _ -> },
                onDeleteDebt = {}
            )
        }
    }

    private fun captureToday(name: String, dark: Boolean, fontScale: Float, lowStim: Boolean = false) {
        captureScreen(name = name, dark = dark, fontScale = fontScale, lowStim = lowStim) {
            TodayHomeScreen(
                state = sampleState(lowStim = lowStim),
                onToggleFocusMode = {},
                onOpenDailyCheckIn = {},
                onLogNoSpendWin = {},
                onLogFavoriteSpend = {},
                onOpenQuickLog = {},
                onOpenVoiceDump = {},
                onOpenSmartDrop = {},
                onOpenAffordabilityCheck = {},
                onOpenTaxRadar = {},
                onOpenFreshStart = {},
                onOpenImpulsePause = {},
                onOpenRewardsVault = {},
                onQuickBoostSavings = { _, _ -> },
                onNavigateToSpend = {},
                onNavigateToGoals = {},
                onNavigateToShield = {}
            )
        }
    }

    private fun captureScreen(
        name: String,
        dark: Boolean,
        fontScale: Float,
        lowStim: Boolean = false,
        beforeCapture: () -> Unit = {},
        content: @Composable () -> Unit
    ) {
        composeRule.setContent {
            KindBudgetTheme(darkTheme = dark, textScale = fontScale, lowStimMode = lowStim) {
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    content()
                }
            }
        }
        composeRule.waitForIdle()
        beforeCapture()
        composeRule.waitForIdle()
        val bitmap = composeRule.onRoot().captureToImage().asAndroidBitmap()
        assertTrue(bitmap.width > 0)
        assertTrue(bitmap.height > 0)
        val out = File("build/outputs/visual-smoke/$name.png")
        out.parentFile?.mkdirs()
        out.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        assertTrue(out.length() > 10_000L)
    }

    private fun sampleState(lowStim: Boolean = false): KindBudgetUiState.Ready {
        val now = System.currentTimeMillis()
        return KindBudgetUiState.Ready(
            profile = UserProfile(
                userId = "preview",
                displayName = "Preview",
                monthlyIncomeCents = testCents(2400.0),
                onboardingCompleted = true,
                lowStimMode = lowStim
            ),
            budgets = listOf(
                BudgetCategory(id = "essentials", userId = "preview", name = "Essentials", monthlyLimitCents = testCents(600.0)),
                BudgetCategory(id = "joy", userId = "preview", name = "Joy", monthlyLimitCents = testCents(180.0))
            ),
            transactions = listOf(
                SpendTransaction(
                    id = "groceries",
                    userId = "preview",
                    title = "Groceries",
                    amountCents = testCents(42.18),
                    categoryId = "essentials",
                    categoryName = "Essentials",
                    moodTag = MoodTag.ESSENTIAL.name,
                    occurredAtMillis = now - 86_400_000L,
                    entryType = TransactionEntryType.EXPENSE.name
                ),
                SpendTransaction(
                    id = "paycheque",
                    userId = "preview",
                    title = "Paycheque",
                    amountCents = testCents(1200.0),
                    categoryId = "income",
                    categoryName = "Income",
                    moodTag = MoodTag.PLANNED.name,
                    occurredAtMillis = now - 172_800_000L,
                    entryType = TransactionEntryType.INCOME.name
                )
            ),
            savingsGoals = listOf(
                SavingsGoal(
                    id = "buffer",
                    userId = "preview",
                    name = "Emergency buffer",
                    targetAmountCents = testCents(1000.0),
                    currentAmountCents = testCents(275.0)
                )
            ),
            debts = listOf(
                DebtItem(
                    id = "card",
                    userId = "preview",
                    name = "Credit card",
                    originalBalanceCents = testCents(1200.0),
                    currentBalanceCents = testCents(640.0),
                    aprBasisPoints = testBasisPoints(19.99),
                    minimumPaymentCents = testCents(45.0),
                    dueDayOfMonth = 15L
                )
            ),
            impulseItems = emptyList(),
            reminders = emptyList(),
            debtStrategy = DebtStrategy.SNOWBALL
        )
    }
}
