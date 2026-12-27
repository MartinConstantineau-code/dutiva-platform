package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import com.example.R
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CameraAlt
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.automirrored.rounded.ScreenShare
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.coach.ScreenGlanceSnapshot
import com.example.ui.KindBudgetUiState

private val SCREEN_GLANCE_QUICK_PROMPTS = listOf(
    R.string.coach_quick_afford, R.string.coach_quick_pause, R.string.coach_quick_log
)

/**
 * Compact, expandable awareness strip showing what Calm Coach currently remembers
 * (live budget, debts, bills, patterns, remembered turns, and Live Screen Glance status).
 */
@Composable
fun CoachContextMemoryBanner(
    state: KindBudgetUiState.Ready,
    rememberedTurnCount: Int,
    screenGlanceActive: Boolean,
    screenGlanceCapturing: Boolean,
    expanded: Boolean,
    onToggleExpanded: () -> Unit,
    onStartScreenGlance: () -> Unit,
    onCaptureScreenNow: () -> Unit,
    onStopScreenGlance: () -> Unit,
    modifier: Modifier = Modifier
) {
    val memoryText = pluralStringResource(R.plurals.coach_remembered_messages, rememberedTurnCount, rememberedTurnCount)
    Surface(
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        shape = RoundedCornerShape(16.dp)
    ) {
        Column {
            Row(
                modifier = Modifier.fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .clickable(role = Role.Button, onClick = onToggleExpanded)
                    .padding(horizontal = 12.dp, vertical = 10.dp)
                    .testTag("coach_context_memory_toggle"),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(Icons.Rounded.Memory, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(stringResource(R.string.coach_context), style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold)
                    Text(
                        if (state.confirmedEstimate) {
                            stringResource(R.string.coach_estimate_today, state.safeToSpendTodayCents?.let(::formatCurrency) ?: "—")
                        } else {
                            stringResource(R.string.coach_estimate_unconfirmed)
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Icon(Icons.Rounded.ExpandMore, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (screenGlanceActive) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(start = 12.dp, end = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(Icons.AutoMirrored.Rounded.ScreenShare, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                    Text(stringResource(R.string.coach_screen_active), style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite })
                    TextButton(
                        onClick = onStopScreenGlance,
                        modifier = Modifier.heightIn(min = 48.dp).testTag("coach_screen_glance_toggle")
                    ) { Text(stringResource(R.string.coach_stop_sharing)) }
                }
            }
        }
    }

    if (expanded) {
        AlertDialog(
            onDismissRequest = onToggleExpanded,
            title = { Text(stringResource(R.string.coach_context)) },
            text = {
                Column(
                    modifier = Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Text(memoryText, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                    Text(
                        listOf(
                            pluralStringResource(R.plurals.coach_buckets, state.budgets.size, state.budgets.size),
                            pluralStringResource(R.plurals.coach_entries, state.transactions.size, state.transactions.size),
                            pluralStringResource(R.plurals.coach_savings_jars, state.savingsGoals.size, state.savingsGoals.size),
                            pluralStringResource(R.plurals.coach_active_debts,
                                state.debts.count { !it.paidOff && it.currentBalanceCents > 0.0 },
                                state.debts.count { !it.paidOff && it.currentBalanceCents > 0.0 })
                        ).joinToString("\n"),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Text(stringResource(R.string.coach_context_memory_explainer),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(stringResource(if (screenGlanceActive) R.string.coach_screen_active_hint else R.string.coach_screen_hint),
                        style = MaterialTheme.typography.bodyMedium)
                    if (screenGlanceActive) {
                        FilledTonalButton(
                            onClick = { onToggleExpanded(); onCaptureScreenNow() },
                            enabled = !screenGlanceCapturing,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("coach_capture_screen_now_button")
                        ) {
                            Icon(Icons.Rounded.CameraAlt, null)
                            Spacer(Modifier.width(8.dp))
                            Text(stringResource(R.string.coach_capture_screen))
                        }
                        OutlinedButton(
                            onClick = { onToggleExpanded(); onStopScreenGlance() },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("coach_stop_screen_glance_button")
                        ) { Text(stringResource(R.string.coach_stop_sharing)) }
                    } else {
                        FilledTonalButton(
                            onClick = { onToggleExpanded(); onStartScreenGlance() },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("coach_start_screen_glance_button")
                        ) {
                            Icon(Icons.AutoMirrored.Rounded.ScreenShare, null)
                            Spacer(Modifier.width(8.dp))
                            Text(stringResource(R.string.coach_start_sharing))
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = onToggleExpanded) { Text(stringResource(R.string.coach_close_context)) }
            }
        )
    }
}

/**
 * Live preview strip docked above the composer whenever the user captures or shares
 * a screen snapshot for Calm Coach to inspect.
 */
@Composable
fun ScreenGlanceAttachedCard(
    snapshot: ScreenGlanceSnapshot?,
    isCapturing: Boolean,
    isResponding: Boolean,
    onAskQuickPrompt: (String) -> Unit,
    onClearSnapshot: () -> Unit,
    modifier: Modifier = Modifier,
    showQuickPrompts: Boolean = true
) {
    if (!isCapturing && snapshot == null) return
    var showFullPreview by remember(snapshot?.id) { mutableStateOf(false) }
    if (showFullPreview && snapshot != null) {
        AlertDialog(
            onDismissRequest = { showFullPreview = false },
            title = { Text(stringResource(R.string.coach_screen_preview)) },
            text = {
                Column(Modifier.heightIn(max = 460.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    snapshot.bitmap?.takeUnless { it.isRecycled }?.let { bitmap ->
                        Image(bitmap.asImageBitmap(), contentDescription = stringResource(R.string.coach_screen_preview),
                            modifier = Modifier.fillMaxWidth().heightIn(max = 320.dp), contentScale = ContentScale.Fit)
                    }
                    if (snapshot.ocrText.isNotBlank()) {
                        Text(stringResource(R.string.coach_screen_ocr), style = MaterialTheme.typography.labelLarge)
                        Text(snapshot.ocrText.take(3500), style = MaterialTheme.typography.bodySmall)
                    }
                    Text(stringResource(R.string.coach_screen_consent), style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = { TextButton(onClick = { showFullPreview = false }) { Text(stringResource(R.string.coach_close_context)) } }
        )
    }

    Surface(
        shape = RoundedCornerShape(18.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .testTag("coach_screen_glance_preview_card")
    ) {
        if (isCapturing) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp)
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(18.dp),
                    strokeWidth = 2.dp,
                    color = MaterialTheme.colorScheme.primary
                )
                Text(
                    text = stringResource(R.string.coach_screen_reading),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurface
                )
            }
        } else if (snapshot != null) {
            Column(
                modifier = Modifier.padding(top = 10.dp, bottom = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 12.dp, end = 4.dp)
                ) {
                    val imageBitmap = remember(snapshot.id) {
                        snapshot.bitmap?.takeIf { !it.isRecycled }?.asImageBitmap()
                    }
                    if (imageBitmap != null) {
                        Image(
                            bitmap = imageBitmap,
                            contentDescription = stringResource(R.string.coach_screen_preview),
                            contentScale = ContentScale.Fit,
                            modifier = Modifier
                                .size(width = 56.dp, height = 80.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .clickable(role = Role.Button) { showFullPreview = true }
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .size(44.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .background(MaterialTheme.colorScheme.primaryContainer),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary
                            )
                        }
                    }
                    Spacer(modifier = Modifier.width(10.dp))
                    Column(modifier = Modifier.weight(1f).clickable(role = Role.Button) { showFullPreview = true }) {
                        Text(
                            text = stringResource(R.string.coach_screen_preview),
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        val previewSnippet = snapshot.ocrText
                            .replace(Regex("\\s+"), " ")
                            .trim()
                            .ifBlank { stringResource(R.string.coach_screen_attached) }
                        Text(
                            text = previewSnippet,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    IconButton(
                        onClick = onClearSnapshot,
                        modifier = Modifier.testTag("coach_clear_screen_snapshot_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = stringResource(R.string.coach_screen_remove),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }

                Text(
                    stringResource(R.string.coach_screen_cloud_hint),
                    modifier = Modifier.padding(horizontal = 12.dp),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                if (!isResponding && showQuickPrompts) {
                    LazyRow(
                        contentPadding = PaddingValues(horizontal = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        items(SCREEN_GLANCE_QUICK_PROMPTS) { promptId ->
                            val prompt = stringResource(promptId)
                            SuggestionChip(
                                onClick = { onAskQuickPrompt(prompt) },
                                label = {
                                    Text(
                                        text = prompt,
                                        style = MaterialTheme.typography.labelMedium,
                                        maxLines = 1,
                                        softWrap = false
                                    )
                                },
                                modifier = Modifier
                                    .heightIn(min = 48.dp)
                                    .testTag("coach_screen_quick_prompt")
                            )
                        }
                    }
                }
            }
        }
    }
}
