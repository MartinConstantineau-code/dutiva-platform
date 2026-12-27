@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.example.ui.components

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.BeachAccess
import androidx.compose.material.icons.rounded.EmojiEvents
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.NotificationsNone
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.WbSunny
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.SavingsGoal
import com.example.data.SavingsMicroMilestone
import com.example.data.SavingsMilestones
import com.example.ui.theme.LocalKindBudgetColors
import java.util.concurrent.TimeUnit

data class SavingsGoalIconOption(
    val key: String,
    val labelRes: Int,
    val icon: ImageVector
)

val SavingsGoalIconOptions: List<SavingsGoalIconOption> = listOf(
    SavingsGoalIconOption("savings", R.string.savings_icon_jar, Icons.Rounded.Savings),
    SavingsGoalIconOption("spa", R.string.savings_icon_peace, Icons.Rounded.Spa),
    SavingsGoalIconOption("umbrella", R.string.savings_icon_getaway, Icons.Rounded.BeachAccess),
    SavingsGoalIconOption("heart", R.string.savings_icon_care, Icons.Rounded.Favorite),
    SavingsGoalIconOption("sparkles", R.string.savings_icon_treat, Icons.Rounded.AutoAwesome),
    SavingsGoalIconOption("home", R.string.savings_icon_home, Icons.Rounded.Home)
)

fun savingsGoalIcon(iconKey: String): ImageVector =
    SavingsGoalIconOptions.firstOrNull { it.key == iconKey }?.icon ?: Icons.Rounded.Savings

fun savingsGoalDaysSinceUpdate(
    goal: SavingsGoal,
    nowMillis: Long = System.currentTimeMillis()
): Int? {
    val refMillis = goal.updatedAt?.toDate()?.time ?: goal.createdAt?.toDate()?.time ?: return null
    val diff = (nowMillis - refMillis).coerceAtLeast(0L)
    return TimeUnit.MILLISECONDS.toDays(diff).toInt()
}

fun findClosestMilestoneSpotlight(
    goals: List<SavingsGoal>
): Pair<SavingsGoal, SavingsMicroMilestone>? {
    return goals
        .mapNotNull { goal ->
            val next = SavingsMilestones.nextUpcoming(goal.progressFraction()) ?: return@mapNotNull null
            Triple(goal, next, SavingsMilestones.amountNeededCentsFor(goal, next))
        }
        .minByOrNull { (_, _, needed) -> needed }
        ?.let { (goal, next, _) -> goal to next }
}

fun findQuietSavingsGoal(
    goals: List<SavingsGoal>,
    nowMillis: Long = System.currentTimeMillis(),
    minQuietDays: Int = 3
): Pair<SavingsGoal, Int>? {
    return goals
        .filter { it.progressFraction() < 1f }
        .mapNotNull { goal ->
            val days = savingsGoalDaysSinceUpdate(goal, nowMillis) ?: return@mapNotNull null
            if (days >= minQuietDays) goal to days else null
        }
        .maxByOrNull { it.second }
}

/**
 * ADHD object-permanence visual savings reminder card for the Overview screen.
 * Keeps savings goals gently visible at a glance with a live circular gauge,
 * next micro-milestone countdown, zero-shame recency cue, and 1-tap boost.
 */
@Composable
fun OverviewSavingsVisualReminderCard(
    goals: List<SavingsGoal>,
    lowStimMode: Boolean,
    onQuickBoost: (SavingsGoal, Long) -> Unit,
    onNavigateToGoals: () -> Unit,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val borderStroke = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)

    if (goals.isEmpty()) {
        Surface(
            shape = RoundedCornerShape(24.dp),
            color = MaterialTheme.colorScheme.surface,
            border = borderStroke,
            modifier = modifier
                .fillMaxWidth()
                .testTag("overview_savings_visual_reminder_card")
        ) {
            Row(
                modifier = Modifier.padding(18.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(52.dp)
                        .clip(CircleShape)
                        .background(extended.sparkGoldContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Savings,
                        contentDescription = null,
                        tint = extended.sparkGold,
                        modifier = Modifier.size(26.dp)
                    )
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Text(
                        text = stringResource(R.string.savings_visual_empty_title),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                    Text(
                        text = stringResource(R.string.savings_visual_empty_body),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                FilledTonalButton(
                    onClick = onNavigateToGoals,
                    shape = RoundedCornerShape(16.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .testTag("overview_savings_all_jars_button")
                ) {
                    Text(stringResource(R.string.ui_plant), maxLines = 1, softWrap = false)
                }
            }
        }
        return
    }

    val spotlight = remember(goals) { findClosestMilestoneSpotlight(goals) }
    val featuredGoal = spotlight?.first ?: goals.first()
    val nextMilestone = spotlight?.second
    val fraction = featuredGoal.progressFraction()
    val pct = (fraction * 100f).toInt()
    val amountToNext = remember(featuredGoal, nextMilestone) {
        nextMilestone?.let { SavingsMilestones.amountNeededCentsFor(featuredGoal, it) } ?: 0L
    }
    val quietDays = remember(featuredGoal.updatedAt, featuredGoal.createdAt) {
        savingsGoalDaysSinceUpdate(featuredGoal)
    }
    val isAllComplete = nextMilestone == null

    val quickBoostAmount = remember(amountToNext, isAllComplete) {
        if (!isAllComplete && amountToNext in 1L..2_500L) amountToNext else 500L
    }
    val quickBoostLabel = when {
        isAllComplete -> stringResource(R.string.savings_visual_all_complete)
        amountToNext in 1L..2_500L -> stringResource(
            R.string.savings_visual_hit_percent,
            nextMilestone.percent,
            formatCurrency(amountToNext, false)
        )
        else -> stringResource(R.string.savings_visual_spark_boost)
    }

    val gentleCueText = when {
        isAllComplete -> stringResource(R.string.savings_visual_full_harvest)
        quietDays != null && quietDays >= 3 -> stringResource(R.string.savings_visual_quiet_days, quietDays)
        quietDays == 0 -> stringResource(R.string.savings_visual_tended_today)
        else -> stringResource(R.string.savings_visual_steady_pace)
    }
    val gentleCueBg = when {
        isAllComplete -> extended.sparkGoldContainer
        quietDays != null && quietDays >= 3 -> extended.shieldLavenderContainer
        else -> MaterialTheme.colorScheme.primaryContainer
    }
    val gentleCueFg = when {
        isAllComplete -> extended.onSparkGoldContainer
        quietDays != null && quietDays >= 3 -> extended.onShieldLavenderContainer
        else -> MaterialTheme.colorScheme.onPrimaryContainer
    }

    Surface(
        shape = RoundedCornerShape(26.dp),
        color = MaterialTheme.colorScheme.surface,
        border = borderStroke,
        modifier = modifier
            .fillMaxWidth()
            .testTag("overview_savings_visual_reminder_card")
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Top micro-header: Object-permanence reminder tag + gentle recency chip
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.WbSunny,
                        contentDescription = null,
                        tint = extended.sparkGold,
                        modifier = Modifier.size(16.dp)
                    )
                    Text(
                        text = stringResource(R.string.savings_visual_reminder_label),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        softWrap = true
                    )
                }
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = gentleCueBg
                ) {
                    Text(
                        text = gentleCueText,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = gentleCueFg,
                        softWrap = true,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                    )
                }
            }

            // Middle: Mini animated progress ring + Goal details + Next milestone preview
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                MiniSavingsProgressRing(
                    progress = fraction,
                    icon = savingsGoalIcon(featuredGoal.iconKey),
                    isComplete = pct >= 100,
                    lowStimMode = lowStimMode,
                    modifier = Modifier.size(64.dp)
                )
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = featuredGoal.name,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        Text(
                            text = "$pct\u2060%",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.Bold,
                            color = if (pct >= 100) extended.sparkGold else MaterialTheme.colorScheme.primary
                        )
                    }
                    Text(
                        text = stringResource(R.string.savings_visual_amount_of_target, formatCurrency(featuredGoal.currentAmountCents, false), formatCurrency(featuredGoal.targetAmountCents, false)),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    val milestoneLine = if (nextMilestone != null) {
                        stringResource(
                            R.string.savings_visual_next_win,
                            nextMilestone.title,
                            nextMilestone.percent,
                            formatCurrency(amountToNext, false)
                        )
                    } else {
                        stringResource(R.string.savings_visual_all_unlocked)
                    }
                    Text(
                        text = milestoneLine,
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = if (isAllComplete) extended.sparkGold else MaterialTheme.colorScheme.primary,
                        softWrap = true
                    )
                }
            }

            // Action row: 1-tap micro-boost / milestone unlock + View All Jars
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (!isAllComplete) {
                    Button(
                        onClick = { onQuickBoost(featuredGoal, quickBoostAmount) },
                        shape = RoundedCornerShape(16.dp),
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                        modifier = Modifier
                            .weight(1.35f)
                            .heightIn(min = 48.dp)
                            .testTag("overview_savings_quick_boost_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.AutoAwesome,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text(
                            text = quickBoostLabel,
                            softWrap = true
                        )
                    }
                }
                FilledTonalButton(
                    onClick = onNavigateToGoals,
                    shape = RoundedCornerShape(16.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .testTag("overview_savings_all_jars_button")
                ) {
                    Text(
                        text = if (goals.size == 1) stringResource(R.string.savings_visual_open_jar) else stringResource(R.string.savings_visual_all_jars, goals.size),
                        softWrap = true
                    )
                    Spacer(modifier = Modifier.width(4.dp))
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.ArrowForward,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                }
            }
        }
    }
}

/**
 * Gentle ADHD visual reminder strip for the Savings Jars screen:
 * surfaces the closest upcoming milestone win, any out-of-sight quiet jar,
 * and quick status/access to opt-in gentle check-in nudges.
 */
@Composable
fun SavingsGentleReminderBanner(
    goals: List<SavingsGoal>,
    gentleRemindersEnabled: Boolean,
    onQuickBoost: (SavingsGoal, Long) -> Unit,
    onOpenCalmSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val spotlight = remember(goals) { findClosestMilestoneSpotlight(goals) }
    val quietPair = remember(goals) { findQuietSavingsGoal(goals) }

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .fillMaxWidth()
            .testTag("savings_gentle_reminder_banner")
    ) {
        Column(
            modifier = Modifier.padding(start = 16.dp, end = 8.dp, top = 8.dp, bottom = 14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoAwesome,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(16.dp)
                    )
                    Text(
                        text = stringResource(R.string.ui_next_win_spotlight),
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                }
                IconButton(
                    onClick = onOpenCalmSettings,
                    modifier = Modifier.testTag("savings_banner_reminder_settings_button")
                ) {
                    Icon(
                        imageVector = if (gentleRemindersEnabled) {
                            Icons.Rounded.NotificationsActive
                        } else {
                            Icons.Rounded.NotificationsNone
                        },
                        contentDescription = if (gentleRemindersEnabled) {
                            stringResource(R.string.ui_reminders_active_manage)
                        } else {
                            stringResource(R.string.ui_enable_gentle_nudges)
                        },
                        tint = if (gentleRemindersEnabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }

            if (spotlight != null) {
                val (goal, milestone) = spotlight
                val needed = SavingsMilestones.amountNeededCentsFor(goal, milestone)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(end = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Text(
                            text = goal.name,
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = stringResource(R.string.ui_unlocks_milestone_format, formatCurrency(needed, false), milestone.title, milestone.percent),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    FilledTonalButton(
                        onClick = { onQuickBoost(goal, needed) },
                        shape = RoundedCornerShape(14.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("savings_banner_boost_button")
                    ) {
                        Text(
                            text = "+${formatCurrency(needed, false)}",
                            maxLines = 1,
                            softWrap = false
                        )
                    }
                }
            } else {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(end = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.EmojiEvents,
                        contentDescription = null,
                        tint = extended.sparkGold,
                        modifier = Modifier.size(20.dp)
                    )
                    Text(
                        text = stringResource(R.string.ui_all_jars_complete),
                        style = MaterialTheme.typography.bodySmall,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                }
            }

            if (quietPair != null && quietPair.first.id != spotlight?.first?.id) {
                val (quietGoal, days) = quietPair
                HorizontalDivider(
                    modifier = Modifier.padding(end = 8.dp),
                    color = MaterialTheme.colorScheme.outlineVariant
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(end = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = stringResource(R.string.ui_quiet_days_format, quietGoal.name, days),
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            text = stringResource(R.string.ui_quiet_boost_hint),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.82f)
                        )
                    }
                    OutlinedButton(
                        onClick = { onQuickBoost(quietGoal, 500L) },
                        shape = RoundedCornerShape(14.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("savings_banner_quiet_boost_button")
                    ) {
                        Text(stringResource(R.string.ui_5), maxLines = 1, softWrap = false)
                    }
                }
            }
        }
    }
}

@Composable
private fun MiniSavingsProgressRing(
    progress: Float,
    icon: ImageVector,
    isComplete: Boolean,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val primary = MaterialTheme.colorScheme.primary
    val trackColor = MaterialTheme.colorScheme.surfaceVariant
    val accentColor = if (isComplete) extended.sparkGold else primary

    val animatedProgress by animateFloatAsState(
        targetValue = progress.coerceIn(0f, 1f),
        animationSpec = tween(durationMillis = if (lowStimMode) 0 else 700, easing = FastOutSlowInEasing),
        label = "miniSavingsRing"
    )

    val infinite = rememberInfiniteTransition(label = "miniSavingsPulse")
    val pulseAlpha by infinite.animateFloat(
        initialValue = 0.08f,
        targetValue = 0.24f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2400, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "miniPulseAlpha"
    )

    Box(
        modifier = modifier,
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val strokePx = 6.dp.toPx()
            val inset = strokePx / 2f + 2.dp.toPx()
            val arcSize = Size(size.width - inset * 2f, size.height - inset * 2f)

            if (!lowStimMode) {
                drawCircle(
                    color = accentColor.copy(alpha = pulseAlpha),
                    radius = size.minDimension / 2f
                )
            }

            drawArc(
                color = trackColor,
                startAngle = -90f,
                sweepAngle = 360f,
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = Stroke(width = strokePx, cap = StrokeCap.Round)
            )

            drawArc(
                color = accentColor,
                startAngle = -90f,
                sweepAngle = (animatedProgress * 360f).coerceAtLeast(if (progress > 0f) 6f else 0f),
                useCenter = false,
                topLeft = Offset(inset, inset),
                size = arcSize,
                style = Stroke(width = strokePx, cap = StrokeCap.Round)
            )
        }

        Icon(
            imageVector = if (isComplete) Icons.Rounded.EmojiEvents else icon,
            contentDescription = null,
            tint = accentColor,
            modifier = Modifier.size(24.dp)
        )
    }
}
