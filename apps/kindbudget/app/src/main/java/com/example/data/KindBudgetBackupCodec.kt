package com.example.data

import com.example.data.local.LocalFinanceBackup
import com.example.data.local.LocalFinanceBackupCodec

/** Selects the versioned KindBudget backup envelope without trusting the file name. */
internal object KindBudgetBackupCodec {
    const val MAX_FILE_BYTES = 16 * 1024 * 1024

    fun encrypt(payload: KindBudgetBackupPayload, password: CharArray): ByteArray = when (payload) {
        is FinanceBackup -> FinanceBackupCodec.encrypt(payload, password)
        is LocalFinanceBackup -> LocalFinanceBackupCodec.encrypt(payload, password)
        else -> throw IllegalArgumentException("Unsupported backup payload.")
    }

    fun decrypt(bytes: ByteArray, password: CharArray): KindBudgetBackupPayload =
        if (LocalFinanceBackupCodec.isLocalBackup(bytes)) {
            LocalFinanceBackupCodec.decrypt(bytes, password)
        } else {
            FinanceBackupCodec.decrypt(bytes, password)
        }
}
