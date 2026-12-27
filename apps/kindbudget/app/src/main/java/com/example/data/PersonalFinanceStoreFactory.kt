package com.example.data

import android.content.Context
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalForecastEventRepository
import com.example.data.local.LocalPaydayPlanRepository
import com.example.data.local.LocalRegisteredFinanceRepository

/** Chooses the owner-appropriate backend for personal-finance planning modules. */
object PersonalFinanceStoreFactory {
    fun isLocalOwner(userId: String): Boolean = userId.matches(Regex("local_[a-f0-9]{32}"))

    fun payday(context: Context, userId: String): PaydayPlanStore =
        if (isLocalOwner(userId)) {
            LocalPaydayPlanRepository(LocalFinanceStore.get(context), userId)
        } else {
            PaydayPlanRepository(context, userId)
        }

    fun forecast(context: Context, userId: String): ForecastEventStore =
        if (isLocalOwner(userId)) {
            LocalForecastEventRepository(LocalFinanceStore.get(context), userId)
        } else {
            ForecastEventRepository(context, userId)
        }

    fun registered(context: Context, userId: String): RegisteredFinanceStore =
        if (isLocalOwner(userId)) {
            LocalRegisteredFinanceRepository(LocalFinanceStore.get(context), userId)
        } else {
            RegisteredFinanceRepository(context, userId)
        }
}
