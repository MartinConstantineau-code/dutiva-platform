package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material.icons.rounded.MoreTime
import androidx.compose.material.icons.rounded.PauseCircle
import androidx.compose.material.icons.rounded.ShoppingBag
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.ImpulseItem
import com.example.data.ImpulseStatus
import com.example.data.SavingsGoal
import com.example.ui.AiTextState
import com.example.ui.KindBudgetUiState
import com.example.ui.components.CalmProgressBar
import com.example.ui.components.EmptyCalmCard
import com.example.ui.components.SectionHeader
import com.example.ui.components.formatCountdown
import com.example.ui.components.formatCurrency
import com.example.ui.components.formatShortDate
import com.example.ui.theme.LocalKindBudgetColors
import kotlinx.coroutines.delay

@Composable
fun ImpulseShieldScreen(
    state: KindBudgetUiState.Ready,
    kindMirrorMap: Map<String, AiTextState>,
    onRequestKindMirror: (ImpulseItem) -> Unit,
    onOpenPauseSheet: () -> Unit,
    onResistItem: (ImpulseItem, SavingsGoal?) -> Unit,
    onBuyItem: (ImpulseItem) -> Unit,
    onExtendTimer: (ImpulseItem, Long) -> Unit,
    onDeleteItem: (String) -> Unit,
    modifier: Modifier = Modifier,
    onBack: (() -> Unit)? = null
) {
    if (onBack != null) {
        BackHandler(onBack = onBack)
    }

    val extended = LocalKindBudgetColors.current
    var nowMillis by remember { mutableLongStateOf(System.currentTimeMillis()) }
    var resistingTarget by remember { mutableStateOf<ImpulseItem?>(null) }
    var earlyBuyTarget by remember { mutableStateOf<ImpulseItem?>(null) }

    LaunchedEffect(state.activeCoolingItems.size) {
        if (state.activeCoolingItems.isNotEmpty()) {
            while (true) {
                nowMillis = System.currentTimeMillis()
                delay(1000L)
            }
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .let { if (onBack != null) it.statusBarsPadding() else it }
    ) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .align(Alignment.TopCenter),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 104.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            if (onBack != null) {
                item {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        IconButton(
                            onClick = onBack,
                            modifier = Modifier.testTag("impulse_shield_back_button")
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                                contentDescription = "Back to Overview"
                            )
                        }
                        Text(
                            text = "Impulse Shield",
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
            }

            // Editorial Banner
            item {
                Surface(
                    shape = RoundedCornerShape(28.dp),
                    tonalElevation = 2.dp,
                    modifier = Modifier.fillMaxWidth()
                ) {
                    Column {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(168.dp)
                        ) {
                            Image(
                                painter = painterResource(id = R.drawable.img_impulse_shield_1797626790478),
                                contentDescription = "Impulse Shield hourglass illustration",
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxSize()
                            )
                            if (extended.isDark) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .background(Color.Black.copy(alpha = 0.16f))
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(52.dp)
                                    .align(Alignment.BottomCenter)
                                    .background(
                                        Brush.verticalGradient(
                                            colors = listOf(
                                                Color.Transparent,
                                                MaterialTheme.colorScheme.surface
                                            )
                                        )
                                    )
                            )
                        }
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .background(MaterialTheme.colorScheme.surface)
                                .padding(20.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = "Impulse Shield",
                                        style = MaterialTheme.typography.headlineMedium,
                                        color = MaterialTheme.colorScheme.onSurface
                                    )
                                    Text(
                                        text = "Give your brain a gentle 24-hour breather before unplanned buys.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                            }
                            Spacer(modifier = Modifier.height(14.dp))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Surface(
                                    shape = RoundedCornerShape(16.dp),
                                    color = MaterialTheme.colorScheme.primaryContainer,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Column(modifier = Modifier.padding(12.dp)) {
                                        Text(
                                            text = "SAVED BY PAUSING",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                        Text(
                                            text = formatCurrency(state.profile.totalImpulseSavedCents),
                                            style = MaterialTheme.typography.titleLarge,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                    }
                                }
                                Surface(
                                    shape = RoundedCornerShape(16.dp),
                                    color = extended.shieldLavenderContainer,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    Column(modifier = Modifier.padding(12.dp)) {
                                        Text(
                                            text = "COOLING NOW",
                                            style = MaterialTheme.typography.labelSmall,
                                            color = extended.onShieldLavenderContainer
                                        )
                                        Text(
                                            text = "${state.activeCoolingItems.size} item${if (state.activeCoolingItems.size == 1) "" else "s"}",
                                            style = MaterialTheme.typography.titleLarge,
                                            fontWeight = FontWeight.Bold,
                                            color = extended.onShieldLavenderContainer
                                        )
                                    }
                                }
                            }
                            Spacer(modifier = Modifier.height(16.dp))
                            Button(
                                onClick = onOpenPauseSheet,
                                shape = RoundedCornerShape(18.dp),
                                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 54.dp)
                                    .testTag("shield_pause_purchase_button")
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.PauseCircle,
                                    contentDescription = null,
                                    modifier = Modifier.size(20.dp)
                                )
                                Spacer(modifier = Modifier.width(8.dp))
                                Text(
                                    text = "Pause Purchase (+30 Sparks)",
                                    style = MaterialTheme.typography.labelLarge,
                                    maxLines = 1,
                                    softWrap = false,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }
            }

            // Active Cooling Items
            item {
                SectionHeader(
                    title = "Cooling Down",
                    subtitle = "Re-read your 3 reasons with calm eyes once the timer ends"
                )
            }

            if (state.activeCoolingItems.isEmpty()) {
                item {
                    EmptyCalmCard(
                        icon = Icons.Rounded.VerifiedUser,
                        title = "No Purchases Cooling Right Now",
                        message = "Next time you feel a sudden urge to buy something unplanned, tap Pause above to start your customizable cooling timer and jot down 3 reasons."
                    )
                }
            } else {
                items(state.activeCoolingItems, key = { it.id }) { item ->
                    CoolingImpulseCard(
                        item = item,
                        nowMillis = nowMillis,
                        mirrorState = kindMirrorMap[item.id] ?: AiTextState.Idle,
                        onRequestKindMirror = { onRequestKindMirror(item) },
                        onExtend = { onExtendTimer(item, 24L) },
                        onSkipAndSave = { resistingTarget = item },
                        onBuy = {
                            if (nowMillis < item.unlockAtMillis) {
                                earlyBuyTarget = item
                            } else {
                                onBuyItem(item)
                            }
                        }
                    )
                }
            }

            // Past Decisions
            if (state.pastImpulseItems.isNotEmpty()) {
                item {
                    Spacer(modifier = Modifier.height(4.dp))
                    SectionHeader(
                        title = "Past Shield Moments",
                        subtitle = "Every pause teaches your brain calm control"
                    )
                }
                items(state.pastImpulseItems, key = { it.id }) { item ->
                    PastImpulseRow(
                        item = item,
                        onDelete = { onDeleteItem(item.id) }
                    )
                }
            }
        }
    }

    // Resist & Optional Roll-to-Savings Dialog
    resistingTarget?.let { item ->
        var chosenGoal by remember(item.id) { mutableStateOf<SavingsGoal?>(null) }
        AlertDialog(
            onDismissRequest = { resistingTarget = null },
            title = { Text("Skip ${item.itemName}?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(
                        text = "Awesome pause! You'll save ${formatCurrency(item.estimatedPriceCents)} and earn +50 Spark Tokens.",
                        style = MaterialTheme.typography.bodyMedium
                    )
                    if (state.savingsGoals.isNotEmpty()) {
                        Text(
                            text = "Optional: Roll ${formatCurrency(item.estimatedPriceCents)} straight into a Savings Jar?",
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.primary
                        )
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            state.savingsGoals.take(4).forEach { goal ->
                                FilterChip(
                                    selected = chosenGoal?.id == goal.id,
                                    onClick = {
                                        chosenGoal = if (chosenGoal?.id == goal.id) null else goal
                                    },
                                    label = { Text("${goal.name} (${formatCurrency(goal.currentAmountCents, false)}/${formatCurrency(goal.targetAmountCents, false)})") }
                                )
                            }
                        }
                    }
                }
            },
            confirmButton = {
                Button(
                    onClick = {
                        onResistItem(item, chosenGoal)
                        resistingTarget = null
                    }
                ) {
                    Text(stringResource(R.string.ui_celebrate_save))
                }
            },
            dismissButton = {
                TextButton(onClick = { resistingTarget = null }) { Text(stringResource(R.string.ui_keep_cooling)) }
            }
        )
    }

    // Gentle friction dialog if tapping Buy while timer is still cooling
    earlyBuyTarget?.let { item ->
        val left = formatCountdown(item.unlockAtMillis - nowMillis)
        AlertDialog(
            onDismissRequest = { earlyBuyTarget = null },
            title = { Text(stringResource(R.string.ui_timer_still_cooling)) },
            text = {
                Text(
                    text = "${item.itemName} still has $left left on your Impulse Shield. Waiting a bit longer often lets the urge pass — or you can proceed mindfully if you genuinely need it right now.",
                    style = MaterialTheme.typography.bodyMedium
                )
            },
            confirmButton = {
                Button(onClick = { earlyBuyTarget = null }) {
                    Text(stringResource(R.string.ui_keep_waiting))
                }
            },
            dismissButton = {
                TextButton(
                    onClick = {
                        onBuyItem(item)
                        earlyBuyTarget = null
                    }
                ) {
                    Text(stringResource(R.string.ui_log_purchase_anyway))
                }
            }
        )
    }
}

@Composable
private fun CoolingImpulseCard(
    item: ImpulseItem,
    nowMillis: Long,
    mirrorState: AiTextState,
    onRequestKindMirror: () -> Unit,
    onExtend: () -> Unit,
    onSkipAndSave: () -> Unit,
    onBuy: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    val totalDuration = (item.unlockAtMillis - item.startedAtMillis).coerceAtLeast(1L)
    val elapsed = (nowMillis - item.startedAtMillis).coerceIn(0L, totalDuration)
    val progress = (elapsed.toFloat() / totalDuration.toFloat()).coerceIn(0f, 1f)
    val remaining = (item.unlockAtMillis - nowMillis).coerceAtLeast(0L)
    val isUnlocked = remaining <= 0L

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 2.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.padding(18.dp)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = item.itemName,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "${item.categoryName} • ${item.coolingHours}h timer",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Text(
                    text = formatCurrency(item.estimatedPriceCents),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            // Live Countdown Badge
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = if (isUnlocked) MaterialTheme.colorScheme.primaryContainer else extended.shieldLavenderContainer,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Icon(
                            imageVector = if (isUnlocked) Icons.Rounded.CheckCircle else Icons.Rounded.HourglassTop,
                            contentDescription = null,
                            tint = if (isUnlocked) MaterialTheme.colorScheme.onPrimaryContainer else extended.shieldLavender,
                            modifier = Modifier.size(20.dp)
                        )
                        Text(
                            text = if (isUnlocked) "Cooling complete — decide with a clear head!" else formatCountdown(remaining),
                            style = MaterialTheme.typography.titleSmall,
                            fontWeight = FontWeight.Bold,
                            color = if (isUnlocked) MaterialTheme.colorScheme.onPrimaryContainer else extended.onShieldLavenderContainer
                        )
                    }
                    Spacer(modifier = Modifier.height(8.dp))
                    CalmProgressBar(
                        progress = progress,
                        fillColor = if (isUnlocked) MaterialTheme.colorScheme.primary else extended.shieldLavender,
                        trackColor = MaterialTheme.colorScheme.surface.copy(alpha = 0.7f),
                        height = 8.dp
                    )
                }
            }

            // Three Reasons Reflection Box
            Spacer(modifier = Modifier.height(14.dp))
            Text(
                text = "Your 3 Reasons for Wanting This",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Spacer(modifier = Modifier.height(6.dp))
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    ReasonLine(number = 1, text = item.reasonOne)
                    ReasonLine(number = 2, text = item.reasonTwo)
                    ReasonLine(number = 3, text = item.reasonThree)
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
            KindMirrorReflectionBlock(
                mirrorState = mirrorState,
                onRequestKindMirror = onRequestKindMirror
            )

            Spacer(modifier = Modifier.height(14.dp))
            Button(
                onClick = onSkipAndSave,
                shape = RoundedCornerShape(16.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.primary
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 50.dp)
                    .testTag("impulse_skip_and_save_button")
            ) {
                Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "Skip & Save ${formatCurrency(item.estimatedPriceCents, false)} (+50)",
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Spacer(modifier = Modifier.height(8.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedButton(
                    onClick = onExtend,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                ) {
                    Icon(Icons.Rounded.MoreTime, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_24h), maxLines = 1, softWrap = false)
                }
                OutlinedButton(
                    onClick = onBuy,
                    shape = RoundedCornerShape(14.dp),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1.2f)
                        .heightIn(min = 48.dp)
                ) {
                    Icon(Icons.Rounded.ShoppingBag, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(modifier = Modifier.width(6.dp))
                    Text(
                        text = if (isUnlocked) "Buy Mindfully" else "Buy Early",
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
private fun ReasonLine(number: Int, text: String) {
    Row(
        verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = "$number",
                style = MaterialTheme.typography.labelSmall,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary
            )
        }
        Text(
            text = text,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurface
        )
    }
}

@Composable
private fun KindMirrorReflectionBlock(
    mirrorState: AiTextState,
    onRequestKindMirror: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    when (mirrorState) {
        AiTextState.Idle -> {
            FilledTonalButton(
                onClick = onRequestKindMirror,
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .testTag("impulse_kind_mirror_button")
            ) {
                Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "Kind Mirror Reflection",
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        AiTextState.Loading -> {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = extended.shieldLavenderContainer.copy(alpha = 0.7f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    modifier = Modifier.padding(14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        strokeWidth = 2.dp,
                        color = extended.shieldLavender
                    )
                    Text(
                        text = "Reflecting gently on your 3 reasons...",
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onShieldLavenderContainer
                    )
                }
            }
        }
        is AiTextState.Streaming -> {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = extended.shieldLavenderContainer.copy(alpha = 0.75f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Icon(
                            Icons.Rounded.AutoAwesome,
                            contentDescription = null,
                            tint = extended.shieldLavender,
                            modifier = Modifier.size(16.dp)
                        )
                        Text(
                            text = "Kind Mirror",
                            style = MaterialTheme.typography.labelMedium,
                            fontWeight = FontWeight.Bold,
                            color = extended.onShieldLavenderContainer
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        CircularProgressIndicator(
                            modifier = Modifier.size(12.dp),
                            strokeWidth = 1.5.dp,
                            color = extended.shieldLavender
                        )
                    }
                    Text(
                        text = mirrorState.text,
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onShieldLavenderContainer
                    )
                }
            }
        }
        is AiTextState.Success -> {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = extended.shieldLavenderContainer.copy(alpha = 0.75f),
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
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Icon(
                                Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = extended.shieldLavender,
                                modifier = Modifier.size(16.dp)
                            )
                            Text(
                                text = "Kind Mirror",
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = extended.onShieldLavenderContainer
                            )
                        }
                        TextButton(
                            onClick = onRequestKindMirror,
                            modifier = Modifier.heightIn(min = 48.dp)
                        ) {
                            Text(stringResource(R.string.ui_refresh), maxLines = 1, softWrap = false)
                        }
                    }
                    Text(
                        text = mirrorState.text,
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onShieldLavenderContainer
                    )
                }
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
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = mirrorState.message,
                        style = MaterialTheme.typography.bodySmall,
                        color = extended.onGentleAlertContainer
                    )
                    TextButton(
                        onClick = onRequestKindMirror,
                        modifier = Modifier.heightIn(min = 48.dp)
                    ) {
                        Text(stringResource(R.string.ui_try_kind_mirror_again), maxLines = 1, softWrap = false)
                    }
                }
            }
        }
    }
}

@Composable
private fun PastImpulseRow(
    item: ImpulseItem,
    onDelete: () -> Unit
) {
    val extended = LocalKindBudgetColors.current
    val resisted = item.parsedStatus() == ImpulseStatus.RESISTED
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 12.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = item.itemName,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold
                    )
                    Surface(
                        shape = RoundedCornerShape(10.dp),
                        color = if (resisted) MaterialTheme.colorScheme.primaryContainer else extended.sparkGoldContainer
                    ) {
                        Text(
                            text = if (resisted) "Saved!" else "Mindful Buy",
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = if (resisted) MaterialTheme.colorScheme.onPrimaryContainer else extended.onSparkGoldContainer,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                        )
                    }
                }
                Text(
                    text = "${formatCurrency(item.estimatedPriceCents)} • ${formatShortDate(item.startedAtMillis)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            IconButton(onClick = onDelete) {
                Icon(
                    imageVector = Icons.Rounded.DeleteOutline,
                    contentDescription = "Delete ${item.itemName}",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}
