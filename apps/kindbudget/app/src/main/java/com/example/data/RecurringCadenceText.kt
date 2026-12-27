package com.example.data

import android.content.Context
import com.example.R

fun recurringCadenceShortLabel(context: Context, cadence: RecurringCadence): String = context.getString(
    when (cadence) {
        RecurringCadence.WEEKLY -> R.string.ui_acct_cadence_short_weekly
        RecurringCadence.BIWEEKLY -> R.string.ui_acct_cadence_short_biweekly
        RecurringCadence.SEMIMONTHLY -> R.string.ui_acct_cadence_short_semimonthly
        RecurringCadence.MONTHLY -> R.string.ui_acct_cadence_short_monthly
    }
)
