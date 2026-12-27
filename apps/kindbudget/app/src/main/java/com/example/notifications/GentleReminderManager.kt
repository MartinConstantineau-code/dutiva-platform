package com.example.notifications

import androidx.core.content.edit
import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.example.MainActivity
import com.example.R
import com.example.data.local.CurrentAccountOwner
import com.example.ai.AdhdTaxRadarSummary
import com.example.ai.RadarKind
import com.example.data.ImpulseItem
import com.example.data.SavingsGoal
import com.example.data.SavingsMilestones
import com.example.ui.components.BudgetLimitCue
import com.example.ui.components.BudgetLimitTier
import com.example.ui.components.formatCurrency
import java.util.Calendar
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.math.abs

object GentleReminderManager {
    const val CHANNEL_ID = "kindbudget_gentle_nudges"

    private val IMPULSE_REQUEST_CODES = listOf(4101, 4102, 4103)
    private val RADAR_REQUEST_CODES = listOf(4201, 4202, 4203)
    private const val SAVINGS_CHECKIN_REQUEST_CODE = 4301
    private const val BUDGET_GROUP_NOTIFICATION_ID = 4400
    private const val TEST_NOTIFICATION_ID = 4999
    private const val PREFS_BUDGET_NUDGES = "kindbudget_budget_limit_nudges"
    private const val KEY_NOTIFIED_KEYS = "notified_bucket_tier_keys"
    private const val PREFS_SCHEDULED = "kindbudget_scheduled_reminders"
    private const val KEY_SCHEDULED = "scheduled_reminders"
    private val REMINDER_REQUEST_CODES = IMPULSE_REQUEST_CODES + RADAR_REQUEST_CODES + SAVINGS_CHECKIN_REQUEST_CODE

    fun ensureChannel(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            context.getString(R.string.notif_channel_name),
            NotificationManager.IMPORTANCE_DEFAULT
        ).apply {
            description = context.getString(R.string.notif_channel_desc)
        }
        manager.createNotificationChannel(channel)
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return false
        }
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    fun syncReminders(
        context: Context,
        enabled: Boolean,
        activeCoolingItems: List<ImpulseItem>,
        radarSummary: AdhdTaxRadarSummary,
        savingsGoals: List<SavingsGoal> = emptyList()
    ) {
        cancelAll(context)
        if (!enabled || !hasNotificationPermission(context)) return

        ensureChannel(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val now = System.currentTimeMillis()
        val minFutureMillis = now + TimeUnit.MINUTES.toMillis(1)

        // 1. Schedule up to 3 Impulse Shield cooling timer completions (inexact AlarmManager.set)
        activeCoolingItems
            .filter { it.unlockAtMillis > minFutureMillis }
            .sortedBy { it.unlockAtMillis }
            .take(IMPULSE_REQUEST_CODES.size)
            .forEachIndexed { idx, item ->
                val reqCode = IMPULSE_REQUEST_CODES[idx]
                scheduleInexact(
                    context = context,
                    alarmManager = alarmManager,
                    requestCode = reqCode,
                    triggerAtMillis = item.unlockAtMillis,
                    title = context.getString(R.string.notif_impulse_title, item.itemName),
                    body = context.getString(R.string.notif_impulse_body)
                )
            }

        // 2. Schedule up to 3 upcoming ADHD Tax Radar trials/bills (1 day before or 6 hours from now if due soon)
        radarSummary.alerts
            .filter { it.kind == RadarKind.FREE_TRIAL || it.kind == RadarKind.TRACKED_BILL }
            .filter { (it.daysUntil ?: 99) in 0..7 }
            .sortedBy { it.daysUntil ?: 99 }
            .take(RADAR_REQUEST_CODES.size)
            .forEachIndexed { idx, alert ->
                val reqCode = RADAR_REQUEST_CODES[idx]
                val daysUntil = (alert.daysUntil ?: 1).coerceAtLeast(0)
                val leadDays = (daysUntil - 1).coerceAtLeast(0)
                val triggerAt = if (leadDays > 0) {
                    now + TimeUnit.DAYS.toMillis(leadDays.toLong())
                } else {
                    now + TimeUnit.HOURS.toMillis(6)
                }
                val label = context.getString(
                    if (alert.kind == RadarKind.FREE_TRIAL) R.string.notif_radar_trial_label
                    else R.string.notif_radar_bill_label
                )
                scheduleInexact(
                    context = context,
                    alarmManager = alarmManager,
                    requestCode = reqCode,
                    triggerAtMillis = triggerAt,
                    title = context.getString(R.string.notif_radar_title, label, alert.title),
                    body = context.getString(R.string.notif_radar_body, alert.subtitle)
                )
            }

        // 3. Schedule 1 gentle 3-day check-in nudge for the savings jar closest to its next micro-milestone
        val spotlight = savingsGoals
            .mapNotNull { goal ->
                val next = SavingsMilestones.nextUpcoming(goal.progressPercentInt() / 100f) ?: return@mapNotNull null
                Triple(goal, next, SavingsMilestones.amountNeededCentsFor(goal, next))
            }
            .minByOrNull { (_, _, needed) -> needed }

        if (spotlight != null) {
            val (goal, nextMilestone, needed) = spotlight
            val pct = goal.progressPercentInt()
            scheduleInexact(
                context = context,
                alarmManager = alarmManager,
                requestCode = SAVINGS_CHECKIN_REQUEST_CODE,
                triggerAtMillis = now + TimeUnit.DAYS.toMillis(3),
                title = context.getString(R.string.notif_savings_title, goal.name),
                body = context.getString(
                    R.string.notif_savings_body,
                    pct,
                    formatCurrency(needed, false),
                    nextMilestone.title,
                    nextMilestone.percent
                )
            )
        }
    }

    fun cancelAll(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        REMINDER_REQUEST_CODES.forEach { reqCode ->
            val intent = Intent(context, GentleReminderReceiver::class.java)
            val pending = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pending != null) {
                alarmManager.cancel(pending)
                pending.cancel()
            }
        }
        context.getSharedPreferences(PREFS_SCHEDULED, Context.MODE_PRIVATE).edit { remove(KEY_SCHEDULED) }
    }

    fun sendTestGentleNudge(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return false
        }
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
        ensureChannel(context)

        val tapIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val contentPending = PendingIntent.getActivity(
            context,
            TEST_NOTIFICATION_ID,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentTitle(context.getString(R.string.notif_test_title))
            .setContentText(context.getString(R.string.notif_test_short))
            .setStyle(
                NotificationCompat.BigTextStyle().bigText(
                    context.getString(R.string.notif_test_big)
                )
            )
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(contentPending)
            .build()

        return try {
            NotificationManagerCompat.from(context).notify(TEST_NOTIFICATION_ID, notification)
            true
        } catch (_: SecurityException) {
            false
        }
    }

    /**
     * Posts opt-in, shame-free local push notifications when any spending category
     * crosses a soft threshold (75% approaching, 95% near cushion, >100% shifted).
     * Deduplicated per month + bucket + tier so ADHD users never get nagged twice.
     */
    fun notifyApproachingBudgetLimits(
        context: Context,
        enabled: Boolean,
        cues: List<BudgetLimitCue>
    ) {
        if (!enabled || cues.isEmpty() || !hasNotificationPermission(context)) return

        val cal = Calendar.getInstance()
        val monthPrefix = "%04d-%02d".format(cal.get(Calendar.YEAR), cal.get(Calendar.MONTH) + 1)

        val prefs = context.getSharedPreferences(PREFS_BUDGET_NUDGES, Context.MODE_PRIVATE)
        val existingSet = prefs.getStringSet(KEY_NOTIFIED_KEYS, emptySet()).orEmpty()
            .filter { it.startsWith("$monthPrefix|") }
            .toMutableSet()

        val newlyCrossed = cues.filter { cue ->
            val key = "$monthPrefix|${cue.bucket.id}|${cue.tier.name}"
            !existingSet.contains(key)
        }
        if (newlyCrossed.isEmpty()) return

        ensureChannel(context)

        // Cap simultaneous pings to avoid sensory overload: group if 3+ buckets crossed at once
        if (newlyCrossed.size >= 3) {
            val names = newlyCrossed.take(3).joinToString(", ") { it.bucket.name }
            val extra = if (newlyCrossed.size > 3) {
                context.getString(R.string.notif_budget_group_extra, newlyCrossed.size - 3)
            } else ""
            postGentleBudgetNotification(
                context = context,
                notificationId = BUDGET_GROUP_NOTIFICATION_ID,
                title = context.getString(R.string.notif_budget_group_title, newlyCrossed.size),
                body = context.getString(R.string.notif_budget_group_body, names, extra)
            )
        } else {
            newlyCrossed.forEach { cue ->
                val title = when (cue.tier) {
                    BudgetLimitTier.SHIFTED -> context.getString(R.string.notif_budget_shifted_title, cue.bucket.name)
                    BudgetLimitTier.NEAR_CAP -> context.getString(R.string.notif_budget_near_title, cue.bucket.name)
                    BudgetLimitTier.APPROACHING -> context.getString(R.string.notif_budget_approaching_title, cue.bucket.name, cue.percent)
                }
                val body = when (cue.tier) {
                    BudgetLimitTier.SHIFTED ->
                        context.getString(R.string.notif_budget_shifted_body, cue.bucket.name, formatCurrency(abs(cue.remainingCents), false))
                    BudgetLimitTier.NEAR_CAP ->
                        context.getString(R.string.notif_budget_near_body, cue.bucket.name, formatCurrency(cue.remainingCents.coerceAtLeast(0L), false))
                    BudgetLimitTier.APPROACHING ->
                        context.getString(R.string.notif_budget_approaching_body, formatCurrency(cue.remainingCents, false), cue.bucket.name)
                }
                val stableId = BUDGET_GROUP_NOTIFICATION_ID + 1 + (cue.bucket.id.hashCode() and 0x3FF)
                postGentleBudgetNotification(
                    context = context,
                    notificationId = stableId,
                    title = title,
                    body = body
                )
            }
        }

        newlyCrossed.forEach { cue ->
            existingSet.add("$monthPrefix|${cue.bucket.id}|${cue.tier.name}")
        }
        prefs.edit { putStringSet(KEY_NOTIFIED_KEYS, existingSet) }
    }

    private fun postGentleBudgetNotification(
        context: Context,
        notificationId: Int,
        title: String,
        body: String
    ) {
        val tapIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val contentPending = PendingIntent.getActivity(
            context,
            notificationId,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(contentPending)
            .build()

        val permissionGranted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        if (!permissionGranted || !NotificationManagerCompat.from(context).areNotificationsEnabled()) return

        try {
            NotificationManagerCompat.from(context).notify(notificationId, notification)
        } catch (_: SecurityException) {}
    }

    private fun scheduleInexact(
        context: Context,
        alarmManager: AlarmManager,
        requestCode: Int,
        triggerAtMillis: Long,
        title: String,
        body: String
    ) {
        val uid = CurrentAccountOwner.currentOwnerId(context) ?: return
        scheduleStoredReminder(context, alarmManager, StoredReminder(requestCode, triggerAtMillis, uid, title, body))
        persistScheduledReminder(context, StoredReminder(requestCode, triggerAtMillis, uid, title, body))
    }

    internal data class StoredReminder(
        val requestCode: Int,
        val triggerAtMillis: Long,
        val ownerUid: String,
        val title: String,
        val body: String
    )

    internal fun restoreScheduledReminders(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val prefs = context.getSharedPreferences(PREFS_SCHEDULED, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULED, null) ?: return
        val now = System.currentTimeMillis()
        val reminders = runCatching {
            val array = JSONArray(raw)
            (0 until array.length()).mapNotNull { index ->
                val row = array.optJSONObject(index) ?: return@mapNotNull null
                StoredReminder(
                    requestCode = row.optInt("requestCode"),
                    triggerAtMillis = row.optLong("triggerAtMillis"),
                    ownerUid = row.optString("ownerUid"),
                    title = row.optString("title"),
                    body = row.optString("body")
                ).takeIf {
                    it.requestCode in REMINDER_REQUEST_CODES && it.triggerAtMillis > now &&
                        it.ownerUid.isNotBlank() && it.title.isNotBlank() && it.body.isNotBlank()
                }
            }
        }.getOrDefault(emptyList())
        reminders.forEach { scheduleStoredReminder(context, alarmManager, it) }
    }

    private fun persistScheduledReminder(context: Context, reminder: StoredReminder) {
        val prefs = context.getSharedPreferences(PREFS_SCHEDULED, Context.MODE_PRIVATE)
        val existing = prefs.getString(KEY_SCHEDULED, null)
            ?.let { raw -> runCatching { JSONArray(raw) }.getOrNull() } ?: JSONArray()
        val next = JSONArray()
        for (index in 0 until existing.length()) {
            val row = existing.optJSONObject(index) ?: continue
            if (row.optInt("requestCode") != reminder.requestCode) next.put(row)
        }
        next.put(JSONObject()
            .put("requestCode", reminder.requestCode)
            .put("triggerAtMillis", reminder.triggerAtMillis)
            .put("ownerUid", reminder.ownerUid)
            .put("title", reminder.title)
            .put("body", reminder.body))
        prefs.edit { putString(KEY_SCHEDULED, next.toString()) }
    }

    private fun scheduleStoredReminder(context: Context, alarmManager: AlarmManager, reminder: StoredReminder) {
        val intent = Intent(context, GentleReminderReceiver::class.java).apply {
            putExtra(GentleReminderReceiver.EXTRA_OWNER, reminder.ownerUid)
            putExtra(GentleReminderReceiver.EXTRA_TITLE, reminder.title)
            putExtra(GentleReminderReceiver.EXTRA_BODY, reminder.body)
            putExtra(GentleReminderReceiver.EXTRA_NOTIFICATION_ID, reminder.requestCode)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            reminder.requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        // Uses inexact AlarmManager.set (no SCHEDULE_EXACT_ALARM permission required)
        alarmManager.set(AlarmManager.RTC_WAKEUP, reminder.triggerAtMillis, pending)
    }
}
