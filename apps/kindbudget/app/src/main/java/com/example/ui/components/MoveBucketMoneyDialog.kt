package com.example.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.BudgetCategory

/**
 * Zero-shame ADHD bucket rebalancing dialog ("Roll with the Punches").
 * Moves budget room from one flexible bucket to another in 1 tap.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MoveBucketMoneyDialog(
    budgets: List<BudgetCategory>,
    spentByBucketId: Map<String, Long>,
    initialTargetBucket: BudgetCategory? = null,
    initialAmountCents: Long? = null,
    onDismiss: () -> Unit,
    onConfirmTransfer: (from: BudgetCategory, to: BudgetCategory, amountCents: Long) -> Unit
) {
    if (budgets.size < 2) {
        onDismiss()
        return
    }

    val defaultTarget = initialTargetBucket ?: budgets.maxByOrNull {
        (spentByBucketId[it.id] ?: 0L) - it.monthlyLimitCents
    } ?: budgets.first()

    val defaultSource = budgets
        .filter { it.id != defaultTarget.id }
        .maxByOrNull { it.monthlyLimitCents - (spentByBucketId[it.id] ?: 0L) }
        ?: budgets.first { it.id != defaultTarget.id }

    var fromBucketId by remember(defaultSource.id) { mutableStateOf(defaultSource.id) }
    var toBucketId by remember(defaultTarget.id) { mutableStateOf(defaultTarget.id) }

    val fromBucket = budgets.firstOrNull { it.id == fromBucketId } ?: defaultSource
    val toBucket = budgets.firstOrNull { it.id == toBucketId } ?: defaultTarget
    val maxTransferableCents = (fromBucket.monthlyLimitCents - 100L).coerceAtLeast(0L)

    val suggestedStart = remember(initialAmountCents, maxTransferableCents) {
        val rawCents = initialAmountCents?.takeIf { it > 0L }?.let { ((it + 99L) / 100L) * 100L } ?: 2_500L
        (rawCents.coerceAtMost(maxTransferableCents.coerceAtLeast(100L)) / 100L).toInt().toString()
    }
    var amountText by remember(suggestedStart) { mutableStateOf(suggestedStart) }

    val parsedAmount = parseCanadianAmountCents(amountText)
    val valid = fromBucket.id != toBucket.id &&
        parsedAmount != null &&
        parsedAmount > 0L &&
        parsedAmount <= maxTransferableCents

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_move_bucket_room)) },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(
                    text = "Plans shift — moving room between buckets keeps your budget realistic with zero shame.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )

                Text(
                    text = "Borrow from",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    budgets.forEach { bucket ->
                        val avail = (bucket.monthlyLimitCents - (spentByBucketId[bucket.id] ?: 0L)).coerceAtLeast(0L)
                        FilterChip(
                            selected = bucket.id == fromBucket.id,
                            onClick = {
                                fromBucketId = bucket.id
                                if (toBucketId == bucket.id) {
                                    toBucketId = budgets.first { it.id != bucket.id }.id
                                }
                            },
                            label = {
                                Text("${bucket.name} (${formatCurrency(avail, false)} left)")
                            },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }

                Text(
                    text = "Move into",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    budgets.filter { it.id != fromBucket.id }.forEach { bucket ->
                        FilterChip(
                            selected = bucket.id == toBucket.id,
                            onClick = { toBucketId = bucket.id },
                            label = { Text(bucket.name) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }

                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_amount_to_move)) },
                    supportingText = {
                        Text("Up to ${formatCurrency(maxTransferableCents, false)} available from ${fromBucket.name}")
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("move_bucket_amount_input")
                )
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    if (valid) {
                        onConfirmTransfer(fromBucket, toBucket, parsedAmount)
                    }
                },
                enabled = valid,
                modifier = Modifier.testTag("confirm_bucket_transfer_button")
            ) {
                Text(stringResource(R.string.ui_move_10_sparks))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}
