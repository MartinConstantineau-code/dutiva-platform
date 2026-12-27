package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Balance
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.BudgetCategory
import com.example.finance.CanadianProvince
import com.example.finance.CanadianSalesTax
import java.math.BigDecimal
import java.time.LocalDate
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.res.stringResource
import com.example.R
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.TaxCategoryOptions
import com.example.ui.KindBudgetUiState
import com.example.ui.theme.LocalKindBudgetColors

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun AffordabilityPreviewSheet(
    state: KindBudgetUiState.Ready,
    onDismiss: () -> Unit,
    onLogPurchase: (
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        isTaxDeductible: Boolean,
        taxCategory: String?
    ) -> Unit,
    onPauseInShield: (
        itemName: String,
        priceCents: Long,
        categoryName: String
    ) -> Unit,
    onSkipAndSave: (goal: SavingsGoal, amountCents: Long) -> Unit
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    val extended = LocalKindBudgetColors.current

    var itemName by remember { mutableStateOf("") }
    var priceText by rememberSaveable { mutableStateOf("") }
    var includeStandardSalesTax by rememberSaveable { mutableStateOf(false) }
    var selectedBucket by remember(state.budgets) {
        mutableStateOf(
            state.budgets.firstOrNull { it.name.contains("Fun", true) } ?: state.budgets.firstOrNull()
        )
    }
    var isTaxDeductible by remember { mutableStateOf(false) }
    var selectedTaxCategory by remember { mutableStateOf(TaxCategoryOptions.presets.first()) }

    val parsedPrice = evaluateAmountExpressionCents(priceText)
    val showMathPreview = isMathExpression(priceText) && parsedPrice != null && parsedPrice > 0L
    val basePriceCents = parsedPrice?.takeIf { it > 0L } ?: 0L
    val purchaseProvince = CanadianProvince.fromCode(state.profile.canadianProvinceCode)
    val taxEstimate = if (basePriceCents > 0L) {
        CanadianSalesTax.estimate(BigDecimal.valueOf(basePriceCents, 2), purchaseProvince, LocalDate.now())
    } else null
    val estimatingTax = includeStandardSalesTax && taxEstimate != null
    val purchaseCents = if (estimatingTax) {
        runCatching { com.example.finance.BudgetMoney.exactSignedCents(requireNotNull(taxEstimate).total) }.getOrNull()
    } else {
        basePriceCents.takeIf { it > 0L }
    }
    val hasValidAmount = basePriceCents > 0L && purchaseCents != null && (!includeStandardSalesTax || taxEstimate != null)
    val cleanTitle = itemName.trim().ifEmpty { "Planned Purchase" }

    val hasMonthlyPlan = state.confirmedEstimate
    val currentSafeToday = state.safeToSpendTodayCents
    val remainingPlanCents = state.remainingThisMonthCents
    val projectedRemainingCents = if (remainingPlanCents != null && purchaseCents != null) {
        Math.subtractExact(remainingPlanCents, purchaseCents)
    } else null
    val cashFit = purchaseCents?.let { state.cashPosition.purchaseFits(it) }
    val projectedCash = state.cashPosition.availableCents?.let { available -> purchaseCents?.let { (available - it).coerceAtLeast(0) } }
    val planDailyCents = projectedRemainingCents?.let { com.example.finance.BudgetMoney.daily(it, state.daysLeftInMonth) }
    val projectedSafeCents = if (projectedCash != null && planDailyCents != null) {
        minOf(planDailyCents, com.example.finance.BudgetMoney.daily(projectedCash, state.daysLeftInMonth))
    } else planDailyCents


    val activeBucket = selectedBucket
    val bucketSpentNowCents = activeBucket?.let { state.spentForCategoryCents(it) }
    val bucketSpentAfterCents = if (bucketSpentNowCents != null && purchaseCents != null) {
        Math.addExact(bucketSpentNowCents, purchaseCents)
    } else null
    val bucketLimitCents = activeBucket?.monthlyLimitCents ?: 0L
    val bucketFracAfter = if (bucketLimitCents > 0L && bucketSpentAfterCents != null) {
        (bucketSpentAfterCents.toDouble() / bucketLimitCents).toFloat().coerceIn(0f, 1f)
    } else 0f

    val topGoal = state.savingsGoals.firstOrNull { it.progressFraction() < 1f } ?: state.savingsGoals.firstOrNull()


    val verdictText = when {
        priceText.isBlank() -> stringResource(R.string.personal_purchase_enter_price)
        parsedPrice != null && purchaseCents == null && !estimatingTax -> stringResource(R.string.personal_purchase_exact_cents)
        !hasValidAmount -> stringResource(R.string.personal_purchase_enter_price)
        state.syncStatus != com.example.data.FinancialSyncStatus.CONFIRMED -> stringResource(R.string.reliability_purchase_sync)
        !hasMonthlyPlan || projectedRemainingCents == null -> stringResource(R.string.personal_purchase_no_plan)
        cashFit == false && projectedRemainingCents >= 0L -> stringResource(R.string.personal_purchase_cash_shortfall)
        projectedRemainingCents >= 0L && (bucketLimitCents <= 0L || (bucketSpentAfterCents ?: Long.MAX_VALUE) <= bucketLimitCents) ->
            stringResource(R.string.personal_purchase_within_plan, projectedSafeCents?.let(::formatCurrency) ?: "—")
        projectedRemainingCents >= 0L ->
            stringResource(R.string.personal_purchase_bucket_over, activeBucket?.name.orEmpty())
        else ->
            stringResource(R.string.personal_purchase_plan_shortfall, formatCurrency(-projectedRemainingCents))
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
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 22.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Balance,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(26.dp)
                )
                Column {
                    Text(
                        text = stringResource(R.string.personal_purchase_budget_only),
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = stringResource(R.string.personal_purchase_zero_shame),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                listOf(15, 35, 75, 150, 300).forEach { preset ->
                    FilterChip(
                        selected = priceText == preset.toString(),
                        onClick = { priceText = preset.toString() },
                        label = { Text("$$preset") }
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                OutlinedTextField(
                    value = priceText,
                    onValueChange = { priceText = it },
                    label = { Text(stringResource(R.string.ca_price_cad)) },
                    placeholder = { Text(stringResource(R.string.ui_49_00_90_2)) },
                    supportingText = if (showMathPreview) {
                        {
                            Text(
                                text = formatExpressionPreview(parsedPrice),
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.primary
                            )
                        }
                    } else null,
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text),
                    modifier = Modifier
                        .weight(0.95f)
                        .testTag("affordability_price_input")
                )
                OutlinedTextField(
                    value = itemName,
                    onValueChange = { itemName = it.take(80) },
                    label = { Text(stringResource(R.string.ui_item_optional)) },
                    placeholder = { Text(stringResource(R.string.ui_headphones)) },
                    singleLine = true,
                    modifier = Modifier
                        .weight(1.3f)
                        .testTag("affordability_item_input")
                )
            }

            // No additional tax unless the user explicitly confirms a pre-tax, standard-rate price.
            if (purchaseProvince != null && taxEstimate != null) {
                Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.surfaceVariant) {
                    Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        val salesTaxLabel = stringResource(R.string.ca_add_sales_tax, purchaseProvince.displayName())
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(salesTaxLabel,
                                    style = MaterialTheme.typography.titleSmall)
                                Text(stringResource(R.string.ca_standard_tax_note), style = MaterialTheme.typography.bodySmall)
                            }
                            Switch(checked = includeStandardSalesTax, onCheckedChange = { includeStandardSalesTax = it },
                                modifier = Modifier.semantics { contentDescription = salesTaxLabel }.testTag("include_standard_sales_tax"))
                        }
                        if (estimatingTax && basePriceCents > 0L) {
                            Text(stringResource(R.string.ca_purchase_tax_total,
                                formatCurrency(com.example.finance.BudgetMoney.exactSignedCents(taxEstimate.gstOrHst.plus(taxEstimate.provincialTax))),
                                purchaseCents?.let(::formatCurrency) ?: "—"), style = MaterialTheme.typography.titleMedium)
                            Text(stringResource(R.string.ca_use_actual_total), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            } else {
                if (includeStandardSalesTax) {
                    TextButton(onClick = { includeStandardSalesTax = false }) {
                        Text(stringResource(R.string.ca_use_entered_total))
                    }
                }
                Text(stringResource(if (purchaseProvince == null) R.string.ca_choose_province else R.string.ca_tax_unavailable),
                    style = MaterialTheme.typography.bodySmall)
            }

            if (state.budgets.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    state.budgets.forEach { bucket ->
                        FilterChip(
                            selected = selectedBucket?.id == bucket.id,
                            onClick = { selectedBucket = bucket },
                            label = { Text(bucket.name) }
                        )
                    }
                }
            }

            if (state.profile.taxAwareEnabled) {
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = "Flag for tax review?",
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Text(
                                    text = "Save for later review. A tag does not establish tax deductibility or a refund.",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.primary
                                )
                            }
                            Switch(
                                checked = isTaxDeductible,
                                onCheckedChange = { isTaxDeductible = it }
                            )
                        }
                        if (isTaxDeductible) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                TaxCategoryOptions.presets.take(5).forEach { cat ->
                                    FilterChip(
                                        selected = selectedTaxCategory == cat,
                                        onClick = { selectedTaxCategory = cat },
                                        label = { Text(cat, maxLines = 1) }
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Live Impact Preview Card
            val verdictBg = when {
                !hasValidAmount || !hasMonthlyPlan -> MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.6f)
                (projectedRemainingCents ?: Long.MIN_VALUE) >= 0L -> MaterialTheme.colorScheme.primaryContainer
                else -> extended.gentleAlertContainer
            }
            val verdictFg = when {
                !hasValidAmount || !hasMonthlyPlan -> MaterialTheme.colorScheme.onSurface
                (projectedRemainingCents ?: Long.MIN_VALUE) >= 0L -> MaterialTheme.colorScheme.onPrimaryContainer
                else -> extended.onGentleAlertContainer
            }

            Surface(
                shape = RoundedCornerShape(22.dp),
                color = verdictBg,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f)),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(
                        text = verdictText,
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = verdictFg
                    )

                    if (hasValidAmount && hasMonthlyPlan) {
                        Column(
                            modifier = Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.8f),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(modifier = Modifier.padding(10.dp)) {
                                    Text(
                                        text = stringResource(R.string.personal_daily_budget),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    Text(
                                        text = "${currentSafeToday?.let { formatCurrency(it, false) } ?: "—"} → ${projectedSafeCents?.let { formatCurrency(it, false) } ?: "—"}",
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = MaterialTheme.colorScheme.surface.copy(alpha = 0.8f),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(modifier = Modifier.padding(10.dp)) {
                                    Text(
                                        text = stringResource(R.string.personal_remaining_plan),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    Text(
                                        text = projectedRemainingCents?.let { formatCurrency(it, false) } ?: "—",
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.Bold,
                                        color = if ((projectedRemainingCents ?: Long.MIN_VALUE) >= 0L) {
                                            MaterialTheme.colorScheme.primary
                                        } else {
                                            extended.gentleAlert
                                        }
                                    )
                                }
                            }
                        }

                        if (activeBucket != null && bucketLimitCents > 0L) {
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        text = activeBucket.name,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = FontWeight.SemiBold,
                                        color = verdictFg
                                    )
                                    Text(
                                        text = "${bucketSpentAfterCents?.let { formatCurrency(it, false) } ?: "—"} / ${formatCurrency(bucketLimitCents, false)}",
                                        style = MaterialTheme.typography.labelMedium,
                                        color = verdictFg
                                    )
                                }
                                LinearProgressIndicator(
                                    progress = { bucketFracAfter },
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(8.dp)
                                        .clip(RoundedCornerShape(4.dp)),
                                    color = if ((bucketSpentAfterCents ?: 0L) > bucketLimitCents) extended.gentleAlert else MaterialTheme.colorScheme.primary,
                                    trackColor = MaterialTheme.colorScheme.surface.copy(alpha = 0.65f)
                                )
                            }
                        }

                        if (topGoal != null && topGoal.targetAmountCents > 0L) {
                            val boostPct = com.example.finance.BudgetMoney.percentFloor(purchaseCents, topGoal.targetAmountCents).coerceAtLeast(1)
                            Text(
                                text = "Or skip it to boost \"${topGoal.name}\" by +$boostPct% right now.",
                                style = MaterialTheme.typography.labelMedium,
                                color = verdictFg
                            )
                        }
                    }
                }
            }

            // 3 Calm 1-Tap Actions
            Button(
                onClick = {
                    if (!hasValidAmount || estimatingTax) return@Button
                    onLogPurchase(
                        cleanTitle,
                        requireNotNull(purchaseCents),
                        activeBucket?.id ?: "general",
                        activeBucket?.name ?: "General",
                        isTaxDeductible,
                        if (isTaxDeductible) selectedTaxCategory else null
                    )
                },
                enabled = hasValidAmount && !estimatingTax,
                shape = RoundedCornerShape(16.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 52.dp)
                    .testTag("affordability_log_button")
            ) {
                Icon(Icons.AutoMirrored.Rounded.ReceiptLong, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.ca_log_actual_purchase))
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                FilledTonalButton(
                    onClick = {
                        if (!hasValidAmount) return@FilledTonalButton
                        onPauseInShield(
                            cleanTitle,
                            requireNotNull(purchaseCents),
                            activeBucket?.name ?: "Fun & Dopamine"
                        )
                    },
                    enabled = hasValidAmount,
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .testTag("affordability_pause_button")
                ) {
                    Icon(Icons.Rounded.HourglassTop, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_pause_24h), maxLines = 1, softWrap = false)
                }

                if (topGoal != null) {
                    OutlinedButton(
                        onClick = {
                            if (!hasValidAmount || estimatingTax) return@OutlinedButton
                            onSkipAndSave(topGoal, requireNotNull(purchaseCents))
                        },
                        enabled = hasValidAmount && !estimatingTax,
                        shape = RoundedCornerShape(16.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .testTag("affordability_skip_save_button")
                    ) {
                        Icon(Icons.Rounded.Savings, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.ui_skip_save), maxLines = 1, softWrap = false)
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
        }
    }
}
