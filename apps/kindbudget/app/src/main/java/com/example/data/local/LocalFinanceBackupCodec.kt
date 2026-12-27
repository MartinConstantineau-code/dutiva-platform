package com.example.data.local

import com.example.data.KindBudgetBackupPayload
import com.example.data.PassphraseBackupCrypto
import com.example.finance.MAX_REGISTERED_CENTS
import java.math.BigDecimal
import org.json.JSONArray
import org.json.JSONObject

internal object LocalBackupJson {
    fun canonical(value: Any?): String = when (value) {
        null, JSONObject.NULL -> "null"
        is JSONObject -> {
            val keys = value.keys().asSequence().toList().sorted()
            keys.joinToString(prefix = "{", postfix = "}") { key ->
                JSONObject.quote(key) + ":" + canonical(value.get(key))
            }
        }
        is JSONArray -> (0 until value.length()).joinToString(prefix = "[", postfix = "]") { index ->
            canonical(value.get(index))
        }
        is Boolean -> value.toString()
        is Number -> BigDecimal(value.toString()).stripTrailingZeros().toPlainString()
        else -> JSONObject.quote(value.toString())
    }
}

/** Fail closed unless a live payload is exactly one current collection codec's canonical shape. */
internal object LocalBackupPayloadValidator {
    fun validate(collection: String, documentId: String, owner: String, payloadJson: String) {
        val payload = JSONObject(payloadJson)
        require(payload.optString("id") == documentId) { "Backup payload ID does not match its document ID" }
        val payloadOwner = payload.optString("userId")
        require(payloadOwner.isEmpty() || payloadOwner == owner) { "Backup payload owner does not match the backup owner" }
        val encoded = when (collection) {
            LocalFinanceCollections.PROFILE -> LocalFinanceSerialization.encodeProfile(LocalFinanceSerialization.decodeProfile(payload))
            LocalFinanceCollections.BUDGETS -> LocalFinanceSerialization.encodeBudget(LocalFinanceSerialization.decodeBudget(payload))
            LocalFinanceCollections.TRANSACTIONS -> LocalFinanceSerialization.encodeTransaction(LocalFinanceSerialization.decodeTransaction(payload))
            LocalFinanceCollections.SAVINGS_GOALS -> LocalFinanceSerialization.encodeSavingsGoal(LocalFinanceSerialization.decodeSavingsGoal(payload))
            LocalFinanceCollections.DEBTS -> LocalFinanceSerialization.encodeDebt(LocalFinanceSerialization.decodeDebt(payload))
            LocalFinanceCollections.IMPULSE_ITEMS -> LocalFinanceSerialization.encodeImpulse(LocalFinanceSerialization.decodeImpulse(payload))
            LocalFinanceCollections.REMINDERS -> LocalFinanceSerialization.encodeReminder(LocalFinanceSerialization.decodeReminder(payload))
            LocalFinanceCollections.COACH_MESSAGES -> LocalFinanceSerialization.encodeCoachMessage(LocalFinanceSerialization.decodeCoachMessage(payload))
            LocalFinanceCollections.CASH_ACCOUNTS -> LocalFinanceSerialization.encodeCashAccount(LocalFinanceSerialization.decodeCashAccount(payload))
            LocalFinanceCollections.RECURRING_RULES -> LocalFinanceSerialization.encodeRecurringRule(LocalFinanceSerialization.decodeRecurringRule(payload))
            "paydayPlans" -> LocalFinanceSerialization.decodePaydayPlan(payload).let {
                LocalFinanceSerialization.encodePaydayPlan(it.plan, it.revision, it.editToken)
            }
            "plannedEvents" -> LocalFinanceSerialization.decodeForecastEvent(payload).let {
                LocalFinanceSerialization.encodeForecastEvent(it.event, it.revision, it.editToken)
            }
            "registeredFinance" -> when (payload.optString("recordType")) {
                "account" -> LocalFinanceSerialization.encodeRegisteredAccount(LocalFinanceSerialization.decodeRegisteredAccount(payload))
                "entry" -> LocalFinanceSerialization.encodeRegisteredEntry(LocalFinanceSerialization.decodeRegisteredEntry(payload))
                "room" -> LocalFinanceSerialization.encodeRegisteredRoom(LocalFinanceSerialization.decodeRegisteredRoom(payload))
                else -> throw IllegalArgumentException("Unknown registered finance backup record")
            }
            else -> throw IllegalArgumentException("Unsupported local backup collection")
        }
        if (LocalBackupJson.canonical(encoded) != LocalBackupJson.canonical(payload)) {
            val differing = (encoded.keys().asSequence().toList() + payload.keys().asSequence().toList()).toSet().sorted()
                .filter { key ->
                    val expected = if (encoded.has(key)) encoded.get(key) else null
                    val actual = if (payload.has(key)) payload.get(key) else null
                    LocalBackupJson.canonical(expected) != LocalBackupJson.canonical(actual)
                }
            throw IllegalArgumentException(
                "Backup payload is not the canonical shape produced by its collection codec: ${differing.joinToString(",")}"
            )
        }
        validateFinancialBounds(collection, payload)
    }

    private fun validateFinancialBounds(collection: String, payload: JSONObject) {
        fun nonnegativeCents(key: String, maximumCents: Long = 1_000_000_000L) {
            require(payload.optLong(key) in 0..maximumCents) { "Backup financial value is outside supported bounds" }
        }
        fun nonnegativeBasisPoints(key: String, maximumBasisPoints: Long) {
            require(payload.optLong(key) in 0..maximumBasisPoints) { "Backup financial percentage is outside supported bounds" }
        }
        when (collection) {
            LocalFinanceCollections.PROFILE -> {
                nonnegativeCents("monthlyIncomeCents")
                nonnegativeCents("incomeBaselineMonthlyCents")
                nonnegativeCents("totalImpulseSavedCents")
                nonnegativeBasisPoints("taxSetAsideBasisPoints", 6_000L)
            }
            LocalFinanceCollections.BUDGETS -> nonnegativeCents("monthlyLimitCents")
            LocalFinanceCollections.TRANSACTIONS -> {
                nonnegativeCents("amountCents")
                require(kotlin.math.abs(payload.optLong("accountBalanceDeltaCents")) <= 1_000_000_000L) { "Backup account delta is outside supported bounds" }
                require(payload.optLong("debtBalanceReductionCents") in 0..1_000_000_000L) { "Backup debt reduction is outside supported bounds" }
            }
            LocalFinanceCollections.SAVINGS_GOALS -> {
                nonnegativeCents("targetAmountCents")
                nonnegativeCents("currentAmountCents")
            }
            LocalFinanceCollections.DEBTS -> {
                nonnegativeCents("originalBalanceCents")
                nonnegativeCents("currentBalanceCents")
                nonnegativeCents("minimumPaymentCents")
                nonnegativeBasisPoints("aprBasisPoints", 10_000L)
            }
            LocalFinanceCollections.IMPULSE_ITEMS -> nonnegativeCents("estimatedPriceCents")
            LocalFinanceCollections.REMINDERS -> nonnegativeCents("amountCents")
            LocalFinanceCollections.COACH_MESSAGES -> {
                if (!payload.isNull("actionAmountCents")) nonnegativeCents("actionAmountCents")
            }
            LocalFinanceCollections.CASH_ACCOUNTS -> {
                require(kotlin.math.abs(payload.optLong("balanceCents")) <= 1_000_000_000L) { "Backup account balance is outside supported bounds" }
                nonnegativeCents("creditLimitCents")
            }
            LocalFinanceCollections.RECURRING_RULES -> nonnegativeCents("amountCents")
            "registeredFinance" -> when (payload.optString("recordType")) {
                "entry" -> {
                    val entry = LocalFinanceSerialization.decodeRegisteredEntry(payload)
                    require(entry.amountCents in 0..MAX_REGISTERED_CENTS) { "Backup registered amount is outside supported bounds" }
                    require(entry.kind.validFor(entry.type)) { "Backup registered entry kind does not match its account type" }
                }
                "room" -> {
                    val room = LocalFinanceSerialization.decodeRegisteredRoom(payload)
                    require(room.amountCents in 0..MAX_REGISTERED_CENTS) { "Backup registered room is outside supported bounds" }
                    require(room.asOf.year in 2000..2100) { "Backup registered room date is outside supported bounds" }
                }
            }
        }
    }
}

internal data class LocalBackupDocument(
    val collection: String,
    val documentId: String,
    val payloadJson: String,
    val createdAtMillis: Long,
    val updatedAtMillis: Long,
    val revision: Long,
    val deleted: Boolean,
) {
    fun validate() {
        require(collection.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{1,63}"))) { "Invalid backup collection" }
        require(documentId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid backup document id" }
        require(payloadJson.toByteArray(Charsets.UTF_8).size <= LocalFinanceStore.MAX_DOCUMENT_BYTES) { "Backup document is too large" }
        require(createdAtMillis >= 1L && createdAtMillis <= updatedAtMillis) { "Invalid backup document timestamps" }
        require(revision in 1..1_000_000_000L) { "Invalid backup document revision" }
        val payload = JSONObject(payloadJson)
        if (!deleted) {
            require(payload.optInt("payloadVersion") >= 1) { "Unsupported backup payload version" }
            // Owner is validated again by LocalFinanceBackup.validate, which has the backup-level value.
        }
    }
}

internal data class LocalFinanceBackup(
    val owner: String,
    val createdAtMillis: Long,
    val documents: List<LocalBackupDocument>,
) : KindBudgetBackupPayload {
    fun validate() {
        require(owner.matches(Regex("[a-zA-Z0-9_-]{3,128}")) && createdAtMillis > 0L)
        require(documents.size <= LocalFinanceBackupCodec.MAX_DOCUMENTS)
        require(documents.map { it.collection to it.documentId }.toSet().size == documents.size)
        documents.forEach {
            it.validate()
            if (!it.deleted) LocalBackupPayloadValidator.validate(it.collection, it.documentId, owner, it.payloadJson)
        }
    }
}

/** Full-fidelity encrypted snapshot of KindBudget's owner-scoped local document store. */
internal object LocalFinanceBackupCodec {
    private val magic = "KINDBUDGET-LOCAL-BACKUP-1".toByteArray(Charsets.US_ASCII)
    const val MAX_FILE_BYTES = 16 * 1024 * 1024
    const val MAX_DOCUMENTS = 5_000

    fun encrypt(payload: LocalFinanceBackup, password: CharArray): ByteArray {
        val plain = toJson(payload).toString().toByteArray(Charsets.UTF_8)
        try {
            return PassphraseBackupCrypto.encrypt(plain, password, magic, MAX_FILE_BYTES)
        } finally {
            plain.fill(0)
        }
    }

    fun decrypt(bytes: ByteArray, password: CharArray): LocalFinanceBackup {
        val plain = PassphraseBackupCrypto.decrypt(bytes, password, magic, MAX_FILE_BYTES)
        return try { fromJson(JSONObject(plain.toString(Charsets.UTF_8))) }
        finally { plain.fill(0) }
    }

    fun isLocalBackup(bytes: ByteArray): Boolean =
        bytes.size >= magic.size && bytes.copyOfRange(0, magic.size).contentEquals(magic)

    private fun toJson(backup: LocalFinanceBackup): JSONObject {
        backup.validate()
        return JSONObject()
            .put("version", 1)
            .put("format", "kindbudget-local-documents")
            .put("owner", backup.owner)
            .put("createdAtMillis", backup.createdAtMillis)
            .put("coverage", JSONObject()
                .put("local_documents", "included_including_tombstones")
                .put("local_mutations", "derived_on_restore")
                .put("external_attachments", "excluded_not_in_local_database"))
            .put("documents", JSONArray().apply {
                backup.documents.forEach { document ->
                    put(JSONObject()
                        .put("collection", document.collection)
                        .put("id", document.documentId)
                        .put("payload", JSONObject(document.payloadJson))
                        .put("createdAtMillis", document.createdAtMillis)
                        .put("updatedAtMillis", document.updatedAtMillis)
                        .put("revision", document.revision)
                        .put("deleted", document.deleted))
                }
            })
    }

    private fun fromJson(json: JSONObject): LocalFinanceBackup {
        require(json.getInt("version") == 1)
        require(json.getString("format") == "kindbudget-local-documents")
        val coverage = json.getJSONObject("coverage")
        require(coverage.getString("local_documents") == "included_including_tombstones")
        require(coverage.getString("local_mutations") == "derived_on_restore")
        require(coverage.getString("external_attachments") == "excluded_not_in_local_database")
        val array = json.getJSONArray("documents")
        require(array.length() <= MAX_DOCUMENTS)
        return LocalFinanceBackup(json.getString("owner"), json.getLong("createdAtMillis"), (0 until array.length()).map {
            val row = array.getJSONObject(it)
            val collection = row.getString("collection")
            val payloadJson = row.getJSONObject("payload").toString()
            val deleted = row.getBoolean("deleted")
            LocalBackupDocument(
                collection = collection,
                documentId = row.getString("id"),
                payloadJson = if (deleted) payloadJson else LocalFinanceSerialization.canonicalPayloadJson(collection, payloadJson),
                createdAtMillis = row.getLong("createdAtMillis"),
                updatedAtMillis = row.getLong("updatedAtMillis"),
                revision = row.getLong("revision"),
                deleted = deleted,
            )
        }).also { it.validate() }
    }
}
