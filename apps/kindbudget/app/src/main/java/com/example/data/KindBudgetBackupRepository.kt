package com.example.data

/** Account-mode-neutral backup repository contract used by the backup screen. */
internal interface KindBudgetBackupRepository {
    suspend fun collect(): KindBudgetBackupPayload
    suspend fun preview(backup: KindBudgetBackupPayload): BackupPreview
    suspend fun restore(backup: KindBudgetBackupPayload): Int
}
