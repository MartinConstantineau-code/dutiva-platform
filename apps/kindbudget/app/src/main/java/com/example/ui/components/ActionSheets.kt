package com.example.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.rememberSliderState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.Switch
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import com.example.R
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.MoodTag
import com.example.data.TaxCategoryOptions
import com.example.data.TransactionEntryType
import com.example.ui.theme.LocalKindBudgetColors
import java.util.Calendar
import java.util.Locale
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun QuickSpendLogSheet(
    budgets: List<BudgetCategory>,
    prefillAmountCents: Long?,
    onDismiss: () -> Unit,
    onSave: (
        title: String,
        amountCents: Long,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType,
        isPreTaxIncome: Boolean,
        isTaxDeductible: Boolean,
        taxCategory: String?,
        occurredAtMillis: Long,
        accountId: String?
    ) -> Unit,
    spentByBucketId: Map<String, Long> = emptyMap(),
    taxAwareEnabled: Boolean = false,
    taxSetAsideBasisPoints: Long = 2_500L,
    initialEntryType: TransactionEntryType = TransactionEntryType.EXPENSE,
    accounts: List<CashAccount> = emptyList(),
    defaultAccountId: String? = null,
    onSelectAccount: (String?) -> Unit = {}
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    var entryType by rememberSaveable(initialEntryType) { mutableStateOf(initialEntryType) }
    var amountText by rememberSaveable(prefillAmountCents) {
        mutableStateOf(prefillAmountCents?.let { cents ->
            if (cents % 100L == 0L) (cents / 100L).toString() else "%.2f".format(java.util.Locale.US, cents / 100.0)
        } ?: "")
    }
    var titleText by rememberSaveable { mutableStateOf("") }
    var selectedBudgetId by rememberSaveable(budgets) { mutableStateOf(budgets.firstOrNull()?.id) }
    val selectedBudget = budgets.firstOrNull { it.id == selectedBudgetId } ?: budgets.firstOrNull()
    var selectedAccountId by rememberSaveable(accounts, defaultAccountId) {
        mutableStateOf(
            defaultAccountId?.takeIf { id -> accounts.any { it.id == id } }
                ?: accounts.firstOrNull()?.id
        )
    }
    var selectedMood by rememberSaveable { mutableStateOf(MoodTag.PLANNED) }
    var noteText by rememberSaveable { mutableStateOf("") }
    var isPreTaxIncome by rememberSaveable { mutableStateOf(false) }
    var isTaxDeductible by rememberSaveable { mutableStateOf(false) }
    var selectedTaxCategory by rememberSaveable { mutableStateOf(TaxCategoryOptions.presets.first()) }
    var selectedDateOption by rememberSaveable { mutableIntStateOf(0) } // 0 = Today, 1 = Yesterday, 2 = Custom
    var customDateMillis by rememberSaveable { mutableLongStateOf(System.currentTimeMillis()) }
    var showDatePicker by rememberSaveable { mutableStateOf(false) }

    val resolvedDateMillis = remember(selectedDateOption, customDateMillis) {
        when (selectedDateOption) {
            0 -> System.currentTimeMillis()
            1 -> System.currentTimeMillis() - 86_400_000L
            else -> customDateMillis
        }
    }

    val parsedAmount = evaluateAmountExpressionCents(amountText)
    val showMathPreview = isMathExpression(amountText) && parsedAmount != null && parsedAmount > 0L
    val valid = parsedAmount != null && parsedAmount > 0L && titleText.trim().isNotEmpty()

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
        ) {
            Box(modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 10.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = when (entryType) {
                        TransactionEntryType.EXPENSE -> "Quick Money Log"
                        TransactionEntryType.REFUND -> "Log Refund or Credit"
                        TransactionEntryType.INCOME -> "Log Income"
                        TransactionEntryType.TRANSFER -> "Log Transfer"
                    },
                    style = MaterialTheme.typography.headlineSmall,
                    color = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.weight(1f)
                )
                IconButton(onClick = onDismiss, modifier = Modifier.size(44.dp)) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = stringResource(R.string.ui_close),
                        tint = MaterialTheme.colorScheme.onSurface,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }
            }
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 20.dp, vertical = 15.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {


            // 3-Way Cashflow Selector (Expense | Refund | Income)
            PersonalSectionTabs(
                labels = listOf(
                    TransactionEntryType.EXPENSE.label,
                    TransactionEntryType.REFUND.label,
                    TransactionEntryType.INCOME.label
                ),
                tags = listOf("quick_log_type_expense", "quick_log_type_refund", "quick_log_type_income"),
                selectedIndex = when (entryType) {
                    TransactionEntryType.EXPENSE -> 0
                    TransactionEntryType.REFUND -> 1
                    else -> 2
                },
                onSelect = { index ->
                    entryType = when (index) {
                        0 -> TransactionEntryType.EXPENSE
                        1 -> TransactionEntryType.REFUND
                        else -> TransactionEntryType.INCOME
                    }
                }
            )

            // Quick amount chips
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                val presets = if (entryType == TransactionEntryType.INCOME) {
                    listOf(50, 150, 300, 500, 1000)
                } else {
                    listOf(5, 10, 20, 35, 50)
                }
                presets.forEach { preset ->
                    FilterChip(
                        selected = amountText == preset.toString(),
                        onClick = { amountText = preset.toString() },
                        label = { Text("$$preset") }
                    )
                }
            }

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = amountText,
                onValueChange = { amountText = it },
                label = { Text(stringResource(R.string.ui_amount)) },
                placeholder = { Text(if (entryType == TransactionEntryType.INCOME) "250.00" else "12.50 or 45/2") },
                supportingText = if (showMathPreview) {
                    {
                        Text(
                            text = formatExpressionPreview(parsedAmount),
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.primary
                        )
                    }
                } else null,
                singleLine = true,
                textStyle = MaterialTheme.typography.headlineSmall,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 58.dp)
                    .testTag("spend_amount_input")
            )

            // Practical 1-tap bill split & tax/tip helpers
            if (parsedAmount != null && parsedAmount > 0L) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    listOf(
                        "÷2 Split" to scaledAmountCents(parsedAmount, 1L, 2L),
                        "+10%" to scaledAmountCents(parsedAmount, 110L, 100L),
                        "+15% Tip" to scaledAmountCents(parsedAmount, 115L, 100L),
                        "+20%" to scaledAmountCents(parsedAmount, 120L, 100L)
                    ).forEach { (label, result) ->
                        FilterChip(
                            selected = false,
                            onClick = {
                                if (result != null) amountText = amountInputString(result)
                            },
                            label = { Text(label, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
            }

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = titleText,
                onValueChange = { titleText = it.take(80) },
                label = {
                    Text(
                        when (entryType) {
                            TransactionEntryType.EXPENSE -> "What was it?"
                            TransactionEntryType.REFUND -> "What was refunded?"
                            TransactionEntryType.INCOME -> "Income source"
                            TransactionEntryType.TRANSFER -> "Transfer description"
                        }
                    )
                },
                placeholder = {
                    Text(
                        when (entryType) {
                            TransactionEntryType.EXPENSE -> "e.g., Iced matcha, Groceries, Bus pass"
                            TransactionEntryType.REFUND -> "e.g., Amazon return, Split dinner credit"
                            TransactionEntryType.INCOME -> "e.g., Freelance design, Bonus, Sold bike"
                            TransactionEntryType.TRANSFER -> "e.g., Card payment, Savings transfer"
                        }
                    )
                },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("spend_title_input")
            )

            if (entryType != TransactionEntryType.INCOME && budgets.isNotEmpty()) {
                Text(
                    text = if (entryType == TransactionEntryType.REFUND) "Credit back to bucket" else "Bucket",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    budgets.forEach { bucket ->
                        FilterChip(
                            selected = selectedBudget?.id == bucket.id,
                            onClick = { selectedBudgetId = bucket.id },
                            label = { Text(bucket.name) }
                        )
                    }
                }
            }

            if (accounts.isNotEmpty()) {
                Text(
                    text = "Account (auto-updates balance)",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    FilterChip(
                        selected = selectedAccountId == null,
                        onClick = {
                            selectedAccountId = null
                            onSelectAccount(null)
                        },
                        label = { Text(stringResource(R.string.ui_none), maxLines = 1, softWrap = false) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                    accounts.forEach { account ->
                        FilterChip(
                            selected = selectedAccountId == account.id,
                            onClick = {
                                selectedAccountId = account.id
                                onSelectAccount(account.id)
                            },
                            label = {
                                Text(
                                    text = account.name,
                                    maxLines = 1,
                                    softWrap = false,
                                    overflow = TextOverflow.Ellipsis
                                )
                            },
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .testTag("quick_log_account_${account.id}")
                        )
                    }
                }
            }

            if (entryType == TransactionEntryType.EXPENSE) {
                Text(
                    text = "How did this spend feel?",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    MoodTag.entries.forEach { mood ->
                        FilterChip(
                            selected = selectedMood == mood,
                            onClick = { selectedMood = mood },
                            label = { Text(mood.localizedLabel()) }
                        )
                    }
                }

                // Optional tax-review flag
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
                                    text = "Flag for tax review",
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Text(
                                    text = if (isTaxDeductible) {
                                        "Included in your YTD Tax Summary & Tax CSV"
                                    } else {
                                        "Save potentially relevant business, medical, or donation receipts for review."
                                    },
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            Switch(
                                checked = isTaxDeductible,
                                onCheckedChange = { isTaxDeductible = it },
                                modifier = Modifier.testTag("spend_tax_deductible_switch")
                            )
                        }
                        if (isTaxDeductible) {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                TaxCategoryOptions.presets.forEach { cat ->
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

            if (entryType == TransactionEntryType.INCOME) {
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.6f),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "Pre-Tax / Freelance Income?",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            val reserveAmt = if (isPreTaxIncome && parsedAmount != null && parsedAmount > 0L) {
                                com.example.finance.BudgetMoney.reserve(
                                    parsedAmount,
                                    taxSetAsideBasisPoints
                                )
                            } else 0L
                            Text(
                                text = when {
                                    isPreTaxIncome && taxAwareEnabled && reserveAmt > 0L ->
                                        "Auto-reserves ${formatCurrency(reserveAmt)} (${(taxSetAsideBasisPoints / 100).toInt()}%) from Safe-to-Spend for taxes."
                                    isPreTaxIncome && !taxAwareEnabled ->
                                        "Turn on Tax-Aware Mode in Settings to auto-reserve ${(taxSetAsideBasisPoints / 100).toInt()}% for taxes."
                                    else -> "No tax reserve (for example, net pay or a gift)."
                                },
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onPrimaryContainer
                            )
                        }
                        Spacer(Modifier.width(8.dp))
                        Switch(
                            checked = isPreTaxIncome,
                            onCheckedChange = { isPreTaxIncome = it },
                            modifier = Modifier.testTag("income_pre_tax_switch")
                        )
                    }
                }
            }

            // Practical Date Selector (Today, Yesterday, or Pick Date)
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    text = "Date",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    FilterChip(
                        selected = selectedDateOption == 0,
                        onClick = { selectedDateOption = 0 },
                        label = { Text(stringResource(R.string.ui_today), maxLines = 1, softWrap = false) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                    FilterChip(
                        selected = selectedDateOption == 1,
                        onClick = { selectedDateOption = 1 },
                        label = { Text(stringResource(R.string.ui_yesterday), maxLines = 1, softWrap = false) },
                        modifier = Modifier.heightIn(min = 48.dp)
                    )
                    FilterChip(
                        selected = selectedDateOption == 2,
                        onClick = { showDatePicker = true },
                        leadingIcon = {
                            Icon(
                                imageVector = Icons.Rounded.CalendarMonth,
                                contentDescription = null,
                                modifier = Modifier.size(16.dp)
                            )
                        },
                        label = {
                            Text(
                                text = if (selectedDateOption == 2) formatShortDate(customDateMillis) else "Pick Date",
                                maxLines = 1,
                                softWrap = false
                            )
                        },
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("quick_log_pick_date_chip")
                    )
                }
            }

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = noteText,
                onValueChange = { noteText = it.take(200) },
                label = { Text(stringResource(R.string.ui_optional_gentle_note)) },
                placeholder = { Text(stringResource(R.string.ui_anything_helpful_to_remember)) },
                maxLines = 2,
                modifier = Modifier.fillMaxWidth()
            )

            val activeBucket = selectedBudget
            if (entryType == TransactionEntryType.EXPENSE && activeBucket != null && parsedAmount != null && parsedAmount > 0L) {
                val projectedCents = (spentByBucketId[activeBucket.id] ?: 0L) + parsedAmount
                InlineLogBudgetCuePill(
                    bucket = activeBucket,
                    projectedSpentCents = projectedCents
                )
            }



            }
            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
            Box(modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp)) {
            Button(
                onClick = {
                    val amt = parsedAmount ?: return@Button
                    val catId = if (entryType == TransactionEntryType.INCOME) "income" else (selectedBudget?.id ?: "general")
                    val catName = if (entryType == TransactionEntryType.INCOME) "Income" else (selectedBudget?.name ?: "General")
                    onSave(
                        titleText.trim(),
                        amt,
                        catId,
                        catName,
                        if (entryType == TransactionEntryType.EXPENSE) selectedMood else MoodTag.PLANNED,
                        noteText.trim().takeIf { it.isNotEmpty() },
                        entryType,
                        entryType == TransactionEntryType.INCOME && isPreTaxIncome,
                        entryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                        if (entryType == TransactionEntryType.EXPENSE && isTaxDeductible) selectedTaxCategory else null,
                        resolvedDateMillis,
                        selectedAccountId
                    )
                },
                enabled = valid,
                colors = ButtonDefaults.buttonColors(
                    containerColor = LocalKindBudgetColors.current.heroStart,
                    contentColor = LocalKindBudgetColors.current.onHero
                ),
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 54.dp)
                    .testTag("confirm_log_spend_button")
            ) {
                Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = when (entryType) {
                        TransactionEntryType.EXPENSE -> "Log Spend (+15 Sparks)"
                        TransactionEntryType.REFUND -> "Credit Refund (+15 Sparks)"
                        TransactionEntryType.INCOME -> "Log Income (+15 Sparks)"
                        TransactionEntryType.TRANSFER -> "Log Transfer (+15 Sparks)"
                    },
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis
                )
            }
            }
        }
    }

    if (showDatePicker) {
        val datePickerState = rememberDatePickerState(initialSelectedDateMillis = customDateMillis)
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        datePickerState.selectedDateMillis?.let { utcMillis ->
                            customDateMillis = utcPickerMillisToLocalNoon(utcMillis)
                            selectedDateOption = 2
                        }
                        showDatePicker = false
                    }
                ) {
                    Text(stringResource(R.string.ui_set_date))
                }
            },
            dismissButton = {
                TextButton(onClick = { showDatePicker = false }) {
                    Text(stringResource(R.string.ui_cancel))
                }
            }
        ) {
            DatePicker(state = datePickerState)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ImpulsePauseSheet(
    defaultCoolingHours: Long,
    budgets: List<BudgetCategory>,
    onDismiss: () -> Unit,
    onActivatePause: (
        itemName: String,
        estimatedPriceCents: Long,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long
    ) -> Unit
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    val extended = LocalKindBudgetColors.current

    var itemName by remember { mutableStateOf("") }
    var priceText by remember { mutableStateOf("") }
    val coolingHoursSliderState = rememberSliderState(
        value = defaultCoolingHours.coerceIn(1L, 168L).toFloat(),
        trackRange = 1f..168f
    )
    var selectedCategory by remember(budgets) {
        mutableStateOf(budgets.firstOrNull { it.name.contains("Fun", true) }?.name ?: budgets.firstOrNull()?.name ?: "Fun & Dopamine")
    }
    var reasonOne by remember { mutableStateOf("") }
    var reasonTwo by remember { mutableStateOf("") }
    var reasonThree by remember { mutableStateOf("") }

    val coolingHours = coolingHoursSliderState.value.roundToInt().coerceIn(1, 168).toLong()
    val parsedPrice = parseCanadianAmountCents(priceText)
    val reasonsFilled = listOf(reasonOne, reasonTwo, reasonThree).count { it.trim().isNotEmpty() }
    val valid = itemName.trim().isNotEmpty() && parsedPrice != null && parsedPrice > 0L && reasonsFilled == 3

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
                .padding(horizontal = 24.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.HourglassTop,
                    contentDescription = null,
                    tint = extended.shieldLavender,
                    modifier = Modifier.size(26.dp)
                )
                Text(
                    text = "Activate Impulse Shield",
                    style = MaterialTheme.typography.headlineMedium,
                    color = MaterialTheme.colorScheme.onSurface
                )
            }
            Text(
                text = "Pause first, decide later. Listing 3 honest reasons calms the impulse rush and earns +30 Spark Tokens.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = itemName,
                onValueChange = { itemName = it.take(80) },
                label = { Text(stringResource(R.string.ui_what_are_you_tempted_to_buy)) },
                placeholder = { Text(stringResource(R.string.ui_e_g_cozy_mechanical_keyboard)) },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("impulse_item_name_input")
            )

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = priceText,
                onValueChange = { priceText = it },
                label = { Text(stringResource(R.string.ui_estimated_price)) },
                placeholder = { Text(stringResource(R.string.ui_85)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("impulse_price_input")
            )

            // Customizable Cooling Timer
            Surface(
                shape = RoundedCornerShape(18.dp),
                color = extended.shieldLavenderContainer.copy(alpha = 0.7f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "Cooling Timer",
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = extended.onShieldLavenderContainer
                        )
                        Text(
                            text = "${coolingHours} hours",
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = extended.shieldLavender
                        )
                    }
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        listOf(12L, 24L, 48L, 72L).forEach { hrs ->
                            FilterChip(
                                selected = coolingHours == hrs,
                                onClick = { coolingHoursSliderState.value = hrs.toFloat() },
                                label = { Text(if (hrs == 24L) "24h (Default)" else "${hrs}h") }
                            )
                        }
                    }
                    Slider(
                        state = coolingHoursSliderState,
                        onValueChange = { coolingHoursSliderState.value = it }
                    )
                }
            }

            // 1-Tap ADHD Trigger Coaching Chips
            var selectedTrigger by remember { mutableStateOf<String?>(null) }
            val triggerCoaching = mapOf(
                "Bored / Dopamine" to Triple(
                    "Craving a quick novelty boost right now",
                    "Might feel less exciting after a good night's sleep",
                    "Could try a free dopamine hit first and check back later"
                ),
                "Stressed / Tired" to Triple(
                    "Hoping this brings relief after a draining day",
                    "My brain is low on energy to weigh the cost right now",
                    "Worth checking if rest helps before spending"
                ),
                "Sale / FOMO" to Triple(
                    "Feels urgent because of a discount or limited drop",
                    "Sales almost always return if I still want it later",
                    "A 24h pause protects me from artificial urgency"
                ),
                "Hyperfixation" to Triple(
                    "Excited about a brand new hobby or interest",
                    "Want to see if this spark lasts past the cooling timer",
                    "Can start small or borrow before committing money"
                )
            )

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = "What sparked this urge? (Optional 1-tap helper)",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    triggerCoaching.forEach { (label, prompts) ->
                        FilterChip(
                            selected = selectedTrigger == label,
                            onClick = {
                                selectedTrigger = label
                                if (reasonOne.isBlank()) reasonOne = prompts.first
                                if (reasonTwo.isBlank()) reasonTwo = prompts.second
                                if (reasonThree.isBlank()) reasonThree = prompts.third
                            },
                            label = { Text(label, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                if (selectedTrigger != null) {
                    Text(
                        text = "Noticing the trigger ($selectedTrigger) already breaks autopilot. Tweak any line below to make it yours!",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.primary
                    )
                }
            }

            // Three Reasons Prompt
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "List 3 Reasons You Want It",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    if (reasonsFilled == 3) {
                        Icon(
                            imageVector = Icons.Rounded.CheckCircle,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(16.dp)
                        )
                    }
                    Text(
                        text = "$reasonsFilled/3 filled",
                        style = MaterialTheme.typography.labelMedium,
                        color = if (reasonsFilled == 3) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = reasonOne,
                onValueChange = { reasonOne = it.take(160) },
                label = { Text(stringResource(R.string.ui_reason_1)) },
                placeholder = { Text(stringResource(R.string.ui_what_problem_joy_does_it_solve)) },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("impulse_reason_1_input")
            )
            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = reasonTwo,
                onValueChange = { reasonTwo = it.take(160) },
                label = { Text(stringResource(R.string.ui_reason_2)) },
                placeholder = { Text(stringResource(R.string.ui_how_often_will_i_realistically_use_it)) },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("impulse_reason_2_input")
            )
            OutlinedTextField(
                shape = RoundedCornerShape(14.dp),
                value = reasonThree,
                onValueChange = { reasonThree = it.take(160) },
                label = { Text(stringResource(R.string.ui_reason_3)) },
                placeholder = { Text("Will Future Me still feel excited after ${coolingHours}h?") },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("impulse_reason_3_input")
            )

            if (budgets.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    budgets.forEach { b ->
                        FilterChip(
                            selected = selectedCategory == b.name,
                            onClick = { selectedCategory = b.name },
                            label = { Text(b.name) }
                        )
                    }
                }
            }

            Button(
                onClick = {
                    val price = parsedPrice ?: return@Button
                    onActivatePause(
                        itemName.trim(),
                        price,
                        selectedCategory,
                        reasonOne.trim(),
                        reasonTwo.trim(),
                        reasonThree.trim(),
                        coolingHours
                    )
                },
                enabled = valid,
                colors = ButtonDefaults.buttonColors(
                    containerColor = LocalKindBudgetColors.current.heroStart,
                    contentColor = LocalKindBudgetColors.current.onHero
                ),
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 54.dp)
                    .testTag("activate_impulse_shield_button")
            ) {
                Icon(Icons.Rounded.HourglassTop, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "Start ${coolingHours}h Timer (+30 Sparks)",
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Spacer(modifier = Modifier.height(16.dp))
        }
    }
}
