package com.example.data

import org.json.JSONArray
import org.json.JSONObject

internal interface KindBudgetBackupPayload

/** Fixed version, bounded authenticated envelope. No cloud, key, or passphrase is needed by the app server. */
internal object FinanceBackupCodec {
    private val magic = "KINDBUDGET-BACKUP-1".toByteArray(Charsets.US_ASCII)
    const val MAX_FILE_BYTES = 8 * 1024 * 1024
    const val MAX_RECORDS = 5_000

    fun encrypt(payload: FinanceBackup, password: CharArray): ByteArray {
        val plain = toJson(payload).toString().toByteArray(Charsets.UTF_8)
        try {
            return PassphraseBackupCrypto.encrypt(plain, password, magic, MAX_FILE_BYTES)
        } finally {
            plain.fill(0)
        }
    }

    fun decrypt(bytes: ByteArray, password: CharArray): FinanceBackup {
        val plain = PassphraseBackupCrypto.decrypt(bytes, password, magic, MAX_FILE_BYTES)
        return try { fromJson(JSONObject(plain.toString(Charsets.UTF_8))) }
        finally { plain.fill(0) }
    }

    private fun toJson(backup: FinanceBackup): JSONObject {
        backup.validate()
        return JSONObject().put("version", 1).put("owner", backup.owner).put("createdAtMillis", backup.createdAtMillis)
            .put("records", JSONArray().apply {
                backup.records.forEach { record ->
                    put(JSONObject().put("collection", record.collection.name).put("id", record.id)
                        .put("fields", JSONObject().apply { record.fields.forEach { (k, v) -> put(k, v ?: JSONObject.NULL) } }))
                }
            })
    }

    private fun fromJson(json: JSONObject): FinanceBackup {
        require(json.getInt("version") == 1)
        val array = json.getJSONArray("records")
        require(array.length() <= MAX_RECORDS)
        return FinanceBackup(json.getString("owner"), json.getLong("createdAtMillis"), (0 until array.length()).map {
            val row = array.getJSONObject(it)
            val fields = row.getJSONObject("fields")
            BackupRecord(BackupCollection.valueOf(row.getString("collection")), row.getString("id"),
                fields.keys().asSequence().associateWith { key -> fields.get(key).let { value -> if (value == JSONObject.NULL) null else value } })
        }).also { it.validate() }
    }
}

internal enum class BackupCollection(val path: String, val required: Set<String>, val optional: Set<String> = emptySet()) {
    BUDGETS("budgets", setOf("name", "iconKey", "colorKey", "monthlyLimit")),
    CASH_ACCOUNTS("cashAccounts", setOf("name", "accountType", "balance", "creditLimit", "defaultAccount", "lastReconciledAtMillis")),
    RECURRING_RULES("recurringRules", setOf("title", "amount", "entryType", "categoryId", "categoryName", "accountId", "cadence", "nextDueAtMillis", "autoLogEnabled", "active", "lastLoggedPeriodKey"),
        setOf("anchorDayOfMonth")),
    TRANSACTIONS("transactions", setOf("title", "amount", "categoryId", "categoryName", "moodTag", "occurredAtMillis"),
        setOf("note", "entryType", "isPreTaxIncome", "isTaxDeductible", "taxCategory", "accountId", "accountBalanceDeltaCents", "linkedDebtId", "transferToAccountId", "debtBalanceReductionCents")),
    SAVINGS("savingsGoals", setOf("name", "iconKey", "targetAmount", "currentAmount", "highestMilestonePct"),
        setOf("targetDateMillis")),
    DEBTS("debts", setOf("name", "originalBalance", "currentBalance", "aprPercent", "minimumPayment", "dueDayOfMonth", "paidOff"), setOf("statementClosedEpochDay", "statementDueEpochDay")),
    REMINDERS("reminders", setOf("name", "amount", "dueDayOfMonth", "isFreeTrial", "trialEndMillis", "handled"), setOf("lastHandledMonthKey")),
    REGISTERED_ACCOUNTS("registeredFinance", setOf("recordType", "name", "type")),
    REGISTERED_ENTRIES("registeredFinance", setOf("recordType", "type", "accountId", "kind", "amountCents", "date")),
    FORECAST_EVENTS("plannedEvents", setOf("title", "dateDay", "kind", "amountCents", "reviewed", "revision", "editToken"));

    val registered get() = this == REGISTERED_ACCOUNTS || this == REGISTERED_ENTRIES
    val requiredFields get() = if (registered) required else required + setOf("createdAt", "updatedAt")
    val allowedFields get() = requiredFields + optional
}

internal data class BackupRecord(val collection: BackupCollection, val id: String, val fields: Map<String, Any?>) {
    fun validate() {
        require(id.matches(Regex("[a-zA-Z0-9_-]{1,128}")))
        require(fields.keys.containsAll(collection.requiredFields) && collection.allowedFields.containsAll(fields.keys))
        require(fields.values.all { it == null || it is String || it is Boolean || (it is Number && it.toDouble().isFinite()) })
        require(fields.all { (key, value) -> when (key) {
            "createdAt", "updatedAt", "occurredAtMillis", "targetDateMillis", "dueDayOfMonth", "trialEndMillis", "highestMilestonePct", "amountCents", "dateDay", "revision", "lastReconciledAtMillis", "nextDueAtMillis", "anchorDayOfMonth", "debtBalanceReductionCents", "statementClosedEpochDay", "statementDueEpochDay" ->
                value is Number && value.toDouble() == value.toLong().toDouble() && value.toLong() >= 0L
            "accountBalanceDeltaCents" ->
                value is Number && value.toDouble() == value.toLong().toDouble() && kotlin.math.abs(value.toLong()) <= 1_000_000_000L
            "balance" ->
                value is Number && kotlin.math.abs(value.toDouble()) <= 10_000_000.0
            "monthlyLimit", "amount", "targetAmount", "currentAmount", "originalBalance", "currentBalance", "minimumPayment", "aprPercent", "creditLimit" ->
                value is Number && value.toDouble() >= 0.0
            "isPreTaxIncome", "isTaxDeductible", "paidOff", "isFreeTrial", "handled", "reviewed", "defaultAccount", "autoLogEnabled", "active" -> value is Boolean
            else -> (value == null && key in setOf("note", "taxCategory", "accountId")) || (value is String && value.length <= 200)
        } })
        if (collection == BackupCollection.CASH_ACCOUNTS) {
            require(fields["accountType"] in setOf("CHEQUING", "CREDIT_CARD", "SAVINGS", "CASH"))
            require((fields["creditLimit"] as Number).toDouble() <= 10_000_000.0)
            // CREDIT_CARD balances are signed: positive is debt and negative is an issuer credit.
        }
        if (collection == BackupCollection.RECURRING_RULES) {
            require(fields["entryType"] in setOf("EXPENSE", "REFUND", "INCOME"))
            require(fields["cadence"] in setOf("WEEKLY", "BIWEEKLY", "SEMIMONTHLY", "MONTHLY"))
            (fields["amount"] as Number).toDouble().let { amount -> require(amount > 0.0 && amount <= 1_000_000.0) }
            require((fields["nextDueAtMillis"] as Number).toLong() > 0L)
            (fields["anchorDayOfMonth"] as? Number)?.toLong()?.let { require(it in 1L..31L) }
            require((fields["lastLoggedPeriodKey"] as String).length <= 20)
        }
        if (collection == BackupCollection.FORECAST_EVENTS) {
            val title = fields["title"] as String
            require(title.isNotBlank() && title == title.trim() && title.length <= 80 && title.none { it.isISOControl() })
            require((fields["dateDay"] as Number).toLong() in 10_957L..47_846L)
            require(fields["kind"] in setOf("EXPENSE", "INCOME", "TAX_RESERVE", "SAVINGS", "TFSA", "FHSA", "RRSP"))
            require((fields["amountCents"] as Number).toLong() in 1L..1_000_000_000L)
            require((fields["revision"] as Number).toLong() in 1L..1_000_000_000L)
            require((fields["editToken"] as String).matches(Regex("[a-f0-9]{32}")))
        }
        if (collection == BackupCollection.DEBTS) {
            val closed = (fields["statementClosedEpochDay"] as? Number)?.toLong()
            val due = (fields["statementDueEpochDay"] as? Number)?.toLong()
            require((closed == null) == (due == null))
            if (closed != null && due != null) require(closed >= 10957L && due > closed && due <= closed + 90)
        }
        if (collection == BackupCollection.TRANSACTIONS && "debtBalanceReductionCents" in fields) {
            require(!((fields["linkedDebtId"] as? String).isNullOrBlank()))
            com.example.finance.PersonalCashPlan.debtReductionCents(
                com.example.finance.BudgetMoney.positiveCents((fields["amount"] as Number).toDouble()),
                (fields.getValue("debtBalanceReductionCents") as Number).toLong())
        }
        if (collection.registered) {
            require(!id.startsWith("room_"))
            require(fields["type"] in setOf("TFSA", "FHSA", "RRSP"))
            require(fields["recordType"] == if (collection == BackupCollection.REGISTERED_ACCOUNTS) "account" else "entry")
            if (collection == BackupCollection.REGISTERED_ENTRIES) {
                require((fields["accountId"] as String).matches(Regex("[a-zA-Z0-9_-]{1,128}")))
                require((fields["amountCents"] as Number).toLong() in 1L..100_000_000_000L)
                require(fields["kind"] in setOf("CONTRIBUTION", "WITHDRAWAL", "DIRECT_SAME_TYPE_TRANSFER", "RRSP_TO_FHSA_TRANSFER", "NEEDS_REVIEW"))
                java.time.LocalDate.parse(fields["date"] as String)
            }
        }
    }
}

internal data class FinanceBackup(val owner: String, val createdAtMillis: Long, val records: List<BackupRecord>) : KindBudgetBackupPayload {
    fun validate() {
        require(owner.matches(Regex("[a-zA-Z0-9_-]{1,128}")) && createdAtMillis > 0L)
        require(records.size <= FinanceBackupCodec.MAX_RECORDS)
        require(records.map { it.collection.path to it.id }.toSet().size == records.size)
        records.forEach { it.validate() }
    }
}
