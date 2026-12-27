package com.example.data

import android.content.Context
import com.example.R
import com.example.finance.*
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

// `serverConfirmed` means the authoritative backend confirmed the write; for a local owner, Room is that backend.
data class RegisteredFinanceState(
    val accounts: List<RegisteredAccount>,
    val entries: List<RegisteredEntry>,
    val rooms: List<RoomSnapshot>,
    val serverConfirmed: Boolean
)

interface RegisteredFinanceStore {
    fun observe(): Flow<RegisteredFinanceState>
    suspend fun addAccount(name: String, type: CanadianAccountType)
    suspend fun addEntry(account: RegisteredAccount, kind: RegisteredEntryKind, cents: Long, date: LocalDate)
    suspend fun saveRoom(type: CanadianAccountType, cents: Long, asOf: LocalDate)
    suspend fun clearRoom(type: CanadianAccountType)
    suspend fun deleteEntry(entry: RegisteredEntry)
    suspend fun deleteAccount(id: String)
}

/** A single owner-scoped stream keeps entries and their room checks in the same snapshot.
 * These records are not included in AI requests or everyday cash-flow totals. */
class RegisteredFinanceRepository(
    context: Context,
    private val userId: String,
    private val auth: FirebaseAuth = FirebaseAuth.getInstance(),
    private val db: FirebaseFirestore = FirebaseFirestore.getInstance(context.applicationContext.getString(R.string.firestore_database_id)),
) : RegisteredFinanceStore {
    private fun collection() = db.collection("users").document(
        userId.also { check(auth.currentUser?.uid == it) }
    ).collection("registeredFinance")

    private fun type(value: String?) = CanadianAccountType.valueOf(requireNotNull(value)).also {
        require(it in trackedRegisteredTypes)
    }
    private fun date(value: String?) = LocalDate.parse(requireNotNull(value))
    private fun roomId(type: CanadianAccountType) = "room_${type.name}"

    override fun observe(): Flow<RegisteredFinanceState> = flow {
        emitAll(collection().snapshots(MetadataChanges.INCLUDE).map { snapshot ->
            val accounts = mutableListOf<RegisteredAccount>()
            val entries = mutableListOf<RegisteredEntry>()
            val rooms = mutableListOf<RoomSnapshot>()
            snapshot.documents.forEach {
                when (it.getString("recordType")) {
                    "account" -> accounts += RegisteredAccount(it.id, requireNotNull(it.getString("name")), type(it.getString("type")))
                    "entry" -> entries += RegisteredEntry(it.id, requireNotNull(it.getString("accountId")), type(it.getString("type")),
                        RegisteredEntryKind.valueOf(requireNotNull(it.getString("kind"))),
                        requireNotNull(it.getLong("amountCents")), date(it.getString("date")))
                    "room" -> rooms += RoomSnapshot(type(it.getString("type")), requireNotNull(it.getLong("amountCents")), date(it.getString("asOf")))
                    else -> error("Unknown registered finance record")
                }
            }
            RegisteredFinanceState(accounts.sortedBy { it.name },
                entries.sortedWith(compareByDescending<RegisteredEntry> { it.date }.thenBy { it.id }),
                rooms, !snapshot.metadata.isFromCache && !snapshot.metadata.hasPendingWrites())
        })
    }

    override suspend fun addAccount(name: String, type: CanadianAccountType) {
        require(name.isNotBlank() && name.length <= 60 && type in trackedRegisteredTypes)
        val ref = collection().document()
        withTimeout(15_000) { ref.set(mapOf("recordType" to "account", "name" to name.trim(), "type" to type.name)).await() }
    }

    override suspend fun addEntry(account: RegisteredAccount, kind: RegisteredEntryKind, cents: Long, date: LocalDate) {
        require(kind.validFor(account.type) && cents in 1..MAX_REGISTERED_CENTS && date <= LocalDate.now() && date.year in 1957..9999)
        val records = collection()
        val ref = records.document()
        val roomRef = records.document(roomId(account.type))
        // A newly logged historical transaction may or may not be in the old room check.
        // Remove that check atomically rather than silently assuming it was included.
        withTimeout(15_000) {
            db.runTransaction { tx ->
                val existingRoom = tx.get(roomRef)
                tx.set(ref, mapOf("recordType" to "entry", "accountId" to account.id, "type" to account.type.name, "kind" to kind.name,
                    "amountCents" to cents, "date" to date.toString()))
                if (existingRoom.exists() && date <= this@RegisteredFinanceRepository.date(existingRoom.getString("asOf"))) tx.delete(roomRef)
                Unit
            }.await()
        }
    }

    override suspend fun saveRoom(type: CanadianAccountType, cents: Long, asOf: LocalDate) {
        require(type in trackedRegisteredTypes && cents in 0..MAX_REGISTERED_CENTS && asOf.year == LocalDate.now().year && asOf <= LocalDate.now())
        withTimeout(15_000) {
            collection().document(roomId(type)).set(mapOf("recordType" to "room", "type" to type.name, "amountCents" to cents, "asOf" to asOf.toString())).await()
        }
    }

    override suspend fun clearRoom(type: CanadianAccountType) {
        withTimeout(15_000) { collection().document(roomId(type)).delete().await() }
    }

    override suspend fun deleteEntry(entry: RegisteredEntry) {
        val records = collection()
        val roomRef = records.document(roomId(entry.type))
        // Any deletion can invalidate a user's previously confirmed amount.
        withTimeout(15_000) {
            db.runBatch { batch ->
                batch.delete(records.document(entry.id))
                batch.delete(roomRef)
            }.await()
        }
    }

    override suspend fun deleteAccount(id: String) {
        withTimeout(15_000) { collection().document(id).delete().await() }
    }
}
