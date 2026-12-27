package com.example.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.example.R

// Plus Jakarta Sans for warm, rounded headlines & crystal-clear financial figures
val DisplayFontFamily = FontFamily(
    Font(R.font.plus_jakarta_sans, FontWeight.Normal),
    Font(R.font.plus_jakarta_sans, FontWeight.Medium),
    Font(R.font.plus_jakarta_sans, FontWeight.SemiBold),
    Font(R.font.plus_jakarta_sans, FontWeight.Bold)
)

// Lexend for ADHD & dyslexia-friendly low visual-crowding body copy
val BodyFontFamily = FontFamily(
    Font(R.font.lexend, FontWeight.Normal),
    Font(R.font.lexend, FontWeight.Medium),
    Font(R.font.lexend, FontWeight.SemiBold),
    Font(R.font.lexend, FontWeight.Bold)
)

val KindBudgetTypography = buildKindBudgetTypography(dyslexiaSpacing = false, textScale = 1.0f)

fun buildKindBudgetTypography(
    dyslexiaSpacing: Boolean,
    textScale: Float
): Typography {
    val scale = textScale.coerceIn(0.95f, 1.3f)
    val lineBoost = if (dyslexiaSpacing) 1.16f else 1.0f
    val extraLetterSp = if (dyslexiaSpacing) 0.55f else 0f
    val headlineFamily = if (dyslexiaSpacing) BodyFontFamily else DisplayFontFamily

    fun style(
        family: FontFamily,
        weight: FontWeight,
        sizeSp: Float,
        lineHeightSp: Float,
        baseLetterSp: Float,
        applyExtraTracking: Boolean = true
    ) = TextStyle(
        fontFamily = family,
        fontWeight = weight,
        fontSize = (sizeSp * scale).sp,
        lineHeight = (lineHeightSp * scale * lineBoost).sp,
        letterSpacing = (baseLetterSp + if (applyExtraTracking) extraLetterSp else 0f).sp
    )

    return Typography(
        displayLarge = style(headlineFamily, FontWeight.SemiBold, 40f, 48f, -0.5f, applyExtraTracking = false),
        displayMedium = style(headlineFamily, FontWeight.SemiBold, 36f, 44f, -0.35f, applyExtraTracking = false),
        displaySmall = style(headlineFamily, FontWeight.Bold, 30f, 38f, 0f),
        headlineSmall = style(headlineFamily, FontWeight.SemiBold, 23f, 30f, -0.2f),
        headlineLarge = style(headlineFamily, FontWeight.Bold, 26f, 34f, 0f),
        headlineMedium = style(headlineFamily, FontWeight.SemiBold, 22f, 29f, 0f),
        titleLarge = style(headlineFamily, FontWeight.SemiBold, 19f, 26f, 0.1f),
        titleMedium = style(BodyFontFamily, FontWeight.SemiBold, 16f, 23f, 0.15f),
        titleSmall = style(BodyFontFamily, FontWeight.Medium, 14f, 20f, 0.15f),
        bodyLarge = style(BodyFontFamily, FontWeight.Normal, 16f, 25f, 0.25f),
        bodyMedium = style(BodyFontFamily, FontWeight.Normal, 14f, 22f, 0.25f),
        bodySmall = style(BodyFontFamily, FontWeight.Normal, 13f, 20f, 0.3f),
        labelLarge = style(BodyFontFamily, FontWeight.SemiBold, 14f, 20f, 0.2f),
        labelMedium = style(BodyFontFamily, FontWeight.Medium, 12f, 16f, 0.35f),
        labelSmall = style(BodyFontFamily, FontWeight.Medium, 12f, 18f, 0.4f)
    )
}
