package com.example.ui.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.AccountBalanceWallet
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CloudSync
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.FileUpload
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.WbSunny
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.CashAccount
import com.example.data.FinancialSyncStatus
import com.example.data.HomeQuickPin
import com.example.data.RecurringRule
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.TransactionEntryType
import com.example.data.computeAccountSummary
import com.example.data.findNextPayday
import com.example.finance.CanadianLocale
import com.example.ui.FavoriteSpendTemplate
import com.example.ui.HomeFocusPolicy
import com.example.ui.HomeNextAction
import com.example.ui.KindBudgetUiState
import com.example.ui.UndoRecord
import com.example.ui.components.GentleStreakCalendarCard
import com.example.ui.components.WorkflowSheetDialog
import com.example.ui.components.OverviewBudgetCuesCard
import com.example.ui.components.OverviewSavingsVisualReminderCard
import com.example.ui.components.UndoRedoQuickStrip
import com.example.ui.components.formatCurrency
import com.example.ui.components.formatShortDate
import com.example.ui.components.iconForKey
import com.example.ui.theme.LocalKindBudgetColors
import com.example.ui.theme.LocalKindBudgetTextScale
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * KindBudget Today home: combines the warm, botanical hero aesthetic and tactile quick-action tiles
 * with clean ADHD-friendly focus mode, transparent calculation drawer, and all built-in tools.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TodayHomeScreen(
    state: KindBudgetUiState.Ready,
    onToggleFocusMode: (Boolean) -> Unit,
    onOpenDailyCheckIn: () -> Unit,
    onLogNoSpendWin: () -> Unit,
    onLogFavoriteSpend: (FavoriteSpendTemplate) -> Unit,
    onOpenQuickLog: (Long?) -> Unit,
    onOpenVoiceDump: (autoStartMic: Boolean) -> Unit,
    onOpenSmartDrop: () -> Unit,
    onOpenAffordabilityCheck: () -> Unit,
    onOpenTaxRadar: () -> Unit,
    onOpenFreshStart: () -> Unit,
    onOpenImpulsePause: () -> Unit,
    onOpenRewardsVault: () -> Unit,
    onQuickBoostSavings: (SavingsGoal, Long) -> Unit,
    onNavigateToSpend: () -> Unit,
    onNavigateToGoals: () -> Unit,
    onNavigateToShield: () -> Unit,
    modifier: Modifier = Modifier,
    undoStack: List<UndoRecord> = emptyList(),
    redoStack: List<UndoRecord> = emptyList(),
    isApplyingUndoRedo: Boolean = false,
    onUndo: () -> Unit = {},
    onRedo: () -> Unit = {},
    onOpenActionHistory: () -> Unit = {},
    onOpenBudgetSetup: () -> Unit = onOpenRewardsVault,
    onNavigateToTransactions: () -> Unit = onNavigateToSpend,
    paydayReviewDue: Boolean = false,
    forecastReviewDue: Boolean = false,
    onRetrySync: () -> Unit = {},
    onOpenForecast: () -> Unit = {},
    onReviewForecast: () -> Unit = onOpenForecast,
    cashAccounts: List<CashAccount> = emptyList(),
    recurringRules: List<RecurringRule> = emptyList(),
    quickPins: List<HomeQuickPin> = HomeQuickPin.defaultPins,
    onOpenAccounts: (initialTab: Int) -> Unit = {},
    onOpenInstantText: () -> Unit = {},
    onOpenCustomizePins: () -> Unit = {}
) {
    val extended = LocalKindBudgetColors.current
    val focus = HomeFocusPolicy.isFocusHome(state.profile.personalHomeMode)
    val hasPlan = HomeFocusPolicy.hasPlan(state.totalMonthlyBudgetCents)
    val urgentCount = state.radarSummary.urgentCount
    val next = HomeFocusPolicy.nextAction(hasPlan, urgentCount, state.remainingThisMonthCents, paydayReviewDue, forecastReviewDue)
    val accountSummary = remember(cashAccounts) { computeAccountSummary(cashAccounts) }
    val nextPayday = if (state.scheduleSyncStatus == com.example.data.FinancialSyncStatus.CONFIRMED)
        findNextPayday(recurringRules, state.asOfMillis) else null
    var toolsExpanded by rememberSaveable(state.profile.userId) { mutableStateOf(false) }
    var planDetails by rememberSaveable(state.profile.userId) { mutableStateOf(false) }
    var repeatFavorite by remember { mutableStateOf<FavoriteSpendTemplate?>(null) }

    val primaryActionTitle = when (next) {
        HomeNextAction.REVIEW_BILLS -> R.string.personal_review_bills
        HomeNextAction.SET_PLAN -> R.string.personal_set_plan
        HomeNextAction.REVIEW_SPENDING -> R.string.personal_review_spending
        HomeNextAction.REVIEW_PAYDAY_PLAN -> R.string.payday_review_due
        HomeNextAction.REVIEW_FORECAST -> R.string.forecast_review_due
        HomeNextAction.LOG_ACTIVITY -> R.string.personal_log_activity
    }
    val primaryActionDetail = when (next) {
        HomeNextAction.REVIEW_BILLS -> pluralStringResource(R.plurals.personal_bills_due, urgentCount, urgentCount)
        HomeNextAction.SET_PLAN -> stringResource(R.string.personal_set_plan_hint)
        HomeNextAction.REVIEW_SPENDING -> stringResource(R.string.personal_review_spending_hint)
        HomeNextAction.REVIEW_PAYDAY_PLAN -> stringResource(R.string.payday_review_due_hint)
        HomeNextAction.REVIEW_FORECAST -> stringResource(R.string.forecast_review_hint)
        HomeNextAction.LOG_ACTIVITY -> stringResource(R.string.personal_log_hint)
    }
    val primaryActionIcon = when (next) {
        HomeNextAction.REVIEW_BILLS -> Icons.Rounded.NotificationsActive
        HomeNextAction.SET_PLAN -> Icons.Rounded.Tune
        HomeNextAction.REVIEW_SPENDING -> Icons.AutoMirrored.Rounded.ReceiptLong
        HomeNextAction.REVIEW_PAYDAY_PLAN -> Icons.Rounded.CalendarMonth
        HomeNextAction.REVIEW_FORECAST -> Icons.Rounded.CalendarMonth
        HomeNextAction.LOG_ACTIVITY -> Icons.Rounded.Add
    }
    val onRunPrimaryAction: () -> Unit = {
        when (next) {
            HomeNextAction.REVIEW_BILLS -> onOpenTaxRadar()
            HomeNextAction.SET_PLAN -> onOpenBudgetSetup()
            HomeNextAction.REVIEW_SPENDING -> onNavigateToTransactions()
            HomeNextAction.REVIEW_PAYDAY_PLAN -> onOpenFreshStart()
            HomeNextAction.REVIEW_FORECAST -> onReviewForecast()
            HomeNextAction.LOG_ACTIVITY -> onOpenQuickLog(null)
        }
    }

    Box(modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 16.dp, bottom = 96.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // Personal warm greeting header with compact Focus/Full toggle & Calm Settings button
            item(key = "header") {
                TodayGreetingHeader(
                    state = state,
                    focus = focus,
                    onOpenRewardsVault = onOpenRewardsVault,
                    onToggleFocusMode = onToggleFocusMode
                )
            }

            // Signature Botanical Gradient Hero Card with integrated contextual Next Action + transparent calculation drawer
            item(key = "budget") {
                val heroInk = if (extended.lowStimEnabled) MaterialTheme.colorScheme.onSurface else extended.onHero
                val heroInset = if (extended.lowStimEnabled) MaterialTheme.colorScheme.surfaceVariant else heroInk.copy(alpha = 0.13f)
                val heroBackgroundModifier = if (extended.lowStimEnabled) {
                    Modifier.background(MaterialTheme.colorScheme.surface)
                } else {
                    Modifier.background(
                        Brush.linearGradient(
                            colors = listOf(extended.heroStart, lerp(extended.heroStart, extended.heroEnd, 0.22f))
                        )
                    )
                }

                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(26.dp),
                    color = Color.Transparent,
                    border = if (extended.lowStimEnabled) BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant) else null,
                    tonalElevation = 0.dp,
                    shadowElevation = if (extended.lowStimEnabled) 0.dp else 1.dp
                ) {
                    Column(
                        modifier = heroBackgroundModifier
                            .fillMaxWidth()
                            .padding(20.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        if (state.syncStatus != FinancialSyncStatus.CONFIRMED) {
                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = heroInset
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 12.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.CloudSync,
                                        contentDescription = null,
                                        tint = heroInk,
                                        modifier = Modifier.size(18.dp)
                                    )
                                    Text(
                                        text = stringResource(
                                            if (state.syncStatus == FinancialSyncStatus.PENDING) {
                                                R.string.reliability_pending
                                            } else {
                                                R.string.reliability_cached
                                            }
                                        ),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = heroInk,
                                        modifier = Modifier
                                            .weight(1f)
                                            .semantics { liveRegion = LiveRegionMode.Polite }
                                    )
                                    TextButton(
                                        onClick = onRetrySync,
                                        colors = ButtonDefaults.textButtonColors(contentColor = heroInk),
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text(
                                            text = stringResource(R.string.reliability_retry),
                                            fontWeight = FontWeight.Bold
                                        )
                                    }
                                }
                            }
                        }

                        FlowRow(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                            itemVerticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = stringResource(R.string.personal_daily_budget),
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.SemiBold,
                                color = heroInk.copy(alpha = 0.88f),
                                softWrap = true,
                                modifier = Modifier.semantics { heading() }
                            )
                            Surface(
                                shape = RoundedCornerShape(999.dp),
                                color = if (extended.lowStimEnabled) MaterialTheme.colorScheme.surfaceVariant else extended.heroPanel,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(999.dp))
                                    .clickable { onOpenAccounts(1) }
                                    .testTag("home_payday_countdown_pill")
                            ) {
                                Text(
                                    text = when {
                                        nextPayday != null && nextPayday.daysUntil == 0 -> stringResource(R.string.home_payday_today)
                                        nextPayday != null -> stringResource(R.string.home_days_to_payday, nextPayday.daysUntil)
                                        else -> stringResource(R.string.home_days_left_short, state.daysLeftInMonth)
                                    },
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    color = heroInk,
                                    maxLines = 1,
                                    softWrap = false,
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)
                                )
                            }
                        }

                        if (state.confirmedEstimate) {
                            Text(
                                text = state.safeToSpendTodayCents?.let(::formatCurrency) ?: "—",
                                style = MaterialTheme.typography.displayLarge,
                                fontWeight = FontWeight.Bold,
                                color = heroInk,
                                modifier = Modifier.testTag("home_daily_budget_amount")
                            )
                            Text(
                                text = stringResource(if (state.cashPosition.availableCents != null)
                                    R.string.personal_budget_cash_capped else R.string.personal_budget_estimate),
                                style = MaterialTheme.typography.bodySmall,
                                color = heroInk.copy(alpha = 0.85f)
                            )
                        } else {
                            Text(
                                text = stringResource(
                                    if (hasPlan || state.totalMonthlyBudgetCents == null) {
                                        R.string.reliability_unavailable
                                    } else {
                                        R.string.personal_no_plan
                                    }
                                ),
                                style = MaterialTheme.typography.headlineMedium,
                                fontWeight = FontWeight.Bold,
                                color = heroInk,
                                modifier = Modifier.semantics { heading() }
                            )
                            Text(
                                text = stringResource(
                                    if (hasPlan || state.totalMonthlyBudgetCents == null) {
                                        R.string.reliability_review_amounts
                                    } else {
                                        R.string.personal_no_plan_explanation
                                    }
                                ),
                                style = MaterialTheme.typography.bodyMedium,
                                color = heroInk.copy(alpha = 0.86f)
                            )
                        }

                        // Integrated primary contextual CTA inside the hero card
                        Column(
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                            modifier = Modifier.padding(top = 4.dp)
                        ) {
                            if (next != HomeNextAction.LOG_ACTIVITY) {
                                Surface(
                                    shape = RoundedCornerShape(14.dp),
                                    color = heroInset
                                ) {
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .padding(horizontal = 12.dp, vertical = 8.dp),
                                        verticalArrangement = Arrangement.spacedBy(2.dp)
                                    ) {
                                        Text(
                                            text = stringResource(R.string.personal_next_action),
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = heroInk.copy(alpha = 0.85f)
                                        )
                                        Text(
                                            text = primaryActionDetail,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = heroInk
                                        )
                                    }
                                }
                            }

                            Button(
                                onClick = onRunPrimaryAction,
                                shape = RoundedCornerShape(14.dp),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = extended.heroButtonBg,
                                    contentColor = extended.heroButtonText
                                ),
                                contentPadding = PaddingValues(horizontal = 18.dp, vertical = 14.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 50.dp)
                                    .testTag(
                                        if (next == HomeNextAction.LOG_ACTIVITY) "home_quick_log_button"
                                        else "home_next_action"
                                    )
                            ) {
                                Icon(
                                    imageVector = primaryActionIcon,
                                    contentDescription = null,
                                    modifier = Modifier.size(20.dp)
                                )
                                Spacer(modifier = Modifier.width(8.dp))
                                Text(
                                    text = stringResource(primaryActionTitle),
                                    style = MaterialTheme.typography.labelLarge,
                                    fontWeight = FontWeight.Bold,
                                    softWrap = true
                                )
                            }
                        }

                        // Subtle expandable calculation disclosure tucked cleanly inside the hero
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .clickable { planDetails = !planDetails }
                                .heightIn(min = 48.dp)
                                .padding(horizontal = 4.dp)
                                .testTag("home_plan_details"),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = stringResource(
                                    if (planDetails) R.string.personal_hide_plan else R.string.personal_show_plan
                                ),
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = heroInk.copy(alpha = 0.9f)
                            )
                            Icon(
                                imageVector = if (planDetails) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                contentDescription = null,
                                tint = heroInk.copy(alpha = 0.9f),
                                modifier = Modifier.size(20.dp)
                            )
                        }

                        AnimatedVisibility(
                            visible = planDetails,
                            enter = expandVertically(),
                            exit = shrinkVertically()
                        ) {
                            Surface(
                                shape = RoundedCornerShape(18.dp),
                                color = heroInset
                            ) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    HeroDetailRow(
                                        R.string.personal_month_plan,
                                        state.totalMonthlyBudgetCents?.let(::formatCurrency) ?: "—",
                                        heroInk
                                    )
                                    HeroDetailRow(
                                        R.string.personal_spent_recorded,
                                        state.totalSpentThisMonthCents?.let(::formatCurrency) ?: "—",
                                        heroInk
                                    )
                                    if ((state.thisMonthIncomeCents ?: 0L) > 0L) {
                                        HeroDetailRow(
                                            R.string.personal_extra_income,
                                            state.thisMonthIncomeCents?.let(::formatCurrency) ?: "—",
                                            heroInk
                                        )
                                        Text(
                                            text = stringResource(R.string.reliability_income_separate),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = heroInk.copy(alpha = 0.8f)
                                        )
                                    }
                                    if ((state.thisMonthRefundsCents ?: 0L) > 0L) {
                                        HeroDetailRow(
                                            R.string.personal_refunds,
                                            state.thisMonthRefundsCents?.let(::formatCurrency) ?: "—",
                                            heroInk
                                        )
                                    }
                                    HeroDetailRow(
                                        R.string.personal_reserved_bills,
                                        state.reservedUpcomingBillsCents?.let(::formatCurrency) ?: "—",
                                        heroInk
                                    )
                                    if (!state.profile.reserveBillsInSafeToSpend) {
                                        Text(
                                            text = stringResource(R.string.personal_not_reserving_bills),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = heroInk.copy(alpha = 0.82f)
                                        )
                                    }
                                    if ((state.taxSetAsideThisMonthCents ?: 0L) > 0L) {
                                        HeroDetailRow(
                                            R.string.personal_tax_reserve,
                                            state.taxSetAsideThisMonthCents?.let(::formatCurrency) ?: "—",
                                            heroInk
                                        )
                                    }
                                    HorizontalDivider(color = heroInk.copy(alpha = 0.22f))
                                    HeroDetailRow(
                                        R.string.personal_remaining_plan,
                                        state.remainingThisMonthCents?.let(::formatCurrency) ?: "—",
                                        heroInk,
                                        bold = true
                                    )
                                    Text(
                                        text = pluralStringResource(R.plurals.personal_days_inclusive, state.daysLeftInMonth, state.daysLeftInMonth),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = heroInk.copy(alpha = 0.85f)
                                    )
                                    Text(
                                        text = stringResource(R.string.personal_plan_scope),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = heroInk.copy(alpha = 0.78f)
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Practical Undo / Redo quick strip whenever reversible actions exist
            if (undoStack.isNotEmpty() || redoStack.isNotEmpty()) {
                item(key = "undo") {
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

            // Compact Real Balances & Credit Card Payoff Reserve Strip
            item(key = "real_balances_strip") {
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(20.dp))
                        .clickable { onOpenAccounts(0) }
                        .testTag("home_real_balances_strip")
                ) {
                    if (cashAccounts.isEmpty()) {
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
                                    text = stringResource(R.string.ui_track_real_balances),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    softWrap = true
                                )
                                Text(
                                    text = stringResource(R.string.ui_track_real_balances_subtitle),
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
                    } else {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 14.dp),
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
                                    imageVector = Icons.Rounded.AccountBalanceWallet,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.size(20.dp)
                                )
                            }
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                Text(
                                    text = stringResource(R.string.ui_net_spendable_amount, formatCurrency(accountSummary.netSpendableCashCents)),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold,
                                    softWrap = true
                                )
                                Text(
                                    text = if (accountSummary.hasCreditCardBalance) {
                                        if (accountSummary.isCreditCardCovered) {
                                            stringResource(R.string.ui_liquid_card_covered, formatCurrency(accountSummary.totalLiquidCashCents, false), formatCurrency(accountSummary.totalCreditCardOwedCents, false))
                                        } else {
                                            stringResource(R.string.ui_card_reserve_short, formatCurrency(accountSummary.creditCardShortfallCents, false))
                                        }
                                    } else {
                                        "Liquid ${formatCurrency(accountSummary.totalLiquidCashCents, false)} across ${cashAccounts.size} account${if (cashAccounts.size == 1) "" else "s"}"
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = if (accountSummary.hasCreditCardBalance && !accountSummary.isCreditCardCovered) {
                                        extended.gentleAlert
                                    } else {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    },
                                    softWrap = true
                                )
                            }
                            Surface(
                                shape = RoundedCornerShape(12.dp),
                                color = if (accountSummary.hasCreditCardBalance && !accountSummary.isCreditCardCovered) {
                                    extended.gentleAlertContainer
                                } else {
                                    MaterialTheme.colorScheme.primaryContainer
                                }
                            ) {
                                Text(
                                    text = stringResource(R.string.ui_check_in),
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight = FontWeight.Bold,
                                    color = if (accountSummary.hasCreditCardBalance && !accountSummary.isCreditCardCovered) {
                                        extended.onGentleAlertContainer
                                    } else {
                                        MaterialTheme.colorScheme.onPrimaryContainer
                                    },
                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                                )
                            }
                        }
                    }
                }
            }

            // Customizable 2x2 Quick-Pin Shortcuts — keeps the user's 4 favorite everyday tools 1 tap away
            item(key = "quick_tiles") {
                val pins = remember(quickPins) {
                    (quickPins.distinct() + HomeQuickPin.defaultPins).distinct().take(4)
                }
                val voiceLabel = stringResource(R.string.personal_voice)
                val smartDropLabel = stringResource(R.string.personal_smart_drop)
                val reviewBillsLabel = stringResource(R.string.personal_review_bills)
                val paydayPlanLabel = stringResource(R.string.payday_title)
                val previewLabel = stringResource(R.string.personal_purchase_preview)
                val pauseLabel = stringResource(R.string.personal_pause_purchase)
                val checkInLabel = stringResource(
                    if (state.checkedInToday) R.string.personal_check_in_done else R.string.personal_check_in
                )

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = stringResource(R.string.ui_quick_shortcuts),
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        TextButton(
                            onClick = onOpenCustomizePins,
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp),
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .testTag("home_customize_pins_button")
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Edit,
                                contentDescription = null,
                                modifier = Modifier.size(15.dp)
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Text(stringResource(R.string.ui_customize), maxLines = 1, softWrap = false)
                        }
                    }

                    BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
                        val largeShortcutText = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current >= 1.18f
                        val shortcutColumns = when {
                            largeShortcutText && maxWidth < 500.dp -> 1
                            !largeShortcutText && !extended.lowStimEnabled && maxWidth >= 680.dp -> 4
                            else -> 2
                        }
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    pins.chunked(shortcutColumns).forEach { rowPins ->
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            rowPins.forEach { pin ->
                                val icon: ImageVector
                                val label: String
                                val badge: String?
                                val iconBg: Color
                                val iconTint: Color
                                val tag: String
                                val action: () -> Unit

                                when (pin) {
                                    HomeQuickPin.VOICE -> {
                                        icon = Icons.Rounded.Mic
                                        label = voiceLabel
                                        badge = null
                                        iconBg = MaterialTheme.colorScheme.primaryContainer
                                        iconTint = MaterialTheme.colorScheme.onPrimaryContainer
                                        tag = "home_voice_dump_tile"
                                        action = { onOpenVoiceDump(true) }
                                    }
                                    HomeQuickPin.SMART_DROP -> {
                                        icon = Icons.Rounded.FileUpload
                                        label = smartDropLabel
                                        badge = null
                                        iconBg = extended.shieldLavenderContainer
                                        iconTint = extended.shieldLavender
                                        tag = "home_smart_drop_tile"
                                        action = onOpenSmartDrop
                                    }
                                    HomeQuickPin.INSTANT_TEXT -> {
                                        icon = Icons.Rounded.ContentPasteGo
                                        label = stringResource(R.string.ui_interac_text)
                                        badge = stringResource(R.string.ui_paste)
                                        iconBg = MaterialTheme.colorScheme.primaryContainer
                                        iconTint = MaterialTheme.colorScheme.onPrimaryContainer
                                        tag = "home_instant_text_tile"
                                        action = onOpenInstantText
                                    }
                                    HomeQuickPin.ACCOUNTS -> {
                                        icon = Icons.Rounded.AccountBalanceWallet
                                        label = stringResource(R.string.ui_real_balances)
                                        badge = if (accountSummary.hasCreditCardBalance && !accountSummary.isCreditCardCovered) {
                                            stringResource(R.string.ui_check)
                                        } else if (cashAccounts.isNotEmpty()) {
                                            "${cashAccounts.size}"
                                        } else null
                                        iconBg = extended.sparkGoldContainer
                                        iconTint = extended.onSparkGoldContainer
                                        tag = "home_accounts_tile"
                                        action = { onOpenAccounts(0) }
                                    }
                                    HomeQuickPin.RECURRING -> {
                                        icon = Icons.Rounded.Repeat
                                        label = stringResource(R.string.ui_auto_log_rules)
                                        badge = nextPayday?.let { if (it.daysUntil == 0) stringResource(R.string.ui_today) else stringResource(R.string.ui_days_short, it.daysUntil) }
                                        iconBg = MaterialTheme.colorScheme.secondaryContainer
                                        iconTint = MaterialTheme.colorScheme.onSecondaryContainer
                                        tag = "home_recurring_tile"
                                        action = { onOpenAccounts(1) }
                                    }
                                    HomeQuickPin.BILLS_RADAR -> {
                                        icon = Icons.Rounded.NotificationsActive
                                        label = reviewBillsLabel
                                        badge = if (urgentCount > 0) "$urgentCount" else null
                                        iconBg = if (urgentCount > 0) extended.gentleAlertContainer
                                        else MaterialTheme.colorScheme.surfaceVariant
                                        iconTint = if (urgentCount > 0) extended.gentleAlert
                                        else MaterialTheme.colorScheme.onSurfaceVariant
                                        tag = "home_tax_radar_tile"
                                        action = onOpenTaxRadar
                                    }
                                    HomeQuickPin.PAYDAY_PLAN -> {
                                        icon = Icons.Rounded.CalendarMonth
                                        label = paydayPlanLabel
                                        badge = if (paydayReviewDue) stringResource(R.string.ui_due) else null
                                        iconBg = extended.sparkGoldContainer
                                        iconTint = extended.onSparkGoldContainer
                                        tag = "home_fresh_start"
                                        action = onOpenFreshStart
                                    }
                                    HomeQuickPin.AFFORDABILITY -> {
                                        icon = Icons.Rounded.Visibility
                                        label = previewLabel
                                        badge = null
                                        iconBg = MaterialTheme.colorScheme.surfaceVariant
                                        iconTint = MaterialTheme.colorScheme.onSurfaceVariant
                                        tag = "home_affordability_tile"
                                        action = onOpenAffordabilityCheck
                                    }
                                    HomeQuickPin.IMPULSE_PAUSE -> {
                                        icon = Icons.Rounded.HourglassTop
                                        label = pauseLabel
                                        badge = if (state.activeCoolingItems.isNotEmpty()) "${state.activeCoolingItems.size}" else null
                                        iconBg = extended.shieldLavenderContainer
                                        iconTint = extended.shieldLavender
                                        tag = "home_impulse_pause_tile"
                                        action = onOpenImpulsePause
                                    }
                                    HomeQuickPin.DAILY_CHECK_IN -> {
                                        icon = if (state.checkedInToday) Icons.Rounded.CheckCircle else Icons.Rounded.WbSunny
                                        label = checkInLabel
                                        badge = if (state.checkedInToday) stringResource(R.string.ui_done) else null
                                        iconBg = MaterialTheme.colorScheme.primaryContainer
                                        iconTint = MaterialTheme.colorScheme.onPrimaryContainer
                                        tag = "home_checkin_tile"
                                        action = onOpenDailyCheckIn
                                    }
                                }

                                QuickActionTile(
                                    icon = icon,
                                    label = label,
                                    badge = badge,
                                    containerColor = MaterialTheme.colorScheme.surface,
                                    iconBg = iconBg,
                                    iconTint = iconTint,
                                    onClick = action,
                                    modifier = Modifier
                                        .weight(1f)
                                        .testTag(tag)
                                )
                            }
                        }
                    }
                        }
                    }
                }
            }

            // Clean collapsible drawer for secondary tools, frequent entries, and quick amounts
            item(key = "tools") {
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { toolsExpanded = !toolsExpanded }
                                .heightIn(min = 52.dp)
                                .padding(horizontal = 16.dp, vertical = 10.dp)
                                .testTag("home_other_tools"),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(32.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.surfaceVariant),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.AutoAwesome,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.primary,
                                        modifier = Modifier.size(16.dp)
                                    )
                                }
                                Text(
                                    text = stringResource(
                                        if (toolsExpanded) R.string.personal_hide_tools else R.string.personal_other_tools
                                    ),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                            Icon(
                                imageVector = if (toolsExpanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }

                        AnimatedVisibility(
                            visible = toolsExpanded,
                            enter = expandVertically(),
                            exit = shrinkVertically()
                        ) {
                            if (toolsExpanded) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(start = 14.dp, end = 14.dp, bottom = 14.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                                    Spacer(modifier = Modifier.height(2.dp))
                                    ToolGroupTitle(stringResource(R.string.personal_tool_group_planning_accounts))
                                    if (!hasPlan && next != HomeNextAction.SET_PLAN) {
                                        ToolMenuRow(
                                            icon = Icons.Rounded.Tune,
                                            label = stringResource(R.string.personal_set_plan),
                                            onClick = onOpenBudgetSetup,
                                            tag = "home_set_plan"
                                        )
                                    }
                                    HomeTool(R.string.forecast_title, Icons.Rounded.CalendarMonth, onOpenForecast, "home_forecast_tool")
                                    ToolMenuRow(
                                        icon = Icons.Rounded.ContentPasteGo,
                                        label = stringResource(R.string.ui_instant_interac_bank_text_log),
                                        onClick = onOpenInstantText,
                                        tag = "home_menu_interac_text"
                                    )
                                    ToolMenuRow(
                                        icon = Icons.Rounded.AccountBalanceWallet,
                                        label = stringResource(R.string.ui_real_balances_auto_log_schedule),
                                        onClick = { onOpenAccounts(0) },
                                        tag = "home_menu_accounts"
                                    )

                                    HorizontalDivider(
                                        modifier = Modifier.padding(vertical = 5.dp),
                                        color = MaterialTheme.colorScheme.outlineVariant
                                    )
                                    ToolGroupTitle(stringResource(R.string.personal_tool_group_purchases))
                                    if (next != HomeNextAction.LOG_ACTIVITY) {
                                        ToolMenuRow(
                                            icon = Icons.Rounded.Add,
                                            label = stringResource(R.string.personal_log_activity),
                                            onClick = { onOpenQuickLog(null) },
                                            tag = "home_quick_log_button"
                                        )
                                    }
                                    ToolMenuRow(
                                        icon = Icons.Rounded.Visibility,
                                        label = stringResource(R.string.personal_purchase_preview),
                                        onClick = onOpenAffordabilityCheck,
                                        tag = "home_affordability_chip"
                                    )
                                    ToolMenuRow(
                                        icon = Icons.Rounded.HourglassTop,
                                        label = stringResource(R.string.personal_pause_purchase),
                                        onClick = onOpenImpulsePause,
                                        tag = "home_impulse_pause_button"
                                    )
                                    ToolMenuRow(
                                        icon = Icons.Rounded.Shield,
                                        label = stringResource(R.string.personal_paused_purchases),
                                        onClick = onNavigateToShield,
                                        tag = "home_impulse_shield"
                                    )

                                    HorizontalDivider(
                                        modifier = Modifier.padding(vertical = 5.dp),
                                        color = MaterialTheme.colorScheme.outlineVariant
                                    )
                                    ToolGroupTitle(stringResource(R.string.personal_tool_group_checkins_history))
                                    ToolMenuRow(
                                        icon = if (state.checkedInToday) Icons.Rounded.CheckCircle else Icons.Rounded.WbSunny,
                                        label = stringResource(
                                            if (state.checkedInToday) R.string.personal_check_in_done
                                            else R.string.personal_check_in
                                        ),
                                        onClick = onOpenDailyCheckIn,
                                        tag = "home_daily_checkin_chip"
                                    )
                                    ToolMenuRow(
                                        icon = Icons.Rounded.History,
                                        label = stringResource(R.string.personal_action_history),
                                        onClick = onOpenActionHistory,
                                        tag = "home_action_history"
                                    )

                                if (state.profile.showLoggingStrip) {
                                    HorizontalDivider(
                                        modifier = Modifier.padding(vertical = 4.dp),
                                        color = MaterialTheme.colorScheme.outlineVariant
                                    )
                                    if (state.favoriteSpends.isNotEmpty()) {
                                        Text(
                                            text = stringResource(R.string.personal_frequent),
                                            style = MaterialTheme.typography.labelMedium,
                                            fontWeight = FontWeight.SemiBold,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            modifier = Modifier
                                                .padding(horizontal = 4.dp, vertical = 2.dp)
                                                .semantics { heading() }
                                        )
                                        FlowRow(
                                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                                            verticalArrangement = Arrangement.spacedBy(8.dp)
                                        ) {
                                            state.favoriteSpends.forEachIndexed { i, favorite ->
                                                OutlinedButton(
                                                    onClick = { repeatFavorite = favorite },
                                                    shape = RoundedCornerShape(14.dp),
                                                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                                    modifier = Modifier
                                                        .heightIn(min = 48.dp)
                                                        .testTag("favorite_spend_chip_$i")
                                                ) {
                                                    Text(
                                                        text = stringResource(
                                                            R.string.personal_favorite_label,
                                                            favorite.title,
                                                            formatCurrency(favorite.amountCents)
                                                        ),
                                                        style = MaterialTheme.typography.labelMedium
                                                    )
                                                }
                                            }
                                        }
                                    }

                                    FlowRow(
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp),
                                        modifier = Modifier.padding(top = 4.dp)
                                    ) {
                                        listOf(500L, 1_200L, 2_000L, 3_500L).forEach { amount ->
                                            FilledTonalButton(
                                                onClick = { onOpenQuickLog(amount) },
                                                shape = RoundedCornerShape(14.dp),
                                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                                modifier = Modifier
                                                    .heightIn(min = 48.dp)
                                                    .testTag("quick_amount_${(amount / 100L).toInt()}")
                                            ) {
                                                Text(
                                                    text = stringResource(
                                                        R.string.personal_prefill,
                                                        formatCurrency(amount, false)
                                                    ),
                                                    style = MaterialTheme.typography.labelMedium,
                                                    fontWeight = FontWeight.SemiBold
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            }
                        }
                    }
                }
            }

            // Full Overview cards (visible when user switches from Focus to Full overview)
            if (!focus) {
                if (state.profile.showImpulseCard && state.activeCoolingItems.isNotEmpty()) {
                    item(key = "paused") {
                        Surface(
                            shape = RoundedCornerShape(20.dp),
                            color = extended.shieldLavenderContainer,
                            border = BorderStroke(1.dp, extended.shieldLavender.copy(alpha = 0.25f)),
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(20.dp))
                                .clickable(onClick = onNavigateToShield)
                                .testTag("home_detail_impulse")
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(44.dp)
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.surface),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Shield,
                                        contentDescription = null,
                                        tint = extended.shieldLavender,
                                        modifier = Modifier.size(22.dp)
                                    )
                                }
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = pluralStringResource(
                                            R.plurals.personal_paused_count,
                                            state.activeCoolingItems.size,
                                            state.activeCoolingItems.size
                                        ),
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Bold,
                                        color = extended.onShieldLavenderContainer
                                    )
                                    Text(
                                        text = stringResource(R.string.personal_paused_purchases),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = extended.onShieldLavenderContainer.copy(alpha = 0.8f)
                                    )
                                }
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                    contentDescription = null,
                                    tint = extended.onShieldLavenderContainer
                                )
                            }
                        }
                    }
                }

                if (state.budgetLimitCues.isNotEmpty()) {
                    item(key = "bucket_cues") {
                        OverviewBudgetCuesCard(
                            cues = state.budgetLimitCues,
                            lowStimMode = state.profile.lowStimMode,
                            gentleRemindersEnabled = state.profile.gentleRemindersEnabled,
                            onOpenBuckets = onNavigateToSpend,
                            onOpenCalmSettings = onOpenRewardsVault
                        )
                    }
                }

                if (state.profile.showSavingsReminderCard) {
                    item(key = "goals") {
                        OverviewSavingsVisualReminderCard(
                            goals = state.savingsGoals,
                            lowStimMode = state.profile.lowStimMode,
                            onQuickBoost = onQuickBoostSavings,
                            onNavigateToGoals = onNavigateToGoals
                        )
                    }
                }

                if (state.profile.showStreakCalendar && state.profile.showRewardFeedback) {
                    item(key = "check_in_calendar") {
                        GentleStreakCalendarCard(
                            activeDayKeys = state.activeCheckInDayKeys,
                            checkedInToday = state.checkedInToday,
                            onStartCheckIn = onOpenDailyCheckIn,
                            onLogNoSpendWin = onLogNoSpendWin
                        )
                    }
                }

                // Monthly overview rows
                if (state.profile.showSnapshotTrio) {
                    item(key = "snapshot") {
                        Surface(
                            shape = RoundedCornerShape(20.dp),
                            color = MaterialTheme.colorScheme.surface,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(
                                modifier = Modifier.padding(18.dp),
                                verticalArrangement = Arrangement.spacedBy(14.dp)
                            ) {
                                Text(
                                    text = stringResource(R.string.personal_overview),
                                    style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier.semantics { heading() }
                                )
                                val snapshotLargeText = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current >= 1.18f
                                Column(modifier = Modifier.fillMaxWidth()) {
                                    SnapshotStatRow(
                                        label = stringResource(R.string.personal_spent_recorded),
                                        value = state.totalSpentThisMonthCents?.let { formatCurrency(it, false) } ?: "—",
                                        largeText = snapshotLargeText
                                    )
                                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f))
                                    SnapshotStatRow(
                                        label = stringResource(R.string.personal_saved),
                                        value = state.totalSavedAcrossJarsCents?.let { formatCurrency(it, false) } ?: "—",
                                        largeText = snapshotLargeText
                                    )
                                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f))
                                    SnapshotStatRow(
                                        label = stringResource(R.string.personal_debt),
                                        value = state.totalDebtRemainingCents?.let { formatCurrency(it, false) } ?: "—",
                                        largeText = snapshotLargeText,
                                        valueColor = extended.onGentleAlertContainer,
                                        last = true
                                    )
                                }
                                val overviewActions: @Composable (Modifier) -> Unit = { actionModifier ->
                                    FilledTonalButton(
                                        onClick = onNavigateToTransactions,
                                        shape = RoundedCornerShape(14.dp),
                                        modifier = actionModifier
                                            .heightIn(min = 48.dp)
                                            .testTag("home_review_transactions")
                                    ) {
                                        Text(
                                            text = stringResource(R.string.personal_review_spending),
                                            maxLines = 3,
                                            softWrap = true
                                        )
                                    }
                                    OutlinedButton(
                                        onClick = onNavigateToGoals,
                                        shape = RoundedCornerShape(14.dp),
                                        modifier = actionModifier
                                            .heightIn(min = 48.dp)
                                            .testTag("home_review_savings")
                                    ) {
                                        Text(
                                            text = stringResource(R.string.personal_savings),
                                            maxLines = 2,
                                            softWrap = true
                                        )
                                    }
                                }
                                if (snapshotLargeText) {
                                    Column(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        overviewActions(Modifier.fillMaxWidth())
                                    }
                                } else {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        overviewActions(Modifier.weight(1f))
                                    }
                                }
                            }
                        }
                    }
                }

                // Styled Recent Activity Card with category icon circles and aligned amounts
                if (state.profile.showRecentMoments) {
                    item(key = "recent") {
                        Surface(
                            shape = RoundedCornerShape(20.dp),
                            color = MaterialTheme.colorScheme.surface,
                            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(
                                modifier = Modifier.padding(18.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        text = stringResource(R.string.personal_recent),
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier.semantics { heading() }
                                    )
                                    TextButton(
                                        onClick = onNavigateToTransactions,
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("home_view_all_activity")
                                    ) {
                                        Text(stringResource(R.string.personal_view_activity))
                                    }
                                }

                                val recent = state.transactions
                                    .sortedByDescending { it.occurredAtMillis }
                                    .take(4)
                                if (recent.isEmpty()) {
                                    Text(
                                        text = stringResource(R.string.personal_no_recent),
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                } else {
                                    recent.forEachIndexed { index, tx ->
                                        RecentActivityRow(tx = tx, buckets = state.budgets)
                                        if (index < recent.lastIndex) {
                                            HorizontalDivider(
                                                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f)
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Quiet full/focus view link at bottom so users who scroll always know they can switch modes
            item(key = "layout_hint") {
                TextButton(
                    onClick = { onToggleFocusMode(!focus) },
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                ) {
                    Text(
                        text = stringResource(
                            if (focus) R.string.personal_full_overview else R.string.personal_return_focus
                        ),
                        style = MaterialTheme.typography.labelLarge
                    )
                }
            }
        }
    }

    repeatFavorite?.let { favorite ->
        WorkflowSheetDialog(
            onDismissRequest = { repeatFavorite = null },
            title = { Text(stringResource(R.string.personal_repeat_title)) },
            text = {
                Text(
                    stringResource(
                        R.string.personal_repeat_message,
                        favorite.title,
                        formatCurrency(favorite.amountCents)
                    )
                )
            },
            confirmButton = {
                Button(onClick = { repeatFavorite = null; onLogFavoriteSpend(favorite) }) {
                    Text(stringResource(R.string.personal_confirm_log))
                }
            },
            dismissButton = {
                TextButton(onClick = { repeatFavorite = null }) {
                    Text(stringResource(R.string.reg_cancel))
                }
            }
        )
    }
}

@Composable
private fun HeroDetailRow(labelRes: Int, value: String, textColor: Color, bold: Boolean = false) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = stringResource(labelRes),
            style = MaterialTheme.typography.bodySmall,
            fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
            color = textColor.copy(alpha = if (bold) 1f else 0.86f),
            modifier = Modifier
                .weight(1f)
                .padding(end = 8.dp)
        )
        Text(
            text = value,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = if (bold) FontWeight.Bold else FontWeight.SemiBold,
            color = textColor
        )
    }
}

@Composable
private fun TodayGreetingHeader(
    state: KindBudgetUiState.Ready,
    focus: Boolean,
    onOpenRewardsVault: () -> Unit,
    onToggleFocusMode: (Boolean) -> Unit
) {
    val extended = LocalKindBudgetColors.current
    val firstName = remember(state.profile.displayName) {
        state.profile.displayName.trim().substringBefore(" ").takeIf { it.isNotBlank() }
    }
    val salutation = stringResource(
        when (LocalTime.now().hour) {
            in 5..11 -> R.string.ui_good_morning
            in 12..16 -> R.string.ui_good_afternoon
            else -> R.string.ui_good_evening
        }
    )
    val personalGreeting = firstName?.let { stringResource(R.string.ui_greeting_name, salutation, it) } ?: salutation
    val dateSubtitle = remember {
        LocalDate.now().format(
            DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG)
                .withLocale(CanadianLocale.current())
        )
    }
    val effectiveTextScale = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current
    val stackActions = effectiveTextScale >= 1.18f

    val greetingContent: @Composable (Modifier) -> Unit = { modifier ->
                    Column(
                        modifier = modifier,
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Text(
                            text = personalGreeting,
                            style = MaterialTheme.typography.headlineSmall,
                            softWrap = true,
                            modifier = Modifier.semantics { heading() }
                        )
                        Text(
                            text = if (state.shouldShowWelcomeBackBanner) {
                                stringResource(R.string.ui_welcome_back)
                            } else {
                                dateSubtitle
                            },
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            softWrap = true
                        )
                    }
    }

    val actionsContent: @Composable () -> Unit = {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
                    if (state.profile.showRewardFeedback && state.profile.sparkTokens > 0) {
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = extended.sparkGoldContainer,
                            modifier = Modifier.clickable(onClick = onOpenRewardsVault)
                        ) {
                            Row(
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .padding(horizontal = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.AutoAwesome,
                                    contentDescription = pluralStringResource(
                                        R.plurals.personal_token_balance,
                                        state.profile.sparkTokens.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
                                        state.profile.sparkTokens
                                    ),
                                    tint = extended.onSparkGoldContainer,
                                    modifier = Modifier.size(16.dp)
                                )
                                Text(
                                    text = "${state.profile.sparkTokens}",
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight = FontWeight.Bold,
                                    color = extended.onSparkGoldContainer
                                )
                            }
                        }
                    }

                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = if (focus) MaterialTheme.colorScheme.primaryContainer
                        else MaterialTheme.colorScheme.surface,
                        border = BorderStroke(
                            1.dp,
                            if (focus) MaterialTheme.colorScheme.primary.copy(alpha = 0.25f)
                            else MaterialTheme.colorScheme.outlineVariant
                        ),
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .clickable { onToggleFocusMode(!focus) }
                            .testTag("toggle_focus_mode_chip")
                    ) {
                        Row(
                            modifier = Modifier
                                .heightIn(min = 44.dp)
                                .padding(horizontal = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            Icon(
                                imageVector = if (focus) Icons.Rounded.Spa else Icons.Rounded.Visibility,
                                contentDescription = null,
                                tint = if (focus) MaterialTheme.colorScheme.onPrimaryContainer
                                else MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = stringResource(if (focus) R.string.ui_focus else R.string.ui_full),
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = if (focus) MaterialTheme.colorScheme.onPrimaryContainer
                                else MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }

                    Surface(
                        shape = CircleShape,
                        color = Color.Transparent
                    ) {
                        IconButton(
                            onClick = onOpenRewardsVault,
                            modifier = Modifier
                                .sizeIn(minWidth = 44.dp, minHeight = 44.dp)
                                .testTag("open_calm_settings_button")
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Tune,
                                contentDescription = stringResource(R.string.personal_settings),
                                tint = MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }
        }
    }

    if (stackActions) {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            greetingContent(Modifier.fillMaxWidth())
            actionsContent()
        }
    } else {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            greetingContent(Modifier.weight(1f))
            actionsContent()
        }
    }
}

@Composable
private fun QuickActionTile(
    icon: ImageVector,
    label: String,
    badge: String?,
    containerColor: Color,
    iconBg: Color,
    iconTint: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val quiet = extended.lowStimEnabled
    val effectiveIconBg = if (quiet) Color.Transparent else MaterialTheme.colorScheme.primaryContainer
    val effectiveIconTint = if (quiet) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onPrimaryContainer
    val corner = if (quiet) 16.dp else 20.dp

    Surface(
        shape = RoundedCornerShape(corner),
        color = containerColor,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .clip(RoundedCornerShape(corner))
            .clickable(onClick = onClick)
    ) {
        if (quiet) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 54.dp)
                    .padding(horizontal = 13.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = effectiveIconTint,
                    modifier = Modifier.size(32.dp)
                )
                Text(
                    text = label,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                    softWrap = true,
                    modifier = Modifier.weight(1f)
                )
                if (badge != null) {
                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant
                    ) {
                        Text(
                            text = badge,
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                        )
                    }
                }
            }
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 104.dp)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(11.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .background(effectiveIconBg),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = null,
                            tint = effectiveIconTint,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    if (badge != null) {
                        Surface(
                            shape = RoundedCornerShape(999.dp),
                            color = effectiveIconBg
                        ) {
                            Text(
                                text = badge,
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.Bold,
                                color = effectiveIconTint,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                            )
                        }
                    }
                }
                Text(
                    text = label,
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                    softWrap = true
                )
            }
        }
    }
}

@Composable
private fun HomeTool(
    labelRes: Int,
    icon: ImageVector,
    onClick: () -> Unit,
    tag: String
) {
    ToolMenuRow(
        icon = icon,
        label = stringResource(labelRes),
        onClick = onClick,
        tag = tag
    )
}

@Composable
private fun ToolGroupTitle(label: String) {
    Text(
        text = label,
        style = MaterialTheme.typography.labelMedium,
        fontWeight = FontWeight.SemiBold,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier
            .padding(start = 5.dp, top = 5.dp, bottom = 1.dp)
            .semantics { heading() }
    )
}

@Composable
private fun ToolMenuRow(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    tag: String
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClick = onClick)
            .heightIn(min = 48.dp)
            .padding(horizontal = 8.dp, vertical = 8.dp)
            .testTag(tag),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.primary,
            modifier = Modifier.size(20.dp)
        )
        Text(
            text = label,
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.weight(1f)
        )
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(18.dp)
        )
    }
}

@Composable
private fun SnapshotStatRow(
    label: String,
    value: String,
    largeText: Boolean,
    valueColor: Color = MaterialTheme.colorScheme.onSurface,
    last: Boolean = false
) {
    if (largeText) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 10.dp, bottom = if (last) 3.dp else 10.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 3,
                softWrap = true
            )
            Text(
                text = value,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                color = valueColor,
                maxLines = 3,
                softWrap = true
            )
        }
    } else {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 10.dp, bottom = if (last) 3.dp else 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 3,
                softWrap = true,
                modifier = Modifier.weight(1f)
            )
            Text(
                text = value,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                color = valueColor,
                maxLines = 3,
                softWrap = true
            )
        }
    }
}

@Composable
private fun RecentActivityRow(
    tx: SpendTransaction,
    buckets: List<com.example.data.BudgetCategory>
) {
    val entryType = tx.parsedEntryType()
    val isExpense = entryType == TransactionEntryType.EXPENSE
    val isTransfer = entryType == TransactionEntryType.TRANSFER
    val sign = when (entryType) {
        TransactionEntryType.EXPENSE -> "−"
        TransactionEntryType.TRANSFER -> "⇄ "
        TransactionEntryType.REFUND, TransactionEntryType.INCOME -> "+"
    }
    val iconKey = buckets.firstOrNull {
        it.id == tx.categoryId || it.name.equals(tx.categoryName, ignoreCase = true)
    }?.iconKey ?: "wallet"
    val largeTextMode = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current >= 1.18f

    val iconContent: @Composable () -> Unit = {
        Box(
            modifier = Modifier
                .size(40.dp)
                .clip(CircleShape)
                .background(
                    if (isExpense || isTransfer) MaterialTheme.colorScheme.surfaceVariant
                    else MaterialTheme.colorScheme.primaryContainer
                ),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = if (isTransfer) Icons.Rounded.SwapHoriz else iconForKey(iconKey),
                contentDescription = null,
                tint = if (isExpense || isTransfer) MaterialTheme.colorScheme.onSurfaceVariant
                else MaterialTheme.colorScheme.onPrimaryContainer,
                modifier = Modifier.size(20.dp)
            )
        }
    }
    val copyContent: @Composable (Modifier) -> Unit = { copyModifier ->
        Column(
            modifier = copyModifier,
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(
                text = tx.title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold,
                softWrap = true
            )
            Text(
                text = "${tx.categoryName} · ${formatShortDate(tx.occurredAtMillis)}",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                softWrap = true
            )
        }
    }
    val amountContent: @Composable () -> Unit = {
        Text(
            text = "$sign${formatCurrency(tx.amountCents)}",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = when {
                isTransfer -> MaterialTheme.colorScheme.onSurfaceVariant
                isExpense -> MaterialTheme.colorScheme.onSurface
                else -> MaterialTheme.colorScheme.primary
            }
        )
    }

    if (largeTextMode) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 2.dp),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            iconContent()
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                copyContent(Modifier.fillMaxWidth())
                amountContent()
            }
        }
    } else {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            iconContent()
            copyContent(Modifier.weight(1f))
            amountContent()
        }
    }
}
