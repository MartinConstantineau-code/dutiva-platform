package com.example.ui.screens

import com.example.ui.components.parseCanadianAmountCents
import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.EventRepeat
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Radar
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import com.example.ui.components.BillReviewDialog
import com.example.R
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.ai.AdhdTaxRadarSummary
import com.example.ai.RadarAlert
import com.example.ai.RadarKind
import com.example.data.SubscriptionReminder
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.formatCurrency
import com.example.ui.theme.LocalKindBudgetColors
import java.util.concurrent.TimeUnit

@Composable
fun AdhdTaxRadarScreen(
    summary: AdhdTaxRadarSummary,
    onAddReminder: (
        name: String,
        amountCents: Long,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long
    ) -> Unit,
    onMarkHandled: (reminder: SubscriptionReminder, logAsExpense: Boolean) -> Unit,
    onDeleteReminder: (String) -> Unit,
    onOpenDebtTab: () -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier
) {
    BackHandler(onBack = onBack)

    val extended = LocalKindBudgetColors.current
    var showAddDialog by remember { mutableStateOf(false) }
    var prefillName by remember { mutableStateOf("") }
    var prefillAmount by remember { mutableStateOf("") }

    Box(
        modifier = modifier.fillMaxSize(),
        contentAlignment = Alignment.TopCenter
    ) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize(),
            contentPadding = PaddingValues(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            item {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    IconButton(
                        onClick = onBack,
                        modifier = Modifier.testTag("radar_back_button")
                    ) {
                        Icon(
                            Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = "Back to Today"
                        )
                    }
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.personal_review_bills),
                            style = MaterialTheme.typography.headlineSmall,
                            fontWeight = FontWeight.Bold
                        )
                        Text(
                            text = "On-device watch for free trials, renewals & due dates",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }

            item {
                Surface(
                    shape = RoundedCornerShape(28.dp),
                    color = MaterialTheme.colorScheme.surface,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(
                                Brush.linearGradient(
                                    listOf(extended.heroStart, extended.heroEnd)
                                )
                            )
                            .padding(20.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(44.dp)
                                    .clip(CircleShape)
                                    .background(extended.onHero.copy(alpha = 0.16f)),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    Icons.Rounded.Radar,
                                    contentDescription = null,
                                    tint = extended.onHero
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = if (summary.urgentCount > 0) {
                                        "${summary.urgentCount} gentle heads-up coming soon"
                                    } else {
                                        "All quiet — no surprise charges imminent"
                                    },
                                    style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.Bold,
                                    color = extended.onHero
                                )
                                Text(
                                    text = "Tracked monthly: ${formatCurrency(summary.monthlyRecurringTotalCents)} • ${summary.detectedRecurringCount} spotted locally",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = extended.onHero.copy(alpha = 0.85f)
                                )
                            }
                        }

                        Button(
                            onClick = {
                                prefillName = ""
                                prefillAmount = ""
                                showAddDialog = true
                            },
                            colors = ButtonDefaults.buttonColors(
                                containerColor = extended.heroButtonBg,
                                contentColor = extended.heroButtonText
                            ),
                            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                                .testTag("radar_add_reminder_button")
                        ) {
                            Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = "Watch a Free Trial or Bill",
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }
            }

            if (summary.alerts.isEmpty()) {
                item {
                    EmptyCalmCard(
                        icon = Icons.Rounded.NotificationsActive,
                        title = "Zero Sneaky Renewals",
                        message = "Add any free trial or monthly bill so your brain never has to hold renewal dates in working memory."
                    )
                }
            } else {
                items(summary.alerts, key = { it.id }) { alert ->
                    RadarAlertCard(
                        alert = alert,
                        onMarkHandled = { logAsExpense ->
                            alert.sourceReminder?.let { onMarkHandled(it, logAsExpense) }
                        },
                        onDelete = {
                            alert.sourceReminder?.let { onDeleteReminder(it.id) }
                        },
                        onOpenDebtTab = onOpenDebtTab,
                        onTrackDetected = {
                            prefillName = alert.title
                            prefillAmount = "%.2f".format(alert.amountCents / 100.0)
                            showAddDialog = true
                        }
                    )
                }
            }

            item { Spacer(Modifier.height(24.dp)) }
        }
    }

    if (showAddDialog) {
        AddRadarReminderDialog(
            initialName = prefillName,
            initialAmount = prefillAmount,
            onDismiss = { showAddDialog = false },
            onConfirm = { name, amount, dueDay, isFreeTrial, trialEndMillis ->
                onAddReminder(name, amount, dueDay, isFreeTrial, trialEndMillis)
                showAddDialog = false
            }
        )
    }
}

@Composable
private fun RadarAlertCard(
    alert: RadarAlert,
    onMarkHandled: (logAsExpense: Boolean) -> Unit,
    onDelete: () -> Unit,
    onOpenDebtTab: () -> Unit,
    onTrackDetected: () -> Unit
) {
    var reviewBill by remember { mutableStateOf(false) }
    val extended = LocalKindBudgetColors.current

    val badgeContainer = when {
        alert.needsAttentionSoon -> extended.sparkGoldContainer
        alert.kind == RadarKind.DETECTED_RECURRING -> extended.shieldLavenderContainer
        else -> MaterialTheme.colorScheme.primaryContainer
    }
    val badgeContent = when {
        alert.needsAttentionSoon -> extended.onSparkGoldContainer
        alert.kind == RadarKind.DETECTED_RECURRING -> extended.onShieldLavenderContainer
        else -> MaterialTheme.colorScheme.onPrimaryContainer
    }
    val icon = when (alert.kind) {
        RadarKind.FREE_TRIAL -> Icons.Rounded.HourglassTop
        RadarKind.TRACKED_BILL -> Icons.Rounded.EventRepeat
        RadarKind.DEBT_DUE -> Icons.Rounded.CreditCard
        RadarKind.DETECTED_RECURRING -> Icons.Rounded.AutoAwesome
    }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(44.dp)
                        .clip(CircleShape)
                        .background(badgeContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(icon, contentDescription = null, tint = badgeContent)
                }

                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = alert.title,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = alert.subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    if (alert.kind == RadarKind.TRACKED_BILL) {
                        Spacer(modifier = Modifier.height(3.dp))
                        Surface(
                            shape = RoundedCornerShape(8.dp),
                            color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.65f)
                        ) {
                            Text(
                                text = "Auto-resets every month",
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                                modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
                            )
                        }
                    }
                }

                Text(
                    text = formatCurrency(alert.amountCents),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                when (alert.kind) {
                    RadarKind.TRACKED_BILL -> {
                        FilledTonalButton(
                            onClick = { reviewBill = true },
                            modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("radar_paid_and_log_button")
                        ) { Text(stringResource(R.string.payday_review_bill)) }
                        IconButton(onClick = onDelete) {
                            Icon(Icons.Rounded.DeleteOutline, contentDescription = "Delete ${alert.title}",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    RadarKind.FREE_TRIAL -> {
                        FilledTonalButton(
                            onClick = { onMarkHandled(false) },
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                            modifier = Modifier
                                .weight(1f)
                                .heightIn(min = 48.dp)
                        ) {
                            Icon(
                                Icons.Rounded.CheckCircle,
                                contentDescription = null,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = "Handled (+20 Sparks)",
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        IconButton(onClick = onDelete) {
                            Icon(
                                Icons.Rounded.DeleteOutline,
                                contentDescription = "Delete ${alert.title}",
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                    RadarKind.DEBT_DUE -> {
                        FilledTonalButton(
                            onClick = onOpenDebtTab,
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                        ) {
                            Text(stringResource(R.string.ui_go_to_debt_plan), maxLines = 1, softWrap = false)
                        }
                    }
                    RadarKind.DETECTED_RECURRING -> {
                        FilledTonalButton(
                            onClick = onTrackDetected,
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                        ) {
                            Icon(Icons.Rounded.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.ui_track_on_radar), maxLines = 1, softWrap = false)
                        }
                    }
                }
            }
        }
    }
    if (reviewBill) alert.sourceReminder?.let { reminder ->
        BillReviewDialog(reminder, onDismiss = { reviewBill = false }, onConfirm = { log ->
            reviewBill = false
            onMarkHandled(log)
        })
    }

}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AddRadarReminderDialog(
    initialName: String,
    initialAmount: String,
    onDismiss: () -> Unit,
    onConfirm: (
        name: String,
        amountCents: Long,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long
    ) -> Unit
) {
    var name by remember { mutableStateOf(initialName) }
    var amountText by remember { mutableStateOf(initialAmount) }
    var isFreeTrial by remember { mutableStateOf(initialName.isBlank()) }
    var trialDays by remember { mutableIntStateOf(7) }
    var dueDayText by remember { mutableStateOf("15") }

    val parsedAmountCents = parseCanadianAmountCents(amountText) ?: 0L
    val parsedDueDay = (dueDayText.toLongOrNull() ?: 15L).coerceIn(1L, 31L)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_watch_trial_bill)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(
                        selected = isFreeTrial,
                        onClick = { isFreeTrial = true },
                        label = { Text(stringResource(R.string.ui_free_trial), maxLines = 1, softWrap = false) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                    FilterChip(
                        selected = !isFreeTrial,
                        onClick = { isFreeTrial = false },
                        label = { Text(stringResource(R.string.ui_monthly_bill), maxLines = 1, softWrap = false) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                }

                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = { Text(stringResource(R.string.ui_service_bill_name)) },
                    placeholder = { Text(stringResource(R.string.ui_e_g_streaming_trial_gym)) },
                    singleLine = true,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )

                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_renewal_price)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )

                if (isFreeTrial) {
                    Text(
                        text = "Trial ends in:",
                        style = MaterialTheme.typography.labelLarge
                    )
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(3, 7, 14, 30).forEach { days ->
                            FilterChip(
                                selected = trialDays == days,
                                onClick = { trialDays = days },
                                label = { Text("${days}d", maxLines = 1, softWrap = false) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                    }
                } else {
                    OutlinedTextField(
                        value = dueDayText,
                        onValueChange = { dueDayText = it.filter(Char::isDigit).take(2) },
                        label = { Text(stringResource(R.string.ui_due_day_month_1_31)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Text(
                        text = "Monthly bills automatically reset on the 1st of every month once you check them off.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    val trialEnd = if (isFreeTrial) {
                        System.currentTimeMillis() + TimeUnit.DAYS.toMillis(trialDays.toLong())
                    } else {
                        0L
                    }
                    onConfirm(name.trim(), parsedAmountCents, parsedDueDay, isFreeTrial, trialEnd)
                },
                enabled = name.isNotBlank() && parsedAmountCents > 0L,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_add_to_radar), maxLines = 1, softWrap = false)
            }
        },
        dismissButton = {
            TextButton(
                onClick = onDismiss,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_cancel))
            }
        }
    )
}
