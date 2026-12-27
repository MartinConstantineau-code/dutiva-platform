package com.example.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.ui.theme.LocalKindBudgetColors
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

private data class StreakDaySlot(
    val dayKey: String,
    val shortWeekday: String,
    val dayNumber: String,
    val isToday: Boolean,
    val isActive: Boolean
)

/**
 * Shame-free ADHD weekly check-in consistency calendar.
 * Celebrates every day the user showed up (logged a spend, ran a 60s check-in,
 * boosted a savings jar, or paused an impulse) without punitive broken-streak resets.
 */
@Composable
fun GentleStreakCalendarCard(
    activeDayKeys: Set<String>,
    checkedInToday: Boolean,
    onStartCheckIn: () -> Unit,
    onLogNoSpendWin: () -> Unit,
    modifier: Modifier = Modifier
) {
    val extended = LocalKindBudgetColors.current
    val borderStroke = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)

    val weekSlots = remember(activeDayKeys) {
        val dayFmt = SimpleDateFormat("EEE", Locale.getDefault())
        val cal = Calendar.getInstance()
        cal.add(Calendar.DAY_OF_YEAR, -6)
        (0..6).map { idx ->
            val y = cal.get(Calendar.YEAR)
            val m = cal.get(Calendar.MONTH) + 1
            val d = cal.get(Calendar.DAY_OF_MONTH)
            val key = "%04d-%02d-%02d".format(y, m, d)
            val slot = StreakDaySlot(
                dayKey = key,
                shortWeekday = dayFmt.format(cal.time).take(2),
                dayNumber = d.toString(),
                isToday = idx == 6,
                isActive = activeDayKeys.contains(key)
            )
            cal.add(Calendar.DAY_OF_YEAR, 1)
            slot
        }
    }

    val activeThisWeek = remember(weekSlots) { weekSlots.count { it.isActive } }
    val headline = when {
        activeThisWeek >= 7 -> stringResource(R.string.gentle_checkin_all_week)
        activeThisWeek >= 4 -> stringResource(R.string.gentle_checkin_warm_momentum, activeThisWeek)
        activeThisWeek >= 1 -> stringResource(R.string.gentle_checkin_every_return, activeThisWeek)
        else -> stringResource(R.string.gentle_checkin_fresh_week)
    }

    Surface(
        shape = RoundedCornerShape(26.dp),
        color = MaterialTheme.colorScheme.surface,
        border = borderStroke,
        modifier = modifier
            .fillMaxWidth()
            .testTag("gentle_streak_calendar_card")
    ) {
        Column(
            modifier = Modifier.padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Icon(
                        imageVector = Icons.Rounded.CalendarMonth,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(18.dp)
                    )
                    Text(
                        text = stringResource(R.string.gentle_checkin_rhythm_label),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        softWrap = true
                    )
                }
                Surface(
                    shape = RoundedCornerShape(10.dp),
                    color = if (activeThisWeek >= 4) extended.sparkGoldContainer else MaterialTheme.colorScheme.primaryContainer
                ) {
                    Text(
                        text = stringResource(R.string.gentle_checkin_days_count, activeThisWeek),
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = if (activeThisWeek >= 4) extended.onSparkGoldContainer else MaterialTheme.colorScheme.onPrimaryContainer,
                        maxLines = 1,
                        softWrap = false,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                    )
                }
            }

            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = headline,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.onSurface
                )
                Text(
                    text = stringResource(R.string.gentle_checkin_missed_days),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }

            // 7-day botanical rhythm strip
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                weekSlots.forEach { slot ->
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(
                            text = slot.shortWeekday,
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = if (slot.isToday) FontWeight.Bold else FontWeight.Medium,
                            color = if (slot.isToday) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
                        )
                        val dotBg = when {
                            slot.isActive && slot.isToday -> extended.sparkGold
                            slot.isActive -> MaterialTheme.colorScheme.primary
                            slot.isToday -> MaterialTheme.colorScheme.primaryContainer
                            else -> MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.7f)
                        }
                        val dotFg = when {
                            slot.isActive && slot.isToday -> extended.onHero
                            slot.isActive -> MaterialTheme.colorScheme.onPrimary
                            slot.isToday -> MaterialTheme.colorScheme.onPrimaryContainer
                            else -> MaterialTheme.colorScheme.onSurfaceVariant
                        }
                        Box(
                            modifier = Modifier
                                .size(36.dp)
                                .clip(CircleShape)
                                .background(dotBg),
                            contentAlignment = Alignment.Center
                        ) {
                            if (slot.isActive) {
                                Icon(
                                    imageVector = Icons.Rounded.Check,
                                    contentDescription = stringResource(R.string.gentle_checkin_showed_up_day, slot.dayNumber),
                                    tint = dotFg,
                                    modifier = Modifier.size(18.dp)
                                )
                            } else {
                                Text(
                                    text = slot.dayNumber,
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = if (slot.isToday) FontWeight.Bold else FontWeight.Medium,
                                    color = dotFg
                                )
                            }
                        }
                    }
                }
            }

            // Actions: Guided 60s Check-In + No-Spend Day Win
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                FilledTonalButton(
                    onClick = onStartCheckIn,
                    shape = RoundedCornerShape(16.dp),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                    modifier = Modifier
                        .weight(1.25f)
                        .heightIn(min = 48.dp)
                        .testTag("streak_start_checkin_button")
                ) {
                    Icon(
                        imageVector = Icons.Rounded.PlayArrow,
                        contentDescription = null,
                        modifier = Modifier.size(18.dp)
                    )
                    Spacer(modifier = Modifier.width(4.dp))
                    Text(
                        text = stringResource(if (checkedInToday) R.string.gentle_checkin_repeat else R.string.gentle_checkin_start),
                        softWrap = true
                    )
                }
                if (!checkedInToday) {
                    OutlinedButton(
                        onClick = onLogNoSpendWin,
                        shape = RoundedCornerShape(16.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .testTag("streak_no_spend_win_button")
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Spa,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp)
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = stringResource(R.string.gentle_checkin_no_spend_win),
                            softWrap = true
                        )
                    }
                } else {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = extended.sparkGoldContainer,
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.AutoAwesome,
                                contentDescription = null,
                                tint = extended.sparkGold,
                                modifier = Modifier.size(16.dp)
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Text(
                                text = stringResource(R.string.gentle_checkin_done),
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = extended.onSparkGoldContainer,
                                maxLines = 1,
                                softWrap = false
                            )
                        }
                    }
                }
            }
        }
    }
}
