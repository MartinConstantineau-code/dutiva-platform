package com.example.ui.screens

import com.example.ui.components.parseCanadianAmountCents
import com.example.ui.components.formatCurrency
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.runtime.saveable.rememberSaveable
import com.example.ui.HomeFocusPolicy
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Logout
import androidx.compose.material.icons.rounded.AccountBalance
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Memory
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Payments
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.ViewAgenda
import androidx.compose.material.icons.rounded.Widgets
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.rememberSliderState
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.example.ai.LocalAiStatus
import com.example.data.CalmPalette
import com.example.data.RewardAnimation
import com.example.data.ThemeMode
import com.example.ui.KindBudgetUiState
import com.example.ui.components.CalmProgressBar
import com.example.ui.components.CanadianFinanceSettings
import com.example.finance.CanadianProvince
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.example.R
import com.example.ui.theme.LocalKindBudgetColors
import com.example.ui.theme.swatchSpec
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun RewardsVaultScreen(
    state: KindBudgetUiState.Ready,
    onBack: () -> Unit,
    onUnlockOrEquipAnimation: (RewardAnimation) -> Unit,
    onPreviewAnimation: (RewardAnimation) -> Unit,
    onToggleLowStimMode: (Boolean) -> Unit,
    onToggleFocusMode: (Boolean) -> Unit,
    onSelectCalmPalette: (CalmPalette) -> Unit,
    onSelectThemeMode: (ThemeMode) -> Unit,
    onUpdateTaxSettings: (enabled: Boolean, setAsideBasisPoints: Long) -> Unit,
    onCanadianProvinceSelected: (String) -> Unit,
    onToggleDyslexiaSpacing: (Boolean) -> Unit,
    onSelectTextScaleLevel: (Long) -> Unit,
    onToggleHaptics: (Boolean) -> Unit,
    onUpdateOverviewVisibility: (
        showLoggingStrip: Boolean?,
        showImpulseCard: Boolean?,
        showSnapshotTrio: Boolean?,
        showRecentMoments: Boolean?,
        showSavingsReminderCard: Boolean?,
        showStreakCalendar: Boolean?
    ) -> Unit,
    onToggleReserveBills: (Boolean) -> Unit,
    onUpdateMonthlyIncome: (Long) -> Unit,
    onUpdateIncomeBaseline: (Long) -> Unit,
    onUpdateDefaultCoolingHours: (Long) -> Unit,
    onToggleGentleReminders: (Boolean) -> Unit,
    onSendTestReminder: () -> Unit,
    onPinHomeWidget: () -> Unit,
    onOpenFreshStartPayday: () -> Unit,
    onReopenSetupWizard: () -> Unit,
    localAiStatus: LocalAiStatus,
    preferOnDeviceAi: Boolean,
    onTogglePreferOnDeviceAi: (Boolean) -> Unit,
    onDownloadLocalAi: () -> Unit,
    onSignOut: () -> Unit,
    modifier: Modifier = Modifier,
    onToggleRewardFeedback: (Boolean) -> Unit = {},
    initialSection: String = "appearance",
    onResetMonthlyEstimate: () -> Unit = {},
    onOpenFinanceBackup: () -> Unit = {},
    onOpenGoogleDriveSync: () -> Unit = {},
    financeBackupAvailable: Boolean = true,
    localAccountMode: Boolean = false
) {
    BackHandler(onBack = onBack)

    val context = LocalContext.current
    val extended = LocalKindBudgetColors.current
    val profile = state.profile
    var incomeInput by remember(profile.monthlyIncomeCents) {
        mutableStateOf(if (profile.monthlyIncomeCents > 0) java.math.BigDecimal.valueOf(profile.monthlyIncomeCents, 2).stripTrailingZeros().toPlainString().replace('.', java.text.DecimalFormatSymbols.getInstance().decimalSeparator) else "")
    }
    var incomeBaselineInput by remember(profile.incomeBaselineMonthlyCents) {
        mutableStateOf(if (profile.incomeBaselineMonthlyCents > 0) java.math.BigDecimal.valueOf(profile.incomeBaselineMonthlyCents, 2).stripTrailingZeros().toPlainString().replace('.', java.text.DecimalFormatSymbols.getInstance().decimalSeparator) else "")
    }
    val taxPercentSliderState = rememberSliderState(
        value = (profile.taxSetAsideBasisPoints / 100f).coerceIn(0f, 60f),
        steps = 11,
        trackRange = 0f..60f
    )
    val taxPercentSlider = taxPercentSliderState.value
    var permissionDeniedNote by remember { mutableStateOf(false) }

    // Collapsible accordion state — keeps Settings calm & scannable for ADHD brains
    var expandedSection by rememberSaveable(initialSection) { mutableStateOf(initialSection) }

    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            permissionDeniedNote = false
            onToggleGentleReminders(true)
        } else {
            permissionDeniedNote = true
            onToggleGentleReminders(false)
        }
    }


    Scaffold(
        modifier = modifier.fillMaxSize(),
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.personal_settings)) },
                navigationIcon = {
                    IconButton(
                        onClick = onBack,
                        modifier = Modifier.testTag("rewards_back_button")
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = "Back"
                        )
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background
                )
            )
        }
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            LazyColumn(
                modifier = Modifier
                    .widthIn(max = 780.dp)
                    .fillMaxSize()
                    .align(Alignment.TopCenter),
                state = rememberLazyListState(initialFirstVisibleItemIndex = if (initialSection == "budget") 2 else 0),
                contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 48.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                // 1. Appearance, Colour Themes & Sensory Comfort
                item {
                    val activePalette = profile.currentPalette()
                    val modeLabel = profile.currentThemeMode().label
                    CollapsibleSettingsSection(
                        title = "Colour Themes & Sensory",
                        subtitle = if (profile.lowStimMode) {
                            "$modeLabel • Low-Stimulation active"
                        } else {
                            "${activePalette.label} • $modeLabel mode"
                        },
                        icon = Icons.Rounded.Palette,
                        expanded = expandedSection == "appearance",
                        onToggle = {
                            expandedSection = if (expandedSection == "appearance") "" else "appearance"
                        },
                        testTag = "settings_section_appearance"
                    ) {
                        // Live Mini Theme Preview Card
                        val previewBg = if (extended.lowStimEnabled) {
                            Brush.linearGradient(listOf(extended.heroStart, extended.heroStart))
                        } else {
                            Brush.linearGradient(listOf(extended.heroStart, extended.heroEnd))
                        }
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(20.dp))
                                .background(previewBg)
                                .padding(horizontal = 16.dp, vertical = 14.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp)
                                ) {
                                    Text(
                                        text = if (profile.lowStimMode) "Low-Stimulation Preview" else activePalette.label,
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = extended.onHero
                                    )
                                    Text(
                                        text = if (profile.lowStimMode) {
                                            "Muted sensory-rest palette"
                                        } else {
                                            activePalette.description
                                        },
                                        style = MaterialTheme.typography.bodySmall,
                                        color = extended.onHero.copy(alpha = 0.88f)
                                    )
                                }
                                Spacer(Modifier.width(10.dp))
                                Surface(
                                    shape = RoundedCornerShape(14.dp),
                                    color = extended.heroButtonBg
                                ) {
                                    Text(
                                        text = modeLabel,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = extended.heroButtonText,
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 7.dp)
                                    )
                                }
                            }
                        }

                        // Dark / Light / Auto Theme Mode Selector
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                text = "Appearance Mode",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                                ThemeMode.entries.forEachIndexed { idx, mode ->
                                    SegmentedButton(
                                        selected = profile.currentThemeMode() == mode,
                                        onClick = { onSelectThemeMode(mode) },
                                        shape = SegmentedButtonDefaults.itemShape(idx, ThemeMode.entries.size),
                                        modifier = Modifier.testTag("settings_theme_${mode.name.lowercase()}")
                                    ) {
                                        Text(mode.label, maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        }

                        // Curated Colour Theme Grid (2 columns x 3 rows)
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                text = "Personal Colour Palette",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            CalmPalette.entries.chunked(2).forEach { rowPalettes ->
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    rowPalettes.forEach { palette ->
                                        val selected = activePalette == palette
                                        val spec = palette.swatchSpec(darkTheme = extended.isDark)
                                        Surface(
                                            shape = RoundedCornerShape(18.dp),
                                            color = if (selected) {
                                                MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.72f)
                                            } else {
                                                MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.65f)
                                            },
                                            border = BorderStroke(
                                                width = if (selected) 2.dp else 1.dp,
                                                color = if (selected) {
                                                    MaterialTheme.colorScheme.primary
                                                } else {
                                                    MaterialTheme.colorScheme.outlineVariant
                                                }
                                            ),
                                            modifier = Modifier
                                                .weight(1f)
                                                .heightIn(min = 84.dp)
                                                .clip(RoundedCornerShape(18.dp))
                                                .clickable { onSelectCalmPalette(palette) }
                                                .testTag("settings_palette_${palette.name.lowercase()}")
                                        ) {
                                            Column(
                                                modifier = Modifier.padding(12.dp),
                                                verticalArrangement = Arrangement.spacedBy(8.dp)
                                            ) {
                                                Row(
                                                    modifier = Modifier.fillMaxWidth(),
                                                    horizontalArrangement = Arrangement.SpaceBetween,
                                                    verticalAlignment = Alignment.CenterVertically
                                                ) {
                                                    // Tri-tone palette swatch strip
                                                    Row(
                                                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                                                        verticalAlignment = Alignment.CenterVertically
                                                    ) {
                                                        Box(
                                                            modifier = Modifier
                                                                .width(34.dp)
                                                                .height(16.dp)
                                                                .clip(CircleShape)
                                                                .background(
                                                                    Brush.horizontalGradient(
                                                                        listOf(spec.heroStart, spec.heroEnd)
                                                                    )
                                                                )
                                                        )
                                                        Box(
                                                            modifier = Modifier
                                                                .size(16.dp)
                                                                .clip(CircleShape)
                                                                .background(spec.softBg)
                                                        )
                                                        Box(
                                                            modifier = Modifier
                                                                .size(12.dp)
                                                                .clip(CircleShape)
                                                                .background(spec.accent)
                                                        )
                                                    }
                                                    if (selected) {
                                                        Icon(
                                                            imageVector = Icons.Rounded.CheckCircle,
                                                            contentDescription = "Selected",
                                                            tint = MaterialTheme.colorScheme.primary,
                                                            modifier = Modifier.size(18.dp)
                                                        )
                                                    }
                                                }
                                                Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                                                    Text(
                                                        text = palette.label,
                                                        style = MaterialTheme.typography.labelLarge,
                                                        fontWeight = FontWeight.Bold,
                                                        color = MaterialTheme.colorScheme.onSurface,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                    Text(
                                                        text = palette.moodTag,
                                                        style = MaterialTheme.typography.labelSmall,
                                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    if (rowPalettes.size == 1) {
                                        Spacer(Modifier.weight(1f))
                                    }
                                }
                            }
                        }

                        if (profile.lowStimMode) {
                            Surface(
                                shape = RoundedCornerShape(16.dp),
                                color = MaterialTheme.colorScheme.secondaryContainer,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 12.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Text(
                                        text = "Low-Stimulation Mode softens colours to muted neutrals.",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSecondaryContainer,
                                        modifier = Modifier.weight(1f)
                                    )
                                    TextButton(
                                        onClick = { onToggleLowStimMode(false) },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    ) {
                                        Text(stringResource(R.string.ui_show_colours))
                                    }
                                }
                            }
                        }

                        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))

                        SettingsSwitchRow(
                            title = "Dyslexia-Friendly Spacing",
                            subtitle = "Adds gentle letter & line breathing room with Lexend.",
                            checked = profile.dyslexiaSpacing,
                            onCheckedChange = onToggleDyslexiaSpacing
                        )

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                text = "Reading Text Size",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                listOf(0L to "Normal", 1L to "Comfy", 2L to "Large").forEach { (lvl, label) ->
                                    FilterChip(
                                        selected = profile.textScaleLevel == lvl,
                                        onClick = { onSelectTextScaleLevel(lvl) },
                                        label = { Text(label) },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    )
                                }
                            }
                        }

                        SettingsSwitchRow(
                            title = "Gentle Tactile Haptics",
                            subtitle = "Soft vibration tap on rewards, logs & milestones.",
                            checked = profile.hapticsEnabled,
                            onCheckedChange = onToggleHaptics
                        )

                        SettingsSwitchRow(
                            title = "Low-Stimulation Mode",
                            subtitle = "Softens contrast and replaces burst animations with calm badges.",
                            checked = profile.lowStimMode,
                            onCheckedChange = onToggleLowStimMode
                        )
                    }
                }

                // 2. Overview Cards & Focus View
                item {
                    CollapsibleSettingsSection(
                        title = stringResource(R.string.personal_home_settings),
                        subtitle = stringResource(if (HomeFocusPolicy.isFocusHome(profile.personalHomeMode)) R.string.personal_focus_on else R.string.personal_detail_on),
                        icon = Icons.Rounded.ViewAgenda,
                        expanded = expandedSection == "overview",
                        onToggle = {
                            expandedSection = if (expandedSection == "overview") "" else "overview"
                        },
                        testTag = "settings_section_overview"
                    ) {
                        SettingsSwitchRow(
                            title = stringResource(R.string.personal_focus_on),
                            subtitle = stringResource(R.string.personal_focus_description),
                            checked = HomeFocusPolicy.isFocusHome(profile.personalHomeMode),
                            onCheckedChange = onToggleFocusMode
                        )
                        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))
                        SettingsSwitchRow(
                            title = "Quick Capture Strip",
                            subtitle = "Show frequent entries and quick amount shortcuts inside Other tools.",
                            checked = profile.showLoggingStrip,
                            onCheckedChange = { onUpdateOverviewVisibility(it, null, null, null, null, null) }
                        )
                        SettingsSwitchRow(
                            title = "Impulse Shield Card",
                            subtitle = "Show paused purchases in the full overview.",
                            checked = profile.showImpulseCard,
                            onCheckedChange = { onUpdateOverviewVisibility(null, it, null, null, null, null) }
                        )
                        SettingsSwitchRow(
                            title = "Visual Savings Reminder",
                            subtitle = "Show your closest savings goal in the full overview.",
                            checked = profile.showSavingsReminderCard,
                            onCheckedChange = { onUpdateOverviewVisibility(null, null, null, null, it, null) }
                        )
                        SettingsSwitchRow(
                            title = "Weekly Check-In Rhythm",
                            subtitle = "Show a weekly check-in calendar when celebration feedback is enabled.",
                            checked = profile.showStreakCalendar,
                            onCheckedChange = { onUpdateOverviewVisibility(null, null, null, null, null, it) }
                        )
                        SettingsSwitchRow(
                            title = "Calm Snapshot Bar",
                            subtitle = "Monthly Spent, Saved & Debt quick summary.",
                            checked = profile.showSnapshotTrio,
                            onCheckedChange = { onUpdateOverviewVisibility(null, null, it, null, null, null) }
                        )
                        SettingsSwitchRow(
                            title = "Recent Moments",
                            subtitle = "Latest logged transactions preview on Overview.",
                            checked = profile.showRecentMoments,
                            onCheckedChange = { onUpdateOverviewVisibility(null, null, null, it, null, null) }
                        )
                    }
                }

                // 4. Budget Baseline, Nudges & Home Widget
                item {
                    val nudgeLabel = if (profile.gentleRemindersEnabled) "Nudges on" else "Nudges off"
                    CollapsibleSettingsSection(
                        title = "Budget, Nudges & Widget",
                        subtitle = "${formatCurrency(profile.monthlyIncomeCents, false)}/mo • ${profile.defaultCoolingHours}h pause • $nudgeLabel",
                        icon = Icons.Rounded.Tune,
                        expanded = expandedSection == "budget",
                        onToggle = {
                            expandedSection = if (expandedSection == "budget") "" else "budget"
                        },
                        testTag = "settings_section_budget"
                    ) {
                        SettingsSwitchRow(
                            title = "Reserve Upcoming Radar Bills",
                            subtitle = "Holds unhandled monthly bills out of Safe-to-Spend so renewals never surprise you.",
                            checked = profile.reserveBillsInSafeToSpend,
                            onCheckedChange = onToggleReserveBills
                        )

                        SettingsSwitchRow(
                            title = "Gentle Opt-In Nudges",
                            subtitle = "Quiet notifications near 75%/95% bucket caps, finished pause timers & upcoming bills.",
                            checked = profile.gentleRemindersEnabled,
                            onCheckedChange = { wantEnabled ->
                                if (!wantEnabled) {
                                    permissionDeniedNote = false
                                    onToggleGentleReminders(false)
                                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                    val granted = ContextCompat.checkSelfPermission(
                                        context,
                                        Manifest.permission.POST_NOTIFICATIONS
                                    ) == PackageManager.PERMISSION_GRANTED
                                    if (granted) {
                                        permissionDeniedNote = false
                                        onToggleGentleReminders(true)
                                    } else {
                                        notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                                    }
                                } else {
                                    permissionDeniedNote = false
                                    onToggleGentleReminders(true)
                                }
                            }
                        )
                        if (permissionDeniedNote) {
                            Text(
                                text = "Notifications are off in Android settings. Enable them anytime for gentle nudges.",
                                style = MaterialTheme.typography.bodySmall,
                                color = extended.gentleAlert
                            )
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            FilledTonalButton(
                                onClick = onPinHomeWidget,
                                shape = RoundedCornerShape(14.dp),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 48.dp)
                                    .testTag("pin_home_widget_button")
                            ) {
                                Icon(Icons.Rounded.Widgets, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.ui_add_widget))
                            }
                            OutlinedButton(
                                onClick = onSendTestReminder,
                                enabled = profile.gentleRemindersEnabled,
                                shape = RoundedCornerShape(14.dp),
                                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 48.dp)
                                    .testTag("send_test_nudge_button")
                            ) {
                                Icon(Icons.Rounded.NotificationsActive, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.ui_test_nudge))
                            }
                        }

                        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                text = "Default Impulse Shield Timer",
                                style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold
                            )
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                listOf(12L, 24L, 48L, 72L).forEach { hrs ->
                                    FilterChip(
                                        selected = profile.defaultCoolingHours == hrs,
                                        onClick = { onUpdateDefaultCoolingHours(hrs) },
                                        label = { Text("${hrs}h") },
                                        modifier = Modifier.heightIn(min = 48.dp)
                                    )
                                }
                            }
                        }

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            val parsed = if (incomeInput.isBlank()) 0L else parseCanadianAmountCents(incomeInput)
                            val valid = parsed != null && parsed in 0L..1_000_000_000L
                            Text(stringResource(R.string.personal_optional_budget), style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold)
                            Text(stringResource(R.string.personal_budget_precedence), style = MaterialTheme.typography.bodySmall)
                            OutlinedTextField(
                                value = incomeInput,
                                onValueChange = { incomeInput = it },
                                label = { Text(stringResource(R.string.personal_month_plan)) },
                                isError = !valid,
                                supportingText = { if (!valid) Text(stringResource(R.string.personal_invalid_budget)) },
                                singleLine = true,
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                modifier = Modifier.fillMaxWidth()
                            )
                            Button(
                                enabled = valid && parsed != profile.monthlyIncomeCents,
                                onClick = { parsed?.let(onUpdateMonthlyIncome) },
                                shape = RoundedCornerShape(14.dp),
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                            ) { Text(stringResource(R.string.personal_save_plan)) }
                        }

                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            val parsedBaseline = if (incomeBaselineInput.isBlank()) 0L else parseCanadianAmountCents(incomeBaselineInput)
                            val validBaseline = parsedBaseline != null && parsedBaseline in 0L..1_000_000_000L
                            Text(stringResource(R.string.personal_income_baseline_title), style = MaterialTheme.typography.titleSmall,
                                fontWeight = FontWeight.SemiBold)
                            Text(stringResource(R.string.personal_income_baseline_hint), style = MaterialTheme.typography.bodySmall)
                            OutlinedTextField(
                                value = incomeBaselineInput,
                                onValueChange = { incomeBaselineInput = it },
                                label = { Text(stringResource(R.string.personal_income_baseline_field)) },
                                isError = !validBaseline,
                                supportingText = { if (!validBaseline) Text(stringResource(R.string.personal_invalid_budget)) },
                                singleLine = true,
                                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                modifier = Modifier.fillMaxWidth()
                            )
                            Button(
                                enabled = validBaseline && parsedBaseline != profile.incomeBaselineMonthlyCents,
                                onClick = { parsedBaseline?.let(onUpdateIncomeBaseline) },
                                shape = RoundedCornerShape(14.dp),
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                            ) { Text(stringResource(R.string.personal_save_income_baseline)) }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            FilledTonalButton(
                                onClick = onOpenFreshStartPayday,
                                shape = RoundedCornerShape(14.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 48.dp)
                            ) {
                                Icon(Icons.Rounded.Payments, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.payday_title))
                            }
                            OutlinedButton(
                                onClick = onReopenSetupWizard,
                                shape = RoundedCornerShape(14.dp),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                                modifier = Modifier
                                    .weight(1f)
                                    .heightIn(min = 48.dp)
                            ) {
                                Icon(Icons.Rounded.RestartAlt, contentDescription = null, modifier = Modifier.size(18.dp))
                                Spacer(Modifier.width(6.dp))
                                Text(stringResource(R.string.ui_setup_wizard))
                            }
                        }
                        TextButton(onClick = onResetMonthlyEstimate,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                            Text(stringResource(R.string.payday_reset_title))
                        }
                        if (profile.freshStartMillis > 0L) {
                            val freshStartLabel = remember(profile.freshStartMillis) {
                                java.text.DateFormat.getDateTimeInstance(
                                    java.text.DateFormat.MEDIUM,
                                    java.text.DateFormat.SHORT,
                                    com.example.finance.CanadianLocale.current()
                                ).format(java.util.Date(profile.freshStartMillis))
                            }
                            Text(
                                text = stringResource(R.string.payday_reset_active_since, freshStartLabel),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.fillMaxWidth()
                            )
                        }

                    }
                }

                // Country-specific settings are optional; never infer the user's province.
                item {
                    CollapsibleSettingsSection(
                        title = stringResource(R.string.ca_financial_settings),
                        subtitle = CanadianProvince.fromCode(profile.canadianProvinceCode)?.displayName()
                            ?: stringResource(R.string.ca_province_not_set),
                        icon = Icons.Rounded.AccountBalance,
                        expanded = expandedSection == "canada",
                        onToggle = { expandedSection = if (expandedSection == "canada") "" else "canada" },
                        testTag = "settings_section_canada"
                    ) {
                        CanadianFinanceSettings(profile.canadianProvinceCode, onCanadianProvinceSelected)
                    }
                }

                // 2. Tax-Aware Budgeting
                item {
                    val taxSummary = if (profile.taxAwareEnabled) {
                        "Active • ${profile.taxSetAsideBasisPoints / 100.0}% tax set-aside"
                    } else {
                        "Off • Flag receipts and reserve for taxes"
                    }
                    CollapsibleSettingsSection(
                        title = "Tax-Aware Budgeting",
                        subtitle = taxSummary,
                        icon = Icons.Rounded.AccountBalance,
                        expanded = expandedSection == "tax",
                        onToggle = {
                            expandedSection = if (expandedSection == "tax") "" else "tax"
                        },
                        testTag = "settings_section_tax"
                    ) {
                        SettingsSwitchRow(
                            title = "Enable Tax-Aware Mode",
                            subtitle = "Flag receipts for Canadian tax review, set aside a planning reserve on untaxed income, and export a year-to-date summary.",
                            checked = profile.taxAwareEnabled,
                            onCheckedChange = { enabled ->
                                onUpdateTaxSettings(enabled, taxPercentSlider.roundToInt() * 100L)
                            }
                        )

                        if (profile.taxAwareEnabled) {
                            HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        text = "Planning reserve (not a tax rate)",
                                        style = MaterialTheme.typography.titleSmall,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                    Text(
                                        text = "${taxPercentSlider.roundToInt()}%",
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = MaterialTheme.colorScheme.primary
                                    )
                                }
                                FlowRow(
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    listOf(15, 20, 25, 30, 35).forEach { pct ->
                                        FilterChip(
                                            selected = taxPercentSlider.roundToInt() == pct,
                                            onClick = {
                                                taxPercentSliderState.value = pct.toFloat()
                                                onUpdateTaxSettings(true, pct * 100L)
                                            },
                                            label = { Text("$pct%") },
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        )
                                    }
                                }
                                Slider(
                                    state = taxPercentSliderState,
                                    onValueChange = { taxPercentSliderState.value = it },
                                    onValueChangeFinished = {
                                        onUpdateTaxSettings(true, taxPercentSliderState.value.roundToInt() * 100L)
                                    }
                                )
                                Text(
                                    text = "When you log income marked as untaxed, ${taxPercentSlider.roundToInt()}% is held out of Safe-to-Spend as a planning reserve. It is not an estimate of actual tax owing.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                        }
                    }
                }

                // 5. Local On-Device AI
                item {
                    val aiSummary = when (localAiStatus) {
                        LocalAiStatus.Ready -> if (preferOnDeviceAi) "On-device AI active" else "Cloud AI preferred"
                        LocalAiStatus.Downloadable -> "Local AI ready to download"
                        is LocalAiStatus.Downloading -> "Downloading local AI..."
                        LocalAiStatus.Checking -> "Checking device support..."
                        LocalAiStatus.Unavailable -> "Cloud AI active • OCR stays local"
                    }
                    CollapsibleSettingsSection(
                        title = "Local On-Device AI",
                        subtitle = aiSummary,
                        icon = Icons.Rounded.Memory,
                        expanded = expandedSection == "ai",
                        onToggle = {
                            expandedSection = if (expandedSection == "ai") "" else "ai"
                        },
                        testTag = "settings_section_ai"
                    ) {
                        SettingsSwitchRow(
                            title = "Prefer On-Device AI",
                            subtitle = "Runs Calm Coach & reflections locally on supported phones with automatic cloud backup. OCR & read-aloud always run locally.",
                            checked = preferOnDeviceAi,
                            onCheckedChange = onTogglePreferOnDeviceAi
                        )
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = MaterialTheme.colorScheme.surfaceVariant,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Memory,
                                    contentDescription = null,
                                    tint = if (localAiStatus is LocalAiStatus.Ready) {
                                        MaterialTheme.colorScheme.primary
                                    } else {
                                        MaterialTheme.colorScheme.onSurfaceVariant
                                    },
                                    modifier = Modifier.size(20.dp)
                                )
                                Column(modifier = Modifier.weight(1f)) {
                                    val statusHeadline = when (localAiStatus) {
                                        LocalAiStatus.Checking -> "Checking device support..."
                                        LocalAiStatus.Ready -> "On-device AI ready"
                                        LocalAiStatus.Downloadable -> "Local AI ready to download"
                                        is LocalAiStatus.Downloading -> {
                                            val pct = localAiStatus.progressPercent
                                            if (pct != null) "Downloading local AI ($pct%)" else "Downloading local AI..."
                                        }
                                        LocalAiStatus.Unavailable -> "Cloud backup active"
                                    }
                                    val statusBody = when (localAiStatus) {
                                        LocalAiStatus.Checking -> "Looking for on-device AI support on this phone."
                                        LocalAiStatus.Ready -> "Coach and reflections run locally on this device first."
                                        LocalAiStatus.Downloadable -> "Download once for fast, private local replies."
                                        is LocalAiStatus.Downloading -> "Downloading on-device model via Android system services."
                                        LocalAiStatus.Unavailable -> "This phone uses cloud AI for Coach while OCR & voice stay local."
                                    }
                                    Text(
                                        text = statusHeadline,
                                        style = MaterialTheme.typography.labelLarge,
                                        fontWeight = FontWeight.SemiBold,
                                        color = MaterialTheme.colorScheme.onSurface
                                    )
                                    Text(
                                        text = statusBody,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                if (localAiStatus is LocalAiStatus.Downloadable) {
                                    FilledTonalButton(
                                        onClick = onDownloadLocalAi,
                                        shape = RoundedCornerShape(12.dp),
                                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                                        modifier = Modifier
                                            .heightIn(min = 48.dp)
                                            .testTag("download_local_ai_button")
                                    ) {
                                        Icon(
                                            imageVector = Icons.Rounded.Download,
                                            contentDescription = null,
                                            modifier = Modifier.size(16.dp)
                                        )
                                        Spacer(Modifier.width(4.dp))
                                        Text(stringResource(R.string.ui_get))
                                    }
                                }
                            }
                        }
                    }
                }

                // 6. Celebration Animations Vault
                item {
                    CollapsibleSettingsSection(
                        title = "Celebration Animations",
                        subtitle = stringResource(if (profile.showRewardFeedback) R.string.personal_rewards_on else R.string.personal_rewards_off),
                        icon = Icons.Rounded.AutoAwesome,
                        expanded = expandedSection == "vault",
                        onToggle = {
                            expandedSection = if (expandedSection == "vault") "" else "vault"
                        },
                        testTag = "settings_section_vault"
                    ) {
                        SettingsSwitchRow(
                            title = stringResource(R.string.personal_rewards_setting),
                            subtitle = stringResource(R.string.personal_rewards_description),
                            checked = profile.showRewardFeedback,
                            onCheckedChange = onToggleRewardFeedback
                        )
                        if (profile.showRewardFeedback && !profile.lowStimMode) {
                        Text(pluralStringResource(R.plurals.personal_token_balance, profile.sparkTokens.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(), profile.sparkTokens), style = MaterialTheme.typography.bodyMedium)
                        RewardAnimation.entries.forEach { anim ->
                            val unlocked = profile.unlockedAnimations.contains(anim.name)
                            val equipped = profile.currentAnimation() == anim
                            val canAfford = profile.sparkTokens >= anim.costTokens

                            Surface(
                                shape = RoundedCornerShape(18.dp),
                                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f),
                                border = if (equipped) BorderStroke(1.dp, MaterialTheme.colorScheme.primary) else null,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Column(
                                    modifier = Modifier.padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = anim.title,
                                                style = MaterialTheme.typography.titleSmall,
                                                fontWeight = FontWeight.Bold
                                            )
                                            Text(
                                                text = anim.description,
                                                style = MaterialTheme.typography.bodySmall,
                                                color = MaterialTheme.colorScheme.onSurfaceVariant
                                            )
                                        }
                                        if (equipped) {
                                            Surface(
                                                shape = RoundedCornerShape(10.dp),
                                                color = MaterialTheme.colorScheme.primaryContainer
                                            ) {
                                                Text(
                                                    text = "Active",
                                                    style = MaterialTheme.typography.labelSmall,
                                                    fontWeight = FontWeight.Bold,
                                                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                                                )
                                            }
                                        }
                                    }
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        OutlinedButton(
                                            onClick = { onPreviewAnimation(anim) },
                                            shape = RoundedCornerShape(14.dp),
                                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                                            modifier = Modifier
                                                .weight(1f)
                                                .heightIn(min = 48.dp)
                                                .testTag("preview_anim_${anim.name.lowercase()}")
                                        ) {
                                            Icon(Icons.Rounded.PlayArrow, contentDescription = null, modifier = Modifier.size(18.dp))
                                            Spacer(modifier = Modifier.width(4.dp))
                                            Text(stringResource(R.string.ui_preview))
                                        }
                                        Button(
                                            onClick = { onUnlockOrEquipAnimation(anim) },
                                            enabled = !equipped && (unlocked || canAfford),
                                            shape = RoundedCornerShape(14.dp),
                                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 10.dp),
                                            modifier = Modifier
                                                .weight(1.25f)
                                                .heightIn(min = 48.dp)
                                                .testTag("equip_anim_${anim.name.lowercase()}")
                                        ) {
                                            when {
                                                equipped -> {
                                                    Icon(Icons.Rounded.CheckCircle, contentDescription = null, modifier = Modifier.size(18.dp))
                                                    Spacer(modifier = Modifier.width(4.dp))
                                                    Text(stringResource(R.string.ui_equipped))
                                                }
                                                unlocked -> Text(stringResource(R.string.ui_equip))
                                                else -> {
                                                    Icon(Icons.Rounded.Lock, contentDescription = null, modifier = Modifier.size(16.dp))
                                                    Spacer(modifier = Modifier.width(4.dp))
                                                    Text("Unlock (${anim.costTokens})")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        }
                    }
                }

                if (financeBackupAvailable) {
                    item {
                        OutlinedButton(onClick = onOpenFinanceBackup,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                            Text(stringResource(R.string.backup_title))
                        }
                    }
                }

                if (localAccountMode) {
                    item {
                        OutlinedButton(onClick = onOpenGoogleDriveSync,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("open_drive_sync")) {
                            Text(stringResource(R.string.drive_sync_title))
                        }
                    }
                }

                // Sign Out
                item {
                    Spacer(modifier = Modifier.height(4.dp))
                    OutlinedButton(
                        onClick = onSignOut,
                        shape = RoundedCornerShape(18.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 52.dp)
                            .testTag("sign_out_button")
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.Logout,
                            contentDescription = null,
                            modifier = Modifier.size(20.dp)
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(stringResource(if (localAccountMode) R.string.account_choose else R.string.ui_sign_out))
                    }
                }
            }
        }
    }
}

@Composable
private fun CollapsibleSettingsSection(
    title: String,
    subtitle: String,
    icon: ImageVector,
    expanded: Boolean,
    onToggle: () -> Unit,
    testTag: String,
    content: @Composable ColumnScope.() -> Unit
) {
    val expansionLabel = stringResource(if (expanded) R.string.personal_expanded else R.string.personal_collapsed)
    Surface(
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surface,
        border = BorderStroke(
            width = 1.dp,
            color = if (expanded) MaterialTheme.colorScheme.primary.copy(alpha = 0.35f) else MaterialTheme.colorScheme.outlineVariant
        ),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 64.dp)
                    .clip(RoundedCornerShape(24.dp))
                    .clickable(onClick = onToggle)
                    .semantics { stateDescription = expansionLabel }
                    .padding(horizontal = 16.dp, vertical = 14.dp)
                    .testTag(testTag),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(40.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.primaryContainer),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = title,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurface
                    )
                    Text(
                        text = subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                Icon(
                    imageVector = if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            if (expanded) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 18.dp, end = 18.dp, bottom = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.6f))
                    content()
                }
            }
        }
    }
}

@Composable
private fun SettingsSwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        Spacer(modifier = Modifier.width(12.dp))
        Switch(checked = checked, onCheckedChange = null)
    }
}
