package com.example.data.local

import android.content.Context
import androidx.room.Dao
import androidx.room.ColumnInfo
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Index
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import androidx.room.withTransaction
import androidx.sqlite.db.SupportSQLiteDatabase
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import org.json.JSONObject

object LocalSyncStates {
    const val LOCAL_ONLY = "LOCAL_ONLY"
    const val PENDING_SYNC = "PENDING_SYNC"
    const val SYNCED = "SYNCED"
    const val CONFLICT = "CONFLICT"
}

object LocalMutationOperations {
    const val UPSERT = "UPSERT"
    const val DELETE = "DELETE"
}

object LocalFinanceCollections {
    const val PROFILE = "profile"
    const val BUDGETS = "budgets"
    const val TRANSACTIONS = "transactions"
    const val SAVINGS_GOALS = "savingsGoals"
    const val DEBTS = "debts"
    const val IMPULSE_ITEMS = "impulseItems"
    const val REMINDERS = "reminders"
    const val COACH_MESSAGES = "coachMessages"
    const val CASH_ACCOUNTS = "cashAccounts"
    const val RECURRING_RULES = "recurringRules"
}

@Entity(
    tableName = "local_documents",
    primaryKeys = ["ownerId", "collection", "documentId"],
    indices = [Index(value = ["ownerId", "collection", "updatedAtMillis"])]
)
data class LocalDocumentEntity(
    val ownerId: String,
    val collection: String,
    val documentId: String,
    val payloadJson: String,
    val createdAtMillis: Long,
    val updatedAtMillis: Long,
    val revision: Long,
    val syncState: String,
    val deleted: Boolean,
)

@Entity(tableName = "local_mutations", indices = [Index(value = ["ownerId", "createdAtMillis"])])
data class LocalMutationEntity(
    @PrimaryKey val mutationId: String,
    val ownerId: String,
    val collection: String,
    val documentId: String,
    val operation: String,
    val payloadJson: String?,
    val baseRevision: Long,
    val createdAtMillis: Long,
    @ColumnInfo(defaultValue = "") val basePayloadHash: String = "",
    @ColumnInfo(defaultValue = "") val transactionId: String = "",
    @ColumnInfo(defaultValue = "0") val resultRevision: Long = 0L,
    val attemptCount: Long = 0L,
    val lastAttemptAtMillis: Long = 0L,
    val lastError: String? = null,
)

@Entity(tableName = "sync_processed_mutations", indices = [Index(value = ["ownerId"])])
data class SyncProcessedMutationEntity(
    @PrimaryKey val mutationId: String,
    val ownerId: String,
    val appliedAtMillis: Long,
)

@Entity(
    tableName = "sync_conflicts",
    primaryKeys = ["ownerId", "collection", "documentId", "mutationId"],
    indices = [Index(value = ["ownerId", "detectedAtMillis"])],
)
data class SyncConflictEntity(
    val ownerId: String,
    val collection: String,
    val documentId: String,
    val mutationId: String,
    val operation: String,
    val remotePayloadJson: String?,
    val baseRevision: Long,
    val currentRevision: Long?,
    val reason: String,
    val detectedAtMillis: Long,
)

@Entity(tableName = "sync_state")
data class SyncStateEntity(
    @PrimaryKey val stateKey: String,
    val value: String,
)

@Dao
interface LocalFinanceDao {
    @Query("SELECT * FROM local_documents WHERE ownerId = :ownerId AND collection = :collection AND deleted = 0")
    fun observeDocuments(ownerId: String, collection: String): Flow<List<LocalDocumentEntity>>

    @Query("SELECT * FROM local_documents WHERE ownerId = :ownerId AND collection = :collection AND deleted = 0")
    suspend fun listDocuments(ownerId: String, collection: String): List<LocalDocumentEntity>

    @Query("SELECT * FROM local_documents WHERE ownerId = :ownerId ORDER BY collection ASC, documentId ASC")
    suspend fun listAllDocuments(ownerId: String): List<LocalDocumentEntity>

    @Query("SELECT * FROM local_documents WHERE ownerId = :ownerId AND collection = :collection AND documentId = :documentId LIMIT 1")
    suspend fun getDocument(ownerId: String, collection: String, documentId: String): LocalDocumentEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertDocument(document: LocalDocumentEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertMutation(mutation: LocalMutationEntity)

    @Query("SELECT * FROM local_mutations WHERE ownerId = :ownerId ORDER BY createdAtMillis ASC, rowid ASC LIMIT :limit")
    suspend fun pendingMutations(ownerId: String, limit: Int): List<LocalMutationEntity>

    @Query("SELECT COUNT(*) FROM local_mutations WHERE ownerId = :ownerId")
    fun observePendingMutationCount(ownerId: String): Flow<Long>

    @Query("DELETE FROM local_mutations WHERE mutationId = :mutationId")
    suspend fun acknowledgeMutation(mutationId: String)

    @Query("UPDATE local_mutations SET attemptCount = attemptCount + 1, lastAttemptAtMillis = :attemptedAtMillis, lastError = :error WHERE mutationId = :mutationId")
    suspend fun recordMutationFailure(mutationId: String, attemptedAtMillis: Long, error: String?)

    @Query("SELECT * FROM local_mutations WHERE mutationId = :mutationId")
    suspend fun mutation(mutationId: String): LocalMutationEntity?

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insertProcessedMutation(row: SyncProcessedMutationEntity): Long

    @Query("SELECT * FROM sync_processed_mutations WHERE mutationId = :mutationId")
    suspend fun processedMutation(mutationId: String): SyncProcessedMutationEntity?

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insertSyncConflict(row: SyncConflictEntity): Long

    @Query("SELECT COUNT(*) FROM sync_conflicts WHERE ownerId = :ownerId")
    fun observeSyncConflictCount(ownerId: String): Flow<Long>

    @Query("SELECT COUNT(*) FROM sync_conflicts WHERE ownerId = :ownerId")
    suspend fun syncConflictCount(ownerId: String): Long

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun putSyncState(row: SyncStateEntity)

    @Query("SELECT * FROM sync_state WHERE stateKey = :stateKey")
    suspend fun syncState(stateKey: String): SyncStateEntity?
}

@Database(
    entities = [
        LocalDocumentEntity::class,
        LocalMutationEntity::class,
        SyncProcessedMutationEntity::class,
        SyncConflictEntity::class,
        SyncStateEntity::class,
    ],
    version = 2,
    exportSchema = true,
)
abstract class LocalFinanceDatabase : RoomDatabase() {
    abstract fun dao(): LocalFinanceDao

    companion object {
        @Volatile private var instance: LocalFinanceDatabase? = null

        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `basePayloadHash` TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `transactionId` TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `resultRevision` INTEGER NOT NULL DEFAULT 0")
                db.execSQL("""
                    UPDATE `local_mutations` SET `resultRevision` = COALESCE(
                      (SELECT `next`.`baseRevision` FROM `local_mutations` AS `next`
                       WHERE `next`.`ownerId` = `local_mutations`.`ownerId`
                         AND `next`.`collection` = `local_mutations`.`collection`
                         AND `next`.`documentId` = `local_mutations`.`documentId`
                         AND `next`.`rowid` > `local_mutations`.`rowid`
                       ORDER BY `next`.`rowid` ASC LIMIT 1),
                      (SELECT `doc`.`revision` FROM `local_documents` AS `doc`
                       WHERE `doc`.`ownerId` = `local_mutations`.`ownerId`
                         AND `doc`.`collection` = `local_mutations`.`collection`
                         AND `doc`.`documentId` = `local_mutations`.`documentId`),
                      `baseRevision` + 1
                    )
                """.trimIndent())
                backfillMigratedBasePayloadHashes(db)
                db.execSQL("CREATE TABLE IF NOT EXISTS `sync_processed_mutations` (`mutationId` TEXT NOT NULL, `ownerId` TEXT NOT NULL, `appliedAtMillis` INTEGER NOT NULL, PRIMARY KEY(`mutationId`))")
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_sync_processed_mutations_ownerId` ON `sync_processed_mutations` (`ownerId`)")
                db.execSQL("CREATE TABLE IF NOT EXISTS `sync_conflicts` (`ownerId` TEXT NOT NULL, `collection` TEXT NOT NULL, `documentId` TEXT NOT NULL, `mutationId` TEXT NOT NULL, `operation` TEXT NOT NULL, `remotePayloadJson` TEXT, `baseRevision` INTEGER NOT NULL, `currentRevision` INTEGER, `reason` TEXT NOT NULL, `detectedAtMillis` INTEGER NOT NULL, PRIMARY KEY(`ownerId`, `collection`, `documentId`, `mutationId`))")
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_sync_conflicts_ownerId_detectedAtMillis` ON `sync_conflicts` (`ownerId`, `detectedAtMillis`)")
                db.execSQL("CREATE TABLE IF NOT EXISTS `sync_state` (`stateKey` TEXT NOT NULL, `value` TEXT NOT NULL, PRIMARY KEY(`stateKey`))")
            }
        }

        private fun backfillMigratedBasePayloadHashes(db: SupportSQLiteDatabase) {
            data class MutationRow(
                val mutationId: String,
                val ownerId: String,
                val collection: String,
                val documentId: String,
                val operation: String,
                val payloadJson: String?,
                val baseRevision: Long,
            )
            val rows = mutableListOf<MutationRow>()
            db.query(
                "SELECT `mutationId`, `ownerId`, `collection`, `documentId`, `operation`, `payloadJson`, `baseRevision` FROM `local_mutations` ORDER BY `rowid` ASC"
            ).use { cursor ->
                while (cursor.moveToNext()) {
                    rows.add(
                        MutationRow(
                            mutationId = cursor.getString(0),
                            ownerId = cursor.getString(1),
                            collection = cursor.getString(2),
                            documentId = cursor.getString(3),
                            operation = cursor.getString(4),
                            payloadJson = if (cursor.isNull(5)) null else cursor.getString(5),
                            baseRevision = cursor.getLong(6),
                        )
                    )
                }
            }
            val payloadByDocument = mutableMapOf<Triple<String, String, String>, String>()
            rows.forEach { row ->
                val key = Triple(row.ownerId, row.collection, row.documentId)
                val priorPayload = payloadByDocument[key]
                if (row.baseRevision > 0L && priorPayload != null) {
                    db.execSQL(
                        "UPDATE `local_mutations` SET `basePayloadHash` = ? WHERE `mutationId` = ?",
                        arrayOf(canonicalPayloadHash(priorPayload), row.mutationId),
                    )
                }
                payloadByDocument[key] = when (row.operation) {
                    LocalMutationOperations.UPSERT -> row.payloadJson ?: throw IllegalArgumentException("Migrated upsert is missing a payload")
                    LocalMutationOperations.DELETE -> "{}"
                    else -> throw IllegalArgumentException("Unsupported migrated mutation operation")
                }
            }
        }

        fun get(context: Context): LocalFinanceDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(
                context.applicationContext,
                LocalFinanceDatabase::class.java,
                "kindbudget-local.db",
            )
                .openHelperFactory(LocalDatabaseEncryption.prepareAndCreateFactory(context.applicationContext))
                .addMigrations(MIGRATION_1_2)
                .build().also { instance = it }
        }
    }
}

data class LocalDocumentWrite(
    val collection: String,
    val documentId: String,
    val payload: JSONObject,
)

data class LocalDocumentDelete(
    val collection: String,
    val documentId: String,
)

data class LocalMutationApplyResult(
    val applied: Int,
    val skippedDuplicates: Int,
    val conflicts: Int,
)

/**
 * Read/write handle bound to one owner inside one Room transaction. Repository code uses this
 * for multi-document financial invariants; callers must not retain it after the transaction ends.
 */
class LocalFinanceTransaction internal constructor(
    private val dao: LocalFinanceDao,
    private val ownerId: String,
    private val nowMillis: Long,
    private val transactionId: String,
) {
    suspend fun listDocuments(collection: String): List<LocalDocumentEntity> {
        requireValidCollection(collection)
        return dao.listDocuments(ownerId, collection)
    }

    suspend fun getDocument(collection: String, documentId: String): LocalDocumentEntity? {
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        return dao.getDocument(ownerId, collection, documentId)?.takeUnless { it.deleted }
    }

    suspend fun getAnyDocument(collection: String, documentId: String): LocalDocumentEntity? {
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        return dao.getDocument(ownerId, collection, documentId)
    }

    suspend fun restoreDocument(
        collection: String,
        documentId: String,
        payload: JSONObject,
        createdAtMillis: Long,
        updatedAtMillis: Long,
        revision: Long,
        deleted: Boolean,
    ) {
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        requireValidPayload(payload)
        require(createdAtMillis >= 1L && createdAtMillis <= updatedAtMillis && revision in 1..1_000_000_000L) { "Invalid restored document metadata" }
        val document = LocalDocumentEntity(
            ownerId = ownerId,
            collection = collection,
            documentId = documentId,
            payloadJson = payload.toString(),
            createdAtMillis = createdAtMillis,
            updatedAtMillis = updatedAtMillis,
            revision = revision,
            syncState = LocalSyncStates.PENDING_SYNC,
            deleted = deleted,
        )
        dao.upsertDocument(document)
        dao.insertMutation(
            LocalMutationEntity(
                mutationId = randomMutationId(),
                ownerId = ownerId,
                collection = collection,
                documentId = documentId,
                operation = if (deleted) LocalMutationOperations.DELETE else LocalMutationOperations.UPSERT,
                payloadJson = if (deleted) null else document.payloadJson,
                baseRevision = 0L,
                createdAtMillis = nowMillis,
                transactionId = randomMutationId(),
                resultRevision = revision,
            )
        )
    }

    suspend fun upsertDocument(collection: String, documentId: String, payload: JSONObject): LocalDocumentEntity {
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        requireValidPayload(payload)
        val existing = dao.getDocument(ownerId, collection, documentId)
        val revision = (existing?.revision ?: 0L) + 1L
        val document = LocalDocumentEntity(
            ownerId = ownerId,
            collection = collection,
            documentId = documentId,
            payloadJson = payload.toString(),
            createdAtMillis = existing?.createdAtMillis ?: nowMillis,
            updatedAtMillis = nowMillis,
            revision = revision,
            syncState = LocalSyncStates.PENDING_SYNC,
            deleted = false,
        )
        dao.upsertDocument(document)
        dao.insertMutation(
            LocalMutationEntity(
                mutationId = randomMutationId(),
                ownerId = ownerId,
                collection = collection,
                documentId = documentId,
                operation = LocalMutationOperations.UPSERT,
                payloadJson = document.payloadJson,
                baseRevision = existing?.revision ?: 0L,
                createdAtMillis = nowMillis,
                basePayloadHash = existing?.payloadJson?.let(::canonicalPayloadHash).orEmpty(),
                transactionId = transactionId,
                resultRevision = (existing?.revision ?: 0L) + 1L,
            )
        )
        return document
    }

    suspend fun deleteDocument(collection: String, documentId: String): Boolean {
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        val existing = dao.getDocument(ownerId, collection, documentId) ?: return false
        if (existing.deleted) return false
        val tombstone = existing.copy(
            payloadJson = "{}",
            updatedAtMillis = nowMillis,
            revision = existing.revision + 1L,
            syncState = LocalSyncStates.PENDING_SYNC,
            deleted = true,
        )
        dao.upsertDocument(tombstone)
        dao.insertMutation(
            LocalMutationEntity(
                mutationId = randomMutationId(),
                ownerId = ownerId,
                collection = collection,
                documentId = documentId,
                operation = LocalMutationOperations.DELETE,
                payloadJson = null,
                baseRevision = existing.revision,
                createdAtMillis = nowMillis,
                basePayloadHash = canonicalPayloadHash(existing.payloadJson),
                transactionId = transactionId,
                resultRevision = existing.revision + 1L,
            )
        )
        return true
    }
}

internal fun canonicalPayloadHash(payloadJson: String): String {
    val canonical = LocalBackupJson.canonical(JSONObject(payloadJson))
    val digest = MessageDigest.getInstance("SHA-256").digest(canonical.toByteArray(Charsets.UTF_8))
    return digest.joinToString("") { byte -> "%02x".format(byte) }
}

private fun requireValidCollection(collection: String) {
    require(collection.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{1,63}"))) { "Invalid local collection" }
}

private fun requireValidDocumentId(id: String) {
    require(id.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid local document id" }
}

private fun requireValidPayload(payload: JSONObject) {
    require(payload.toString().toByteArray(Charsets.UTF_8).size <= LocalFinanceStore.MAX_DOCUMENT_BYTES) {
        "Local document is too large"
    }
}

private fun randomMutationId(): String = UUID.randomUUID().toString()

/**
 * Room-backed local system of record for owner-scoped financial documents.
 *
 * Documents are stored as bounded JSON payloads so the local schema can evolve without
 * destructive migrations while each collection is migrated off Firestore. Every mutation is
 * committed with its outbox row in one Room transaction: a crash cannot produce a local write
 * that sync later cannot discover.
 */
class LocalFinanceStore internal constructor(private val database: LocalFinanceDatabase) {
    private val dao = database.dao()

    fun observeDocuments(ownerId: String, collection: String): Flow<List<LocalDocumentEntity>> {
        validateOwner(ownerId)
        requireValidCollection(collection)
        return dao.observeDocuments(ownerId, collection)
    }

    fun observePendingMutationCount(ownerId: String): Flow<Long> {
        validateOwner(ownerId)
        return dao.observePendingMutationCount(ownerId)
    }

    suspend fun pendingMutations(ownerId: String, limit: Int = 100): List<LocalMutationEntity> {
        validateOwner(ownerId)
        require(limit in 1..501) { "Mutation batch must be 1..501" }
        return dao.pendingMutations(ownerId, limit)
    }

    suspend fun backupDocuments(ownerId: String): List<LocalDocumentEntity> {
        validateOwner(ownerId)
        return database.withTransaction { dao.listAllDocuments(ownerId) }
    }

    suspend fun upsert(
        ownerId: String,
        writes: List<LocalDocumentWrite>,
        nowMillis: Long = System.currentTimeMillis(),
    ): List<LocalDocumentEntity> {
        require(writes.size <= MAX_TRANSACTION_WRITES) { "Too many documents in one local transaction" }
        return transact(ownerId, nowMillis) { tx ->
            writes.map { write -> tx.upsertDocument(write.collection, write.documentId, write.payload) }
        }
    }

    suspend fun <T> transact(
        ownerId: String,
        nowMillis: Long = System.currentTimeMillis(),
        block: suspend (LocalFinanceTransaction) -> T,
    ): T {
        validateOwner(ownerId)
        return database.withTransaction {
            block(LocalFinanceTransaction(dao, ownerId, nowMillis, randomMutationId()))
        }
    }

    suspend fun delete(
        ownerId: String,
        deletes: List<LocalDocumentDelete>,
        nowMillis: Long = System.currentTimeMillis(),
    ) {
        require(deletes.size <= MAX_TRANSACTION_WRITES) { "Too many documents in one local transaction" }
        transact(ownerId, nowMillis) { tx ->
            deletes.forEach { delete -> tx.deleteDocument(delete.collection, delete.documentId) }
        }
    }

    suspend fun syncStateValue(ownerId: String, key: String): String? {
        validateOwner(ownerId)
        require(key.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{1,63}"))) { "Invalid sync state key" }
        return dao.syncState("$ownerId:$key")?.value
    }

    fun observeSyncConflictCount(ownerId: String): Flow<Long> {
        validateOwner(ownerId)
        return dao.observeSyncConflictCount(ownerId)
    }

    suspend fun observedSyncHead(ownerId: String, deviceId: String): Pair<Long, String?>? {
        validateOwner(ownerId)
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        val sequence = dao.syncState("$ownerId:syncHead:$deviceId:sequence")?.value?.toLongOrNull() ?: return null
        val batchId = dao.syncState("$ownerId:syncHead:$deviceId:batchId")?.value
        return sequence to batchId
    }

    suspend fun recordObservedSyncHeads(ownerId: String, heads: Map<String, Pair<Long, String>>) {
        validateOwner(ownerId)
        database.withTransaction {
            heads.forEach { (deviceId, head) ->
                require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
                dao.putSyncState(SyncStateEntity("$ownerId:syncHead:$deviceId:sequence", head.first.toString()))
                dao.putSyncState(SyncStateEntity("$ownerId:syncHead:$deviceId:batchId", head.second))
            }
        }
    }

    suspend fun markMutationsPublished(
        ownerId: String,
        mutations: List<LocalMutationEntity>,
        lamport: Long,
        batchId: String,
        nowMillis: Long = System.currentTimeMillis(),
    ) {
        validateOwner(ownerId)
        require(lamport > 0L) { "Invalid lamport clock" }
        database.withTransaction {
            mutations.forEach { mutation ->
                require(mutation.ownerId == ownerId) { "Mutation owner mismatch" }
                dao.insertProcessedMutation(SyncProcessedMutationEntity(mutation.mutationId, ownerId, nowMillis))
                dao.acknowledgeMutation(mutation.mutationId)
            }
            putSyncStateLocked(ownerId, "lastLamport", lamport.toString())
            putSyncStateLocked(ownerId, "parentBatchId", batchId)
        }
    }

    suspend fun applyRemoteMutations(
        ownerId: String,
        mutations: List<LocalMutationEntity>,
        lamportHighWater: Long,
        nowMillis: Long = System.currentTimeMillis(),
    ): LocalMutationApplyResult {
        validateOwner(ownerId)
        val seenGroups = mutableSetOf<String>()
        var previousGroup: String? = null
        mutations.forEach { mutation ->
            val group = mutation.transactionId.ifEmpty { mutation.mutationId }
            if (mutation.transactionId.isNotEmpty()) {
                require(group == previousGroup || group !in seenGroups) { "Atomic transaction group is not contiguous" }
                seenGroups.add(group)
                previousGroup = group
            } else {
                previousGroup = null
            }
        }
        return database.withTransaction {
            var applied = 0
            var skipped = 0
            var conflicted = 0
            var index = 0
            while (index < mutations.size) {
                val first = mutations[index]
                val groupKey = first.transactionId.ifEmpty { first.mutationId }
                var end = index + 1
                while (end < mutations.size && mutations[end].transactionId.ifEmpty { mutations[end].mutationId } == groupKey) {
                    end++
                }
                val group = mutations.subList(index, end)
                group.forEach { mutation -> require(mutation.ownerId == ownerId) { "Mutation owner mismatch" } }

                val rejection = validateTransactionGroup(ownerId, group)
                if (rejection == null) {
                    group.forEach { mutation ->
                        if (dao.processedMutation(mutation.mutationId) != null) {
                            skipped++
                            return@forEach
                        }
                        val accepted = when (mutation.operation) {
                            LocalMutationOperations.UPSERT -> applyRemoteUpsert(ownerId, mutation, nowMillis)
                            LocalMutationOperations.DELETE -> applyRemoteDelete(ownerId, mutation, nowMillis)
                            else -> false
                        }
                        if (!accepted) throw IllegalStateException("Validated sync transaction group could not be applied.")
                        applied++
                        dao.insertProcessedMutation(SyncProcessedMutationEntity(mutation.mutationId, ownerId, nowMillis))
                    }
                } else {
                    group.forEach { mutation ->
                        if (dao.processedMutation(mutation.mutationId) != null) {
                            skipped++
                            return@forEach
                        }
                        val reason = if (mutation.mutationId == rejection.first.mutationId) rejection.second else "TRANSACTION_GROUP_REJECTED"
                        val currentRevision = dao.getDocument(ownerId, mutation.collection, mutation.documentId)?.revision
                        recordConflictSuspended(ownerId, mutation, currentRevision, reason, nowMillis)
                        dao.getDocument(ownerId, mutation.collection, mutation.documentId)?.let {
                            dao.upsertDocument(it.copy(syncState = LocalSyncStates.CONFLICT))
                        }
                        conflicted++
                        dao.insertProcessedMutation(SyncProcessedMutationEntity(mutation.mutationId, ownerId, nowMillis))
                    }
                }
                index = end
            }
            val currentLamport = dao.syncState("$ownerId:lastLamport")?.value?.toLongOrNull() ?: 0L
            if (lamportHighWater > currentLamport) {
                putSyncStateLocked(ownerId, "lastLamport", lamportHighWater.toString())
            }
            LocalMutationApplyResult(applied, skipped, conflicted)
        }
    }

    private data class SimulatedDocument(
        val revision: Long,
        val payloadJson: String,
        val deleted: Boolean,
    )

    private fun baseStateMatches(current: SimulatedDocument, mutation: LocalMutationEntity): Boolean {
        if (current.revision != mutation.baseRevision) return false
        if (mutation.basePayloadHash.length != 64) return false
        return canonicalPayloadHash(current.payloadJson) == mutation.basePayloadHash
    }

    private suspend fun validateTransactionGroup(
        ownerId: String,
        group: List<LocalMutationEntity>,
    ): Pair<LocalMutationEntity, String>? {
        val overlay = mutableMapOf<Pair<String, String>, SimulatedDocument>()
        suspend fun currentFor(mutation: LocalMutationEntity): SimulatedDocument? {
            val key = mutation.collection to mutation.documentId
            overlay[key]?.let { return it }
            val current = dao.getDocument(ownerId, mutation.collection, mutation.documentId) ?: return null
            return SimulatedDocument(current.revision, current.payloadJson, current.deleted)
        }

        group.forEach { mutation ->
            if (dao.processedMutation(mutation.mutationId) != null) return@forEach
            when (mutation.operation) {
                LocalMutationOperations.UPSERT -> {
                    val payload = mutation.payloadJson ?: return mutation to "MISSING_PAYLOAD"
                    val payloadObject = JSONObject(payload)
                    requireValidPayload(payloadObject)
                    val current = currentFor(mutation)
                    val canApply = if (current == null) {
                        mutation.baseRevision == 0L
                    } else {
                        baseStateMatches(current, mutation)
                    }
                    if (canApply) {
                        overlay[mutation.collection to mutation.documentId] = SimulatedDocument(
                            revision = mutation.resultRevision,
                            payloadJson = payload,
                            deleted = false,
                        )
                    } else {
                        val identical = current != null && !current.deleted &&
                            LocalBackupJson.canonical(JSONObject(current.payloadJson)) == LocalBackupJson.canonical(payloadObject)
                        if (!identical) return mutation to "REVISION_MISMATCH"
                    }
                }
                LocalMutationOperations.DELETE -> {
                    val current = currentFor(mutation)
                    if (current == null && mutation.baseRevision == 0L) return@forEach
                    if (current == null || current.deleted || !baseStateMatches(current, mutation)) {
                        return mutation to "DELETE_REVISION_MISMATCH"
                    }
                    overlay[mutation.collection to mutation.documentId] = SimulatedDocument(
                        revision = mutation.resultRevision,
                        payloadJson = "{}",
                        deleted = true,
                    )
                }
                else -> return mutation to "UNKNOWN_OPERATION"
            }
        }
        return null
    }

    private suspend fun applyRemoteUpsert(ownerId: String, mutation: LocalMutationEntity, nowMillis: Long): Boolean {
        val payload = mutation.payloadJson ?: return false.also {
            recordConflictSuspended(ownerId, mutation, null, "MISSING_PAYLOAD", nowMillis)
        }
        val payloadObject = JSONObject(payload)
        requireValidPayload(payloadObject)
        val current = dao.getDocument(ownerId, mutation.collection, mutation.documentId)
        val canApply = if (current == null) {
            mutation.baseRevision == 0L
        } else {
            baseStateMatches(SimulatedDocument(current.revision, current.payloadJson, current.deleted), mutation)
        }
        if (!canApply && current != null && !current.deleted &&
            LocalBackupJson.canonical(JSONObject(current.payloadJson)) == LocalBackupJson.canonical(payloadObject)
        ) {
            if (current.syncState == LocalSyncStates.CONFLICT) {
                dao.upsertDocument(current.copy(syncState = LocalSyncStates.SYNCED))
            }
            return true
        }
        if (!canApply) {
            recordConflictSuspended(ownerId, mutation, current?.revision, "REVISION_MISMATCH", nowMillis)
            current?.let { dao.upsertDocument(it.copy(syncState = LocalSyncStates.CONFLICT)) }
            return false
        }
        val createdAt = current?.createdAtMillis ?: mutation.createdAtMillis
        val updatedAt = maxOf(mutation.createdAtMillis, createdAt, current?.updatedAtMillis ?: Long.MIN_VALUE)
        dao.upsertDocument(
            LocalDocumentEntity(
                ownerId = ownerId,
                collection = mutation.collection,
                documentId = mutation.documentId,
                payloadJson = payload,
                createdAtMillis = createdAt,
                updatedAtMillis = updatedAt,
                revision = mutation.resultRevision,
                syncState = LocalSyncStates.SYNCED,
                deleted = false,
            )
        )
        return true
    }

    private suspend fun applyRemoteDelete(ownerId: String, mutation: LocalMutationEntity, nowMillis: Long): Boolean {
        val current = dao.getDocument(ownerId, mutation.collection, mutation.documentId)
        if (current == null && mutation.baseRevision == 0L) return true
        if (current == null || current.deleted || !baseStateMatches(SimulatedDocument(current.revision, current.payloadJson, current.deleted), mutation)) {
            recordConflictSuspended(ownerId, mutation, current?.revision, "DELETE_REVISION_MISMATCH", nowMillis)
            current?.let { dao.upsertDocument(it.copy(syncState = LocalSyncStates.CONFLICT)) }
            return false
        }
        dao.upsertDocument(
            current.copy(
                payloadJson = "{}",
                updatedAtMillis = maxOf(mutation.createdAtMillis, current.createdAtMillis, current.updatedAtMillis),
                revision = mutation.resultRevision,
                syncState = LocalSyncStates.SYNCED,
                deleted = true,
            )
        )
        return true
    }

    private suspend fun recordConflictSuspended(
        ownerId: String,
        mutation: LocalMutationEntity,
        currentRevision: Long?,
        reason: String,
        nowMillis: Long,
    ) {
        dao.insertSyncConflict(
            SyncConflictEntity(
                ownerId = ownerId,
                collection = mutation.collection,
                documentId = mutation.documentId,
                mutationId = mutation.mutationId,
                operation = mutation.operation,
                remotePayloadJson = mutation.payloadJson,
                baseRevision = mutation.baseRevision,
                currentRevision = currentRevision,
                reason = reason,
                detectedAtMillis = nowMillis,
            )
        )
    }

    private suspend fun putSyncStateLocked(ownerId: String, key: String, value: String) {
        dao.putSyncState(SyncStateEntity("$ownerId:$key", value))
    }

    suspend fun acknowledgeMutation(mutationId: String) {
        validateDocumentId(mutationId)
        dao.acknowledgeMutation(mutationId)
    }

    suspend fun recordMutationFailure(mutationId: String, error: String?, nowMillis: Long = System.currentTimeMillis()) {
        validateDocumentId(mutationId)
        dao.recordMutationFailure(mutationId, nowMillis, error?.take(500))
    }

    companion object {
        const val MAX_TRANSACTION_WRITES = 100
        const val MAX_DOCUMENT_BYTES = 128 * 1024

        fun get(context: Context): LocalFinanceStore = LocalFinanceStore(LocalFinanceDatabase.get(context))

        fun newDocumentId(): String = UUID.randomUUID().toString().replace("-", "")

        private fun validateOwner(ownerId: String) {
            require(ownerId.matches(Regex("[a-zA-Z0-9_-]{3,128}"))) { "Invalid local owner id" }
        }

        private fun validateDocumentId(id: String) {
            require(id.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid local document id" }
        }

    }
}
