package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.AccountBalanceWallet
import androidx.compose.material.icons.rounded.CreditCard
import androidx.compose.material.icons.rounded.Payments
import androidx.compose.material.icons.rounded.Radar
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material3.Checkbox
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.ai.SmartDropBillDraft
import com.example.ai.SmartDropBucketDraft
import com.example.ai.SmartDropDebtDraft
import com.example.ai.SmartDropExpenseDraft
import com.example.ai.SmartDropIncomeDraft
import com.example.ai.SmartDropPlan
import com.example.ai.SmartDropSavingsDraft
import com.example.data.BudgetCategory
import com.example.data.TransactionEntryType
import com.example.ui.theme.LocalKindBudgetColors

@Composable
internal fun SmartDropGroupedReviewList(
    plan: SmartDropPlan,
    budgets: List<BudgetCategory>,
    onUpdatePlan: ((SmartDropPlan) -> SmartDropPlan) -> Unit
) {
    val extended = LocalKindBudgetColors.current
    val bucketCycleNames = budgets.map { it.name }.ifEmpty { listOf("General") }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (plan.suggestedBuckets.isNotEmpty()) {
            DestinationGroupCard(
                icon = Icons.Rounded.AccountBalanceWallet,
                title = "New Flexible Buckets",
                badgeText = "${plan.suggestedBuckets.count { it.selected }}/${plan.suggestedBuckets.size}",
                accentColor = MaterialTheme.colorScheme.primary,
                accentContainer = MaterialTheme.colorScheme.primaryContainer
            ) {
                plan.suggestedBuckets.forEachIndexed { idx, draft ->
                    SuggestedBucketRow(
                        draft = draft,
                        onToggle = { checked ->
                            onUpdatePlan { p ->
                                p.copy(
                                    suggestedBuckets = p.suggestedBuckets.map {
                                        if (it.id == draft.id) it.copy(selected = checked) else it
                                    }
                                )
                            }
                        }
                    )
                    if (idx < plan.suggestedBuckets.lastIndex) {
                        GroupRowDivider()
                    }
                }
            }
        }

        if (plan.expenses.isNotEmpty()) {
            DestinationGroupCard(
                icon = Icons.AutoMirrored.Rounded.ReceiptLong,
                title = "Expenses",
                badgeText = "${plan.expenses.count { it.selected }}/${plan.expenses.size}",
                accentColor = MaterialTheme.colorScheme.primary,
                accentContainer = MaterialTheme.colorScheme.primaryContainer
            ) {
                plan.expenses.forEachIndexed { idx, draft ->
                    ExpenseDraftRow(
                        draft = draft,
                        canCycleBucket = bucketCycleNames.size > 1,
                        onToggle = { checked ->
                            onUpdatePlan { p ->
                                p.copy(
                                    expenses = p.expenses.map {
                                        if (it.id == draft.id) it.copy(selected = checked) else it
                                    }
                                )
                            }
                        },
                        onCycleBucket = {
                            val currentIdx = bucketCycleNames.indexOfFirst {
                                it.equals(draft.categoryName, ignoreCase = true)
                            }
                            val nextName = bucketCycleNames[(currentIdx + 1) % bucketCycleNames.size]
                            onUpdatePlan { p ->
                                p.copy(
                                    expenses = p.expenses.map {
                                        if (it.id == draft.id) it.copy(categoryName = nextName) else it
                                    }
                                )
                            }
                        }
                    )
                    if (idx < plan.expenses.lastIndex) {
                        GroupRowDivider()
                    }
                }
            }
        }

        if (plan.bills.isNotEmpty()) {
            DestinationGroupCard(
                icon = Icons.Rounded.Radar,
                title = "ADHD Tax Radar",
                badgeText = "${plan.bills.count { it.selected }}/${plan.bills.size}",
                accentColor = extended.sparkGold,
                accentContainer = extended.sparkGoldContainer
            ) {
                plan.bills.forEachIndexed { idx, draft ->
                    BillDraftRow(
                        draft = draft,
                        onToggle = { checked ->
                            onUpdatePlan { p ->
                                p.copy(
                                    bills = p.bills.map {
                                        if (it.id == draft.id) it.copy(selected = checked) else it
                                    }
                                )
                            }
                        }
                    )
                    if (idx < plan.bills.lastIndex) {
                        GroupRowDivider()
                    }
                }
            }
        }

        if (plan.savings.isNotEmpty()) {
            DestinationGroupCard(
                icon = Icons.Rounded.Savings,
                title = "Savings Jars",
                badgeText = "${plan.savings.count { it.selected }}/${plan.savings.size}",
                accentColor = MaterialTheme.colorScheme.primary,
                accentContainer = MaterialTheme.colorScheme.primaryContainer
            ) {
                plan.savings.forEachIndexed { idx, draft ->
                    SavingsDraftRow(
                        draft = draft,
                        onToggle = { checked ->
                            onUpdatePlan { p ->
                                p.copy(
                                    savings = p.savings.map {
                                        if (it.id == draft.id) it.copy(selected = checked) else it
                                    }
                                )
                            }
                        }
                    )
                    if (idx < plan.savings.lastIndex) {
                        GroupRowDivider()
                    }
                }
            }
        }

        if (plan.debts.isNotEmpty()) {
            DestinationGroupCard(
                icon = Icons.Rounded.CreditCard,
                title = "Debt Map",
                badgeText = "${plan.debts.count { it.selected }}/${plan.debts.size}",
                accentColor = extended.shieldLavender,
                accentContainer = extended.shieldLavenderContainer
            ) {
                plan.debts.forEachIndexed { idx, draft ->
                    DebtDraftRow(
                        draft = draft,
                        onToggle = { checked ->
                            onUpdatePlan { p ->
                                p.copy(
                                    debts = p.debts.map {
                                        if (it.id == draft.id) it.copy(selected = checked) else it
                                    }
                                )
                            }
                        }
                    )
                    if (idx < plan.debts.lastIndex) {
                        GroupRowDivider()
                    }
                }
            }
        }

        plan.incomeUpdate?.let { income ->
            DestinationGroupCard(
                icon = Icons.Rounded.Payments,
                title = "Monthly Baseline",
                badgeText = if (income.selected) "1/1" else "0/1",
                accentColor = extended.sparkGold,
                accentContainer = extended.sparkGoldContainer
            ) {
                IncomeDraftRow(
                    draft = income,
                    onToggle = { checked ->
                        onUpdatePlan { p ->
                            p.copy(incomeUpdate = p.incomeUpdate?.copy(selected = checked))
                        }
                    }
                )
            }
        }
    }
}

@Composable
private fun DestinationGroupCard(
    icon: ImageVector,
    title: String,
    badgeText: String,
    accentColor: Color,
    accentContainer: Color,
    content: @Composable () -> Unit
) {
    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(14.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Box(
                        modifier = Modifier
                            .size(30.dp)
                            .clip(CircleShape)
                            .background(accentContainer),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = null,
                            tint = accentColor,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = accentContainer
                ) {
                    Text(
                        text = badgeText,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = accentColor,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                    )
                }
            }
            Spacer(modifier = Modifier.size(8.dp))
            content()
        }
    }
}

@Composable
private fun GroupRowDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(vertical = 4.dp),
        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.55f)
    )
}

@Composable
private fun ExpenseDraftRow(
    draft: SmartDropExpenseDraft,
    canCycleBucket: Boolean,
    onToggle: (Boolean) -> Unit,
    onCycleBucket: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(
            checked = draft.selected,
            onCheckedChange = null
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.title,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                color = if (draft.selected) {
                    MaterialTheme.colorScheme.onSurface
                } else {
                    MaterialTheme.colorScheme.onSurfaceVariant
                },
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.padding(top = 2.dp)
            ) {
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.7f),
                    modifier = if (canCycleBucket) {
                        Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .clickable(onClick = onCycleBucket)
                    } else {
                        Modifier
                    }
                ) {
                    Text(
                        text = draft.categoryName,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onPrimaryContainer,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                    )
                }
                if (draft.entryType != TransactionEntryType.EXPENSE) {
                    Text(
                        text = "• ${draft.entryType.label}",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.primary,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
                if (draft.isTaxDeductible) {
                    Text(
                        text = "• Tax review",
                        style = MaterialTheme.typography.labelSmall,
                        color = extended.sparkGold,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
                Text(
                    text = if (draft.occurredDateIso == null) "Today (assumed — confirm)" else formatShortDate(draft.occurredAtMillis),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1
                )
                if (draft.isLikelyDuplicate) {
                    Text(
                        text = "• Duplicate",
                        style = MaterialTheme.typography.labelSmall,
                        color = extended.sparkGold,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
            }
        }
        Spacer(modifier = Modifier.width(8.dp))
        val isCredit = draft.entryType != TransactionEntryType.EXPENSE
        Text(
            text = (if (isCredit) "+" else "") + formatCurrency(draft.amountCents),
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = when {
                !draft.selected -> MaterialTheme.colorScheme.onSurfaceVariant
                isCredit -> MaterialTheme.colorScheme.primary
                else -> MaterialTheme.colorScheme.onSurface
            },
            maxLines = 1
        )
    }
}

@Composable
private fun BillDraftRow(
    draft: SmartDropBillDraft,
    onToggle: (Boolean) -> Unit
) {
    val extended = LocalKindBudgetColors.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = draft.selected, onCheckedChange = null)
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.name,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            val subtitle = buildString {
                if (draft.isFreeTrial) {
                    append("Free trial")
                    draft.trialDaysFromNow?.let { append(" • ends in ${it}d") }
                } else {
                    append("Recurring • Day ${draft.dueDayOfMonth}")
                }
                if (draft.isLikelyDuplicate) append(" • Already on Radar")
            }
            Text(
                text = subtitle,
                style = MaterialTheme.typography.labelSmall,
                color = if (draft.isLikelyDuplicate) extended.sparkGold else MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Spacer(modifier = Modifier.width(8.dp))
        Text(
            text = if (draft.amountCents > 0L) "${formatCurrency(draft.amountCents)}/mo" else "Trial",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            maxLines = 1
        )
    }
}

@Composable
private fun SavingsDraftRow(
    draft: SmartDropSavingsDraft,
    onToggle: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = draft.selected, onCheckedChange = null)
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.jarName,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = if (draft.isNewJar) {
                    val target = draft.targetAmountCents
                    if (target == null) "Needs a goal target — add manually" else "New jar (goal ${formatCurrency(target, false)})"
                } else {
                    "Adds directly to existing savings jar"
                },
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Spacer(modifier = Modifier.width(8.dp))
        Text(
            text = "+${formatCurrency(draft.amountCents)}",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary,
            maxLines = 1
        )
    }
}

@Composable
private fun DebtDraftRow(
    draft: SmartDropDebtDraft,
    onToggle: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = draft.selected, onCheckedChange = null)
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.name,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            val detail = if (draft.isPaymentOnExisting) {
                "Full recorded balance reduction today; use Debt Plan for a split"
            } else {
                buildString {
                    append("New debt")
                    if (draft.aprBasisPoints > 0L) append(" • ${"%.1f".format(draft.aprBasisPoints / 100.0)}% APR")
                    append(" • Due day ${draft.dueDayOfMonth}")
                }
            }
            Text(
                text = detail,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Spacer(modifier = Modifier.width(8.dp))
        Text(
            text = formatCurrency(draft.amountCents),
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            maxLines = 1
        )
    }
}

@Composable
private fun SuggestedBucketRow(
    draft: SmartDropBucketDraft,
    onToggle: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = draft.selected, onCheckedChange = null)
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.name,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = "Auto-suggested monthly envelope",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1
            )
        }
        Spacer(modifier = Modifier.width(8.dp))
        Text(
            text = "${formatCurrency(draft.monthlyLimitCents, false)}/mo",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            maxLines = 1
        )
    }
}

@Composable
private fun IncomeDraftRow(
    draft: SmartDropIncomeDraft,
    onToggle: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .toggleable(value = draft.selected, role = Role.Checkbox, onValueChange = onToggle)
            .padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = draft.selected, onCheckedChange = null)
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = draft.sourceLabel,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = "Updates your monthly Safe-to-Spend baseline",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Spacer(modifier = Modifier.width(8.dp))
        Text(
            text = "${formatCurrency(draft.monthlyAmountCents, false)}/mo",
            style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold,
            color = MaterialTheme.colorScheme.primary,
            maxLines = 1
        )
    }
}
