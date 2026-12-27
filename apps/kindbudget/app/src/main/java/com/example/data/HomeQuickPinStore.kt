package com.example.data

import androidx.core.content.edit
import android.content.Context

enum class HomeQuickPin(val label: String, val subtitle: String, val testTagName: String) {
    VOICE("Voice Log", "Speak expenses in 5 sec", "home_voice_dump_tile"),
    SMART_DROP("Smart Drop", "Receipts, screenshots & PDFs", "home_smart_drop_tile"),
    ACCOUNTS("Balances", "Chequing, card & payoff reserve", "home_accounts_tile"),
    PAYDAY_PLAN("Payday Plan", "Map your cash until next pay", "home_fresh_start"),
    BILLS_RADAR("Bills & Trials", "Upcoming due dates & radar", "home_tax_radar_tile"),
    INSTANT_TEXT("Interac / Text", "1-tap paste bank or e-Transfer", "home_instant_text_tile"),
    RECURRING("Auto-Log", "Scheduled paychecks & bills", "home_recurring_tile"),
    AFFORDABILITY("Can I Afford?", "Check before spending", "home_affordability_tile"),
    IMPULSE_PAUSE("Impulse Pause", "Cool down an unplanned buy", "home_impulse_pause_tile"),
    DAILY_CHECK_IN("Daily Check-In", "1-minute calm reset", "home_checkin_tile");

    companion object {
        val defaultPins: List<HomeQuickPin> = listOf(VOICE, SMART_DROP, ACCOUNTS, PAYDAY_PLAN)

        fun fromRaw(raw: String): HomeQuickPin? =
            entries.firstOrNull { it.name.equals(raw.trim(), ignoreCase = true) }
    }
}

/**
 * Local per-user preference store for customizable Home screen quick-pin tiles (4 slots)
 * and the user's preferred default CashAccount for quick spending logs.
 */
class HomeQuickPinStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadPins(userId: String): List<HomeQuickPin> {
        if (userId.isBlank()) return HomeQuickPin.defaultPins
        val raw = prefs.getString(pinsKey(userId), null).orEmpty()
        if (raw.isBlank()) return HomeQuickPin.defaultPins
        val parsed = raw.split(",")
            .mapNotNull { HomeQuickPin.fromRaw(it) }
            .distinct()
            .take(4)
        return if (parsed.size == 4) {
            parsed
        } else {
            (parsed + HomeQuickPin.defaultPins).distinct().take(4)
        }
    }

    fun savePins(userId: String, pins: List<HomeQuickPin>) {
        if (userId.isBlank()) return
        val normalized = (pins.distinct() + HomeQuickPin.defaultPins).distinct().take(4)
        prefs.edit { putString(pinsKey(userId), normalized.joinToString(",") { it.name }) }
    }

    fun loadDefaultAccountId(userId: String): String? {
        if (userId.isBlank()) return null
        return prefs.getString(accountKey(userId), null)?.takeIf { it.isNotBlank() }
    }

    fun saveDefaultAccountId(userId: String, accountId: String?) {
        if (userId.isBlank()) return
        prefs.edit {
            if (accountId.isNullOrBlank()) remove(accountKey(userId))
            else putString(accountKey(userId), accountId)
        }
    }

    private fun pinsKey(userId: String) = "pins_$userId"
    private fun accountKey(userId: String) = "default_acct_$userId"

    companion object {
        private const val PREFS_NAME = "kindbudget_home_quick_pins"
    }
}
