package com.example.data

import android.util.Log
import com.example.finance.BudgetMoney
import com.google.firebase.Firebase
import com.google.firebase.auth.auth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.MetadataChanges
import com.google.firebase.firestore.Query
import com.google.firebase.firestore.snapshots
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await

interface RecurringRuleStore {
    fun observeRules(userId: String): Flow<List<RecurringRule>>
    fun observeRulesSnapshot(userId: String): Flow<FinancialSnapshot<List<RecurringRule>>>
    suspend fun getRulesOnce(userId: String): List<RecurringRule>
    suspend fun addRule(
        title: String,
        amount: Double,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean = false
    ): String
    suspend fun skipNextOccurrence(ruleId: String, nextDueAtMillis: Long)
    suspend fun setAutoLogEnabled(ruleId: String, enabled: Boolean)
    suspend fun deleteRule(ruleId: String)
}

/**
 * Standalone Firestore repository for scheduled auto-logging recurring bills and paychecks
 * under `/users/{userId}/recurringRules/{ruleId}`.
 */
class RecurringRuleRepository(private val db: FirebaseFirestore) : RecurringRuleStore {

    private fun requireUserId(): String =
        Firebase.auth.currentUser?.uid
            ?: throw IllegalStateException("Please sign in with Google to manage recurring schedules.")

    private fun rulesCollection(userId: String) =
        db.collection("users").document(userId).collection("recurringRules")

    override fun observeRules(userId: String): Flow<List<RecurringRule>> = observeRulesSnapshot(userId).map { it.value }

    override fun observeRulesSnapshot(userId: String): Flow<FinancialSnapshot<List<RecurringRule>>> =
        rulesCollection(userId)
            .orderBy("nextDueAtMillis", Query.Direction.ASCENDING)
            .snapshots(MetadataChanges.INCLUDE)
            .map { snapshot ->
                val value = snapshot.documents.mapNotNull { doc ->
                    doc.toObject(RecurringRule::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
                }
                FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
            }
            .catch { error ->
                Log.w(TAG, "Recurring rules stream paused: " + error.javaClass.simpleName)
                emit(FinancialSnapshot(emptyList(), true, false))
            }


    /** One-shot rules read for background auto-log workers; unlike the UI stream, errors are not hidden. */
    override suspend fun getRulesOnce(userId: String): List<RecurringRule> {
        requireUserId()
        require(requireUserId() == userId)
        return rulesCollection(userId).get(com.google.firebase.firestore.Source.SERVER).await().documents.mapNotNull { doc ->
            doc.toObject(RecurringRule::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
        }
    }

    override suspend fun addRule(
        title: String,
        amount: Double,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean
    ): String {
        val uid = requireUserId()
        val cleanTitle = title.trim().take(80)
        require(cleanTitle.isNotEmpty()) { "Schedule title cannot be empty." }
        val amountCents = BudgetMoney.positiveCents(amount)
        require(amountCents <= 100_000_000L) { "Amount must be $1,000,000 or less." }
        val exactAmount = BudgetMoney.dollars(amountCents)
        val docRef = rulesCollection(uid).document()
        try {
            docRef.set(
                hashMapOf(
                    "userId" to uid,
                    "title" to cleanTitle,
                    "amount" to exactAmount,
                    "entryType" to entryType.name,
                    "categoryId" to categoryId.ifBlank { "general" }.take(128),
                    "categoryName" to categoryName.ifBlank { "General" }.take(40),
                    "accountId" to accountId.take(128),
                    "cadence" to cadence.name,
                    "nextDueAtMillis" to nextDueAtMillis.coerceAtLeast(1L),
                    "anchorDayOfMonth" to localDayOfMonth(nextDueAtMillis),
                    "autoLogEnabled" to autoLogEnabled,
                    "active" to true,
                    "lastLoggedPeriodKey" to "",
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            return docRef.id
        } catch (e: Exception) {
            throw handleFirestoreError(e, "addRule")
        }
    }

    override suspend fun skipNextOccurrence(ruleId: String, nextDueAtMillis: Long) {
        val uid = requireUserId()
        try {
            rulesCollection(uid).document(ruleId).update(
                mapOf(
                    "nextDueAtMillis" to nextDueAtMillis.coerceAtLeast(1L),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "skipNextOccurrence")
        }
    }

    override suspend fun setAutoLogEnabled(ruleId: String, enabled: Boolean) {
        val uid = requireUserId()
        try {
            rulesCollection(uid).document(ruleId).update(
                mapOf(
                    "autoLogEnabled" to enabled,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "setAutoLogEnabled")
        }
    }

    override suspend fun deleteRule(ruleId: String) {
        val uid = requireUserId()
        try {
            rulesCollection(uid).document(ruleId).delete().await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "deleteRule")
        }
    }

    private fun handleFirestoreError(e: Exception, op: String): Exception {
        if (e is FirebaseFirestoreException) {
            Log.e(TAG, "Firestore error in $op: ${e.code}")
            return when (e.code) {
                FirebaseFirestoreException.Code.PERMISSION_DENIED ->
                    IllegalStateException("Schedule sync permissions are updating. Please retry in a moment.")
                FirebaseFirestoreException.Code.UNAVAILABLE ->
                    IllegalStateException("Connection paused. Your recurring schedule will sync when online.")
                else -> IllegalStateException("Could not update schedule right now.")
            }
        }
        return e
    }

    companion object {
        private const val TAG = "RecurringRuleRepository"
    }
}
