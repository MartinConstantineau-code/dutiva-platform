package com.example.ui.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ShowChart
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.SpendTransaction
import com.example.ui.theme.LocalKindBudgetColors
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

private enum class TrendRange(val months: Int, val label: String) {
    SIX_MONTHS(6, "6 Months"),
    TWELVE_MONTHS(12, "12 Months")
}

private data class MonthlyTrendPoint(
    val shortLabel: String,
    val fullLabel: String,
    val totalAmountCents: Long,
    val transactionCount: Int,
    val topCategory: String?,
    val isCurrentMonth: Boolean
)

@Composable
fun MonthlySpendingTrendCard(
    transactions: List<SpendTransaction>,
    monthlyBudgetCents: Long,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    var selectedRange by remember { mutableStateOf(TrendRange.SIX_MONTHS) }

    val points = remember(transactions, selectedRange) {
        buildMonthlyTrendPoints(transactions, selectedRange.months)
    }

    var selectedIndex by remember(selectedRange, points.size) {
        mutableIntStateOf((points.size - 1).coerceAtLeast(0))
    }
    val safeSelectedIndex = selectedIndex.coerceIn(0, (points.size - 1).coerceAtLeast(0))
    val activePoint = points.getOrNull(safeSelectedIndex)

    var revealed by remember(selectedRange, lowStimMode) { mutableStateOf(lowStimMode) }
    LaunchedEffect(selectedRange, lowStimMode) {
        revealed = true
    }
    val animProgress by animateFloatAsState(
        targetValue = if (revealed) 1f else 0f,
        animationSpec = tween(durationMillis = if (lowStimMode) 0 else 650),
        label = "monthlyTrendReveal"
    )

    val activeMonths = remember(points) { points.filter { it.totalAmountCents > 0L } }
    val monthlyAvgCents = remember(activeMonths) {
        if (activeMonths.isEmpty()) 0L else activeMonths.sumOf { it.totalAmountCents } / activeMonths.size
    }
    val currentMonthPoint = points.lastOrNull()
    val previousMonthPoint = points.getOrNull(points.size - 2)
    val deltaLabel = remember(currentMonthPoint, previousMonthPoint) {
        when {
            currentMonthPoint == null -> "Ready when you log"
            previousMonthPoint == null || (previousMonthPoint.totalAmountCents <= 0L && currentMonthPoint.totalAmountCents <= 0L) ->
                "Growing your trend"
            previousMonthPoint.totalAmountCents <= 0L -> "First active month"
            else -> {
                val diff = currentMonthPoint.totalAmountCents - previousMonthPoint.totalAmountCents
                when {
                    kotlin.math.abs(diff) < 100L -> "Steady vs ${previousMonthPoint.shortLabel}"
                    diff < 0L -> "${formatCurrency(abs(diff), false)} less vs ${previousMonthPoint.shortLabel}"
                    else -> "+${formatCurrency(diff, false)} vs ${previousMonthPoint.shortLabel}"
                }
            }
        }
    }

    val maxSpend = points.maxOfOrNull { it.totalAmountCents } ?: 0L
    val chartCeilingCents = remember(maxSpend, monthlyBudgetCents) {
        val rawMax = maxOf(maxSpend, if (monthlyBudgetCents > 0L) monthlyBudgetCents else 0L)
        if (rawMax <= 0L) 10_000L else (rawMax * 115L) / 100L
    }

    val lineColor = MaterialTheme.colorScheme.primary
    val surfaceColor = MaterialTheme.colorScheme.surface
    val gridColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.55f)
    val budgetLineColor = extended.sparkGold
    val dotHaloColor = MaterialTheme.colorScheme.primaryContainer

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = modifier
            .fillMaxWidth()
            .testTag("monthly_spending_trend_card")
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Header + 6M / 12M Range Switcher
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
                            .size(38.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.primaryContainer),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.ShowChart,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                    Column {
                        Text(
                            text = "Monthly Pace",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = "Tap or slide across months",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TrendRange.entries.forEach { range ->
                        FilterChip(
                            selected = selectedRange == range,
                            onClick = { selectedRange = range },
                            label = {
                                Text(
                                    text = if (range == TrendRange.SIX_MONTHS) "6M" else "12M",
                                    maxLines = 1,
                                    softWrap = false
                                )
                            },
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .testTag("trend_range_${range.months}m")
                        )
                    }
                }
            }

            // Summary Stat Pills (Average + Month-over-Month)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant,
                    modifier = Modifier.weight(1f)
                ) {
                    Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                        Text(
                            text = "Monthly Average",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = formatCurrency(monthlyAvgCents, false),
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1
                        )
                    }
                }

                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.primaryContainer,
                    modifier = Modifier.weight(1f)
                ) {
                    Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                        Text(
                            text = "Recent Rhythm",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.8f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Spacer(modifier = Modifier.height(2.dp))
                        Text(
                            text = deltaLabel,
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onPrimaryContainer,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            // Interactive Selected-Month Tooltip Panel
            if (activePoint != null) {
                Surface(
                    shape = RoundedCornerShape(18.dp),
                    color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.7f),
                    modifier = Modifier
                        .fillMaxWidth()
                        .testTag("trend_selected_tooltip")
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = activePoint.fullLabel + if (activePoint.isCurrentMonth) " (Current)" else "",
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onSurface
                            )
                            Text(
                                text = when {
                                    activePoint.transactionCount == 0 -> "No expenses logged this month"
                                    activePoint.topCategory != null ->
                                        "${activePoint.transactionCount} entries • Top: ${activePoint.topCategory}"
                                    else -> "${activePoint.transactionCount} entries logged"
                                },
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Spacer(modifier = Modifier.width(10.dp))
                        Column(horizontalAlignment = Alignment.End) {
                            Text(
                                text = formatCurrency(activePoint.totalAmountCents),
                                style = MaterialTheme.typography.titleMedium,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.primary
                            )
                            if (monthlyBudgetCents > 0L && activePoint.totalAmountCents > 0L) {
                                val diff = monthlyBudgetCents - activePoint.totalAmountCents
                                Text(
                                    text = if (diff >= 0L) {
                                        "${formatCurrency(diff, false)} under pace"
                                    } else {
                                        "${formatCurrency(abs(diff), false)} above pace"
                                    },
                                    style = MaterialTheme.typography.labelSmall,
                                    color = if (diff >= 0L) {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    } else {
                                        extended.gentleAlert
                                    }
                                )
                            }
                        }
                    }
                }
            }

            // Smooth Recharts-Style Area & Line Chart Canvas with Y-Axis Labels
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // Y-Axis Ticks
                Column(
                    modifier = Modifier
                        .width(44.dp)
                        .height(176.dp)
                        .padding(vertical = 8.dp),
                    verticalArrangement = Arrangement.SpaceBetween,
                    horizontalAlignment = Alignment.End
                ) {
                    Text(
                        text = compactDollarAxis(chartCeilingCents),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1
                    )
                    Text(
                        text = compactDollarAxis(chartCeilingCents / 2L),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1
                    )
                    Text(
                        text = "$0",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1
                    )
                }

                Spacer(modifier = Modifier.width(8.dp))

                // Interactive Area/Line Chart
                Canvas(
                    modifier = Modifier
                        .weight(1f)
                        .height(176.dp)
                        .pointerInput(points.size) {
                            detectTapGestures { offset ->
                                if (points.size > 1 && size.width > 0) {
                                    val padX = 12.dp.toPx()
                                    val usableW = (size.width - padX * 2f).coerceAtLeast(1f)
                                    val norm = ((offset.x - padX) / usableW).coerceIn(0f, 1f)
                                    selectedIndex = (norm * (points.size - 1)).roundToInt()
                                        .coerceIn(0, points.lastIndex)
                                }
                            }
                        }
                        .pointerInput(points.size) {
                            detectHorizontalDragGestures { change, _ ->
                                if (points.size > 1 && size.width > 0) {
                                    val padX = 12.dp.toPx()
                                    val usableW = (size.width - padX * 2f).coerceAtLeast(1f)
                                    val norm = ((change.position.x - padX) / usableW).coerceIn(0f, 1f)
                                    selectedIndex = (norm * (points.size - 1)).roundToInt()
                                        .coerceIn(0, points.lastIndex)
                                }
                            }
                        }
                        .testTag("monthly_trend_canvas")
                ) {
                    if (points.isEmpty()) return@Canvas

                    val padX = 12.dp.toPx()
                    val padTop = 12.dp.toPx()
                    val padBottom = 12.dp.toPx()
                    val chartW = (size.width - padX * 2f).coerceAtLeast(1f)
                    val chartH = (size.height - padTop - padBottom).coerceAtLeast(1f)
                    val baselineY = padTop + chartH

                    // Horizontal soft grid lines (top, mid, baseline)
                    listOf(0f, 0.5f, 1f).forEach { frac ->
                        val y = padTop + chartH * frac
                        drawLine(
                            color = gridColor,
                            start = Offset(padX, y),
                            end = Offset(size.width - padX, y),
                            strokeWidth = 1.dp.toPx()
                        )
                    }

                    // Monthly budget reference line (dashed gold)
                    if (monthlyBudgetCents > 0L && monthlyBudgetCents <= chartCeilingCents) {
                        val budgetY = baselineY - ((monthlyBudgetCents.toDouble() / chartCeilingCents.toDouble()).toFloat() * chartH)
                        drawLine(
                            color = budgetLineColor.copy(alpha = 0.85f),
                            start = Offset(padX, budgetY),
                            end = Offset(size.width - padX, budgetY),
                            strokeWidth = 1.6.dp.toPx(),
                            pathEffect = PathEffect.dashPathEffect(floatArrayOf(12f, 8f), 0f)
                        )
                    }

                    val stepX = if (points.size > 1) chartW / (points.size - 1) else 0f
                    val coords = points.mapIndexed { idx, pt ->
                        val x = padX + stepX * idx
                        val ratio = (pt.totalAmountCents.toDouble() / chartCeilingCents.toDouble()).toFloat().coerceIn(0f, 1f) * animProgress
                        val y = baselineY - ratio * chartH
                        Offset(x, y)
                    }

                    // Build smooth cubic Bézier path (Recharts monotone-style)
                    val linePath = Path().apply {
                        moveTo(coords.first().x, coords.first().y)
                        for (i in 0 until coords.lastIndex) {
                            val p0 = coords[i]
                            val p1 = coords[i + 1]
                            val midX = (p0.x + p1.x) / 2f
                            cubicTo(midX, p0.y, midX, p1.y, p1.x, p1.y)
                        }
                    }

                    val areaPath = Path().apply {
                        addPath(linePath)
                        lineTo(coords.last().x, baselineY)
                        lineTo(coords.first().x, baselineY)
                        close()
                    }

                    // Gradient area fill
                    drawPath(
                        path = areaPath,
                        brush = Brush.verticalGradient(
                            colors = listOf(
                                lineColor.copy(alpha = 0.28f),
                                lineColor.copy(alpha = 0.02f)
                            ),
                            startY = padTop,
                            endY = baselineY
                        )
                    )

                    // Smooth trend stroke
                    drawPath(
                        path = linePath,
                        color = lineColor,
                        style = Stroke(
                            width = 3.dp.toPx(),
                            cap = StrokeCap.Round,
                            join = StrokeJoin.Round
                        )
                    )

                    // Active vertical dashed crosshair
                    val selCoord = coords[safeSelectedIndex]
                    drawLine(
                        color = lineColor.copy(alpha = 0.45f),
                        start = Offset(selCoord.x, padTop),
                        end = Offset(selCoord.x, baselineY),
                        strokeWidth = 1.5.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 6f), 0f)
                    )

                    // Data point nodes
                    coords.forEachIndexed { idx, pt ->
                        val isSelected = idx == safeSelectedIndex
                        if (isSelected) {
                            drawCircle(
                                color = dotHaloColor,
                                radius = 10.dp.toPx(),
                                center = pt
                            )
                            drawCircle(
                                color = lineColor,
                                radius = 6.dp.toPx(),
                                center = pt
                            )
                            drawCircle(
                                color = surfaceColor,
                                radius = 2.6.dp.toPx(),
                                center = pt
                            )
                        } else if (points[idx].totalAmountCents > 0L || points.size <= 6) {
                            drawCircle(
                                color = surfaceColor,
                                radius = 4.5.dp.toPx(),
                                center = pt
                            )
                            drawCircle(
                                color = lineColor,
                                radius = 3.dp.toPx(),
                                center = pt
                            )
                        }
                    }
                }
            }

            // Interactive X-Axis Month Labels
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 52.dp),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                points.forEachIndexed { idx, pt ->
                    val showLabel = selectedRange == TrendRange.SIX_MONTHS ||
                        idx % 2 == 0 || idx == safeSelectedIndex || idx == points.lastIndex
                    val isSelected = idx == safeSelectedIndex
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { selectedIndex = idx },
                        contentAlignment = Alignment.Center
                    ) {
                        if (showLabel) {
                            Text(
                                text = pt.shortLabel,
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                                color = if (isSelected) {
                                    MaterialTheme.colorScheme.primary
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                },
                                textAlign = TextAlign.Center,
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }
                }
            }

            // Compact Legend Footer
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                LegendSwatch(
                    color = lineColor,
                    label = "Monthly spend"
                )
                if (monthlyBudgetCents > 0L) {
                    LegendSwatch(
                        color = budgetLineColor,
                        label = "Budget pace (${formatCurrency(monthlyBudgetCents, false)})"
                    )
                }
            }
        }
    }
}

@Composable
private fun LegendSwatch(
    color: Color,
    label: String
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(
            modifier = Modifier
                .size(10.dp)
                .clip(CircleShape)
                .background(color)
        )
        Text(
            text = label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

private fun buildMonthlyTrendPoints(
    transactions: List<SpendTransaction>,
    monthCount: Int
): List<MonthlyTrendPoint> {
    val shortFmt = SimpleDateFormat("MMM", Locale.getDefault())
    val fullFmt = SimpleDateFormat("MMMM yyyy", Locale.getDefault())

    val groupedByMonth = transactions.groupBy { tx ->
        val c = Calendar.getInstance().apply { timeInMillis = tx.occurredAtMillis }
        c.get(Calendar.YEAR) * 100 + c.get(Calendar.MONTH)
    }

    val now = Calendar.getInstance()
    return (monthCount - 1 downTo 0).map { monthsAgo ->
        val cal = Calendar.getInstance().apply {
            timeInMillis = now.timeInMillis
            set(Calendar.DAY_OF_MONTH, 1)
            add(Calendar.MONTH, -monthsAgo)
        }
        val key = cal.get(Calendar.YEAR) * 100 + cal.get(Calendar.MONTH)
        val list = groupedByMonth[key].orEmpty()
        val total = list.sumOf { it.amountCents }
        val topCategory = list
            .groupBy { it.categoryName.ifBlank { "General" } }
            .maxByOrNull { (_, txs) -> txs.sumOf { it.amountCents } }
            ?.key
        val date = Date(cal.timeInMillis)
        MonthlyTrendPoint(
            shortLabel = shortFmt.format(date).take(3),
            fullLabel = fullFmt.format(date),
            totalAmountCents = total,
            transactionCount = list.size,
            topCategory = topCategory,
            isCurrentMonth = monthsAgo == 0
        )
    }
}

private fun compactDollarAxis(valueCents: Long): String {
    val dollars = valueCents / 100.0
    return when {
        dollars >= 10_000.0 -> "$${"%.0f".format(dollars / 1000.0)}k"
        dollars >= 1_000.0 -> "$${"%.1f".format(dollars / 1000.0)}k"
        else -> "$${(valueCents / 100L).toInt()}"
    }
}
