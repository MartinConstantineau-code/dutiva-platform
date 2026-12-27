package com.example.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.example.R
import com.example.data.MoodTag

@Composable
fun MoodTag.localizedLabel(): String = stringResource(
    when (this) {
        MoodTag.PLANNED -> R.string.ui_mood_planned
        MoodTag.ESSENTIAL -> R.string.ui_mood_essential
        MoodTag.TREAT -> R.string.ui_mood_treat
        MoodTag.IMPULSE -> R.string.ui_mood_impulse
    }
)

@Composable
fun MoodTag.localizedGentleHint(): String = stringResource(
    when (this) {
        MoodTag.PLANNED -> R.string.ui_mood_planned_hint
        MoodTag.ESSENTIAL -> R.string.ui_mood_essential_hint
        MoodTag.TREAT -> R.string.ui_mood_treat_hint
        MoodTag.IMPULSE -> R.string.ui_mood_impulse_hint
    }
)
