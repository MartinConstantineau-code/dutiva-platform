package com.example.ui.theme

import android.app.Activity
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import com.example.data.CalmPalette

@Immutable
data class PaletteSwatchSpec(
    val heroStart: Color,
    val heroEnd: Color,
    val softBg: Color,
    val accent: Color,
    val canvas: Color
)

fun CalmPalette.swatchSpec(darkTheme: Boolean): PaletteSwatchSpec = when (this) {
    CalmPalette.SAGE -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF255941), Color(0xFF326B51), SageContainerDark, NightSagePrimary, NightCanvas)
    } else {
        PaletteSwatchSpec(SageDeep, SageMedium, SageSoft, TerracottaWarm, CreamCanvas)
    }
    CalmPalette.SAND -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF77472B), Color(0xFF865438), SandNightContainer, SandNightPrimary, SandNightCanvas)
    } else {
        PaletteSwatchSpec(SandDeep, SandMedium, SandSoft, HoneyAmber, SandCanvas)
    }
    CalmPalette.MIST -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF1D596C), Color(0xFF246A7E), MistNightContainer, MistNightPrimary, MistNightCanvas)
    } else {
        PaletteSwatchSpec(MistDeep, MistMedium, MistSoft, LavenderCalm, MistCanvas)
    }
    CalmPalette.LAVENDER -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF504084), Color(0xFF604D96), LavenderNightContainer, LavenderNightPrimary, LavenderNightCanvas)
    } else {
        PaletteSwatchSpec(LavenderDeep, LavenderMedium, LavenderMistSoft, SageDeep, LavenderCanvas)
    }
    CalmPalette.TERRACOTTA -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF8A3D27), Color(0xFFA0462B), ClayNightContainer, ClayNightPrimary, ClayNightCanvas)
    } else {
        PaletteSwatchSpec(ClayDeep, ClayMedium, ClaySoft, HoneyAmber, ClayCanvas)
    }
    CalmPalette.FOREST -> if (darkTheme) {
        PaletteSwatchSpec(Color(0xFF1A513D), Color(0xFF25654F), ForestNightContainer, ForestNightPrimary, ForestNightCanvas)
    } else {
        PaletteSwatchSpec(ForestDeep, ForestMedium, ForestSoft, SandDeep, ForestCanvas)
    }
}

@Immutable
data class KindBudgetExtendedColors(
    val sparkGold: Color,
    val sparkGoldContainer: Color,
    val onSparkGoldContainer: Color,
    val gentleAlert: Color,
    val gentleAlertContainer: Color,
    val onGentleAlertContainer: Color,
    val shieldLavender: Color,
    val shieldLavenderContainer: Color,
    val onShieldLavenderContainer: Color,
    val heroStart: Color,
    val heroEnd: Color,
    val heroPanel: Color,
    val onHero: Color,
    val heroButtonBg: Color,
    val heroButtonText: Color,
    val ring: Color,
    val lowStimEnabled: Boolean,
    val isDark: Boolean,
    val hapticsEnabled: Boolean = true
)

val LocalKindBudgetTextScale = compositionLocalOf { 1f }

val LocalKindBudgetColors = staticCompositionLocalOf {
    KindBudgetExtendedColors(
        sparkGold = HoneyDark,
        sparkGoldContainer = HoneySoft,
        onSparkGoldContainer = HoneyDark,
        gentleAlert = TerracottaDark,
        gentleAlertContainer = TerracottaSoft,
        onGentleAlertContainer = TerracottaDark,
        shieldLavender = LavenderCalm,
        shieldLavenderContainer = LavenderSoft,
        onShieldLavenderContainer = InkPrimary,
        heroStart = SageDeep,
        heroEnd = SageMedium,
        heroPanel = SagePanel,
        onHero = Color.White,
        heroButtonBg = Color.White,
        heroButtonText = SageDeep,
        ring = SageRing,
        lowStimEnabled = false,
        isDark = false,
        hapticsEnabled = true
    )
}

private val SageLightColorScheme = lightColorScheme(
    primary = SageDeep,
    onPrimary = Color.White,
    primaryContainer = SageSoft,
    onPrimaryContainer = SageAccentInk,
    secondary = TerracottaWarm,
    onSecondary = Color.White,
    secondaryContainer = SageSoft,
    onSecondaryContainer = SageAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = CreamCanvas,
    onBackground = InkPrimary,
    surface = CreamCard,
    onSurface = InkPrimary,
    surfaceVariant = CreamSurface,
    onSurfaceVariant = InkSecondary,
    surfaceContainerLowest = CreamCard,
    surfaceContainerLow = CreamCanvas,
    surfaceContainer = CreamCard,
    surfaceContainerHigh = CreamCard,
    outline = InkOutline,
    outlineVariant = InkOutlineSubtle,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val SandLightColorScheme = lightColorScheme(
    primary = SandDeep,
    onPrimary = Color.White,
    primaryContainer = SandSoft,
    onPrimaryContainer = SandAccentInk,
    secondary = SageDeep,
    onSecondary = Color.White,
    secondaryContainer = SandSoft,
    onSecondaryContainer = SandAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = SandCanvas,
    onBackground = SandInkPrimary,
    surface = SandCard,
    onSurface = SandInkPrimary,
    surfaceVariant = SandSurface,
    onSurfaceVariant = SandInkSecondary,
    surfaceContainerLowest = SandCard,
    surfaceContainerLow = SandCanvas,
    surfaceContainer = SandCard,
    surfaceContainerHigh = SandCard,
    outline = Color(0xFF847466),
    outlineVariant = SandSurfaceHigh,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val MistLightColorScheme = lightColorScheme(
    primary = MistDeep,
    onPrimary = Color.White,
    primaryContainer = MistSoft,
    onPrimaryContainer = MistAccentInk,
    secondary = LavenderCalm,
    onSecondary = Color.White,
    secondaryContainer = MistSoft,
    onSecondaryContainer = MistAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = MistCanvas,
    onBackground = MistInkPrimary,
    surface = MistCard,
    onSurface = MistInkPrimary,
    surfaceVariant = MistSurface,
    onSurfaceVariant = MistInkSecondary,
    surfaceContainerLowest = MistCard,
    surfaceContainerLow = MistCanvas,
    surfaceContainer = MistCard,
    surfaceContainerHigh = MistCard,
    outline = Color(0xFF687E86),
    outlineVariant = MistSurfaceHigh,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val LavenderLightColorScheme = lightColorScheme(
    primary = LavenderDeep,
    onPrimary = Color.White,
    primaryContainer = LavenderMistSoft,
    onPrimaryContainer = LavenderAccentInk,
    secondary = SageDeep,
    onSecondary = Color.White,
    secondaryContainer = LavenderMistSoft,
    onSecondaryContainer = LavenderAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = LavenderCanvas,
    onBackground = LavenderInkPrimary,
    surface = LavenderCard,
    onSurface = LavenderInkPrimary,
    surfaceVariant = LavenderSurface,
    onSurfaceVariant = LavenderInkSecondary,
    surfaceContainerLowest = LavenderCard,
    surfaceContainerLow = LavenderCanvas,
    surfaceContainer = LavenderCard,
    surfaceContainerHigh = LavenderCard,
    outline = Color(0xFF776C91),
    outlineVariant = LavenderSurfaceHigh,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val TerracottaLightColorScheme = lightColorScheme(
    primary = ClayDeep,
    onPrimary = Color.White,
    primaryContainer = ClaySoft,
    onPrimaryContainer = ClayAccentInk,
    secondary = SageDeep,
    onSecondary = Color.White,
    secondaryContainer = ClaySoft,
    onSecondaryContainer = ClayAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = ClayCanvas,
    onBackground = ClayInkPrimary,
    surface = ClayCard,
    onSurface = ClayInkPrimary,
    surfaceVariant = ClaySurface,
    onSurfaceVariant = ClayInkSecondary,
    surfaceContainerLowest = ClayCard,
    surfaceContainerLow = ClayCanvas,
    surfaceContainer = ClayCard,
    surfaceContainerHigh = ClayCard,
    outline = Color(0xFF896E64),
    outlineVariant = ClaySurfaceHigh,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val ForestLightColorScheme = lightColorScheme(
    primary = ForestDeep,
    onPrimary = Color.White,
    primaryContainer = ForestSoft,
    onPrimaryContainer = ForestAccentInk,
    secondary = SandDeep,
    onSecondary = Color.White,
    secondaryContainer = ForestSoft,
    onSecondaryContainer = ForestAccentInk,
    tertiary = HoneyAmber,
    onTertiary = Color.White,
    tertiaryContainer = HoneySoft,
    onTertiaryContainer = HoneyDark,
    background = ForestCanvas,
    onBackground = ForestInkPrimary,
    surface = ForestCard,
    onSurface = ForestInkPrimary,
    surfaceVariant = ForestSurface,
    onSurfaceVariant = ForestInkSecondary,
    surfaceContainerLowest = ForestCard,
    surfaceContainerLow = ForestCanvas,
    surfaceContainer = ForestCard,
    surfaceContainerHigh = ForestCard,
    outline = Color(0xFF637E72),
    outlineVariant = ForestSurfaceHigh,
    error = TerracottaWarm,
    onError = Color.White,
    errorContainer = TerracottaSoft,
    onErrorContainer = TerracottaDark
)

private val LowStimLightColorScheme = lightColorScheme(
    primary = LowStimPrimary,
    onPrimary = Color.White,
    primaryContainer = LowStimAccent,
    onPrimaryContainer = LowStimAccentInk,
    secondary = LowStimPrimary,
    onSecondary = Color.White,
    secondaryContainer = LowStimAccent,
    onSecondaryContainer = LowStimAccentInk,
    tertiary = LowStimPrimary,
    onTertiary = Color.White,
    tertiaryContainer = LowStimAccent,
    onTertiaryContainer = LowStimAccentInk,
    background = LowStimCanvas,
    onBackground = LowStimInk,
    surface = LowStimCard,
    onSurface = LowStimInk,
    surfaceVariant = LowStimAccent,
    onSurfaceVariant = LowStimMuted,
    surfaceContainerLowest = LowStimCard,
    surfaceContainerLow = LowStimCanvas,
    surfaceContainer = LowStimCard,
    surfaceContainerHigh = LowStimCard,
    outline = Color(0xFF827E76),
    outlineVariant = LowStimLine,
    error = Color(0xFF805047),
    onError = Color.White,
    errorContainer = Color(0xFFEFE4E1),
    onErrorContainer = InkPrimary
)

private val SageDarkColorScheme = darkColorScheme(
    primary = NightSagePrimary,
    onPrimary = Color(0xFF0E291F),
    primaryContainer = SageContainerDark,
    onPrimaryContainer = SageNightAccentInk,
    secondary = NightTerracotta,
    onSecondary = Color(0xFF3E180B),
    secondaryContainer = Color(0xFF213D33),
    onSecondaryContainer = SageNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = NightCanvas,
    onBackground = NightTextPrimary,
    surface = NightSurface,
    onSurface = NightTextPrimary,
    surfaceVariant = NightSurfaceHigh,
    onSurfaceVariant = NightTextSecondary,
    surfaceContainerLowest = NightCanvas,
    surfaceContainerLow = NightSurface,
    surfaceContainer = NightSurface,
    surfaceContainerHigh = NightSurface,
    outline = NightOutline,
    outlineVariant = NightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val SandDarkColorScheme = darkColorScheme(
    primary = SandNightPrimary,
    onPrimary = Color(0xFF2E1B10),
    primaryContainer = SandNightContainer,
    onPrimaryContainer = SandNightAccentInk,
    secondary = NightSagePrimary,
    onSecondary = Color(0xFF0E291F),
    secondaryContainer = SandNightContainer,
    onSecondaryContainer = SandNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = SandNightCanvas,
    onBackground = SandNightText,
    surface = SandNightSurface,
    onSurface = SandNightText,
    surfaceVariant = SandNightSurfaceHigh,
    onSurfaceVariant = SandNightMuted,
    surfaceContainerLowest = SandNightCanvas,
    surfaceContainerLow = SandNightSurface,
    surfaceContainer = SandNightSurface,
    surfaceContainerHigh = SandNightSurface,
    outline = Color(0xFF918174),
    outlineVariant = SandNightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val MistDarkColorScheme = darkColorScheme(
    primary = MistNightPrimary,
    onPrimary = Color(0xFF0E252D),
    primaryContainer = MistNightContainer,
    onPrimaryContainer = MistNightAccentInk,
    secondary = Color(0xFFB5B0DC),
    onSecondary = Color(0xFF221E3A),
    secondaryContainer = MistNightContainer,
    onSecondaryContainer = MistNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = MistNightCanvas,
    onBackground = MistNightText,
    surface = MistNightSurface,
    onSurface = MistNightText,
    surfaceVariant = MistNightSurfaceHigh,
    onSurfaceVariant = MistNightMuted,
    surfaceContainerLowest = MistNightCanvas,
    surfaceContainerLow = MistNightSurface,
    surfaceContainer = MistNightSurface,
    surfaceContainerHigh = MistNightSurface,
    outline = Color(0xFF73858C),
    outlineVariant = MistNightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val LavenderDarkColorScheme = darkColorScheme(
    primary = LavenderNightPrimary,
    onPrimary = Color(0xFF231845),
    primaryContainer = LavenderNightContainer,
    onPrimaryContainer = LavenderNightAccentInk,
    secondary = NightSagePrimary,
    onSecondary = Color(0xFF0E291F),
    secondaryContainer = LavenderNightContainer,
    onSecondaryContainer = LavenderNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = LavenderNightCanvas,
    onBackground = LavenderNightText,
    surface = LavenderNightSurface,
    onSurface = LavenderNightText,
    surfaceVariant = LavenderNightSurfaceHigh,
    onSurfaceVariant = LavenderNightMuted,
    surfaceContainerLowest = LavenderNightCanvas,
    surfaceContainerLow = LavenderNightSurface,
    surfaceContainer = LavenderNightSurface,
    surfaceContainerHigh = LavenderNightSurface,
    outline = Color(0xFF837A9C),
    outlineVariant = LavenderNightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val TerracottaDarkColorScheme = darkColorScheme(
    primary = ClayNightPrimary,
    onPrimary = Color(0xFF3D170B),
    primaryContainer = ClayNightContainer,
    onPrimaryContainer = ClayNightAccentInk,
    secondary = NightSagePrimary,
    onSecondary = Color(0xFF0E291F),
    secondaryContainer = ClayNightContainer,
    onSecondaryContainer = ClayNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = ClayNightCanvas,
    onBackground = ClayNightText,
    surface = ClayNightSurface,
    onSurface = ClayNightText,
    surfaceVariant = ClayNightSurfaceHigh,
    onSurfaceVariant = ClayNightMuted,
    surfaceContainerLowest = ClayNightCanvas,
    surfaceContainerLow = ClayNightSurface,
    surfaceContainer = ClayNightSurface,
    surfaceContainerHigh = ClayNightSurface,
    outline = Color(0xFF968077),
    outlineVariant = ClayNightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val ForestDarkColorScheme = darkColorScheme(
    primary = ForestNightPrimary,
    onPrimary = Color(0xFF0A2A1E),
    primaryContainer = ForestNightContainer,
    onPrimaryContainer = ForestNightAccentInk,
    secondary = SandNightPrimary,
    onSecondary = Color(0xFF2E1B10),
    secondaryContainer = ForestNightContainer,
    onSecondaryContainer = ForestNightAccentInk,
    tertiary = NightAmber,
    onTertiary = Color(0xFF362200),
    tertiaryContainer = Color(0xFF47330F),
    onTertiaryContainer = HoneySoft,
    background = ForestNightCanvas,
    onBackground = ForestNightText,
    surface = ForestNightSurface,
    onSurface = ForestNightText,
    surfaceVariant = ForestNightSurfaceHigh,
    onSurfaceVariant = ForestNightMuted,
    surfaceContainerLowest = ForestNightCanvas,
    surfaceContainerLow = ForestNightSurface,
    surfaceContainer = ForestNightSurface,
    surfaceContainerHigh = ForestNightSurface,
    outline = Color(0xFF6F867B),
    outlineVariant = ForestNightLine,
    error = NightTerracotta,
    onError = Color(0xFF3E180B),
    errorContainer = Color(0xFF4A2519),
    onErrorContainer = TerracottaSoft
)

private val LowStimDarkColorScheme = darkColorScheme(
    primary = Color(0xFFB5C3BA), onPrimary = Color(0xFF17241B),
    primaryContainer = LowStimDarkAccent, onPrimaryContainer = LowStimDarkAccentInk,
    secondary = Color(0xFFBEC0B6), onSecondary = Color(0xFF22251F),
    secondaryContainer = LowStimDarkAccent, onSecondaryContainer = LowStimDarkAccentInk,
    tertiary = Color(0xFFBEC0B6), onTertiary = Color(0xFF22251F),
    tertiaryContainer = LowStimDarkAccent, onTertiaryContainer = LowStimDarkAccentInk,
    background = LowStimDarkCanvas, onBackground = LowStimDarkInk,
    surface = LowStimDarkCard, onSurface = LowStimDarkInk,
    surfaceVariant = LowStimDarkAccent, onSurfaceVariant = LowStimDarkMuted,
    surfaceContainerLowest = LowStimDarkCanvas, surfaceContainerLow = LowStimDarkCard,
    surfaceContainer = LowStimDarkCard, surfaceContainerHigh = LowStimDarkCard,
    outline = LowStimDarkMuted, outlineVariant = LowStimDarkLine,
    error = Color(0xFFDCC0B7), onError = Color(0xFF40251F),
    errorContainer = Color(0xFF47352F), onErrorContainer = Color(0xFFEDE0DC)
)

val KindBudgetShapes = Shapes(
    extraSmall = RoundedCornerShape(14.dp),
    small = RoundedCornerShape(14.dp),
    medium = RoundedCornerShape(20.dp),
    large = RoundedCornerShape(24.dp),
    extraLarge = RoundedCornerShape(24.dp)
)

@Composable
fun KindBudgetTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    lowStimMode: Boolean = false,
    calmPalette: CalmPalette = CalmPalette.SAGE,
    dyslexiaSpacing: Boolean = false,
    textScale: Float = 1.0f,
    hapticsEnabled: Boolean = true,
    content: @Composable () -> Unit
) {
    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            val window = (view.context as? Activity)?.window ?: return@SideEffect
            val controller = WindowCompat.getInsetsController(window, view)
            controller.isAppearanceLightStatusBars = !darkTheme
            controller.isAppearanceLightNavigationBars = !darkTheme
        }
    }

    val colorScheme: ColorScheme = when {
        darkTheme && lowStimMode -> LowStimDarkColorScheme
        darkTheme -> when (calmPalette) {
            CalmPalette.SAGE -> SageDarkColorScheme
            CalmPalette.SAND -> SandDarkColorScheme
            CalmPalette.MIST -> MistDarkColorScheme
            CalmPalette.LAVENDER -> LavenderDarkColorScheme
            CalmPalette.TERRACOTTA -> TerracottaDarkColorScheme
            CalmPalette.FOREST -> ForestDarkColorScheme
        }
        lowStimMode -> LowStimLightColorScheme
        else -> when (calmPalette) {
            CalmPalette.SAGE -> SageLightColorScheme
            CalmPalette.SAND -> SandLightColorScheme
            CalmPalette.MIST -> MistLightColorScheme
            CalmPalette.LAVENDER -> LavenderLightColorScheme
            CalmPalette.TERRACOTTA -> TerracottaLightColorScheme
            CalmPalette.FOREST -> ForestLightColorScheme
        }
    }

    val extendedColors = when {
        lowStimMode && darkTheme -> KindBudgetExtendedColors(
            sparkGold = Color(0xFFBEC0B6), sparkGoldContainer = Color(0xFF384039),
            onSparkGoldContainer = Color(0xFFE5EDE7),
            gentleAlert = Color(0xFFDCC0B7), gentleAlertContainer = Color(0xFF47352F),
            onGentleAlertContainer = Color(0xFFEDE0DC),
            shieldLavender = Color(0xFFBEC7BF), shieldLavenderContainer = Color(0xFF35443C),
            onShieldLavenderContainer = Color(0xFFE5EDE7),
            heroStart = LowStimDarkHero, heroEnd = LowStimDarkHeroAlt,
            heroPanel = LowStimDarkPanel,
            onHero = Color(0xFFFAFBF7), heroButtonBg = LowStimDarkHero,
            heroButtonText = Color(0xFFFAFBF7), ring = LowStimDarkRing, lowStimEnabled = true, isDark = true,
            hapticsEnabled = hapticsEnabled
        )
        lowStimMode && !darkTheme -> KindBudgetExtendedColors(
            sparkGold = LowStimAccent,
            sparkGoldContainer = Color(0xFFEAE8E2),
            onSparkGoldContainer = InkPrimary,
            gentleAlert = Color(0xFF795249),
            gentleAlertContainer = Color(0xFFEFE7E4),
            onGentleAlertContainer = InkPrimary,
            shieldLavender = Color(0xFF6B6E75),
            shieldLavenderContainer = Color(0xFFE7E8EB),
            onShieldLavenderContainer = InkPrimary,
            heroStart = LowStimPrimary,
            heroEnd = LowStimPrimaryAlt,
            heroPanel = LowStimPanel,
            onHero = LowStimHeroInk,
            heroButtonBg = LowStimPrimary,
            heroButtonText = LowStimHeroInk,
            ring = LowStimRing,
            lowStimEnabled = true,
            isDark = false,
            hapticsEnabled = hapticsEnabled
        )
        darkTheme -> {
            val (hStart, hEnd, hPanel, hBtnBg, hBtnTxt) = when (calmPalette) {
                CalmPalette.SAGE -> Quint(Color(0xFF255941), Color(0xFF326B51), Color(0xFF1C4835), SageNightCta, SageNightCtaInk)
                CalmPalette.SAND -> Quint(Color(0xFF77472B), Color(0xFF865438), Color(0xFF613C29), SandNightCta, SandNightCtaInk)
                CalmPalette.MIST -> Quint(Color(0xFF1D596C), Color(0xFF246A7E), Color(0xFF17495C), MistNightCta, MistNightCtaInk)
                CalmPalette.LAVENDER -> Quint(Color(0xFF504084), Color(0xFF604D96), Color(0xFF42316F), LavenderNightCta, LavenderNightCtaInk)
                CalmPalette.TERRACOTTA -> Quint(Color(0xFF8A3D27), Color(0xFFA0462B), Color(0xFF71301F), ClayNightCta, ClayNightCtaInk)
                CalmPalette.FOREST -> Quint(Color(0xFF1A513D), Color(0xFF25654F), Color(0xFF12412F), ForestNightCta, ForestNightCtaInk)
            }
            KindBudgetExtendedColors(
                sparkGold = NightAmber,
                sparkGoldContainer = Color(0xFF3A2E17),
                onSparkGoldContainer = HoneySoft,
                gentleAlert = NightTerracotta,
                gentleAlertContainer = Color(0xFF422921),
                onGentleAlertContainer = TerracottaSoft,
                shieldLavender = Color(0xFFB5B0DC),
                shieldLavenderContainer = Color(0xFF28263B),
                onShieldLavenderContainer = LavenderSoft,
                heroStart = hStart,
                heroEnd = hEnd,
                heroPanel = hPanel,
                onHero = Color(0xFFF2F5F2),
                heroButtonBg = hBtnBg,
                heroButtonText = hBtnTxt,
                ring = when (calmPalette) {
                    CalmPalette.SAGE -> NightSagePrimary
                    CalmPalette.SAND -> SandNightPrimary
                    CalmPalette.MIST -> MistNightPrimary
                    CalmPalette.LAVENDER -> LavenderNightPrimary
                    CalmPalette.TERRACOTTA -> ClayNightPrimary
                    CalmPalette.FOREST -> ForestNightPrimary
                },
                lowStimEnabled = lowStimMode,
                isDark = true,
                hapticsEnabled = hapticsEnabled
            )
        }
        else -> {
            val (hStart, hEnd, hPanel, hBtnTxt) = when (calmPalette) {
                CalmPalette.SAGE -> Quad(SageDeep, SageMedium, SagePanel, SageCtaInk)
                CalmPalette.SAND -> Quad(SandDeep, SandMedium, SandPanel, SandCtaInk)
                CalmPalette.MIST -> Quad(MistDeep, MistMedium, MistPanel, MistCtaInk)
                CalmPalette.LAVENDER -> Quad(LavenderDeep, LavenderMedium, LavenderPanel, LavenderCtaInk)
                CalmPalette.TERRACOTTA -> Quad(ClayDeep, ClayMedium, ClayPanel, ClayCtaInk)
                CalmPalette.FOREST -> Quad(ForestDeep, ForestMedium, ForestPanel, ForestCtaInk)
            }
            KindBudgetExtendedColors(
                sparkGold = HoneyDark,
                sparkGoldContainer = HoneySoft,
                onSparkGoldContainer = HoneyDark,
                gentleAlert = TerracottaDark,
                gentleAlertContainer = TerracottaSoft,
                onGentleAlertContainer = TerracottaDark,
                shieldLavender = LavenderCalm,
                shieldLavenderContainer = LavenderSoft,
                onShieldLavenderContainer = InkPrimary,
                heroStart = hStart,
                heroEnd = hEnd,
                heroPanel = hPanel,
                onHero = Color.White,
                heroButtonBg = when (calmPalette) {
                    CalmPalette.SAGE -> SageCta
                    CalmPalette.SAND -> SandCta
                    CalmPalette.MIST -> MistCta
                    CalmPalette.LAVENDER -> LavenderCta
                    CalmPalette.TERRACOTTA -> ClayCta
                    CalmPalette.FOREST -> ForestCta
                },
                heroButtonText = hBtnTxt,
                ring = when (calmPalette) {
                    CalmPalette.SAGE -> SageRing
                    CalmPalette.SAND -> SandRing
                    CalmPalette.MIST -> MistRing
                    CalmPalette.LAVENDER -> LavenderRing
                    CalmPalette.TERRACOTTA -> ClayRing
                    CalmPalette.FOREST -> ForestRing
                },
                lowStimEnabled = false,
                isDark = false,
                hapticsEnabled = hapticsEnabled
            )
        }
    }

    val typography = remember(dyslexiaSpacing, textScale) {
        buildKindBudgetTypography(dyslexiaSpacing = dyslexiaSpacing, textScale = textScale)
    }

    CompositionLocalProvider(
        LocalKindBudgetColors provides extendedColors,
        LocalKindBudgetTextScale provides textScale
    ) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = typography,
            shapes = KindBudgetShapes,
            content = content
        )
    }
}

private data class Quad(val a: Color, val b: Color, val c: Color, val d: Color)
private data class Quint(val a: Color, val b: Color, val c: Color, val d: Color, val e: Color)
