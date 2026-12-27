package com.example.data

import android.content.Context
import com.example.R
import com.example.finance.PaydayAllocation
import com.example.finance.PaydayPlan
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.MetadataChanges
import com.google.firebase.firestore.snapshots
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import java.time.LocalDate
import java.util.UUID

data class SavedPaydayPlan(val plan: PaydayPlan, val revision: Long, val editToken: String)
// `serverConfirmed` means the authoritative backend confirmed the write; for a local owner, Room is that backend.
data class PaydayPlanState(val saved: SavedPaydayPlan?, val serverConfirmed: Boolean)

interface PaydayPlanStore {
    fun observe(): Flow<PaydayPlanState>
    suspend fun save(plan: PaydayPlan, expectedToken: String?)
    suspend fun delete(expectedToken: String)
}

/** One private, owner-scoped planning document. It never writes financial activity or profile data. */
class PaydayPlanRepository(
    context: Context,
    private val userId: String,
    private val auth: FirebaseAuth = FirebaseAuth.getInstance(),
    private val db: FirebaseFirestore = FirebaseFirestore.getInstance(context.applicationContext.getString(R.string.firestore_database_id)),
) : PaydayPlanStore {
    private fun doc() = db.collection("users").document(
        userId.also { check(auth.currentUser?.uid == it) }
    ).collection("paydayPlans").document("current")

    override fun observe(): Flow<PaydayPlanState> = flow {
        emitAll(doc().snapshots(MetadataChanges.INCLUDE).map { snapshot ->
            val saved = if (!snapshot.exists()) null else SavedPaydayPlan(
                PaydayPlan(
                    start = LocalDate.ofEpochDay(requireNotNull(snapshot.getLong("startDay"))),
                    through = LocalDate.ofEpochDay(requireNotNull(snapshot.getLong("throughDay"))),
                    cashCents = requireNotNull(snapshot.getLong("cashCents")),
                    allocations = PaydayAllocation.entries.associateWith { requireNotNull(snapshot.getLong(it.field)) }
                ),
                requireNotNull(snapshot.getLong("revision")).also { require(it > 0) },
                requireNotNull(snapshot.getString("editToken")).also { require(it.matches(Regex("[a-f0-9]{32}"))) }
            )
            PaydayPlanState(saved, !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites())
        })
    }

    override suspend fun save(plan: PaydayPlan, expectedToken: String?) {
        val ref = doc()
        val newToken = UUID.randomUUID().toString().replace("-", "")
        withTimeout(15_000) {
            db.runTransaction { tx ->
                val existing = tx.get(ref)
                val revision = existing.getLong("revision")
                check(existing.getString("editToken") == expectedToken && existing.exists() == (expectedToken != null)) { "Plan changed; reopen the latest version" }
                val newRevision = Math.addExact(revision ?: 0L, 1L)
                val fields = mutableMapOf<String, Any>(
                    "startDay" to plan.start.toEpochDay(),
                    "throughDay" to plan.through.toEpochDay(),
                    "cashCents" to plan.cashCents,
                    "revision" to newRevision,
                    "editToken" to newToken
                )
                PaydayAllocation.entries.forEach { fields[it.field] = plan.amount(it) }
                tx.set(ref, fields)
                Unit
            }.await()
        }
    }

    override suspend fun delete(expectedToken: String) {
        val ref = doc()
        withTimeout(15_000) {
            db.runTransaction { tx ->
                check(tx.get(ref).getString("editToken") == expectedToken) { "Plan changed; reopen the latest version" }
                tx.delete(ref)
                Unit
            }.await()
        }
    }
}
