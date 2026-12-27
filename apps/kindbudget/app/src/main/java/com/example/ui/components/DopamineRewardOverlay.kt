package com.example.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.EmojiEvents
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.data.CelebrationKind
import com.example.data.DopamineCelebration
import com.example.data.RewardAnimation
import com.example.ui.theme.LocalKindBudgetColors
import com.example.ui.theme.LocalKindBudgetTextScale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

private enum class ConfettiShape {
    RIBBON,
    CIRCLE,
    DIAMOND,
    SPARKLE
}

private data class ParticleSpec(
    val angleRad: Float,
    val speedFactor: Float,
    val sizeDp: Float,
    val colorIndex: Int,
    val spinDeg: Float,
    val phaseOffset: Float,
    val originSide: Int, // 0 = left cannon, 1 = right cannon
    val shape: ConfettiShape,
    val swayAmplitude: Float
)

/**
 * Full-screen non-blocking micro-reward & positive reinforcement confetti overlay.
 * Celebrates logging savings, staying under budget, and gentle milestones while
 * respecting Low-Stimulation Mode (disabling particle bursts and bounce animations).
 */
@Composable
fun DopamineRewardOverlay(
    celebration: DopamineCelebration?,
    lowStimMode: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    showTokenPill: Boolean = true
) {
    val extended = LocalKindBudgetColors.current
    val haptic = LocalHapticFeedback.current
    val progress = remember { Animatable(0f) }
    val badgePop = remember { Animatable(1f) }
    val haloExpand = remember { Animatable(0f) }
    val timerBar = remember { Animatable(1f) }

    LaunchedEffect(celebration?.id) {
        if (celebration != null) {
            if (extended.hapticsEnabled) {
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            }
            progress.snapTo(0f)
            haloExpand.snapTo(0f)
            timerBar.snapTo(1f)
            val hasAffirmation = !celebration.affirmation.isNullOrBlank()
            val burstDurationMs = if (celebration.milestoneHighlight) 2500 else 1950
            val holdAfterBurstMs = if (hasAffirmation) 2100L else 650L
            val totalVisibleMs = if (lowStimMode) {
                if (hasAffirmation) 3000L else 2100L
            } else {
                burstDurationMs.toLong() + holdAfterBurstMs
            }

            if (!lowStimMode) {
                launch {
                    timerBar.animateTo(
                        targetValue = 0f,
                        animationSpec = tween(durationMillis = totalVisibleMs.toInt(), easing = LinearEasing)
                    )
                }
            }

            if (!lowStimMode) {
                badgePop.snapTo(0.55f)
                launch {
                    badgePop.animateTo(
                        targetValue = 1f,
                        animationSpec = spring(
                            dampingRatio = 0.45f,
                            stiffness = Spring.StiffnessMedium
                        )
                    )
                }
                launch {
                    haloExpand.animateTo(
                        targetValue = 1f,
                        animationSpec = tween(durationMillis = 900, easing = FastOutSlowInEasing)
                    )
                }
                progress.animateTo(
                    targetValue = 1f,
                    animationSpec = tween(
                        durationMillis = burstDurationMs,
                        easing = LinearOutSlowInEasing
                    )
                )
                delay(holdAfterBurstMs)
            } else {
                badgePop.snapTo(1f)
                delay(totalVisibleMs)
            }
            onDismiss()
        }
    }

    val particles = remember(celebration?.id) {
        val shapes = ConfettiShape.entries
        List(56) { idx ->
            val side = idx % 2
            // Fan upward and inward/outward from twin upper-mid cannons
            val spreadFraction = ((idx / 2) % 28) / 27f
            val baseAngleDeg = if (side == 0) {
                -118f + spreadFraction * 124f // shoots up & right-ish from left cannon
            } else {
                -62f - spreadFraction * 124f // shoots up & left-ish from right cannon
            }
            ParticleSpec(
                angleRad = (baseAngleDeg * PI / 180.0).toFloat(),
                speedFactor = 0.48f + ((idx * 17) % 11) / 14f,
                sizeDp = 6.5f + ((idx * 13) % 8),
                colorIndex = idx % 5,
                spinDeg = ((idx * 53) % 360).toFloat(),
                phaseOffset = ((idx * 29) % 100) / 100f,
                originSide = side,
                shape = shapes[idx % shapes.size],
                swayAmplitude = 14f + ((idx * 19) % 24)
            )
        }
    }

    Box(modifier = modifier.fillMaxSize()) {
        if (celebration != null && !lowStimMode && progress.value < 0.99f) {
            val palette = listOf(
                extended.sparkGold,
                MaterialTheme.colorScheme.primary,
                MaterialTheme.colorScheme.tertiary,
                extended.shieldLavender,
                MaterialTheme.colorScheme.secondary
            )
            Canvas(modifier = Modifier.fillMaxSize()) {
                val p = progress.value
                val alpha = (1f - ((p - 0.68f).coerceAtLeast(0f) / 0.32f)).coerceIn(0f, 1f)
                when (celebration.animation) {
                    RewardAnimation.STARBURST -> drawStarburst(p, alpha, particles, palette)
                    RewardAnimation.LEAF_SHOWER -> drawLeafShower(p, alpha, particles, palette)
                    RewardAnimation.FIREFLY_GLOW -> drawFireflyGlow(p, alpha, particles, palette)
                    RewardAnimation.AURORA_RIPPLE -> drawAuroraRipple(p, alpha, palette)
                    RewardAnimation.CONFETTI_BLOOM -> drawConfettiBloom(p, alpha, particles, palette)
                }
            }
        }

        AnimatedVisibility(
            visible = celebration != null,
            enter = if (lowStimMode) {
                fadeIn(tween(0))
            } else {
                fadeIn(tween(200)) +
                    slideInVertically(
                        initialOffsetY = { -it / 2 },
                        animationSpec = spring(
                            dampingRatio = 0.72f,
                            stiffness = Spring.StiffnessMediumLow
                        )
                    ) +
                    scaleIn(
                        initialScale = 0.92f,
                        animationSpec = spring(
                            dampingRatio = 0.72f,
                            stiffness = Spring.StiffnessMediumLow
                        )
                    )
            },
            exit = if (lowStimMode) {
                fadeOut(tween(0))
            } else {
                fadeOut(tween(200)) +
                    slideOutVertically(targetOffsetY = { -it / 3 }, animationSpec = tween(200)) +
                    scaleOut(targetScale = 0.95f, animationSpec = tween(180))
            },
            modifier = Modifier
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(top = 14.dp, start = 20.dp, end = 20.dp)
        ) {
            celebration?.let { item ->
                val accentColor = when (item.kind) {
                    CelebrationKind.SAVINGS -> MaterialTheme.colorScheme.primary
                    CelebrationKind.UNDER_BUDGET -> MaterialTheme.colorScheme.primary
                    CelebrationKind.MILESTONE -> extended.sparkGold
                    CelebrationKind.GENERAL -> extended.sparkGold
                }
                val accentContainer = when (item.kind) {
                    CelebrationKind.SAVINGS -> MaterialTheme.colorScheme.primaryContainer
                    CelebrationKind.UNDER_BUDGET -> MaterialTheme.colorScheme.primaryContainer
                    CelebrationKind.MILESTONE -> extended.sparkGoldContainer
                    CelebrationKind.GENERAL -> extended.sparkGoldContainer
                }
                val onAccentContainer = when (item.kind) {
                    CelebrationKind.SAVINGS -> MaterialTheme.colorScheme.onPrimaryContainer
                    CelebrationKind.UNDER_BUDGET -> MaterialTheme.colorScheme.onPrimaryContainer
                    CelebrationKind.MILESTONE -> extended.onSparkGoldContainer
                    CelebrationKind.GENERAL -> extended.onSparkGoldContainer
                }
                val iconVector = when {
                    item.milestoneHighlight || item.kind == CelebrationKind.MILESTONE -> Icons.Rounded.EmojiEvents
                    item.kind == CelebrationKind.SAVINGS -> Icons.Rounded.Savings
                    item.kind == CelebrationKind.UNDER_BUDGET -> Icons.Rounded.Verified
                    else -> Icons.Rounded.AutoAwesome
                }

                Surface(
                    shape = RoundedCornerShape(24.dp),
                    color = if (item.milestoneHighlight) {
                        extended.sparkGoldContainer
                    } else {
                        MaterialTheme.colorScheme.surface
                    },
                    border = BorderStroke(
                        width = 1.dp,
                        color = accentColor.copy(alpha = 0.28f)
                    ),
                    tonalElevation = 6.dp,
                    shadowElevation = 10.dp,
                    modifier = Modifier
                        .widthIn(max = 440.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(24.dp))
                        .clickable(onClick = onDismiss)
                        .testTag("dopamine_reward_banner")
                ) {
                    Column {
                        Column(
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            val largeRewardText = LocalDensity.current.fontScale * LocalKindBudgetTextScale.current >= 1.18f
                            val pillText = when {
                                showTokenPill && item.tokensEarned > 0L -> "+${item.tokensEarned}"
                                !item.badgeLabel.isNullOrBlank() -> item.badgeLabel
                                else -> null
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                // Micro-reward icon badge with spring pop & radiating celebration ring
                                Box(
                                    modifier = Modifier.size(48.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    if (!lowStimMode && haloExpand.value < 0.99f) {
                                        Canvas(modifier = Modifier.fillMaxSize()) {
                                            val h = haloExpand.value
                                            val ringAlpha = (1f - h) * 0.45f
                                            drawCircle(
                                                color = accentColor.copy(alpha = ringAlpha),
                                                radius = (size.minDimension * 0.36f) + (size.minDimension * 0.24f * h),
                                                style = Stroke(width = 2.5.dp.toPx() * (1f - h * 0.5f))
                                            )
                                        }
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .graphicsLayer {
                                                scaleX = badgePop.value
                                                scaleY = badgePop.value
                                            }
                                            .clip(CircleShape)
                                            .background(accentContainer),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Icon(
                                            imageVector = iconVector,
                                            contentDescription = null,
                                            tint = onAccentContainer,
                                            modifier = Modifier.size(22.dp)
                                        )
                                    }
                                }

                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = item.title,
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = if (item.milestoneHighlight) {
                                            extended.onSparkGoldContainer
                                        } else {
                                            MaterialTheme.colorScheme.onSurface
                                        },
                                        softWrap = true
                                    )
                                    Spacer(modifier = Modifier.height(2.dp))
                                    Text(
                                        text = item.subtitle,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = if (item.milestoneHighlight) {
                                            extended.onSparkGoldContainer.copy(alpha = 0.88f)
                                        } else {
                                            MaterialTheme.colorScheme.onSurfaceVariant
                                        },
                                        softWrap = true
                                    )
                                }

                                if (!largeRewardText && pillText != null) {
                                    Surface(
                                        shape = RoundedCornerShape(14.dp),
                                        color = if (showTokenPill && item.tokensEarned > 0L) {
                                            extended.sparkGold
                                        } else {
                                            accentContainer
                                        }
                                    ) {
                                        Text(
                                            text = pillText,
                                            style = MaterialTheme.typography.labelMedium,
                                            fontWeight = FontWeight.Bold,
                                            color = if (showTokenPill && item.tokensEarned > 0L) {
                                                Color.White
                                            } else {
                                                onAccentContainer
                                            },
                                            maxLines = 1,
                                            softWrap = false,
                                            textAlign = TextAlign.Center,
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                                        )
                                    }
                                }
                            }

                            if (largeRewardText && pillText != null) {
                                Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) {
                                    Surface(
                                        shape = RoundedCornerShape(14.dp),
                                        color = if (showTokenPill && item.tokensEarned > 0L) {
                                            extended.sparkGold
                                        } else {
                                            accentContainer
                                        }
                                    ) {
                                        Text(
                                            text = pillText,
                                            style = MaterialTheme.typography.labelMedium,
                                            fontWeight = FontWeight.Bold,
                                            color = if (showTokenPill && item.tokensEarned > 0L) {
                                                Color.White
                                            } else {
                                                onAccentContainer
                                            },
                                            maxLines = 1,
                                            softWrap = false,
                                            textAlign = TextAlign.Center,
                                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                                        )
                                    }
                                }
                            }

                            if (!item.affirmation.isNullOrBlank()) {
                                Surface(
                                    shape = RoundedCornerShape(14.dp),
                                    color = if (item.milestoneHighlight) {
                                        MaterialTheme.colorScheme.surface.copy(alpha = 0.65f)
                                    } else {
                                        MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.45f)
                                    },
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Spa,
                                            contentDescription = null,
                                            tint = MaterialTheme.colorScheme.primary,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Text(
                                            text = "\"${item.affirmation}\"",
                                            style = MaterialTheme.typography.bodySmall,
                                            fontStyle = FontStyle.Italic,
                                            color = MaterialTheme.colorScheme.onSurface,
                                            modifier = Modifier.weight(1f)
                                        )
                                    }
                                }
                            }
                        }

                        if (!lowStimMode) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(3.dp)
                                    .background(accentColor.copy(alpha = 0.12f))
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth(timerBar.value.coerceIn(0f, 1f))
                                        .height(3.dp)
                                        .background(accentColor.copy(alpha = 0.65f))
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun DrawScope.drawStarburst(
    p: Float,
    alpha: Float,
    particles: List<ParticleSpec>,
    palette: List<Color>
) {
    val cx = size.width / 2f
    val cy = size.height * 0.36f
    val maxRadius = size.minDimension * 0.55f
    particles.take(36).forEach { spec ->
        val dist = maxRadius * spec.speedFactor * p
        val x = cx + cos(spec.angleRad) * dist
        val y = cy + sin(spec.angleRad) * dist
        val r = spec.sizeDp.dp.toPx() * (0.6f + 0.5f * (1f - p))
        val color = palette[spec.colorIndex].copy(alpha = alpha)
        val starPath = Path().apply {
            moveTo(x, y - r)
            quadraticTo(x, y, x + r, y)
            quadraticTo(x, y, x, y + r)
            quadraticTo(x, y, x - r, y)
            quadraticTo(x, y, x, y - r)
            close()
        }
        rotate(degrees = spec.spinDeg + p * 90f, pivot = Offset(x, y)) {
            drawPath(starPath, color = color)
        }
    }
}

private fun DrawScope.drawLeafShower(
    p: Float,
    alpha: Float,
    particles: List<ParticleSpec>,
    palette: List<Color>
) {
    val subset = particles.take(36)
    subset.forEachIndexed { i, spec ->
        val xBase = size.width * ((i + 0.5f) / subset.size.toFloat())
        val sway = sin((p * 4f + spec.phaseOffset * 6f).toDouble()).toFloat() * 44.dp.toPx()
        val y = -40.dp.toPx() + (size.height + 120.dp.toPx()) * ((p * (0.75f + spec.speedFactor * 0.45f)) % 1.15f)
        val x = xBase + sway
        val leafW = spec.sizeDp.dp.toPx() * 1.1f
        val leafH = spec.sizeDp.dp.toPx() * 1.9f
        val color = if (i % 3 == 0) palette[0] else palette[1]
        rotate(degrees = spec.spinDeg + p * 140f, pivot = Offset(x, y)) {
            drawOval(
                color = color.copy(alpha = alpha * 0.9f),
                topLeft = Offset(x - leafW / 2f, y - leafH / 2f),
                size = Size(leafW, leafH)
            )
        }
    }
}

private fun DrawScope.drawFireflyGlow(
    p: Float,
    alpha: Float,
    particles: List<ParticleSpec>,
    palette: List<Color>
) {
    particles.take(36).forEachIndexed { i, spec ->
        val xBase = size.width * ((i * 37 % 92 + 4) / 100f)
        val drift = cos(p * 5f + spec.phaseOffset * PI * 2).toFloat() * 28.dp.toPx()
        val y = size.height * 0.85f - size.height * 0.75f * p * spec.speedFactor
        val center = Offset(xBase + drift, y)
        val radius = spec.sizeDp.dp.toPx() * 0.85f
        val glowColor = if (i % 2 == 0) palette[0] else palette[3]
        drawCircle(
            color = glowColor.copy(alpha = alpha * 0.22f),
            radius = radius * 2.4f,
            center = center
        )
        drawCircle(
            color = glowColor.copy(alpha = alpha * 0.9f),
            radius = radius * 0.7f,
            center = center
        )
    }
}

private fun DrawScope.drawAuroraRipple(
    p: Float,
    alpha: Float,
    palette: List<Color>
) {
    val center = Offset(size.width / 2f, size.height * 0.42f)
    val maxR = size.maxDimension * 0.65f
    for (ring in 0 until 5) {
        val localP = ((p * 1.3f) - ring * 0.14f).coerceIn(0f, 1f)
        if (localP > 0f) {
            val ringAlpha = (1f - localP) * alpha * 0.65f
            drawCircle(
                color = palette[ring % palette.size].copy(alpha = ringAlpha),
                radius = maxR * localP,
                center = center,
                style = Stroke(width = (10.dp.toPx() * (1f - localP * 0.6f)).coerceAtLeast(2f))
            )
        }
    }
}

/**
 * Twin-cannon celebratory confetti with realistic upward arc, gravity drift,
 * air-flutter sway, 3D tumble compression, and mixed festive shapes.
 */
private fun DrawScope.drawConfettiBloom(
    p: Float,
    alpha: Float,
    particles: List<ParticleSpec>,
    palette: List<Color>
) {
    val leftOrigin = Offset(size.width * 0.24f, size.height * 0.26f)
    val rightOrigin = Offset(size.width * 0.76f, size.height * 0.26f)
    val spread = size.minDimension * 0.62f

    particles.forEach { spec ->
        val origin = if (spec.originSide == 0) leftOrigin else rightOrigin
        // Fast initial pop that slows naturally via air drag
        val dragP = 1f - (1f - p) * (1f - p)
        val sway = sin(p * 7f + spec.phaseOffset * PI * 2).toFloat() * spec.swayAmplitude.dp.toPx() * p
        val dx = cos(spec.angleRad) * spread * spec.speedFactor * dragP + sway
        val gravity = size.height * 0.56f * p * p
        val lift = sin(spec.angleRad) * spread * spec.speedFactor * dragP
        val pos = Offset(origin.x + dx, origin.y + lift + gravity)

        val tumble = (0.35 + 0.65 * abs(cos((p * 9f + spec.phaseOffset * 6f).toDouble()))).toFloat()
        val color = palette[spec.colorIndex].copy(alpha = alpha * 0.94f)
        val basePx = spec.sizeDp.dp.toPx()

        rotate(degrees = spec.spinDeg + p * 380f * if (spec.originSide == 0) 1f else -1f, pivot = pos) {
            when (spec.shape) {
                ConfettiShape.RIBBON -> {
                    val w = basePx * 1.45f
                    val h = basePx * 0.62f * tumble
                    drawRoundRect(
                        color = color,
                        topLeft = Offset(pos.x - w / 2f, pos.y - h / 2f),
                        size = Size(w, h.coerceAtLeast(2f)),
                        cornerRadius = CornerRadius(2.5.dp.toPx(), 2.5.dp.toPx())
                    )
                }
                ConfettiShape.CIRCLE -> {
                    drawCircle(
                        color = color,
                        radius = basePx * 0.44f,
                        center = pos
                    )
                }
                ConfettiShape.DIAMOND -> {
                    val rx = basePx * 0.52f * tumble
                    val ry = basePx * 0.72f
                    val path = Path().apply {
                        moveTo(pos.x, pos.y - ry)
                        lineTo(pos.x + rx, pos.y)
                        lineTo(pos.x, pos.y + ry)
                        lineTo(pos.x - rx, pos.y)
                        close()
                    }
                    drawPath(path, color = color)
                }
                ConfettiShape.SPARKLE -> {
                    val r = basePx * 0.75f
                    val path = Path().apply {
                        moveTo(pos.x, pos.y - r)
                        quadraticTo(pos.x, pos.y, pos.x + r, pos.y)
                        quadraticTo(pos.x, pos.y, pos.x, pos.y + r)
                        quadraticTo(pos.x, pos.y, pos.x - r, pos.y)
                        quadraticTo(pos.x, pos.y, pos.x, pos.y - r)
                        close()
                    }
                    drawPath(path, color = color)
                }
            }
        }
    }
}
