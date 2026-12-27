package com.example.ui.screens

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ScreenShare
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AttachFile
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.PauseCircle
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.InputChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.example.R
import com.example.ai.AiInferenceSource
import com.example.ai.LocalAiStatus
import com.example.coach.ScreenGlanceService
import com.example.coach.ScreenGlanceSnapshot
import com.example.data.CashAccount
import com.example.data.CoachActionType
import com.example.data.CoachConfirmation
import com.example.data.FinancialSyncStatus
import com.example.finance.BudgetMoney
import com.example.ui.CoachChatMessage
import com.example.ui.CoachFailedDraft
import com.example.ui.KindBudgetUiState
import com.example.ui.components.CoachContextMemoryBanner
import com.example.ui.components.ScreenGlanceAttachedCard
import com.example.ui.components.formatCurrency
import com.example.ui.resolveCoachAction
import kotlinx.coroutines.launch
import java.util.Locale

private val STARTER_PROMPT_IDS = listOf(
    R.string.coach_starter_budget,
    R.string.coach_starter_receipt,
    R.string.coach_starter_afford,
    R.string.coach_starter_win
)

private const val MAX_COACH_ATTACHMENTS = 4
private const val MAX_COACH_INPUT_CHARS = 3800

@Composable
fun CalmCoachChatScreen(
    state: KindBudgetUiState.Ready,
    messages: List<CoachChatMessage>,
    isResponding: Boolean,
    modifier: Modifier = Modifier,
    isClearingChat: Boolean = false,
    historyUnavailable: Boolean = false,
    hasEarlierMessages: Boolean = false,
    localAiStatus: LocalAiStatus,
    preferOnDeviceAi: Boolean,
    lastInferenceSource: AiInferenceSource?,
    screenGlanceActive: Boolean,
    screenGlanceCapturing: Boolean,
    screenGlanceSnapshot: ScreenGlanceSnapshot?,
    screenGlanceNotice: String?,
    onSendMessage: (String, List<Uri>, ScreenGlanceSnapshot?) -> Boolean,
    onClearScreenSnapshot: () -> Unit,
    onDismissScreenNotice: () -> Unit,
    onExecuteAction: (CoachChatMessage, CoachConfirmation) -> Unit,
    onRetryMessage: (messageId: String, prompt: String) -> Unit,
    onRetrySaveReply: (messageId: String) -> Unit = {},
    draftToRestore: CoachFailedDraft? = null,
    onConsumeDraftToRestore: () -> Unit = {},
    onRetryHistory: () -> Unit = {},
    onLoadEarlierMessages: () -> Unit = {},
    onStopResponse: () -> Unit,
    onClearChat: () -> Unit,
    cashAccounts: List<CashAccount> = emptyList(),
    defaultAccountId: String? = null,
    onClose: (() -> Unit)? = null
) {
    val context = LocalContext.current
    val localVoiceUnavailableText = stringResource(R.string.coach_local_voice_unavailable)
    val screenNotificationRequiredText = stringResource(R.string.coach_screen_notification_required)
    val screenStartFailedText = stringResource(R.string.coach_screen_start_failed)
    val screenUnsupportedText = stringResource(R.string.coach_screen_unsupported)
    val attachmentLimitText = stringResource(R.string.coach_attachment_limit)
    val inputTooLongText = stringResource(R.string.coach_input_too_long)
    val attachmentSeparateText = stringResource(R.string.coach_attachment_separate)
    val defaultScreenPromptText = stringResource(R.string.coach_default_screen_prompt)
    val defaultFilePromptText = stringResource(R.string.coach_default_file_prompt)
    val dictatePromptText = stringResource(R.string.coach_dictate_prompt)
    val dictateUnavailableText = stringResource(R.string.coach_dictate_unavailable)
    val lifecycleOwner = LocalLifecycleOwner.current
    val coroutineScope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    var inputText by rememberSaveable { mutableStateOf("") }
    var pendingAttachments by remember { mutableStateOf<List<Uri>>(emptyList()) }
    var showAttachMenu by remember { mutableStateOf(false) }
    var showOverflowMenu by remember { mutableStateOf(false) }
    var showContextDrawer by rememberSaveable { mutableStateOf(false) }
    var showResetConfirm by remember { mutableStateOf(false) }
    var localNotice by remember { mutableStateOf<String?>(null) }
    var autoReadAloud by rememberSaveable { mutableStateOf(false) }
    var lastAutoSpokenId by remember { mutableStateOf<String?>(null) }
    var userSendScrollTick by remember { mutableIntStateOf(0) }
    val observedStreamingIds = remember { mutableStateListOf<String>() }

    LaunchedEffect(draftToRestore?.id) {
        val draft = draftToRestore ?: return@LaunchedEffect
        if (inputText.isBlank() && draft.text.isNotBlank()) {
            inputText = draft.text
        }
        if (pendingAttachments.isEmpty() && draft.attachments.isNotEmpty()) {
            pendingAttachments = draft.attachments
        }
        onConsumeDraftToRestore()
    }

    val rememberedTurnCount = remember(messages) {
        messages.count { it.isPersisted && it.id != "coach_welcome" }
    }

    // Track only replies observed streaming in this live session so old history is never auto-spoken.
    LaunchedEffect(messages) {
        messages.forEach { msg ->
            if (!msg.isUser && msg.isStreaming && msg.id !in observedStreamingIds) {
                observedStreamingIds.add(msg.id)
            }
        }
    }

    // On-device Android TextToSpeech with strict offline voice matching
    var ttsReady by remember { mutableStateOf(false) }
    var ttsHasOfflineVoice by remember { mutableStateOf(false) }
    var ttsEngine by remember { mutableStateOf<TextToSpeech?>(null) }
    DisposableEffect(context) {
        var engineRef: TextToSpeech? = null
        val engine = TextToSpeech(context.applicationContext) { status ->
            if (status == TextToSpeech.SUCCESS) {
                val activeEngine = engineRef
                val locale = Locale.getDefault()
                val offlineVoice = runCatching {
                    activeEngine?.voices
                        ?.filter { voice ->
                            !voice.isNetworkConnectionRequired &&
                                voice.locale.language.equals(locale.language, ignoreCase = true)
                        }
                        ?.sortedWith(
                            compareByDescending<android.speech.tts.Voice> {
                                it.locale.country.equals(locale.country, ignoreCase = true)
                            }.thenBy { it.latency }
                        )
                        ?.firstOrNull()
                }.getOrNull()
                if (offlineVoice != null) {
                    activeEngine?.voice = offlineVoice
                    activeEngine?.setSpeechRate(0.96f)
                    ttsHasOfflineVoice = true
                } else {
                    ttsHasOfflineVoice = false
                }
                ttsReady = true
            } else {
                ttsReady = false
                ttsHasOfflineVoice = false
            }
        }
        engineRef = engine
        ttsEngine = engine
        onDispose {
            engine.stop()
            engine.shutdown()
            ttsEngine = null
        }
    }

    // Stop speech whenever the screen backgrounds
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) {
                ttsEngine?.stop()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    val speakText: (String) -> Unit = { text ->
        if (ttsReady && ttsHasOfflineVoice) {
            ttsEngine?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "coach_${System.nanoTime()}")
        } else if (ttsReady) {
            localNotice = localVoiceUnavailableText
        }
    }

    LaunchedEffect(ttsReady, ttsHasOfflineVoice, autoReadAloud) {
        if (autoReadAloud && ttsReady && !ttsHasOfflineVoice) {
            localNotice = localVoiceUnavailableText
        }
    }

    // Auto-read only completed replies observed streaming in the current session
    val latestCompletedCoach = messages.lastOrNull {
        !it.isUser && !it.isStreaming && !it.isError && it.id != "coach_welcome"
    }
    LaunchedEffect(latestCompletedCoach?.id, autoReadAloud) {
        if (autoReadAloud &&
            latestCompletedCoach != null &&
            latestCompletedCoach.id in observedStreamingIds &&
            latestCompletedCoach.id != lastAutoSpokenId
        ) {
            lastAutoSpokenId = latestCompletedCoach.id
            speakText(latestCompletedCoach.text)
        }
    }

    val projectionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.StartActivityForResult()
    ) { result ->
        val data = result.data
        if (result.resultCode == Activity.RESULT_OK && data != null) {
            if (!ScreenGlanceService.notificationsAvailable(context)) {
                localNotice = screenNotificationRequiredText
            } else {
                runCatching {
                    ScreenGlanceService.start(context, result.resultCode, data)
                    showContextDrawer = true
                }.onFailure {
                    localNotice = screenStartFailedText
                }
            }
        }
    }

    val launchScreenProjection: () -> Unit = {
        if (!ScreenGlanceService.notificationsAvailable(context)) {
            localNotice = screenNotificationRequiredText
        } else {
            val manager = context.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
            if (manager != null) {
                projectionLauncher.launch(manager.createScreenCaptureIntent())
            } else {
                localNotice = screenUnsupportedText
            }
        }
    }

    val notifPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted && ScreenGlanceService.notificationsAvailable(context)) {
            launchScreenProjection()
        } else {
            localNotice = screenNotificationRequiredText
        }
    }

    val requestStartScreenGlance: () -> Unit = {
        onDismissScreenNotice()
        localNotice = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            notifPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            launchScreenProjection()
        }
    }

    val voiceLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.StartActivityForResult()
    ) { result ->
        if (result.resultCode == Activity.RESULT_OK) {
            val spoken = result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                ?.firstOrNull()
                ?.trim()
                .orEmpty()
            if (spoken.isNotEmpty()) {
                inputText = if (inputText.isBlank()) spoken else "$inputText $spoken"
                localNotice = null
            }
        }
    }

    val addAttachmentsSafely: (List<Uri>) -> Unit = { incoming ->
        if (incoming.isNotEmpty()) {
            val combined = (pendingAttachments + incoming).distinct()
            if (combined.size > MAX_COACH_ATTACHMENTS) {
                localNotice = attachmentLimitText
            } else {
                pendingAttachments = combined
                localNotice = null
            }
        }
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickMultipleVisualMedia(maxItems = MAX_COACH_ATTACHMENTS)
    ) { uris -> addAttachmentsSafely(uris) }

    val documentPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris -> addAttachmentsSafely(uris) }

    // Respect user reading position — never force scroll during streaming or when scrolled up,
    // while smoothly scrolling on explicit sends or when the keyboard opens at the bottom.
    val imeOpen = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    val isNearBottom by remember {
        derivedStateOf {
            val lastVisible = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            val total = listState.layoutInfo.totalItemsCount
            total <= 1 || lastVisible >= total - 2
        }
    }
    var lastMessageCount by remember { mutableIntStateOf(messages.size) }
    LaunchedEffect(messages.size) {
        if (messages.isNotEmpty() && messages.size > lastMessageCount && isNearBottom) {
            listState.animateScrollToItem(messages.lastIndex)
        }
        lastMessageCount = messages.size
    }
    LaunchedEffect(userSendScrollTick) {
        if (userSendScrollTick > 0 && messages.isNotEmpty()) {
            listState.animateScrollToItem(messages.lastIndex)
        }
    }
    LaunchedEffect(imeOpen) {
        if (imeOpen && isNearBottom && messages.isNotEmpty()) {
            listState.animateScrollToItem(messages.lastIndex)
        }
    }

    val sendCurrentInput = {
        val trimmed = inputText.trim()
        when {
            isResponding || isClearingChat -> Unit
            trimmed.length > MAX_COACH_INPUT_CHARS -> {
                localNotice = inputTooLongText
            }
            pendingAttachments.isNotEmpty() && screenGlanceSnapshot != null -> {
                localNotice = attachmentSeparateText
            }
            trimmed.isNotEmpty() || pendingAttachments.isNotEmpty() || screenGlanceSnapshot != null -> {
                ttsEngine?.stop()
                val files = pendingAttachments
                val snap = screenGlanceSnapshot
                val prompt = when {
                    trimmed.isNotEmpty() -> trimmed
                    snap != null -> defaultScreenPromptText
                    else -> defaultFilePromptText
                }
                if (onSendMessage(prompt, files, snap)) {
                    inputText = ""
                    pendingAttachments = emptyList()
                    localNotice = null
                    userSendScrollTick += 1
                }
            }
        }
    }

    if (showResetConfirm) {
        AlertDialog(
            onDismissRequest = { showResetConfirm = false },
            title = { Text(stringResource(R.string.coach_reset_title)) },
            text = {
                Text(
                    if (hasEarlierMessages || historyUnavailable || rememberedTurnCount == 0) {
                        stringResource(R.string.coach_reset_all)
                    } else {
                        pluralStringResource(
                            R.plurals.coach_reset_explanation,
                            rememberedTurnCount,
                            rememberedTurnCount
                        )
                    }
                )
            },
            confirmButton = {
                Button(
                    onClick = {
                        showResetConfirm = false
                        ttsEngine?.stop()
                        onClearChat()
                    },
                    enabled = !isClearingChat && !isResponding,
                    modifier = Modifier.testTag("coach_confirm_clear_button")
                ) {
                    Text(stringResource(R.string.coach_reset_confirm))
                }
            },
            dismissButton = {
                TextButton(onClick = { showResetConfirm = false }) {
                    Text(stringResource(R.string.coach_reset_cancel))
                }
            }
        )
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .imePadding()
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .align(Alignment.TopCenter)
        ) {
            // Calm Header
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = if (onClose != null) 4.dp else 16.dp,
                        end = 4.dp,
                        top = 8.dp,
                        bottom = 6.dp
                    ),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (onClose != null) {
                    IconButton(
                        onClick = {
                            ttsEngine?.stop()
                            onClose()
                        },
                        modifier = Modifier.testTag("coach_close_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = stringResource(R.string.coach_close_context),
                            tint = MaterialTheme.colorScheme.onSurface
                        )
                    }
                }
                Box(
                    modifier = Modifier
                        .size(38.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = Icons.Rounded.AutoAwesome,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Spacer(modifier = Modifier.width(10.dp))
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.coach_title),
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    val aiBadge = when {
                        screenGlanceSnapshot != null -> stringResource(R.string.coach_ai_screen)
                        pendingAttachments.isNotEmpty() -> stringResource(R.string.coach_ai_attachment)
                        lastInferenceSource == AiInferenceSource.ON_DEVICE -> stringResource(R.string.coach_ai_last_device)
                        lastInferenceSource == AiInferenceSource.CLOUD -> stringResource(R.string.coach_ai_last_cloud)
                        preferOnDeviceAi && localAiStatus is LocalAiStatus.Ready -> stringResource(R.string.coach_ai_device)
                        preferOnDeviceAi && localAiStatus is LocalAiStatus.Downloading -> stringResource(R.string.coach_ai_downloading)
                        else -> stringResource(R.string.coach_ai_cloud)
                    }
                    Text(
                        text = aiBadge,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                IconButton(
                    onClick = {
                        autoReadAloud = !autoReadAloud
                        if (!autoReadAloud) {
                            ttsEngine?.stop()
                        } else if (ttsReady && !ttsHasOfflineVoice) {
                            localNotice = localVoiceUnavailableText
                        }
                    },
                    modifier = Modifier.testTag("coach_read_aloud_toggle")
                ) {
                    Icon(
                        imageVector = if (autoReadAloud) {
                            Icons.AutoMirrored.Rounded.VolumeUp
                        } else {
                            Icons.AutoMirrored.Rounded.VolumeOff
                        },
                        contentDescription = stringResource(
                            if (autoReadAloud) R.string.coach_read_off else R.string.coach_read_on
                        ),
                        tint = if (autoReadAloud) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Box {
                    IconButton(
                        onClick = { showOverflowMenu = true },
                        modifier = Modifier.testTag("coach_more_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.MoreVert,
                            contentDescription = stringResource(R.string.coach_more),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                    DropdownMenu(
                        expanded = showOverflowMenu,
                        onDismissRequest = { showOverflowMenu = false }
                    ) {
                        DropdownMenuItem(
                            text = {
                                Text(
                                    stringResource(
                                        if (screenGlanceActive) R.string.coach_stop_sharing
                                        else R.string.coach_start_sharing
                                    )
                                )
                            },
                            leadingIcon = {
                                Icon(Icons.AutoMirrored.Rounded.ScreenShare, contentDescription = null)
                            },
                            onClick = {
                                showOverflowMenu = false
                                if (screenGlanceActive) {
                                    ScreenGlanceService.stop(context)
                                } else {
                                    requestStartScreenGlance()
                                }
                            }
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.coach_new_chat)) },
                            leadingIcon = { Icon(Icons.Rounded.Refresh, contentDescription = null) },
                            enabled = !isResponding && !isClearingChat,
                            onClick = {
                                showOverflowMenu = false
                                showResetConfirm = true
                            },
                            modifier = Modifier.testTag("coach_reset_chat_button")
                        )
                    }
                }
            }

            // Context, Conversation Memory & Live Screen Glance Banner
            CoachContextMemoryBanner(
                state = state,
                rememberedTurnCount = rememberedTurnCount,
                screenGlanceActive = screenGlanceActive,
                screenGlanceCapturing = screenGlanceCapturing,
                expanded = showContextDrawer,
                onToggleExpanded = { showContextDrawer = !showContextDrawer },
                onStartScreenGlance = requestStartScreenGlance,
                onCaptureScreenNow = { ScreenGlanceService.captureNow(context, openCoachAfter = false) },
                onStopScreenGlance = { ScreenGlanceService.stop(context) }
            )

            if (historyUnavailable || isClearingChat) {
                Surface(
                    color = MaterialTheme.colorScheme.surfaceContainerLow,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 4.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (isClearingChat) {
                            CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                        }
                        Text(
                            text = stringResource(
                                if (isClearingChat) R.string.coach_clearing
                                else R.string.coach_history_unavailable
                            ),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f)
                        )
                        if (historyUnavailable && !isClearingChat) {
                            TextButton(
                                onClick = onRetryHistory,
                                modifier = Modifier.heightIn(min = 48.dp)
                            ) {
                                Text(stringResource(R.string.coach_retry))
                            }
                        }
                    }
                }
            }

            HorizontalDivider(
                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)
            )

            // Message Thread + Jump-to-Latest Button
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
            ) {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (hasEarlierMessages) {
                        item(key = "load_earlier_history") {
                            Box(
                                modifier = Modifier.fillMaxWidth(),
                                contentAlignment = Alignment.Center
                            ) {
                                OutlinedButton(
                                    onClick = onLoadEarlierMessages,
                                    enabled = !isClearingChat,
                                    modifier = Modifier
                                        .heightIn(min = 48.dp)
                                        .testTag("coach_load_earlier_button")
                                ) {
                                    Text(stringResource(R.string.coach_load_earlier))
                                }
                            }
                        }
                    }
                    items(messages, key = { it.id }) { msg ->
                        ChatBubbleRow(
                            state = state,
                            message = msg,
                            cashAccounts = cashAccounts,
                            defaultAccountId = defaultAccountId,
                            isClearingChat = isClearingChat,
                            onExecuteAction = { confirmation -> onExecuteAction(msg, confirmation) },
                            onSpeakMessage = { speakText(msg.text) },
                            onRetry = {
                                val prompt = msg.retryPrompt
                                if (!prompt.isNullOrBlank()) {
                                    onRetryMessage(msg.id, prompt)
                                }
                            },
                            onRetrySaveReply = { onRetrySaveReply(msg.id) }
                        )
                    }
                }

                if (!isNearBottom && messages.isNotEmpty()) {
                    SmallFloatingActionButton(
                        onClick = {
                            coroutineScope.launch {
                                listState.animateScrollToItem(messages.lastIndex)
                            }
                        },
                        containerColor = MaterialTheme.colorScheme.secondaryContainer,
                        contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(12.dp)
                            .testTag("coach_jump_latest_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.KeyboardArrowDown,
                            contentDescription = stringResource(R.string.coach_latest)
                        )
                    }
                }
            }

            // Starter Prompt Chips (shown when chat is fresh and no screen snapshot is docked)
            if (messages.size <= 2 && !isResponding && !isClearingChat && screenGlanceSnapshot == null) {
                FlowRow(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    STARTER_PROMPT_IDS.forEach { promptId ->
                        val prompt = stringResource(promptId)
                        SuggestionChip(
                            onClick = {
                                if (!isResponding && !isClearingChat && onSendMessage(prompt, emptyList(), null)) {
                                    userSendScrollTick += 1
                                }
                            },
                            label = {
                                Text(
                                    text = prompt,
                                    style = MaterialTheme.typography.labelMedium,
                                    maxLines = 3
                                )
                            },
                            modifier = Modifier
                                .heightIn(min = 48.dp)
                                .testTag("coach_starter_chip")
                        )
                    }
                }
            }

            val combinedNotice = screenGlanceNotice ?: localNotice
            if (combinedNotice != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = combinedNotice,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f)
                    )
                    IconButton(
                        onClick = {
                            if (screenGlanceNotice != null) onDismissScreenNotice()
                            localNotice = null
                        },
                        modifier = Modifier.testTag("coach_dismiss_notice_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Close,
                            contentDescription = stringResource(R.string.coach_dismiss_notice),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }

            // Live Screen Glance / Shared Screen Preview Card
            ScreenGlanceAttachedCard(
                snapshot = screenGlanceSnapshot,
                isCapturing = screenGlanceCapturing,
                isResponding = isResponding || isClearingChat,
                showQuickPrompts = pendingAttachments.isEmpty(),
                onAskQuickPrompt = { quickPrompt ->
                    if (!isResponding && !isClearingChat && screenGlanceSnapshot != null &&
                        onSendMessage(quickPrompt, emptyList(), screenGlanceSnapshot)
                    ) {
                        ttsEngine?.stop()
                        userSendScrollTick += 1
                    }
                },
                onClearSnapshot = onClearScreenSnapshot
            )

            // Native Composer Bar
            Surface(
                color = MaterialTheme.colorScheme.background,
                tonalElevation = 0.dp,
                modifier = Modifier.fillMaxWidth()
            ) {
                Column {
                    HorizontalDivider(
                        color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.7f)
                    )
                    if (pendingAttachments.isNotEmpty()) {
                        LazyRow(
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (screenGlanceSnapshot == null) {
                                item(key = "tax_qa_quick_chip") {
                                    val taxPrompt = stringResource(R.string.coach_tax_prompt)
                                    SuggestionChip(
                                        onClick = {
                                            if (!isResponding && !isClearingChat) {
                                                ttsEngine?.stop()
                                                val files = pendingAttachments
                                                if (onSendMessage(taxPrompt, files, null)) {
                                                    pendingAttachments = emptyList()
                                                    inputText = ""
                                                    localNotice = null
                                                }
                                            }
                                        },
                                        label = {
                                            Text(
                                                text = stringResource(R.string.coach_tax_qa),
                                                style = MaterialTheme.typography.labelMedium,
                                                fontWeight = FontWeight.SemiBold,
                                                maxLines = 1,
                                                softWrap = false
                                            )
                                        },
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("coach_tax_qa_chip")
                                    )
                                }
                            }
                            items(pendingAttachments.indices.toList()) { idx ->
                                val uri = pendingAttachments[idx]
                                val mime = context.contentResolver.getType(uri).orEmpty()
                                val isImage = mime.startsWith("image/")
                                InputChip(
                                    selected = true,
                                    onClick = {
                                        pendingAttachments = pendingAttachments.filterIndexed { i, _ -> i != idx }
                                    },
                                    leadingIcon = {
                                        Icon(
                                            imageVector = if (isImage) Icons.Rounded.Image else Icons.Rounded.Description,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                    },
                                    trailingIcon = {
                                        Icon(
                                            imageVector = Icons.Rounded.Close,
                                            contentDescription = stringResource(R.string.coach_remove_attachment),
                                            modifier = Modifier.size(15.dp)
                                        )
                                    },
                                    label = {
                                        Text(
                                            text = if (isImage) {
                                                stringResource(R.string.coach_image_num, idx + 1)
                                            } else {
                                                stringResource(R.string.coach_doc_num, idx + 1)
                                            },
                                            maxLines = 1,
                                            softWrap = false
                                        )
                                    },
                                    modifier = Modifier.heightIn(min = 48.dp)
                                )
                            }
                        }
                    }
                    Surface(
                        shape = RoundedCornerShape(24.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 16.dp, vertical = 8.dp)
                    ) {
                        Column(modifier = Modifier.padding(6.dp)) {
                            OutlinedTextField(
                                value = inputText,
                                onValueChange = { inputText = it },
                                placeholder = {
                                    Text(
                                        text = stringResource(
                                            if (screenGlanceSnapshot != null || pendingAttachments.isNotEmpty()) {
                                                R.string.coach_question_optional
                                            } else {
                                                R.string.coach_message_placeholder
                                            }
                                        ),
                                        style = MaterialTheme.typography.bodyMedium,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                },
                                maxLines = 4,
                                shape = RoundedCornerShape(16.dp),
                                colors = OutlinedTextFieldDefaults.colors(
                                    focusedContainerColor = Color.Transparent,
                                    unfocusedContainerColor = Color.Transparent,
                                    disabledContainerColor = Color.Transparent,
                                    focusedBorderColor = Color.Transparent,
                                    unfocusedBorderColor = Color.Transparent,
                                    disabledBorderColor = Color.Transparent
                                ),
                                keyboardOptions = KeyboardOptions(
                                    capitalization = KeyboardCapitalization.Sentences,
                                    imeAction = ImeAction.Send
                                ),
                                keyboardActions = KeyboardActions(
                                    onSend = { sendCurrentInput() }
                                ),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .testTag("coach_message_input")
                            )

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                Box {
                                    IconButton(
                                        onClick = { showAttachMenu = true },
                                        enabled = !isClearingChat,
                                        modifier = Modifier.testTag("coach_attach_button")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.AttachFile,
                                            contentDescription = stringResource(R.string.coach_attach),
                                            tint = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                    }
                                    DropdownMenu(
                                        expanded = showAttachMenu,
                                        onDismissRequest = { showAttachMenu = false }
                                    ) {
                                        DropdownMenuItem(
                                            text = {
                                                Text(
                                                    stringResource(
                                                        if (screenGlanceActive) R.string.coach_capture_screen
                                                        else R.string.coach_start_sharing
                                                    )
                                                )
                                            },
                                            leadingIcon = {
                                                Icon(Icons.AutoMirrored.Rounded.ScreenShare, contentDescription = null)
                                            },
                                            onClick = {
                                                showAttachMenu = false
                                                if (screenGlanceActive) {
                                                    ScreenGlanceService.captureNow(context, openCoachAfter = false)
                                                } else {
                                                    requestStartScreenGlance()
                                                }
                                            }
                                        )
                                        DropdownMenuItem(
                                            text = { Text(stringResource(R.string.coach_photos)) },
                                            leadingIcon = { Icon(Icons.Rounded.Image, contentDescription = null) },
                                            onClick = {
                                                showAttachMenu = false
                                                photoPickerLauncher.launch(
                                                    PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                                                )
                                            }
                                        )
                                        DropdownMenuItem(
                                            text = { Text(stringResource(R.string.coach_documents)) },
                                            leadingIcon = { Icon(Icons.Rounded.Description, contentDescription = null) },
                                            onClick = {
                                                showAttachMenu = false
                                                documentPickerLauncher.launch(
                                                    arrayOf(
                                                        "application/pdf",
                                                        "text/csv",
                                                        "text/comma-separated-values",
                                                        "text/plain",
                                                        "image/*"
                                                    )
                                                )
                                            }
                                        )
                                    }
                                }

                                IconButton(
                                    onClick = {
                                        ttsEngine?.stop()
                                        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                            putExtra(
                                                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                                            )
                                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault())
                                            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                                            putExtra(
                                                RecognizerIntent.EXTRA_PROMPT,
                                                dictatePromptText
                                            )
                                        }
                                        try {
                                            voiceLauncher.launch(intent)
                                        } catch (_: Exception) {
                                            localNotice = dictateUnavailableText
                                        }
                                    },
                                    enabled = !isClearingChat,
                                    modifier = Modifier.testTag("coach_mic_input_button")
                                ) {
                                    Icon(
                                        imageVector = Icons.Rounded.Mic,
                                        contentDescription = stringResource(R.string.coach_dictate),
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }

                                Spacer(modifier = Modifier.weight(1f))

                                if (isResponding) {
                                    FilledIconButton(
                                        onClick = onStopResponse,
                                        colors = IconButtonDefaults.filledIconButtonColors(
                                            containerColor = MaterialTheme.colorScheme.errorContainer,
                                            contentColor = MaterialTheme.colorScheme.onErrorContainer
                                        ),
                                        modifier = Modifier
                                            .size(44.dp)
                                            .testTag("coach_stop_button")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Stop,
                                            contentDescription = stringResource(R.string.coach_stop_reply)
                                        )
                                    }
                                } else {
                                    Button(
                                        onClick = sendCurrentInput,
                                        enabled = !isClearingChat &&
                                            (inputText.isNotBlank() || pendingAttachments.isNotEmpty() || screenGlanceSnapshot != null),
                                        shape = RoundedCornerShape(999.dp),
                                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 9.dp),
                                        modifier = Modifier
                                            .heightIn(min = 44.dp)
                                            .testTag("coach_send_button")
                                    ) {
                                        Icon(
                                            imageVector = Icons.AutoMirrored.Rounded.Send,
                                            contentDescription = null,
                                            modifier = Modifier.size(17.dp)
                                        )
                                        Spacer(modifier = Modifier.width(5.dp))
                                        Text(
                                            text = stringResource(R.string.coach_send),
                                            maxLines = 1,
                                            softWrap = false
                                        )
                                    }
                                }
                            }
                        }
                    }
                    if (!imeOpen) {
                        Text(
                            text = stringResource(R.string.coach_cloud_disclosure),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 6.dp)
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ChatBubbleRow(
    state: KindBudgetUiState.Ready,
    message: CoachChatMessage,
    cashAccounts: List<CashAccount>,
    defaultAccountId: String?,
    isClearingChat: Boolean,
    onExecuteAction: (CoachConfirmation) -> Unit,
    onSpeakMessage: () -> Unit,
    onRetry: () -> Unit,
    onRetrySaveReply: () -> Unit
) {
    val isUser = message.isUser

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = if (isUser) Arrangement.End else Arrangement.Start,
        verticalAlignment = Alignment.Bottom
    ) {
        if (!isUser) {
            Box(
                modifier = Modifier
                    .size(30.dp)
                    .clip(CircleShape)
                    .background(
                        if (message.isError) MaterialTheme.colorScheme.errorContainer
                        else MaterialTheme.colorScheme.primaryContainer
                    ),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.AutoAwesome,
                    contentDescription = null,
                    tint = if (message.isError) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(16.dp)
                )
            }
            Spacer(modifier = Modifier.width(8.dp))
        }

        val bubbleShape = if (isUser) {
            RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp, bottomStart = 20.dp, bottomEnd = 6.dp)
        } else {
            RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp, bottomStart = 6.dp, bottomEnd = 20.dp)
        }

        val containerColor = when {
            isUser -> MaterialTheme.colorScheme.primaryContainer
            message.isError -> MaterialTheme.colorScheme.errorContainer
            else -> Color.Transparent
        }

        val contentColor = when {
            isUser -> MaterialTheme.colorScheme.onPrimaryContainer
            message.isError -> MaterialTheme.colorScheme.onErrorContainer
            else -> MaterialTheme.colorScheme.onSurface
        }

        val border = null

        val showSpeakButton = !isUser && !message.isStreaming && !message.isError && message.id != "coach_welcome"

        Surface(
            shape = bubbleShape,
            color = containerColor,
            border = border,
            tonalElevation = 0.dp,
            modifier = if (isUser) Modifier.widthIn(max = 324.dp) else Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier.padding(
                    start = 14.dp,
                    end = 14.dp,
                    top = 11.dp,
                    bottom = if (showSpeakButton) 2.dp else 11.dp
                ),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                if (message.isStreaming && message.text.isBlank()) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                            color = MaterialTheme.colorScheme.primary
                        )
                        Text(
                            text = stringResource(R.string.coach_thinking),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant
                        )
                    }
                } else {
                    val formattedText = remember(message.text, isUser) {
                        if (isUser) AnnotatedString(message.text) else formatCalmMarkdown(message.text)
                    }
                    Text(
                        text = formattedText,
                        style = MaterialTheme.typography.bodyMedium,
                        color = contentColor
                    )

                    if (message.saveUnconfirmed) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Text(
                                text = stringResource(
                                    if (isUser) R.string.coach_save_unconfirmed
                                    else R.string.coach_reply_unsaved
                                ),
                                style = MaterialTheme.typography.labelSmall,
                                color = if (isUser) {
                                    contentColor.copy(alpha = 0.85f)
                                } else {
                                    MaterialTheme.colorScheme.onSurfaceVariant
                                },
                                modifier = Modifier.weight(1f, fill = false)
                            )
                            if (!isUser && !message.isStreaming && !message.isError) {
                                TextButton(
                                    onClick = onRetrySaveReply,
                                    enabled = !isClearingChat,
                                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp),
                                    modifier = Modifier
                                        .heightIn(min = 48.dp)
                                        .testTag("coach_retry_save_button")
                                ) {
                                    Text(
                                        text = stringResource(R.string.coach_retry_save),
                                        style = MaterialTheme.typography.labelSmall
                                    )
                                }
                            }
                        }
                    }

                    if (message.isStreaming) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(12.dp),
                                strokeWidth = 1.8.dp,
                                color = MaterialTheme.colorScheme.primary
                            )
                            Text(
                                text = stringResource(R.string.coach_writing),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }

                    // Audited Tap-to-Confirm Action Card
                    val action = message.suggestedAction
                    if (action != null && !message.isStreaming) {
                        var selectedAccountId by remember(message.id, cashAccounts, defaultAccountId) {
                            mutableStateOf(
                                if (action.type == CoachActionType.LOG_SPEND) {
                                    defaultAccountId?.takeIf { id -> cashAccounts.any { it.id == id } }
                                } else null
                            )
                        }
                        val selectedAccount = remember(selectedAccountId, cashAccounts, action.type) {
                            if (action.type == CoachActionType.LOG_SPEND) {
                                selectedAccountId?.let { id -> cashAccounts.firstOrNull { it.id == id } }
                            } else null
                        }
                        val confirmation = remember(message, state, selectedAccount) {
                            resolveCoachAction(message, state, selectedAccount)
                        }
                        val (actionLabel, actionIcon) = when (action.type) {
                            CoachActionType.LOG_SPEND -> stringResource(R.string.coach_log_expense) to Icons.Rounded.Add
                            CoachActionType.IMPULSE_PAUSE -> stringResource(R.string.coach_start_pause) to Icons.Rounded.PauseCircle
                            CoachActionType.SAVINGS_DEPOSIT -> stringResource(R.string.coach_add_deposit) to Icons.Rounded.Savings
                            CoachActionType.UPDATE_BUCKET_LIMIT -> stringResource(R.string.coach_set_limit) to Icons.Rounded.Tune
                            CoachActionType.UPDATE_MONTHLY_BUDGET -> stringResource(R.string.coach_income_baseline) to Icons.Rounded.CalendarMonth
                        }
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.65f),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Column(
                                modifier = Modifier.padding(12.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.Top
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            text = actionLabel,
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.primary,
                                            fontWeight = FontWeight.Bold
                                        )
                                        Text(
                                            text = confirmation?.title ?: action.title,
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.Bold,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                        Text(
                                            text = stringResource(
                                                R.string.coach_destination_label,
                                                confirmation?.target?.name ?: action.categoryName
                                            ),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                        )
                                        if (confirmation != null) {
                                            val beforeCents = confirmation.target.expectedCents
                                            if (beforeCents != null) {
                                                val afterCents = if (confirmation.type == CoachActionType.SAVINGS_DEPOSIT) {
                                                    beforeCents + confirmation.amountCents
                                                } else {
                                                    confirmation.amountCents
                                                }
                                                Text(
                                                    text = stringResource(
                                                        R.string.coach_amount_change,
                                                        formatCurrency(BudgetMoney.dollars(beforeCents)),
                                                        formatCurrency(BudgetMoney.dollars(afterCents))
                                                    ),
                                                    style = MaterialTheme.typography.labelMedium,
                                                    color = MaterialTheme.colorScheme.primary,
                                                    fontWeight = FontWeight.SemiBold
                                                )
                                            }
                                            if (confirmation.type == CoachActionType.SAVINGS_DEPOSIT) {
                                                Text(
                                                    text = stringResource(R.string.coach_allocation_note),
                                                    style = MaterialTheme.typography.labelSmall,
                                                    color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                                )
                                            }
                                            if (confirmation.type == CoachActionType.IMPULSE_PAUSE) {
                                                Text(
                                                    text = pluralStringResource(
                                                        R.plurals.coach_pause_duration,
                                                        confirmation.coolingHours.toInt(),
                                                        confirmation.coolingHours
                                                    ),
                                                    style = MaterialTheme.typography.labelSmall,
                                                    color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                                )
                                            }
                                            if (confirmation.type == CoachActionType.LOG_SPEND && confirmation.accountName != null) {
                                                Text(
                                                    text = stringResource(
                                                        R.string.coach_account_selected,
                                                        confirmation.accountName
                                                    ),
                                                    style = MaterialTheme.typography.labelSmall,
                                                    color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                                )
                                            }
                                        }
                                    }
                                    Spacer(modifier = Modifier.width(8.dp))
                                    Text(
                                        text = formatCurrency(confirmation?.amount ?: action.amount),
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = MaterialTheme.colorScheme.primary
                                    )
                                }

                                if (action.type == CoachActionType.LOG_SPEND &&
                                    !message.actionExecuted &&
                                    message.isPersisted &&
                                    state.syncStatus == FinancialSyncStatus.CONFIRMED &&
                                    cashAccounts.isNotEmpty() &&
                                    confirmation != null
                                ) {
                                    Text(
                                        text = stringResource(R.string.coach_account_label),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                    )
                                    FlowRow(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalArrangement = Arrangement.spacedBy(4.dp)
                                    ) {
                                        FilterChip(
                                            selected = selectedAccountId == null,
                                            onClick = { selectedAccountId = null },
                                            label = {
                                                Text(
                                                    text = stringResource(R.string.coach_account_none),
                                                    maxLines = 1,
                                                    softWrap = false
                                                )
                                            },
                                            modifier = Modifier
                                                .heightIn(min = 48.dp)
                                                .testTag("coach_account_chip_none")
                                        )
                                        cashAccounts.forEach { account ->
                                            FilterChip(
                                                selected = selectedAccountId == account.id,
                                                onClick = { selectedAccountId = account.id },
                                                label = {
                                                    Text(
                                                        text = account.name,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                },
                                                modifier = Modifier
                                                    .heightIn(min = 48.dp)
                                                    .testTag("coach_account_chip_${account.id}")
                                            )
                                        }
                                    }
                                }

                                when {
                                    message.actionExecuted -> {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                                        ) {
                                            Icon(
                                                imageVector = Icons.Rounded.CheckCircle,
                                                contentDescription = null,
                                                tint = MaterialTheme.colorScheme.primary,
                                                modifier = Modifier.size(18.dp)
                                            )
                                            Text(
                                                text = stringResource(R.string.coach_action_done),
                                                style = MaterialTheme.typography.labelMedium,
                                                color = MaterialTheme.colorScheme.primary,
                                                fontWeight = FontWeight.SemiBold
                                            )
                                        }
                                    }
                                    !message.isPersisted -> {
                                        Text(
                                            text = stringResource(R.string.coach_action_unsaved),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                    }
                                    state.syncStatus != FinancialSyncStatus.CONFIRMED -> {
                                        Text(
                                            text = stringResource(R.string.coach_action_sync),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                    }
                                    action.type == CoachActionType.UPDATE_MONTHLY_BUDGET && state.budgets.isNotEmpty() -> {
                                        Text(
                                            text = stringResource(R.string.coach_action_custom_plan),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onPrimaryContainer
                                        )
                                    }
                                    confirmation == null -> {
                                        val destinationOptions = remember(action.type, state.budgets, state.savingsGoals) {
                                            when (action.type) {
                                                CoachActionType.SAVINGS_DEPOSIT -> state.savingsGoals.take(4).map { it.name }
                                                CoachActionType.UPDATE_BUCKET_LIMIT -> state.budgets.take(4).map { it.name }
                                                CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE ->
                                                    (state.budgets.take(3).map { it.name } + "General").distinct()
                                                CoachActionType.UPDATE_MONTHLY_BUDGET -> emptyList()
                                            }
                                        }
                                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                            Text(
                                                text = stringResource(R.string.coach_action_unavailable),
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onPrimaryContainer
                                            )
                                            if (destinationOptions.isNotEmpty()) {
                                                Text(
                                                    text = stringResource(
                                                        R.string.coach_action_destination_hint,
                                                        destinationOptions.joinToString(", ")
                                                    ),
                                                    style = MaterialTheme.typography.labelSmall,
                                                    color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.85f)
                                                )
                                            }
                                        }
                                    }
                                    else -> {
                                        Button(
                                            onClick = { onExecuteAction(confirmation) },
                                            enabled = !message.isExecutingAction && !isClearingChat,
                                            shape = RoundedCornerShape(14.dp),
                                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .heightIn(min = 48.dp)
                                                .testTag("coach_action_confirm_button")
                                        ) {
                                            if (message.isExecutingAction) {
                                                CircularProgressIndicator(
                                                    modifier = Modifier.size(16.dp),
                                                    strokeWidth = 2.dp
                                                )
                                                Spacer(Modifier.width(8.dp))
                                                Text(
                                                    text = stringResource(R.string.coach_saving),
                                                    maxLines = 1,
                                                    softWrap = false,
                                                    overflow = TextOverflow.Ellipsis
                                                )
                                            } else {
                                                Icon(actionIcon, contentDescription = null, modifier = Modifier.size(18.dp))
                                                Spacer(Modifier.width(6.dp))
                                                Text(
                                                    text = actionLabel,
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

                    // Subtle on-demand Read Aloud icon on completed Coach messages
                    if (showSpeakButton) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.End,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            IconButton(
                                onClick = onSpeakMessage,
                                modifier = Modifier.testTag("coach_speak_bubble_button")
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.VolumeUp,
                                    contentDescription = stringResource(R.string.coach_speak),
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.size(18.dp)
                                )
                            }
                        }
                    }
                }

                if (message.isError && !message.retryPrompt.isNullOrBlank()) {
                    Spacer(modifier = Modifier.height(2.dp))
                    OutlinedButton(
                        onClick = onRetry,
                        shape = RoundedCornerShape(14.dp),
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("coach_retry_button")
                    ) {
                        Text(stringResource(R.string.coach_retry), maxLines = 1, softWrap = false)
                    }
                }
            }
        }
    }
}

private val MARKDOWN_TOKEN_REGEX = Regex("(\\*\\*(.+?)\\*\\*|`([^`]+)`|\\*(?!\\s)(.+?)(?<!\\s)\\*)")

private fun formatCalmMarkdown(raw: String): AnnotatedString {
    val normalized = raw
        .replace(Regex("(?m)^\\s*[\\*-]\\s+"), "• ")
    return buildAnnotatedString {
        var cursor = 0
        for (match in MARKDOWN_TOKEN_REGEX.findAll(normalized)) {
            if (match.range.first > cursor) {
                append(normalized.substring(cursor, match.range.first))
            }
            val boldText = match.groups[2]?.value
            val codeText = match.groups[3]?.value
            val italicText = match.groups[4]?.value
            when {
                boldText != null -> {
                    pushStyle(SpanStyle(fontWeight = FontWeight.Bold))
                    append(boldText)
                    pop()
                }
                codeText != null -> {
                    pushStyle(SpanStyle(fontWeight = FontWeight.SemiBold))
                    append(codeText)
                    pop()
                }
                italicText != null -> {
                    pushStyle(SpanStyle(fontStyle = FontStyle.Italic))
                    append(italicText)
                    pop()
                }
            }
            cursor = match.range.last + 1
        }
        if (cursor < normalized.length) {
            append(normalized.substring(cursor))
        }
    }
}
