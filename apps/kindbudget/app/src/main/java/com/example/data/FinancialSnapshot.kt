package com.example.data

enum class FinancialSyncStatus { CONFIRMED, CACHED, PENDING }

data class FinancialSnapshot<T>(val value: T, val fromCache: Boolean, val pendingWrites: Boolean) {
    companion object {
        fun status(vararg snapshots: FinancialSnapshot<*>): FinancialSyncStatus = when {
            snapshots.any { it.pendingWrites } -> FinancialSyncStatus.PENDING
            snapshots.any { it.fromCache } -> FinancialSyncStatus.CACHED
            else -> FinancialSyncStatus.CONFIRMED
        }
    }
}
