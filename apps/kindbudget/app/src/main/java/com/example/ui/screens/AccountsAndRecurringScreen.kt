package com.example.ui.screens

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Autorenew
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Payments
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.SyncAlt
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.SubscriptionReminder
import com.example.data.TransactionEntryType
import com.example.data.computeAccountSummary
import com.example.data.findExactBillReminderMatch
import com.example.data.findNextPayday
import com.example.data.noonOfLocalDayMillis
import com.example.ui.components.CalmProgressBar
import com.example.ui.components.WorkflowSheetDialog
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.PersonalSectionTabs
import com.example.ui.components.SectionHeader
import com.example.ui.components.formatCurrency
import com.example.ui.components.formatShortDate
import com.example.ui.components.parseCanadianAmountCents
import com.example.ui.components.localDateMillisToUtcPickerMillis
import com.example.ui.components.utcPickerMillisToLocalNoon
import com.example.ui.theme.LocalKindBudgetColors
import java.util.Calendar

@Composable
fun AccountsAndRecurringScreen(
    accounts: List<CashAccount>,
    recurringRules: List<RecurringRule>,
    reminders: List<SubscriptionReminder>,
    budgets: List<BudgetCategory>,
    onAddAccount: (name: String, type: CashAccountType, balanceCents: Long, creditLimitCents: Long) -> Unit,
    onReconcileAccount: (account: CashAccount, actualBalanceCents: Long, logAdjustment: Boolean) -> Unit,
    onPayCreditCard: (fromLiquid: CashAccount, toCard: CashAccount, amountCents: Long) -> Unit,
    onDeleteAccount: (accountId: String) -> Unit,
    onAddRecurringRule: (
        title: String,
        amountCents: Long,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean
    ) -> Unit,
    onLogRecurringNow: (RecurringRule) -> Unit,
    onSkipRecurring: (RecurringRule) -> Unit,
    onToggleRecurringAutoLog: (RecurringRule, Boolean) -> Unit,
    onDeleteRecurring: (String) -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    initialTab: Int = 0
) {
    BackHandler(onBack = onBack)
    val extended = LocalKindBudgetColors.current
    var selectedTab by rememberSaveable { mutableIntStateOf(initialTab.coerceIn(0, 1)) }
    var showAddAccountDialog by remember { mutableStateOf(false) }
    var reconcilingAccount by remember { mutableStateOf<CashAccount?>(null) }
    var payingCard by remember { mutableStateOf<CashAccount?>(null) }
    var accountPendingDelete by remember { mutableStateOf<CashAccount?>(null) }
    var recurringPendingDelete by remember { mutableStateOf<RecurringRule?>(null) }
    var showAddRecurringDialog by remember { mutableStateOf(false) }

    val summary = remember(accounts) { computeAccountSummary(accounts) }
    val nextPayday = remember(recurringRules) { findNextPayday(recurringRules) }
    val liquidAccounts = remember(accounts) { accounts.filter { it.parsedType().isLiquidSpendingCash } }

    Surface(color = MaterialTheme.colorScheme.background, modifier = modifier.fillMaxSize()) {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            LazyColumn(
                modifier = Modifier
                    .widthIn(max = 780.dp)
                    .fillMaxSize()
                    .testTag("accounts_recurring_list"),
                contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 36.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                item(key = "header") {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        IconButton(
                            onClick = onBack,
                            modifier = Modifier.testTag("accounts_screen_back")
                        ) {
                            Icon(
                                Icons.AutoMirrored.Rounded.ArrowBack,
                                contentDescription = stringResource(R.string.ui_acct_back_cd)
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = stringResource(R.string.ui_acct_header_title),
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.Bold
                            )
                            Text(
                                text = stringResource(R.string.ui_acct_header_subtitle),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }

                item(key = "tabs") {
                    PersonalSectionTabs(
                        labels = listOf(
                            stringResource(R.string.ui_acct_tab_balances),
                            stringResource(R.string.ui_acct_tab_schedule)
                        ),
                        tags = listOf("segment_real_balances", "segment_auto_log"),
                        selectedIndex = selectedTab,
                        onSelect = { selectedTab = it }
                    )
                }

                if (selectedTab == 0) {
                    item(key = "balance_hero") {
                        Surface(
                            shape = RoundedCornerShape(24.dp),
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
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column {
                                        Text(
                                            text = stringResource(R.string.ui_acct_net_spendable_cap),
                                            style = MaterialTheme.typography.labelMedium,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                        Text(
                                            text = formatCurrency(summary.netSpendableCashCents),
                                            style = MaterialTheme.typography.displaySmall,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onSurface
                                        )
                                    }
                                    if (summary.hasCreditCardBalance) {
                                        Surface(
                                            shape = RoundedCornerShape(12.dp),
                                            color = if (summary.isCreditCardCovered) {
                                                MaterialTheme.colorScheme.primaryContainer
                                            } else {
                                                extended.gentleAlertContainer
                                            }
                                        ) {
                                            Text(
                                                text = stringResource(
                                                    if (summary.isCreditCardCovered) R.string.ui_acct_card_covered
                                                    else R.string.ui_acct_reserve_short
                                                ),
                                                style = MaterialTheme.typography.labelSmall,
                                                fontWeight = FontWeight.Bold,
                                                color = if (summary.isCreditCardCovered) {
                                                    MaterialTheme.colorScheme.onPrimaryContainer
                                                } else {
                                                    extended.onGentleAlertContainer
                                                },
                                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp)
                                            )
                                        }
                                    }
                                }

                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    MiniStatPill(
                                        label = stringResource(R.string.ui_acct_chequing_cash),
                                        value = formatCurrency(summary.totalLiquidCashCents, false),
                                        modifier = Modifier.weight(1f)
                                    )
                                    MiniStatPill(
                                        label = stringResource(R.string.ui_acct_credit_cards),
                                        value = formatCurrency(summary.totalCreditCardOwedCents, false),
                                        modifier = Modifier.weight(1f)
                                    )
                                    if (summary.totalSavingsCashCents > 0L) {
                                        MiniStatPill(
                                            label = stringResource(R.string.ui_acct_savings),
                                            value = formatCurrency(summary.totalSavingsCashCents, false),
                                            modifier = Modifier.weight(1f)
                                        )
                                    }
                                }

                                if (summary.hasCreditCardBalance) {
                                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween
                                        ) {
                                            Text(
                                                text = stringResource(R.string.ui_acct_payoff_reserve),
                                                style = MaterialTheme.typography.labelMedium,
                                                fontWeight = FontWeight.SemiBold
                                            )
                                            Text(
                                                text = "${formatCurrency(summary.creditCardPayoffReserveCents, false)} / ${formatCurrency(summary.totalCreditCardOwedCents, false)}",
                                                style = MaterialTheme.typography.labelMedium,
                                                fontWeight = FontWeight.Bold,
                                                color = if (summary.isCreditCardCovered) {
                                                    MaterialTheme.colorScheme.primary
                                                } else {
                                                    extended.gentleAlert
                                                }
                                            )
                                        }
                                        CalmProgressBar(
                                            progress = summary.coverageFraction,
                                            fillColor = if (summary.isCreditCardCovered) {
                                                MaterialTheme.colorScheme.primary
                                            } else {
                                                extended.gentleAlert
                                            },
                                            height = 8.dp
                                        )
                                        Text(
                                            text = if (summary.isCreditCardCovered) {
                                                stringResource(R.string.ui_acct_covered_msg)
                                            } else {
                                                stringResource(
                                                    R.string.ui_acct_shortfall_msg,
                                                    formatCurrency(summary.creditCardShortfallCents)
                                                )
                                            },
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                    }
                                }
                            }
                        }
                    }

                    item(key = "accounts_header") {
                        SectionHeader(
                            title = stringResource(R.string.ui_acct_your_accounts),
                            subtitle = stringResource(R.string.ui_acct_your_accounts_sub),
                            trailing = {
                                FilledTonalButton(
                                    onClick = { showAddAccountDialog = true },
                                    shape = RoundedCornerShape(16.dp),
                                    modifier = Modifier
                                        .heightIn(min = 48.dp)
                                        .testTag("add_cash_account_button")
                                ) {
                                    Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text(stringResource(R.string.ui_add), maxLines = 1, softWrap = false)
                                }
                            }
                        )
                    }

                    if (accounts.isEmpty()) {
                        item(key = "empty_accounts") {
                            EmptyCalmCard(
                                icon = Icons.Rounded.AccountBalance,
                                title = stringResource(R.string.ui_acct_empty_title),
                                message = stringResource(R.string.ui_acct_empty_msg),
                                action = {
                                    Button(
                                        onClick = { showAddAccountDialog = true },
                                        shape = RoundedCornerShape(16.dp),
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text(stringResource(R.string.ui_add_first_account))
                                    }
                                }
                            )
                        }
                    } else {
                        items(accounts, key = { it.id }) { acct ->
                            AccountCard(
                                account = acct,
                                canPayCard = acct.parsedType() == CashAccountType.CREDIT_CARD &&
                                    acct.balanceCents > 0L &&
                                    liquidAccounts.isNotEmpty(),
                                onReconcile = { reconcilingAccount = acct },
                                onPayCard = { payingCard = acct },
                                onDelete = { accountPendingDelete = acct }
                            )
                        }
                    }
                } else {
                    if (nextPayday != null) {
                        item(key = "next_payday_banner") {
                            Surface(
                                shape = RoundedCornerShape(22.dp),
                                color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.72f),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier.padding(16.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(40.dp)
                                            .clip(CircleShape)
                                            .background(MaterialTheme.colorScheme.primary),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.CalendarMonth,
                                            contentDescription = null,
                                            tint = MaterialTheme.colorScheme.onPrimary,
                                            modifier = Modifier.size(20.dp)
                                        )
                                    }
                                    Column(modifier = Modifier.weight(1f)) {
                                        val whenText = when (nextPayday.daysUntil) {
                                            0 -> stringResource(R.string.ui_acct_payday_today)
                                            1 -> stringResource(R.string.ui_acct_payday_tomorrow)
                                            else -> stringResource(R.string.ui_acct_payday_days, nextPayday.daysUntil)
                                        }
                                        Text(
                                            text = whenText,
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                        Text(
                                            text = stringResource(
                                                R.string.ui_acct_payday_meta,
                                                nextPayday.title,
                                                formatCurrency(nextPayday.amountCents)
                                            ),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                        )
                                    }
                                }
                            }
                        }
                    }

                    item(key = "recurring_header") {
                        SectionHeader(
                            title = stringResource(R.string.ui_acct_sched_title),
                            subtitle = stringResource(R.string.ui_acct_sched_sub),
                            trailing = {
                                FilledTonalButton(
                                    onClick = { showAddRecurringDialog = true },
                                    shape = RoundedCornerShape(16.dp),
                                    modifier = Modifier
                                        .heightIn(min = 48.dp)
                                        .testTag("add_recurring_rule_button")
                                ) {
                                    Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(4.dp))
                                    Text(stringResource(R.string.ui_schedule), maxLines = 1, softWrap = false)
                                }
                            }
                        )
                    }

                    if (recurringRules.isEmpty()) {
                        item(key = "empty_recurring") {
                            EmptyCalmCard(
                                icon = Icons.Rounded.Autorenew,
                                title = stringResource(R.string.ui_acct_sched_empty_title),
                                message = stringResource(R.string.ui_acct_sched_empty_msg),
                                action = {
                                    Button(
                                        onClick = { showAddRecurringDialog = true },
                                        shape = RoundedCornerShape(16.dp),
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text(stringResource(R.string.ui_schedule_first_item))
                                    }
                                }
                            )
                        }
                    } else {
                        items(recurringRules, key = { it.id }) { rule ->
                            RecurringRuleCard(
                                rule = rule,
                                accountName = accounts.firstOrNull { it.id == rule.accountId }?.name,
                                radarMatchName = if (rule.parsedEntryType() == TransactionEntryType.EXPENSE &&
                                    rule.parsedCadence() == RecurringCadence.MONTHLY) {
                                    findExactBillReminderMatch(reminders, rule.title, rule.amountCents, rule.nextDueAtMillis)?.name
                                } else null,
                                onToggleAutoLog = { onToggleRecurringAutoLog(rule, it) },
                                onLogNow = { onLogRecurringNow(rule) },
                                onSkip = { onSkipRecurring(rule) },
                                onDelete = { recurringPendingDelete = rule }
                            )
                        }
                    }
                }
            }
        }
    }

    if (showAddAccountDialog) {
        AddCashAccountDialog(
            onDismiss = { showAddAccountDialog = false },
            onSave = { name, type, balance, limit ->
                onAddAccount(name, type, balance, limit)
                showAddAccountDialog = false
            }
        )
    }

    reconcilingAccount?.let { acct ->
        ReconcileAccountDialog(
            account = acct,
            onDismiss = { reconcilingAccount = null },
            onConfirm = { actual, logAdj ->
                onReconcileAccount(acct, actual, logAdj)
                reconcilingAccount = null
            }
        )
    }

    payingCard?.let { card ->
        PayCreditCardDialog(
            card = card,
            liquidAccounts = liquidAccounts,
            onDismiss = { payingCard = null },
            onConfirm = { from, amount ->
                onPayCreditCard(from, card, amount)
                payingCard = null
            }
        )
    }

    accountPendingDelete?.let { account ->
        WorkflowSheetDialog(
            onDismissRequest = { accountPendingDelete = null },
            title = { Text(stringResource(R.string.ui_delete_account_title, account.name)) },
            text = { Text(stringResource(R.string.ui_delete_account_body)) },
            confirmButton = {
                Button(
                    onClick = {
                        onDeleteAccount(account.id)
                        accountPendingDelete = null
                    },
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.errorContainer,
                        contentColor = MaterialTheme.colorScheme.onErrorContainer
                    ),
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_delete)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { accountPendingDelete = null },
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_cancel)) }
            }
        )
    }

    recurringPendingDelete?.let { rule ->
        WorkflowSheetDialog(
            onDismissRequest = { recurringPendingDelete = null },
            title = { Text(stringResource(R.string.ui_delete_schedule_title, rule.title)) },
            text = { Text(stringResource(R.string.ui_delete_schedule_body)) },
            confirmButton = {
                Button(
                    onClick = {
                        onDeleteRecurring(rule.id)
                        recurringPendingDelete = null
                    },
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.errorContainer,
                        contentColor = MaterialTheme.colorScheme.onErrorContainer
                    ),
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_delete)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { recurringPendingDelete = null },
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_cancel)) }
            }
        )
    }

    if (showAddRecurringDialog) {
        AddRecurringRuleDialog(
            budgets = budgets,
            accounts = accounts,
            reminders = reminders,
            onDismiss = { showAddRecurringDialog = false },
            onSave = { title, amt, type, catId, catName, acctId, cadence, nextDue, autoLog ->
                onAddRecurringRule(title, amt, type, catId, catName, acctId, cadence, nextDue, autoLog)
                showAddRecurringDialog = false
            }
        )
    }
}

@Composable
private fun MiniStatPill(label: String, value: String, modifier: Modifier = Modifier) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f),
        modifier = modifier
    ) {
        Column(modifier = Modifier.padding(horizontal = 10.dp, vertical = 8.dp)) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = value,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun AccountCard(
    account: CashAccount,
    canPayCard: Boolean,
    onReconcile: () -> Unit,
    onPayCard: () -> Unit,
    onDelete: () -> Unit
) {
    val type = account.parsedType()
    val icon = when (type) {
        CashAccountType.CHEQUING -> Icons.Rounded.AccountBalance
        CashAccountType.CREDIT_CARD -> Icons.Rounded.CreditCard
        CashAccountType.SAVINGS -> Icons.Rounded.Savings
        CashAccountType.CASH -> Icons.Rounded.Payments
    }
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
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
                        imageVector = icon,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onPrimaryContainer,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = account.name,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val typeLabel = type.localizedLabel()
                    val checkedLabel = if (account.lastReconciledAtMillis > 0L) {
                        stringResource(
                            R.string.ui_acct_checked_format,
                            typeLabel,
                            formatShortDate(account.lastReconciledAtMillis)
                        )
                    } else {
                        typeLabel
                    }
                    Text(
                        text = checkedLabel,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Text(
                    text = formatCurrency(account.balanceCents),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold
                )
                IconButton(onClick = onDelete) {
                    Icon(
                        imageVector = Icons.Rounded.DeleteOutline,
                        contentDescription = stringResource(R.string.ui_delete_account_cd, account.name),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                FilledTonalButton(
                    onClick = onReconcile,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                ) {
                    Icon(Icons.Rounded.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_match_bank), maxLines = 1, softWrap = false)
                }
                if (canPayCard) {
                    Button(
                        onClick = onPayCard,
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.SyncAlt, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.ui_pay_card), maxLines = 1, softWrap = false)
                    }
                }
            }
        }
    }
}

@Composable
private fun RecurringRuleCard(
    rule: RecurringRule,
    accountName: String?,
    radarMatchName: String?,
    onToggleAutoLog: (Boolean) -> Unit,
    onLogNow: () -> Unit,
    onSkip: () -> Unit,
    onDelete: () -> Unit
) {
    val isIncome = rule.parsedEntryType() == TransactionEntryType.INCOME
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = rule.title,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val sourceLabel = if (isIncome) stringResource(R.string.ui_paycheck) else rule.categoryName
                    val cadenceLabel = rule.parsedCadence().localizedShortLabel()
                    val nextLabel = stringResource(R.string.ui_acct_sched_next_format, formatShortDate(rule.nextDueAtMillis))
                    val meta = buildString {
                        append(sourceLabel)
                        append(" • ")
                        append(cadenceLabel)
                        append(" • ")
                        append(nextLabel)
                        if (!accountName.isNullOrBlank()) {
                            append(" • ")
                            append(accountName)
                        }
                    }
                    Text(
                        text = meta,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    if (radarMatchName != null) {
                        Text(
                            text = stringResource(R.string.ui_recurring_radar_match_warning, radarMatchName),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.error
                        )
                    }
                }
                Text(
                    text = (if (isIncome) "+" else "") + formatCurrency(rule.amountCents),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = if (isIncome) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = stringResource(R.string.ui_acct_sched_autolog),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Switch(
                        checked = rule.autoLogEnabled,
                        onCheckedChange = onToggleAutoLog
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = onLogNow, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(stringResource(R.string.ui_log_now))
                    }
                    TextButton(onClick = onSkip, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(stringResource(R.string.ui_skip))
                    }
                    IconButton(onClick = onDelete) {
                        Icon(
                            imageVector = Icons.Rounded.DeleteOutline,
                            contentDescription = stringResource(R.string.ui_acct_sched_delete_cd, rule.title),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AddCashAccountDialog(
    onDismiss: () -> Unit,
    onSave: (name: String, type: CashAccountType, balanceCents: Long, creditLimitCents: Long) -> Unit
) {
    var name by remember { mutableStateOf("") }
    var type by remember { mutableStateOf(CashAccountType.CHEQUING) }
    var balanceText by remember { mutableStateOf("") }
    var limitText by remember { mutableStateOf("") }
    val balanceCents = parseCanadianAmountCents(balanceText) ?: 0L
    val limitCents = parseCanadianAmountCents(limitText) ?: 0L
    val valid = name.trim().isNotEmpty() && balanceText.isNotBlank() && parseCanadianAmountCents(balanceText) != null

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_add_real_account)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    CashAccountType.entries.forEach { option ->
                        val optionLabel = option.localizedLabel()
                        FilterChip(
                            selected = type == option,
                            onClick = {
                                type = option
                                if (name.isBlank()) name = optionLabel
                            },
                            label = { Text(optionLabel) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(60) },
                    label = { Text(stringResource(R.string.ui_account_name)) },
                    placeholder = { Text(stringResource(R.string.ui_e_g_main_chequing_visa)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = balanceText,
                    onValueChange = { balanceText = it },
                    label = {
                        Text(
                            stringResource(
                                if (type.isLiability) R.string.ui_acct_balance_owed
                                else R.string.ui_acct_balance_current
                            )
                        )
                    },
                    placeholder = { Text(stringResource(R.string.ui_0_00)) },
                    supportingText = {
                        if (type.isLiability) Text(stringResource(R.string.ui_acct_credit_signed_hint))
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                if (type == CashAccountType.CREDIT_CARD) {
                    OutlinedTextField(
                        value = limitText,
                        onValueChange = { limitText = it },
                        label = { Text(stringResource(R.string.ui_credit_limit_optional)) },
                        placeholder = { Text(stringResource(R.string.ui_e_g_3000)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = { onSave(name.trim(), type, balanceCents, limitCents) },
                enabled = valid,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_save_account)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@Composable
private fun ReconcileAccountDialog(
    account: CashAccount,
    onDismiss: () -> Unit,
    onConfirm: (actualBalanceCents: Long, logAdjustment: Boolean) -> Unit
) {
    var actualText by remember(account.id) { mutableStateOf("%.2f".format(account.balanceCents / 100.0)) }
    var logAdjustment by remember { mutableStateOf(false) }
    val parsed = parseCanadianAmountCents(actualText)
    val diff = if (parsed != null) parsed - account.balanceCents else 0L

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_acct_match_title, account.name)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = stringResource(R.string.ui_acct_match_tracked, formatCurrency(account.balanceCents)),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                OutlinedTextField(
                    value = actualText,
                    onValueChange = { actualText = it },
                    label = { Text(stringResource(R.string.ui_real_balance)) },
                    supportingText = {
                        if (account.parsedType().isLiability) Text(stringResource(R.string.ui_acct_credit_signed_hint))
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                if (parsed != null && kotlin.math.abs(diff) > 0L) {
                    Text(
                        text = stringResource(
                            R.string.ui_acct_match_diff,
                            if (diff > 0) "+" else "-",
                            formatCurrency(kotlin.math.abs(diff))
                        ),
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.primary
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                            .toggleable(
                                value = logAdjustment,
                                role = Role.Checkbox,
                                onValueChange = { logAdjustment = it }
                            )
                    ) {
                        Checkbox(checked = logAdjustment, onCheckedChange = null)
                        Text(
                            text = stringResource(R.string.ui_acct_match_log_adj),
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            }
        },
        confirmButton = {
            Button(
                onClick = { parsed?.let { onConfirm(it, logAdjustment) } },
                enabled = parsed != null,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_match_now)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PayCreditCardDialog(
    card: CashAccount,
    liquidAccounts: List<CashAccount>,
    onDismiss: () -> Unit,
    onConfirm: (fromLiquid: CashAccount, amountCents: Long) -> Unit
) {
    var selectedFrom by remember { mutableStateOf(liquidAccounts.first()) }
    var amountText by remember(card.id) { mutableStateOf("%.2f".format(card.balanceCents / 100.0)) }
    val amount = parseCanadianAmountCents(amountText)

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_acct_pay_card_title, card.name)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = stringResource(R.string.ui_acct_pay_card_from),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    liquidAccounts.forEach { acct ->
                        FilterChip(
                            selected = selectedFrom.id == acct.id,
                            onClick = { selectedFrom = acct },
                            label = { Text("${acct.name} (${formatCurrency(acct.balanceCents, false)})") },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_payment_amount)) },
                    supportingText = {
                        if (amount != null && amount > card.balanceCents) {
                            Text(stringResource(R.string.ui_payment_cannot_be_more_than_card_balance))
                        }
                    },
                    isError = amount != null && amount > card.balanceCents,
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Text(
                    text = stringResource(R.string.ui_acct_pay_card_transfer_note),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        },
        confirmButton = {
            Button(
                onClick = { amount?.takeIf { it > 0L }?.let { onConfirm(selectedFrom, it) } },
                enabled = amount != null && amount > 0L && amount <= card.balanceCents,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_record_payment)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AddRecurringRuleDialog(
    budgets: List<BudgetCategory>,
    accounts: List<CashAccount>,
    reminders: List<SubscriptionReminder>,
    onDismiss: () -> Unit,
    onSave: (
        title: String,
        amountCents: Long,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean
    ) -> Unit
) {
    var entryType by remember { mutableStateOf(TransactionEntryType.INCOME) }
    var title by remember { mutableStateOf("") }
    var amountText by remember { mutableStateOf("") }
    var cadence by remember { mutableStateOf(RecurringCadence.BIWEEKLY) }
    var selectedBucket by remember { mutableStateOf(budgets.firstOrNull()) }
    var selectedAccount by remember { mutableStateOf(accounts.firstOrNull()) }
    var daysAhead by remember { mutableIntStateOf(7) }
    var customDateMillis by remember { mutableStateOf<Long?>(null) }
    var showDatePicker by remember { mutableStateOf(false) }
    var autoLog by remember { mutableStateOf(false) }

    val amount = parseCanadianAmountCents(amountText)
    val quickNextDueMillis = remember(daysAhead) {
        val cal = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, daysAhead) }
        noonOfLocalDayMillis(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH)
        )
    }
    val rawNextDueMillis = customDateMillis ?: quickNextDueMillis
    val nextDueMillis = if (cadence == RecurringCadence.SEMIMONTHLY) {
        alignToSemiMonthlyDate(rawNextDueMillis)
    } else {
        rawNextDueMillis
    }
    val valid = title.trim().isNotEmpty() && amount != null && amount > 0L
    val radarMatch = remember(reminders, title, amount, nextDueMillis, entryType, cadence) {
        if (entryType == TransactionEntryType.EXPENSE && cadence == RecurringCadence.MONTHLY && amount != null) {
            findExactBillReminderMatch(reminders, title, amount, nextDueMillis)
        } else null
    }

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_schedule_paycheck_bill)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val defaultPaycheckTitle = stringResource(R.string.ui_paycheck)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(
                        selected = entryType == TransactionEntryType.INCOME,
                        onClick = {
                            entryType = TransactionEntryType.INCOME
                            cadence = RecurringCadence.BIWEEKLY
                            if (title.isBlank()) title = defaultPaycheckTitle
                        },
                        label = { Text(stringResource(R.string.ui_paycheck)) },
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp)
                    )
                    FilterChip(
                        selected = entryType == TransactionEntryType.EXPENSE,
                        onClick = {
                            entryType = TransactionEntryType.EXPENSE
                            cadence = RecurringCadence.MONTHLY
                            if (title == defaultPaycheckTitle || title == "Paycheck") title = ""
                        },
                        label = { Text(stringResource(R.string.ui_recurring_bill)) },
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp)
                    )
                }
                OutlinedTextField(
                    value = title,
                    onValueChange = { title = it.take(80) },
                    label = {
                        Text(
                            stringResource(
                                if (entryType == TransactionEntryType.INCOME) R.string.ui_acct_sched_paycheck_name
                                else R.string.ui_acct_sched_bill_name
                            )
                        )
                    },
                    placeholder = {
                        Text(
                            stringResource(
                                if (entryType == TransactionEntryType.INCOME) R.string.ui_acct_sched_paycheck_hint
                                else R.string.ui_acct_sched_bill_hint
                            )
                        )
                    },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_amount)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Text(stringResource(R.string.ui_repeats), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    RecurringCadence.entries.forEach { option ->
                        FilterChip(
                            selected = cadence == option,
                            onClick = { cadence = option },
                            label = { Text(option.localizedShortLabel()) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                Text(
                    text = stringResource(R.string.ui_acct_sched_next_date_label, formatShortDate(nextDueMillis)),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                val dayPresets = listOf(
                    0 to stringResource(R.string.ui_acct_sched_today),
                    1 to stringResource(R.string.ui_acct_sched_tomorrow),
                    3 to stringResource(R.string.ui_acct_sched_in_days, 3),
                    7 to stringResource(R.string.ui_acct_sched_in_days, 7),
                    14 to stringResource(R.string.ui_acct_sched_in_days, 14)
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    dayPresets.forEach { (d, label) ->
                        FilterChip(
                            selected = customDateMillis == null && daysAhead == d,
                            onClick = {
                                daysAhead = d
                                customDateMillis = null
                            },
                            label = { Text(label) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                    FilterChip(
                        selected = customDateMillis != null,
                        onClick = { showDatePicker = true },
                        label = { Text(stringResource(R.string.ui_pick_date)) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                }
                if (entryType == TransactionEntryType.EXPENSE && budgets.isNotEmpty()) {
                    Text(stringResource(R.string.ui_bucket), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        budgets.take(6).forEach { bucket ->
                            FilterChip(
                                selected = selectedBucket?.id == bucket.id,
                                onClick = { selectedBucket = bucket },
                                label = { Text(bucket.name) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                    }
                }
                if (accounts.isNotEmpty()) {
                    Text(stringResource(R.string.ui_update_account_balance), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        accounts.forEach { acct ->
                            FilterChip(
                                selected = selectedAccount?.id == acct.id,
                                onClick = { selectedAccount = if (selectedAccount?.id == acct.id) null else acct },
                                label = { Text(acct.name) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(stringResource(R.string.ui_auto_log_when_due), style = MaterialTheme.typography.bodyMedium)
                    Switch(checked = autoLog, onCheckedChange = { autoLog = it })
                }
                if (radarMatch != null) {
                    Text(
                        text = stringResource(R.string.ui_recurring_radar_match_warning, radarMatch.name),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.error
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    amount?.let {
                        val catId = if (entryType == TransactionEntryType.INCOME) "income" else selectedBucket?.id ?: "general"
                        val catName = if (entryType == TransactionEntryType.INCOME) "Income" else selectedBucket?.name ?: "General"
                        onSave(
                            title.trim(),
                            it,
                            entryType,
                            catId,
                            catName,
                            selectedAccount?.id.orEmpty(),
                            cadence,
                            nextDueMillis,
                            autoLog
                        )
                    }
                },
                enabled = valid,
                modifier = Modifier.heightIn(min = 48.dp)
            ) { Text(stringResource(R.string.ui_save_schedule)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )

    if (showDatePicker) {
        val picker = rememberDatePickerState(initialSelectedDateMillis = localDateMillisToUtcPickerMillis(nextDueMillis))
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        picker.selectedDateMillis?.let { selected ->
                            customDateMillis = utcPickerMillisToLocalNoon(selected)
                            showDatePicker = false
                        }
                    },
                    enabled = picker.selectedDateMillis != null,
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_use_date)) }
            },
            dismissButton = {
                TextButton(
                    onClick = { showDatePicker = false },
                    modifier = Modifier.heightIn(min = 48.dp)
                ) { Text(stringResource(R.string.ui_cancel)) }
            }
        ) {
            DatePicker(state = picker)
        }
    }
}

private fun alignToSemiMonthlyDate(dueMillis: Long): Long {
    val cal = Calendar.getInstance().apply { timeInMillis = dueMillis }
    while (cal.get(Calendar.DAY_OF_MONTH) !in setOf(1, 15)) {
        cal.add(Calendar.DAY_OF_YEAR, 1)
    }
    return noonOfLocalDayMillis(
        cal.get(Calendar.YEAR),
        cal.get(Calendar.MONTH) + 1,
        cal.get(Calendar.DAY_OF_MONTH)
    )
}

@Composable
private fun CashAccountType.localizedLabel(): String = when (this) {
    CashAccountType.CHEQUING -> stringResource(R.string.ui_acct_type_chequing)
    CashAccountType.CREDIT_CARD -> stringResource(R.string.ui_acct_type_credit_card)
    CashAccountType.SAVINGS -> stringResource(R.string.ui_acct_type_savings)
    CashAccountType.CASH -> stringResource(R.string.ui_acct_type_cash)
}

@Composable
private fun RecurringCadence.localizedShortLabel(): String = when (this) {
    RecurringCadence.WEEKLY -> stringResource(R.string.ui_acct_cadence_short_weekly)
    RecurringCadence.BIWEEKLY -> stringResource(R.string.ui_acct_cadence_short_biweekly)
    RecurringCadence.SEMIMONTHLY -> stringResource(R.string.ui_acct_cadence_short_semimonthly)
    RecurringCadence.MONTHLY -> stringResource(R.string.ui_acct_cadence_short_monthly)
}
