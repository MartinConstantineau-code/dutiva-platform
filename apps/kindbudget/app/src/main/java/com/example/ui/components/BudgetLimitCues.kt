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
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.NotificationsNone
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.BudgetCategory
import com.example.finance.BudgetMoney
import com.example.ui.theme.LocalKindBudgetColors
import java.util.Locale
import kotlin.math.abs

enum class BudgetLimitTier(val priority: Int) {
    SHIFTED(3),     // > 100% of monthly limit
    NEAR_CAP(2),    // 95%..100% of monthly limit
    APPROACHING(1)  // 75%..94% of monthly limit
}

data class BudgetLimitCue(
    val bucket: BudgetCategory,
    val spent: Double,
    val limit: Double,
    val ratio: Float,
    val percent: Int,
    val remaining: Double,
    val tier: BudgetLimitTier,
    val shortChipLabel: String,
    val gentleMessage: String
)

private val fixedBillBucketKeywords = listOf(
    "rent", "mortgage", "housing", "loyer", "hypothèque", "hypotheque",
    "bills", "fixed", "utilities", "factures", "assurances", "insurance"
)

internal fun isFixedBillBucketName(name: String): Boolean {
    val lower = name.trim().lowercase(Locale.ROOT)
    return fixedBillBucketKeywords.any { lower.contains(it) }
}

fun evaluateBudgetLimitCue(
    bucket: BudgetCategory,
    spent: Double,
    monthProgressFraction: Float? = null
): BudgetLimitCue? {
    if (!bucket.monthlyLimit.isFinite() || !spent.isFinite() || bucket.monthlyLimit <= 0.0 || spent <= 0.0) {
        return null
    }
    val limitCents = runCatching { BudgetMoney.cents(bucket.monthlyLimit) }.getOrNull() ?: return null
    val spentCents = runCatching { BudgetMoney.cents(spent) }.getOrNull() ?: return null
    if (limitCents <= 0L || spentCents <= 0L) return null

    val ratio = (spentCents.toDouble() / limitCents.toDouble()).toFloat()
    val pct = BudgetMoney.percentFloor(spentCents, limitCents)
    val remainingCents = limitCents - spentCents
    val remaining = BudgetMoney.dollars(remainingCents)

    val isFixedBill = monthProgressFraction != null && isFixedBillBucketName(bucket.name)
    if (isFixedBill && spentCents <= limitCents) {
        return null
    }

    val isEarlyFastBurn = monthProgressFraction != null &&
        monthProgressFraction <= 0.45f &&
        spentCents * 100L >= limitCents * 60L &&
        ratio >= monthProgressFraction + 0.35f

    if (spentCents * 100L < limitCents * 75L && !isEarlyFastBurn) return null

    val tier = when {
        spentCents > limitCents -> BudgetLimitTier.SHIFTED
        spentCents * 100L >= limitCents * 95L -> BudgetLimitTier.NEAR_CAP
        else -> BudgetLimitTier.APPROACHING
    }

    val isOnPaceLateMonth = monthProgressFraction != null &&
        monthProgressFraction >= 0.85f &&
        ratio <= monthProgressFraction

    val chipLabel = when (tier) {
        BudgetLimitTier.SHIFTED -> "Shifted +${formatCurrency(abs(remaining), false)}"
        BudgetLimitTier.NEAR_CAP -> "Near cushion • ${formatCurrency(remaining.coerceAtLeast(0.0), false)} left"
        BudgetLimitTier.APPROACHING -> when {
            isEarlyFastBurn -> "Fast pace • $pct%"
            isOnPaceLateMonth -> "On pace • $pct%"
            else -> "Pacing • $pct%"
        }
    }

    val message = when (tier) {
        BudgetLimitTier.SHIFTED ->
            "${bucket.name} shifted by ${formatCurrency(abs(remaining), false)} — zero guilt, borrow room from another bucket in 1 tap."
        BudgetLimitTier.NEAR_CAP ->
            "${bucket.name} is right near its cushion (${formatCurrency(remaining.coerceAtLeast(0.0), false)} left) — slow down or shift room."
        BudgetLimitTier.APPROACHING -> when {
            isEarlyFastBurn ->
                "${bucket.name} is already at $pct% early in the month — ${formatCurrency(remaining, false)} left to pace gently."
            isOnPaceLateMonth ->
                "${bucket.name} is right on pace at $pct% near month-end — ${formatCurrency(remaining, false)} still left."
            else ->
                "${bucket.name} is at $pct% — ${formatCurrency(remaining, false)} left to pace gently this month."
        }
    }

    return BudgetLimitCue(
        bucket = bucket,
        spent = BudgetMoney.dollars(spentCents),
        limit = BudgetMoney.dollars(limitCents),
        ratio = ratio,
        percent = pct,
        remaining = remaining,
        tier = tier,
        shortChipLabel = chipLabel,
        gentleMessage = message
    )
}

fun computeBudgetLimitCues(
    budgets: List<BudgetCategory>,
    monthProgressFraction: Float? = null,
    spentLookup: (BudgetCategory) -> Double
): List<BudgetLimitCue> {
    return budgets
        .mapNotNull { bucket -> evaluateBudgetLimitCue(bucket, spentLookup(bucket), monthProgressFraction) }
        .sortedWith(
            compareByDescending<BudgetLimitCue> { it.tier.priority }
                .thenByDescending { it.ratio }
        )
}

/**
 * Subtle breathing cue dot for ADHD peripheral awareness (motion-free when Low-Stim is active).
 */
@Composable
fun SubtleBreathingCueDot(
    color: Color,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier,
    dotSize: Dp = 10.dp
) {
    val infinite = rememberInfiniteTransition(label = "budgetCueBreath")
    val haloAlpha by infinite.animateFloat(
        initialValue = 0.16f,
        targetValue = 0.42f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 2200, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "budgetCueHaloAlpha"
    )

    Box(
        modifier = modifier.size(dotSize * 2),
        contentAlignment = Alignment.Center
    ) {
        if (!lowStimMode) {
            Box(
                modifier = Modifier
                    .size(dotSize * 1.85f)
                    .clip(CircleShape)
                    .background(color.copy(alpha = haloAlpha))
            )
        }
        Box(
            modifier = Modifier
                .size(dotSize)
                .clip(CircleShape)
                .background(color)
        )
    }
}

/**
 * Calm progress bar with subtle 75% and 95% cushion ticks so ADHD brains
 * can visually gauge how close a category is to its monthly boundary at a glance.
 */
@Composable
fun CalmBudgetCushionBar(
    progress: Float,
    fillColor: Color,
    lowStimMode: Boolean,
    modifier: Modifier = Modifier,
    height: Dp = 11.dp
) {
    val trackColor = MaterialTheme.colorScheme.surfaceVariant
    val tickColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.35f)
    val animatedFill by animateFloatAsState(
        targetValue = progress.coerceIn(0f, 1f),
        animationSpec = tween(durationMillis = if (lowStimMode) 0 else 550, easing = FastOutSlowInEasing),
        label = "budgetCushionBarFill"
    )

    Canvas(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
    ) {
        val radius = CornerRadius(size.height / 2f, size.height / 2f)
        drawRoundRect(
            color = trackColor,
            topLeft = Offset.Zero,
            size = size,
            cornerRadius = radius
        )
        val fillW = (size.width * animatedFill).coerceIn(0f, size.width)
        if (fillW > 0f) {
            drawRoundRect(
                color = fillColor,
                topLeft = Offset.Zero,
                size = Size(fillW, size.height),
                cornerRadius = radius
            )
        }
        // Subtle 75% (soft pacing cue) and 95% (cushion edge) notch markers
        listOf(0.75f, 0.95f).forEach { mark ->
            val x = size.width * mark
            drawLine(
                color = if (animatedFill >= mark) Color.White.copy(alpha = 0.55f) else tickColor,
                start = Offset(x, size.height * 0.2f),
                end = Offset(x, size.height * 0.8f),
                strokeWidth = 1.5.dp.toPx()
            )
        }
    }
}

/**
 * Subtle Overview card surfaced only when one or more categories reach >= 75% of their limit.
 * Zero red alarms — warm honey/lavender visual cues with 1-tap navigation to rebalance buckets.
 */
@Composable
fun OverviewBudgetCuesCard(
    cues: List<BudgetLimitCue>,
    lowStimMode: Boolean,
    gentleRemindersEnabled: Boolean,
    onOpenBuckets: () -> Unit,
    onOpenCalmSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    if (cues.isEmpty()) return

    val extended = LocalKindBudgetColors.current
    val topCue = cues.first()
    val accentColor = when (topCue.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlert
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavender
        BudgetLimitTier.APPROACHING -> extended.sparkGold
    }
    val containerBg = when (topCue.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlertContainer.copy(alpha = 0.65f)
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavenderContainer.copy(alpha = 0.65f)
        BudgetLimitTier.APPROACHING -> extended.sparkGoldContainer.copy(alpha = 0.65f)
    }
    val onContainer = when (topCue.tier) {
        BudgetLimitTier.SHIFTED -> extended.onGentleAlertContainer
        BudgetLimitTier.NEAR_CAP -> extended.onShieldLavenderContainer
        BudgetLimitTier.APPROACHING -> extended.onSparkGoldContainer
    }

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = containerBg,
        border = BorderStroke(1.dp, accentColor.copy(alpha = 0.3f)),
        modifier = modifier
            .fillMaxWidth()
            .testTag("overview_budget_limit_cues_card")
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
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
                    SubtleBreathingCueDot(
                        color = accentColor,
                        lowStimMode = lowStimMode
                    )
                    Text(
                        text = if (cues.size == 1) "GENTLE BUCKET CUE" else "${cues.size} GENTLE BUCKET CUES",
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = onContainer,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surface.copy(alpha = 0.75f),
                    modifier = Modifier
                        .heightIn(min = 36.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .clickable(onClick = onOpenCalmSettings)
                        .testTag("overview_budget_cue_notify_chip")
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(
                            imageVector = if (gentleRemindersEnabled) {
                                Icons.Rounded.NotificationsActive
                            } else {
                                Icons.Rounded.NotificationsNone
                            },
                            contentDescription = null,
                            tint = if (gentleRemindersEnabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = if (gentleRemindersEnabled) "Nudges on" else "Enable nudges",
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            softWrap = false
                        )
                    }
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                cues.take(3).forEach { cue ->
                    val cueColor = when (cue.tier) {
                        BudgetLimitTier.SHIFTED -> extended.gentleAlert
                        BudgetLimitTier.NEAR_CAP -> extended.shieldLavender
                        BudgetLimitTier.APPROACHING -> extended.sparkGold
                    }
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = MaterialTheme.colorScheme.surface.copy(alpha = 0.88f),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(
                                    text = cue.bucket.name,
                                    style = MaterialTheme.typography.labelLarge,
                                    fontWeight = FontWeight.Bold,
                                    color = MaterialTheme.colorScheme.onSurface,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                Spacer(modifier = Modifier.width(8.dp))
                                Text(
                                    text = cue.shortChipLabel,
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.Bold,
                                    color = cueColor,
                                    maxLines = 1,
                                    softWrap = false
                                )
                            }
                            CalmBudgetCushionBar(
                                progress = cue.ratio.coerceIn(0f, 1f),
                                fillColor = cueColor,
                                lowStimMode = lowStimMode,
                                height = 8.dp
                            )
                        }
                    }
                }
            }

            FilledTonalButton(
                onClick = onOpenBuckets,
                shape = RoundedCornerShape(16.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .testTag("overview_budget_cues_open_buckets_button")
            ) {
                Text(stringResource(R.string.ui_review_buckets_move_room), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
                Spacer(modifier = Modifier.width(6.dp))
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.ArrowForward,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

/**
 * Calm visual banner at the top of Flexible Buckets in SpendBudgetScreen when
 * any category is approaching or past its monthly cushion.
 */
@Composable
fun BucketCushionCueStrip(
    cues: List<BudgetLimitCue>,
    lowStimMode: Boolean,
    gentleRemindersEnabled: Boolean,
    canMoveRoom: Boolean,
    onMoveRoom: () -> Unit,
    onOpenCalmSettings: () -> Unit,
    modifier: Modifier = Modifier
) {
    if (cues.isEmpty()) return

    val extended = LocalKindBudgetColors.current
    val lead = cues.first()
    val accent = when (lead.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlert
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavender
        BudgetLimitTier.APPROACHING -> extended.sparkGold
    }
    val bg = when (lead.tier) {
        BudgetLimitTier.SHIFTED -> extended.gentleAlertContainer.copy(alpha = 0.65f)
        BudgetLimitTier.NEAR_CAP -> extended.shieldLavenderContainer.copy(alpha = 0.65f)
        BudgetLimitTier.APPROACHING -> extended.sparkGoldContainer.copy(alpha = 0.65f)
    }
    val fg = when (lead.tier) {
        BudgetLimitTier.SHIFTED -> extended.onGentleAlertContainer
        BudgetLimitTier.NEAR_CAP -> extended.onShieldLavenderContainer
        BudgetLimitTier.APPROACHING -> extended.onSparkGoldContainer
    }

    Surface(
        shape = RoundedCornerShape(22.dp),
        color = bg,
        border = BorderStroke(1.dp, accent.copy(alpha = 0.28f)),
        modifier = modifier
            .fillMaxWidth()
            .testTag("buckets_cushion_cue_strip")
    ) {
        Column(
            modifier = Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                SubtleBreathingCueDot(
                    color = accent,
                    lowStimMode = lowStimMode,
                    dotSize = 9.dp
                )
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (cues.size == 1) {
                            "${lead.bucket.name} is approaching its cushion"
                        } else {
                            "${cues.size} buckets are near or past their cushion"
                        },
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = fg
                    )
                    Text(
                        text = lead.gentleMessage,
                        style = MaterialTheme.typography.bodySmall,
                        color = fg.copy(alpha = 0.88f)
                    )
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (canMoveRoom) {
                    FilledTonalButton(
                        onClick = onMoveRoom,
                        shape = RoundedCornerShape(14.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .testTag("cue_strip_move_room_button")
                    ) {
                        Icon(Icons.Rounded.SwapHoriz, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.ui_move_room), maxLines = 1, softWrap = false)
                    }
                }
                OutlinedButton(
                    onClick = onOpenCalmSettings,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .testTag("cue_strip_push_settings_button")
                ) {
                    Icon(
                        imageVector = if (gentleRemindersEnabled) {
                            Icons.Rounded.NotificationsActive
                        } else {
                            Icons.Rounded.NotificationsNone
                        },
                        contentDescription = null,
                        modifier = Modifier.size(16.dp)
                    )
                    Spacer(Modifier.width(6.dp))
                    Text(
                        text = if (gentleRemindersEnabled) "Push Nudges On" else "Enable Nudges",
                        maxLines = 1,
                        softWrap = false,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    }
}

/**
 * Inline zero-shame preview banner shown inside QuickSpendLogSheet when a typed
 * expense amount would bring the selected bucket to >= 75% of its monthly target.
 */
@Composable
fun InlineLogBudgetCuePill(
    bucket: BudgetCategory,
    projectedSpent: Double,
    modifier: Modifier = Modifier
) {
    val cue = evaluateBudgetLimitCue(bucket, projectedSpent) ?: return
    val extended = LocalKindBudgetColors.current
    val (bg, fg, accent) = when (cue.tier) {
        BudgetLimitTier.SHIFTED -> Triple(extended.gentleAlertContainer, extended.onGentleAlertContainer, extended.gentleAlert)
        BudgetLimitTier.NEAR_CAP -> Triple(extended.shieldLavenderContainer, extended.onShieldLavenderContainer, extended.shieldLavender)
        BudgetLimitTier.APPROACHING -> Triple(extended.sparkGoldContainer, extended.onSparkGoldContainer, extended.sparkGold)
    }

    Surface(
        shape = RoundedCornerShape(16.dp),
        color = bg,
        border = BorderStroke(1.dp, accent.copy(alpha = 0.3f)),
        modifier = modifier
            .fillMaxWidth()
            .testTag("inline_log_budget_cue_pill")
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Icon(
                imageVector = Icons.Rounded.Spa,
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(18.dp)
            )
            Text(
                text = "Heads-up: ${cue.gentleMessage}",
                style = MaterialTheme.typography.bodySmall,
                fontWeight = FontWeight.Medium,
                color = fg
            )
        }
    }
}
