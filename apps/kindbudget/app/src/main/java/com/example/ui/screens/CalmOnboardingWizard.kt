package com.example.ui.screens

import com.example.ui.components.parseCanadianAmountCents
import androidx.compose.runtime.key
import androidx.compose.foundation.layout.imePadding
import androidx.compose.ui.res.stringResource
import com.example.R
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Payments
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.CalmPalette
import com.example.data.PaydayCadence
import com.example.data.UserProfile
import com.example.finance.CanadianLocale
import com.example.ui.components.CalmProgressBar
import com.example.ui.theme.LocalKindBudgetColors
import com.example.ui.theme.swatchSpec

private data class StarterJarPreset(val name: String, val targetCents: Long)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CalmOnboardingWizard(
    profile: UserProfile,
    onPreviewPalette: (CalmPalette) -> Unit,
    onPreviewDyslexia: (Boolean) -> Unit,
    onPreviewLowStim: (Boolean) -> Unit,
    onSkip: () -> Unit,
    onComplete: (
        palette: CalmPalette,
        dyslexiaSpacing: Boolean,
        lowStimMode: Boolean,
        monthlyIncomeCents: Long,
        incomeBaselineMonthlyCents: Long,
        paydayCadence: PaydayCadence,
        defaultCoolingHours: Long,
        loadStarterBuckets: Boolean,
        starterJarName: String?,
        starterJarTargetCents: Long
    ) -> Unit,
    modifier: Modifier = Modifier
) {
    var step by remember { mutableIntStateOf(0) }
    var selectedPalette by remember { mutableStateOf(profile.currentPalette()) }
    var dyslexiaSpacing by remember { mutableStateOf(profile.dyslexiaSpacing) }
    var lowStimMode by remember { mutableStateOf(profile.lowStimMode) }
    var cadence by remember { mutableStateOf(profile.currentPaydayCadence()) }
    var budgetText by remember { mutableStateOf(if (profile.monthlyIncomeCents > 0) java.math.BigDecimal.valueOf(profile.monthlyIncomeCents, 2).stripTrailingZeros().toPlainString().replace('.', java.text.DecimalFormatSymbols.getInstance().decimalSeparator) else "") }
    var incomeBaselineText by remember { mutableStateOf(if (profile.incomeBaselineMonthlyCents > 0) java.math.BigDecimal.valueOf(profile.incomeBaselineMonthlyCents, 2).stripTrailingZeros().toPlainString().replace('.', java.text.DecimalFormatSymbols.getInstance().decimalSeparator) else "") }
    var loadStarterBuckets by remember { mutableStateOf(false) }
    var coolingHours by remember { mutableLongStateOf(profile.defaultCoolingHours) }
    var selectedJar by remember { mutableStateOf<StarterJarPreset?>(null) }
    val starterJars = listOf(
        StarterJarPreset(stringResource(R.string.starter_jar_emergency), 50_000L),
        StarterJarPreset(stringResource(R.string.starter_jar_peace), 30_000L),
        StarterJarPreset(stringResource(R.string.starter_jar_joy), 20_000L)
    )

    val parsedBudget = if (budgetText.isBlank()) 0L else parseCanadianAmountCents(budgetText)
    val validBudget = parsedBudget != null && parsedBudget in 0L..1_000_000_000L
    val parsedIncomeBaseline = if (incomeBaselineText.isBlank()) 0L else parseCanadianAmountCents(incomeBaselineText)
    val validIncomeBaseline = parsedIncomeBaseline != null && parsedIncomeBaseline in 0L..1_000_000_000L

    val fallbackName = stringResource(R.string.onboarding_friend)
    val firstName = profile.displayName.trim().substringBefore(" ").ifEmpty { fallbackName }

    Surface(
        color = MaterialTheme.colorScheme.background,
        modifier = modifier.fillMaxSize()
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .navigationBarsPadding().imePadding(),
            contentAlignment = Alignment.TopCenter
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 620.dp)
                    .fillMaxSize()
                    .padding(horizontal = 22.dp, vertical = 14.dp)
            ) {
                // Top Progress & Skip
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = stringResource(R.string.onboarding_step, step + 1),
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.primary,
                        fontWeight = FontWeight.Bold
                    )
                    TextButton(
                        onClick = onSkip,
                        modifier = Modifier
                            .heightIn(min = 48.dp)
                            .testTag("onboarding_skip_button")
                    ) {
                        Text(stringResource(R.string.ui_skip_for_now))
                    }
                }

                CalmProgressBar(
                    progress = (step + 1) / 3f,
                    fillColor = MaterialTheme.colorScheme.primary,
                    height = 8.dp
                )

                Spacer(modifier = Modifier.height(20.dp))

                key(step) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(16.dp)
                    ) {
                        when (step) {
                            0 -> {
                                WizardHeader(
                                    icon = Icons.Rounded.Palette,
                                    title = stringResource(R.string.onboarding_welcome_title, firstName),
                                    subtitle = stringResource(R.string.onboarding_welcome_subtitle)
                                )

                                val isDarkPreview = LocalKindBudgetColors.current.isDark
                                CalmPalette.entries.chunked(2).forEach { rowPalettes ->
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                                    ) {
                                        rowPalettes.forEach { palette ->
                                            val isSelected = selectedPalette == palette
                                            val spec = palette.swatchSpec(darkTheme = isDarkPreview)
                                            Surface(
                                                shape = RoundedCornerShape(20.dp),
                                                color = if (isSelected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface,
                                                border = BorderStroke(
                                                    width = if (isSelected) 2.dp else 1.dp,
                                                    color = if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant
                                                ),
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .heightIn(min = 96.dp)
                                                    .clip(RoundedCornerShape(20.dp))
                                                    .clickable {
                                                        selectedPalette = palette
                                                        onPreviewPalette(palette)
                                                    }
                                                    .testTag("wizard_palette_${palette.name.lowercase()}")
                                            ) {
                                                Column(
                                                    modifier = Modifier.padding(14.dp),
                                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                                ) {
                                                    Row(
                                                        modifier = Modifier.fillMaxWidth(),
                                                        horizontalArrangement = Arrangement.SpaceBetween,
                                                        verticalAlignment = Alignment.CenterVertically
                                                    ) {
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
                                                                    .size(14.dp)
                                                                    .clip(CircleShape)
                                                                    .background(spec.softBg)
                                                            )
                                                            Box(
                                                                modifier = Modifier
                                                                    .size(11.dp)
                                                                    .clip(CircleShape)
                                                                    .background(spec.accent)
                                                            )
                                                        }
                                                        if (isSelected) {
                                                            Icon(
                                                                Icons.Rounded.Check,
                                                                contentDescription = stringResource(R.string.onboarding_selected),
                                                                tint = MaterialTheme.colorScheme.primary,
                                                                modifier = Modifier.size(18.dp)
                                                            )
                                                        }
                                                    }
                                                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                                        Text(
                                                            text = wizardPaletteLabel(palette),
                                                            style = MaterialTheme.typography.titleSmall,
                                                            fontWeight = FontWeight.Bold,
                                                            maxLines = 1,
                                                            overflow = TextOverflow.Ellipsis
                                                        )
                                                        Text(
                                                            text = wizardPaletteMood(palette),
                                                            style = MaterialTheme.typography.bodySmall,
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

                                Surface(
                                    shape = RoundedCornerShape(22.dp),
                                    color = MaterialTheme.colorScheme.surface,
                                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Column(
                                        modifier = Modifier.padding(16.dp),
                                        verticalArrangement = Arrangement.spacedBy(14.dp)
                                    ) {
                                        WizardToggleRow(
                                            title = stringResource(R.string.onboarding_dyslexia_title),
                                            subtitle = stringResource(R.string.onboarding_dyslexia_subtitle),
                                            checked = dyslexiaSpacing,
                                            onCheckedChange = {
                                                dyslexiaSpacing = it
                                                onPreviewDyslexia(it)
                                            }
                                        )
                                        WizardToggleRow(
                                            title = stringResource(R.string.onboarding_low_stim_title),
                                            subtitle = stringResource(R.string.onboarding_low_stim_subtitle),
                                            checked = lowStimMode,
                                            onCheckedChange = {
                                                lowStimMode = it
                                                onPreviewLowStim(it)
                                            }
                                        )
                                    }
                                }
                            }

                            1 -> {
                                WizardHeader(
                                    icon = Icons.Rounded.Payments,
                                    title = stringResource(R.string.onboarding_payday_title),
                                    subtitle = stringResource(R.string.onboarding_payday_subtitle)
                                )

                                Text(
                                    text = stringResource(R.string.onboarding_payday_question),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                FlowRow(
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    PaydayCadence.entries.forEach { option ->
                                        FilterChip(
                                            selected = cadence == option,
                                            onClick = { cadence = option },
                                            label = { Text(wizardPaydayCadenceLabel(option), maxLines = 1, softWrap = false) },
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        )
                                    }
                                }
                                Text(
                                    text = wizardPaydayCadenceHint(cadence),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )

                                OutlinedTextField(
                                    value = budgetText,
                                    onValueChange = { budgetText = it },
                                    label = { Text(stringResource(R.string.personal_optional_budget)) },
                                    isError = !validBudget,
                                    supportingText = { Text(stringResource(if (validBudget) R.string.personal_optional_budget_hint else R.string.personal_invalid_budget)) },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                    shape = RoundedCornerShape(16.dp),
                                    modifier = Modifier.fillMaxWidth()
                                )

                                OutlinedTextField(
                                    value = incomeBaselineText,
                                    onValueChange = { incomeBaselineText = it },
                                    label = { Text(stringResource(R.string.personal_income_baseline_title)) },
                                    isError = !validIncomeBaseline,
                                    supportingText = { Text(stringResource(if (validIncomeBaseline) R.string.personal_income_baseline_hint else R.string.personal_invalid_budget)) },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                    shape = RoundedCornerShape(16.dp),
                                    modifier = Modifier.fillMaxWidth()
                                )

                                Surface(
                                    shape = RoundedCornerShape(22.dp),
                                    color = MaterialTheme.colorScheme.surface,
                                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    Box(modifier = Modifier.padding(16.dp)) {
                                        WizardToggleRow(
                                            title = stringResource(R.string.onboarding_starter_buckets_title),
                                            subtitle = stringResource(R.string.onboarding_starter_buckets_subtitle),
                                            checked = loadStarterBuckets,
                                            onCheckedChange = { loadStarterBuckets = it }
                                        )
                                    }
                                }
                            }

                            else -> {
                                WizardHeader(
                                    icon = Icons.Rounded.HourglassTop,
                                    title = stringResource(R.string.onboarding_shield_title),
                                    subtitle = stringResource(R.string.onboarding_shield_subtitle)
                                )

                                Text(
                                    text = stringResource(R.string.onboarding_cooling_timer),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                FlowRow(
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    listOf(12L, 24L, 48L, 72L).forEach { hrs ->
                                        FilterChip(
                                            selected = coolingHours == hrs,
                                            onClick = { coolingHours = hrs },
                                            label = {
                                                Text(
                                                    if (hrs == 24L) stringResource(R.string.onboarding_cooling_recommended)
                                                    else stringResource(R.string.onboarding_cooling_hours, hrs)
                                                )
                                            },
                                            modifier = Modifier.heightIn(min = 48.dp)
                                        )
                                    }
                                }

                                Spacer(modifier = Modifier.height(4.dp))
                                Text(
                                    text = stringResource(R.string.onboarding_starter_jar_title),
                                    style = MaterialTheme.typography.titleSmall,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    starterJars.forEach { preset ->
                                        val picked = selectedJar == preset
                                        Surface(
                                            shape = RoundedCornerShape(18.dp),
                                            color = if (picked) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface,
                                            border = BorderStroke(
                                                if (picked) 2.dp else 1.dp,
                                                if (picked) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant
                                            ),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clip(RoundedCornerShape(18.dp))
                                                .clickable {
                                                    selectedJar = if (picked) null else preset
                                                }
                                        ) {
                                            Row(
                                                modifier = Modifier.padding(14.dp),
                                                horizontalArrangement = Arrangement.SpaceBetween,
                                                verticalAlignment = Alignment.CenterVertically
                                            ) {
                                                Text(
                                                    text = preset.name,
                                                    style = MaterialTheme.typography.titleSmall,
                                                    fontWeight = FontWeight.SemiBold
                                                )
                                                Text(
                                                    text = stringResource(
                                                        R.string.onboarding_goal_amount,
                                                        CanadianLocale.formatCurrency(preset.targetCents, false)
                                                    ),
                                                    style = MaterialTheme.typography.labelLarge,
                                                    color = MaterialTheme.colorScheme.primary
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(12.dp))
                    }
                }

                // Bottom Navigation Controls
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    if (step > 0) {
                        OutlinedButton(
                            onClick = { step -= 1 },
                            shape = RoundedCornerShape(18.dp),
                            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                            modifier = Modifier
                                .weight(1f)
                                .heightIn(min = 52.dp)
                        ) {
                            Text(stringResource(R.string.ui_back))
                        }
                    }

                    Button(
                        enabled = step == 0 || (validBudget && validIncomeBaseline),
                        onClick = {
                            if (step < 2) {
                                step += 1
                            } else {
                                onComplete(
                                    selectedPalette,
                                    dyslexiaSpacing,
                                    lowStimMode,
                                    parsedBudget ?: 0L,
                                    parsedIncomeBaseline ?: 0L,
                                    cadence,
                                    coolingHours,
                                    loadStarterBuckets,
                                    selectedJar?.name,
                                    selectedJar?.targetCents ?: 0L
                                )
                            }
                        },
                        shape = RoundedCornerShape(18.dp),
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
                        modifier = Modifier
                            .weight(1.6f)
                            .heightIn(min = 52.dp)
                            .testTag("onboarding_next_button")
                    ) {
                        if (step == 2) {
                            Text(stringResource(R.string.personal_finish_setup))
                        } else {
                            Text(stringResource(R.string.ui_continue))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun wizardPaletteLabel(palette: CalmPalette): String = stringResource(
    when (palette) {
        CalmPalette.SAGE -> R.string.palette_sage_label
        CalmPalette.SAND -> R.string.palette_sand_label
        CalmPalette.MIST -> R.string.palette_mist_label
        CalmPalette.LAVENDER -> R.string.palette_lavender_label
        CalmPalette.TERRACOTTA -> R.string.palette_terracotta_label
        CalmPalette.FOREST -> R.string.palette_forest_label
    }
)

@Composable
private fun wizardPaletteMood(palette: CalmPalette): String = stringResource(
    when (palette) {
        CalmPalette.SAGE -> R.string.palette_sage_mood
        CalmPalette.SAND -> R.string.palette_sand_mood
        CalmPalette.MIST -> R.string.palette_mist_mood
        CalmPalette.LAVENDER -> R.string.palette_lavender_mood
        CalmPalette.TERRACOTTA -> R.string.palette_terracotta_mood
        CalmPalette.FOREST -> R.string.palette_forest_mood
    }
)

@Composable
private fun wizardPaydayCadenceLabel(cadence: PaydayCadence): String = stringResource(
    when (cadence) {
        PaydayCadence.MONTHLY -> R.string.payday_cadence_monthly
        PaydayCadence.BIWEEKLY -> R.string.payday_cadence_biweekly
        PaydayCadence.WEEKLY -> R.string.payday_cadence_weekly
        PaydayCadence.VARIABLE -> R.string.payday_cadence_variable
    }
)

@Composable
private fun wizardPaydayCadenceHint(cadence: PaydayCadence): String = stringResource(
    when (cadence) {
        PaydayCadence.MONTHLY -> R.string.payday_hint_monthly
        PaydayCadence.BIWEEKLY -> R.string.payday_hint_biweekly
        PaydayCadence.WEEKLY -> R.string.payday_hint_weekly
        PaydayCadence.VARIABLE -> R.string.payday_hint_variable
    }
)

@Composable
private fun WizardHeader(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    title: String,
    subtitle: String
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(
            modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .background(MaterialTheme.colorScheme.primaryContainer),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onPrimaryContainer,
                modifier = Modifier.size(24.dp)
            )
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }
}

@Composable
private fun WizardToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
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
        Spacer(Modifier.width(12.dp))
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}
