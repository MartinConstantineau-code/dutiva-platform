package com.example.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.ui.theme.LocalKindBudgetColors

/**
 * Sleek capsule segmented tab switcher matching KindBudget's calm rounded aesthetic,
 * with smooth color transitions and automatic vertical stacking on narrow screens or
 * enlarged font scales for readability.
 */
@Composable
fun PersonalSectionTabs(
    labels: List<String>,
    tags: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    BoxWithConstraints(modifier.fillMaxWidth()) {
        val effectiveScale = LocalDensity.current.fontScale * (MaterialTheme.typography.bodyLarge.fontSize.value / 16f)
        val stacked = maxWidth < 300.dp || effectiveScale > 1.35f

        Surface(
            shape = RoundedCornerShape(17.dp),
            color = if (LocalKindBudgetColors.current.lowStimEnabled) MaterialTheme.colorScheme.background else MaterialTheme.colorScheme.primaryContainer,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
            modifier = Modifier.fillMaxWidth()
        ) {
            if (stacked) {
                Column(
                    modifier = Modifier.padding(4.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    labels.forEachIndexed { index, label ->
                        SectionPillTab(
                            label = label,
                            tag = tags[index],
                            isSelected = index == selectedIndex,
                            stacked = true,
                            onClick = { onSelect(index) },
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }
            } else {
                Row(
                    modifier = Modifier.padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    labels.forEachIndexed { index, label ->
                        SectionPillTab(
                            label = label,
                            tag = tags[index],
                            isSelected = index == selectedIndex,
                            stacked = false,
                            onClick = { onSelect(index) },
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionPillTab(
    label: String,
    tag: String,
    isSelected: Boolean,
    stacked: Boolean,
    onClick: () -> Unit,
    modifier: Modifier
) {
    val extended = LocalKindBudgetColors.current
    val containerColor by animateColorAsState(
        targetValue = if (!isSelected) {
            Color.Transparent
        } else if (extended.lowStimEnabled) {
            MaterialTheme.colorScheme.surfaceVariant
        } else {
            extended.heroStart
        },
        animationSpec = tween(durationMillis = if (extended.lowStimEnabled) 0 else 180),
        label = "tabContainer"
    )
    val contentColor by animateColorAsState(
        targetValue = if (!isSelected) {
            MaterialTheme.colorScheme.onPrimaryContainer
        } else if (extended.lowStimEnabled) {
            MaterialTheme.colorScheme.onSurface
        } else {
            extended.onHero
        },
        animationSpec = tween(durationMillis = if (extended.lowStimEnabled) 0 else 180),
        label = "tabContent"
    )

    Surface(
        shape = RoundedCornerShape(13.dp),
        color = containerColor,
        tonalElevation = 0.dp,
        border = if (isSelected && extended.lowStimEnabled) BorderStroke(1.dp, MaterialTheme.colorScheme.outline) else null,
        modifier = modifier
            .clip(RoundedCornerShape(13.dp))
            .clickable(role = Role.Tab, onClick = onClick)
            .heightIn(min = 44.dp)
            .testTag(tag)
            .semantics { selected = isSelected }
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 10.dp)
        ) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelLarge,
                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                color = contentColor,
                textAlign = TextAlign.Center,
                softWrap = true
            )
        }
    }
}
