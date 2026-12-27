package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.BorderStroke
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.ReceiptLong
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Insights
import androidx.compose.material.icons.rounded.LocalCafe
import androidx.compose.material.icons.rounded.Repeat
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import androidx.compose.ui.res.stringResource
import com.example.ai.AdhdPatternKind
import com.example.ai.AdhdSpendingPattern
import com.example.data.CsvExportUtils
import com.example.data.MoodTag
import com.example.data.SpendTransaction
import com.example.data.TransactionEntryType
import com.example.data.localDayDifference
import com.example.data.startOfLocalDayMillis
import com.example.ui.AiTextState
import com.example.ui.KindBudgetUiState
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.MonthlySpendingTrendCard
import com.example.ui.components.SectionHeader
import com.example.ui.components.formatCurrency
import com.example.ui.components.localizedLabel
import com.example.ui.theme.LocalKindBudgetColors
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs

private enum class SummaryWindow(val label: String) {
    WEEK("7 Days"),
    MONTH("This Month"),
    ALL("All Time")
}

private data class CategorySlice(
    val name: String,
    val amountCents: Long,
    val share: Float,
    val limitCents: Long?,
    val color: Color
)

private data class DailyBarPoint(
    val shortDayLabel: String,
    val amountCents: Long,
    val isToday: Boolean
)

/**
 * Embeddable Insights content designed to live seamlessly inside the unified Activity tab
 * (avoiding nested LazyColumns while providing direct category-to-log filtering and month sync).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun InsightsSectionColumn(
    state: KindBudgetUiState.Ready,
    weeklyStoryState: AiTextState,
    onGenerateWeeklyStory: () -> Unit,
    onOpenQuickLog: () -> Unit,
    modifier: Modifier = Modifier,
    onShowMessage: (String) -> Unit = {},
    onOpenForecast: (() -> Unit)? = null,
    onFilterCategoryInLog: ((String) -> Unit)? = null,
    selectedMonthShortLabel: String? = null,
    selectedMonthTransactions: List<SpendTransaction>? = null
) {
    val context = LocalContext.current
    val extended = LocalKindBudgetColors.current
    val lowStim = state.profile.lowStimMode
    var selectedWindow by remember { mutableStateOf(SummaryWindow.MONTH) }
    var highlightedCategory by remember { mutableStateOf<String?>(null) }
    var pendingCsvContent by remember { mutableStateOf<String?>(null) }
    var showDeepDiveCharts by rememberSaveable(state.profile.userId) { mutableStateOf(false) }

    val createCsvLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/csv")
    ) { uri ->
        val content = pendingCsvContent
        pendingCsvContent = null
        if (uri != null && content != null) {
            val ok = CsvExportUtils.writeCsvToUri(context, uri, content)
            onShowMessage(if (ok) "Saved KindBudget CSV export!" else "Couldn't write the CSV file.")
        }
    }

    val chartPalette = listOf(
        MaterialTheme.colorScheme.primary,
        extended.sparkGold,
        extended.shieldLavender,
        MaterialTheme.colorScheme.secondary,
        MaterialTheme.colorScheme.primary.copy(alpha = 0.62f),
        extended.shieldLavender.copy(alpha = 0.65f)
    )

    val windowTransactions = remember(state.transactions, state.thisMonthTransactions, selectedWindow, selectedMonthTransactions) {
        val now = System.currentTimeMillis()
        when (selectedWindow) {
            SummaryWindow.WEEK -> {
                val cal = Calendar.getInstance().apply {
                    timeInMillis = now
                    add(Calendar.DAY_OF_YEAR, -6)
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                state.transactions.filter { it.occurredAtMillis >= cal.timeInMillis }
            }
            SummaryWindow.MONTH -> selectedMonthTransactions ?: state.thisMonthTransactions
            SummaryWindow.ALL -> state.transactions
        }
    }

    val windowExpenses = remember(windowTransactions) {
        windowTransactions.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }
    }
    val windowRefunds = remember(windowTransactions) {
        windowTransactions.filter { it.parsedEntryType() == TransactionEntryType.REFUND }
    }
    val windowTotal = remember(windowExpenses, windowRefunds) {
        (windowExpenses.sumOf { it.amountCents } - windowRefunds.sumOf { it.amountCents }).coerceAtLeast(0L)
    }
    val dayDivisor = remember(selectedWindow, windowTransactions) {
        when (selectedWindow) {
            SummaryWindow.WEEK -> 7
            SummaryWindow.MONTH -> Calendar.getInstance().get(Calendar.DAY_OF_MONTH).coerceAtLeast(1)
            SummaryWindow.ALL -> {
                val oldest = windowTransactions.minOfOrNull { it.occurredAtMillis } ?: System.currentTimeMillis()
                val diffDays = localDayDifference(startOfLocalDayMillis(oldest), startOfLocalDayMillis(System.currentTimeMillis())) + 1
                diffDays.coerceAtLeast(1)
            }
        }
    }
    val dailyAverageCents = if (dayDivisor > 0) windowTotal / dayDivisor else 0L

    val categorySlices = remember(windowTransactions, state.budgets, chartPalette) {
        val grouped = windowTransactions
            .filter {
                val type = it.parsedEntryType()
                type == TransactionEntryType.EXPENSE || type == TransactionEntryType.REFUND
            }
            .groupBy { it.categoryName.ifBlank { "General" } }
            .mapValues { (_, list) ->
                val exp = list.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents }
                val ref = list.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
                (exp - ref).coerceAtLeast(0L)
            }
            .filterValues { it > 0L }
            .entries
            .sortedByDescending { it.value }
        val total = grouped.sumOf { it.value }.coerceAtLeast(1L)
        grouped.mapIndexed { idx, entry ->
            val matchingLimit = state.budgets.firstOrNull {
                it.name.equals(entry.key, ignoreCase = true)
            }?.monthlyLimitCents
            CategorySlice(
                name = entry.key,
                amountCents = entry.value,
                share = (entry.value.toFloat() / total.toFloat()).coerceIn(0f, 1f),
                limitCents = matchingLimit,
                color = chartPalette[idx % chartPalette.size]
            )
        }
    }

    val dailyBars = remember(state.transactions) {
        val dayFmt = SimpleDateFormat("EEE", Locale.getDefault())
        val todayCal = Calendar.getInstance()
        (6 downTo 0).map { daysAgo ->
            val dayStart = Calendar.getInstance().apply {
                timeInMillis = todayCal.timeInMillis
                add(Calendar.DAY_OF_YEAR, -daysAgo)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val startMs = dayStart.timeInMillis
            val endMs = (dayStart.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }.timeInMillis
            val dayList = state.transactions.filter { it.occurredAtMillis in startMs until endMs }
            val exp = dayList.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents }
            val ref = dayList.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
            DailyBarPoint(
                shortDayLabel = dayFmt.format(Date(startMs)).take(3),
                amountCents = (exp - ref).coerceAtLeast(0L),
                isToday = daysAgo == 0
            )
        }
    }

    val moodTotals = remember(windowExpenses) {
        MoodTag.entries.map { mood ->
            val list = windowExpenses.filter { it.parsedMoodTag() == mood }
            Triple(mood, list.size, list.sumOf { it.amountCents })
        }
    }

    var chartRevealed by remember { mutableStateOf(lowStim) }
    LaunchedEffect(selectedWindow, lowStim, selectedMonthShortLabel) {
        chartRevealed = true
    }
    val sweepProgress by animateFloatAsState(
        targetValue = if (chartRevealed) 1f else 0f,
        animationSpec = tween(durationMillis = if (lowStim) 0 else 650),
        label = "embeddedDonutReveal"
    )

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        // Sleek Timeframe Pill Strip
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            SummaryWindow.entries.forEach { window ->
                val selected = selectedWindow == window
                val label = if (window == SummaryWindow.MONTH && !selectedMonthShortLabel.isNullOrBlank()) {
                    selectedMonthShortLabel
                } else {
                    window.label
                }
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = if (selected) {
                        MaterialTheme.colorScheme.primaryContainer
                    } else {
                        MaterialTheme.colorScheme.surface
                    },
                    border = BorderStroke(
                        width = 1.dp,
                        color = if (selected) {
                            MaterialTheme.colorScheme.primary.copy(alpha = 0.45f)
                        } else {
                            MaterialTheme.colorScheme.outlineVariant
                        }
                    ),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .clickable {
                            selectedWindow = window
                            highlightedCategory = null
                        }
                        .testTag("summary_window_${window.name.lowercase()}")
                ) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 10.dp)
                    ) {
                        Text(
                            text = label,
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                            color = if (selected) {
                                MaterialTheme.colorScheme.onPrimaryContainer
                            } else {
                                MaterialTheme.colorScheme.onSurfaceVariant
                            },
                            maxLines = 1,
                            softWrap = false,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }

        // Encouraging Narrative Hero Card
        EncouragingHeroCard(
            window = selectedWindow,
            windowLabelOverride = if (selectedWindow == SummaryWindow.MONTH) selectedMonthShortLabel else null,
            windowTotalCents = windowTotal,
            dailyAverageCents = dailyAverageCents,
            transactionCount = windowTransactions.size,
            monthlyBudgetCents = state.totalMonthlyBudgetCents ?: 0L,
            monthlyRemainingCents = state.remainingThisMonthCents,
            impulseSavedCents = state.profile.totalImpulseSavedCents
        )

        // Category Ring Chart with direct bridge back to Activity Log
        if (windowTransactions.isEmpty()) {
            EmptyCalmCard(
                icon = Icons.Rounded.Spa,
                title = "A Fresh, Peaceful Canvas",
                message = "Nothing logged in this timeframe yet — whenever you track a purchase, your breakdown will appear here.",
                action = {
                    Button(
                        onClick = onOpenQuickLog,
                        shape = RoundedCornerShape(16.dp),
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("summary_empty_log_button")
                    ) {
                        Text(stringResource(R.string.ui_log_transaction))
                    }
                }
            )
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SectionHeader(
                    title = "Where Your Energy Went",
                    subtitle = "Tap any category to inspect or jump to its entries"
                )
                GentleCategoryDonutCard(
                    slices = categorySlices,
                    totalAmountCents = windowTotal,
                    sweepProgress = sweepProgress,
                    highlightedName = highlightedCategory,
                    onSelectCategory = { name ->
                        highlightedCategory = if (highlightedCategory == name) null else name
                    },
                    onFilterCategoryInLog = onFilterCategoryInLog
                )
            }
        }

        // Weekly Gentle Money Story (Streaming AI Narrative)
        WeeklyGentleStoryCard(
            storyState = weeklyStoryState,
            onGenerateStory = onGenerateWeeklyStory
        )

        // Plan Ahead (Personal Forecast) navigation row
        if (onOpenForecast != null) {
            Surface(
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surface,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(22.dp))
                    .clickable(onClick = onOpenForecast)
                    .testTag("insights_forecast")
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 60.dp)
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
                            imageVector = Icons.Rounded.CalendarMonth,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.forecast_title),
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface
                        )
                        Text(
                            text = "Preview upcoming bills, cash flow, and planned items",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
        }

        // Tax-Aware Year-to-Date Summary Card
        if (state.profile.taxAwareEnabled || (state.ytdTaxDeductibleTotalCents ?: 0L) > 0L || (state.ytdPreTaxIncomeTotalCents ?: 0L) > 0L) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SectionHeader(
                    title = "Tax-Aware Summary (YTD)",
                    subtitle = "Flagged receipts and planning reserve"
                )
                TaxAwareSummaryCard(
                    state = state,
                    onExportTaxCsv = {
                        val taxCsv = CsvExportUtils.buildExpensesAndSavingsCsv(
                            transactions = state.transactions,
                            savingsGoals = state.savingsGoals,
                            periodLabel = "Tax Ready YTD",
                            taxSetAsideBasisPoints = state.profile.taxSetAsideBasisPoints
                        )
                        pendingCsvContent = taxCsv
                        createCsvLauncher.launch(CsvExportUtils.suggestedFileName("tax_ready_ytd"))
                    }
                )
            }
        }

        // Expandable Deep-Dive Charts & Patterns
        Surface(
            shape = RoundedCornerShape(22.dp),
            color = MaterialTheme.colorScheme.surface,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(22.dp))
                .clickable { showDeepDiveCharts = !showDeepDiveCharts }
                .testTag("insights_toggle_deep_dive")
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 56.dp)
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (showDeepDiveCharts) "Hide Deeper Trends & Patterns" else "Deeper Trends & Patterns",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "Monthly trend · 7-day rhythm · Mood mix · ADHD patterns",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Icon(
                    imageVector = if (showDeepDiveCharts) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }

        if (showDeepDiveCharts) {
            if (state.adhdPatterns.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SectionHeader(
                        title = "Gentle ADHD Patterns",
                        subtitle = "On-device observations — curiosity, never guilt"
                    )
                    AdhdPatternsCard(patterns = state.adhdPatterns)
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SectionHeader(
                    title = "Monthly Spending Trend",
                    subtitle = "6M / 12M spending flow"
                )
                MonthlySpendingTrendCard(
                    transactions = state.transactions,
                    monthlyBudgetCents = state.totalMonthlyBudgetCents ?: 0L,
                    lowStimMode = lowStim
                )
            }

            if (windowTransactions.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SectionHeader(
                        title = "Your 7-Day Rhythm",
                        subtitle = "Natural ups and downs are normal"
                    )
                    CalmWeeklyRhythmCard(
                        points = dailyBars,
                        gentleDailyPaceCents = state.safeToSpendTodayCents,
                        revealProgress = sweepProgress
                    )
                }

                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SectionHeader(
                        title = "How Spending Felt",
                        subtitle = "Curiosity beats guilt"
                    )
                    MoodBalanceCard(
                        moodTotals = moodTotals,
                        windowTotalCents = windowTotal
                    )
                }
            }

            GentleWinsCard(
                state = state,
                windowCount = windowTransactions.size
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SpendingSummaryScreen(
    state: KindBudgetUiState.Ready,
    weeklyStoryState: AiTextState,
    onGenerateWeeklyStory: () -> Unit,
    onBack: () -> Unit,
    onOpenQuickLog: () -> Unit,
    modifier: Modifier = Modifier,
    onShowMessage: (String) -> Unit = {},
    showBackButton: Boolean = true,
    onOpenForecast: (() -> Unit)? = null
) {
    BackHandler(enabled = showBackButton, onBack = onBack)

    val context = LocalContext.current
    val extended = LocalKindBudgetColors.current
    val lowStim = state.profile.lowStimMode
    var selectedWindow by remember { mutableStateOf(SummaryWindow.MONTH) }
    var highlightedCategory by remember { mutableStateOf<String?>(null) }
    var showExportDialog by remember { mutableStateOf(false) }
    var pendingCsvContent by remember { mutableStateOf<String?>(null) }
    var showDeepDiveCharts by rememberSaveable(state.profile.userId) { mutableStateOf(false) }

    val createCsvLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("text/csv")
    ) { uri ->
        val content = pendingCsvContent
        pendingCsvContent = null
        if (uri != null && content != null) {
            val ok = CsvExportUtils.writeCsvToUri(context, uri, content)
            onShowMessage(if (ok) "Saved KindBudget CSV export!" else "Couldn't write the CSV file.")
        }
    }

    // Calming botanical chart palette — zero alarming red tones
    val chartPalette = listOf(
        MaterialTheme.colorScheme.primary,
        extended.sparkGold,
        extended.shieldLavender,
        MaterialTheme.colorScheme.secondary,
        MaterialTheme.colorScheme.primary.copy(alpha = 0.62f),
        extended.shieldLavender.copy(alpha = 0.65f)
    )

    val windowTransactions = remember(state.transactions, selectedWindow) {
        val now = System.currentTimeMillis()
        when (selectedWindow) {
            SummaryWindow.WEEK -> {
                val cal = Calendar.getInstance().apply {
                    timeInMillis = now
                    add(Calendar.DAY_OF_YEAR, -6)
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                state.transactions.filter { it.occurredAtMillis >= cal.timeInMillis }
            }
            SummaryWindow.MONTH -> state.thisMonthTransactions
            SummaryWindow.ALL -> state.transactions
        }
    }

    val windowExpenses = remember(windowTransactions) {
        windowTransactions.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }
    }
    val windowRefunds = remember(windowTransactions) {
        windowTransactions.filter { it.parsedEntryType() == TransactionEntryType.REFUND }
    }
    val windowTotal = remember(windowExpenses, windowRefunds) {
        (windowExpenses.sumOf { it.amountCents } - windowRefunds.sumOf { it.amountCents }).coerceAtLeast(0L)
    }
    val dayDivisor = remember(selectedWindow, windowTransactions) {
        when (selectedWindow) {
            SummaryWindow.WEEK -> 7
            SummaryWindow.MONTH -> Calendar.getInstance().get(Calendar.DAY_OF_MONTH).coerceAtLeast(1)
            SummaryWindow.ALL -> {
                val oldest = windowTransactions.minOfOrNull { it.occurredAtMillis } ?: System.currentTimeMillis()
                val diffDays = localDayDifference(startOfLocalDayMillis(oldest), startOfLocalDayMillis(System.currentTimeMillis())) + 1
                diffDays.coerceAtLeast(1)
            }
        }
    }
    val dailyAverageCents = if (dayDivisor > 0) windowTotal / dayDivisor else 0L

    // Category slices for gentle donut chart (net of refunds, excluding income)
    val categorySlices = remember(windowTransactions, state.budgets, chartPalette) {
        val grouped = windowTransactions
            .filter {
                val type = it.parsedEntryType()
                type == TransactionEntryType.EXPENSE || type == TransactionEntryType.REFUND
            }
            .groupBy { it.categoryName.ifBlank { "General" } }
            .mapValues { (_, list) ->
                val exp = list.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents }
                val ref = list.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
                (exp - ref).coerceAtLeast(0L)
            }
            .filterValues { it > 0L }
            .entries
            .sortedByDescending { it.value }
        val total = grouped.sumOf { it.value }.coerceAtLeast(1L)
        grouped.mapIndexed { idx, entry ->
            val matchingLimit = state.budgets.firstOrNull {
                it.name.equals(entry.key, ignoreCase = true)
            }?.monthlyLimitCents
            CategorySlice(
                name = entry.key,
                amountCents = entry.value,
                share = (entry.value.toFloat() / total.toFloat()).coerceIn(0f, 1f),
                limitCents = matchingLimit,
                color = chartPalette[idx % chartPalette.size]
            )
        }
    }

    // 7-day calm rhythm bars (net expenses)
    val dailyBars = remember(state.transactions) {
        val dayFmt = SimpleDateFormat("EEE", Locale.getDefault())
        val todayCal = Calendar.getInstance()
        (6 downTo 0).map { daysAgo ->
            val dayStart = Calendar.getInstance().apply {
                timeInMillis = todayCal.timeInMillis
                add(Calendar.DAY_OF_YEAR, -daysAgo)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val startMs = dayStart.timeInMillis
            val endMs = (dayStart.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }.timeInMillis
            val dayList = state.transactions.filter { it.occurredAtMillis in startMs until endMs }
            val exp = dayList.filter { it.parsedEntryType() == TransactionEntryType.EXPENSE }.sumOf { it.amountCents }
            val ref = dayList.filter { it.parsedEntryType() == TransactionEntryType.REFUND }.sumOf { it.amountCents }
            DailyBarPoint(
                shortDayLabel = dayFmt.format(Date(startMs)).take(3),
                amountCents = (exp - ref).coerceAtLeast(0L),
                isToday = daysAgo == 0
            )
        }
    }

    // Mood & intention breakdown (expenses only)
    val moodTotals = remember(windowExpenses) {
        MoodTag.entries.map { mood ->
            val list = windowExpenses.filter { it.parsedMoodTag() == mood }
            Triple(mood, list.size, list.sumOf { it.amountCents })
        }
    }

    var chartRevealed by remember { mutableStateOf(lowStim) }
    LaunchedEffect(selectedWindow, lowStim) {
        chartRevealed = true
    }
    val sweepProgress by animateFloatAsState(
        targetValue = if (chartRevealed) 1f else 0f,
        animationSpec = tween(durationMillis = if (lowStim) 0 else 650),
        label = "donutReveal"
    )

    val summaryContent: @Composable (Modifier) -> Unit = { contentModifier ->
        Box(modifier = contentModifier.fillMaxSize()) {
            LazyColumn(
                modifier = Modifier
                    .widthIn(max = 780.dp)
                    .fillMaxSize()
                    .align(Alignment.TopCenter),
                contentPadding = PaddingValues(
                    start = 20.dp,
                    end = 20.dp,
                    top = if (showBackButton) 8.dp else 14.dp,
                    bottom = if (showBackButton) 48.dp else 104.dp
                ),
                verticalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                if (!showBackButton) {
                    item {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = stringResource(R.string.personal_nav_insights),
                                style = MaterialTheme.typography.headlineLarge,
                                color = MaterialTheme.colorScheme.onBackground,
                                modifier = Modifier.weight(1f)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            OutlinedButton(
                                onClick = { showExportDialog = true },
                                shape = RoundedCornerShape(16.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .testTag("insights_export_csv_button")
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Download,
                                    contentDescription = null,
                                    modifier = Modifier.size(18.dp)
                                )
                                Spacer(modifier = Modifier.width(4.dp))
                                Text(stringResource(R.string.ui_csv), maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }

                // Forecasts stay out of the retrospective charts and open on demand.
                if (onOpenForecast != null) item(key = "plan_ahead") {
                    OutlinedButton(onClick = onOpenForecast,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("insights_forecast")) {
                        Text(stringResource(R.string.forecast_title))
                    }
                }

                // Timeframe Switcher
                item {
                    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                        SummaryWindow.entries.forEachIndexed { index, window ->
                            SegmentedButton(
                                selected = selectedWindow == window,
                                onClick = {
                                    selectedWindow = window
                                    highlightedCategory = null
                                },
                                shape = SegmentedButtonDefaults.itemShape(
                                    index = index,
                                    count = SummaryWindow.entries.size
                                ),
                                modifier = Modifier.testTag("summary_window_${window.name.lowercase()}")
                            ) {
                                Text(window.label)
                            }
                        }
                    }
                }

                // Encouraging Narrative Hero Card
                item {
                    EncouragingHeroCard(
                        window = selectedWindow,
                        windowTotalCents = windowTotal,
                        dailyAverageCents = dailyAverageCents,
                        transactionCount = windowTransactions.size,
                        monthlyBudgetCents = state.totalMonthlyBudgetCents ?: 0L,
                        monthlyRemainingCents = state.remainingThisMonthCents,
                        impulseSavedCents = state.profile.totalImpulseSavedCents
                    )
                }

                // Weekly Gentle Money Story (Streaming AI Narrative)
                item {
                    WeeklyGentleStoryCard(
                        storyState = weeklyStoryState,
                        onGenerateStory = onGenerateWeeklyStory
                    )
                }

                if (windowTransactions.isEmpty()) {
                    item {
                        EmptyCalmCard(
                            icon = Icons.Rounded.Spa,
                            title = "A Fresh, Peaceful Canvas",
                            message = "Nothing logged in this timeframe yet — whenever you track a purchase, your charts will bloom here.",
                            action = {
                                Button(
                                    onClick = onOpenQuickLog,
                                    shape = RoundedCornerShape(18.dp),
                                    modifier = Modifier
                                        .height(48.dp)
                                        .testTag("summary_empty_log_button")
                                ) {
                                    Text(stringResource(R.string.ui_log_moment_15_sparks))
                                }
                            }
                        )
                    }
                } else {
                    // Gentle Ring Chart: Where Your Energy Went (immediately visible above the fold)
                    item {
                        SectionHeader(
                            title = "Where Your Energy Went",
                            subtitle = "Tap any bucket for a gentle breakdown"
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        GentleCategoryDonutCard(
                            slices = categorySlices,
                            totalAmountCents = windowTotal,
                            sweepProgress = sweepProgress,
                            highlightedName = highlightedCategory,
                            onSelectCategory = { name ->
                                highlightedCategory = if (highlightedCategory == name) null else name
                            }
                        )
                    }
                }

                // Tax-Aware Year-to-Date Summary Card (kept directly accessible when active)
                if (state.profile.taxAwareEnabled || (state.ytdTaxDeductibleTotalCents ?: 0L) > 0L || (state.ytdPreTaxIncomeTotalCents ?: 0L) > 0L) {
                    item {
                        SectionHeader(
                            title = "Tax-Aware Summary (YTD)",
                            subtitle = "Flagged receipts and planning reserve"
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        TaxAwareSummaryCard(
                            state = state,
                            onExportTaxCsv = {
                                val taxCsv = CsvExportUtils.buildExpensesAndSavingsCsv(
                                    transactions = state.transactions,
                                    savingsGoals = state.savingsGoals,
                                    periodLabel = "Tax Ready YTD",
                                    taxSetAsideBasisPoints = state.profile.taxSetAsideBasisPoints
                                )
                                pendingCsvContent = taxCsv
                                createCsvLauncher.launch(CsvExportUtils.suggestedFileName("tax_ready_ytd"))
                            }
                        )
                    }
                }

                // Decluttered expandable drawer for deeper trends, 7-day rhythm, mood mix & patterns
                item {
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(20.dp))
                            .clickable { showDeepDiveCharts = !showDeepDiveCharts }
                            .testTag("insights_toggle_deep_dive")
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 54.dp)
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = if (showDeepDiveCharts) "Hide More Charts & Patterns" else "More Charts & Patterns",
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = "Monthly trend · 7-day rhythm · Mood mix · ADHD patterns",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            Icon(
                                imageVector = if (showDeepDiveCharts) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }

                if (showDeepDiveCharts) {
                    if (state.adhdPatterns.isNotEmpty()) {
                        item {
                            SectionHeader(
                                title = "Gentle ADHD Patterns",
                                subtitle = "On-device observations — curiosity, never guilt"
                            )
                            Spacer(modifier = Modifier.height(10.dp))
                            AdhdPatternsCard(patterns = state.adhdPatterns)
                        }
                    }

                    item {
                        SectionHeader(
                            title = "Monthly Spending Trend",
                            subtitle = "6M / 12M spending flow"
                        )
                        Spacer(modifier = Modifier.height(10.dp))
                        MonthlySpendingTrendCard(
                            transactions = state.transactions,
                            monthlyBudgetCents = state.totalMonthlyBudgetCents ?: 0L,
                            lowStimMode = lowStim
                        )
                    }

                    if (windowTransactions.isNotEmpty()) {
                        item {
                            SectionHeader(
                                title = "Your 7-Day Rhythm",
                                subtitle = "Natural ups and downs are normal"
                            )
                            Spacer(modifier = Modifier.height(10.dp))
                            CalmWeeklyRhythmCard(
                                points = dailyBars,
                                gentleDailyPaceCents = state.safeToSpendTodayCents,
                                revealProgress = sweepProgress
                            )
                        }

                        item {
                            SectionHeader(
                                title = "How Spending Felt",
                                subtitle = "Curiosity beats guilt"
                            )
                            Spacer(modifier = Modifier.height(10.dp))
                            MoodBalanceCard(
                                moodTotals = moodTotals,
                                windowTotalCents = windowTotal
                            )
                        }
                    }

                    item {
                        GentleWinsCard(
                            state = state,
                            windowCount = windowTransactions.size
                        )
                    }
                }
            }
        }
    }

    if (showBackButton) {
        Scaffold(
            modifier = modifier.fillMaxSize(),
            containerColor = MaterialTheme.colorScheme.background,
            topBar = {
                TopAppBar(
                    title = { Text(stringResource(R.string.ui_gentle_insights)) },
                    navigationIcon = {
                        IconButton(
                            onClick = onBack,
                            modifier = Modifier.testTag("summary_back_button")
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                                contentDescription = "Back"
                            )
                        }
                    },
                    actions = {
                        IconButton(
                            onClick = { showExportDialog = true },
                            modifier = Modifier.testTag("insights_topbar_export_csv_button")
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Download,
                                contentDescription = "Export CSV"
                            )
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background
                    )
                )
            }
        ) { innerPadding ->
            summaryContent(Modifier.padding(innerPadding))
        }
    } else {
        summaryContent(modifier)
    }

    if (showExportDialog) {
        val csvText = remember(windowTransactions, state.savingsGoals, selectedWindow, state.profile.taxSetAsideBasisPoints) {
            CsvExportUtils.buildExpensesAndSavingsCsv(
                transactions = windowTransactions,
                savingsGoals = state.savingsGoals,
                periodLabel = selectedWindow.label,
                taxSetAsideBasisPoints = state.profile.taxSetAsideBasisPoints
            )
        }
        AlertDialog(
            onDismissRequest = { showExportDialog = false },
            title = { Text("Export ${selectedWindow.label} CSV") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = "Export your ${selectedWindow.label.lowercase()} expenses and savings jars cleanly with zero storage permissions.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    FilledTonalButton(
                        onClick = {
                            showExportDialog = false
                            pendingCsvContent = csvText
                            createCsvLauncher.launch(CsvExportUtils.suggestedFileName(selectedWindow.label))
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.ui_save_csv_file), maxLines = 1, softWrap = false)
                    }
                    OutlinedButton(
                        onClick = {
                            showExportDialog = false
                            CsvExportUtils.shareCsvText(
                                context = context,
                                title = "KindBudget — ${selectedWindow.label}",
                                csvContent = csvText
                            )
                        },
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                    ) {
                        Icon(Icons.Rounded.Share, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.ui_share_csv), maxLines = 1, softWrap = false)
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { showExportDialog = false }) { Text(stringResource(R.string.ui_close)) }
            }
        )
    }
}

@Composable
private fun EncouragingHeroCard(
    window: SummaryWindow,
    windowTotalCents: Long,
    dailyAverageCents: Long,
    transactionCount: Int,
    monthlyBudgetCents: Long?,
    monthlyRemainingCents: Long?,
    impulseSavedCents: Long,
    windowLabelOverride: String? = null
) {
    val extended = LocalKindBudgetColors.current
    val displayLabel = windowLabelOverride?.takeIf { it.isNotBlank() } ?: window.label
    val headline = when {
        transactionCount == 0 -> "Showing up to check in is already a win."
        window == SummaryWindow.MONTH && (monthlyRemainingCents ?: Long.MIN_VALUE) >= 0L ->
            "You're moving through the month with calm balance."
        window == SummaryWindow.MONTH && (monthlyRemainingCents ?: Long.MAX_VALUE) < 0L ->
            "Spending ran a little higher — and looking kindly at it helps you steer."
        else -> "Every tracked moment gives your brain clearer footing."
    }

    val subNote = when {
        transactionCount == 0 -> "No pressure — your summary fills in gently as you log."
        window == SummaryWindow.MONTH && (monthlyBudgetCents ?: 0L) > 0L && (monthlyRemainingCents ?: Long.MIN_VALUE) >= 0L ->
            "${formatCurrency(monthlyRemainingCents ?: 0L)} of gentle room left in your ${formatCurrency(monthlyBudgetCents ?: 0L, false)} plan."
        window == SummaryWindow.MONTH && (monthlyRemainingCents ?: Long.MAX_VALUE) < 0L ->
            "Shifted ${formatCurrency(abs(monthlyRemainingCents ?: 0L))} past your initial target — you can tweak buckets anytime."
        else -> "Averaging ${formatCurrency(dailyAverageCents)} per day across $transactionCount logged moment${if (transactionCount == 1) "" else "s"}."
    }

    Surface(
        shape = RoundedCornerShape(26.dp),
        color = Color.Transparent,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("summary_hero_card")
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.linearGradient(
                        colors = listOf(
                            MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.65f),
                            MaterialTheme.colorScheme.surface
                        )
                    )
                )
                .padding(20.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Spa,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(17.dp)
                        )
                    }
                    Text(
                        text = "${displayLabel.uppercase()} CHECK-IN",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary
                    )
                }

                Text(
                    text = headline,
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface
                )

                Row(
                    verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(
                        text = formatCurrency(windowTotalCents),
                        style = MaterialTheme.typography.displayMedium,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                    if (transactionCount > 0) {
                        Text(
                            text = "${formatCurrency(dailyAverageCents)} / day avg",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(bottom = 6.dp)
                        )
                    }
                }

                Text(
                    text = subNote,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )

                if (impulseSavedCents > 0L) {
                    Surface(
                        shape = RoundedCornerShape(14.dp),
                        color = extended.sparkGoldContainer
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.VerifiedUser,
                                contentDescription = null,
                                tint = extended.sparkGold,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = "Plus ${formatCurrency(impulseSavedCents)} kept safe by Impulse Shield!",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = extended.onSparkGoldContainer
                            )
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun GentleCategoryDonutCard(
    slices: List<CategorySlice>,
    totalAmountCents: Long,
    sweepProgress: Float,
    highlightedName: String?,
    onSelectCategory: (String) -> Unit,
    onFilterCategoryInLog: ((String) -> Unit)? = null
) {
    val activeSlice = slices.firstOrNull { it.name == highlightedName }
    val trackColor = MaterialTheme.colorScheme.surfaceVariant

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(
                modifier = Modifier.size(196.dp),
                contentAlignment = Alignment.Center
            ) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val strokePx = 22.dp.toPx()
                    val inset = strokePx / 2f + 4.dp.toPx()
                    val arcSize = Size(size.width - inset * 2f, size.height - inset * 2f)
                    val topLeft = Offset(inset, inset)

                    drawArc(
                        color = trackColor,
                        startAngle = 0f,
                        sweepAngle = 360f,
                        useCenter = false,
                        topLeft = topLeft,
                        size = arcSize,
                        style = Stroke(width = strokePx)
                    )

                    var startAngle = -90f
                    val gapDegrees = if (slices.size > 1) 5f else 0f
                    slices.forEach { slice ->
                        val rawSweep = (slice.share * 360f) * sweepProgress
                        val sweep = (rawSweep - gapDegrees).coerceAtLeast(if (rawSweep > 1f) 2f else 0f)
                        val isDimmed = highlightedName != null && highlightedName != slice.name
                        val alpha = if (isDimmed) 0.28f else 1f
                        val width = if (highlightedName == slice.name) strokePx * 1.15f else strokePx
                        if (sweep > 0f) {
                            drawArc(
                                color = slice.color.copy(alpha = alpha),
                                startAngle = startAngle,
                                sweepAngle = sweep,
                                useCenter = false,
                                topLeft = topLeft,
                                size = arcSize,
                                style = Stroke(width = width, cap = StrokeCap.Round)
                            )
                        }
                        startAngle += rawSweep
                    }
                }

                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier.padding(horizontal = 24.dp)
                ) {
                    Text(
                        text = activeSlice?.name ?: "Total",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = formatCurrency(activeSlice?.amountCents ?: totalAmountCents),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                    if (activeSlice != null) {
                        Text(
                            text = "${(activeSlice.share * 100f).toInt()}% of total",
                            style = MaterialTheme.typography.labelSmall,
                            color = activeSlice.color,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(16.dp))

            // Interactive Legend Chips
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                slices.forEach { slice ->
                    val selected = highlightedName == slice.name
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = if (selected) {
                            slice.color.copy(alpha = 0.16f)
                        } else {
                            MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f)
                        },
                        modifier = Modifier
                            .clip(RoundedCornerShape(16.dp))
                            .clickable { onSelectCategory(slice.name) }
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(10.dp)
                                    .clip(CircleShape)
                                    .background(slice.color)
                            )
                            Text(
                                text = "${slice.name} • ${formatCurrency(slice.amountCents, false)}",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                        }
                    }
                }
            }

            // Gentle reflection when a slice is tapped
            activeSlice?.let { slice ->
                Spacer(modifier = Modifier.height(12.dp))
                val note = when {
                    slice.limitCents == null -> "${slice.name} represents ${(slice.share * 100f).toInt()}% of your spending here."
                    slice.amountCents <= (slice.limitCents * 4L) / 5L ->
                        "Plenty of cozy breathing room — ${formatCurrency(slice.limitCents - slice.amountCents)} under your ${formatCurrency(slice.limitCents, false)} target."
                    slice.amountCents <= slice.limitCents ->
                        "Right near your ${formatCurrency(slice.limitCents, false)} bucket target — steady pacing!"
                    else ->
                        "Shifted ${formatCurrency(slice.amountCents - slice.limitCents)} past your initial bucket — totally okay to rebalance next month."
                }
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f),
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column(
                        modifier = Modifier.padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = note,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface
                        )
                        if (onFilterCategoryInLog != null) {
                            FilledTonalButton(
                                onClick = { onFilterCategoryInLog(slice.name) },
                                shape = RoundedCornerShape(14.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 48.dp)
                                    .testTag("insights_filter_log_category")
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.ReceiptLong,
                                    contentDescription = null,
                                    modifier = Modifier.size(16.dp)
                                )
                                Spacer(modifier = Modifier.width(6.dp))
                                Text(
                                    text = "View ${slice.name} in Log",
                                    maxLines = 1,
                                    softWrap = false,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CalmWeeklyRhythmCard(
    points: List<DailyBarPoint>,
    gentleDailyPaceCents: Long?,
    revealProgress: Float
) {
    val extended = LocalKindBudgetColors.current
    val maxVal = maxOf(
        points.maxOfOrNull { it.amountCents } ?: 0L,
        gentleDailyPaceCents ?: 0L,
        2_000L
    )
    val calmBarColor = MaterialTheme.colorScheme.primary
    val higherDayColor = extended.sparkGold
    val todayBarColor = extended.shieldLavender
    val guideColor = MaterialTheme.colorScheme.outline

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(20.dp)) {
            Canvas(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(148.dp)
            ) {
                val topPad = 14.dp.toPx()
                val bottomPad = 6.dp.toPx()
                val usableHeight = (size.height - topPad - bottomPad).coerceAtLeast(1f)

                // Soft dashed daily pace guide line
                if ((gentleDailyPaceCents ?: 0L) > 0L) {
                    val paceY = topPad + usableHeight * (1f - ((gentleDailyPaceCents ?: 0L).toDouble() / maxVal.toDouble()).toFloat().coerceIn(0f, 1f))
                    drawLine(
                        color = guideColor.copy(alpha = 0.65f),
                        start = Offset(0f, paceY),
                        end = Offset(size.width, paceY),
                        strokeWidth = 1.5.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 10f))
                    )
                }

                val slotWidth = size.width / points.size.toFloat()
                val barWidth = (slotWidth * 0.46f).coerceAtMost(28.dp.toPx())
                val corner = CornerRadius(barWidth / 2f, barWidth / 2f)

                points.forEachIndexed { index, point ->
                    val centerX = slotWidth * index + slotWidth / 2f
                    val trackLeft = centerX - barWidth / 2f

                    // Subtle full-height pill track
                    drawRoundRect(
                        color = guideColor.copy(alpha = 0.16f),
                        topLeft = Offset(trackLeft, topPad),
                        size = Size(barWidth, usableHeight),
                        cornerRadius = corner
                    )

                    if (point.amountCents > 0L) {
                        val heightRatio = ((point.amountCents.toDouble() / maxVal.toDouble()).toFloat().coerceIn(0.06f, 1f)) * revealProgress
                        val barH = (usableHeight * heightRatio).coerceAtLeast(8.dp.toPx())
                        val barTop = topPad + (usableHeight - barH)
                        val fillColor = when {
                            point.isToday -> todayBarColor
                            (gentleDailyPaceCents ?: 0L) > 0L && point.amountCents > ((gentleDailyPaceCents ?: 0L) * 5L) / 4L -> higherDayColor
                            else -> calmBarColor
                        }
                        drawRoundRect(
                            color = fillColor,
                            topLeft = Offset(trackLeft, barTop),
                            size = Size(barWidth, barH),
                            cornerRadius = corner
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(8.dp))
            Row(modifier = Modifier.fillMaxWidth()) {
                points.forEach { point ->
                    Column(
                        modifier = Modifier.weight(1f),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Text(
                            text = point.shortDayLabel,
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = if (point.isToday) FontWeight.Bold else FontWeight.Medium,
                            color = if (point.isToday) extended.shieldLavender else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Text(
                            text = if (point.amountCents > 0L) formatCurrency(point.amountCents, false) else "—",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
            Row(
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                LegendDot(color = calmBarColor, label = "Steady day")
                LegendDot(color = higherDayColor, label = "Higher day (normal!)")
                LegendDot(color = todayBarColor, label = "Today")
            }
        }
    }
}

@Composable
private fun LegendDot(color: Color, label: String) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Box(
            modifier = Modifier
                .size(8.dp)
                .clip(CircleShape)
                .background(color)
        )
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun MoodBalanceCard(
    moodTotals: List<Triple<MoodTag, Int, Long>>,
    windowTotalCents: Long
) {
    val extended = LocalKindBudgetColors.current
    val safeTotal = windowTotalCents.coerceAtLeast(1L)

    fun colorForMood(mood: MoodTag): Color = when (mood) {
        MoodTag.PLANNED -> extended.sparkGold // replaced below with scheme primary
        MoodTag.ESSENTIAL -> extended.sparkGold
        MoodTag.TREAT -> extended.sparkGold
        MoodTag.IMPULSE -> extended.shieldLavender
    }

    val moodColors = mapOf(
        MoodTag.PLANNED to MaterialTheme.colorScheme.primary,
        MoodTag.ESSENTIAL to MaterialTheme.colorScheme.primary.copy(alpha = 0.55f),
        MoodTag.TREAT to extended.sparkGold,
        MoodTag.IMPULSE to extended.shieldLavender
    )

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Soft Horizontal Stacked Bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(14.dp)
                    .clip(RoundedCornerShape(7.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                moodTotals.filter { it.third > 0L }.forEach { (mood, _, amt) ->
                    val weight = (amt.toFloat() / safeTotal.toFloat()).coerceAtLeast(0.04f)
                    Box(
                        modifier = Modifier
                            .weight(weight)
                            .height(14.dp)
                            .background(moodColors[mood] ?: colorForMood(mood))
                    )
                }
            }

            moodTotals.forEach { (mood, count, amt) ->
                val color = moodColors[mood] ?: MaterialTheme.colorScheme.primary
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(12.dp)
                                .clip(CircleShape)
                                .background(color)
                        )
                        Column {
                            Text(
                                text = "${mood.localizedLabel()} ($count)",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            Text(
                                text = mood.gentleHint,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                    Text(
                        text = formatCurrency(amt),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                }
            }
        }
    }
}

@Composable
private fun GentleWinsCard(
    state: KindBudgetUiState.Ready,
    windowCount: Int
) {
    val extended = LocalKindBudgetColors.current
    val wins = buildList {
        add("You showed up to review your money kindly — that's one of the hardest ADHD habits to build.")
        if (windowCount > 0) {
            add("You logged $windowCount spending moment${if (windowCount == 1) "" else "s"} — clarity shrinks financial anxiety.")
        }
        if (state.profile.totalImpulseSavedCents > 0L) {
            add("Your Impulse Shield protected ${formatCurrency(state.profile.totalImpulseSavedCents)} for Future You!")
        } else if (state.activeCoolingItems.isNotEmpty()) {
            add("${state.activeCoolingItems.size} purchase${if (state.activeCoolingItems.size == 1) " is" else "s are"} calmly cooling in your Impulse Shield right now.")
        }
        if ((state.totalSavedAcrossJarsCents ?: 0L) > 0L) {
            add("You've grown ${formatCurrency(state.totalSavedAcrossJarsCents ?: 0L)} across your Savings Jars.")
        }
        if (state.profile.totalTokensEarned > 0L) {
            add("You've earned ${state.profile.totalTokensEarned} lifetime Spark Tokens (${state.profile.levelTitle()})!")
        }
    }.take(3)

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = extended.sparkGoldContainer.copy(alpha = 0.72f),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.AutoAwesome,
                    contentDescription = null,
                    tint = extended.sparkGold,
                    modifier = Modifier.size(20.dp)
                )
                Text(
                    text = "Celebrate Your Wins",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = extended.onSparkGoldContainer
                )
            }
            wins.forEach { win ->
                Row(
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Favorite,
                        contentDescription = null,
                        tint = extended.sparkGold,
                        modifier = Modifier
                            .padding(top = 3.dp)
                            .size(14.dp)
                    )
                    Text(
                        text = win,
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onSparkGoldContainer
                    )
                }
            }
        }
    }
}

@Composable
private fun WeeklyGentleStoryCard(
    storyState: AiTextState,
    onGenerateStory: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 2.dp,
        modifier = Modifier
            .fillMaxWidth()
            .testTag("weekly_story_card")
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
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(CircleShape)
                            .background(extended.shieldLavenderContainer),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.AutoAwesome,
                            contentDescription = null,
                            tint = extended.shieldLavender,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                    Column {
                        Text(
                            text = "Weekly Gentle Money Story",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold
                        )
                        Text(
                            text = "A 3-sentence shame-free recap & 1 tiny focus",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                if (storyState is AiTextState.Success) {
                    TextButton(
                        onClick = onGenerateStory,
                        modifier = Modifier.heightIn(min = 48.dp)
                    ) {
                        Text(stringResource(R.string.ui_refresh), maxLines = 1, softWrap = false)
                    }
                }
            }

            when (storyState) {
                AiTextState.Idle -> {
                    FilledTonalButton(
                        onClick = onGenerateStory,
                        shape = RoundedCornerShape(16.dp),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp)
                            .testTag("weekly_story_generate_button")
                    ) {
                        Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = "Write My Weekly Story",
                            maxLines = 1,
                            softWrap = false,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
                AiTextState.Loading -> {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.padding(vertical = 6.dp)
                    ) {
                        CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                        Text(
                            text = "Weaving your gentle weekly story...",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                }
                is AiTextState.Streaming -> {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = storyState.text,
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            CircularProgressIndicator(modifier = Modifier.size(14.dp), strokeWidth = 1.5.dp)
                        }
                    }
                }
                is AiTextState.Success -> {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.45f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(
                            text = storyState.text,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.padding(14.dp)
                        )
                    }
                }
                is AiTextState.Error -> {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = extended.gentleAlertContainer,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier.padding(12.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = storyState.message,
                                style = MaterialTheme.typography.bodySmall,
                                color = extended.onGentleAlertContainer
                            )
                            OutlinedButton(
                                onClick = onGenerateStory,
                                modifier = Modifier.heightIn(min = 48.dp)
                            ) {
                                Text(stringResource(R.string.ui_try_again), maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun AdhdPatternsCard(
    patterns: List<AdhdSpendingPattern>
) {
    val extended = LocalKindBudgetColors.current
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        patterns.forEach { pattern ->
            val icon = when (pattern.kind) {
                AdhdPatternKind.LATE_NIGHT -> Icons.Rounded.Bedtime
                AdhdPatternKind.WEEKEND_DRIFT -> Icons.Rounded.CalendarMonth
                AdhdPatternKind.DOPAMINE_DRIPS -> Icons.Rounded.LocalCafe
                AdhdPatternKind.RECURRING_DRAIN -> Icons.Rounded.Repeat
                AdhdPatternKind.TAX_READY -> Icons.Rounded.AccountBalance
            }
            val accentBg = when (pattern.kind) {
                AdhdPatternKind.LATE_NIGHT -> extended.shieldLavenderContainer
                AdhdPatternKind.TAX_READY -> extended.sparkGoldContainer
                else -> MaterialTheme.colorScheme.primaryContainer
            }
            val accentFg = when (pattern.kind) {
                AdhdPatternKind.LATE_NIGHT -> extended.shieldLavender
                AdhdPatternKind.TAX_READY -> extended.sparkGold
                else -> MaterialTheme.colorScheme.primary
            }

            Surface(
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surface,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("adhd_pattern_card_${pattern.id}")
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(CircleShape)
                                .background(accentBg),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = icon,
                                contentDescription = null,
                                tint = accentFg,
                                modifier = Modifier.size(19.dp)
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = pattern.title,
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            Text(
                                text = pattern.headlineMetric,
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.SemiBold,
                                color = accentFg
                            )
                        }
                    }
                    Text(
                        text = pattern.gentleInsight,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Surface(
                        shape = RoundedCornerShape(12.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(
                            text = "Tiny idea: ${pattern.tinyIdea}",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TaxAwareSummaryCard(
    state: KindBudgetUiState.Ready,
    onExportTaxCsv: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, extended.sparkGold.copy(alpha = 0.35f)),
        modifier = Modifier
            .fillMaxWidth()
            .testTag("insights_tax_summary_card")
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = extended.sparkGoldContainer.copy(alpha = 0.7f),
                    modifier = Modifier.weight(1f)
                ) {
                    Column(modifier = Modifier.padding(12.dp)) {
                        Text(
                            text = "YTD flagged receipts",
                            style = MaterialTheme.typography.labelSmall,
                            color = extended.onSparkGoldContainer
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = formatCurrency(state.ytdTaxDeductibleTotalCents ?: 0L),
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.Bold,
                            color = extended.onSparkGoldContainer
                        )
                        Text(
                            text = "${state.ytdTaxDeductibleTransactions.size} tagged items",
                            style = MaterialTheme.typography.labelSmall,
                            color = extended.onSparkGoldContainer.copy(alpha = 0.8f)
                        )
                    }
                }
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.7f),
                    modifier = Modifier.weight(1f)
                ) {
                    Column(modifier = Modifier.padding(12.dp)) {
                        Text(
                            text = "Est. Tax Reserve (${state.profile.taxSetAsideBasisPoints / 100.0}%)",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onPrimaryContainer,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = formatCurrency(state.ytdEstimatedTaxReserveCents ?: 0L),
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onPrimaryContainer
                        )
                        Text(
                            text = "from ${formatCurrency(state.ytdPreTaxIncomeTotalCents ?: 0L, false)} pre-tax",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.8f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            if (state.ytdDeductibleByCategoryCents.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = "Top tax-review categories",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    state.ytdDeductibleByCategoryCents.entries.take(4).forEach { (cat, total) ->
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = cat,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            Text(
                                text = formatCurrency(total),
                                style = MaterialTheme.typography.bodySmall,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.primary
                            )
                        }
                    }
                }
            }

            FilledTonalButton(
                onClick = onExportTaxCsv,
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .testTag("export_tax_ready_csv_button")
            ) {
                Icon(Icons.Rounded.Download, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.ui_export_tax_ready_csv), maxLines = 1, softWrap = false)
            }
        }
    }
}
