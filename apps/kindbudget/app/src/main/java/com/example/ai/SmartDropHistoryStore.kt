package com.example.ai

import androidx.core.content.edit
import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

data class SmartDropDeltaRecord(
    val id: String,
    val amountCents: Long,
    val linkedTransactionId: String? = null
)

data class SmartDropBatchRecord(
    val id: String = UUID.randomUUID().toString(),
    val appliedAtMillis: Long = System.currentTimeMillis(),
    val sourceSummary: String,
    val breakdownLine: String,
    val totalItems: Int,
    val createdTransactionIds: List<String> = emptyList(),
    val createdReminderIds: List<String> = emptyList(),
    val createdBucketIds: List<String> = emptyList(),
    val createdSavingsGoalIds: List<String> = emptyList(),
    val createdDebtIds: List<String> = emptyList(),
    val savingsDepositDeltas: List<SmartDropDeltaRecord> = emptyList(),
    val debtPaymentDeltas: List<SmartDropDeltaRecord> = emptyList(),
    val previousMonthlyIncomeCents: Long? = null,
    val atomicReceipt: Boolean = false
)

/**
 * Lightweight local history store for Smart Drop imports so the user can
 * view recent drops and 1-tap Undo an entire batch cleanly.
 */
class SmartDropHistoryStore(context: Context) {

    private val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadForUser(userId: String): List<SmartDropBatchRecord> {
        val raw = prefs.getString(keyForUser(userId), null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    add(fromJson(obj))
                }
            }.sortedByDescending { it.appliedAtMillis }
        }.getOrDefault(emptyList())
    }

    fun recordBatch(userId: String, record: SmartDropBatchRecord): List<SmartDropBatchRecord> {
        val updated = (listOf(record) + loadForUser(userId).filterNot { it.id == record.id }).take(MAX_HISTORY)
        saveForUser(userId, updated)
        return updated
    }

    fun removeBatch(userId: String, batchId: String): List<SmartDropBatchRecord> {
        val updated = loadForUser(userId).filterNot { it.id == batchId }
        saveForUser(userId, updated)
        return updated
    }

    private fun saveForUser(userId: String, records: List<SmartDropBatchRecord>) {
        val arr = JSONArray()
        records.forEach { arr.put(toJson(it)) }
        prefs.edit { putString(keyForUser(userId), arr.toString()) }
    }

    private fun keyForUser(userId: String): String = "history_$userId"

    private fun toJson(r: SmartDropBatchRecord): JSONObject = JSONObject().apply {
        put("id", r.id)
        put("appliedAtMillis", r.appliedAtMillis)
        put("sourceSummary", r.sourceSummary)
        put("breakdownLine", r.breakdownLine)
        put("totalItems", r.totalItems)
        put("atomicReceipt", r.atomicReceipt)
        put("createdTransactionIds", JSONArray(r.createdTransactionIds))
        put("createdReminderIds", JSONArray(r.createdReminderIds))
        put("createdBucketIds", JSONArray(r.createdBucketIds))
        put("createdSavingsGoalIds", JSONArray(r.createdSavingsGoalIds))
        put("createdDebtIds", JSONArray(r.createdDebtIds))
        put(
            "savingsDepositDeltas",
            JSONArray().apply {
                r.savingsDepositDeltas.forEach { d ->
                    put(JSONObject().apply { put("id", d.id); put("amountCents", d.amountCents); d.linkedTransactionId?.let { put("linkedTransactionId", it) } })
                }
            }
        )
        put(
            "debtPaymentDeltas",
            JSONArray().apply {
                r.debtPaymentDeltas.forEach { d ->
                    put(JSONObject().apply { put("id", d.id); put("amountCents", d.amountCents); d.linkedTransactionId?.let { put("linkedTransactionId", it) } })
                }
            }
        )
        if (r.previousMonthlyIncomeCents != null) {
            put("previousMonthlyIncomeCents", r.previousMonthlyIncomeCents)
        }
    }

    private fun fromJson(obj: JSONObject): SmartDropBatchRecord = SmartDropBatchRecord(
        id = obj.optString("id", UUID.randomUUID().toString()),
        appliedAtMillis = obj.optLong("appliedAtMillis", 0L),
        sourceSummary = obj.optString("sourceSummary", "Smart Drop"),
        breakdownLine = obj.optString("breakdownLine", ""),
        totalItems = obj.optInt("totalItems", 0),
        atomicReceipt = obj.optBoolean("atomicReceipt", false),
        createdTransactionIds = readStringList(obj.optJSONArray("createdTransactionIds")),
        createdReminderIds = readStringList(obj.optJSONArray("createdReminderIds")),
        createdBucketIds = readStringList(obj.optJSONArray("createdBucketIds")),
        createdSavingsGoalIds = readStringList(obj.optJSONArray("createdSavingsGoalIds")),
        createdDebtIds = readStringList(obj.optJSONArray("createdDebtIds")),
        savingsDepositDeltas = readDeltaList(obj.optJSONArray("savingsDepositDeltas")),
        debtPaymentDeltas = readDeltaList(obj.optJSONArray("debtPaymentDeltas")),
        previousMonthlyIncomeCents = if (obj.has("previousMonthlyIncomeCents") && !obj.isNull("previousMonthlyIncomeCents")) {
            obj.optLong("previousMonthlyIncomeCents")
        } else if (obj.has("previousMonthlyIncome") && !obj.isNull("previousMonthlyIncome")) {
            runCatching { com.example.finance.BudgetMoney.exactSignedCents(java.math.BigDecimal(requireNotNull(obj.opt("previousMonthlyIncome")).toString())) }.getOrNull()
        } else null
    )

    private fun readStringList(arr: JSONArray?): List<String> {
        if (arr == null) return emptyList()
        return buildList {
            for (i in 0 until arr.length()) {
                val s = arr.optString(i, "").trim()
                if (s.isNotEmpty()) add(s)
            }
        }
    }

    private fun readDeltaList(arr: JSONArray?): List<SmartDropDeltaRecord> {
        if (arr == null) return emptyList()
        return buildList {
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optString("id", "").trim()
                val amountCents = if (o.has("amountCents")) {
                    o.optLong("amountCents")
                } else {
                    runCatching { com.example.finance.BudgetMoney.exactSignedCents(java.math.BigDecimal(o.opt("amount")?.toString() ?: "0")) }.getOrDefault(0L)
                }
                if (id.isNotEmpty() && amountCents > 0L) {
                    add(SmartDropDeltaRecord(id, amountCents, o.optString("linkedTransactionId", "").takeIf { it.isNotBlank() }))
                }
            }
        }
    }

    companion object {
        private const val PREFS_NAME = "kindbudget_smart_drop_history"
        private const val MAX_HISTORY = 12
    }
}
