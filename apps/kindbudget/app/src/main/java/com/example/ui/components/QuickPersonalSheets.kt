package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.PushPin
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.TextButton
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.HomeQuickPin
import com.example.data.InteracTextParser
import com.example.data.ParsedInteracEntry
import com.example.data.TransactionEntryType
import kotlinx.coroutines.launch

/**
 * Zero-permission 1-tap Instant Log sheet for Canadian Interac e-Transfer & bank alert texts
 * (either pasted from clipboard or routed automatically from Android's Share Sheet).
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun InstantInteracLogSheet(
    initialText: String = "",
    budgets: List<BudgetCategory>,
    accounts: List<CashAccount>,
    defaultAccountId: String?,
    onLogParsed: (
        entry: ParsedInteracEntry,
        title: String,
        amountCents: Long,
        entryType: TransactionEntryType,
        categoryId: String?,
        categoryName: String?,
        accountId: String?
    ) -> Unit,
    onSendToSmartDrop: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    val clipboard = LocalClipboard.current
    val clipboardScope = rememberCoroutineScope()
    var rawText by remember { mutableStateOf(initialText) }
    val bucketNames = remember(budgets) { budgets.map { it.name } }
    val parsed = remember(rawText, bucketNames) { InteracTextParser.parse(rawText, bucketNames) }

    var editableTitle by remember { mutableStateOf("") }
    var editableAmount by remember { mutableStateOf("") }
    var editableType by remember { mutableStateOf(TransactionEntryType.EXPENSE) }
    var selectedBucketId by remember { mutableStateOf<String?>(null) }
    var selectedAccountId by remember { mutableStateOf<String?>(defaultAccountId) }

    LaunchedEffect(parsed) {
        if (parsed != null) {
            editableTitle = parsed.title
            editableAmount = "%.2f".format(parsed.amountCents / 100.0)
            editableType = parsed.entryType
            selectedBucketId = budgets.firstOrNull {
                it.name.equals(parsed.suggestedCategory, ignoreCase = true)
            }?.id ?: budgets.firstOrNull()?.id
            selectedAccountId = accounts.firstOrNull {
                it.parsedType() == parsed.suggestedAccountType
            }?.id ?: defaultAccountId ?: accounts.firstOrNull()?.id
        }
    }

    AdaptiveWorkflowSheet(
        shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(horizontal = 20.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Instant Interac & Bank Text",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "Paste or share any Interac e-Transfer or card alert",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                FilledTonalButton(
                    onClick = {
                        clipboardScope.launch {
                            val pasted = runCatching { clipboard.getClipEntry()?.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()?.trim().orEmpty() }.getOrDefault("")
                            if (pasted.isNotEmpty()) rawText = pasted
                        }
                    },
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .testTag("instant_interac_paste_button")
                ) {
                    Icon(Icons.Rounded.ContentPaste, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_paste), maxLines = 1, softWrap = false)
                }
            }

            OutlinedTextField(
                value = rawText,
                onValueChange = { rawText = it.take(500) },
                label = { Text(stringResource(R.string.ui_interac_bank_message)) },
                placeholder = { Text(stringResource(R.string.ui_e_g_interac_e_transfer_you_sent)) },
                minLines = 2,
                maxLines = 4,
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("instant_interac_input")
            )

            if (parsed != null) {
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.25f)),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(18.dp)
                            )
                            Text(
                                text = "Detected ${parsed.sourceLabel}",
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer
                            )
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(
                                value = editableTitle,
                                onValueChange = { editableTitle = it.take(80) },
                                label = { Text(stringResource(R.string.ui_title)) },
                                singleLine = true,
                                modifier = Modifier.weight(1.4f)
                            )
                            OutlinedTextField(
                                value = editableAmount,
                                onValueChange = { editableAmount = it },
                                label = { Text(stringResource(R.string.ui_amount_2)) },
                                singleLine = true,
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                modifier = Modifier.weight(1f)
                            )
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf(
                                TransactionEntryType.EXPENSE,
                                TransactionEntryType.REFUND,
                                TransactionEntryType.INCOME
                            ).forEach { t ->
                                FilterChip(
                                    selected = editableType == t,
                                    onClick = { editableType = t },
                                    label = { Text(t.label) },
                                    modifier = Modifier.weight(1f).heightIn(min = 48.dp)
                                )
                            }
                        }

                        if (editableType != TransactionEntryType.INCOME && budgets.isNotEmpty()) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                budgets.take(6).forEach { bucket ->
                                    FilterChip(
                                        selected = selectedBucketId == bucket.id,
                                        onClick = { selectedBucketId = bucket.id },
                                        label = { Text(bucket.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    )
                                }
                            }
                        }

                        if (accounts.isNotEmpty()) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                accounts.forEach { acct ->
                                    FilterChip(
                                        selected = selectedAccountId == acct.id,
                                        onClick = { selectedAccountId = if (selectedAccountId == acct.id) null else acct.id },
                                        label = { Text(acct.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    )
                                }
                            }
                        }

                        val finalAmtCents = parseCanadianAmountCents(editableAmount) ?: 0L
                        Button(
                            onClick = {
                                val chosenBucket = budgets.firstOrNull { it.id == selectedBucketId }
                                onLogParsed(
                                    parsed,
                                    editableTitle.trim().ifBlank { parsed.title },
                                    finalAmtCents,
                                    editableType,
                                    chosenBucket?.id,
                                    chosenBucket?.name,
                                    selectedAccountId
                                )
                            },
                            enabled = finalAmtCents > 0L,
                            shape = RoundedCornerShape(16.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 50.dp)
                                .testTag("instant_interac_log_button")
                        ) {
                            Icon(Icons.Rounded.CheckCircle, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("Log ${formatCurrency(finalAmtCents)} Now")
                        }
                    }
                }
            } else if (rawText.isNotBlank()) {
                OutlinedButton(
                    onClick = { onSendToSmartDrop(rawText) },
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                ) {
                    Text(stringResource(R.string.ui_multiple_items_send_to_smart_drop_ai))
                }
            }

            Spacer(Modifier.height(10.dp))
        }
    }
}

/**
 * Lets the user choose which 4 Quick-Pin tiles live on their Home screen.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CustomizeQuickPinsSheet(
    currentPins: List<HomeQuickPin>,
    onSave: (List<HomeQuickPin>) -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    var selected by remember(currentPins) { mutableStateOf(currentPins.take(4)) }

    AdaptiveWorkflowSheet(
        shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(horizontal = 20.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Customize Home Pins",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "Pick 4 shortcuts (${selected.size}/4 selected)",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                TextButton(
                    onClick = { selected = HomeQuickPin.defaultPins },
                    modifier = Modifier.heightIn(min = 48.dp)
                ) {
                    Text(stringResource(R.string.ui_reset))
                }
            }

            HomeQuickPin.entries.forEach { pin ->
                val orderIdx = selected.indexOf(pin)
                val isSelected = orderIdx >= 0
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = if (isSelected) {
                        MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.65f)
                    } else {
                        MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.4f)
                    },
                    border = BorderStroke(
                        1.dp,
                        if (isSelected) MaterialTheme.colorScheme.primary.copy(alpha = 0.4f)
                        else MaterialTheme.colorScheme.outlineVariant
                    ),
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .clickable {
                            selected = if (isSelected) {
                                selected - pin
                            } else if (selected.size < 4) {
                                selected + pin
                            } else {
                                selected.drop(1) + pin
                            }
                        }
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 56.dp)
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(
                                    if (isSelected) MaterialTheme.colorScheme.primary
                                    else MaterialTheme.colorScheme.surface
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            if (isSelected) {
                                Text(
                                    text = "${orderIdx + 1}",
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.onPrimary
                                )
                            } else {
                                Icon(
                                    imageVector = Icons.Rounded.PushPin,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(15.dp)
                                )
                            }
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = pin.label,
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = pin.subtitle,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }

            Button(
                onClick = { onSave(selected) },
                enabled = selected.size == 4,
                shape = RoundedCornerShape(16.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 50.dp)
                    .testTag("save_quick_pins_button")
            ) {
                Text(if (selected.size == 4) "Save 4 Home Pins" else "Pick ${4 - selected.size} more")
            }

            Spacer(Modifier.height(10.dp))
        }
    }
}
