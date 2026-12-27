package com.example.data.local

import com.example.data.ForecastEventStore
import com.example.data.ForecastEventsState
import com.example.data.PaydayPlanState
import com.example.data.PaydayPlanStore
import com.example.data.RegisteredFinanceState
import com.example.data.RegisteredFinanceStore
import com.example.data.SavedForecastEvent
import com.example.finance.CanadianAccountType
import com.example.finance.ForecastEvent
import com.example.finance.MAX_REGISTERED_CENTS
import com.example.finance.PaydayPlan
import com.example.finance.RegisteredAccount
import com.example.finance.RegisteredEntry
import com.example.finance.RegisteredEntryKind
import com.example.finance.RoomSnapshot
import com.example.finance.trackedRegisteredTypes
import java.time.LocalDate
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONObject

/** Local-first payday planning backend using the same compare-write contract as Firestore. */
class LocalPaydayPlanRepository(
    private val store: LocalFinanceStore,
    private val ownerId: String,
) : PaydayPlanStore {
    override fun observe(): Flow<PaydayPlanState> =
        store.observeDocuments(ownerId, "paydayPlans").map { documents ->
            val saved = documents.singleOrNull { it.documentId == "current" }?.let {
                LocalFinanceSerialization.decodePaydayPlan(JSONObject(it.payloadJson))
            }
            PaydayPlanState(saved, serverConfirmed = true)
        }

    override suspend fun save(plan: PaydayPlan, expectedToken: String?) {
        val newToken = UUID.randomUUID().toString().replace("-", "")
        store.transact(ownerId) { tx ->
            val existing = tx.getDocument("paydayPlans", "current")
            val saved = existing?.let { LocalFinanceSerialization.decodePaydayPlan(JSONObject(it.payloadJson)) }
            check((existing != null) == (expectedToken != null) && saved?.editToken == expectedToken) {
                "Plan changed; reopen the latest version"
            }
            val revision = Math.addExact(saved?.revision ?: 0L, 1L)
            tx.upsertDocument(
                "paydayPlans",
                "current",
                LocalFinanceSerialization.encodePaydayPlan(plan, revision, newToken),
            )
        }
    }

    override suspend fun delete(expectedToken: String) {
        store.transact(ownerId) { tx ->
            val existing = tx.getDocument("paydayPlans", "current")
            val saved = existing?.let { LocalFinanceSerialization.decodePaydayPlan(JSONObject(it.payloadJson)) }
            check(saved?.editToken == expectedToken) { "Plan changed; reopen the latest version" }
            tx.deleteDocument("paydayPlans", "current")
        }
    }
}

/** Local-first planned-event backend; planned assumptions never write ledger transactions. */
class LocalForecastEventRepository(
    private val store: LocalFinanceStore,
    private val ownerId: String,
) : ForecastEventStore {
    override fun observe(): Flow<ForecastEventsState> =
        store.observeDocuments(ownerId, "plannedEvents").map { documents ->
            val records = documents.map { LocalFinanceSerialization.decodeForecastEvent(JSONObject(it.payloadJson)) }
                .sortedWith(compareBy<SavedForecastEvent> { it.event.date }.thenBy { it.event.id })
            ForecastEventsState(records, serverConfirmed = true)
        }

    override suspend fun save(event: ForecastEvent, expectedToken: String?) {
        val newToken = UUID.randomUUID().toString().replace("-", "")
        store.transact(ownerId) { tx ->
            val existing = tx.getDocument("plannedEvents", event.id)
            val saved = existing?.let { LocalFinanceSerialization.decodeForecastEvent(JSONObject(it.payloadJson)) }
            check((existing != null) == (expectedToken != null) && saved?.editToken == expectedToken) {
                "Planned item changed; reopen the latest version."
            }
            val revision = Math.addExact(saved?.revision ?: 0L, 1L)
            tx.upsertDocument(
                "plannedEvents",
                event.id,
                LocalFinanceSerialization.encodeForecastEvent(event, revision, newToken),
            )
        }
    }

    override suspend fun delete(record: SavedForecastEvent) {
        store.transact(ownerId) { tx ->
            val existing = tx.getDocument("plannedEvents", record.event.id)
            val saved = existing?.let { LocalFinanceSerialization.decodeForecastEvent(JSONObject(it.payloadJson)) }
            check(saved?.editToken == record.editToken) { "Planned item changed." }
            tx.deleteDocument("plannedEvents", record.event.id)
        }
    }
}

/** Local-first registered-finance backend preserving atomic room invalidation semantics. */
class LocalRegisteredFinanceRepository(
    private val store: LocalFinanceStore,
    private val ownerId: String,
) : RegisteredFinanceStore {
    override fun observe(): Flow<RegisteredFinanceState> =
        store.observeDocuments(ownerId, "registeredFinance").map { documents ->
            val accounts = mutableListOf<RegisteredAccount>()
            val entries = mutableListOf<RegisteredEntry>()
            val rooms = mutableListOf<RoomSnapshot>()
            documents.forEach { document ->
                val payload = JSONObject(document.payloadJson)
                when (payload.getString("recordType")) {
                    "account" -> accounts += LocalFinanceSerialization.decodeRegisteredAccount(payload)
                    "entry" -> entries += LocalFinanceSerialization.decodeRegisteredEntry(payload)
                    "room" -> rooms += LocalFinanceSerialization.decodeRegisteredRoom(payload)
                    else -> error("Unknown registered finance record")
                }
            }
            RegisteredFinanceState(
                accounts.sortedBy { it.name },
                entries.sortedWith(compareByDescending<RegisteredEntry> { it.date }.thenBy { it.id }),
                rooms,
                serverConfirmed = true,
            )
        }

    override suspend fun addAccount(name: String, type: CanadianAccountType) {
        require(name.isNotBlank() && name.length <= 60 && type in trackedRegisteredTypes)
        val account = RegisteredAccount(UUID.randomUUID().toString(), name.trim(), type)
        store.upsert(ownerId, listOf(LocalDocumentWrite(
            "registeredFinance",
            account.id,
            LocalFinanceSerialization.encodeRegisteredAccount(account),
        )))
    }

    override suspend fun addEntry(account: RegisteredAccount, kind: RegisteredEntryKind, cents: Long, date: LocalDate) {
        require(kind.validFor(account.type) && cents in 1..MAX_REGISTERED_CENTS && date <= LocalDate.now() && date.year in 1957..9999)
        val entry = RegisteredEntry(UUID.randomUUID().toString(), account.id, account.type, kind, cents, date)
        store.transact(ownerId) { tx ->
            tx.upsertDocument("registeredFinance", entry.id, LocalFinanceSerialization.encodeRegisteredEntry(entry))
            val roomDocument = tx.getDocument("registeredFinance", LocalFinanceSerialization.registeredRoomId(account.type))
            if (roomDocument != null) {
                val room = LocalFinanceSerialization.decodeRegisteredRoom(JSONObject(roomDocument.payloadJson))
                if (date <= room.asOf) {
                    tx.deleteDocument("registeredFinance", roomDocument.documentId)
                }
            }
        }
    }

    override suspend fun saveRoom(type: CanadianAccountType, cents: Long, asOf: LocalDate) {
        require(type in trackedRegisteredTypes && cents in 0..MAX_REGISTERED_CENTS && asOf.year == LocalDate.now().year && asOf <= LocalDate.now())
        val room = RoomSnapshot(type, cents, asOf)
        store.upsert(ownerId, listOf(LocalDocumentWrite(
            "registeredFinance",
            LocalFinanceSerialization.registeredRoomId(type),
            LocalFinanceSerialization.encodeRegisteredRoom(room),
        )))
    }

    override suspend fun clearRoom(type: CanadianAccountType) {
        store.transact(ownerId) { tx ->
            tx.deleteDocument("registeredFinance", LocalFinanceSerialization.registeredRoomId(type))
        }
    }

    override suspend fun deleteEntry(entry: RegisteredEntry) {
        store.transact(ownerId) { tx ->
            tx.deleteDocument("registeredFinance", entry.id)
            tx.deleteDocument("registeredFinance", LocalFinanceSerialization.registeredRoomId(entry.type))
        }
    }

    override suspend fun deleteAccount(id: String) {
        store.transact(ownerId) { tx ->
            tx.deleteDocument("registeredFinance", id)
        }
    }
}
