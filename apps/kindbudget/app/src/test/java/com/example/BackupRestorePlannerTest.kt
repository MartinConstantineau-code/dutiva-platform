package com.example

import com.example.data.*
import org.junit.Assert.*
import org.junit.Test

class BackupRestorePlannerTest {
    private val cash = BackupRecord(BackupCollection.CASH_ACCOUNTS, "cash", emptyMap())
    private val card = BackupRecord(BackupCollection.CASH_ACCOUNTS, "card", emptyMap())
    private val debt = BackupRecord(BackupCollection.DEBTS, "debt", emptyMap())
    private val payment = BackupRecord(BackupCollection.TRANSACTIONS, "pay", mapOf("accountId" to "cash",
        "linkedDebtId" to "debt","accountBalanceDeltaCents" to -5000L))
    private val cardPayment = BackupRecord(BackupCollection.TRANSACTIONS, "cardpay", mapOf("accountId" to "cash",
        "transferToAccountId" to "card","accountBalanceDeltaCents" to -1000L))
    private val recurring = BackupRecord(BackupCollection.RECURRING_RULES,"salary",mapOf("accountId" to "cash"))
    private val independent = BackupRecord(BackupCollection.BUDGETS,"food",emptyMap())

    @Test fun linkedAccountAndDebtRestoreAsOneConnectedComponent() {
        val all = listOf(cash,card,debt,payment,cardPayment,recurring,independent)
        val groups = BackupRestorePlanner.components(all)
        assertEquals(setOf(6,1),groups.map { it.size }.toSet())
        val main = groups.single { it.size == 6 }
        assertTrue(main.containsAll(listOf(cash,card,debt,payment,cardPayment,recurring)))
        assertEquals(groups,BackupRestorePlanner.missingComponents(groups,emptySet()))
        assertEquals(listOf(listOf(independent)),BackupRestorePlanner.missingComponents(groups,main.map(BackupRestorePlanner::key).toSet()))
    }

    @Test fun mixedOrOrphanedSnapshotCannotBeRestoredByGuessing() {
        val groups = BackupRestorePlanner.components(listOf(cash,debt,payment))
        assertTrue(runCatching { BackupRestorePlanner.missingComponents(groups,setOf(BackupRestorePlanner.key(cash))) }.isFailure)
        assertTrue(runCatching { BackupRestorePlanner.components(listOf(cash,payment)) }.isFailure)
    }

    @Test fun oversizeConnectedGroupCannotBeSplitIntoPartialBalanceWrites() {
        val rows = listOf(cash) + (1..400).map { BackupRecord(BackupCollection.TRANSACTIONS,"p$it",mapOf("accountId" to "cash")) }
        val groups = BackupRestorePlanner.components(rows)
        assertEquals(401, groups.single().size)
        assertTrue(runCatching { BackupRestorePlanner.missingComponents(groups,emptySet()) }.isFailure)
    }

    @Test fun signedCreditCardIssuerCreditIsValidBackupData() {
        BackupRecord(BackupCollection.CASH_ACCOUNTS, "visa", mapOf(
            "name" to "Visa", "accountType" to "CREDIT_CARD", "balanceCents" to -3_000L,
            "creditLimitCents" to 100_000L, "defaultAccount" to false, "lastReconciledAtMillis" to 1L,
            "createdAt" to 1L, "updatedAt" to 1L
        )).validate()
    }
}
