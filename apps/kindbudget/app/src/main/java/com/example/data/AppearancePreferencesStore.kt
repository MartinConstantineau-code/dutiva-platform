package com.example.data

import androidx.core.content.edit
import android.content.Context

data class AppearancePreferences(
    val calmPalette: CalmPalette? = null,
    val themeMode: ThemeMode? = null,
    val lowStimMode: Boolean? = null,
    val dyslexiaSpacing: Boolean? = null,
    val textScaleLevel: Long? = null,
    val hapticsEnabled: Boolean? = null
)

/**
 * Lightweight local cache for visual appearance preferences so theme/palette changes
 * apply instantaneously (even offline or during cold start) and stay in sync with Firestore.
 */
class AppearancePreferencesStore(context: Context) {

    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadForUser(userId: String): AppearancePreferences {
        val prefix = keyPrefix(userId)
        val palette = prefs.getString("${prefix}palette", null)?.let { CalmPalette.fromRaw(it) }
        val mode = prefs.getString("${prefix}theme_mode", null)?.let { ThemeMode.fromRaw(it) }
        val lowStim = if (prefs.contains("${prefix}low_stim")) prefs.getBoolean("${prefix}low_stim", false) else null
        val dyslexia = if (prefs.contains("${prefix}dyslexia")) prefs.getBoolean("${prefix}dyslexia", false) else null
        val scale = if (prefs.contains("${prefix}text_scale")) prefs.getLong("${prefix}text_scale", 0L) else null
        val haptics = if (prefs.contains("${prefix}haptics")) prefs.getBoolean("${prefix}haptics", true) else null
        return AppearancePreferences(
            calmPalette = palette,
            themeMode = mode,
            lowStimMode = lowStim,
            dyslexiaSpacing = dyslexia,
            textScaleLevel = scale,
            hapticsEnabled = haptics
        )
    }

    fun loadLastUsed(): AppearancePreferences {
        val palette = prefs.getString("last_palette", null)?.let { CalmPalette.fromRaw(it) }
        val mode = prefs.getString("last_theme_mode", null)?.let { ThemeMode.fromRaw(it) }
        val lowStim = if (prefs.contains("last_low_stim")) prefs.getBoolean("last_low_stim", false) else null
        val dyslexia = if (prefs.contains("last_dyslexia")) prefs.getBoolean("last_dyslexia", false) else null
        val scale = if (prefs.contains("last_text_scale")) prefs.getLong("last_text_scale", 0L) else null
        val haptics = if (prefs.contains("last_haptics")) prefs.getBoolean("last_haptics", true) else null
        return AppearancePreferences(
            calmPalette = palette,
            themeMode = mode,
            lowStimMode = lowStim,
            dyslexiaSpacing = dyslexia,
            textScaleLevel = scale,
            hapticsEnabled = haptics
        )
    }

    fun saveForUser(
        userId: String,
        calmPalette: CalmPalette? = null,
        themeMode: ThemeMode? = null,
        lowStimMode: Boolean? = null,
        dyslexiaSpacing: Boolean? = null,
        textScaleLevel: Long? = null,
        hapticsEnabled: Boolean? = null
    ) {
        val prefix = keyPrefix(userId)
        prefs.edit {
            if (calmPalette != null) {
                putString("${prefix}palette", calmPalette.name)
                putString("last_palette", calmPalette.name)
            }
            if (themeMode != null) {
                putString("${prefix}theme_mode", themeMode.name)
                putString("last_theme_mode", themeMode.name)
            }
            if (lowStimMode != null) {
                putBoolean("${prefix}low_stim", lowStimMode)
                putBoolean("last_low_stim", lowStimMode)
            }
            if (dyslexiaSpacing != null) {
                putBoolean("${prefix}dyslexia", dyslexiaSpacing)
                putBoolean("last_dyslexia", dyslexiaSpacing)
            }
            if (textScaleLevel != null) {
                putLong("${prefix}text_scale", textScaleLevel)
                putLong("last_text_scale", textScaleLevel)
            }
            if (hapticsEnabled != null) {
                putBoolean("${prefix}haptics", hapticsEnabled)
                putBoolean("last_haptics", hapticsEnabled)
            }
        }
    }

    private fun keyPrefix(userId: String): String = "u_${userId.take(64)}_"

    companion object {
        private const val PREFS_NAME = "kindbudget_appearance_prefs"
    }
}
