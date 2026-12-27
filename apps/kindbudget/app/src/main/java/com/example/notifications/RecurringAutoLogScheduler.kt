package com.example.notifications

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.content.edit
import com.example.data.RecurringRule
import com.example.data.local.CurrentAccountOwner

/** Persists and restores the next inexact wake-up used for due recurring auto-log rules. */
object RecurringAutoLogScheduler {
    const val ACTION_PROCESS_DUE = "com.example.kindbudget.action.PROCESS_RECURRING_AUTO_LOG"
    const val EXTRA_OWNER = "extra_recurring_owner"
    private const val REQUEST_CODE = 4501
    private const val PREFS = "kindbudget_recurring_auto_log"
    private const val KEY_OWNER = "owner"
    private const val KEY_TRIGGER = "triggerAtMillis"
    private const val OVERDUE_RETRY_DELAY_MILLIS = 30L * 60L * 1000L

    fun sync(context: Context, rules: List<RecurringRule>) {
        val uid = currentUid(context) ?: run {
            cancel(context)
            return
        }
        val now = System.currentTimeMillis()
        val nextDue = rules
            .filter { it.active && it.autoLogEnabled && it.amountCents > 0L && it.nextDueAtMillis > 0L }
            .minOfOrNull { it.nextDueAtMillis }
        if (nextDue == null) {
            cancel(context)
            return
        }
        // Overdue schedules retry periodically; future schedules wake near their local noon due time.
        val trigger = if (nextDue <= now) now + OVERDUE_RETRY_DELAY_MILLIS else nextDue
        schedule(context, uid, trigger)
    }

    fun restoreAfterReboot(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val owner = prefs.getString(KEY_OWNER, null) ?: return
        val trigger = prefs.getLong(KEY_TRIGGER, 0L)
        if (trigger <= 0L) return
        schedule(context, owner, maxOf(trigger, System.currentTimeMillis() + 60_000L), persist = false)
    }

    fun cancel(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val pending = pendingIntent(context, "", PendingIntent.FLAG_NO_CREATE)
        if (pending != null && alarmManager != null) {
            alarmManager.cancel(pending)
            pending.cancel()
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit { clear() }
    }

    private fun schedule(context: Context, owner: String, triggerAtMillis: Long, persist: Boolean = true) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pending = pendingIntent(context, owner, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pending)
        if (persist) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit {
                putString(KEY_OWNER, owner)
                putLong(KEY_TRIGGER, triggerAtMillis)
            }
        }
    }

    private fun pendingIntent(context: Context, owner: String, flags: Int): PendingIntent? {
        val intent = Intent(context, RecurringAutoLogReceiver::class.java).apply {
            action = ACTION_PROCESS_DUE
            putExtra(EXTRA_OWNER, owner)
        }
        return PendingIntent.getBroadcast(
            context,
            REQUEST_CODE,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun currentUid(context: Context): String? = CurrentAccountOwner.currentOwnerId(context)
}
