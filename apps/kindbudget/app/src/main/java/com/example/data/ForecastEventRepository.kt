package com.example.data

import android.content.Context
import com.example.R
import com.example.finance.ForecastEvent
import com.example.finance.ForecastKind
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FieldValue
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

data class SavedForecastEvent(val event: ForecastEvent, val revision: Long, val editToken: String)
// `serverConfirmed` means the authoritative backend confirmed the write; for a local owner, Room is that backend.
data class ForecastEventsState(val records: List<SavedForecastEvent>, val serverConfirmed: Boolean)

interface ForecastEventStore {
    fun observe(): Flow<ForecastEventsState>
    suspend fun save(event: ForecastEvent, expectedToken: String?)
    suspend fun delete(record: SavedForecastEvent)
    fun newId(): String = UUID.randomUUID().toString()
}

/** Only plannedEvents is writable. Forecasts and review acknowledgements cannot write a ledger. */
class ForecastEventRepository(
    context: Context,
    private val userId: String,
    private val auth: FirebaseAuth = FirebaseAuth.getInstance(),
    private val db: FirebaseFirestore = FirebaseFirestore.getInstance(context.applicationContext.getString(R.string.firestore_database_id)),
) : ForecastEventStore {
    private fun checkOwner() = check(auth.currentUser?.uid == userId)
    private fun collection() = db.collection("users").document(userId.also { checkOwner() }).collection("plannedEvents")
    override fun newId(): String = UUID.randomUUID().toString()

    override fun observe(): Flow<ForecastEventsState> = flow {
        emitAll(collection().snapshots(MetadataChanges.INCLUDE).map { snapshot ->
            checkOwner()
            val rows = snapshot.documents.map { doc ->
                SavedForecastEvent(
                    ForecastEvent(doc.id, requireNotNull(doc.getString("title")),
                        LocalDate.ofEpochDay(requireNotNull(doc.getLong("dateDay"))),
                        ForecastKind.valueOf(requireNotNull(doc.getString("kind"))),
                        requireNotNull(doc.getLong("amountCents")), requireNotNull(doc.getBoolean("reviewed"))),
                    requireNotNull(doc.getLong("revision")).also { require(it in 1L..1_000_000_000L) },
                    requireNotNull(doc.getString("editToken")).also { require(it.matches(Regex("[a-f0-9]{32}"))) }
                )
            }.sortedWith(compareBy<SavedForecastEvent> { it.event.date }.thenBy { it.event.id })
            ForecastEventsState(rows, !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites())
        })
    }

    override suspend fun save(event: ForecastEvent, expectedToken: String?) {
        val ref = collection().document(event.id)
        val token = UUID.randomUUID().toString().replace("-", "")
        withTimeout(15_000L) {
            db.runTransaction { tx ->
                checkOwner()
                val old = tx.get(ref)
                check(old.exists() == (expectedToken != null) && old.getString("editToken") == expectedToken) {
                    "Planned item changed; reopen the latest version."
                }
                val revision = Math.addExact(old.getLong("revision") ?: 0L, 1L)
                val fields = mapOf(
                    "userId" to userId,
                    "title" to event.title, "dateDay" to event.date.toEpochDay(), "kind" to event.kind.name,
                    "amountCents" to event.amountCents, "reviewed" to event.reviewed,
                    "revision" to revision, "editToken" to token,
                    "createdAt" to (old.getTimestamp("createdAt") ?: FieldValue.serverTimestamp()),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
                tx.set(ref, fields)
                Unit
            }.await()
        }
    }

    override suspend fun delete(record: SavedForecastEvent) {
        val ref = collection().document(record.event.id)
        withTimeout(15_000L) {
            db.runTransaction { tx ->
                checkOwner()
                check(tx.get(ref).getString("editToken") == record.editToken) { "Planned item changed." }
                tx.delete(ref)
                Unit
            }.await()
        }
    }
}
