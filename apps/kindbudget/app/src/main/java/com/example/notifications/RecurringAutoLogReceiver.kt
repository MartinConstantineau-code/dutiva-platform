package com.example.notifications

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.example.R
import com.example.data.KindBudgetCoreRepository
import com.example.data.KindBudgetRepository
import com.example.data.MoodTag
import com.example.data.RecurringRuleRepository
import com.example.data.local.CurrentAccountOwner
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalKindBudgetRepository
import com.example.data.local.LocalRecurringRuleRepository
import com.example.data.advanceNextDueMillis
import com.example.data.findDueAutoLogRules
import com.example.data.recurrenceAnchorDay
import com.example.data.recurringCadenceShortLabel
import com.example.data.recurringPeriodKey
import com.google.firebase.firestore.FirebaseFirestore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Processes due recurring schedules even when the main UI was not open at the due time. */
class RecurringAutoLogReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                GentleReminderManager.restoreScheduledReminders(context)
                RecurringAutoLogScheduler.restoreAfterReboot(context)
                return
            }
            RecurringAutoLogScheduler.ACTION_PROCESS_DUE -> Unit
            else -> return
        }

        val expectedOwner = intent.getStringExtra(RecurringAutoLogScheduler.EXTRA_OWNER) ?: return
        val pendingResult = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            try {
                val uid = waitForAccountOwner(context.applicationContext)
                if (uid == null) {
                    RecurringAutoLogScheduler.restoreAfterReboot(context.applicationContext)
                    return@launch
                }
                if (uid != expectedOwner) return@launch
                val localMode = uid.matches(Regex("local_[a-f0-9]{32}"))
                val db = if (localMode) null else FirebaseFirestore.getInstance(context.applicationContext.getString(R.string.firestore_database_id))
                val rulesRepository = if (localMode) {
                    LocalRecurringRuleRepository(LocalFinanceStore.get(context.applicationContext), uid)
                } else {
                    RecurringRuleRepository(checkNotNull(db))
                }
                val repository: KindBudgetCoreRepository = if (localMode) {
                    LocalKindBudgetRepository(context.applicationContext)
                } else {
                    KindBudgetRepository(checkNotNull(db))
                }
                val rules = withTimeoutOrNull(15_000L) { rulesRepository.getRulesOnce(uid) }
                    ?: throw IllegalStateException("Schedule sync not confirmed.")
                for (rule in findDueAutoLogRules(rules)) {
                    try {
                        repository.addTransaction(
                            userId = uid,
                            title = rule.title,
                            amountCents = rule.amountCents,
                            categoryId = rule.categoryId.ifBlank { "general" },
                            categoryName = rule.categoryName.ifBlank { "General" },
                            moodTag = MoodTag.ESSENTIAL,
                            note = context.applicationContext.getString(
                                R.string.notif_recurring_auto_note,
                                rule.parsedCadence().let { recurringCadenceShortLabel(context.applicationContext, it) }
                            ),
                            occurredAtMillis = rule.nextDueAtMillis,
                            entryType = rule.parsedEntryType(),
                            accountId = rule.accountId.takeIf { it.isNotBlank() },
                            recurringRuleId = rule.id,
                            recurringPeriodKey = recurringPeriodKey(rule.nextDueAtMillis),
                            recurringNextDueAtMillis = advanceNextDueMillis(
                                rule.nextDueAtMillis,
                                rule.parsedCadence(),
                                recurrenceAnchorDay(rule)
                            ),
                            recurringExpectedDueAtMillis = rule.nextDueAtMillis
                        )
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        Log.w(TAG, "Background recurring auto-log deferred for ${rule.id}", e)
                    }
                }
                val latest = withTimeoutOrNull(15_000L) { rulesRepository.getRulesOnce(uid) } ?: rules
                RecurringAutoLogScheduler.sync(context.applicationContext, latest)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "Background recurring auto-log pass failed", e)
                RecurringAutoLogScheduler.restoreAfterReboot(context.applicationContext)
            } finally {
                pendingResult.finish()
            }
        }
    }

    private suspend fun waitForAccountOwner(context: Context): String? {
        repeat(10) {
            val uid = CurrentAccountOwner.currentOwnerId(context)
            if (!uid.isNullOrBlank()) return uid
            delay(300L)
        }
        return null
    }

    private companion object {
        const val TAG = "RecurringAutoLog"
    }
}
