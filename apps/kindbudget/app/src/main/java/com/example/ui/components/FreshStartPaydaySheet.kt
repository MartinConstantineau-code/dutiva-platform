package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.FreshStartMode
import com.example.finance.CanadianLocale
import com.example.finance.parsePaydayCents
import java.text.DateFormat
import java.util.Date

/** Advanced, explicit routine fresh start with optional number-reset modes. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FreshStartPaydaySheet(
    currentMonthlyIncome: Double,
    hasCategoryBudget: Boolean,
    freshStartMillis: Long = 0L,
    onFreshStart: (Double?, FreshStartMode) -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    var selectedMode by remember { mutableStateOf(FreshStartMode.ROUTINE_ONLY) }
    var baselineText by remember { mutableStateOf("") }
    var confirmed by remember { mutableStateOf(false) }
    val parsed = if (baselineText.isBlank() || hasCategoryBudget) null else parsePaydayCents(baselineText)?.div(100.0)
    val valid = baselineText.isBlank() || hasCategoryBudget || parsed != null
    val activeSinceText = remember(freshStartMillis) {
        if (freshStartMillis > 0L) {
            DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT, CanadianLocale.current())
                .format(Date(freshStartMillis))
        } else null
    }

    AdaptiveWorkflowSheet(
        shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(R.string.payday_reset_title), style = MaterialTheme.typography.headlineSmall)
            Text(stringResource(R.string.payday_reset_warning), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(
                stringResource(R.string.payday_reset_unlimited),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (activeSinceText != null) {
                Text(
                    stringResource(R.string.payday_reset_active_since, activeSinceText),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary
                )
            }

            Text(
                stringResource(R.string.payday_reset_mode_heading),
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .selectableGroup(),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                FreshStartModeOptionCard(
                    title = stringResource(R.string.payday_reset_mode_routine),
                    description = stringResource(R.string.payday_reset_mode_routine_desc),
                    selected = selectedMode == FreshStartMode.ROUTINE_ONLY,
                    isDestructive = false,
                    testTag = "fresh_start_mode_routine",
                    onSelect = {
                        selectedMode = FreshStartMode.ROUTINE_ONLY
                        confirmed = false
                    }
                )
                FreshStartModeOptionCard(
                    title = stringResource(R.string.payday_reset_mode_month),
                    description = stringResource(R.string.payday_reset_mode_month_desc),
                    selected = selectedMode == FreshStartMode.RESET_MONTH_CYCLE,
                    isDestructive = false,
                    testTag = "fresh_start_mode_month",
                    onSelect = {
                        selectedMode = FreshStartMode.RESET_MONTH_CYCLE
                        confirmed = false
                    }
                )
                FreshStartModeOptionCard(
                    title = stringResource(R.string.payday_reset_mode_all),
                    description = stringResource(R.string.payday_reset_mode_all_desc),
                    selected = selectedMode == FreshStartMode.RESET_ALL_NUMBERS,
                    isDestructive = true,
                    testTag = "fresh_start_mode_all",
                    onSelect = {
                        selectedMode = FreshStartMode.RESET_ALL_NUMBERS
                        confirmed = false
                    }
                )
            }

            if (hasCategoryBudget) {
                Text(stringResource(R.string.payday_reset_categories), style = MaterialTheme.typography.bodySmall)
            } else {
                Text(stringResource(R.string.payday_reset_current, CanadianLocale.formatCurrency(currentMonthlyIncome)))
                OutlinedTextField(
                    value = baselineText,
                    onValueChange = { baselineText = it; confirmed = false },
                    singleLine = true,
                    label = { Text(stringResource(R.string.payday_reset_baseline)) },
                    isError = !valid,
                    supportingText = {
                        Text(stringResource(if (valid) R.string.payday_reset_keep else R.string.payday_invalid_amount))
                    },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
            }

            val confirmLabel = when (selectedMode) {
                FreshStartMode.ROUTINE_ONLY -> stringResource(R.string.payday_reset_confirm)
                FreshStartMode.RESET_MONTH_CYCLE -> stringResource(R.string.payday_reset_confirm_month)
                FreshStartMode.RESET_ALL_NUMBERS -> stringResource(R.string.payday_reset_confirm_all)
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .toggleable(value = confirmed, role = Role.Checkbox, onValueChange = { confirmed = it }),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Checkbox(checked = confirmed, onCheckedChange = null)
                Text(confirmLabel, modifier = Modifier.weight(1f))
            }

            val actionLabel = when (selectedMode) {
                FreshStartMode.ROUTINE_ONLY -> stringResource(R.string.payday_reset_action)
                FreshStartMode.RESET_MONTH_CYCLE -> stringResource(R.string.payday_reset_action_month)
                FreshStartMode.RESET_ALL_NUMBERS -> stringResource(R.string.payday_reset_action_all)
            }
            val buttonColors = if (selectedMode == FreshStartMode.RESET_ALL_NUMBERS) {
                ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.error,
                    contentColor = MaterialTheme.colorScheme.onError
                )
            } else {
                ButtonDefaults.buttonColors()
            }
            Button(
                onClick = {
                    onFreshStart(parsed, selectedMode)
                    onDismiss()
                },
                enabled = confirmed && valid,
                colors = buttonColors,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 52.dp)
                    .testTag("confirm_fresh_start_button")
            ) {
                Text(actionLabel)
            }
            OutlinedButton(
                onClick = onDismiss,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.reg_cancel))
            }
        }
    }
}

@Composable
private fun FreshStartModeOptionCard(
    title: String,
    description: String,
    selected: Boolean,
    isDestructive: Boolean,
    testTag: String,
    onSelect: () -> Unit
) {
    val borderColor = when {
        selected && isDestructive -> MaterialTheme.colorScheme.error
        selected -> MaterialTheme.colorScheme.primary
        else -> MaterialTheme.colorScheme.outlineVariant
    }
    val containerColor = when {
        selected && isDestructive -> MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.35f)
        selected -> MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.35f)
        else -> MaterialTheme.colorScheme.surfaceContainerLow
    }
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = containerColor,
        border = BorderStroke(if (selected) 1.5.dp else 1.dp, borderColor),
        modifier = Modifier
            .fillMaxWidth()
            .selectable(selected = selected, role = Role.RadioButton, onClick = onSelect)
            .testTag(testTag)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.Top
        ) {
            RadioButton(selected = selected, onClick = null)
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    color = if (isDestructive && selected) {
                        MaterialTheme.colorScheme.error
                    } else {
                        MaterialTheme.colorScheme.onSurface
                    }
                )
                Text(
                    text = description,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}
