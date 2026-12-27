package com.example

import com.example.data.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class FinanceBackupCodecTest {
    private val password = "test-only long passphrase".toCharArray()
    private val input = FinanceBackup("owner-1", 1_700_000_000_000L, listOf(
        BackupRecord(BackupCollection.REGISTERED_ACCOUNTS, "a", mapOf("recordType" to "account", "name" to "TFSA private", "type" to "TFSA")),
        BackupRecord(BackupCollection.REGISTERED_ENTRIES, "b", mapOf("recordType" to "entry", "accountId" to "a", "type" to "TFSA",
            "kind" to "CONTRIBUTION", "amountCents" to 250L, "date" to "2026-01-01")),
        BackupRecord(BackupCollection.FORECAST_EVENTS, "planned", mapOf(
            "title" to "Rent", "dateDay" to 20_807L, "kind" to "EXPENSE", "amountCents" to 120_000L,
            "reviewed" to false, "revision" to 3L, "editToken" to "a".repeat(32),
            "createdAt" to 1_700_000_000_000L, "updatedAt" to 1_700_000_001_000L))
    ))

    @Test fun encryptedRoundTripAndTamperResistance() {
        val encrypted = FinanceBackupCodec.encrypt(input, password)
        assertFalse(encrypted.toString(Charsets.UTF_8).contains("TFSA private"))
        val regenerated = FinanceBackupCodec.encrypt(input, password)
        assertFalse(encrypted.contentEquals(regenerated))
        val decoded = FinanceBackupCodec.decrypt(encrypted, password)
        assertEquals(input.owner, decoded.owner)
        assertEquals("TFSA private", decoded.records.first().fields["name"])
        assertEquals(250L, (decoded.records[1].fields["amountCents"] as Number).toLong())
        assertEquals("Rent", decoded.records.last().fields["title"])
        assertEquals(20_807L, (decoded.records.last().fields["dateDay"] as Number).toLong())
        assertTrue(runCatching { FinanceBackupCodec.decrypt(encrypted, "different long passphrase".toCharArray()) }.isFailure)
        encrypted[encrypted.lastIndex] = (encrypted.last().toInt() xor 1).toByte()
        assertTrue(runCatching { FinanceBackupCodec.decrypt(encrypted, password) }.isFailure)
    }

    @Test fun forecastRestorePayloadRestartsRevisionAndAddsOwner() {
        val payload = backupRestorePayload(input.records.last(), "owner-1")
        assertEquals(1L, payload["revision"])
        assertEquals("owner-1", payload["userId"])
        assertEquals(20_807L, payload["dateDay"])
        assertEquals("a".repeat(32), payload["editToken"])
        assertTrue(payload["createdAt"] is com.google.firebase.Timestamp)
    }


    @Test fun cashAccountsRecurringRulesAndLinkedTransactionsRoundTrip() {
        val rows = listOf(
            BackupRecord(BackupCollection.CASH_ACCOUNTS, "cash", mapOf(
                "name" to "Main Chequing", "accountType" to "CHEQUING", "balanceCents" to 12_550L,
                "creditLimitCents" to 0L, "defaultAccount" to true, "lastReconciledAtMillis" to 12L,
                "createdAt" to 1L, "updatedAt" to 2L)),
            BackupRecord(BackupCollection.RECURRING_RULES, "rule", mapOf(
                "title" to "Rent", "amountCents" to 120_000L, "entryType" to "EXPENSE",
                "categoryId" to "housing", "categoryName" to "Housing", "accountId" to "cash",
                "cadence" to "MONTHLY", "nextDueAtMillis" to 99L, "autoLogEnabled" to true,
                "active" to true, "lastLoggedPeriodKey" to "", "createdAt" to 1L, "updatedAt" to 2L)),
            BackupRecord(BackupCollection.TRANSACTIONS, "tx", mapOf(
                "title" to "Rent", "amountCents" to 120_000L, "categoryId" to "housing",
                "categoryName" to "Housing", "moodTag" to "ESSENTIAL", "occurredAtMillis" to 88L,
                "accountId" to "cash", "accountBalanceDeltaCents" to -120000L,
                "createdAt" to 1L, "updatedAt" to 2L))
        )
        rows.forEach { it.validate() }
        val decoded = FinanceBackupCodec.decrypt(
            FinanceBackupCodec.encrypt(FinanceBackup("owner-1", 2L, rows), password), password
        )
        assertEquals(-120000L, (decoded.records[2].fields["accountBalanceDeltaCents"] as Number).toLong())
        assertEquals("MONTHLY", decoded.records[1].fields["cadence"])
    }


    @Test fun legacyDecimalBackupFieldsMigrateOnceToExactCents() {
        val records = org.json.JSONArray()
        fun row(collection: String, id: String, fields: JSONObject) {
            records.put(JSONObject().put("collection", collection).put("id", id).put("fields", fields))
        }
        row("BUDGETS", "budget", JSONObject(mapOf(
            "name" to "Groceries", "iconKey" to "groceries", "colorKey" to "sage",
            "monthlyLimit" to 425.75, "createdAt" to 1L, "updatedAt" to 2L)))
        row("CASH_ACCOUNTS", "cash", JSONObject(mapOf(
            "name" to "Card", "accountType" to "CREDIT_CARD", "balance" to -20.25,
            "creditLimit" to 1500.0, "defaultAccount" to false, "lastReconciledAtMillis" to 12L,
            "createdAt" to 1L, "updatedAt" to 2L)))
        row("TRANSACTIONS", "tx", JSONObject(mapOf(
            "title" to "Coffee", "amount" to 6.5, "categoryId" to "dining", "categoryName" to "Dining",
            "moodTag" to "TREAT", "occurredAtMillis" to 88L, "createdAt" to 1L, "updatedAt" to 2L)))
        row("SAVINGS", "goal", JSONObject(mapOf(
            "name" to "Emergency", "iconKey" to "shield", "targetAmount" to 123.45,
            "currentAmount" to 25.67, "highestMilestonePct" to 20L, "createdAt" to 1L, "updatedAt" to 2L)))
        row("DEBTS", "debt", JSONObject(mapOf(
            "name" to "Visa", "originalBalance" to 1234.56, "currentBalance" to 1188.89,
            "aprPercent" to 19.99, "minimumPayment" to 45.67, "dueDayOfMonth" to 12L,
            "paidOff" to false, "createdAt" to 1L, "updatedAt" to 2L)))
        row("REMINDERS", "bill", JSONObject(mapOf(
            "name" to "Phone", "amount" to 87.65, "dueDayOfMonth" to 14L, "isFreeTrial" to false,
            "trialEndMillis" to 0L, "handled" to false, "createdAt" to 1L, "updatedAt" to 2L)))
        row("RECURRING_RULES", "rule", JSONObject(mapOf(
            "title" to "Rent", "amount" to 1200.0, "entryType" to "EXPENSE", "categoryId" to "housing",
            "categoryName" to "Housing", "accountId" to "cash", "cadence" to "MONTHLY",
            "nextDueAtMillis" to 99L, "autoLogEnabled" to true, "active" to true,
            "lastLoggedPeriodKey" to "", "createdAt" to 1L, "updatedAt" to 2L)))

        val legacyJson = JSONObject()
            .put("version", 1)
            .put("owner", "owner-1")
            .put("createdAtMillis", 3L)
            .put("records", records)
        val encrypted = PassphraseBackupCrypto.encrypt(
            legacyJson.toString().toByteArray(Charsets.UTF_8),
            password,
            "KINDBUDGET-BACKUP-1".toByteArray(Charsets.US_ASCII),
            FinanceBackupCodec.MAX_FILE_BYTES
        )

        val decoded = FinanceBackupCodec.decrypt(encrypted, password)
        fun field(index: Int, key: String) = (decoded.records[index].fields[key] as Number).toLong()
        assertEquals(42_575L, field(0, "monthlyLimitCents"))
        assertEquals(-2_025L, field(1, "balanceCents"))
        assertEquals(150_000L, field(1, "creditLimitCents"))
        assertEquals(650L, field(2, "amountCents"))
        assertEquals(12_345L, field(3, "targetAmountCents"))
        assertEquals(2_567L, field(3, "currentAmountCents"))
        assertEquals(118_889L, field(4, "currentBalanceCents"))
        assertEquals(1_999L, field(4, "aprBasisPoints"))
        assertEquals(4_567L, field(4, "minimumPaymentCents"))
        assertEquals(8_765L, field(5, "amountCents"))
        assertEquals(120_000L, field(6, "amountCents"))
        assertTrue(decoded.records.all { row -> row.fields.keys.none { it in setOf("monthlyLimit", "balance", "creditLimit", "amount", "targetAmount", "currentAmount", "originalBalance", "currentBalance", "aprPercent", "minimumPayment") } })
    }

    @Test fun legacyFractionalOrConflictingBackupMoneyFailsClosed() {
        fun encryptedTransaction(amountValue: Any, exactValue: Any? = null): ByteArray {
            val fields = JSONObject(mapOf(
                "title" to "Coffee", "amount" to amountValue, "categoryId" to "dining", "categoryName" to "Dining",
                "moodTag" to "TREAT", "occurredAtMillis" to 88L, "createdAt" to 1L, "updatedAt" to 2L))
            if (exactValue != null) fields.put("amountCents", exactValue)
            val legacyJson = JSONObject().put("version", 1).put("owner", "owner-1").put("createdAtMillis", 3L)
                .put("records", org.json.JSONArray().put(JSONObject().put("collection", "TRANSACTIONS").put("id", "tx").put("fields", fields)))
            return PassphraseBackupCrypto.encrypt(
                legacyJson.toString().toByteArray(Charsets.UTF_8), password,
                "KINDBUDGET-BACKUP-1".toByteArray(Charsets.US_ASCII), FinanceBackupCodec.MAX_FILE_BYTES)
        }

        assertTrue(runCatching { FinanceBackupCodec.decrypt(encryptedTransaction(10.005), password) }.isFailure)
        assertTrue(runCatching { FinanceBackupCodec.decrypt(encryptedTransaction(10.0, 999L), password) }.isFailure)
    }

    @Test fun invalidIdsUnknownFieldsAndDuplicatePathsAreRejected() {
        val row = input.records.first()
        assertTrue(runCatching { row.copy(id = "../wrong").validate() }.isFailure)
        assertTrue(runCatching { row.copy(fields = row.fields + ("bankPassword" to "no")).validate() }.isFailure)
        assertTrue(runCatching { input.copy(records = listOf(row, row)).validate() }.isFailure)
        val forecast = input.records.last()
        assertTrue(runCatching { forecast.copy(fields = forecast.fields + ("revision" to 0L)).validate() }.isFailure)
        assertTrue(runCatching { forecast.copy(fields = forecast.fields + ("kind" to "TRANSFER")).validate() }.isFailure)
        assertTrue(runCatching { forecast.copy(fields = forecast.fields + ("editToken" to "bad")).validate() }.isFailure)
        assertTrue(runCatching { forecast.copy(fields = forecast.fields + ("userId" to "owner-1")).validate() }.isFailure)
    }
}
