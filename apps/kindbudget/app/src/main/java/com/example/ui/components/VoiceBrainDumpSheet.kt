package com.example.ui.components

import android.app.Activity
import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.res.stringResource
import androidx.compose.material3.TextButton
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.ai.KindBudgetAiService
import com.example.ai.ParsedSpendDraft
import com.example.data.BudgetCategory
import com.example.data.MoodTag
import com.example.ui.BrainDumpUiState
import com.example.ui.theme.LocalKindBudgetColors
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun VoiceBrainDumpSheet(
    budgets: List<BudgetCategory>,
    brainDumpState: BrainDumpUiState,
    onParse: (transcript: String, speechAlternatives: List<String>) -> Unit,
    onCancelParse: () -> Unit,
    onConfirmDrafts: (List<ParsedSpendDraft>) -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit,
    autoLaunchVoice: Boolean = false
) {
    val sheetState = rememberBottomSheetState(
        initialValue = SheetValue.Hidden,
        enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
    )
    val scrollState = rememberScrollState()
    val extended = LocalKindBudgetColors.current
    val speechPrompt = stringResource(R.string.braindump_speech_prompt)
    val micUnavailableHint = stringResource(R.string.braindump_mic_unavailable)

    var transcript by remember { mutableStateOf("") }
    var voiceAlternatives by remember { mutableStateOf<List<String>>(emptyList()) }
    var micHint by remember { mutableStateOf<String?>(null) }
    var hasAutoLaunched by remember { mutableStateOf(false) }
    val editableDrafts = remember { mutableStateListOf<ParsedSpendDraft>() }
    var editingIndex by remember { mutableStateOf<Int?>(null) }
    var editTitle by remember { mutableStateOf("") }
    var editAmount by remember { mutableStateOf("") }
    var editCategory by remember { mutableStateOf("General") }
    var editMood by remember { mutableStateOf(MoodTag.PLANNED) }

    val availableCategories = remember(budgets) {
        (budgets.map { it.name } + "General").distinct()
    }

    LaunchedEffect(brainDumpState) {
        if (brainDumpState is BrainDumpUiState.Completed) {
            onReset()
            onDismiss()
        }
        if (brainDumpState is BrainDumpUiState.Parsed) {
            editableDrafts.clear()
            editableDrafts.addAll(brainDumpState.drafts)
            editingIndex = null
        }
        if (brainDumpState !is BrainDumpUiState.Idle) {
            scrollState.animateScrollTo(scrollState.maxValue)
        }
    }

    val voiceLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode == Activity.RESULT_OK) {
            val candidates = result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                .orEmpty()
            val cleaned = KindBudgetAiService.pickBestSpokenHypothesis(candidates)
            if (cleaned.isNotEmpty()) {
                val updated = if (transcript.isBlank()) cleaned else "$transcript, $cleaned"
                transcript = updated
                voiceAlternatives = candidates
                    .map { KindBudgetAiService.cleanSpokenSpendTranscript(it) }
                    .filter { it.isNotBlank() }
                    .distinct()
                    .take(4)
                micHint = null
                onParse(updated, candidates)
            }
        }
    }

    val launchSpeechRecognizer: () -> Unit = {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault())
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_PROMPT, speechPrompt)
        }
        try {
            voiceLauncher.launch(intent)
        } catch (_: Exception) {
            micHint = micUnavailableHint
        }
    }

    LaunchedEffect(autoLaunchVoice) {
        if (autoLaunchVoice && !hasAutoLaunched) {
            hasAutoLaunched = true
            launchSpeechRecognizer()
        }
    }

    AdaptiveWorkflowSheet(
        shape = RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp),
        onDismissRequest = {
            if (brainDumpState !is BrainDumpUiState.Saving) {
                onReset()
                onDismiss()
            }
        },
        sheetState = sheetState,
        containerColor = MaterialTheme.colorScheme.surface
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .imePadding()
                .verticalScroll(scrollState)
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.braindump_title),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = stringResource(R.string.braindump_subtitle),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                IconButton(
                    onClick = {
                        if (brainDumpState !is BrainDumpUiState.Saving) {
                            onReset()
                            onDismiss()
                        }
                    },
                    enabled = brainDumpState !is BrainDumpUiState.Saving,
                    modifier = Modifier.testTag("brain_dump_close_button")
                ) {
                    Icon(Icons.Rounded.Close, contentDescription = stringResource(R.string.braindump_close_cd))
                }
            }

            OutlinedTextField(
                value = transcript,
                onValueChange = { transcript = it },
                label = { Text(stringResource(R.string.ui_what_did_you_spend_on)) },
                placeholder = { Text(stringResource(R.string.ui_e_g_6_50_ice_matcha_44)) },
                minLines = 3,
                maxLines = 5,
                shape = RoundedCornerShape(18.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .testTag("brain_dump_input")
            )

            if (voiceAlternatives.size > 1) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = stringResource(R.string.braindump_other_matches),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        voiceAlternatives.forEach { alt ->
                            FilterChip(
                                selected = transcript.equals(alt, ignoreCase = true),
                                onClick = {
                                    transcript = alt
                                    onParse(alt, voiceAlternatives)
                                },
                                label = {
                                    Text(
                                        text = alt,
                                        maxLines = 1,
                                        softWrap = false,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            )
                        }
                    }
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                FilledTonalButton(
                    onClick = launchSpeechRecognizer,
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = 48.dp)
                        .testTag("brain_dump_mic_button")
                ) {
                    Icon(Icons.Rounded.Mic, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_speak), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
                }

                Button(
                    onClick = {
                        val cleaned = KindBudgetAiService.cleanSpokenSpendTranscript(transcript)
                        if (cleaned.isNotEmpty()) {
                            transcript = cleaned
                            onParse(cleaned, voiceAlternatives)
                        }
                    },
                    enabled = transcript.isNotBlank() && brainDumpState !is BrainDumpUiState.Parsing && brainDumpState !is BrainDumpUiState.Saving,
                    contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
                    modifier = Modifier
                        .weight(1.3f)
                        .heightIn(min = 48.dp)
                        .testTag("brain_dump_parse_button")
                ) {
                    Icon(Icons.Rounded.AutoAwesome, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(stringResource(R.string.ui_clean_sort), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
                }
            }

            if (micHint != null) {
                Text(
                    text = micHint.orEmpty(),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            when (brainDumpState) {
                BrainDumpUiState.Idle -> Unit
                BrainDumpUiState.Parsing -> {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.5.dp)
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = stringResource(R.string.braindump_sorting_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Text(
                                    text = stringResource(R.string.braindump_sorting_subtitle),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            TextButton(
                                onClick = onCancelParse,
                                modifier = Modifier.heightIn(min = 48.dp)
                            ) {
                                Text(stringResource(R.string.ui_cancel), maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
                BrainDumpUiState.Saving -> {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = MaterialTheme.colorScheme.surfaceVariant,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.5.dp)
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = stringResource(R.string.braindump_saving_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Text(
                                    text = stringResource(R.string.braindump_saving_subtitle),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }
                BrainDumpUiState.Completed -> Unit
                is BrainDumpUiState.Error -> {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        color = extended.gentleAlertContainer,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier.padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = brainDumpState.message,
                                style = MaterialTheme.typography.bodyMedium,
                                color = extended.onGentleAlertContainer
                            )
                            OutlinedButton(
                                onClick = { onParse(transcript, voiceAlternatives) },
                                modifier = Modifier.heightIn(min = 48.dp)
                            ) {
                                Text(stringResource(R.string.ui_try_again), maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
                is BrainDumpUiState.Parsed -> {
                    if (brainDumpState.cleanedTranscript.isNotBlank()) {
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.7f),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Icon(
                                    Icons.Rounded.AutoAwesome,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.primary,
                                    modifier = Modifier.size(18.dp)
                                )
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        text = stringResource(R.string.braindump_cleaned_sorted),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.primary,
                                        fontWeight = FontWeight.Bold
                                    )
                                    Text(
                                        text = brainDumpState.cleanedTranscript,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onPrimaryContainer
                                    )
                                }
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = stringResource(R.string.braindump_ready_count, editableDrafts.size),
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.SemiBold
                        )
                        Text(
                            text = stringResource(R.string.braindump_tap_pencil),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }

                    editableDrafts.forEachIndexed { index, draft ->
                        val isEditing = editingIndex == index
                        Surface(
                            shape = RoundedCornerShape(18.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            if (isEditing) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        OutlinedTextField(
                                            value = editTitle,
                                            onValueChange = { editTitle = it },
                                            label = { Text(stringResource(R.string.ui_item)) },
                                            singleLine = true,
                                            shape = RoundedCornerShape(14.dp),
                                            modifier = Modifier.weight(1.4f)
                                        )
                                        OutlinedTextField(
                                            value = editAmount,
                                            onValueChange = { raw ->
                                                if (raw.matches(Regex("^\\d*\\.?\\d{0,2}$"))) {
                                                    editAmount = raw
                                                }
                                            },
                                            label = { Text(stringResource(R.string.ui_price)) },
                                            prefix = { Text("$") },
                                            singleLine = true,
                                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                            shape = RoundedCornerShape(14.dp),
                                            modifier = Modifier.weight(1f)
                                        )
                                    }

                                    Text(
                                        text = stringResource(R.string.braindump_category_bucket),
                                        style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    FlowRow(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        availableCategories.forEach { cat ->
                                            FilterChip(
                                                selected = editCategory.equals(cat, ignoreCase = true),
                                                onClick = { editCategory = cat },
                                                label = { Text(cat, maxLines = 1, softWrap = false) }
                                            )
                                        }
                                    }

                                    Text(
                                        text = stringResource(R.string.braindump_mood_tag),
                                        style = MaterialTheme.typography.labelMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                    FlowRow(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        MoodTag.entries.forEach { tag ->
                                            FilterChip(
                                                selected = editMood == tag,
                                                onClick = { editMood = tag },
                                                label = { Text(localizedMoodTagLabel(tag), maxLines = 1, softWrap = false) }
                                            )
                                        }
                                    }

                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.End
                                    ) {
                                        OutlinedButton(
                                            onClick = { editingIndex = null },
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        ) {
                                            Text(stringResource(R.string.ui_cancel), maxLines = 1, softWrap = false)
                                        }
                                        Spacer(Modifier.width(8.dp))
                                        Button(
                                            onClick = {
                                                val parsedAmt = parseCanadianAmountCents(editAmount)
                                                val cleanTitle = editTitle.trim()
                                                if (parsedAmt != null && parsedAmt > 0L && cleanTitle.isNotEmpty()) {
                                                    editableDrafts[index] = draft.copy(
                                                        title = cleanTitle,
                                                        amountCents = parsedAmt,
                                                        categoryName = editCategory,
                                                        moodTag = editMood
                                                    )
                                                    editingIndex = null
                                                }
                                            },
                                            enabled = editTitle.isNotBlank() && (parseCanadianAmountCents(editAmount) ?: 0L) > 0L,
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        ) {
                                            Text(stringResource(R.string.ui_save), maxLines = 1, softWrap = false)
                                        }
                                    }
                                }
                            } else {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(start = 14.dp, top = 8.dp, bottom = 8.dp, end = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = draft.title,
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.SemiBold,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            text = "${draft.categoryName} • ${localizedMoodTagLabel(draft.moodTag)}",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    Text(
                                        text = formatCurrency(draft.amountCents),
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = MaterialTheme.colorScheme.primary
                                    )
                                    IconButton(
                                        onClick = {
                                            editingIndex = index
                                            editTitle = draft.title
                                            editAmount = String.format(Locale.US, "%.2f", draft.amountCents / 100.0)
                                            editCategory = draft.categoryName
                                            editMood = draft.moodTag
                                        }
                                    ) {
                                        Icon(
                                            Icons.Rounded.Edit,
                                            contentDescription = stringResource(R.string.braindump_edit_cd, draft.title)
                                        )
                                    }
                                    IconButton(
                                        onClick = {
                                            if (editingIndex == index) editingIndex = null
                                            editableDrafts.removeAt(index)
                                        }
                                    ) {
                                        Icon(
                                            Icons.Rounded.Close,
                                            contentDescription = stringResource(R.string.braindump_remove_cd, draft.title)
                                        )
                                    }
                                }
                            }
                        }
                    }

                    Spacer(Modifier.height(2.dp))
                    Button(
                        onClick = {
                            onConfirmDrafts(editableDrafts.toList())
                        },
                        enabled = editableDrafts.isNotEmpty(),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 50.dp)
                            .testTag("brain_dump_confirm_button")
                    ) {
                        Icon(Icons.Rounded.Check, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(
                            text = stringResource(R.string.braindump_log_entries, editableDrafts.size, editableDrafts.size * 15),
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

@Composable
private fun localizedMoodTagLabel(tag: MoodTag): String = when (tag) {
    MoodTag.PLANNED -> stringResource(R.string.mood_planned)
    MoodTag.ESSENTIAL -> stringResource(R.string.mood_essential)
    MoodTag.TREAT -> stringResource(R.string.mood_treat)
    MoodTag.IMPULSE -> stringResource(R.string.mood_impulse)
}
