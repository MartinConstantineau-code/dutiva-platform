package com.example.ui.screens

import com.example.ui.components.parseCanadianAmountCents
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.clickable
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.AccountBalanceWallet
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Calculate
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.EmojiEvents
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.activity.compose.BackHandler
import androidx.compose.ui.res.stringResource
import com.example.ui.components.PersonalSectionTabs
import com.example.R
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import com.example.data.AccountSummary
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.PaydayCadence
import com.example.data.SavingsGoal
import com.example.data.SavingsMicroMilestone
import com.example.data.SavingsMilestones
import java.util.Calendar
import com.example.ui.KindBudgetUiState
import com.example.ui.components.CalmProgressBar
import com.example.ui.components.DebtPayoffSimulatorCard
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.SavingsGardenHeroCard
import com.example.ui.components.SavingsGentleReminderBanner
import com.example.ui.components.SavingsGoalIconOptions
import com.example.ui.components.WorkflowSheetDialog
import com.example.ui.components.SavingsTimelineSimulatorCard
import com.example.ui.UndoRecord
import com.example.ui.components.SectionHeader
import com.example.ui.components.UndoRedoQuickStrip
import com.example.ui.components.VisualSavingsJarCard
import com.example.ui.components.daysUntilDayOfMonth
import com.example.ui.components.formatCurrency
import com.example.ui.components.ordinalDay
import com.example.ui.theme.LocalKindBudgetColors

@Composable
fun GoalsDebtScreen(
    state: KindBudgetUiState.Ready,
    onAddSavingsGoal: (name: String, iconKey: String, targetCents: Long, initialCents: Long, targetDateMillis: Long) -> Unit,
    onContributeToSavings: (goal: SavingsGoal, amountCents: Long) -> Unit,
    onCelebrateMilestone: (goal: SavingsGoal, milestone: SavingsMicroMilestone) -> Unit,
    onDeleteSavingsGoal: (goalId: String) -> Unit,
    onOpenCalmSettings: () -> Unit,
    onSelectDebtStrategy: (DebtStrategy) -> Unit,
    onAddDebt: (name: String, originalCents: Long, currentCents: Long, aprBasisPoints: Long, minPayCents: Long, dueDay: Long) -> Unit,
    onLogDebtPayment: (
        debt: DebtItem,
        amountCents: Long,
        fromAccountId: String?,
        budgetCategoryId: String?,
        budgetCategoryName: String?,
        balanceReductionCents: Long
    ) -> Unit,
    modifier: Modifier = Modifier,
    onRecordDebtStatement: (DebtItem, Long, Long, Long) -> Unit = { _, _, _, _ -> },
    onDeleteDebt: (debtId: String) -> Unit,
    undoStack: List<UndoRecord> = emptyList(),
    redoStack: List<UndoRecord> = emptyList(),
    isApplyingUndoRedo: Boolean = false,
    onUndo: () -> Unit = {},
    onRedo: () -> Unit = {},
    onOpenActionHistory: () -> Unit = {},
    accountsSummary: AccountSummary? = null,
    cashAccounts: List<CashAccount> = emptyList(),
    defaultAccountId: String? = null,
    onOpenAccounts: () -> Unit = {},
    onOpenForecast: () -> Unit = {}
) {
    var selectedSegment by rememberSaveable { mutableIntStateOf(0) } // 0 = Savings Jars, 1 = Debt Payoff
    var showAddGoalDialog by remember { mutableStateOf(false) }
    var customDepositGoal by remember { mutableStateOf<SavingsGoal?>(null) }
    var showAddDebtDialog by remember { mutableStateOf(false) }
    var payingDebt by remember { mutableStateOf<DebtItem?>(null) }
    var statementDebt by remember { mutableStateOf<DebtItem?>(null) }
    var showSavingsSimulator by rememberSaveable(state.profile.userId) { mutableStateOf(false) }

    var registeredOpen by rememberSaveable(state.profile.userId) { mutableStateOf(false) }
    var planningOpen by rememberSaveable(state.profile.userId) { mutableStateOf(false) }
    BackHandler(registeredOpen || planningOpen) { registeredOpen = false; planningOpen = false }
    if (planningOpen) {
        CanadianPlanningScreen(onBack = { planningOpen = false }, modifier = modifier)
        return
    }
    if (registeredOpen) {
        RegisteredAccountsScreen(state.profile.userId, onBack = { registeredOpen = false }, modifier = modifier)
        return
    }
    val extended = LocalKindBudgetColors.current

    Box(modifier = modifier.fillMaxSize()) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .align(Alignment.TopCenter),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 96.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            item {
                Text(
                    text = stringResource(R.string.personal_nav_goals),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.semantics { heading() }
                )
            }
            item {
                PersonalSectionTabs(
                    labels = listOf(stringResource(R.string.personal_savings), stringResource(R.string.personal_debt)),
                    tags = listOf("segment_savings_jars", "segment_debt_payoff"),
                    selectedIndex = selectedSegment,
                    onSelect = { selectedSegment = it }
                )
            }

            if (undoStack.isNotEmpty() || redoStack.isNotEmpty()) {
                item {
                    UndoRedoQuickStrip(
                        undoStack = undoStack,
                        redoStack = redoStack,
                        isApplying = isApplyingUndoRedo,
                        onUndo = onUndo,
                        onRedo = onRedo,
                        onOpenHistory = onOpenActionHistory
                    )
                }
            }

            if (selectedSegment == 0) {
                // Visual Savings Garden Hero Card with Ring/Liquid Visualizer + Daily Affirmation
                item {
                    SavingsGardenHeroCard(
                        totalSavedCents = state.totalSavedAcrossJarsCents ?: 0L,
                        totalTargetCents = state.totalSavingsTargetCents ?: 0L,
                        goals = state.savingsGoals,
                        lowStimMode = state.profile.lowStimMode
                    )
                }

                // Built-in Canadian Registered Accounts & Planning Tools (polished 2-tile strip)
                item {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Surface(
                            shape = RoundedCornerShape(20.dp),
                            color = MaterialTheme.colorScheme.surface,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(20.dp))
                                .clickable { registeredOpen = true }
                                .testTag("open_registered_accounts")
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 96.dp)
                                    .padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(36.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.primaryContainer),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.AccountBalance,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                        modifier = Modifier.size(19.dp)
                                    )
                                }
                                Text(
                                    text = stringResource(R.string.reg_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold,
                                    softWrap = true
                                )
                                Text(
                                    text = stringResource(R.string.ui_registered_account_types),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true
                                )
                            }
                        }

                        Surface(
                            shape = RoundedCornerShape(20.dp),
                            color = MaterialTheme.colorScheme.surface,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(20.dp))
                                .clickable { planningOpen = true }
                                .testTag("open_canadian_planning")
                        ) {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 96.dp)
                                    .padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(36.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.primaryContainer),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Calculate,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                        modifier = Modifier.size(19.dp)
                                    )
                                }
                                Text(
                                    text = stringResource(R.string.plan_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold,
                                    softWrap = true
                                )
                                Text(
                                    text = stringResource(R.string.ui_planning_shortcuts),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true
                                )
                            }
                        }
                    }
                }

                // Sleek 1-row Real Balances & Auto-Log entry
                item {
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(20.dp))
                            .clickable(onClick = onOpenAccounts)
                            .testTag("goals_open_accounts_card")
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 56.dp)
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(36.dp)
                                    .clip(CircleShape)
                                    .background(MaterialTheme.colorScheme.primaryContainer),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.AccountBalanceWallet,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.size(19.dp)
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = stringResource(R.string.ui_real_balances_auto_log),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = if (accountsSummary != null && (accountsSummary.totalLiquidCashCents > 0L || accountsSummary.totalSavingsCashCents > 0L || accountsSummary.totalCreditCardOwedCents > 0L)) {
                                        stringResource(R.string.ui_net_spendable_savings_format, formatCurrency(accountsSummary.netSpendableCashCents, false), formatCurrency(accountsSummary.totalSavingsCashCents, false))
                                    } else {
                                        stringResource(R.string.ui_track_accounts_bills)
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true
                                )
                            }
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }

                // Gentle ADHD Visual Reminders & Closest Win Spotlight
                if (state.savingsGoals.isNotEmpty()) {
                    item {
                        SavingsGentleReminderBanner(
                            goals = state.savingsGoals,
                            gentleRemindersEnabled = state.profile.gentleRemindersEnabled,
                            onQuickBoost = { goal, amt -> onContributeToSavings(goal, amt) },
                            onOpenCalmSettings = onOpenCalmSettings
                        )
                    }
                }

                // Tucked Timeline Simulator so Savings Jars stay high and clutter-free
                if (state.savingsGoals.any { it.targetAmountCents > it.currentAmountCents }) {
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Surface(
                                shape = RoundedCornerShape(18.dp),
                                color = MaterialTheme.colorScheme.surface,
                                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(18.dp))
                                    .clickable { showSavingsSimulator = !showSavingsSimulator }
                                    .testTag("toggle_savings_simulator")
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .heightIn(min = 50.dp)
                                        .padding(horizontal = 16.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        text = stringResource(if (showSavingsSimulator) R.string.ui_hide_payday_savings_simulator else R.string.ui_payday_savings_simulator),
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                    Icon(
                                        imageVector = if (showSavingsSimulator) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                            AnimatedVisibility(visible = showSavingsSimulator) {
                                SavingsTimelineSimulatorCard(goals = state.savingsGoals)
                            }
                        }
                    }
                }

                item {
                    SectionHeader(
                        title = stringResource(R.string.ui_your_savings_jars),
                        subtitle = stringResource(R.string.ui_eight_micro_milestones),
                        trailing = {
                            FilledTonalButton(
                                onClick = { showAddGoalDialog = true },
                                shape = RoundedCornerShape(16.dp),
                                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .testTag("add_savings_goal_button")
                            ) {
                                Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(modifier = Modifier.width(4.dp))
                                Text(stringResource(R.string.ui_new_jar), maxLines = 1, softWrap = false)
                            }
                        }
                    )
                }

                if (state.savingsGoals.isEmpty()) {
                    item {
                        EmptyCalmCard(
                            icon = Icons.Rounded.Savings,
                            title = stringResource(R.string.ui_plant_first_savings_jar),
                            message = stringResource(R.string.ui_first_savings_jar_message),
                            action = {
                                Button(
                                    onClick = { showAddGoalDialog = true },
                                    shape = RoundedCornerShape(18.dp),
                                    contentPadding = PaddingValues(horizontal = 20.dp, vertical = 12.dp),
                                    modifier = Modifier.heightIn(min = 48.dp)
                                ) {
                                    Text(stringResource(R.string.ui_create_savings_jar), maxLines = 1, softWrap = false)
                                }
                            }
                        )
                    }
                } else {
                    itemsIndexed(state.savingsGoals, key = { _, g -> g.id }) { _, goal ->
                        VisualSavingsJarCard(
                            goal = goal,
                            lowStimMode = state.profile.lowStimMode,
                            paydayCadence = state.profile.currentPaydayCadence(),
                            onQuickDeposit = { amt -> onContributeToSavings(goal, amt) },
                            onCustomDeposit = { customDepositGoal = goal },
                            onDelete = { onDeleteSavingsGoal(goal.id) },
                            onCelebrateMilestone = { milestone -> onCelebrateMilestone(goal, milestone) }
                        )
                    }
                }

                item {
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(20.dp))
                            .clickable(onClick = onOpenForecast)
                            .testTag("goals_open_forecast_card")
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 64.dp)
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(40.dp)
                                    .clip(CircleShape)
                                    .background(MaterialTheme.colorScheme.primaryContainer),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.CalendarMonth,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.size(20.dp)
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = stringResource(R.string.forecast_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = stringResource(R.string.forecast_intro),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true
                                )
                            }
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            } else {
                // Debt Summary & Strategy Selector
                item {
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(modifier = Modifier.padding(20.dp)) {
                            Text(
                                text = stringResource(R.string.ui_debt_total_remaining),
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                fontWeight = FontWeight.Bold
                            )
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = state.totalDebtRemainingCents?.let(::formatCurrency) ?: "—",
                                style = MaterialTheme.typography.displayMedium,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            Spacer(modifier = Modifier.height(12.dp))
                            Text(
                                text = stringResource(R.string.ui_debt_payoff_order),
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                            Spacer(modifier = Modifier.height(6.dp))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                DebtStrategy.entries.forEach { strat ->
                                    val shortLabel = when (strat) {
                                        DebtStrategy.SNOWBALL -> stringResource(R.string.ui_debt_snowball)
                                        DebtStrategy.AVALANCHE -> stringResource(R.string.ui_debt_avalanche)
                                    }
                                    FilterChip(
                                        selected = state.debtStrategy == strat,
                                        onClick = { onSelectDebtStrategy(strat) },
                                        label = {
                                            Text(
                                                text = shortLabel,
                                                softWrap = true
                                            )
                                        },
                                        modifier = Modifier
                                            .weight(1f)
                                            .heightIn(min = 48.dp)
                                    )
                                }
                            }
                            Spacer(modifier = Modifier.height(4.dp))
                            Text(
                                text = stringResource(
                                    when (state.debtStrategy) {
                                        DebtStrategy.SNOWBALL -> R.string.ui_debt_snowball_sub
                                        DebtStrategy.AVALANCHE -> R.string.ui_debt_avalanche_sub
                                    }
                                ),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }

                if (state.sortedDebts.any { !it.paidOff && it.currentBalanceCents > 0L }) {
                    item {
                        DebtPayoffSimulatorCard(
                            debts = state.sortedDebts,
                            strategy = state.debtStrategy
                        )
                    }
                }

                item {
                    SectionHeader(
                        title = stringResource(R.string.ui_debt_active_title),
                        subtitle = stringResource(R.string.ui_debt_active_subtitle),
                        trailing = {
                            FilledTonalButton(
                                onClick = { showAddDebtDialog = true },
                                shape = RoundedCornerShape(16.dp),
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .testTag("add_debt_button")
                            ) {
                                Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(modifier = Modifier.width(4.dp))
                                Text(stringResource(R.string.ui_add_debt))
                            }
                        }
                    )
                }

                if (state.sortedDebts.isEmpty()) {
                    item {
                        EmptyCalmCard(
                            icon = Icons.Rounded.CreditCard,
                            title = stringResource(R.string.ui_debt_empty_title),
                            message = stringResource(R.string.ui_debt_empty_message),
                            action = {
                                Button(
                                    onClick = { showAddDebtDialog = true },
                                    shape = RoundedCornerShape(18.dp),
                                    modifier = Modifier.height(48.dp)
                                ) {
                                    Text(stringResource(R.string.ui_track_debt))
                                }
                            }
                        )
                    }
                } else {
                    itemsIndexed(state.sortedDebts, key = { _, d -> d.id }) { index, debt ->
                        DebtCard(
                            debt = debt,
                            isTopPriority = index == 0 && !debt.paidOff,
                            onPay = { payingDebt = debt },
                            minimum = com.example.finance.PersonalCashPlan.debtMinimum(debt, state.transactions, state.asOfMillis),
                            onStatement = { statementDebt = debt },
                            onDelete = { onDeleteDebt(debt.id) }
                        )
                    }
                }
            }
        }
    }

    if (showAddGoalDialog) {
        AddSavingsGoalDialog(
            paydayCadence = state.profile.currentPaydayCadence(),
            taxAwareEnabled = state.profile.taxAwareEnabled,
            onDismiss = { showAddGoalDialog = false },
            onSave = { name, iconKey, target, initial, targetDateMillis ->
                onAddSavingsGoal(name, iconKey, target, initial, targetDateMillis)
                showAddGoalDialog = false
            }
        )
    }

    customDepositGoal?.let { goal ->
        AmountInputDialog(
            title = stringResource(R.string.ui_savings_add_title, goal.name),
            subtitle = stringResource(R.string.ui_savings_add_subtitle),
            confirmLabel = stringResource(R.string.ui_savings_add_confirm),
            onDismiss = { customDepositGoal = null },
            onConfirm = { amt ->
                onContributeToSavings(goal, amt)
                customDepositGoal = null
            }
        )
    }

    if (showAddDebtDialog) {
        AddDebtDialog(
            onDismiss = { showAddDebtDialog = false },
            onSave = { name, orig, curr, apr, minPay, due ->
                onAddDebt(name, orig, curr, apr, minPay, due)
                showAddDebtDialog = false
            }
        )
    }

    payingDebt?.let { debt ->
        DebtPaymentDialog(
            debt = debt,
            suggestedMinimumCents = com.example.finance.PersonalCashPlan.outstandingMinimum(debt, state.transactions, state.asOfMillis),
            sourceAccounts = cashAccounts.filter { !it.parsedType().isLiability },
            defaultAccountId = defaultAccountId,
            budgets = state.budgets,
            onDismiss = { payingDebt = null },
            onConfirm = { amt, fromAccountId, budgetCategoryId, budgetCategoryName, reduction ->
                onLogDebtPayment(debt, amt, fromAccountId, budgetCategoryId, budgetCategoryName, reduction)
                payingDebt = null
            }
        )
    }
    statementDebt?.let { debt ->
        DebtStatementDialog(debt, onDismiss = { statementDebt = null }) { closed, due, min ->
            onRecordDebtStatement(debt, closed, due, min)
            statementDebt = null
        }
    }

}



@Composable
private fun DebtCard(
    debt: DebtItem,
    isTopPriority: Boolean,
    onPay: () -> Unit,
    minimum: com.example.finance.PersonalCashPlan.DebtMinimum?,
    onStatement: () -> Unit,
    onDelete: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    val daysUntilDue = minimum?.let { java.time.temporal.ChronoUnit.DAYS.between(java.time.LocalDate.now(), it.due).toInt().coerceAtLeast(0) } ?: daysUntilDayOfMonth(debt.dueDayOfMonth)
    val paidPct = (debt.paidFraction() * 100f).toInt()

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = if (isTopPriority) 3.dp else 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(18.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = debt.name,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold
                        )
                        if (debt.paidOff) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = extended.sparkGoldContainer
                            ) {
                                Text(
                                    text = stringResource(R.string.ui_debt_paid_off),
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.Bold,
                                    color = extended.onSparkGoldContainer,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        } else if (isTopPriority) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = MaterialTheme.colorScheme.primaryContainer
                            ) {
                                Text(
                                    text = stringResource(R.string.ui_debt_focus_next),
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        }
                    }
                    Spacer(modifier = Modifier.height(3.dp))
                    Text(
                        text = stringResource(
                            R.string.ui_debt_apr_min_format,
                            debt.aprBasisPoints / 100.0,
                            formatCurrency(debt.minimumPaymentCents)
                        ),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                IconButton(onClick = onDelete) {
                    Icon(
                        imageVector = Icons.Rounded.DeleteOutline,
                        contentDescription = stringResource(R.string.ui_debt_delete_cd, debt.name),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }

            Spacer(modifier = Modifier.height(10.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Bottom
            ) {
                Text(
                    text = formatCurrency(debt.currentBalanceCents),
                    style = MaterialTheme.typography.headlineMedium,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Text(
                    text = stringResource(R.string.ui_debt_crushed_format, paidPct),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                    fontWeight = FontWeight.SemiBold
                )
            }

            Spacer(modifier = Modifier.height(8.dp))
            CalmProgressBar(
                progress = debt.paidFraction(),
                fillColor = if (debt.paidOff) extended.sparkGold else MaterialTheme.colorScheme.primary,
                height = 10.dp
            )

            Spacer(modifier = Modifier.height(12.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Icon(
                        imageVector = if (debt.paidOff) Icons.Rounded.CheckCircle else Icons.Rounded.CalendarMonth,
                        contentDescription = null,
                        tint = if (!debt.paidOff && daysUntilDue <= 5) extended.gentleAlert else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = if (debt.paidOff) {
                            stringResource(R.string.ui_debt_zero_balance_done)
                        } else if (minimum?.refreshNeeded == true) {
                            stringResource(R.string.ui_debt_statement_refresh)
                        } else if (minimum?.statementBased == true) {
                            stringResource(R.string.ui_debt_statement_due, minimum.due.toString())
                        } else {
                            stringResource(R.string.ui_debt_due_estimate)
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = if (!debt.paidOff && daysUntilDue <= 5) extended.gentleAlert else MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                if (!debt.paidOff) {
                    Button(
                        onClick = onPay,
                        shape = RoundedCornerShape(14.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = MaterialTheme.colorScheme.primary
                        ),
                        modifier = Modifier.height(48.dp)
                    ) {
                        Text(stringResource(R.string.ui_log_payment))
                    }
                }
            }
            if (!debt.paidOff) {
                TextButton(onClick = onStatement) { Text(stringResource(R.string.ui_debt_record_statement)) }
                if (minimum != null) Text(stringResource(R.string.ui_debt_min_remaining, formatCurrency(minimum.remainingCents)),
                    style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AddSavingsGoalDialog(
    paydayCadence: PaydayCadence,
    taxAwareEnabled: Boolean,
    onDismiss: () -> Unit,
    onSave: (name: String, iconKey: String, targetCents: Long, initialCents: Long, targetDateMillis: Long) -> Unit
) {
    var name by remember { mutableStateOf("") }
    var iconKey by remember { mutableStateOf("savings") }
    var targetText by remember { mutableStateOf("") }
    var initialText by remember { mutableStateOf("0") }
    var selectedDatePreset by remember { mutableIntStateOf(0) } // 0=None, 1=3m, 2=6m, 3=1y, 4=Tax Day
    val target = parseCanadianAmountCents(targetText)
    val initialCents = parseCanadianAmountCents(initialText) ?: 0L
    val valid = name.trim().isNotEmpty() && target != null && target > 0L
    val extended = LocalKindBudgetColors.current

    val targetDateMillis = remember(selectedDatePreset) {
        when (selectedDatePreset) {
            1 -> Calendar.getInstance().apply { add(Calendar.MONTH, 3) }.timeInMillis
            2 -> Calendar.getInstance().apply { add(Calendar.MONTH, 6) }.timeInMillis
            3 -> Calendar.getInstance().apply { add(Calendar.YEAR, 1) }.timeInMillis
            4 -> {
                val now = Calendar.getInstance()
                val taxCal = Calendar.getInstance().apply {
                    set(Calendar.MONTH, Calendar.APRIL)
                    set(Calendar.DAY_OF_MONTH, 15)
                    set(Calendar.HOUR_OF_DAY, 12)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                    if (timeInMillis <= now.timeInMillis) {
                        add(Calendar.YEAR, 1)
                    }
                }
                taxCal.timeInMillis
            }
            else -> 0L
        }
    }

    val previewGoal = remember(target, initialCents, targetDateMillis) {
        SavingsGoal(
            targetAmountCents = (target ?: 0L).coerceAtLeast(0L),
            currentAmountCents = initialCents.coerceAtLeast(0L),
            targetDateMillis = targetDateMillis
        )
    }
    val previewPerPayday = previewGoal.suggestedPerPaydayCents(paydayCadence)

    val quickIdeas = buildList {
        if (taxAwareEnabled) {
            add(Triple("Tax Reserve", "1000", "savings"))
        }
        add(Triple("ADHD Tax Cushion", "250", "spa"))
        add(Triple("Emergency Peace Fund", "1000", "home"))
        add(Triple("Guilt-Free Treat", "150", "sparkles"))
        add(Triple("Calm Getaway", "600", "umbrella"))
    }

    val datePresets = listOf(
        0 to "No date",
        1 to "3 mo",
        2 to "6 mo",
        3 to "1 yr",
        4 to "Tax Day"
    )

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_new_savings_jar)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = "Quick ideas (optional)",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    quickIdeas.forEach { (ideaName, suggestedTarget, suggestedIcon) ->
                        FilterChip(
                            selected = name == ideaName,
                            onClick = {
                                name = ideaName
                                iconKey = suggestedIcon
                                if (targetText.isBlank()) targetText = suggestedTarget
                                if (ideaName == "Tax Reserve") selectedDatePreset = 4
                            },
                            label = { Text(ideaName, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                Text(
                    text = "Visual jar icon",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    SavingsGoalIconOptions.forEach { opt ->
                        FilterChip(
                            selected = iconKey == opt.key,
                            onClick = { iconKey = opt.key },
                            leadingIcon = {
                                Icon(
                                    imageVector = opt.icon,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                            },
                            label = { Text(stringResource(opt.labelRes), softWrap = true) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(60) },
                    label = { Text(stringResource(R.string.ui_goal_name)) },
                    placeholder = { Text(stringResource(R.string.ui_e_g_calm_emergency_cushion)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = targetText,
                    onValueChange = { targetText = it },
                    label = { Text(stringResource(R.string.ui_target_amount)) },
                    placeholder = { Text(stringResource(R.string.ui_500)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = initialText,
                    onValueChange = { initialText = it },
                    label = { Text(stringResource(R.string.ui_already_saved)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Text(
                    text = "Target date (auto payday pace)",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    datePresets.forEach { (presetId, label) ->
                        FilterChip(
                            selected = selectedDatePreset == presetId,
                            onClick = { selectedDatePreset = presetId },
                            label = { Text(label, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                if (previewPerPayday != null && previewPerPayday > 0L) {
                    val cadenceUnit = when (paydayCadence) {
                        PaydayCadence.WEEKLY -> "week"
                        PaydayCadence.BIWEEKLY -> "paycheck"
                        PaydayCadence.MONTHLY -> "month"
                        PaydayCadence.VARIABLE -> "payday"
                    }
                    Surface(
                        shape = RoundedCornerShape(14.dp),
                        color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.72f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier.padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.CalendarMonth,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(18.dp)
                            )
                            Text(
                                text = "Auto pace: ~${formatCurrency(previewPerPayday, false)} per $cadenceUnit hits this jar right on time.",
                                style = MaterialTheme.typography.bodySmall,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer
                            )
                        }
                    }
                }
                if (target != null && target > 0L) {
                    val firstSeedAmountCents = ((target * 5L + 99L) / 100L).coerceAtLeast(100L)
                    Surface(
                        shape = RoundedCornerShape(14.dp),
                        color = extended.sparkGoldContainer.copy(alpha = 0.75f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier.padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = extended.sparkGold,
                                modifier = Modifier.size(18.dp)
                            )
                            Text(
                                text = "First 5% win (\"${SavingsMilestones.all.first().title}\") unlocks at just ${formatCurrency(firstSeedAmountCents, false)} — plus 7 more milestone celebrations!",
                                style = MaterialTheme.typography.bodySmall,
                                color = extended.onSparkGoldContainer
                            )
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    target?.let {
                        onSave(name.trim(), iconKey, it, initialCents.coerceAtLeast(0L), targetDateMillis)
                    }
                },
                enabled = valid,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_plant_jar))
            }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@Composable
private fun AddDebtDialog(
    onDismiss: () -> Unit,
    onSave: (name: String, originalCents: Long, currentCents: Long, aprBasisPoints: Long, minPayCents: Long, dueDay: Long) -> Unit
) {
    var name by remember { mutableStateOf("") }
    var balanceText by remember { mutableStateOf("") }
    var aprText by remember { mutableStateOf("18.9") }
    var minPayText by remember { mutableStateOf("35") }
    var dueDayText by remember { mutableStateOf("15") }

    val balance = parseCanadianAmountCents(balanceText)
    val aprBasisPoints = parseCanadianAmountCents(aprText) ?: 0L
    val minPayCents = parseCanadianAmountCents(minPayText) ?: 0L
    val dueDay = (dueDayText.toLongOrNull() ?: 15L).coerceIn(1L, 31L)
    val valid = name.trim().isNotEmpty() && balance != null && balance > 0L

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_track_debt)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(60) },
                    label = { Text(stringResource(R.string.ui_debt_name)) },
                    placeholder = { Text(stringResource(R.string.ui_e_g_cozy_credit_card)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = balanceText,
                    onValueChange = { balanceText = it },
                    label = { Text(stringResource(R.string.ui_current_balance)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = aprText,
                        onValueChange = { aprText = it },
                        label = { Text(stringResource(R.string.ui_apr)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        modifier = Modifier.weight(1f)
                    )
                    OutlinedTextField(
                        value = minPayText,
                        onValueChange = { minPayText = it },
                        label = { Text(stringResource(R.string.ui_min_pay)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        modifier = Modifier.weight(1f)
                    )
                }
                OutlinedTextField(
                    value = dueDayText,
                    onValueChange = { dueDayText = it },
                    label = { Text(stringResource(R.string.ui_monthly_due_day_131)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    balance?.let {
                        onSave(name.trim(), it, it, aprBasisPoints.coerceIn(0L, 10_000L), minPayCents.coerceAtLeast(0L), dueDay)
                    }
                },
                enabled = valid
            ) {
                Text(stringResource(R.string.ui_add_debt))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@Composable
private fun AmountInputDialog(
    title: String,
    subtitle: String,
    initialAmount: String = "",
    confirmLabel: String,
    onDismiss: () -> Unit,
    onConfirm: (Long) -> Unit
) {
    var text by remember { mutableStateOf(initialAmount) }
    val amount = parseCanadianAmountCents(text)

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    label = { Text(stringResource(R.string.ui_amount)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = { amount?.let(onConfirm) },
                enabled = amount != null && amount > 0L
            ) {
                Text(confirmLabel)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DebtPaymentDialog(
    debt: DebtItem,
    suggestedMinimumCents: Long?,
    sourceAccounts: List<CashAccount>,
    defaultAccountId: String?,
    budgets: List<BudgetCategory>,
    onDismiss: () -> Unit,
    onConfirm: (
        amountCents: Long,
        fromAccountId: String?,
        budgetCategoryId: String?,
        budgetCategoryName: String?,
        balanceReductionCents: Long
    ) -> Unit
) {
    val initialAmount = remember(debt.id) {
        val suggestedCents = when {
            suggestedMinimumCents != null && suggestedMinimumCents > 0L -> suggestedMinimumCents.coerceAtMost(debt.currentBalanceCents)
            suggestedMinimumCents == 0L -> 0L
            debt.minimumPaymentCents > 0L -> debt.minimumPaymentCents.coerceAtMost(debt.currentBalanceCents)
            debt.currentBalanceCents > 0L -> debt.currentBalanceCents
            else -> 0L
        }
        if (suggestedCents > 0L) "%.2f".format(suggestedCents / 100.0) else ""
    }
    var amountText by remember(debt.id) { mutableStateOf(initialAmount) }
    var separateReduction by remember(debt.id) { mutableStateOf(false) }
    var reductionText by remember(debt.id) { mutableStateOf("") }
    var selectedAccountId by remember(debt.id, sourceAccounts, defaultAccountId) {
        mutableStateOf(
            defaultAccountId?.takeIf { id -> sourceAccounts.any { it.id == id } }
        )
    }
    var countInBudget by remember(debt.id) { mutableStateOf(false) }
    var selectedBudget by remember(debt.id, budgets) { mutableStateOf(budgets.firstOrNull()) }

    val amount = parseCanadianAmountCents(amountText)
    val reduction = if (separateReduction) parseCanadianAmountCents(reductionText) else amount
    val exceedsBalance = reduction != null && reduction > debt.currentBalanceCents
    val valid = amount != null && amount > 0L && reduction != null && reduction >= 0L && reduction <= amount && !exceedsBalance && (!countInBudget || selectedBudget != null)

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_debt_pay_title, debt.name)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = stringResource(
                        R.string.ui_debt_pay_subtitle,
                        formatCurrency(debt.currentBalanceCents),
                        formatCurrency(debt.minimumPaymentCents)
                    ),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_amount)) },
                    supportingText = if (exceedsBalance) {
                        { Text(stringResource(R.string.ui_debt_pay_exceeds_balance)) }
                    } else null,
                    isError = exceedsBalance,
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Row(verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                        .toggleable(value = separateReduction, role = Role.Checkbox, onValueChange = { separateReduction = it })) {
                    Checkbox(checked = separateReduction, onCheckedChange = null)
                    Text(stringResource(R.string.ui_debt_split_payment))
                }
                if (separateReduction) OutlinedTextField(reductionText, { reductionText = it },
                    label = { Text(stringResource(R.string.ui_debt_balance_reduction)) },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true,
                    modifier = Modifier.fillMaxWidth())
                Text(stringResource(R.string.ui_debt_split_hint), style = MaterialTheme.typography.bodySmall)
                if (sourceAccounts.isNotEmpty()) {
                    Text(
                        text = stringResource(R.string.ui_debt_from_account_label),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        FilterChip(
                            selected = selectedAccountId == null,
                            onClick = { selectedAccountId = null },
                            label = { Text(stringResource(R.string.ui_debt_no_account), maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                        sourceAccounts.forEach { account ->
                            FilterChip(
                                selected = selectedAccountId == account.id,
                                onClick = { selectedAccountId = account.id },
                                label = {
                                    Text(
                                        text = "${account.name} (${formatCurrency(account.balanceCents, false)})",
                                        softWrap = true
                                    )
                                },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                    }
                }
                if (budgets.isNotEmpty()) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                            .toggleable(
                                value = countInBudget,
                                role = Role.Checkbox,
                                onValueChange = { countInBudget = it }
                            )
                    ) {
                        Checkbox(checked = countInBudget, onCheckedChange = null)
                        Text(
                            text = stringResource(R.string.ui_debt_also_budget_label),
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                    if (countInBudget) {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            budgets.forEach { bucket ->
                                FilterChip(
                                    selected = selectedBudget?.id == bucket.id,
                                    onClick = { selectedBudget = bucket },
                                    label = { Text(bucket.name, softWrap = true) },
                                    modifier = Modifier.heightIn(min = 48.dp)
                                )
                            }
                        }
                    }
                }
                if (selectedAccountId != null && !countInBudget) {
                    Text(
                        text = stringResource(R.string.ui_debt_transfer_hint),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    val parsed = amount ?: return@Button
                    val bucket = if (countInBudget) selectedBudget else null
                    onConfirm(parsed, selectedAccountId, bucket?.id, bucket?.name, requireNotNull(reduction))
                },
                enabled = valid,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_debt_pay_confirm))
            }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@Composable
private fun DebtStatementDialog(debt: DebtItem, onDismiss: () -> Unit, onSave: (Long, Long, Long) -> Unit) {
    var closed by remember(debt.id) { mutableStateOf(debt.statementClosedEpochDay?.let { java.time.LocalDate.ofEpochDay(it).toString() }.orEmpty()) }
    var due by remember(debt.id) { mutableStateOf(debt.statementDueEpochDay?.let { java.time.LocalDate.ofEpochDay(it).toString() }.orEmpty()) }
    var min by remember(debt.id) { mutableStateOf("%.2f".format(debt.minimumPaymentCents / 100.0)) }
    val c = runCatching { java.time.LocalDate.parse(closed).toEpochDay() }.getOrNull()
    val d = runCatching { java.time.LocalDate.parse(due).toEpochDay() }.getOrNull()
    val m = parseCanadianAmountCents(min)
    val valid = c != null && d != null && m != null && c in 10957L..java.time.LocalDate.now().toEpochDay() &&
        d > c && d <= c + 90 && m >= 0L && m <= 100_000_000L
    WorkflowSheetDialog(onDismissRequest = onDismiss, title = { Text(stringResource(R.string.ui_debt_record_statement)) },
        text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(R.string.ui_debt_statement_hint))
            OutlinedTextField(closed, { closed = it }, label = { Text(stringResource(R.string.ui_debt_statement_closed)) }, singleLine = true)
            OutlinedTextField(due, { due = it }, label = { Text(stringResource(R.string.ui_debt_statement_due_input)) }, singleLine = true)
            OutlinedTextField(min, { min = it }, label = { Text(stringResource(R.string.ui_debt_statement_minimum)) }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
        } }, confirmButton = { Button(enabled = valid, onClick = { onSave(requireNotNull(c), requireNotNull(d), requireNotNull(m)) }) {
            Text(stringResource(R.string.ui_save))
        } }, dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) } })
}
