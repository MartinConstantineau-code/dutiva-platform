@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.example.ui.components

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.EmojiEvents
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.PaydayCadence
import com.example.data.SavingsGoal
import com.example.data.SavingsMicroMilestone
import com.example.data.SavingsMilestones
import com.example.ui.theme.LocalKindBudgetColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Hero visual tracker for the Savings Jars screen showing overall savings growth
 * inside an animated botanical ring + liquid basin, micro-milestone tally, and a
 * gentle refreshable affirmation strip.
 */
@Composable
fun SavingsGardenHeroCard(
    totalSavedCents: Long,
    totalTargetCents: Long,
    goals: List<SavingsGoal>,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val overallFraction = if (totalTargetCents > 0L) {
        (totalSavedCents.toDouble() / totalTargetCents.toDouble()).toFloat().coerceIn(0f, 1f)
    } else 0f
    val percent = (overallFraction * 100f).toInt()
    val unlockedMilestones = remember(goals) {
        goals.sumOf { SavingsMilestones.reachedCount(it.progressFraction()) }
    }
    val totalPossibleMilestones = goals.size * SavingsMilestones.all.size
    val heroInk = if (lowStimMode) MaterialTheme.colorScheme.onSurface else extended.onHero
    val heroMuted = if (lowStimMode) MaterialTheme.colorScheme.onSurfaceVariant else extended.onHero.copy(alpha = 0.86f)

    Surface(
        shape = RoundedCornerShape(26.dp),
        color = Color.Transparent,
        border = if (lowStimMode) BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant) else null,
        tonalElevation = 0.dp,
        shadowElevation = if (lowStimMode) 0.dp else 1.dp,
        modifier = modifier
            .fillMaxWidth()
            .testTag("savings_garden_hero_card")
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    if (lowStimMode) {
                        Brush.linearGradient(
                            colors = listOf(
                                MaterialTheme.colorScheme.surface,
                                MaterialTheme.colorScheme.surface
                            )
                        )
                    } else {
                        Brush.linearGradient(
                            colors = listOf(
                                extended.heroStart,
                                lerp(extended.heroStart, extended.heroEnd, 0.22f)
                            )
                        )
                    }
                )
                .padding(20.dp)
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    text = stringResource(R.string.ui_savings_garden),
                    style = MaterialTheme.typography.bodyMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = heroMuted
                )
                Text(
                    text = formatCurrency(totalSavedCents),
                    style = MaterialTheme.typography.displayMedium,
                    fontWeight = FontWeight.Bold,
                    color = heroInk,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = if (totalTargetCents > 0L) {
                        stringResource(
                            R.string.ui_savings_target_known_format,
                            formatCurrency(totalTargetCents),
                            percent,
                            goals.size
                        )
                    } else {
                        stringResource(R.string.ui_plant_first_jar)
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = heroMuted,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                CalmProgressBar(
                    progress = overallFraction,
                    fillColor = if (lowStimMode) extended.ring else extended.heroButtonBg,
                    trackColor = if (lowStimMode) MaterialTheme.colorScheme.outlineVariant else extended.onHero.copy(alpha = 0.18f),
                    height = 8.dp
                )
                if (totalPossibleMilestones > 0) {
                    if (lowStimMode) {
                        Text(
                            text = stringResource(
                                R.string.ui_savings_milestones_reached_format,
                                unlockedMilestones,
                                totalPossibleMilestones
                            ),
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.SemiBold,
                            color = heroMuted
                        )
                    } else {
                        Surface(
                            shape = RoundedCornerShape(999.dp),
                            color = extended.heroPanel
                        ) {
                            Text(
                                text = stringResource(
                                    R.string.ui_savings_milestones_reached_format,
                                    unlockedMilestones,
                                    totalPossibleMilestones
                                ),
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.SemiBold,
                                color = extended.onHero,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp)
                            )
                        }
                    }
                }
                Text(
                    text = stringResource(R.string.ui_savings_gentle_quote),
                    style = MaterialTheme.typography.bodySmall,
                    color = if (lowStimMode) heroMuted else extended.onHero.copy(alpha = 0.9f)
                )
            }
        }
    }
}

/**
 * Interactive visual savings jar card with an animated botanical fill jar,
 * proportional micro-milestone river, tappable stepping-stone badges,
 * celebratory gentle affirmation panel, and one-tap next-milestone boost.
 */
@Composable
fun VisualSavingsJarCard(
    goal: SavingsGoal,
    lowStimMode: Boolean,
    onQuickDeposit: (Long) -> Unit,
    onCustomDeposit: () -> Unit,
    onDelete: () -> Unit,
    modifier: Modifier = Modifier,
    paydayCadence: PaydayCadence = PaydayCadence.MONTHLY,
    onCelebrateMilestone: (SavingsMicroMilestone) -> Unit = {}
) {
    val extended = LocalKindBudgetColors.current
    val fraction = goal.progressFraction()
    val pct = (fraction * 100f).toInt()
    val highestReached = remember(pct) { SavingsMilestones.highestReached(fraction) }
    val nextMilestone = remember(pct) { SavingsMilestones.nextUpcoming(fraction) }
    val reachedCount = remember(pct) { SavingsMilestones.reachedCount(fraction) }
    val daysQuiet = remember(goal.updatedAt, goal.createdAt) { savingsGoalDaysSinceUpdate(goal) }

    // Default selected milestone for the affirmation panel: highest reached, or the first upcoming one
    var inspectedPercent by remember(goal.id, highestReached?.percent) {
        mutableIntStateOf(highestReached?.percent ?: SavingsMilestones.all.first().percent)
    }
    val inspectedMilestone = remember(inspectedPercent) {
        SavingsMilestones.all.firstOrNull { it.percent == inspectedPercent } ?: SavingsMilestones.all.first()
    }
    val inspectedIsReached = pct >= inspectedMilestone.percent

    val amountToNext = remember(goal.currentAmountCents, goal.targetAmountCents, nextMilestone) {
        nextMilestone?.let { SavingsMilestones.amountNeededCentsFor(goal, it) } ?: 0L
    }

    var showMilestones by remember(goal.id) { mutableStateOf(false) }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .fillMaxWidth()
            .testTag("visual_savings_jar_${goal.id}")
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(11.dp)
        ) {
            // Top Row: Animated Visual Jar + Title/Amounts + Delete
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                if (!lowStimMode) {
                    AnimatedBotanicalJarCanvas(
                        progress = fraction,
                        lowStimMode = lowStimMode,
                        isComplete = pct >= 100,
                        modifier = Modifier.size(width = 45.dp, height = 62.dp)
                    )
                    Spacer(modifier = Modifier.width(13.dp))
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = goal.name,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            softWrap = true,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        if (pct >= 100) {
                            Icon(
                                imageVector = Icons.Rounded.EmojiEvents,
                                contentDescription = stringResource(R.string.savings_visual_goal_complete),
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                    Text(
                        text = formatCurrency(goal.currentAmountCents),
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                    Text(
                        text = stringResource(R.string.savings_visual_of_target, formatCurrency(goal.targetAmountCents)) + " · $pct%",
                        style = MaterialTheme.typography.bodySmall,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Surface(
                            shape = RoundedCornerShape(10.dp),
                            color = MaterialTheme.colorScheme.primaryContainer
                        ) {
                            val stageLabel = highestReached?.let {
                                stringResource(R.string.savings_visual_stage_wins, it.title, reachedCount, SavingsMilestones.all.size)
                            } ?: stringResource(R.string.savings_visual_ready_to_sprout, SavingsMilestones.all.size)
                            Text(
                                text = stageLabel,
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                                softWrap = true,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                            )
                        }
                        if (pct < 100 && daysQuiet != null && daysQuiet >= 3) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = MaterialTheme.colorScheme.surfaceVariant
                            ) {
                                Text(
                                    text = stringResource(R.string.savings_visual_quiet_days, daysQuiet),
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        } else if (daysQuiet == 0) {
                            Surface(
                                shape = RoundedCornerShape(10.dp),
                                color = MaterialTheme.colorScheme.secondaryContainer
                            ) {
                                Text(
                                    text = stringResource(R.string.savings_visual_tended_today),
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    softWrap = false,
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        }
                    }
                    val perPayday = remember(goal.targetDateMillis, goal.currentAmountCents, goal.targetAmountCents, paydayCadence) {
                        goal.suggestedPerPaydayCents(paydayCadence)
                    }
                    val daysLeft = remember(goal.targetDateMillis) { goal.daysUntilTarget() }
                    if (pct < 100 && perPayday != null && perPayday > 0L && daysLeft != null) {
                        val cadenceUnit = when (paydayCadence) {
                            PaydayCadence.WEEKLY -> stringResource(R.string.savings_visual_cadence_week)
                            PaydayCadence.BIWEEKLY -> stringResource(R.string.savings_visual_cadence_paycheck)
                            PaydayCadence.MONTHLY -> stringResource(R.string.savings_visual_cadence_month)
                            PaydayCadence.VARIABLE -> stringResource(R.string.savings_visual_cadence_payday)
                        }
                        Spacer(modifier = Modifier.height(2.dp))
                        Surface(
                            shape = RoundedCornerShape(10.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.CalendarMonth,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(12.dp)
                                )
                                Text(
                                    text = stringResource(R.string.savings_visual_goal_per_cadence, formatCurrency(perPayday, false), cadenceUnit, daysLeft),
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    softWrap = true
                                )
                            }
                        }
                    }
                }
                IconButton(onClick = onDelete) {
                    Icon(
                        imageVector = Icons.Rounded.DeleteOutline,
                        contentDescription = stringResource(R.string.savings_visual_delete_goal, goal.name),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp)
                    )
                }
            }

            // Proportional Micro-Milestone River Canvas
            MicroMilestoneRiverCanvas(
                progress = fraction,
                nextMilestone = nextMilestone,
                lowStimMode = lowStimMode,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(26.dp)
            )

            // Collapsible Milestones & Celebrations Drawer (keeps jar cards scannable!)
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .clickable { showMilestones = !showMilestones }
                    .testTag("toggle_jar_milestones_${goal.id}")
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.AutoAwesome,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(16.dp)
                        )
                        val drawerSummary = if (nextMilestone != null) {
                            stringResource(
                                R.string.savings_visual_milestones_next,
                                reachedCount,
                                SavingsMilestones.all.size,
                                nextMilestone.percent
                            )
                        } else {
                            stringResource(R.string.savings_visual_milestones_replay, SavingsMilestones.all.size)
                        }
                        Text(
                            text = drawerSummary,
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                            softWrap = true
                        )
                    }
                    Icon(
                        imageVector = if (showMilestones) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                        contentDescription = stringResource(if (showMilestones) R.string.savings_visual_hide_milestones else R.string.savings_visual_show_milestones),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            AnimatedVisibility(visible = showMilestones) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    // Interactive Stepping-Stone Micro-Milestone Selector (48dp touch targets)
                    LazyRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        items(SavingsMilestones.all, key = { it.percent }) { milestone ->
                            val reached = pct >= milestone.percent
                            val isNext = nextMilestone?.percent == milestone.percent
                            val isSelected = inspectedMilestone.percent == milestone.percent

                            val bgColor = when {
                                reached -> MaterialTheme.colorScheme.primaryContainer
                                isNext -> MaterialTheme.colorScheme.surfaceVariant
                                else -> MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f)
                            }
                            val contentColor = when {
                                reached -> MaterialTheme.colorScheme.onPrimaryContainer
                                isNext -> MaterialTheme.colorScheme.onSurfaceVariant
                                else -> MaterialTheme.colorScheme.onSurfaceVariant
                            }
                            val border = when {
                                isSelected -> BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary)
                                isNext -> BorderStroke(1.dp, MaterialTheme.colorScheme.primary.copy(alpha = 0.55f))
                                else -> null
                            }

                            Surface(
                                shape = RoundedCornerShape(14.dp),
                                color = bgColor,
                                border = border,
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .clip(RoundedCornerShape(14.dp))
                                    .clickable { inspectedPercent = milestone.percent }
                                    .testTag("milestone_chip_${goal.id}_${milestone.percent}")
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    Icon(
                                        imageVector = when {
                                            reached -> Icons.Rounded.CheckCircle
                                            isNext -> Icons.Rounded.Flag
                                            else -> Icons.Rounded.AutoAwesome
                                        },
                                        contentDescription = null,
                                        tint = when {
                                            reached -> MaterialTheme.colorScheme.primary
                                            isNext -> MaterialTheme.colorScheme.primary
                                            else -> MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f)
                                        },
                                        modifier = Modifier.size(15.dp)
                                    )
                                    Text(
                                        text = "${milestone.percent}%",
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = if (reached || isNext) FontWeight.Bold else FontWeight.Medium,
                                        color = contentColor,
                                        maxLines = 1,
                                        softWrap = false
                                    )
                                }
                            }
                        }
                    }

                    // Celebratory Gentle Affirmation Panel (Interactive per selected micro-milestone)
                    AnimatedContent(
                        targetState = inspectedMilestone to inspectedIsReached,
                        transitionSpec = {
                            fadeIn(tween(if (lowStimMode) 0 else 220)) togetherWith
                                fadeOut(tween(if (lowStimMode) 0 else 150))
                        },
                        label = "milestoneAffirmationPanel"
                    ) { (milestone, reached) ->
                        val panelBg = if (reached) {
                            MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.72f)
                        } else {
                            MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f)
                        }
                        val panelTitleColor = if (reached) {
                            MaterialTheme.colorScheme.onPrimaryContainer
                        } else {
                            MaterialTheme.colorScheme.onSurface
                        }
                        val milestoneTargetCents = (goal.targetAmountCents * milestone.percent + 99L) / 100L

                        Surface(
                            shape = RoundedCornerShape(18.dp),
                            color = panelBg,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(
                                modifier = Modifier.padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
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
                                            imageVector = if (reached) Icons.Rounded.AutoAwesome else Icons.Rounded.Spa,
                                            contentDescription = null,
                                            tint = MaterialTheme.colorScheme.primary,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Text(
                                            text = stringResource(R.string.savings_visual_milestone_summary, milestone.title, milestone.percent, formatCurrency(milestoneTargetCents, false)),
                                            style = MaterialTheme.typography.labelLarge,
                                            fontWeight = FontWeight.Bold,
                                            color = panelTitleColor,
                                            softWrap = true
                                        )
                                    }
                                    Spacer(modifier = Modifier.width(8.dp))
                                    Surface(
                                        shape = RoundedCornerShape(10.dp),
                                        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.7f)
                                    ) {
                                        Text(
                                            text = if (reached) stringResource(R.string.savings_visual_unlocked) else stringResource(R.string.savings_visual_sparks_count, milestone.bonusTokens),
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                        )
                                    }
                                }
                                Text(
                                    text = if (reached) "\"${milestone.affirmation}\"" else milestone.previewPrompt,
                                    style = MaterialTheme.typography.bodySmall,
                                    fontStyle = if (reached) FontStyle.Italic else FontStyle.Normal,
                                    color = panelTitleColor.copy(alpha = 0.9f)
                                )
                                if (reached) {
                                    Spacer(modifier = Modifier.height(2.dp))
                                    FilledTonalButton(
                                        onClick = { onCelebrateMilestone(milestone) },
                                        shape = RoundedCornerShape(14.dp),
                                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("replay_milestone_${goal.id}_${milestone.percent}")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.EmojiEvents,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(modifier = Modifier.width(6.dp))
                                        Text(
                                            text = stringResource(R.string.savings_visual_celebrate_win),
                                            softWrap = true
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // One-Tap Next Micro-Milestone Nudge when expanded
                    if (nextMilestone != null && amountToNext > 5_000L) {
                        FilledTonalButton(
                            onClick = { onQuickDeposit(amountToNext) },
                            shape = RoundedCornerShape(16.dp),
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                                .testTag("nudge_next_milestone_${goal.id}")
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(modifier = Modifier.width(8.dp))
                            Text(
                                text = stringResource(R.string.savings_visual_unlock_action, nextMilestone.title, nextMilestone.percent, formatCurrency(amountToNext, false)),
                                softWrap = true
                            )
                        }
                    }
                }
            }

            // Show immediate 1-tap milestone boost outside the drawer only when within $50 (quick dopamine win!)
            if (nextMilestone != null && amountToNext in 1L..5_000L) {
                FilledTonalButton(
                    onClick = { onQuickDeposit(amountToNext) },
                    shape = RoundedCornerShape(16.dp),
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                        .testTag("nudge_next_milestone_${goal.id}")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoAwesome,
                        contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = stringResource(R.string.savings_visual_hit_action, nextMilestone.title, nextMilestone.percent, formatCurrency(amountToNext, false)),
                        softWrap = true
                    )
                }
            }

            // Quick Micro-Deposit Row
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedButton(
                    onClick = { onQuickDeposit(500L) },
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                ) {
                    Text(stringResource(R.string.ui_5), maxLines = 1, softWrap = false)
                }
                OutlinedButton(
                    onClick = { onQuickDeposit(2_000L) },
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                ) {
                    Text(stringResource(R.string.ui_20), maxLines = 1, softWrap = false)
                }
                Button(
                    onClick = onCustomDeposit,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1.25f)
                        .heightIn(min = 48.dp)
                ) {
                    Text(stringResource(R.string.ui_add_2), maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

/**
 * Static apothecary jar matching the redesign: soft glass, simple lid,
 * a single calm liquid fill, and one narrow specular highlight.
 */
@Composable
private fun AnimatedBotanicalJarCanvas(
    progress: Float,
    lowStimMode: Boolean,
    isComplete: Boolean,
    modifier: Modifier = Modifier
) {
    val ring = LocalKindBudgetColors.current.ring
    val primaryContainer = MaterialTheme.colorScheme.primaryContainer

    val animatedFill by animateFloatAsState(
        targetValue = progress.coerceIn(0f, 1f),
        animationSpec = tween(durationMillis = if (lowStimMode) 0 else 450, easing = FastOutSlowInEasing),
        label = "jarLiquidFill"
    )

    Canvas(modifier = modifier) {
        val w = size.width
        val h = size.height

        val lidW = w * 0.76f
        val lidH = h * 0.11f
        val lidLeft = (w - lidW) / 2f
        drawRoundRect(
            color = ring,
            topLeft = Offset(lidLeft, 0f),
            size = Size(lidW, lidH),
            cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx())
        )

        val bodyTop = lidH + 4.dp.toPx()
        val bodyLeft = w * 0.06f
        val bodyWidth = w * 0.88f
        val bodyHeight = h - bodyTop - 1.dp.toPx()
        val jarPath = Path().apply {
            addRoundRect(
                androidx.compose.ui.geometry.RoundRect(
                    left = bodyLeft,
                    top = bodyTop,
                    right = bodyLeft + bodyWidth,
                    bottom = bodyTop + bodyHeight,
                    cornerRadius = CornerRadius(10.dp.toPx(), 10.dp.toPx())
                )
            )
        }

        drawPath(
            path = jarPath,
            color = primaryContainer.copy(alpha = 0.35f)
        )

        if (animatedFill > 0.005f) {
            clipPath(jarPath) {
                val fillH = bodyHeight * animatedFill.coerceIn(0.04f, 1f)
                val surfaceY = (bodyTop + bodyHeight) - fillH
                drawRoundRect(
                    brush = Brush.verticalGradient(
                        colors = listOf(lerp(ring, Color.White, if (isComplete) 0.2f else 0.12f), ring),
                        startY = surfaceY,
                        endY = bodyTop + bodyHeight
                    ),
                    topLeft = Offset(bodyLeft + 1.dp.toPx(), surfaceY),
                    size = Size(bodyWidth - 2.dp.toPx(), fillH),
                    cornerRadius = CornerRadius(5.dp.toPx(), 5.dp.toPx())
                )
            }
        }

        drawLine(
            color = Color.White.copy(alpha = 0.55f),
            start = Offset(bodyLeft + 5.dp.toPx(), bodyTop + 11.dp.toPx()),
            end = Offset(bodyLeft + 5.dp.toPx(), bodyTop + bodyHeight - 12.dp.toPx()),
            strokeWidth = 2.dp.toPx(),
            cap = StrokeCap.Round
        )

        drawPath(
            path = jarPath,
            color = ring,
            style = Stroke(width = 1.5.dp.toPx())
        )
    }
}

/**
 * Proportional progress river with glowing micro-milestone beads at exact percentages
 * (5%, 15%, 25%, 40%, 50%, 75%, 90%, 100%) and a gentle pulsing beacon on the next win.
 */
@Composable
private fun MicroMilestoneRiverCanvas(
    progress: Float,
    nextMilestone: SavingsMicroMilestone?,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier
) {
    val pct = (progress * 100f).toInt()
    val extended = LocalKindBudgetColors.current
    Row(
        modifier = modifier,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        SavingsMilestones.all.forEach { milestone ->
            val reached = pct >= milestone.percent
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(7.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(
                        if (reached) extended.ring
                        else MaterialTheme.colorScheme.outlineVariant
                    )
            )
        }
    }
}
