package com.example.ui.screens

import android.content.ClipData
import com.example.ui.components.amountInputString
import com.example.ui.components.parseCanadianAmountCents
import com.example.ui.components.suggestedRolloverCents
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.AutoFixHigh
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Wallet
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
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
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckBox
import androidx.compose.material.icons.rounded.CheckBoxOutlineBlank
import androidx.compose.material.icons.rounded.Checklist
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Receipt
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import com.example.ui.AiTextState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.example.R
import com.example.ui.components.PersonalSectionTabs
import com.example.ui.components.WorkflowSheetDialog
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.BudgetCategory
import com.example.data.CsvExportUtils
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.TaxCategoryOptions
import com.example.data.TransactionEntryType
import com.example.ui.KindBudgetUiState
import com.example.ui.UndoRecord
import com.example.ui.components.BucketCushionCueStrip
import com.example.ui.components.BudgetLimitTier
import com.example.ui.components.CalmBudgetCushionBar
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.MoveBucketMoneyDialog
import kotlinx.coroutines.launch
import com.example.ui.components.SectionHeader
import com.example.ui.components.SubtleBreathingCueDot
import com.example.ui.components.UndoRedoQuickStrip
import com.example.ui.components.evaluateAmountExpressionCents
import com.example.ui.components.evaluateBudgetLimitCue
import com.example.ui.components.formatCurrency
import com.example.ui.components.formatExpressionPreview
import com.example.ui.components.formatShortDate
import com.example.ui.components.iconForKey
import com.example.ui.components.isMathExpression
import com.example.ui.components.shameFreeBudgetStatus
import com.example.ui.components.utcPickerMillisToLocalNoon
import com.example.ui.components.localizedLabel
import com.example.ui.theme.LocalKindBudgetColors
import com.example.ui.theme.LocalKindBudgetTextScale
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

private enum class LogSortMode { NEWEST, HIGHEST, LOWEST }

private enum class LogTypeFilter { ALL, EXPENSES, REFUNDS, INCOME, TRANSFERS, TAX_ONLY }

@Composable
private fun LogSortMode.localizedLabel(): String = when (this) {
    LogSortMode.NEWEST -> stringResource(R.string.ui_sort_newest)
    LogSortMode.HIGHEST -> stringResource(R.string.ui_sort_highest)
    LogSortMode.LOWEST -> stringResource(R.string.ui_sort_lowest)
}

@Composable
private fun LogTypeFilter.localizedLabel(): String = when (this) {
    LogTypeFilter.ALL -> stringResource(R.string.ui_filter_all)
    LogTypeFilter.EXPENSES -> stringResource(R.string.ui_filter_expenses)
    LogTypeFilter.REFUNDS -> stringResource(R.string.ui_filter_refunds)
    LogTypeFilter.INCOME -> stringResource(R.string.ui_filter_income)
    LogTypeFilter.TRANSFERS -> stringResource(R.string.ui_filter_transfers)
    LogTypeFilter.TAX_ONLY -> stringResource(R.string.ui_filter_tax_review)
}

@Composable
fun SpendBudgetScreen(
    state: KindBudgetUiState.Ready,
    onLoadStarterBuckets: () -> Unit,
    onAddBucket: (name: String, iconKey: String, colorKey: String, limitCents: Long) -> Unit,
    onUpdateBucketLimit: (budgetId: String, newLimitCents: Long) -> Unit,
    onTransferBetweenBuckets: (fromBucket: BudgetCategory, toBucket: BudgetCategory, amountCents: Long) -> Unit,
    onDeleteBucket: (budgetId: String) -> Unit,
    onOpenLogSpend: () -> Unit,
    onOpenVoiceDump: (autoStartMic: Boolean) -> Unit,
    onOpenSmartDrop: () -> Unit,
    onOpenCalmSettings: () -> Unit,
    onUpdateTransaction: (
        txId: String,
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
        occurredAtMillis: Long
    ) -> Unit,
    onDeleteTransaction: (transactionId: String) -> Unit,
    onShowMessage: (String) -> Unit,
    modifier: Modifier = Modifier,
    onSweepToSavings: (SavingsGoal, Long) -> Unit = { _, _ -> },
    onRolloverToBucket: (BudgetCategory, Long) -> Unit = { _, _ -> },
    undoStack: List<UndoRecord> = emptyList(),
    redoStack: List<UndoRecord> = emptyList(),
    isApplyingUndoRedo: Boolean = false,
    onUndo: () -> Unit = {},
    onRedo: () -> Unit = {},
    onOpenActionHistory: () -> Unit = {},
    onDuplicateTransaction: (SpendTransaction) -> Unit = {},
    onLogRefundForTransaction: (SpendTransaction) -> Unit = {},
    onBulkDeleteTransactions: (List<SpendTransaction>) -> Unit = {},
    onBulkMoveTransactions: (List<SpendTransaction>, BudgetCategory) -> Unit = { _, _ -> },
    onBulkToggleTaxDeductible: (List<SpendTransaction>, Boolean, String?) -> Unit = { _, _, _ -> },
    onOpenInstantText: () -> Unit = {},
    weeklyStoryState: AiTextState = AiTextState.Idle,
    onGenerateWeeklyStory: () -> Unit = {},
    onOpenForecast: (() -> Unit)? = null,
    openLogRequest: Int = 0,
    openBucketRequest: Int = 0,
    openInsightsRequest: Int = 0
) {
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val clipboardScope = rememberCoroutineScope()
    val uiLocale = LocalLocale.current.platformLocale
    // 0 = Log, 1 = Budgets, 2 = Insights
    var selectedSegment by rememberSaveable { mutableIntStateOf(0) }
    var previousLogRequest by rememberSaveable { mutableIntStateOf(0) }
    var previousBucketRequest by rememberSaveable { mutableIntStateOf(0) }
    var previousInsightsRequest by rememberSaveable { mutableIntStateOf(0) }
    LaunchedEffect(openLogRequest, openBucketRequest, openInsightsRequest) {
        if (openBucketRequest != previousBucketRequest) selectedSegment = 1
        if (openInsightsRequest != previousInsightsRequest) selectedSegment = 2
        if (openLogRequest != previousLogRequest) selectedSegment = 0
        previousLogRequest = openLogRequest
        previousBucketRequest = openBucketRequest
        previousInsightsRequest = openInsightsRequest
    }
    var selectedMonthOffset by rememberSaveable { mutableIntStateOf(0) } // 0 = current month, -1 = last month, etc.
    var searchQuery by remember { mutableStateOf("") }
    var showFilters by remember { mutableStateOf(false) }
    var selectedBucketFilter by remember { mutableStateOf<String?>(null) }
    var selectedMoodFilter by remember { mutableStateOf<MoodTag?>(null) }
    var selectedTypeFilter by remember { mutableStateOf(LogTypeFilter.ALL) }
    var sortMode by remember { mutableStateOf(LogSortMode.NEWEST) }
    var selectionMode by remember { mutableStateOf(false) }
    var selectedTxIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var showBulkMoveDialog by remember { mutableStateOf(false) }
    var showAddBucketDialog by remember { mutableStateOf(false) }
    var editingBucket by remember { mutableStateOf<BudgetCategory?>(null) }
    var editingTransaction by remember { mutableStateOf<SpendTransaction?>(null) }
    var moveMoneyTarget by remember { mutableStateOf<Pair<BudgetCategory?, Long?>?>(null) }
    var showExportDialog by remember { mutableStateOf(false) }
    var showSweepDialog by remember { mutableStateOf(false) }
    var showRolloverDialog by remember { mutableStateOf(false) }

    // Month window range for browsing current or previous months
    val (selectedMonthLabel, selectedMonthShortLabel, monthStartMs, monthEndMs) = remember(selectedMonthOffset) {
        val cal = Calendar.getInstance().apply {
            set(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.MONTH, selectedMonthOffset)
        }
        val label = SimpleDateFormat("MMMM yyyy", uiLocale).format(cal.time)
        val shortLabel = SimpleDateFormat("MMM yyyy", uiLocale).format(cal.time)
        val start = cal.timeInMillis
        cal.add(Calendar.MONTH, 1)
        val end = cal.timeInMillis
        MonthWindowInfo(label, shortLabel, start, end)
    }

    val monthTransactions = remember(state.transactions, monthStartMs, monthEndMs) {
        state.transactions.filter { it.occurredAtMillis in monthStartMs until monthEndMs }
    }
    val monthTotalSpent = remember(monthTransactions) {
        val expenses = monthTransactions
            .filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }
            .sumOf { it.amountCents }
        val refunds = monthTransactions
            .filter { it.parsedEntryType() == TransactionEntryType.REFUND }
            .sumOf { it.amountCents }
        (expenses - refunds).coerceAtLeast(0L)
    }
    val monthCredits = remember(monthTransactions) {
        monthTransactions
            .filter {
                val type = it.parsedEntryType()
                type == TransactionEntryType.INCOME || type == TransactionEntryType.REFUND
            }
            .sumOf { it.amountCents }
    }

    val spentByBucketIdForMonth = remember(state.budgets, monthTransactions, selectedMonthOffset, state.thisMonthTransactions) {
        state.budgets.associate { bucket ->
            val spent = if (selectedMonthOffset == 0) {
                state.spentForCategoryCents(bucket) ?: 0L
            } else {
                val matching = monthTransactions.filter {
                    it.categoryId == bucket.id || it.categoryName.equals(bucket.name, ignoreCase = true)
                }
                val exp = matching.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents }
                val ref = matching.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
                (exp - ref).coerceAtLeast(0L)
            }
            bucket.id to spent
        }
    }

    var pendingCsvContent by remember { mutableStateOf<String?>(null) }
    val createCsvLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/csv")
    ) { uri ->
        val content = pendingCsvContent
        pendingCsvContent = null
        if (uri != null && content != null) {
            val ok = CsvExportUtils.writeCsvToUri(context, uri, content)
            onShowMessage(
                if (ok) "Saved KindBudget CSV export!" else "Couldn't write the CSV file."
            )
        }
    }

    val bucketFilterNames = remember(state.budgets, state.transactions) {
        val names = linkedSetOf<String>()
        state.budgets.forEach { names.add(it.name) }
        state.transactions.forEach { tx ->
            if (tx.categoryName.isNotBlank() && names.none { it.equals(tx.categoryName, ignoreCase = true) }) {
                names.add(tx.categoryName)
            }
        }
        names.toList()
    }

    val filteredTransactions = remember(
        monthTransactions,
        searchQuery,
        selectedBucketFilter,
        selectedMoodFilter,
        selectedTypeFilter,
        sortMode
    ) {
        val q = searchQuery.trim().lowercase()
        val matched = monthTransactions.filter { tx ->
            val matchesMood = selectedMoodFilter == null || tx.parsedMoodTag() == selectedMoodFilter
            val matchesBucket = selectedBucketFilter == null ||
                tx.categoryName.equals(selectedBucketFilter, ignoreCase = true)
            val matchesType = when (selectedTypeFilter) {
                LogTypeFilter.ALL -> true
                LogTypeFilter.EXPENSES -> tx.parsedEntryType() == TransactionEntryType.EXPENSE
                LogTypeFilter.REFUNDS -> tx.parsedEntryType() == TransactionEntryType.REFUND
                LogTypeFilter.INCOME -> tx.parsedEntryType() == TransactionEntryType.INCOME
                LogTypeFilter.TRANSFERS -> tx.parsedEntryType() == TransactionEntryType.TRANSFER
                LogTypeFilter.TAX_ONLY -> tx.isTaxDeductible
            }
            val matchesQuery = q.isEmpty() ||
                tx.title.lowercase().contains(q) ||
                tx.categoryName.lowercase().contains(q) ||
                (tx.taxCategory?.lowercase()?.contains(q) == true) ||
                (tx.note?.lowercase()?.contains(q) == true)
            matchesMood && matchesBucket && matchesType && matchesQuery
        }
        when (sortMode) {
            LogSortMode.NEWEST -> matched.sortedByDescending { it.occurredAtMillis }
            LogSortMode.HIGHEST -> matched.sortedByDescending { it.amountCents }
            LogSortMode.LOWEST -> matched.sortedBy { it.amountCents }
        }
    }
    val selectedTransactions = remember(filteredTransactions, selectedTxIds) {
        filteredTransactions.filter { it.id in selectedTxIds }
    }
    val activeFilterCount = (if (selectedBucketFilter != null) 1 else 0) +
        (if (selectedMoodFilter != null) 1 else 0) +
        (if (selectedTypeFilter != LogTypeFilter.ALL) 1 else 0) +
        (if (sortMode != LogSortMode.NEWEST) 1 else 0)
    val hasActiveFilters = searchQuery.isNotBlank() || activeFilterCount > 0

    val bucketIconLookup = remember(state.budgets, uiLocale) {
        state.budgets.associate { it.name.lowercase(uiLocale) to it.iconKey }
    }

    val todayLabel = stringResource(R.string.ui_today)
    val yesterdayLabel = stringResource(R.string.ui_yesterday)
    val groupedByDay = remember(filteredTransactions, sortMode, uiLocale, todayLabel, yesterdayLabel) {
        if (sortMode != LogSortMode.NEWEST) {
            emptyList()
        } else {
            val todayCal = Calendar.getInstance()
            val yesterdayCal = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, -1) }
            val dateFmt = SimpleDateFormat("EEE, MMM d", uiLocale)
            val keyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)

            filteredTransactions
                .groupBy { tx -> keyFmt.format(java.util.Date(tx.occurredAtMillis)) }
                .entries
                .map { (dayKey, txs) ->
                    val sampleCal = Calendar.getInstance().apply { timeInMillis = txs.first().occurredAtMillis }
                    val label = when {
                        sampleCal.get(Calendar.YEAR) == todayCal.get(Calendar.YEAR) &&
                            sampleCal.get(Calendar.DAY_OF_YEAR) == todayCal.get(Calendar.DAY_OF_YEAR) -> todayLabel
                        sampleCal.get(Calendar.YEAR) == yesterdayCal.get(Calendar.YEAR) &&
                            sampleCal.get(Calendar.DAY_OF_YEAR) == yesterdayCal.get(Calendar.DAY_OF_YEAR) -> yesterdayLabel
                        else -> dateFmt.format(sampleCal.time)
                    }
                    val netDaySpent = (
                        txs.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents } -
                            txs.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
                        ).coerceAtLeast(0L)
                    DayTransactionGroup(dayKey = dayKey, label = label, netSpentCents = netDaySpent, items = txs)
                }
        }
    }

    Box(modifier = modifier.fillMaxSize()) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .align(Alignment.TopCenter),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 140.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Clean Editorial Header: Month Switcher + Quiet Export Action
            item {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("month_switcher_bar"),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.weight(1f)
                    ) {
                        IconButton(
                            onClick = { selectedMonthOffset -= 1 },
                            modifier = Modifier.testTag("month_prev_button")
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowLeft,
                                contentDescription = "Previous month",
                                tint = MaterialTheme.colorScheme.onSurface
                            )
                        }
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            modifier = Modifier.weight(1f)
                        ) {
                            Text(
                                text = selectedMonthLabel,
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onBackground,
                                softWrap = true
                            )
                            if (selectedMonthOffset < 0) {
                                Text(
                                    text = stringResource(R.string.personal_current_month),
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(10.dp))
                                        .clickable { selectedMonthOffset = 0 }
                                        .padding(horizontal = 8.dp, vertical = 2.dp)
                                )
                            }
                        }
                        IconButton(
                            onClick = { if (selectedMonthOffset < 0) selectedMonthOffset += 1 },
                            enabled = selectedMonthOffset < 0,
                            modifier = Modifier.testTag("month_next_button")
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                contentDescription = "Next month",
                                tint = if (selectedMonthOffset < 0) {
                                    MaterialTheme.colorScheme.onSurface
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.35f)
                                }
                            )
                        }
                    }
                    IconButton(
                        onClick = { showExportDialog = true },
                        modifier = Modifier.testTag("spend_export_csv_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Download,
                            contentDescription = stringResource(R.string.personal_export_csv),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
            }

            // Practical Undo / Redo strip (appears automatically whenever reversible actions exist)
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

            // Sleek 3-Segment Switcher unifying Log · Budgets · Insights
            item {
                PersonalSectionTabs(
                    labels = listOf(
                        stringResource(R.string.personal_tab_log),
                        stringResource(R.string.personal_tab_budgets),
                        stringResource(R.string.personal_tab_insights)
                    ),
                    tags = listOf(
                        "segment_spend_log",
                        "segment_spend_buckets",
                        "segment_spend_insights"
                    ),
                    selectedIndex = selectedSegment,
                    onSelect = { selectedSegment = it }
                )
            }

            when (selectedSegment) {
                0 -> {
                    // Unified Monthly Pulse + Zero-Truncation Quick Capture Dock
                    item {
                        ActivityMonthlyPulseCard(
                            monthLabel = selectedMonthLabel,
                            monthSpentCents = monthTotalSpent,
                            entryCount = monthTransactions.size,
                            monthCreditsCents = monthCredits,
                            monthlyBudgetCents = if (selectedMonthOffset == 0) state.totalMonthlyBudgetCents else null,
                            lowStimMode = state.profile.lowStimMode,
                            onOpenLogSpend = onOpenLogSpend,
                            onOpenVoiceDump = { onOpenVoiceDump(true) },
                            onOpenInstantText = onOpenInstantText,
                            onOpenSmartDrop = onOpenSmartDrop
                        )
                    }

                    // Full-Width Pill Search Bar + Clean Utility Strip (Zero "Sea..." truncation!)
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            OutlinedTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                placeholder = {
                                    Text(
                                        text = stringResource(R.string.ui_search_transactions),
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                },
                                leadingIcon = {
                                    Icon(
                                        imageVector = Icons.Rounded.Search,
                                        contentDescription = null,
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                },
                                trailingIcon = {
                                    if (searchQuery.isNotEmpty()) {
                                        IconButton(onClick = { searchQuery = "" }) {
                                            Icon(
                                                imageVector = Icons.Rounded.Close,
                                                contentDescription = "Clear search"
                                            )
                                        }
                                    }
                                },
                                singleLine = true,
                                shape = RoundedCornerShape(16.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 48.dp)
                                    .testTag("spend_search_input")
                            )

                            Column(
                                modifier = Modifier.fillMaxWidth(),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                val countLabel = pluralStringResource(R.plurals.ui_transaction_entries, filteredTransactions.size, filteredTransactions.size)
                                Text(
                                    text = countLabel,
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    softWrap = false,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)
                                ) {
                                    FilterChip(
                                        selected = showFilters || activeFilterCount > 0,
                                        onClick = { showFilters = !showFilters },
                                        label = {
                                            Text(
                                                text = if (activeFilterCount > 0) stringResource(R.string.ui_filter_count, activeFilterCount) else stringResource(R.string.ui_filter),
                                                maxLines = 1,
                                                softWrap = false
                                            )
                                        },
                                        leadingIcon = {
                                            Icon(
                                                imageVector = Icons.Rounded.Tune,
                                                contentDescription = null,
                                                modifier = Modifier.size(16.dp)
                                            )
                                        },
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("toggle_spend_filters_chip")
                                    )
                                    if (filteredTransactions.isNotEmpty()) {
                                        FilterChip(
                                            selected = selectionMode,
                                            onClick = {
                                                selectionMode = !selectionMode
                                                if (!selectionMode) selectedTxIds = emptySet()
                                            },
                                            label = {
                                                Text(
                                                    text = stringResource(if (selectionMode) R.string.ui_done else R.string.ui_select),
                                                    maxLines = 1,
                                                    softWrap = false
                                                )
                                            },
                                            leadingIcon = {
                                                Icon(
                                                    imageVector = Icons.Rounded.Checklist,
                                                    contentDescription = null,
                                                    modifier = Modifier.size(16.dp)
                                                )
                                            },
                                            modifier = Modifier
                                                .heightIn(min = 48.dp)
                                                .testTag("toggle_bulk_select_chip")
                                        )
                                    }
                                }
                            }

                            // Active Filter Quick-Dismiss Strip (helpful when jumping from Insights donut)
                            if (activeFilterCount > 0 && !showFilters) {
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    selectedBucketFilter?.let { bucketName ->
                                        item {
                                            FilterChip(
                                                selected = true,
                                                onClick = { selectedBucketFilter = null },
                                                label = { Text(bucketName, maxLines = 1, softWrap = false) },
                                                trailingIcon = {
                                                    Icon(Icons.Rounded.Close, contentDescription = "Clear category filter", modifier = Modifier.size(15.dp))
                                                },
                                                modifier = Modifier.heightIn(min = 48.dp)
                                            )
                                        }
                                    }
                                    if (selectedTypeFilter != LogTypeFilter.ALL) {
                                        item {
                                            FilterChip(
                                                selected = true,
                                                onClick = { selectedTypeFilter = LogTypeFilter.ALL },
                                                label = { Text(selectedTypeFilter.localizedLabel(), maxLines = 1, softWrap = false) },
                                                trailingIcon = {
                                                    Icon(Icons.Rounded.Close, contentDescription = "Clear type filter", modifier = Modifier.size(15.dp))
                                                },
                                                modifier = Modifier.heightIn(min = 48.dp)
                                            )
                                        }
                                    }
                                    selectedMoodFilter?.let { mood ->
                                        item {
                                            FilterChip(
                                                selected = true,
                                                onClick = { selectedMoodFilter = null },
                                                label = { Text(mood.localizedLabel(), maxLines = 1, softWrap = false) },
                                                trailingIcon = {
                                                    Icon(Icons.Rounded.Close, contentDescription = "Clear mood filter", modifier = Modifier.size(15.dp))
                                                },
                                                modifier = Modifier.heightIn(min = 48.dp)
                                            )
                                        }
                                    }
                                }
                            }

                            // Bulk multi-select action toolbar (all actions backed by 1-tap Undo!)
                            AnimatedVisibility(visible = selectionMode) {
                                Surface(
                                    shape = RoundedCornerShape(18.dp),
                                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f),
                                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.28f)),
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .testTag("bulk_action_toolbar")
                                ) {
                                    Column(
                                        modifier = Modifier.padding(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween
                                        ) {
                                            Text(
                                                text = stringResource(R.string.ui_selection_count, selectedTransactions.size, filteredTransactions.size),
                                                style = MaterialTheme.typography.titleSmall,
                                                fontWeight = FontWeight.Bold,
                                                color = MaterialTheme.colorScheme.onPrimaryContainer
                                            )
                                            TextButton(
                                                onClick = {
                                                    selectedTxIds = if (selectedTxIds.size == filteredTransactions.size) {
                                                        emptySet()
                                                    } else {
                                                        filteredTransactions.map { it.id }.toSet()
                                                    }
                                                },
                                                modifier = Modifier.heightIn(min = 48.dp)
                                            ) {
                                                Text(
                                                    text = stringResource(if (selectedTxIds.size == filteredTransactions.size) R.string.ui_clear_selection else R.string.ui_select_all),
                                                    maxLines = 1,
                                                    softWrap = false
                                                )
                                            }
                                        }
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                                        ) {
                                            if (state.budgets.isNotEmpty()) {
                                                OutlinedButton(
                                                    onClick = { showBulkMoveDialog = true },
                                                    enabled = selectedTransactions.isNotEmpty(),
                                                    shape = RoundedCornerShape(12.dp),
                                                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
                                                    modifier = Modifier
                                                        .weight(1f)
                                                        .heightIn(min = 48.dp)
                                                        .testTag("bulk_move_button")
                                                ) {
                                                    Icon(Icons.Rounded.SwapHoriz, contentDescription = null, modifier = Modifier.size(16.dp))
                                                    Spacer(Modifier.width(4.dp))
                                                    Text(stringResource(R.string.ui_move), maxLines = 1, softWrap = false)
                                                }
                                            }
                                            OutlinedButton(
                                                onClick = {
                                                    val allAlreadyTax = selectedTransactions
                                                        .filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }
                                                        .all { it.isTaxDeductible }
                                                    onBulkToggleTaxDeductible(
                                                        selectedTransactions,
                                                        !allAlreadyTax,
                                                        TaxCategoryOptions.presets.first()
                                                    )
                                                    selectionMode = false
                                                    selectedTxIds = emptySet()
                                                },
                                                enabled = selectedTransactions.any { it.parsedEntryType() == TransactionEntryType.EXPENSE },
                                                shape = RoundedCornerShape(12.dp),
                                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .heightIn(min = 48.dp)
                                                    .testTag("bulk_tax_button")
                                            ) {
                                                Icon(Icons.Rounded.Receipt, contentDescription = null, modifier = Modifier.size(16.dp))
                                                Spacer(Modifier.width(4.dp))
                                                Text(stringResource(R.string.ui_tax), maxLines = 1, softWrap = false)
                                            }
                                            FilledTonalButton(
                                                onClick = {
                                                    onBulkDeleteTransactions(selectedTransactions)
                                                    selectionMode = false
                                                    selectedTxIds = emptySet()
                                                },
                                                enabled = selectedTransactions.isNotEmpty(),
                                                shape = RoundedCornerShape(12.dp),
                                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .heightIn(min = 48.dp)
                                                    .testTag("bulk_delete_button")
                                            ) {
                                                Icon(Icons.Rounded.DeleteOutline, contentDescription = null, modifier = Modifier.size(16.dp))
                                                Spacer(Modifier.width(4.dp))
                                                Text(stringResource(R.string.ui_delete), maxLines = 1, softWrap = false)
                                            }
                                        }
                                    }
                                }
                            }

                            AnimatedVisibility(visible = showFilters) {
                                Surface(
                                    shape = RoundedCornerShape(20.dp),
                                    color = MaterialTheme.colorScheme.surface,
                                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Column(
                                        modifier = Modifier.padding(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            items(LogTypeFilter.entries) { filter ->
                                                FilterChip(
                                                    selected = selectedTypeFilter == filter,
                                                    onClick = { selectedTypeFilter = filter },
                                                    label = { Text(filter.localizedLabel(), maxLines = 1, softWrap = false) },
                                                    modifier = Modifier.heightIn(min = 48.dp)
                                                )
                                            }
                                        }
                                        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            items(LogSortMode.entries) { mode ->
                                                FilterChip(
                                                    selected = sortMode == mode,
                                                    onClick = { sortMode = mode },
                                                    label = { Text(stringResource(R.string.ui_sort_format, mode.localizedLabel()), maxLines = 1, softWrap = false) },
                                                    modifier = Modifier.heightIn(min = 48.dp)
                                                )
                                            }
                                        }
                                        if (bucketFilterNames.isNotEmpty()) {
                                            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                                item {
                                                    FilterChip(
                                                        selected = selectedBucketFilter == null,
                                                        onClick = { selectedBucketFilter = null },
                                                        label = { Text(stringResource(R.string.ui_all_buckets), maxLines = 1, softWrap = false) },
                                                        modifier = Modifier
                                                            .heightIn(min = 48.dp)
                                                            .testTag("bucket_filter_all")
                                                    )
                                                }
                                                items(bucketFilterNames) { bucketName ->
                                                    val isSelected = selectedBucketFilter.equals(bucketName, ignoreCase = true)
                                                    FilterChip(
                                                        selected = isSelected,
                                                        onClick = {
                                                            selectedBucketFilter = if (isSelected) null else bucketName
                                                        },
                                                        label = {
                                                            Text(
                                                                text = bucketName,
                                                                maxLines = 1,
                                                                softWrap = false,
                                                                overflow = TextOverflow.Ellipsis
                                                            )
                                                        },
                                                        modifier = Modifier.heightIn(min = 48.dp)
                                                    )
                                                }
                                            }
                                        }
                                        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            item {
                                                FilterChip(
                                                    selected = selectedMoodFilter == null,
                                                    onClick = { selectedMoodFilter = null },
                                                    label = { Text(stringResource(R.string.ui_all_moods), maxLines = 1, softWrap = false) },
                                                    modifier = Modifier.heightIn(min = 48.dp)
                                                )
                                            }
                                            items(MoodTag.entries) { mood ->
                                                FilterChip(
                                                    selected = selectedMoodFilter == mood,
                                                    onClick = {
                                                        selectedMoodFilter = if (selectedMoodFilter == mood) null else mood
                                                    },
                                                    label = { Text(mood.localizedLabel(), maxLines = 1, softWrap = false) },
                                                    modifier = Modifier.heightIn(min = 48.dp)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if (filteredTransactions.isEmpty()) {
                        item {
                            if (hasActiveFilters) {
                                EmptyCalmCard(
                                    icon = Icons.Rounded.Search,
                                    title = "No matching entries",
                                    message = "Nothing matched that search or filter yet — clear filters to view your full log.",
                                    action = {
                                        OutlinedButton(
                                            onClick = {
                                                searchQuery = ""
                                                selectedBucketFilter = null
                                                selectedMoodFilter = null
                                                selectedTypeFilter = LogTypeFilter.ALL
                                                sortMode = LogSortMode.NEWEST
                                            },
                                            shape = RoundedCornerShape(16.dp),
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        ) {
                                            Text(stringResource(R.string.ui_clear_filters), maxLines = 1, softWrap = false)
                                        }
                                    }
                                )
                            } else {
                                EmptyCalmCard(
                                    icon = Icons.AutoMirrored.Rounded.ReceiptLong,
                                    title = "No spending logged here yet",
                                    message = "Log an expense, paycheck, or receipt to see your timeline and category breakdown come to life.",
                                    action = {
                                        FilledTonalButton(
                                            onClick = onOpenLogSpend,
                                            shape = RoundedCornerShape(16.dp),
                                            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                                            modifier = Modifier
                                                .heightIn(min = 48.dp)
                                                .testTag("empty_log_voice_dump_button")
                                        ) {
                                            Icon(
                                                imageVector = Icons.Rounded.Add,
                                                contentDescription = null,
                                                modifier = Modifier.size(18.dp)
                                            )
                                            Spacer(modifier = Modifier.width(8.dp))
                                            Text(stringResource(R.string.ui_log_expense), maxLines = 1, softWrap = false)
                                        }
                                    }
                                )
                            }
                        }
                    } else if (sortMode == LogSortMode.NEWEST) {
                        items(groupedByDay, key = { it.dayKey }) { group ->
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 4.dp),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        text = group.label,
                                        style = MaterialTheme.typography.labelLarge,
                                        fontWeight = FontWeight.SemiBold,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    if (group.netSpentCents > 0L) {
                                        Text(
                                            text = formatCurrency(group.netSpentCents),
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                    }
                                }
                                Surface(
                                    shape = RoundedCornerShape(20.dp),
                                    color = MaterialTheme.colorScheme.surface,
                                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Column {
                                        group.items.forEachIndexed { idx, tx ->
                                            val isSelected = tx.id in selectedTxIds
                                            SpendTransactionCard(
                                                tx = tx,
                                                iconKey = bucketIconLookup[tx.categoryName.lowercase(uiLocale)],
                                                selectionMode = selectionMode,
                                                isSelected = isSelected,
                                                inGroupedSurface = true,
                                                onToggleSelect = {
                                                    selectedTxIds = if (isSelected) selectedTxIds - tx.id else selectedTxIds + tx.id
                                                },
                                                onEdit = { editingTransaction = tx },
                                                onDuplicate = { onDuplicateTransaction(tx) },
                                                onLogRefund = { onLogRefundForTransaction(tx) },
                                                onDelete = { onDeleteTransaction(tx.id) }
                                            )
                                            if (idx < group.items.lastIndex) {
                                                HorizontalDivider(
                                                    modifier = Modifier.padding(horizontal = 16.dp),
                                                    color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        items(filteredTransactions, key = { it.id }) { tx ->
                            val isSelected = tx.id in selectedTxIds
                            SpendTransactionCard(
                                tx = tx,
                                iconKey = bucketIconLookup[tx.categoryName.lowercase(uiLocale)],
                                selectionMode = selectionMode,
                                isSelected = isSelected,
                                inGroupedSurface = false,
                                onToggleSelect = {
                                    selectedTxIds = if (isSelected) selectedTxIds - tx.id else selectedTxIds + tx.id
                                },
                                onEdit = { editingTransaction = tx },
                                onDuplicate = { onDuplicateTransaction(tx) },
                                onLogRefund = { onLogRefundForTransaction(tx) },
                                onDelete = { onDeleteTransaction(tx.id) }
                            )
                        }
                    }
                }

                1 -> {
                    // Budgets Segment: Flexible Categories & Cushion Overview
                    if (selectedMonthOffset == 0 && state.budgetLimitCues.isNotEmpty()) {
                        item {
                            BucketCushionCueStrip(
                                cues = state.budgetLimitCues,
                                lowStimMode = state.profile.lowStimMode,
                                gentleRemindersEnabled = state.profile.gentleRemindersEnabled,
                                canMoveRoom = state.budgets.size >= 2,
                                onMoveRoom = {
                                    val top = state.budgetLimitCues.first()
                                    val needed = (top.spentCents - top.limitCents).takeIf { it > 0L }
                                    moveMoneyTarget = top.bucket to needed
                                },
                                onOpenCalmSettings = onOpenCalmSettings
                            )
                        }
                    }

                    item {
                        SectionHeader(
                            title = stringResource(R.string.personal_buckets),
                            subtitle = if (selectedMonthOffset == 0) {
                                "Flexible envelopes · tap a bucket to filter"
                            } else {
                                "$selectedMonthLabel activity"
                            },
                            trailing = {
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    if (state.budgets.size >= 2) {
                                        OutlinedButton(
                                            onClick = { moveMoneyTarget = null to null },
                                            shape = RoundedCornerShape(16.dp),
                                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                                            modifier = Modifier
                                                .heightIn(min = 48.dp)
                                                .testTag("move_bucket_money_button")
                                        ) {
                                            Icon(
                                                imageVector = Icons.Rounded.SwapHoriz,
                                                contentDescription = null,
                                                modifier = Modifier.size(18.dp)
                                            )
                                            Spacer(modifier = Modifier.width(4.dp))
                                            Text(stringResource(R.string.ui_move), maxLines = 1, softWrap = false)
                                        }
                                    }
                                    FilledTonalButton(
                                        onClick = { showAddBucketDialog = true },
                                        shape = RoundedCornerShape(16.dp),
                                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("add_budget_bucket_button")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Add,
                                            contentDescription = null,
                                            modifier = Modifier.size(18.dp)
                                        )
                                        Spacer(modifier = Modifier.width(4.dp))
                                        Text(stringResource(R.string.ui_bucket), maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        )
                    }

                    if (state.budgets.isEmpty()) {
                        item {
                            EmptyCalmCard(
                                icon = Icons.Rounded.Wallet,
                                title = "Keep Budgeting Super Simple",
                                message = "ADHD brains do best with 4–5 big flexible buckets instead of 30 tiny categories.",
                                action = {
                                    Column(
                                        verticalArrangement = Arrangement.spacedBy(10.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        Button(
                                            onClick = onLoadStarterBuckets,
                                            shape = RoundedCornerShape(18.dp),
                                            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .heightIn(min = 50.dp)
                                                .testTag("load_starter_buckets_button")
                                        ) {
                                            Icon(
                                                imageVector = Icons.Rounded.AutoFixHigh,
                                                contentDescription = null,
                                                modifier = Modifier.size(18.dp)
                                            )
                                            Spacer(modifier = Modifier.width(8.dp))
                                            Text(stringResource(R.string.ui_load_5_calm_starter_buckets), softWrap = true)
                                        }
                                        OutlinedButton(
                                            onClick = { showAddBucketDialog = true },
                                            shape = RoundedCornerShape(18.dp),
                                            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .heightIn(min = 48.dp)
                                        ) {
                                            Text(stringResource(R.string.ui_create_my_own_bucket), softWrap = true)
                                        }
                                    }
                                }
                            )
                        }
                    } else {
                        items(state.budgets, key = { it.id }) { bucket ->
                            val spent = spentByBucketIdForMonth[bucket.id] ?: 0L
                            val overage = (spent - bucket.monthlyLimitCents).coerceAtLeast(0L)
                            BudgetBucketCard(
                                bucket = bucket,
                                spentCents = spent,
                                lowStimMode = state.profile.lowStimMode,
                                canMoveMoney = state.budgets.size >= 2 && selectedMonthOffset == 0 && overage > 0L,
                                onCoverOverage = { moveMoneyTarget = bucket to overage },
                                onViewTransactions = {
                                    selectedBucketFilter = bucket.name
                                    selectedSegment = 0
                                },
                                onEdit = { editingBucket = bucket },
                                onDelete = { onDeleteBucket(bucket.id) }
                            )
                        }
                        if (selectedMonthOffset == 0 && (state.unspentBucketRoomCents) >= 500L) {
                            item {
                                EndOfMonthRolloverCard(
                                    unspentRoomCents = state.unspentBucketRoomCents,
                                    hasSavingsJars = state.savingsGoals.isNotEmpty(),
                                    onSweepToSavings = {
                                        if (state.savingsGoals.size == 1) {
                                            onSweepToSavings(state.savingsGoals.first(), state.unspentBucketRoomCents)
                                        } else {
                                            showSweepDialog = true
                                        }
                                    },
                                    onRolloverToBucket = { showRolloverDialog = true }
                                )
                            }
                        }
                    }
                }

                else -> {
                    // Insights Segment: Seamlessly unified with Activity (category tap jumps straight to filtered Log!)
                    item {
                        InsightsSectionColumn(
                            state = state,
                            weeklyStoryState = weeklyStoryState,
                            onGenerateWeeklyStory = onGenerateWeeklyStory,
                            onOpenQuickLog = onOpenLogSpend,
                            onShowMessage = onShowMessage,
                            onOpenForecast = onOpenForecast,
                            onFilterCategoryInLog = { categoryName ->
                                selectedBucketFilter = categoryName
                                selectedSegment = 0
                            },
                            selectedMonthShortLabel = selectedMonthShortLabel,
                            selectedMonthTransactions = monthTransactions
                        )
                    }
                }
            }
        }
    }

    if (showAddBucketDialog) {
        AddBudgetBucketDialog(
            onDismiss = { showAddBucketDialog = false },
            onSave = { name, iconKey, limit ->
                onAddBucket(name, iconKey, "sage", limit)
                showAddBucketDialog = false
            }
        )
    }

    editingBucket?.let { bucket ->
        EditBucketLimitDialog(
            bucket = bucket,
            onDismiss = { editingBucket = null },
            onSave = { newLimit ->
                onUpdateBucketLimit(bucket.id, newLimit)
                editingBucket = null
            }
        )
    }

    editingTransaction?.let { tx ->
        EditTransactionDialog(
            tx = tx,
            budgets = state.budgets,
            taxAwareEnabled = state.profile.taxAwareEnabled,
            onDismiss = { editingTransaction = null },
            onDuplicate = {
                onDuplicateTransaction(tx)
                editingTransaction = null
            },
            onLogRefund = {
                onLogRefundForTransaction(tx)
                editingTransaction = null
            },
            onSave = { title, amount, catId, catName, mood, note, entryType, isPreTax, isTaxDed, taxCat, occurredAt ->
                onUpdateTransaction(tx.id, title, amount, catId, catName, mood, note, entryType, isPreTax, isTaxDed, taxCat, occurredAt)
                editingTransaction = null
            }
        )
    }

    if (showBulkMoveDialog && state.budgets.isNotEmpty() && selectedTransactions.isNotEmpty()) {
        WorkflowSheetDialog(
            onDismissRequest = { showBulkMoveDialog = false },
            title = { Text("Move ${selectedTransactions.size} Entries to Bucket") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.budgets.forEach { bucket ->
                        FilledTonalButton(
                            onClick = {
                                onBulkMoveTransactions(selectedTransactions, bucket)
                                showBulkMoveDialog = false
                                selectionMode = false
                                selectedTxIds = emptySet()
                            },
                            shape = RoundedCornerShape(14.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                        ) {
                            Text(bucket.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showBulkMoveDialog = false }) { Text(stringResource(R.string.ui_cancel)) }
            }
        )
    }

    moveMoneyTarget?.let { (targetBucket, suggestedAmt) ->
        MoveBucketMoneyDialog(
            budgets = state.budgets,
            spentByBucketId = spentByBucketIdForMonth,
            initialTargetBucket = targetBucket,
            initialAmountCents = suggestedAmt,
            onDismiss = { moveMoneyTarget = null },
            onConfirmTransfer = { from, to, amt ->
                onTransferBetweenBuckets(from, to, amt)
                moveMoneyTarget = null
            }
        )
    }

    if (showSweepDialog && state.savingsGoals.isNotEmpty()) {
        SweepUnspentToSavingsDialog(
            unspentRoomCents = state.unspentBucketRoomCents,
            savingsGoals = state.savingsGoals,
            onDismiss = { showSweepDialog = false },
            onConfirm = { goal, amount ->
                onSweepToSavings(goal, amount)
                showSweepDialog = false
            }
        )
    }

    if (showRolloverDialog && state.budgets.isNotEmpty()) {
        RolloverSurplusToBucketDialog(
            unspentRoomCents = state.unspentBucketRoomCents,
            budgets = state.budgets,
            onDismiss = { showRolloverDialog = false },
            onConfirm = { bucket, amount ->
                onRolloverToBucket(bucket, amount)
                showRolloverDialog = false
            }
        )
    }

    if (showExportDialog) {
        val monthCsv = remember(monthTransactions, state.savingsGoals, selectedMonthLabel, state.profile.taxSetAsideBasisPoints) {
            CsvExportUtils.buildExpensesAndSavingsCsv(
                transactions = monthTransactions,
                savingsGoals = state.savingsGoals,
                periodLabel = selectedMonthLabel,
                taxSetAsideBasisPoints = state.profile.taxSetAsideBasisPoints
            )
        }
        val allCsv = remember(state.transactions, state.savingsGoals, state.profile.taxSetAsideBasisPoints) {
            CsvExportUtils.buildExpensesAndSavingsCsv(
                transactions = state.transactions,
                savingsGoals = state.savingsGoals,
                periodLabel = "All History",
                taxSetAsideBasisPoints = state.profile.taxSetAsideBasisPoints
            )
        }
        WorkflowSheetDialog(
            onDismissRequest = { showExportDialog = false },
            title = { Text(stringResource(R.string.ui_export_expenses_savings_csv)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "Save a spreadsheet-ready .csv file to your device or share it directly — zero extra permissions needed.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    FilledTonalButton(
                        onClick = {
                            showExportDialog = false
                            pendingCsvContent = monthCsv
                            createCsvLauncher.launch(CsvExportUtils.suggestedFileName(selectedMonthLabel))
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Save $selectedMonthLabel (.csv)", maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
                    }
                    OutlinedButton(
                        onClick = {
                            showExportDialog = false
                            pendingCsvContent = allCsv
                            createCsvLauncher.launch(CsvExportUtils.suggestedFileName("all_history"))
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.ui_save_all_history_csv), maxLines = 1, softWrap = false)
                    }
                    OutlinedButton(
                        onClick = {
                            showExportDialog = false
                            CsvExportUtils.shareCsvText(
                                context = context,
                                title = "KindBudget — $selectedMonthLabel",
                                csvContent = monthCsv
                            )
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.Share, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Share $selectedMonthLabel CSV", maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
                    }
                    OutlinedButton(
                        onClick = {
                            showExportDialog = false
                            val monthIncome = monthTransactions
                                .filter { it.parsedEntryType() == TransactionEntryType.INCOME }
                                .sumOf { it.amountCents }
                            val monthRefunds = monthTransactions
                                .filter { it.parsedEntryType() == TransactionEntryType.REFUND }
                                .sumOf { it.amountCents }
                            val monthTaxDed = monthTransactions
                                .filter { it.isTaxDeductible }
                                .sumOf { it.amountCents }
                            val snapshotText = buildString {
                                appendLine("KindBudget Snapshot — $selectedMonthLabel")
                                appendLine("Net Spending: ${formatCurrency(monthTotalSpent)} (${monthTransactions.size} entries)")
                                if (monthIncome > 0L) appendLine("Extra Income: +${formatCurrency(monthIncome)}")
                                if (monthRefunds > 0L) appendLine("Refunds Credited: +${formatCurrency(monthRefunds)}")
                                if (monthTaxDed > 0L) appendLine("Expenses flagged for tax review: ${formatCurrency(monthTaxDed)}")
                                appendLine("Safe-to-Spend Today: ${state.safeToSpendTodayCents?.let(::formatCurrency) ?: "—"}")
                            }.trim()
                            clipboardScope.launch {
                                clipboard.setClipEntry(ClipEntry(ClipData.newPlainText("KindBudget snapshot", snapshotText)))
                                onShowMessage("Copied $selectedMonthLabel snapshot to clipboard!")
                            }
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                            .testTag("copy_monthly_snapshot_button")
                    ) {
                        Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.ui_copy_monthly_snapshot), maxLines = 1, softWrap = false)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showExportDialog = false }) { Text(stringResource(R.string.ui_close)) }
            }
        )
    }
}

private data class MonthWindowInfo(
    val fullLabel: String,
    val shortLabel: String,
    val startMs: Long,
    val endMs: Long
)

private data class DayTransactionGroup(
    val dayKey: String,
    val label: String,
    val netSpentCents: Long,
    val items: List<SpendTransaction>
)

@Composable
private fun ActivityMonthlyPulseCard(
    monthLabel: String,
    monthSpentCents: Long,
    entryCount: Int,
    monthCreditsCents: Long,
    monthlyBudgetCents: Long?,
    lowStimMode: Boolean,
    onOpenLogSpend: () -> Unit,
    onOpenVoiceDump: () -> Unit,
    onOpenInstantText: () -> Unit,
    onOpenSmartDrop: () -> Unit
) {
    val entryLabel = pluralStringResource(R.plurals.ui_transaction_entries, entryCount, entryCount)
    val progress = if ((monthlyBudgetCents ?: 0L) > 0L) (monthSpentCents.toDouble() / requireNotNull(monthlyBudgetCents).toDouble()).toFloat().coerceIn(0f, 1f) else 0f
    val remainingCents = ((monthlyBudgetCents ?: 0L) - monthSpentCents).coerceAtLeast(0L)

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.8f)),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("activity_monthly_pulse_card")
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
.padding(18.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.ui_recorded_spending),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = formatCurrency(monthSpentCents),
                            style = MaterialTheme.typography.displayMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        val creditsSuffix = if (monthCreditsCents > 0L) stringResource(R.string.ui_credited_suffix, formatCurrency(monthCreditsCents)) else ""
                        Text(
                            text = stringResource(R.string.ui_entries_in_month_format, entryLabel, monthLabel, creditsSuffix),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if ((monthlyBudgetCents ?: 0L) > 0L) {
                        val underBudget = monthSpentCents <= (monthlyBudgetCents ?: 0L)
                        Surface(
                            shape = RoundedCornerShape(14.dp),
                            color = if (underBudget) {
                                MaterialTheme.colorScheme.primaryContainer
                            } else {
                                LocalKindBudgetColors.current.gentleAlertContainer
                            }
                        ) {
                            Text(
                                text = if (underBudget) {
                                    stringResource(R.string.ui_amount_left, formatCurrency(remainingCents, false))
                                } else {
                                    stringResource(R.string.ui_amount_over, formatCurrency(monthSpentCents - (monthlyBudgetCents ?: 0L), false))
                                },
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = if (underBudget) {
                                    MaterialTheme.colorScheme.onPrimaryContainer
                                } else {
                                    LocalKindBudgetColors.current.onGentleAlertContainer
                                },
                                maxLines = 1,
                                softWrap = false,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }
                    }
                }

                if ((monthlyBudgetCents ?: 0L) > 0L) {
                    CalmBudgetCushionBar(
                        progress = progress,
                        fillColor = if (monthSpentCents <= (monthlyBudgetCents ?: 0L)) {
                            LocalKindBudgetColors.current.ring
                        } else {
                            LocalKindBudgetColors.current.gentleAlert
                        },
                        lowStimMode = lowStimMode,
                        height = 7.dp
                    )
                }

                // Clean Primary CTA + 3 Equal Balanced Quick-Capture Pills (Zero truncation!)
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(
                        onClick = onOpenLogSpend,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = LocalKindBudgetColors.current.heroStart,
                            contentColor = LocalKindBudgetColors.current.onHero
                        ),
                        shape = RoundedCornerShape(14.dp),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 50.dp)
                            .testTag("spend_tab_log_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Add,
                            contentDescription = null,
                            modifier = Modifier.size(19.dp)
                        )
                        Spacer(Modifier.width(6.dp))
                        Text(
                            text = stringResource(R.string.personal_log_activity),
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                            softWrap = true
                        )
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        QuickCaptureActionPill(
                            icon = Icons.Rounded.Mic,
                            label = stringResource(R.string.ui_voice),
                            tag = "main_voice_dump_fab",
                            onClick = onOpenVoiceDump,
                            modifier = Modifier.weight(1f)
                        )
                        QuickCaptureActionPill(
                            icon = Icons.Rounded.ContentPasteGo,
                            label = "Interac",
                            tag = "spend_interac_text_button",
                            onClick = onOpenInstantText,
                            modifier = Modifier.weight(1f)
                        )
                        QuickCaptureActionPill(
                            icon = Icons.Rounded.AutoAwesome,
                            label = stringResource(R.string.ui_scan),
                            tag = "spend_smart_drop_banner",
                            onClick = onOpenSmartDrop,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun QuickCaptureActionPill(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    tag: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.72f),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.75f)),
        modifier = modifier
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClick = onClick)
            .testTag(tag)
    ) {
        BoxWithConstraints {
            val compact = maxWidth < 104.dp
            Row(
                modifier = Modifier.padding(horizontal = if (compact) 4.dp else 8.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(if (compact) 14.dp else 16.dp)
                )
                Spacer(modifier = Modifier.width(if (compact) 3.dp else 5.dp))
                Text(
                    text = label,
                    style = if (compact) MaterialTheme.typography.labelSmall else MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                    softWrap = false,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun BudgetBucketCard(
    bucket: BudgetCategory,
    spentCents: Long,
    lowStimMode: Boolean,
    canMoveMoney: Boolean,
    onCoverOverage: () -> Unit,
    onViewTransactions: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    var menuExpanded by remember { mutableStateOf(false) }
    val ratio = if (bucket.monthlyLimitCents > 0L) (spentCents.toDouble() / bucket.monthlyLimitCents.toDouble()).toFloat() else 0f
    val remainingCents = bucket.monthlyLimitCents - spentCents
    val cue = remember(bucket, spentCents) { evaluateBudgetLimitCue(bucket, spentCents) }
    val barColor = when (cue?.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlert
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavender
        BudgetLimitTier.APPROACHING -> extended.sparkGold
        null -> MaterialTheme.colorScheme.primary
    }
    val cueChipBg = when (cue?.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlertContainer
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavenderContainer
        BudgetLimitTier.APPROACHING -> extended.sparkGoldContainer
        null -> MaterialTheme.colorScheme.primaryContainer
    }
    val cueChipFg = when (cue?.tier) {
        BudgetLimitTier.SHIFTED -> extended.onGentleAlertContainer
        BudgetLimitTier.NEAR_CAP -> extended.onShieldLavenderContainer
        BudgetLimitTier.APPROACHING -> extended.onSparkGoldContainer
        null -> MaterialTheme.colorScheme.onPrimaryContainer
    }
    val cardBorder = cue?.let { BorderStroke(1.dp, barColor.copy(alpha = 0.35f)) }
        ?: BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        border = cardBorder,
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(20.dp))
            .clickable(onClick = onViewTransactions)
            .testTag("budget_bucket_card_${bucket.id}")
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Box(
                    modifier = Modifier
                        .size(42.dp)
                        .clip(CircleShape)
                        .background(if (cue != null) cueChipBg else MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = iconForKey(bucket.iconKey),
                        contentDescription = null,
                        tint = if (cue != null) barColor else MaterialTheme.colorScheme.onPrimaryContainer,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Spacer(modifier = Modifier.width(12.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = bucket.name,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.SemiBold,
                            softWrap = true,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (cue != null) {
                            SubtleBreathingCueDot(
                                color = barColor,
                                lowStimMode = lowStimMode,
                                dotSize = 7.dp
                            )
                        }
                    }
                    Text(
                        text = cue?.shortChipLabel ?: shameFreeBudgetStatus(remainingCents, bucket.monthlyLimitCents),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (cue != null) cueChipFg else MaterialTheme.colorScheme.onSurfaceVariant,
                        softWrap = true
                    )
                }
                Box {
                    IconButton(onClick = { menuExpanded = true }) {
                        Icon(
                            imageVector = Icons.Rounded.MoreVert,
                            contentDescription = "Options for ${bucket.name}",
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    DropdownMenu(
                        expanded = menuExpanded,
                        onDismissRequest = { menuExpanded = false }
                    ) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.ui_view_entries_in_log)) },
                            leadingIcon = { Icon(Icons.AutoMirrored.Rounded.ReceiptLong, contentDescription = null, modifier = Modifier.size(18.dp)) },
                            onClick = {
                                menuExpanded = false
                                onViewTransactions()
                            }
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.ui_edit_monthly_limit)) },
                            leadingIcon = { Icon(Icons.Rounded.Edit, contentDescription = null, modifier = Modifier.size(18.dp)) },
                            onClick = {
                                menuExpanded = false
                                onEdit()
                            }
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.ui_delete_bucket)) },
                            leadingIcon = { Icon(Icons.Rounded.DeleteOutline, contentDescription = null, modifier = Modifier.size(18.dp)) },
                            onClick = {
                                menuExpanded = false
                                onDelete()
                            }
                        )
                    }
                }
            }
            Spacer(modifier = Modifier.height(12.dp))
            CalmBudgetCushionBar(
                progress = ratio.coerceIn(0f, 1f),
                fillColor = barColor,
                lowStimMode = lowStimMode,
                height = 9.dp
            )
            Spacer(modifier = Modifier.height(8.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = "${formatCurrency(spentCents)} spent",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Text(
                    text = "of ${formatCurrency(bucket.monthlyLimitCents, false)}",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (canMoveMoney && remainingCents < 0L) {
                Spacer(modifier = Modifier.height(10.dp))
                FilledTonalButton(
                    onClick = onCoverOverage,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                        .testTag("cover_overage_${bucket.id}")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.SwapHoriz,
                        contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = "Cover ${formatCurrency(-remainingCents, false)} from another bucket",
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}

@Composable
private fun SpendTransactionCard(
    tx: SpendTransaction,
    iconKey: String? = null,
    selectionMode: Boolean = false,
    isSelected: Boolean = false,
    inGroupedSurface: Boolean = false,
    onToggleSelect: () -> Unit = {},
    onEdit: () -> Unit,
    onDuplicate: () -> Unit = {},
    onLogRefund: () -> Unit = {},
    onDelete: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    var menuExpanded by remember { mutableStateOf(false) }
    val entryType = tx.parsedEntryType()
    val isTransfer = entryType == TransactionEntryType.TRANSFER
    val isCredit = entryType == TransactionEntryType.INCOME || entryType == TransactionEntryType.REFUND
    val mood = tx.parsedMoodTag()
    val pillBg = when {
        isTransfer -> MaterialTheme.colorScheme.surfaceVariant
        isCredit -> MaterialTheme.colorScheme.primaryContainer
        mood == MoodTag.PLANNED -> MaterialTheme.colorScheme.primaryContainer
        mood == MoodTag.ESSENTIAL -> MaterialTheme.colorScheme.surfaceVariant
        mood == MoodTag.TREAT -> extended.sparkGoldContainer
        else -> extended.shieldLavenderContainer
    }
    val pillFg = when {
        isTransfer -> MaterialTheme.colorScheme.onSurfaceVariant
        isCredit -> MaterialTheme.colorScheme.onPrimaryContainer
        mood == MoodTag.PLANNED -> MaterialTheme.colorScheme.onPrimaryContainer
        mood == MoodTag.ESSENTIAL -> MaterialTheme.colorScheme.onSurfaceVariant
        mood == MoodTag.TREAT -> extended.onSparkGoldContainer
        else -> extended.onShieldLavenderContainer
    }
    val badgeText = when (entryType) {
        TransactionEntryType.REFUND -> stringResource(R.string.ui_refund_badge)
        TransactionEntryType.INCOME -> stringResource(if (tx.isPreTaxIncome) R.string.ui_pre_tax_badge else R.string.ui_income_badge)
        TransactionEntryType.TRANSFER -> stringResource(R.string.ui_transfer_badge)
        TransactionEntryType.EXPENSE -> mood.localizedLabel()
    }
    val metaText = listOfNotNull(
        tx.categoryName.takeIf { it.isNotBlank() },
        badgeText,
        if (inGroupedSurface) null else formatShortDate(tx.occurredAtMillis)
    ).distinct().joinToString(" · ")
    val largeTextMode = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current >= 1.18f

    val leadingIcon = when (entryType) {
        TransactionEntryType.REFUND -> Icons.Rounded.Replay
        TransactionEntryType.INCOME -> Icons.Rounded.Savings
        TransactionEntryType.TRANSFER -> Icons.Rounded.SwapHoriz
        TransactionEntryType.EXPENSE -> iconForKey(iconKey ?: "wallet")
    }

    val amountText = when {
        isTransfer -> "⇄ ${formatCurrency(tx.amountCents)}"
        isCredit -> "+${formatCurrency(tx.amountCents)}"
        else -> formatCurrency(tx.amountCents)
    }
    val amountColor = when {
        isTransfer -> MaterialTheme.colorScheme.onSurfaceVariant
        isCredit -> MaterialTheme.colorScheme.primary
        else -> MaterialTheme.colorScheme.onSurface
    }

    val leadingContent: @Composable () -> Unit = {
        if (selectionMode) {
            Checkbox(
                checked = isSelected,
                onCheckedChange = { onToggleSelect() }
            )
        } else {
            Box(
                modifier = Modifier
                    .size(if (extended.lowStimEnabled) 30.dp else 34.dp)
                    .clip(CircleShape)
                    .background(
                        if (extended.lowStimEnabled) Color.Transparent
                        else MaterialTheme.colorScheme.primaryContainer
                    ),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = leadingIcon,
                    contentDescription = null,
                    tint = if (extended.lowStimEnabled) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onPrimaryContainer,
                    modifier = Modifier.size(if (extended.lowStimEnabled) 18.dp else 19.dp)
                )
            }
        }
    }

    val copyContent: @Composable (Modifier) -> Unit = { copyModifier ->
        Column(modifier = copyModifier) {
            Text(
                text = tx.title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurface,
                softWrap = true
            )
            Spacer(modifier = Modifier.height(3.dp))
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = metaText,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    softWrap = true,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (tx.isTaxDeductible) {
                    Surface(
                        shape = RoundedCornerShape(999.dp),
                        color = MaterialTheme.colorScheme.primaryContainer
                    ) {
                        Text(
                            text = stringResource(R.string.ui_tax_badge),
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onPrimaryContainer,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
                        )
                    }
                }
            }
            if (!tx.note.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(3.dp))
                Text(
                    text = tx.note,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.85f),
                    softWrap = true
                )
            }
        }
    }

    val amountContent: @Composable () -> Unit = {
        Text(
            text = amountText,
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            color = amountColor,
            softWrap = true
        )
    }

    val menuContent: @Composable () -> Unit = {
        if (!selectionMode) {
            Box {
                IconButton(
                    onClick = { menuExpanded = true },
                    modifier = Modifier.testTag("tx_more_${tx.id}")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.MoreVert,
                        contentDescription = stringResource(R.string.ui_more_actions_cd, tx.title),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(19.dp)
                    )
                }
                DropdownMenu(
                    expanded = menuExpanded,
                    onDismissRequest = { menuExpanded = false }
                ) {
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.ui_edit_entry)) },
                        leadingIcon = { Icon(Icons.Rounded.Edit, contentDescription = null, modifier = Modifier.size(18.dp)) },
                        onClick = {
                            menuExpanded = false
                            onEdit()
                        }
                    )
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.ui_duplicate)) },
                        leadingIcon = { Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(18.dp)) },
                        onClick = {
                            menuExpanded = false
                            onDuplicate()
                        }
                    )
                    if (entryType == TransactionEntryType.EXPENSE) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.ui_log_refund)) },
                            leadingIcon = { Icon(Icons.Rounded.Replay, contentDescription = null, modifier = Modifier.size(18.dp)) },
                            onClick = {
                                menuExpanded = false
                                onLogRefund()
                            }
                        )
                    }
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.ui_delete)) },
                        leadingIcon = { Icon(Icons.Rounded.DeleteOutline, contentDescription = null, modifier = Modifier.size(18.dp)) },
                        onClick = {
                            menuExpanded = false
                            onDelete()
                        }
                    )
                }
            }
        } else {
            Spacer(modifier = Modifier.width(12.dp))
        }
    }

    val rowModifier = Modifier
        .fillMaxWidth()
        .background(
            if (isSelected) MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.35f)
            else Color.Transparent
        )
        .clickable(onClick = if (selectionMode) onToggleSelect else onEdit)
        .padding(
            start = if (selectionMode) 6.dp else 14.dp,
            top = 13.dp,
            bottom = 13.dp,
            end = 4.dp
        )
        .testTag("spend_tx_card_${tx.id}")

    val rowContent: @Composable () -> Unit = {
        if (largeTextMode) {
            Column(modifier = rowModifier) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top
                ) {
                    leadingContent()
                    if (!selectionMode) Spacer(modifier = Modifier.width(12.dp))
                    copyContent(Modifier.weight(1f))
                    menuContent()
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.End
                ) {
                    amountContent()
                }
            }
        } else {
            Row(
                modifier = rowModifier,
                verticalAlignment = Alignment.CenterVertically
            ) {
                leadingContent()
                if (!selectionMode) Spacer(modifier = Modifier.width(12.dp))
                copyContent(Modifier.weight(1f))
                Spacer(modifier = Modifier.width(8.dp))
                amountContent()
                menuContent()
            }
        }
    }

    if (inGroupedSurface) {
        rowContent()
    } else {
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = MaterialTheme.colorScheme.surface,
            border = BorderStroke(
                width = if (isSelected) 1.5.dp else 1.dp,
                color = if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant
            ),
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(20.dp))
        ) {
            rowContent()
        }
    }
}

@Composable
private fun AddBudgetBucketDialog(
    onDismiss: () -> Unit,
    onSave: (name: String, iconKey: String, limitCents: Long) -> Unit
) {
    var name by remember { mutableStateOf("") }
    var limitText by remember { mutableStateOf("") }
    var selectedIcon by remember { mutableStateOf("groceries") }
    val iconChoices = listOf("groceries", "home", "sparkles", "coffee", "heart", "car", "umbrella")

    val parsedLimit = parseCanadianAmountCents(limitText)
    val valid = name.trim().isNotEmpty() && parsedLimit != null && parsedLimit > 0L

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_new_flexible_bucket)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(40) },
                    label = { Text(stringResource(R.string.ui_bucket_name)) },
                    placeholder = { Text(stringResource(R.string.ui_e_g_cozy_treats_hobbies)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = limitText,
                    onValueChange = { limitText = it },
                    label = { Text(stringResource(R.string.ui_monthly_target)) },
                    placeholder = { Text(stringResource(R.string.ui_250)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
                Text(
                    text = "Pick an icon",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(iconChoices) { key ->
                        val active = key == selectedIcon
                        Surface(
                            shape = CircleShape,
                            color = if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier
                                .size(48.dp)
                                .clip(CircleShape)
                                .clickable { selectedIcon = key }
                        ) {
                            Box(contentAlignment = Alignment.Center) {
                                Icon(
                                    imageVector = iconForKey(key),
                                    contentDescription = key,
                                    tint = if (active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(22.dp)
                                )
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(
                onClick = { parsedLimit?.let { onSave(name.trim(), selectedIcon, it) } },
                enabled = valid
            ) {
                Text(stringResource(R.string.ui_create))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@Composable
private fun EditBucketLimitDialog(
    bucket: BudgetCategory,
    onDismiss: () -> Unit,
    onSave: (Long) -> Unit
) {
    var limitText by remember(bucket.id) { mutableStateOf(java.math.BigDecimal.valueOf(bucket.monthlyLimitCents, 2).stripTrailingZeros().toPlainString()) }
    val parsed = parseCanadianAmountCents(limitText)

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text("Adjust ${bucket.name}") },
        text = {
            OutlinedTextField(
                value = limitText,
                onValueChange = { limitText = it },
                label = { Text(stringResource(R.string.ui_new_monthly_target)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier.fillMaxWidth()
            )
        },
        confirmButton = {
            Button(
                onClick = { parsed?.let(onSave) },
                enabled = parsed != null && parsed > 0L
            ) {
                Text(stringResource(R.string.ui_save))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
private fun EditTransactionDialog(
    tx: SpendTransaction,
    budgets: List<BudgetCategory>,
    taxAwareEnabled: Boolean,
    onDismiss: () -> Unit,
    onDuplicate: () -> Unit,
    onLogRefund: () -> Unit,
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
        occurredAtMillis: Long
    ) -> Unit
) {
    var title by remember(tx.id) { mutableStateOf(tx.title) }
    var amountText by remember(tx.id) { mutableStateOf("%.2f".format(tx.amountCents / 100.0)) }
    var selectedCategoryName by remember(tx.id) { mutableStateOf(tx.categoryName) }
    var selectedMood by remember(tx.id) { mutableStateOf(tx.parsedMoodTag()) }
    var selectedEntryType by remember(tx.id) { mutableStateOf(tx.parsedEntryType()) }
    var isPreTaxIncome by remember(tx.id) { mutableStateOf(tx.isPreTaxIncome) }
    var isTaxDeductible by remember(tx.id) { mutableStateOf(tx.isTaxDeductible) }
    var selectedTaxCategory by remember(tx.id) { mutableStateOf(tx.taxCategory ?: TaxCategoryOptions.presets.first()) }
    var note by remember(tx.id) { mutableStateOf(tx.note.orEmpty()) }
    var occurredAtMillis by remember(tx.id) { mutableLongStateOf(tx.occurredAtMillis) }
    var showDatePicker by remember { mutableStateOf(false) }

    val parsedAmount = evaluateAmountExpressionCents(amountText)
    val showMathPreview = isMathExpression(amountText) && parsedAmount != null && parsedAmount > 0L
    val valid = title.trim().isNotEmpty() && parsedAmount != null && parsedAmount > 0L

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_edit_entry_2)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                // Practical 1-tap shortcuts: Duplicate Today & Log Refund
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    OutlinedButton(
                        onClick = onDuplicate,
                        shape = RoundedCornerShape(12.dp),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .testTag("edit_dialog_duplicate_button")
                    ) {
                        Icon(Icons.Rounded.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text(stringResource(R.string.ui_log_again), maxLines = 1, softWrap = false)
                    }
                    if (tx.parsedEntryType() == TransactionEntryType.EXPENSE) {
                        OutlinedButton(
                            onClick = onLogRefund,
                            shape = RoundedCornerShape(12.dp),
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
                            modifier = Modifier
                                .weight(1f)
                                .heightIn(min = 48.dp)
                                .testTag("edit_dialog_refund_button")
                        ) {
                            Icon(Icons.Rounded.Replay, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(stringResource(R.string.ui_log_refund_2), maxLines = 1, softWrap = false)
                        }
                    }
                }

                val editableTypes = if (tx.parsedEntryType() == TransactionEntryType.TRANSFER) {
                    listOf(TransactionEntryType.TRANSFER)
                } else {
                    listOf(
                        TransactionEntryType.EXPENSE,
                        TransactionEntryType.REFUND,
                        TransactionEntryType.INCOME
                    )
                }
                if (editableTypes.size > 1) {
                    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                        editableTypes.forEachIndexed { idx, type ->
                            val typeLabel = when (type) {
                                TransactionEntryType.EXPENSE -> stringResource(R.string.ui_expense_badge)
                                TransactionEntryType.REFUND -> stringResource(R.string.ui_refund_badge)
                                TransactionEntryType.INCOME -> stringResource(R.string.ui_income_badge)
                                TransactionEntryType.TRANSFER -> stringResource(R.string.ui_transfer_badge)
                            }
                            SegmentedButton(
                                selected = selectedEntryType == type,
                                onClick = { selectedEntryType = type },
                                shape = SegmentedButtonDefaults.itemShape(idx, editableTypes.size)
                            ) {
                                Text(typeLabel, maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
                OutlinedTextField(
                    value = title,
                    onValueChange = { title = it.take(80) },
                    label = { Text(stringResource(R.string.ui_item_store_source)) },
                    singleLine = true,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_amount)) },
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
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text),
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )
                // Date editor row
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = stringResource(R.string.ui_date_label_format, formatShortDate(occurredAtMillis)),
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold
                    )
                    TextButton(
                        onClick = { showDatePicker = true },
                        modifier = Modifier.heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.CalendarMonth, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text(stringResource(R.string.ui_change_date), maxLines = 1, softWrap = false)
                    }
                }
                if (selectedEntryType != TransactionEntryType.INCOME &&
                    selectedEntryType != TransactionEntryType.TRANSFER &&
                    budgets.isNotEmpty()
                ) {
                    Text(
                        text = stringResource(
                            if (selectedEntryType == TransactionEntryType.REFUND) R.string.ui_credit_back_bucket
                            else R.string.ui_budget_bucket
                        ),
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        budgets.forEach { bucket ->
                            FilterChip(
                                selected = selectedCategoryName.equals(bucket.name, ignoreCase = true),
                                onClick = { selectedCategoryName = bucket.name },
                                label = { Text(bucket.name, maxLines = 1, softWrap = false) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                        FilterChip(
                            selected = selectedCategoryName.equals("General", ignoreCase = true),
                            onClick = { selectedCategoryName = "General" },
                            label = { Text(stringResource(R.string.ui_general), maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                if (selectedEntryType == TransactionEntryType.EXPENSE) {
                    Text(
                        text = stringResource(R.string.ui_mood_tag_label),
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        MoodTag.entries.forEach { tag ->
                            FilterChip(
                                selected = selectedMood == tag,
                                onClick = { selectedMood = tag },
                                label = { Text(tag.localizedLabel(), maxLines = 1, softWrap = false) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            )
                        }
                    }
                    if (taxAwareEnabled || isTaxDeductible) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = stringResource(R.string.ui_flag_tax_review),
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.SemiBold
                            )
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
                                TaxCategoryOptions.presets.forEach { preset ->
                                    FilterChip(
                                        selected = selectedTaxCategory == preset,
                                        onClick = { selectedTaxCategory = preset },
                                        label = { Text(preset, maxLines = 1, softWrap = false) },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    )
                                }
                            }
                        }
                    }
                } else if (selectedEntryType == TransactionEntryType.INCOME) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = stringResource(R.string.ui_untaxed_income_title),
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = stringResource(R.string.ui_untaxed_income_sub),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        Switch(
                            checked = isPreTaxIncome,
                            onCheckedChange = { isPreTaxIncome = it }
                        )
                    }
                }
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it.take(180) },
                    label = { Text(stringResource(R.string.ui_note_optional)) },
                    singleLine = true,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = {
                    val amt = parsedAmount ?: return@Button
                    val matched = budgets.firstOrNull {
                        it.name.equals(selectedCategoryName, ignoreCase = true)
                    }
                    val catId = when (selectedEntryType) {
                        TransactionEntryType.INCOME -> "income"
                        TransactionEntryType.TRANSFER -> "transfer"
                        else -> matched?.id ?: "general"
                    }
                    val catName = when (selectedEntryType) {
                        TransactionEntryType.INCOME -> "Income"
                        TransactionEntryType.TRANSFER -> "Transfer"
                        else -> matched?.name ?: selectedCategoryName.ifBlank { "General" }
                    }
                    onSave(
                        title.trim(),
                        amt,
                        catId,
                        catName,
                        selectedMood,
                        note.trim().takeIf { it.isNotEmpty() },
                        selectedEntryType,
                        selectedEntryType == TransactionEntryType.INCOME && isPreTaxIncome,
                        selectedEntryType == TransactionEntryType.EXPENSE && isTaxDeductible,
                        if (selectedEntryType == TransactionEntryType.EXPENSE && isTaxDeductible) selectedTaxCategory else null,
                        occurredAtMillis
                    )
                },
                enabled = valid,
                modifier = Modifier
                    .heightIn(min = 48.dp)
                    .testTag("edit_transaction_save_button")
            ) {
                Text(stringResource(R.string.ui_save_changes), maxLines = 1, softWrap = false)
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

    if (showDatePicker) {
        val datePickerState = rememberDatePickerState(initialSelectedDateMillis = occurredAtMillis)
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        datePickerState.selectedDateMillis?.let { utcMillis ->
                            occurredAtMillis = utcPickerMillisToLocalNoon(utcMillis)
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

@Composable
private fun EndOfMonthRolloverCard(
    unspentRoomCents: Long,
    hasSavingsJars: Boolean,
    onSweepToSavings: () -> Unit,
    onRolloverToBucket: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = extended.sparkGoldContainer.copy(alpha = 0.72f),
        border = BorderStroke(1.dp, extended.sparkGold.copy(alpha = 0.30f)),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("eom_rollover_sweep_card")
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(extended.sparkGold.copy(alpha = 0.2f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Savings,
                        contentDescription = null,
                        tint = extended.sparkGold,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "${formatCurrency(unspentRoomCents)} Unspent Bucket Room",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = extended.onSparkGoldContainer
                    )
                    Text(
                        text = "Sweep extra cushion into a Savings Jar or roll it over into a bucket.",
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onSparkGoldContainer.copy(alpha = 0.85f)
                    )
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (hasSavingsJars) {
                    Button(
                        onClick = onSweepToSavings,
                        shape = RoundedCornerShape(14.dp),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .testTag("sweep_to_savings_button")
                    ) {
                        Text(stringResource(R.string.ui_sweep_to_jar), softWrap = true)
                    }
                }
                OutlinedButton(
                    onClick = onRolloverToBucket,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .testTag("rollover_to_bucket_button")
                ) {
                    Text(stringResource(R.string.ui_roll_over_room), softWrap = true)
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SweepUnspentToSavingsDialog(
    unspentRoomCents: Long,
    savingsGoals: List<SavingsGoal>,
    onDismiss: () -> Unit,
    onConfirm: (SavingsGoal, Long) -> Unit
) {
    var selectedGoalId by remember { mutableStateOf(savingsGoals.first().id) }
    var amountText by remember { mutableStateOf(amountInputString(unspentRoomCents.coerceAtMost(50_000L))) }
    val amount = parseCanadianAmountCents(amountText)
    val selectedGoal = savingsGoals.firstOrNull { it.id == selectedGoalId } ?: savingsGoals.first()

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_1_tap_savings_sweep)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = "Move unspent bucket cushion (${formatCurrency(unspentRoomCents)} available) into a Savings Jar for +35 Sparks!",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    savingsGoals.forEach { goal ->
                        FilterChip(
                            selected = goal.id == selectedGoal.id,
                            onClick = { selectedGoalId = goal.id },
                            label = { Text(goal.name, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_amount_to_sweep)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = { amount?.let { onConfirm(selectedGoal, it) } },
                enabled = amount != null && amount > 0L && amount <= unspentRoomCents,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_sweep_now))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RolloverSurplusToBucketDialog(
    unspentRoomCents: Long,
    budgets: List<BudgetCategory>,
    onDismiss: () -> Unit,
    onConfirm: (BudgetCategory, Long) -> Unit
) {
    var selectedBucketId by remember { mutableStateOf(budgets.first().id) }
    var amountText by remember { mutableStateOf(amountInputString(suggestedRolloverCents(unspentRoomCents))) }
    val amount = parseCanadianAmountCents(amountText)
    val selectedBucket = budgets.firstOrNull { it.id == selectedBucketId } ?: budgets.first()

    WorkflowSheetDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.ui_roll_over_bucket_cushion)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = "Add unspent room to a bucket's monthly target so your leftover cushion carries forward.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    budgets.forEach { bucket ->
                        FilterChip(
                            selected = bucket.id == selectedBucket.id,
                            onClick = { selectedBucketId = bucket.id },
                            label = { Text(bucket.name, maxLines = 1, softWrap = false) },
                            modifier = Modifier.heightIn(min = 48.dp)
                        )
                    }
                }
                OutlinedTextField(
                    value = amountText,
                    onValueChange = { amountText = it },
                    label = { Text(stringResource(R.string.ui_cushion_to_roll_over)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            Button(
                onClick = { amount?.let { onConfirm(selectedBucket, it) } },
                enabled = amount != null && amount > 0L && amount <= unspentRoomCents,
                modifier = Modifier.heightIn(min = 48.dp)
            ) {
                Text(stringResource(R.string.ui_roll_over))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.ui_cancel)) }
        }
    )
}
