package com.example.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoGraph
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.rememberSliderState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.SavingsGoal
import com.example.ui.theme.LocalKindBudgetColors
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.roundToInt

@Composable
fun SavingsTimelineSimulatorCard(
    goals: List<SavingsGoal>,
    modifier: Modifier = Modifier
) {
    val activeGoals = remember(goals) {
        goals.filter { it.targetAmountCents > it.currentAmountCents }
    }
    if (activeGoals.isEmpty()) return

    var selectedGoalId by remember(activeGoals) {
        mutableStateOf<String?>(activeGoals.firstOrNull()?.id)
    }
    val monthlyContributionSliderState = rememberSliderState(value = 75f, trackRange = 10f..500f)
    val monthlyContribution = monthlyContributionSliderState.value

    val selectedGoal = activeGoals.firstOrNull { it.id == selectedGoalId }
    val remainingCents = if (selectedGoal != null) {
        (selectedGoal.targetAmountCents - selectedGoal.currentAmountCents).coerceAtLeast(0L)
    } else {
        activeGoals.sumOf { (it.targetAmountCents - it.currentAmountCents).coerceAtLeast(0L) }
    }
    val roundedMonthlyCents = ((monthlyContribution.toDouble() * 100.0) / 500.0).roundToInt() * 500
    val effectiveMonthlyCents = roundedMonthlyCents.coerceAtLeast(1_000).toLong()
    val monthsToGoal = ((remainingCents + effectiveMonthlyCents - 1L) / effectiveMonthlyCents).toInt().coerceAtLeast(1)
    val projectedDate = remember(monthsToGoal) { formatFutureMonth(monthsToGoal) }

    var expanded by remember { mutableStateOf(false) }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .fillMaxWidth()
            .testTag("savings_timeline_simulator_card")
    ) {
        Column {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 60.dp)
                    .clickable { expanded = !expanded }
                    .padding(horizontal = 16.dp, vertical = 12.dp)
                    .testTag("toggle_savings_simulator_row")
            ) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoGraph,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onPrimaryContainer,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "What-If Timeline Simulator",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = if (expanded) {
                            "Slide to explore target dates — zero pressure"
                        } else {
                            "Reach 100% by $projectedDate at +${formatCurrency(effectiveMonthlyCents, false)}/mo"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Icon(
                    imageVector = if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                    contentDescription = if (expanded) "Collapse simulator" else "Expand simulator",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            AnimatedVisibility(visible = expanded) {
                Column(
                    modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (activeGoals.size > 1) {
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            items(activeGoals, key = { it.id }) { goal ->
                                FilterChip(
                                    selected = selectedGoalId == goal.id,
                                    onClick = { selectedGoalId = goal.id },
                                    label = {
                                        Text(
                                            text = goal.name,
                                            maxLines = 1,
                                            softWrap = false,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    },
                                    modifier = Modifier.heightIn(min = 48.dp)
                                )
                            }
                            item {
                                FilterChip(
                                    selected = selectedGoalId == null,
                                    onClick = { selectedGoalId = null },
                                    label = { Text(stringResource(R.string.ui_all_jars), maxLines = 1, softWrap = false) },
                                    modifier = Modifier.heightIn(min = 48.dp)
                                )
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "Monthly saving boost",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Text(
                            text = "+${formatCurrency(effectiveMonthlyCents, false)}/mo",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary
                        )
                    }

                    Slider(
                        state = monthlyContributionSliderState,
                        onValueChange = { monthlyContributionSliderState.value = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("savings_simulator_slider")
                    )

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        SimulatorMetricPill(
                            label = "Time to 100%",
                            value = formatMonthsDuration(monthsToGoal),
                            containerColor = MaterialTheme.colorScheme.primaryContainer,
                            contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.weight(1f)
                        )
                        SimulatorMetricPill(
                            label = "Target Month",
                            value = projectedDate,
                            containerColor = MaterialTheme.colorScheme.surfaceVariant,
                            contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
    }
}

internal data class DebtSimulationResult(
    val months: Int,
    val totalInterestCents: Long,
    val hitCap: Boolean
)

internal fun simulateDebtPayoff(
    debts: List<DebtItem>,
    strategy: DebtStrategy,
    extraMonthlyCentsPaymentCents: Long
): DebtSimulationResult {
    val active = debts.filter { !it.paidOff && it.currentBalanceCents > 0L }
    if (active.isEmpty()) return DebtSimulationResult(0, 0L, false)

    data class WorkingDebt(
        var balanceCents: Long,
        val aprBasisPoints: Long,
        val minPayCents: Long
    )

    fun monthlyInterestCents(balanceCents: Long, aprBasisPoints: Long): Long =
        java.math.BigDecimal.valueOf(balanceCents)
            .multiply(java.math.BigDecimal.valueOf(aprBasisPoints))
            .divide(java.math.BigDecimal.valueOf(120_000L), 0, java.math.RoundingMode.HALF_UP)
            .longValueExact()

    val ordered = active.sortedWith(
        compareBy<DebtItem> { debt ->
            when (strategy) {
                DebtStrategy.SNOWBALL -> debt.currentBalanceCents
                DebtStrategy.AVALANCHE -> -debt.aprBasisPoints
            }
        }
    ).map {
        val fallbackMinimum = ((it.currentBalanceCents * 3L) / 100L).coerceAtLeast(1_500L)
        WorkingDebt(
            balanceCents = it.currentBalanceCents,
            aprBasisPoints = it.aprBasisPoints.coerceAtLeast(0L),
            minPayCents = if (it.minimumPaymentCents > 0L) it.minimumPaymentCents else fallbackMinimum
        )
    }.toMutableList()

    var months = 0
    var totalInterestCents = 0L
    val maxMonths = 360

    while (ordered.any { it.balanceCents > 0L } && months < maxMonths) {
        months++
        var extraPoolCents = extraMonthlyCentsPaymentCents.coerceAtLeast(0L)

        for (debt in ordered) {
            if (debt.balanceCents <= 0L) {
                extraPoolCents += debt.minPayCents
                continue
            }
            val monthlyInterestCents = monthlyInterestCents(debt.balanceCents, debt.aprBasisPoints)
            totalInterestCents += monthlyInterestCents
            debt.balanceCents += monthlyInterestCents

            val paymentCents = minOf(debt.balanceCents, debt.minPayCents)
            debt.balanceCents -= paymentCents
            if (debt.balanceCents <= 0L) {
                extraPoolCents += (debt.minPayCents - paymentCents).coerceAtLeast(0L)
                debt.balanceCents = 0L
            }
        }

        for (debt in ordered) {
            if (extraPoolCents <= 0L) break
            if (debt.balanceCents <= 0L) continue
            val appliedCents = minOf(debt.balanceCents, extraPoolCents)
            debt.balanceCents -= appliedCents
            extraPoolCents -= appliedCents
        }
    }

    return DebtSimulationResult(
        months = months,
        totalInterestCents = totalInterestCents,
        hitCap = ordered.any { it.balanceCents > 0L }
    )
}

@Composable
fun DebtPayoffSimulatorCard(
    debts: List<DebtItem>,
    strategy: DebtStrategy,
    modifier: Modifier = Modifier
) {
    val activeDebts = remember(debts) { debts.filter { !it.paidOff && it.currentBalanceCents > 0L } }
    if (activeDebts.isEmpty()) return

    val extended = LocalKindBudgetColors.current
    val extraPaymentSliderState = rememberSliderState(value = 50f, trackRange = 0f..500f)
    val extraSlider = extraPaymentSliderState.value
    val extraMonthlyCents = ((extraSlider.toDouble() * 100.0) / 1_000.0).roundToInt().toLong() * 1_000L

    val baseline = remember(activeDebts, strategy) {
        simulateDebtPayoff(activeDebts, strategy, 0L)
    }
    val boosted = remember(activeDebts, strategy, extraMonthlyCents) {
        simulateDebtPayoff(activeDebts, strategy, extraMonthlyCents)
    }

    val monthsSaved = (baseline.months - boosted.months).coerceAtLeast(0)
    val interestSavedCents = (baseline.totalInterestCents - boosted.totalInterestCents).coerceAtLeast(0L)

    var expanded by remember { mutableStateOf(false) }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .fillMaxWidth()
            .testTag("debt_payoff_simulator_card")
    ) {
        Column {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 60.dp)
                    .clickable { expanded = !expanded }
                    .padding(horizontal = 16.dp, vertical = 12.dp)
                    .testTag("toggle_debt_simulator_row")
            ) {
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(extended.sparkGoldContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Bolt,
                        contentDescription = null,
                        tint = extended.onSparkGoldContainer,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = "Payoff What-If Simulator",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(
                        text = if (expanded) {
                            "Using ${strategy.label} order — preview faster freedom"
                        } else {
                            val eta = if (boosted.hitCap) "30+ yrs" else formatMonthsDuration(boosted.months)
                            "Debt-free in $eta with +${formatCurrency(extraMonthlyCents, false)}/mo"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Icon(
                    imageVector = if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                    contentDescription = if (expanded) "Collapse simulator" else "Expand simulator",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            AnimatedVisibility(visible = expanded) {
                Column(
                    modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "Extra payment / month",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        Text(
                            text = "+${formatCurrency(extraMonthlyCents, false)}/mo",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary
                        )
                    }

                    Slider(
                        state = extraPaymentSliderState,
                        onValueChange = { extraPaymentSliderState.value = it },
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("debt_simulator_slider")
                    )

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        SimulatorMetricPill(
                            label = "Debt-Free In",
                            value = if (boosted.hitCap) "30+ yrs" else formatMonthsDuration(boosted.months),
                            containerColor = MaterialTheme.colorScheme.primaryContainer,
                            contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
                            modifier = Modifier.weight(1f)
                        )
                        SimulatorMetricPill(
                            label = "Time Saved",
                            value = if (monthsSaved > 0) "${monthsSaved} mo" else "Baseline",
                            containerColor = extended.sparkGoldContainer,
                            contentColor = extended.onSparkGoldContainer,
                            modifier = Modifier.weight(1f)
                        )
                        SimulatorMetricPill(
                            label = "Interest Saved",
                            value = formatCurrency(interestSavedCents, false),
                            containerColor = MaterialTheme.colorScheme.surfaceVariant,
                            contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SimulatorMetricPill(
    label: String,
    value: String,
    containerColor: androidx.compose.ui.graphics.Color,
    contentColor: androidx.compose.ui.graphics.Color,
    modifier: Modifier = Modifier
) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = containerColor,
        modifier = modifier
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = contentColor.copy(alpha = 0.8f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(modifier = Modifier.height(2.dp))
            Text(
                text = value,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.Bold,
                color = contentColor,
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

private fun formatMonthsDuration(months: Int): String {
    if (months < 12) return "$months mo"
    val years = months / 12
    val rem = months % 12
    return if (rem == 0) "${years}y" else "${years}y ${rem}m"
}

private fun formatFutureMonth(monthsAhead: Int): String {
    val cal = Calendar.getInstance()
    cal.add(Calendar.MONTH, monthsAhead.coerceAtMost(360))
    return SimpleDateFormat("MMM yyyy", Locale.getDefault()).format(cal.time)
}
