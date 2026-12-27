package com.example

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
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
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.Savings
import androidx.compose.material.icons.outlined.Wallet
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Savings
import androidx.compose.material.icons.rounded.Wallet
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.draw.clip
import kotlinx.coroutines.delay
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.credentials.CredentialManager
import androidx.lifecycle.ViewModelProvider.AndroidViewModelFactory.Companion.APPLICATION_KEY
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.example.ai.SmartDropHistoryStore
import com.example.ai.configureAppCheck
import com.example.auth.signOutFromGoogle
import com.example.coach.ScreenGlanceService
import com.example.coach.ScreenGlanceStateHolder
import com.example.notifications.RecurringAutoLogScheduler
import com.example.data.AppearancePreferencesStore
import com.example.data.CalmPalette
import com.example.data.CashAccountRepository
import com.example.data.HomeQuickPinStore
import com.example.data.InteracTextParser
import com.example.data.KindBudgetRepository
import com.example.data.PersonalFinanceStoreFactory
import com.example.data.ForecastEventsState
import com.example.finance.PersonalForecast
import com.example.ui.screens.PersonalForecastScreen
import com.example.data.MoodTag
import com.example.data.RecurringRuleRepository
import com.example.data.ThemeMode
import com.example.data.local.LocalCashAccountRepository
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalIdentityStore
import com.example.data.local.LocalKindBudgetRepository
import com.example.data.local.LocalRecurringRuleRepository
import com.example.data.TransactionEntryType
import com.example.data.computeAccountSummary
import com.example.ui.KindBudgetUiState
import com.example.ui.KindBudgetViewModel
import com.example.ui.SnackbarActionType
import com.example.ui.components.ActionHistorySheet
import com.example.ui.components.AffordabilityPreviewSheet
import com.example.ui.components.CustomizeQuickPinsSheet
import com.example.ui.components.DailyCheckInRitualSheet
import com.example.ui.components.DopamineRewardOverlay
import com.example.ui.components.FreshStartPaydaySheet
import com.example.ui.components.ImpulsePauseSheet
import com.example.ui.components.InstantInteracLogSheet
import com.example.ui.components.QuickSpendLogSheet
import com.example.ui.components.SmartDropSheet
import com.example.ui.components.VoiceBrainDumpSheet
import com.example.ui.screens.AccountsAndRecurringScreen
import com.example.ui.screens.AdhdTaxRadarScreen
import com.example.ui.screens.AuthScreen
import com.example.ui.screens.CalmCoachChatScreen
import com.example.ui.screens.CalmOnboardingWizard
import com.example.ui.screens.GoalsDebtScreen
import com.example.ui.screens.ImpulseShieldScreen
import com.example.ui.screens.RewardsVaultScreen
import com.example.ui.screens.PaydayPlanScreen
import com.example.ui.screens.SpendBudgetScreen
import com.example.ui.screens.SpendingSummaryScreen
import com.example.ui.screens.TodayHomeScreen
import com.example.notifications.GentleReminderManager
import com.example.ui.theme.KindBudgetTheme
import com.example.widget.SafeToSpendWidgetProvider
import com.example.widget.SafeToSpendWidgetStore
import com.google.firebase.Firebase
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.auth
import com.google.firebase.firestore.FirebaseFirestore
import kotlinx.coroutines.launch

private enum class MainTab(
    val labelRes: Int,
    val selectedIcon: ImageVector,
    val unselectedIcon: ImageVector
) {
    OVERVIEW(R.string.personal_today, Icons.Rounded.Home, Icons.Outlined.Home),
    EXPENSES(R.string.personal_nav_activity, Icons.Rounded.Wallet, Icons.Outlined.Wallet),
    SAVINGS(R.string.personal_nav_goals, Icons.Rounded.Savings, Icons.Outlined.Savings),
    COACH(R.string.personal_nav_coach, Icons.Rounded.AutoAwesome, Icons.Outlined.AutoAwesome)
}

private data class PendingSharedDrop(
    val id: Int,
    val uris: List<Uri>,
    val sharedText: String?,
    val routeToCoach: Boolean = false
)

class MainActivity : ComponentActivity() {
    private val voiceDumpLaunchTick = mutableIntStateOf(0)
    private val quickLogLaunchTick = mutableIntStateOf(0)
    private val smartDropLaunchTick = mutableIntStateOf(0)
    private val coachScreenLaunchTick = mutableIntStateOf(0)
    private val pendingSharedDrop = mutableStateOf<PendingSharedDrop?>(null)
    private var nextSharedDropId = 1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureAppCheck(this, intent)
        consumeLaunchIntent(intent)
        enableEdgeToEdge()
        setContent {
            KindBudgetRoot(
                voiceDumpLaunchTick = voiceDumpLaunchTick.intValue,
                quickLogLaunchTick = quickLogLaunchTick.intValue,
                smartDropLaunchTick = smartDropLaunchTick.intValue,
                coachScreenLaunchTick = coachScreenLaunchTick.intValue,
                pendingSharedDrop = pendingSharedDrop.value,
                onConsumeSharedDrop = { pendingSharedDrop.value = null }
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        consumeLaunchIntent(intent)
    }

    private fun consumeLaunchIntent(incoming: Intent?) {
        if (incoming == null) return
        if (incoming.getBooleanExtra(ScreenGlanceService.EXTRA_OPEN_COACH_WITH_SCREEN, false)) {
            incoming.removeExtra(ScreenGlanceService.EXTRA_OPEN_COACH_WITH_SCREEN)
            coachScreenLaunchTick.intValue += 1
            return
        }
        if (incoming.getBooleanExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_VOICE_DUMP, false)) {
            incoming.removeExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_VOICE_DUMP)
            voiceDumpLaunchTick.intValue += 1
            return
        }
        if (incoming.getBooleanExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_QUICK_LOG, false)) {
            incoming.removeExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_QUICK_LOG)
            quickLogLaunchTick.intValue += 1
            return
        }
        if (incoming.getBooleanExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_SMART_DROP, false)) {
            incoming.removeExtra(SafeToSpendWidgetProvider.EXTRA_OPEN_SMART_DROP)
            smartDropLaunchTick.intValue += 1
            return
        }
        val action = incoming.action
        if (action == Intent.ACTION_SEND || action == Intent.ACTION_SEND_MULTIPLE) {
            val extractedUris = linkedSetOf<Uri>()
            if (action == Intent.ACTION_SEND) {
                val singleUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                }
                if (singleUri != null) extractedUris.add(singleUri)
            } else {
                val multiUris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incoming.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    incoming.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                }
                multiUris?.forEach { extractedUris.add(it) }
            }
            incoming.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { extractedUris.add(it) }
                }
            }
            val sharedText = incoming.getStringExtra(Intent.EXTRA_TEXT)?.trim()?.takeIf { it.isNotEmpty() }
            val routeToCoach = incoming.component?.className?.endsWith("AskCalmCoachShareAlias") == true
            if (extractedUris.isNotEmpty() || sharedText != null) {
                pendingSharedDrop.value = PendingSharedDrop(
                    id = nextSharedDropId++,
                    uris = extractedUris.toList(),
                    sharedText = sharedText,
                    routeToCoach = routeToCoach
                )
            }
            incoming.action = Intent.ACTION_MAIN
        }
    }
}

@Composable
private fun KindBudgetRoot(
    voiceDumpLaunchTick: Int,
    quickLogLaunchTick: Int,
    smartDropLaunchTick: Int,
    coachScreenLaunchTick: Int,
    pendingSharedDrop: PendingSharedDrop?,
    onConsumeSharedDrop: () -> Unit
) {
    val rootContext = androidx.compose.ui.platform.LocalContext.current
    val firebaseReady = remember(rootContext) { FirebaseApp.getApps(rootContext).isNotEmpty() }
    var currentUser by remember { mutableStateOf(if (firebaseReady) Firebase.auth.currentUser else null) }
    val localIdentityStore = remember(rootContext) { LocalIdentityStore(rootContext) }
    var localAccount by remember { mutableStateOf(localIdentityStore.getOrCreateAccount()) }
    var localEntryEnabled by remember {
        mutableStateOf(localIdentityStore.isEntryEnabled() || !firebaseReady)
    }
    var localEntrySuppressed by rememberSaveable { mutableStateOf(false) }
    var cloudSignInPreviousLocalEntry by remember { mutableStateOf<Boolean?>(null) }
    val currentLocalEntrySuppressed by rememberUpdatedState(localEntrySuppressed)

    DisposableEffect(firebaseReady) {
        if (!firebaseReady) return@DisposableEffect onDispose {}
        val listener = FirebaseAuth.AuthStateListener { auth ->
            val signedInUser = auth.currentUser
            if (signedInUser != null && localIdentityStore.isEntryEnabled() && !currentLocalEntrySuppressed) {
                // A Google auto-sign-in task cannot be cancelled once credential retrieval starts.
                // If the person chose device-local entry while that task was still completing,
                // undo the cloud sign-in instead of letting it override the newer choice.
                Firebase.auth.signOut()
                return@AuthStateListener
            }
            val previousUid = currentUser?.uid
            if (previousUid != null && signedInUser?.uid != previousUid) {
                SafeToSpendWidgetStore.clear(rootContext)
                GentleReminderManager.cancelAll(rootContext)
                RecurringAutoLogScheduler.cancel(rootContext)
                ScreenGlanceService.stop(rootContext)
                ScreenGlanceStateHolder.resetAll()
                androidx.core.app.NotificationManagerCompat.from(rootContext).cancelAll()
            }
            currentUser = auth.currentUser
        }
        Firebase.auth.addAuthStateListener(listener)
        onDispose { Firebase.auth.removeAuthStateListener(listener) }
    }

    val user = currentUser
    val localIdentity = localAccount
    val localMode = user == null && localEntryEnabled && !localEntrySuppressed
    if (user == null && !localMode) {
        val lastAppearance = remember(rootContext) { AppearancePreferencesStore(rootContext).loadLastUsed() }
        val systemDark = isSystemInDarkTheme()
        val authDark = when (lastAppearance.themeMode ?: ThemeMode.SYSTEM) {
            ThemeMode.LIGHT -> false
            ThemeMode.DARK -> true
            ThemeMode.SYSTEM -> systemDark
        }
        KindBudgetTheme(
            darkTheme = authDark,
            lowStimMode = lastAppearance.lowStimMode ?: false,
            calmPalette = lastAppearance.calmPalette ?: CalmPalette.SAGE,
            dyslexiaSpacing = lastAppearance.dyslexiaSpacing ?: false,
            textScale = when (lastAppearance.textScaleLevel ?: 0L) {
                1L -> 1.10f
                2L -> 1.22f
                else -> 1.0f
            },
            hapticsEnabled = lastAppearance.hapticsEnabled ?: true
        ) {
            AuthScreen(
                onAuthSuccess = {
                    cloudSignInPreviousLocalEntry = null
                    currentUser = Firebase.auth.currentUser
                },
                onUseDevice = {
                    cloudSignInPreviousLocalEntry = null
                    localIdentityStore.markEntryEnabled()
                    localEntryEnabled = true
                    localEntrySuppressed = false
                    localAccount = localIdentityStore.getOrCreateAccount()
                },
                autoSignInEnabled = !localEntrySuppressed,
                onCloudSignInStarted = {
                    cloudSignInPreviousLocalEntry = localIdentityStore.isEntryEnabled()
                    localIdentityStore.markEntryDisabled()
                    localEntryEnabled = false
                },
                onCloudSignInAbandoned = {
                    cloudSignInPreviousLocalEntry?.let { wasEnabled ->
                        if (wasEnabled) localIdentityStore.markEntryEnabled()
                        localEntryEnabled = wasEnabled
                    }
                    cloudSignInPreviousLocalEntry = null
                }
            )
        }
    } else {
        val uid = user?.uid ?: requireNotNull(localIdentity).ownerId
        val displayName = user?.displayName ?: localIdentity.displayName
        key(uid) {
            KindBudgetAuthenticatedShell(
                currentUserId = uid,
                initialDisplayName = displayName,
                voiceDumpLaunchTick = voiceDumpLaunchTick,
                quickLogLaunchTick = quickLogLaunchTick,
                smartDropLaunchTick = smartDropLaunchTick,
                coachScreenLaunchTick = coachScreenLaunchTick,
                pendingSharedDrop = pendingSharedDrop,
                onConsumeSharedDrop = onConsumeSharedDrop,
                isLocalAccount = localMode,
                onChooseAccount = { localEntrySuppressed = true }
            )
        }
    }
}

@Composable
private fun MissingFirebaseConfigurationScreen() {
    KindBudgetTheme {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .safeDrawingPadding()
                    .padding(24.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    text = stringResource(R.string.firebase_setup_missing_title),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center
                )
                Spacer(Modifier.height(12.dp))
                Text(
                    text = stringResource(R.string.firebase_setup_missing_body),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}

@Composable
private fun KindBudgetAuthenticatedShell(
    currentUserId: String,
    initialDisplayName: String,
    voiceDumpLaunchTick: Int,
    quickLogLaunchTick: Int,
    smartDropLaunchTick: Int,
    coachScreenLaunchTick: Int,
    pendingSharedDrop: PendingSharedDrop?,
    onConsumeSharedDrop: () -> Unit,
    isLocalAccount: Boolean,
    onChooseAccount: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val credentialManager = remember(context) { CredentialManager.create(context) }
    fun signOutOrChooseAccount() {
        ScreenGlanceService.stop(context)
        ScreenGlanceStateHolder.resetAll()
        if (isLocalAccount) onChooseAccount() else signOutFromGoogle(credentialManager, scope)
    }

    val viewModel: KindBudgetViewModel = viewModel(
        key = currentUserId,
        factory = viewModelFactory {
            initializer {
                val app = checkNotNull(this[APPLICATION_KEY]) {
                    "APPLICATION_KEY missing from CreationExtras"
                }
                val databaseId = app.getString(R.string.firestore_database_id)
                val db = if (isLocalAccount) null else FirebaseFirestore.getInstance(databaseId)
                KindBudgetViewModel(
                    repository = if (isLocalAccount) {
                        LocalKindBudgetRepository(app.applicationContext)
                    } else {
                        KindBudgetRepository(checkNotNull(db))
                    },
                    currentUserId = currentUserId,
                    initialDisplayName = initialDisplayName,
                    smartDropHistoryStore = SmartDropHistoryStore(app.applicationContext),
                    appearanceStore = AppearancePreferencesStore(app.applicationContext),
                    cashAccountRepository = if (isLocalAccount) {
                        LocalCashAccountRepository(LocalFinanceStore.get(app.applicationContext), currentUserId)
                    } else {
                        db?.let(::CashAccountRepository)
                    },
                    recurringRuleRepository = if (isLocalAccount) {
                        LocalRecurringRuleRepository(LocalFinanceStore.get(app.applicationContext), currentUserId)
                    } else {
                        db?.let(::RecurringRuleRepository)
                    },
                    homeQuickPinStore = HomeQuickPinStore(app.applicationContext),
                    coachContext = app.applicationContext
                )
            }
        }
    )

    DisposableEffect(currentUserId) {
        onDispose {
            viewModel.invalidateCoachOnUserChange()
            if (!isLocalAccount && Firebase.auth.currentUser?.uid != currentUserId) {
                ScreenGlanceService.stop(context)
                ScreenGlanceStateHolder.resetAll()
            }
        }
    }

    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val appearanceOverrides by viewModel.appearanceOverrides.collectAsStateWithLifecycle()
    val celebration by viewModel.celebration.collectAsStateWithLifecycle()
    val snackbarMessage by viewModel.snackbarMessage.collectAsStateWithLifecycle()
    val snackbarEvent by viewModel.snackbarEvent.collectAsStateWithLifecycle()
    val undoStack by viewModel.undoStack.collectAsStateWithLifecycle()
    val redoStack by viewModel.redoStack.collectAsStateWithLifecycle()
    val isApplyingUndoRedo by viewModel.isApplyingUndoRedo.collectAsStateWithLifecycle()
    val brainDumpState by viewModel.brainDumpState.collectAsStateWithLifecycle()
    val smartDropState by viewModel.smartDropState.collectAsStateWithLifecycle()
    val smartDropAutoApply by viewModel.smartDropAutoApply.collectAsStateWithLifecycle()
    val smartDropHistory by viewModel.smartDropHistory.collectAsStateWithLifecycle()
    val undoingBatchId by viewModel.undoingBatchId.collectAsStateWithLifecycle()
    val kindMirrorMap by viewModel.kindMirrorMap.collectAsStateWithLifecycle()
    val weeklyStoryState by viewModel.weeklyStoryState.collectAsStateWithLifecycle()
    val coachMessages by viewModel.coachMessages.collectAsStateWithLifecycle()
    val isCoachResponding by viewModel.isCoachResponding.collectAsStateWithLifecycle()
    val isClearingCoachChat by viewModel.clearingCoachChat.collectAsStateWithLifecycle()
    val coachHistoryUnavailable by viewModel.coachHistoryUnavailable.collectAsStateWithLifecycle()
    val coachHasEarlier by viewModel.coachHasEarlier.collectAsStateWithLifecycle()
    val coachDraftToRestore by viewModel.coachDraftToRestore.collectAsStateWithLifecycle()
    val localAiStatus by viewModel.localAiStatus.collectAsStateWithLifecycle()
    val preferOnDeviceAi by viewModel.preferOnDeviceAi.collectAsStateWithLifecycle()
    val lastCoachInferenceSource by viewModel.lastCoachInferenceSource.collectAsStateWithLifecycle()
    val cashAccounts by viewModel.cashAccounts.collectAsStateWithLifecycle()
    val recurringRules by viewModel.recurringRules.collectAsStateWithLifecycle()
    val homeQuickPins by viewModel.homeQuickPins.collectAsStateWithLifecycle()
    val defaultAccountId by viewModel.defaultAccountId.collectAsStateWithLifecycle()

    val readyState = uiState as? KindBudgetUiState.Ready
    // A review prompt appears only for an explicitly saved, server-confirmed plan whose period ended.
    var confirmedPaydayThrough by remember(currentUserId) { mutableStateOf<java.time.LocalDate?>(null) }
    LaunchedEffect(currentUserId, readyState != null) {
        confirmedPaydayThrough = null
        if (readyState != null) {
            try {
                PersonalFinanceStoreFactory.payday(context, currentUserId).observe().collect {
                    confirmedPaydayThrough = it.saved?.plan?.through?.takeIf { _ -> it.serverConfirmed }
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                // A missing permission, stale cache or unavailable plan must never fabricate a reminder.
                confirmedPaydayThrough = null
            }
        }
    }

    // Forecast writes are isolated from the financial ledger and the home estimate.
    val forecastRepository = remember(context, currentUserId) { PersonalFinanceStoreFactory.forecast(context, currentUserId) }
    var forecastState by remember(currentUserId) { mutableStateOf<ForecastEventsState?>(null) }
    var forecastError by remember(currentUserId) { mutableStateOf(false) }
    var forecastRetry by remember(currentUserId) { mutableIntStateOf(0) }
    LaunchedEffect(currentUserId, readyState != null, forecastRetry) {
        forecastState = null
        forecastError = false
        if (readyState != null) {
            try {
                forecastRepository.observe().collect {
                    forecastState = it
                    forecastError = false
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                forecastState = null
                forecastError = true
            }
        }
    }

    var previewPalette by remember { mutableStateOf<CalmPalette?>(null) }
    var previewDyslexia by remember { mutableStateOf<Boolean?>(null) }
    var previewLowStim by remember { mutableStateOf<Boolean?>(null) }

    LaunchedEffect(readyState?.profile?.onboardingCompleted) {
        if (readyState?.profile?.onboardingCompleted == true) {
            previewPalette = null
            previewDyslexia = null
            previewLowStim = null
        }
    }

    val lowStimMode = previewLowStim
        ?: appearanceOverrides.lowStimMode
        ?: (readyState?.profile?.lowStimMode ?: false)
    val calmPalette = previewPalette
        ?: appearanceOverrides.calmPalette
        ?: (readyState?.profile?.currentPalette() ?: CalmPalette.SAGE)
    val themeMode = appearanceOverrides.themeMode
        ?: (readyState?.profile?.currentThemeMode() ?: ThemeMode.SYSTEM)
    val systemDark = isSystemInDarkTheme()
    val isDarkTheme = when (themeMode) {
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
        ThemeMode.SYSTEM -> systemDark
    }
    val dyslexiaSpacing = previewDyslexia
        ?: appearanceOverrides.dyslexiaSpacing
        ?: (readyState?.profile?.dyslexiaSpacing ?: false)
    val textScale = when (appearanceOverrides.textScaleLevel ?: readyState?.profile?.textScaleLevel ?: 0L) {
        1L -> 1.10f
        2L -> 1.22f
        else -> 1.0f
    }
    val hapticsEnabled = appearanceOverrides.hapticsEnabled
        ?: (readyState?.profile?.hapticsEnabled ?: true)

    var activeTab by rememberSaveable { mutableStateOf(MainTab.OVERVIEW) }
    val tabStateHolder = rememberSaveableStateHolder()
    var spendLogRequest by rememberSaveable { mutableIntStateOf(0) }
    var spendBucketRequest by rememberSaveable { mutableIntStateOf(0) }
    var spendInsightsRequest by rememberSaveable { mutableIntStateOf(0) }
    var settingsInitialSection by remember { mutableStateOf("appearance") }
    var showRewardsVault by remember { mutableStateOf(false) }
    fun openSettings(section: String = "appearance") {
        settingsInitialSection = section
        showRewardsVault = true
    }
    var showImpulseShield by remember { mutableStateOf(false) }
    var showTaxRadar by remember { mutableStateOf(false) }
    var showSpendLogSheet by rememberSaveable { mutableStateOf(false) }
    var showVoiceDumpSheet by remember { mutableStateOf(false) }
    var autoLaunchVoiceDump by remember { mutableStateOf(false) }
    var showSmartDropSheet by remember { mutableStateOf(false) }
    var showAffordabilitySheet by remember { mutableStateOf(false) }
    var prefillSpendAmount by rememberSaveable { mutableStateOf<Long?>(null) }
    var showImpulsePauseSheet by remember { mutableStateOf(false) }
    var showFreshStartSheet by remember { mutableStateOf(false) }
    var showPaydayPlan by rememberSaveable { mutableStateOf(false) }
    var showForecast by remember(currentUserId) { mutableStateOf(false) }
    var forecastItemsFirst by remember(currentUserId) { mutableStateOf(false) }
    fun openForecast(itemsFirst: Boolean = false) {
        forecastItemsFirst = itemsFirst
        showForecast = true
    }
    var showFinanceBackup by remember { mutableStateOf(false) }
    var showGoogleDriveSync by remember { mutableStateOf(false) }
    var showDailyCheckInSheet by remember { mutableStateOf(false) }
    var showActionHistorySheet by remember { mutableStateOf(false) }
    var showAccountsScreen by rememberSaveable { mutableStateOf(false) }
    var accountsInitialTab by rememberSaveable { mutableIntStateOf(0) }
    var showInstantTextSheet by remember { mutableStateOf(false) }
    var instantTextPrefill by remember { mutableStateOf("") }
    var showCustomizePinsSheet by remember { mutableStateOf(false) }
    var localOnboardingDismissed by remember { mutableStateOf(false) }

    val snackbarHostState = remember { SnackbarHostState() }
    LaunchedEffect(snackbarMessage) {
        snackbarMessage?.let { msg ->
            snackbarHostState.showSnackbar(msg)
            viewModel.clearSnackbar()
        }
    }
    LaunchedEffect(snackbarEvent?.id) {
        val event = snackbarEvent ?: return@LaunchedEffect
        snackbarHostState.currentSnackbarData?.dismiss()
        val result = snackbarHostState.showSnackbar(
            message = event.message,
            actionLabel = event.actionLabel,
            withDismissAction = true,
            duration = if (event.actionLabel != null) SnackbarDuration.Long else SnackbarDuration.Short
        )
        viewModel.clearSnackbar()
        if (result == SnackbarResult.ActionPerformed) {
            when (event.actionType) {
                SnackbarActionType.UNDO -> viewModel.undoLastAction()
                SnackbarActionType.REDO -> viewModel.redoLastAction()
                SnackbarActionType.NONE -> Unit
            }
        }
    }

    LaunchedEffect(voiceDumpLaunchTick) {
        if (voiceDumpLaunchTick > 0) {
            showRewardsVault = false
            showImpulseShield = false
            showTaxRadar = false
            autoLaunchVoiceDump = true
            showVoiceDumpSheet = true
        }
    }

    LaunchedEffect(quickLogLaunchTick) {
        if (quickLogLaunchTick > 0) {
            showRewardsVault = false
            showImpulseShield = false
            showTaxRadar = false
            prefillSpendAmount = null
            showSpendLogSheet = true
        }
    }

    LaunchedEffect(smartDropLaunchTick) {
        if (smartDropLaunchTick > 0) {
            showRewardsVault = false
            showImpulseShield = false
            showTaxRadar = false
            showSmartDropSheet = true
        }
    }

    LaunchedEffect(coachScreenLaunchTick) {
        if (coachScreenLaunchTick > 0) {
            showRewardsVault = false
            showImpulseShield = false
            showTaxRadar = false
            showSmartDropSheet = false
            showPaydayPlan = false
            showForecast = false
            activeTab = MainTab.COACH
        }
    }

    LaunchedEffect(pendingSharedDrop?.id, readyState != null) {
        val drop = pendingSharedDrop ?: return@LaunchedEffect
        if (readyState == null) return@LaunchedEffect
        showRewardsVault = false
        showImpulseShield = false
        showTaxRadar = false
        showAccountsScreen = false
        if (drop.routeToCoach) {
            showSmartDropSheet = false
            showPaydayPlan = false
            showForecast = false
            activeTab = MainTab.COACH
            viewModel.loadSharedScreenForCoach(context, drop.uris, drop.sharedText)
        } else if (
            drop.uris.isEmpty() &&
            !drop.sharedText.isNullOrBlank() &&
            InteracTextParser.looksLikeBankOrInteracAlert(drop.sharedText)
        ) {
            showSmartDropSheet = false
            instantTextPrefill = drop.sharedText
            showInstantTextSheet = true
        } else {
            showSmartDropSheet = true
            viewModel.analyzeSmartDropUris(context, drop.uris, drop.sharedText)
        }
        onConsumeSharedDrop()
    }

    LaunchedEffect(
        readyState?.safeToSpendTodayCents,
        readyState?.remainingThisMonthCents,
        readyState?.daysLeftInMonth,
        readyState?.syncStatus,
        readyState?.asOfMillis,
        currentUserId
    ) {
        val ready = readyState
        if (ready == null || !ready.confirmedEstimate) {
            SafeToSpendWidgetStore.clear(context)
            return@LaunchedEffect
        }
        SafeToSpendWidgetStore.update(
            context = context,
            userId = currentUserId,
            safeToSpendTodayCents = ready.safeToSpendTodayCents ?: 0L,
            remainingThisMonthCents = ready.remainingThisMonthCents ?: 0L,
            daysLeftInMonth = ready.daysLeftInMonth
        )
    }

    LaunchedEffect(
        readyState?.profile?.gentleRemindersEnabled,
        readyState?.activeCoolingItems,
        readyState?.radarSummary,
        readyState?.savingsGoals,
        readyState?.syncStatus
    ) {
        val ready = readyState
        if (ready == null || ready.syncStatus != com.example.data.FinancialSyncStatus.CONFIRMED) {
            GentleReminderManager.cancelAll(context)
            return@LaunchedEffect
        }
        GentleReminderManager.syncReminders(
            context = context,
            enabled = ready.profile.gentleRemindersEnabled,
            activeCoolingItems = ready.activeCoolingItems,
            radarSummary = ready.radarSummary,
            savingsGoals = ready.savingsGoals
        )
    }

    LaunchedEffect(
        readyState?.profile?.gentleRemindersEnabled,
        readyState?.budgetLimitCues,
        readyState?.syncStatus
    ) {
        val ready = readyState ?: return@LaunchedEffect
        GentleReminderManager.notifyApproachingBudgetLimits(
            context = context,
            enabled = ready.profile.gentleRemindersEnabled && ready.confirmedEstimate,
            cues = ready.budgetLimitCues
        )
    }

    KindBudgetTheme(
        darkTheme = isDarkTheme,
        lowStimMode = lowStimMode,
        calmPalette = calmPalette,
        dyslexiaSpacing = dyslexiaSpacing,
        textScale = textScale,
        hapticsEnabled = hapticsEnabled
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            when (val current = uiState) {
                is KindBudgetUiState.Loading -> {
                    var isSlowSync by remember { mutableStateOf(false) }
                    LaunchedEffect(Unit) {
                        delay(7_000L)
                        isSlowSync = true
                    }
                    Surface(
                        color = MaterialTheme.colorScheme.background,
                        modifier = Modifier.fillMaxSize()
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(32.dp),
                            verticalArrangement = Arrangement.Center,
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            CircularProgressIndicator(color = MaterialTheme.colorScheme.primary)
                            Spacer(modifier = Modifier.height(16.dp))
                            Text(
                                text = if (isSlowSync) {
                                    "Firebase is taking longer than usual to respond..."
                                } else {
                                    "Opening your calm budget space..."
                                },
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                textAlign = TextAlign.Center
                            )
                            if (isSlowSync) {
                                Spacer(modifier = Modifier.height(18.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    Button(
                                        onClick = {
                                            isSlowSync = false
                                            viewModel.retrySync()
                                        },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text("Retry Sync", maxLines = 1, softWrap = false)
                                    }
                                    OutlinedButton(
                                        onClick = { signOutOrChooseAccount() },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text(stringResource(if (isLocalAccount) R.string.account_choose else R.string.ui_sign_out), maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        }
                    }
                }

                is KindBudgetUiState.Error -> {
                    Surface(
                        color = MaterialTheme.colorScheme.background,
                        modifier = Modifier.fillMaxSize()
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(32.dp),
                            verticalArrangement = Arrangement.Center,
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            Text(
                                text = "We hit a brief sync pause",
                                style = MaterialTheme.typography.headlineMedium,
                                color = MaterialTheme.colorScheme.onBackground,
                                textAlign = TextAlign.Center
                            )
                            Spacer(modifier = Modifier.height(8.dp))
                            Text(
                                text = current.message,
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                textAlign = TextAlign.Center
                            )
                            Spacer(modifier = Modifier.height(20.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Button(
                                    onClick = { viewModel.retrySync() },
                                    modifier = Modifier
                                        .heightIn(min = 48.dp)
                                        .testTag("error_retry_sync_button")
                                ) {
                                    Text("Retry Sync", maxLines = 1, softWrap = false)
                                }
                                OutlinedButton(
                                    onClick = { signOutOrChooseAccount() },
                                    modifier = Modifier.heightIn(min = 48.dp)
                                ) {
                                    Text(stringResource(if (isLocalAccount) R.string.account_choose else R.string.ui_sign_out), maxLines = 1, softWrap = false)
                                }
                            }
                        }
                    }
                }

                is KindBudgetUiState.Ready -> {
                    if (!current.profile.onboardingCompleted && !localOnboardingDismissed) {
                        CalmOnboardingWizard(
                            profile = current.profile,
                            onPreviewPalette = { previewPalette = it },
                            onPreviewDyslexia = { previewDyslexia = it },
                            onPreviewLowStim = { previewLowStim = it },
                            onSkip = {
                                localOnboardingDismissed = true
                                previewPalette = null
                                previewDyslexia = null
                                previewLowStim = null
                                viewModel.skipOnboardingWizard()
                            },
                            onComplete = { palette, dyslexia, lowStim, income, incomeBaseline, cadence, hours, seedBuckets, jarName, jarTarget ->
                                localOnboardingDismissed = true
                                previewPalette = null
                                previewDyslexia = null
                                previewLowStim = null
                                viewModel.completeOnboardingWizard(
                                    palette = palette,
                                    dyslexiaSpacing = dyslexia,
                                    lowStimMode = lowStim,
                                    monthlyIncomeCents = income,
                                    incomeBaselineMonthlyCents = incomeBaseline,
                                    paydayCadence = cadence,
                                    defaultCoolingHours = hours,
                                    loadStarterBuckets = seedBuckets,
                                    starterJarName = jarName,
                                    starterJarTargetCents = jarTarget
                                )
                            }
                        )
                    } else if (showAccountsScreen) {
                        AccountsAndRecurringScreen(
                            accounts = cashAccounts,
                            recurringRules = recurringRules,
                            reminders = current.reminders,
                            budgets = current.budgets,
                            initialTab = accountsInitialTab,
                            onAddAccount = { name, type, balanceCents, creditLimitCents ->
                                viewModel.addCashAccount(name, type, balanceCents, creditLimitCents)
                            },
                            onReconcileAccount = { account, actualBalance, logAdjustment ->
                                viewModel.reconcileCashAccount(account, actualBalance, logAdjustment)
                            },
                            onPayCreditCard = { fromLiquid, toCard, amount ->
                                viewModel.recordCreditCardPayment(fromLiquid, toCard, amount)
                            },
                            onDeleteAccount = { viewModel.deleteCashAccount(it) },
                            onAddRecurringRule = { title, amount, entryType, catId, catName, accountId, cadence, nextDue, autoLog ->
                                viewModel.addRecurringRule(
                                    title = title,
                                    amountCents = amount,
                                    entryType = entryType,
                                    categoryId = catId,
                                    categoryName = catName,
                                    accountId = accountId,
                                    cadence = cadence,
                                    nextDueAtMillis = nextDue,
                                    autoLogEnabled = autoLog
                                )
                            },
                            onLogRecurringNow = { viewModel.logRecurringRuleNow(it) },
                            onSkipRecurring = { viewModel.skipRecurringRule(it) },
                            onToggleRecurringAutoLog = { rule, enabled ->
                                viewModel.toggleRecurringAutoLog(rule, enabled)
                            },
                            onDeleteRecurring = { viewModel.deleteRecurringRule(it) },
                            onBack = { showAccountsScreen = false },
                            modifier = Modifier
                                .fillMaxSize()
                                .statusBarsPadding()
                                .navigationBarsPadding()
                        )
                    } else if (showGoogleDriveSync) {
                        com.example.ui.screens.GoogleDriveSyncScreen(currentUserId, onBack = { showGoogleDriveSync = false },
                            modifier = Modifier.fillMaxSize())
                    } else if (showFinanceBackup) {
                        com.example.ui.screens.FinanceBackupScreen(currentUserId, onBack = { showFinanceBackup = false },
                            modifier = Modifier.fillMaxSize())
                    } else if (showForecast) {
                        PersonalForecastScreen(
                            state = current,
                            remote = forecastState,
                            loadError = forecastError,
                            repository = forecastRepository,
                            onRetry = { forecastState = null; forecastRetry++ },
                            onBack = { showForecast = false },
                            openItemsFirst = forecastItemsFirst,
                            modifier = Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()
                        )
                    } else if (showPaydayPlan) {
                        PaydayPlanScreen(
                            state = current,
                            onBack = { showPaydayPlan = false },
                            modifier = Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()
                        )
                    } else if (showRewardsVault) {
                        RewardsVaultScreen(
                            state = current,
                            onBack = { showRewardsVault = false },
                            onUnlockOrEquipAnimation = { viewModel.unlockOrEquipAnimation(it) },
                            onPreviewAnimation = { viewModel.previewAnimation(it) },
                            onToggleLowStimMode = { viewModel.toggleLowStimMode(it) },
                            onToggleFocusMode = { viewModel.toggleFocusMode(it) },
                            onToggleRewardFeedback = viewModel::updateRewardFeedback,
                            initialSection = settingsInitialSection,
                            onSelectCalmPalette = { viewModel.updateCalmPalette(it) },
                            onSelectThemeMode = { viewModel.updateThemeMode(it) },
                            onUpdateTaxSettings = { enabled, pct -> viewModel.updateTaxSettings(enabled, pct) },
                            onCanadianProvinceSelected = viewModel::updateCanadianProvince,
                            onToggleDyslexiaSpacing = { viewModel.updateDyslexiaSpacing(it) },
                            onSelectTextScaleLevel = { viewModel.updateTextScaleLevel(it) },
                            onToggleHaptics = { viewModel.updateHapticsEnabled(it) },
                            onUpdateOverviewVisibility = { logging, impulse, snapshot, recent, savingsCard, streakCal ->
                                viewModel.updateOverviewVisibility(
                                    showLoggingStrip = logging,
                                    showImpulseCard = impulse,
                                    showSnapshotTrio = snapshot,
                                    showRecentMoments = recent,
                                    showSavingsReminderCard = savingsCard,
                                    showStreakCalendar = streakCal
                                )
                            },
                            onToggleReserveBills = { viewModel.updateReserveBillsInSafeToSpend(it) },
                            onUpdateMonthlyIncome = { viewModel.updateMonthlyIncome(it) },
                            onUpdateIncomeBaseline = { viewModel.updateIncomeBaseline(it) },
                            onUpdateDefaultCoolingHours = { viewModel.updateDefaultCoolingHours(it) },
                            onToggleGentleReminders = { viewModel.updateGentleRemindersEnabled(it) },
                            onSendTestReminder = {
                                val sent = GentleReminderManager.sendTestGentleNudge(context)
                                scope.launch {
                                    snackbarHostState.showSnackbar(
                                        if (sent) {
                                            "Sent a gentle test nudge — check your notification shade."
                                        } else {
                                            "Notifications are paused in Android settings."
                                        }
                                    )
                                }
                            },
                            onPinHomeWidget = {
                                val pinned = SafeToSpendWidgetStore.requestPinWidget(context)
                                scope.launch {
                                    snackbarHostState.showSnackbar(
                                        if (pinned) {
                                            "Follow the launcher prompt to place your Safe-to-Spend widget."
                                        } else {
                                            "Long-press your home screen and add the KindBudget Safe-to-Spend widget."
                                        }
                                    )
                                }
                            },
                            onOpenFreshStartPayday = { showPaydayPlan = true },
                            onOpenFinanceBackup = { showFinanceBackup = true },
                            onOpenGoogleDriveSync = { showGoogleDriveSync = true },
                            financeBackupAvailable = true,
                            localAccountMode = isLocalAccount,
                            onResetMonthlyEstimate = { showFreshStartSheet = true },
                            onReopenSetupWizard = {
                                showRewardsVault = false
                                localOnboardingDismissed = false
                                viewModel.reopenOnboardingWizard()
                            },
                            localAiStatus = localAiStatus,
                            preferOnDeviceAi = preferOnDeviceAi,
                            onTogglePreferOnDeviceAi = { viewModel.togglePreferOnDeviceAi(it) },
                            onDownloadLocalAi = { viewModel.downloadLocalAiModel() },
                            onSignOut = {
                                showRewardsVault = false
                                ScreenGlanceService.stop(context)
                                ScreenGlanceStateHolder.resetAll()
                                signOutOrChooseAccount()
                            }
                        )
                    } else if (showImpulseShield) {
                        ImpulseShieldScreen(
                            state = current,
                            kindMirrorMap = kindMirrorMap,
                            onRequestKindMirror = { viewModel.requestKindMirror(it) },
                            onOpenPauseSheet = { showImpulsePauseSheet = true },
                            onResistItem = { item, goal ->
                                viewModel.resistImpulsePurchase(item, goal)
                            },
                            onBuyItem = { viewModel.proceedToBuyImpulse(it) },
                            onExtendTimer = { item, hrs ->
                                viewModel.extendImpulseTimer(item, hrs)
                            },
                            onDeleteItem = { viewModel.deleteImpulseItem(it) },
                            onBack = { showImpulseShield = false }
                        )
                    } else if (showTaxRadar) {
                        AdhdTaxRadarScreen(
                            summary = current.radarSummary,
                            onAddReminder = { name, amt, dueDay, isTrial, trialEnd ->
                                viewModel.addSubscriptionReminder(name, amt, dueDay, isTrial, trialEnd)
                            },
                            onMarkHandled = { rem, logAsExpense ->
                                viewModel.markReminderHandled(rem, handled = true, logAsExpense = logAsExpense)
                            },
                            onDeleteReminder = { viewModel.deleteSubscriptionReminder(it) },
                            onOpenDebtTab = {
                                showTaxRadar = false
                                activeTab = MainTab.SAVINGS
                            },
                            onBack = { showTaxRadar = false }
                        )
                    } else {
                        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                            val effectiveScale = LocalDensity.current.fontScale * textScale
                            val useRail = maxWidth >= 1100.dp && effectiveScale <= 1.25f
                            val compactNavigation = maxWidth < 330.dp || effectiveScale > 1.45f
                            val screenGlanceActive by ScreenGlanceStateHolder.isSessionActive.collectAsStateWithLifecycle()
                            val screenGlanceCapturing by ScreenGlanceStateHolder.isCapturing.collectAsStateWithLifecycle()
                            val screenGlanceSnapshot by ScreenGlanceStateHolder.latestSnapshot.collectAsStateWithLifecycle()
                            val screenGlanceNotice by ScreenGlanceStateHolder.statusNotice.collectAsStateWithLifecycle()
                            BackHandler(enabled = activeTab != MainTab.OVERVIEW) { activeTab = MainTab.OVERVIEW }

                            Scaffold(
                                containerColor = MaterialTheme.colorScheme.background,
                                contentWindowInsets = WindowInsets.safeDrawing,
                                bottomBar = {
                                    if (!useRail) {
                                        Column {
                                            HorizontalDivider(
                                                color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.65f)
                                            )
                                            if (compactNavigation) {
                                                CompactSectionNavigation(activeTab) { activeTab = it }
                                            } else NavigationBar(
                                                containerColor = MaterialTheme.colorScheme.surface,
                                                tonalElevation = 0.dp,
                                                windowInsets = WindowInsets.navigationBars
                                            ) {
                                                MainTab.entries.forEach { tab ->
                                                    val selected = tab == activeTab
                                                    NavigationBarItem(
                                                        selected = selected,
                                                        onClick = { activeTab = tab },
                                                        icon = {
                                                            Icon(
                                                                imageVector = if (selected) tab.selectedIcon else tab.unselectedIcon,
                                                                contentDescription = null
                                                            )
                                                        },
                                                        label = {
                                                            Text(
                                                                text = stringResource(tab.labelRes),
                                                                style = MaterialTheme.typography.labelSmall,
                                                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                                                maxLines = 1,
                                                                softWrap = false,
                                                                overflow = TextOverflow.Ellipsis,
                                                                textAlign = TextAlign.Center
                                                            )
                                                        },
                                                        colors = NavigationBarItemDefaults.colors(
                                                            selectedIconColor = MaterialTheme.colorScheme.onPrimaryContainer,
                                                            selectedTextColor = MaterialTheme.colorScheme.onSurface,
                                                            indicatorColor = MaterialTheme.colorScheme.primaryContainer,
                                                            unselectedIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                                            unselectedTextColor = MaterialTheme.colorScheme.onSurfaceVariant
                                                        ),
                                                        modifier = Modifier.testTag("nav_tab_${tab.name.lowercase()}")
                                                    )
                                                }
                                            }
                                        }
                                    }
                                }
                            ) { innerPadding ->
                                Row(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .padding(innerPadding)
                                        .consumeWindowInsets(innerPadding)
                                ) {
                                    if (useRail) {
                                        Surface(
                                            color = MaterialTheme.colorScheme.surface,
                                            modifier = Modifier
                                                .width(140.dp)
                                                .fillMaxHeight()
                                                .statusBarsPadding()
                                                .windowInsetsPadding(WindowInsets.navigationBars)
                                        ) {
                                            Column(
                                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 16.dp),
                                                verticalArrangement = Arrangement.spacedBy(4.dp)
                                            ) {
                                                MainTab.entries.forEach { tab ->
                                                    val selected = tab == activeTab
                                                    val itemColor = if (selected) {
                                                        MaterialTheme.colorScheme.primaryContainer
                                                    } else {
                                                        androidx.compose.ui.graphics.Color.Transparent
                                                    }
                                                    val contentColor = if (selected) {
                                                        MaterialTheme.colorScheme.onPrimaryContainer
                                                    } else {
                                                        MaterialTheme.colorScheme.onSurfaceVariant
                                                    }
                                                    Surface(
                                                        shape = RoundedCornerShape(14.dp),
                                                        color = itemColor,
                                                        modifier = Modifier
                                                            .fillMaxWidth()
                                                            .clip(RoundedCornerShape(14.dp))
                                                            .selectable(
                                                                selected = selected,
                                                                role = Role.Tab,
                                                                onClick = { activeTab = tab }
                                                            )
                                                            .testTag("nav_rail_${tab.name.lowercase()}")
                                                    ) {
                                                        Row(
                                                            modifier = Modifier
                                                                .fillMaxWidth()
                                                                .heightIn(min = 48.dp)
                                                                .padding(horizontal = 8.dp, vertical = 6.dp),
                                                            verticalAlignment = Alignment.CenterVertically,
                                                            horizontalArrangement = Arrangement.spacedBy(7.dp)
                                                        ) {
                                                            Box(
                                                                modifier = Modifier.size(32.dp),
                                                                contentAlignment = Alignment.Center
                                                            ) {
                                                                Icon(
                                                                    imageVector = if (selected) tab.selectedIcon else tab.unselectedIcon,
                                                                    contentDescription = null,
                                                                    tint = contentColor,
                                                                    modifier = Modifier.size(22.dp)
                                                                )
                                                            }
                                                            Text(
                                                                text = stringResource(tab.labelRes),
                                                                style = MaterialTheme.typography.labelMedium,
                                                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                                                color = contentColor,
                                                                softWrap = true
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Box(
                                            modifier = Modifier
                                                .width(1.dp)
                                                .fillMaxHeight()
                                                .background(MaterialTheme.colorScheme.outlineVariant)
                                        )
                                    }

                                    Box(modifier = Modifier.weight(1f)) {
                                        tabStateHolder.SaveableStateProvider("${current.profile.userId}:${activeTab.name}") {
                                            when (activeTab) {
                                                MainTab.OVERVIEW -> TodayHomeScreen(
                                                    state = current,
                                                    onRetrySync = viewModel::retrySync,
                                                    paydayReviewDue = confirmedPaydayThrough?.isBefore(java.time.LocalDate.now()) == true,
                                                    forecastReviewDue = current.syncStatus == com.example.data.FinancialSyncStatus.CONFIRMED && forecastState?.takeIf { it.serverConfirmed }?.let {
                                                        PersonalForecast.reviewDue(it.records.map { row -> row.event }, java.time.LocalDate.now())
                                                    } == true,
                                                    onOpenForecast = { openForecast() },
                                                    onReviewForecast = { openForecast(true) },
                                                    onToggleFocusMode = { viewModel.toggleFocusMode(it) },
                                                    onOpenDailyCheckIn = { showDailyCheckInSheet = true },
                                                    onLogNoSpendWin = { viewModel.completeDailyCheckIn(noSpendDay = true) },
                                                    onLogFavoriteSpend = { viewModel.logFavoriteSpend(it) },
                                                    onOpenQuickLog = { amt ->
                                                        prefillSpendAmount = amt
                                                        showSpendLogSheet = true
                                                    },
                                                    onOpenVoiceDump = { autoMic ->
                                                        autoLaunchVoiceDump = autoMic
                                                        showVoiceDumpSheet = true
                                                    },
                                                    onOpenSmartDrop = { showSmartDropSheet = true },
                                                    onOpenAffordabilityCheck = { showAffordabilitySheet = true },
                                                    onOpenTaxRadar = { showTaxRadar = true },
                                                    onOpenFreshStart = { showPaydayPlan = true },
                                                    onOpenImpulsePause = { showImpulsePauseSheet = true },
                                                    onOpenRewardsVault = { openSettings() },
                                                    onOpenBudgetSetup = { openSettings("budget") },
                                                    onNavigateToTransactions = { spendLogRequest++; activeTab = MainTab.EXPENSES },
                                                    onQuickBoostSavings = { goal, amt ->
                                                        viewModel.contributeToSavings(goal, amt)
                                                    },
                                                    onNavigateToSpend = { spendBucketRequest++; activeTab = MainTab.EXPENSES },
                                                    onNavigateToGoals = { activeTab = MainTab.SAVINGS },
                                                    onNavigateToShield = { showImpulseShield = true },
                                                    undoStack = undoStack,
                                                    redoStack = redoStack,
                                                    isApplyingUndoRedo = isApplyingUndoRedo,
                                                    onUndo = { viewModel.undoLastAction() },
                                                    onRedo = { viewModel.redoLastAction() },
                                                    onOpenActionHistory = { showActionHistorySheet = true },
                                                    cashAccounts = cashAccounts,
                                                    recurringRules = recurringRules,
                                                    quickPins = homeQuickPins,
                                                    onOpenAccounts = { tab ->
                                                        accountsInitialTab = tab
                                                        showAccountsScreen = true
                                                    },
                                                    onOpenInstantText = {
                                                        instantTextPrefill = ""
                                                        showInstantTextSheet = true
                                                    },
                                                    onOpenCustomizePins = { showCustomizePinsSheet = true }
                                                )

                                                MainTab.EXPENSES -> SpendBudgetScreen(
                                                    state = current,
                                                    openLogRequest = spendLogRequest,
                                                    openBucketRequest = spendBucketRequest,
                                                    openInsightsRequest = spendInsightsRequest,
                                                    weeklyStoryState = weeklyStoryState,
                                                    onGenerateWeeklyStory = { viewModel.generateWeeklyMoneyStory() },
                                                    onOpenForecast = { openForecast() },
                                                    onLoadStarterBuckets = { viewModel.loadStarterBuckets() },
                                                    onAddBucket = { name, icon, color, limit ->
                                                        viewModel.addBudgetBucket(name, icon, color, limit)
                                                    },
                                                    onUpdateBucketLimit = { id, limit ->
                                                        viewModel.updateBudgetLimit(id, limit)
                                                    },
                                                    onTransferBetweenBuckets = { from, to, amt ->
                                                        viewModel.transferBudgetBetweenBuckets(from, to, amt)
                                                    },
                                                    onDeleteBucket = { viewModel.deleteBudgetBucket(it) },
                                                    onOpenLogSpend = {
                                                        prefillSpendAmount = null
                                                        showSpendLogSheet = true
                                                    },
                                                    onOpenVoiceDump = { autoMic ->
                                                        autoLaunchVoiceDump = autoMic
                                                        showVoiceDumpSheet = true
                                                    },
                                                    onOpenSmartDrop = { showSmartDropSheet = true },
                                                    onOpenCalmSettings = { openSettings() },
                                                    onUpdateTransaction = { txId, title, amt, catId, catName, mood, note, entryType, isPreTax, isTaxDed, taxCat, occurredAt ->
                                                        viewModel.updateTransaction(
                                                            transactionId = txId,
                                                            title = title,
                                                            amountCents = amt,
                                                            categoryId = catId,
                                                            categoryName = catName,
                                                            moodTag = mood,
                                                            note = note,
                                                            entryType = entryType,
                                                            isPreTaxIncome = isPreTax,
                                                            isTaxDeductible = isTaxDed,
                                                            taxCategory = taxCat,
                                                            occurredAtMillis = occurredAt
                                                        )
                                                    },
                                                    onDeleteTransaction = { viewModel.deleteTransaction(it) },
                                                    onShowMessage = { msg ->
                                                        scope.launch { snackbarHostState.showSnackbar(msg) }
                                                    },
                                                    onSweepToSavings = { goal, amt ->
                                                        viewModel.sweepUnspentRoomToSavings(goal, amt)
                                                    },
                                                    onRolloverToBucket = { bucket, amt ->
                                                        viewModel.rolloverSurplusToBucket(bucket, amt)
                                                    },
                                                    undoStack = undoStack,
                                                    redoStack = redoStack,
                                                    isApplyingUndoRedo = isApplyingUndoRedo,
                                                    onUndo = { viewModel.undoLastAction() },
                                                    onRedo = { viewModel.redoLastAction() },
                                                    onOpenActionHistory = { showActionHistorySheet = true },
                                                    onDuplicateTransaction = { viewModel.duplicateTransaction(it) },
                                                    onLogRefundForTransaction = { viewModel.logRefundForTransaction(it) },
                                                    onBulkDeleteTransactions = { viewModel.bulkDeleteTransactions(it) },
                                                    onBulkMoveTransactions = { txs, bucket ->
                                                        viewModel.bulkMoveTransactionsToBucket(txs, bucket)
                                                    },
                                                    onBulkToggleTaxDeductible = { txs, isTax, cat ->
                                                        viewModel.bulkToggleTaxDeductible(txs, isTax, cat)
                                                    },
                                                    onOpenInstantText = {
                                                        instantTextPrefill = ""
                                                        showInstantTextSheet = true
                                                    }
                                                )

                                                MainTab.SAVINGS -> {
                                                    val accountsSummary = remember(cashAccounts) {
                                                        if (cashAccounts.isEmpty()) null else computeAccountSummary(cashAccounts)
                                                    }
                                                    GoalsDebtScreen(
                                                        state = current,
                                                        onAddSavingsGoal = { name, iconKey, target, initial, targetDateMillis ->
                                                            viewModel.addSavingsGoal(name, iconKey, target, initial, targetDateMillis)
                                                        },
                                                        onContributeToSavings = { goal, amt ->
                                                            viewModel.contributeToSavings(goal, amt)
                                                        },
                                                        onCelebrateMilestone = { goal, milestone ->
                                                            viewModel.celebrateSavingsMilestone(goal, milestone)
                                                        },
                                                        onDeleteSavingsGoal = { viewModel.deleteSavingsGoal(it) },
                                                        onOpenCalmSettings = { openSettings() },
                                                        onSelectDebtStrategy = { viewModel.setDebtStrategy(it) },
                                                        onAddDebt = { name, orig, curr, apr, minPay, due ->
                                                            viewModel.addDebt(name, orig, curr, apr, minPay, due)
                                                        },
                                                        onLogDebtPayment = { debt, amt, fromAccountId, budgetCategoryId, budgetCategoryName, reduction ->
                                                            viewModel.logDebtPayment(
                                                                debt = debt,
                                                                paymentAmountCents = amt,
                                                                fromAccountId = fromAccountId,
                                                                budgetCategoryId = budgetCategoryId,
                                                                budgetCategoryName = budgetCategoryName,
                                                                balanceReductionAmountCents = reduction
                                                            )
                                                        },
                                                        onRecordDebtStatement = { debt, closed, due, min -> viewModel.recordDebtStatement(debt, closed, due, min) },
                                                        onDeleteDebt = { viewModel.deleteDebt(it) },
                                                        undoStack = undoStack,
                                                        redoStack = redoStack,
                                                        isApplyingUndoRedo = isApplyingUndoRedo,
                                                        onUndo = { viewModel.undoLastAction() },
                                                        onRedo = { viewModel.redoLastAction() },
                                                        onOpenActionHistory = { showActionHistorySheet = true },
                                                        accountsSummary = accountsSummary,
                                                        cashAccounts = cashAccounts,
                                                        defaultAccountId = defaultAccountId,
                                                        onOpenAccounts = {
                                                            accountsInitialTab = 0
                                                            showAccountsScreen = true
                                                        },
                                                        onOpenForecast = { openForecast(false) }
                                                    )
                                                }

                                                MainTab.COACH -> CalmCoachChatScreen(
                                                    state = current,
                                                    messages = coachMessages,
                                                    isResponding = isCoachResponding,
                                                    isClearingChat = isClearingCoachChat,
                                                    historyUnavailable = coachHistoryUnavailable,
                                                    hasEarlierMessages = coachHasEarlier,
                                                    localAiStatus = localAiStatus,
                                                    preferOnDeviceAi = preferOnDeviceAi,
                                                    lastInferenceSource = lastCoachInferenceSource,
                                                    screenGlanceActive = screenGlanceActive,
                                                    screenGlanceCapturing = screenGlanceCapturing,
                                                    screenGlanceSnapshot = screenGlanceSnapshot,
                                                    screenGlanceNotice = screenGlanceNotice,
                                                    onSendMessage = { text, uris, snap ->
                                                        val accepted = viewModel.sendCoachMessage(
                                                            rawMessage = text,
                                                            attachmentUris = uris,
                                                            context = context,
                                                            screenSnapshot = snap
                                                        )
                                                        if (accepted && snap != null) {
                                                            ScreenGlanceStateHolder.clearSnapshotIfMatches(snap.id)
                                                        }
                                                        accepted
                                                    },
                                                    onClearScreenSnapshot = { ScreenGlanceStateHolder.clearSnapshot() },
                                                    onDismissScreenNotice = { ScreenGlanceStateHolder.setStatusNotice(null) },
                                                    onExecuteAction = { message, confirmation ->
                                                        viewModel.executeCoachAction(message, confirmation)
                                                    },
                                                    onRetryMessage = { id, prompt ->
                                                        viewModel.retryCoachMessage(id, prompt)
                                                    },
                                                    onRetrySaveReply = { id ->
                                                        viewModel.retrySaveCoachReply(id)
                                                    },
                                                    draftToRestore = coachDraftToRestore,
                                                    onConsumeDraftToRestore = { viewModel.consumeCoachDraftToRestore() },
                                                    onRetryHistory = { viewModel.retryCoachHistory() },
                                                    onLoadEarlierMessages = { viewModel.loadEarlierCoachMessages() },
                                                    onStopResponse = { viewModel.stopCoachResponse() },
                                                    onClearChat = { viewModel.clearCoachChat() },
                                                    cashAccounts = cashAccounts,
                                                    defaultAccountId = defaultAccountId,
                                                    onClose = null,
                                                    modifier = Modifier.fillMaxSize()
                                                )

                                            }
                                        }
                                    }
                                }
                            }

                        }
                    }

                    if (showSpendLogSheet) {
                        val spentByBucketId = remember(current.budgets, current.thisMonthTransactions) {
                            current.budgets.associate { it.id to (current.spentForCategoryCents(it) ?: 0L) }
                        }
                        QuickSpendLogSheet(
                            budgets = current.budgets,
                            prefillAmountCents = prefillSpendAmount,
                            onDismiss = { showSpendLogSheet = false },
                            onSave = { title, amount, catId, catName, mood, note, entryType, isPreTax, isTaxDed, taxCat, occurredAt, accountId ->
                                viewModel.logTransaction(
                                    title = title,
                                    amountCents = amount,
                                    categoryId = catId,
                                    categoryName = catName,
                                    moodTag = mood,
                                    note = note,
                                    entryType = entryType,
                                    isPreTaxIncome = isPreTax,
                                    isTaxDeductible = isTaxDed,
                                    taxCategory = taxCat,
                                    occurredAtMillis = occurredAt,
                                    accountId = accountId
                                )
                                showSpendLogSheet = false
                            },
                            spentByBucketId = spentByBucketId,
                            taxAwareEnabled = current.profile.taxAwareEnabled,
                            taxSetAsideBasisPoints = current.profile.taxSetAsideBasisPoints,
                            accounts = cashAccounts,
                            defaultAccountId = defaultAccountId,
                            onSelectAccount = { viewModel.setDefaultAccountId(it) }
                        )
                    }

                    if (showVoiceDumpSheet) {
                        VoiceBrainDumpSheet(
                            budgets = current.budgets,
                            brainDumpState = brainDumpState,
                            onParse = { text, alternatives -> viewModel.parseBrainDump(text, alternatives) },
                            onCancelParse = { viewModel.cancelBrainDump() },
                            onConfirmDrafts = { viewModel.logBrainDumpDrafts(it) },
                            onReset = { viewModel.resetBrainDump() },
                            onDismiss = {
                                showVoiceDumpSheet = false
                                autoLaunchVoiceDump = false
                            },
                            autoLaunchVoice = autoLaunchVoiceDump
                        )
                    }

                    if (showAffordabilitySheet) {
                        AffordabilityPreviewSheet(
                            state = current,
                            onDismiss = { showAffordabilitySheet = false },
                            onLogPurchase = { title, amt, catId, catName, isTaxDed, taxCat ->
                                viewModel.logTransaction(
                                    title = title,
                                    amountCents = amt,
                                    categoryId = catId,
                                    categoryName = catName,
                                    moodTag = MoodTag.PLANNED,
                                    note = "Checked with Can I Afford?",
                                    entryType = TransactionEntryType.EXPENSE,
                                    isTaxDeductible = isTaxDed,
                                    taxCategory = taxCat
                                )
                                showAffordabilitySheet = false
                            },
                            onPauseInShield = { itemName, price, catName ->
                                viewModel.startImpulsePause(
                                    itemName = itemName,
                                    estimatedPriceCents = price,
                                    categoryName = catName,
                                    reasonOne = "Checking if I still want this tomorrow",
                                    reasonTwo = "Protecting my Safe-to-Spend cushion",
                                    reasonThree = "Zero-guilt pause",
                                    coolingHours = current.profile.defaultCoolingHours
                                )
                                showAffordabilitySheet = false
                            },
                            onSkipAndSave = { goal, amt ->
                                viewModel.contributeToSavings(goal, amt)
                                showAffordabilitySheet = false
                            }
                        )
                    }

                    if (showSmartDropSheet) {
                        SmartDropSheet(
                            budgets = current.budgets,
                            smartDropState = smartDropState,
                            autoApplyEnabled = smartDropAutoApply,
                            smartDropHistory = smartDropHistory,
                            undoingBatchId = undoingBatchId,
                            onUndoBatch = { batch -> viewModel.undoSmartDropBatch(batch) },
                            onToggleAutoApply = { viewModel.toggleSmartDropAutoApply(it) },
                            onDropUris = { uris -> viewModel.analyzeSmartDropUris(context, uris) },
                            onDropBitmap = { bmp -> viewModel.analyzeSmartDropBitmap(bmp) },
                            onDropText = { raw -> viewModel.analyzeSmartDropText(raw) },
                            onUpdatePlan = { transform -> viewModel.updateSmartDropPlan(transform) },
                            onApplyPlan = { plan -> viewModel.applySmartDropPlan(plan) },
                            onCancel = { viewModel.cancelSmartDrop() },
                            onReset = { viewModel.resetSmartDrop() },
                            onNavigateToExpenses = { activeTab = MainTab.EXPENSES },
                            onNavigateToRadar = { showTaxRadar = true },
                            onNavigateToSavings = { activeTab = MainTab.SAVINGS },
                            onDismiss = { showSmartDropSheet = false }
                        )
                    }

                    if (showImpulsePauseSheet) {
                        ImpulsePauseSheet(
                            defaultCoolingHours = current.profile.defaultCoolingHours,
                            budgets = current.budgets,
                            onDismiss = { showImpulsePauseSheet = false },
                            onActivatePause = { name, price, cat, r1, r2, r3, hrs ->
                                viewModel.startImpulsePause(name, price, cat, r1, r2, r3, hrs)
                                showImpulsePauseSheet = false
                            }
                        )
                    }

                    if (showFreshStartSheet) {
                        FreshStartPaydaySheet(
                            currentMonthlyIncomeCents = current.profile.monthlyIncomeCents,
                            hasCategoryBudget = current.budgets.any { it.monthlyLimitCents > 0L },
                            freshStartMillis = current.profile.freshStartMillis,
                            onFreshStart = { newBaseline, mode ->
                                viewModel.triggerFreshStartReset(newBaseline, mode)
                                showFreshStartSheet = false
                            },
                            onDismiss = { showFreshStartSheet = false }
                        )
                    }

                    if (showDailyCheckInSheet) {
                        DailyCheckInRitualSheet(
                            state = current,
                            onDismiss = { showDailyCheckInSheet = false },
                            onLogFavoriteSpend = { viewModel.logFavoriteSpend(it) },
                            onOpenVoiceDump = {
                                autoLaunchVoiceDump = true
                                showVoiceDumpSheet = true
                            },
                            onMarkBillHandled = { rem, logExpense ->
                                viewModel.markReminderHandled(rem, handled = true, logAsExpense = logExpense)
                            },
                            onOpenBucketsTab = { spendBucketRequest++; activeTab = MainTab.EXPENSES },
                            onOpenPaydayRitual = {
                                showDailyCheckInSheet = false
                                showPaydayPlan = true
                            },
                            onBoostSavings = { goal, amt ->
                                viewModel.contributeToSavings(goal, amt)
                            },
                            onCompleteCheckIn = { noSpend ->
                                viewModel.completeDailyCheckIn(noSpendDay = noSpend)
                            }
                        )
                    }

                    if (showActionHistorySheet) {
                        ActionHistorySheet(
                            undoStack = undoStack,
                            redoStack = redoStack,
                            isApplying = isApplyingUndoRedo,
                            onUndo = { viewModel.undoLastAction() },
                            onRedo = { viewModel.redoLastAction() },
                            onClearHistory = { viewModel.clearUndoHistory() },
                            onDismiss = { showActionHistorySheet = false }
                        )
                    }

                    if (showInstantTextSheet) {
                        InstantInteracLogSheet(
                            initialText = instantTextPrefill,
                            budgets = current.budgets,
                            accounts = cashAccounts,
                            defaultAccountId = defaultAccountId,
                            onLogParsed = { entry, title, amount, entryType, catId, catName, accountId ->
                                viewModel.logParsedInteracEntry(
                                    entry = entry,
                                    overrideTitle = title,
                                    overrideAmountCents = amount,
                                    overrideEntryType = entryType,
                                    overrideCategoryId = catId,
                                    overrideCategoryName = catName,
                                    accountId = accountId
                                )
                                showInstantTextSheet = false
                                instantTextPrefill = ""
                            },
                            onSendToSmartDrop = { rawText ->
                                showInstantTextSheet = false
                                instantTextPrefill = ""
                                showSmartDropSheet = true
                                viewModel.analyzeSmartDropText(rawText)
                            },
                            onDismiss = {
                                showInstantTextSheet = false
                                instantTextPrefill = ""
                            }
                        )
                    }

                    if (showCustomizePinsSheet) {
                        CustomizeQuickPinsSheet(
                            currentPins = homeQuickPins,
                            onSave = { pins ->
                                viewModel.updateHomeQuickPins(pins)
                                showCustomizePinsSheet = false
                            },
                            onDismiss = { showCustomizePinsSheet = false }
                        )
                    }
                }
            }

            // Global snackbar visible across Onboarding, Calm Settings, Impulse Shield, Radar & Main Tabs
            SnackbarHost(
                hostState = snackbarHostState,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(bottom = 12.dp)
            )

            // Full-screen non-blocking micro-reward & positive reinforcement confetti overlay
            DopamineRewardOverlay(
                celebration = celebration?.takeIf {
                    it.microReward || (readyState?.profile?.showRewardFeedback == true && !lowStimMode)
                },
                lowStimMode = lowStimMode,
                showTokenPill = readyState?.profile?.showRewardFeedback == true,
                onDismiss = { viewModel.dismissCelebration() }
            )
        }
    }
}

@Composable
private fun CompactSectionNavigation(activeTab: MainTab, onSelect: (MainTab) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Surface(color = MaterialTheme.colorScheme.surface) {
        Box(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 16.dp, vertical = 8.dp)
        ) {
            FilledTonalButton(
                onClick = { expanded = true },
                shape = RoundedCornerShape(18.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
            ) {
                Icon(
                    imageVector = activeTab.selectedIcon,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = stringResource(R.string.personal_current_section, stringResource(activeTab.labelRes)),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                MainTab.entries.forEach { tab ->
                    DropdownMenuItem(
                        text = {
                            Text(
                                stringResource(
                                    if (tab == activeTab) R.string.personal_selected_section else R.string.personal_section_name,
                                    stringResource(tab.labelRes)
                                )
                            )
                        },
                        leadingIcon = {
                            Icon(
                                if (tab == activeTab) tab.selectedIcon else tab.unselectedIcon,
                                contentDescription = null
                            )
                        },
                        onClick = { expanded = false; onSelect(tab) },
                        modifier = Modifier.testTag("nav_tab_${tab.name.lowercase()}")
                    )
                }
            }
        }
    }
}
