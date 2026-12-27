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
import com.example.data.UserProfile
import com.example.data.sync.DosyncCodec
import com.google.firebase.Timestamp
import java.security.MessageDigest
import java.util.Date
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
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
    @ColumnInfo(defaultValue = "") val resolutionOfMutationId: String = "",
    @ColumnInfo(defaultValue = "0") val resolutionLocalRevision: Long = 0L,
    @ColumnInfo(defaultValue = "") val resolutionLocalPayloadHash: String = "",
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
    @ColumnInfo(defaultValue = "0") val remoteResultRevision: Long = 0L,
    @ColumnInfo(defaultValue = "") val remoteTransactionId: String = "",
    @ColumnInfo(defaultValue = "") val syncVaultId: String = "",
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

    @Query("DELETE FROM local_documents WHERE ownerId = :ownerId AND collection = :collection AND documentId = :documentId")
    suspend fun hardDeleteDocument(ownerId: String, collection: String, documentId: String): Int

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

    @Query("SELECT * FROM sync_conflicts WHERE ownerId = :ownerId AND syncVaultId = :syncVaultId ORDER BY detectedAtMillis DESC")
    fun observeSyncConflicts(ownerId: String, syncVaultId: String): Flow<List<SyncConflictEntity>>

    @Query("SELECT * FROM sync_conflicts WHERE ownerId = :ownerId AND collection = :collection AND documentId = :documentId AND mutationId = :mutationId AND syncVaultId = :syncVaultId LIMIT 1")
    suspend fun syncConflict(ownerId: String, collection: String, documentId: String, mutationId: String, syncVaultId: String): SyncConflictEntity?

    @Query("SELECT * FROM sync_conflicts WHERE ownerId = :ownerId AND remoteTransactionId = :transactionId AND syncVaultId = :syncVaultId")
    suspend fun syncConflictsForTransaction(ownerId: String, transactionId: String, syncVaultId: String): List<SyncConflictEntity>

    @Query("SELECT * FROM sync_conflicts WHERE ownerId = :ownerId AND collection = :collection AND documentId = :documentId AND syncVaultId = :syncVaultId")
    suspend fun syncConflictsForDocument(ownerId: String, collection: String, documentId: String, syncVaultId: String): List<SyncConflictEntity>

    @Query("DELETE FROM sync_conflicts WHERE ownerId = :ownerId AND collection = :collection AND documentId = :documentId AND mutationId = :mutationId AND syncVaultId = :syncVaultId")
    suspend fun deleteSyncConflict(ownerId: String, collection: String, documentId: String, mutationId: String, syncVaultId: String)

    @Query("DELETE FROM sync_conflicts WHERE ownerId = :ownerId AND remoteTransactionId = :transactionId AND syncVaultId = :syncVaultId")
    suspend fun deleteSyncConflictsForTransaction(ownerId: String, transactionId: String, syncVaultId: String)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun putSyncState(row: SyncStateEntity)

    @Query("SELECT * FROM sync_state WHERE stateKey = :stateKey")
    suspend fun syncState(stateKey: String): SyncStateEntity?

    @Query("DELETE FROM sync_state WHERE stateKey = :stateKey")
    suspend fun deleteSyncState(stateKey: String)
}

@Database(
    entities = [
        LocalDocumentEntity::class,
        LocalMutationEntity::class,
        SyncProcessedMutationEntity::class,
        SyncConflictEntity::class,
        SyncStateEntity::class,
    ],
    version = 4,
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

        val MIGRATION_2_3 = object : Migration(2, 3) {
            override fun migrate(db: SupportSQLiteDatabase) {
                data class DocumentRow(
                    val ownerId: String,
                    val collection: String,
                    val documentId: String,
                    val payloadJson: String,
                    val deleted: Boolean,
                )
                val rows = mutableListOf<DocumentRow>()
                db.query("SELECT `ownerId`, `collection`, `documentId`, `payloadJson`, `deleted` FROM `local_documents`").use { cursor ->
                    while (cursor.moveToNext()) {
                        rows.add(DocumentRow(
                            ownerId = cursor.getString(0),
                            collection = cursor.getString(1),
                            documentId = cursor.getString(2),
                            payloadJson = cursor.getString(3),
                            deleted = cursor.getInt(4) != 0,
                        ))
                    }
                }
                var scanned = 0
                var rewritten = 0
                rows.forEach { row ->
                    if (row.deleted) return@forEach
                    scanned++
                    val migrated = LocalFinanceSerialization.canonicalPayloadJson(row.collection, row.payloadJson)
                    if (migrated != row.payloadJson) {
                        val update = db.compileStatement(
                            "UPDATE `local_documents` SET `payloadJson` = ? WHERE `ownerId` = ? AND `collection` = ? AND `documentId` = ?"
                        )
                        try {
                            update.bindString(1, migrated)
                            update.bindString(2, row.ownerId)
                            update.bindString(3, row.collection)
                            update.bindString(4, row.documentId)
                            require(update.executeUpdateDelete() == 1) { "Exact-cent payload migration row count mismatch" }
                        } finally {
                            update.close()
                        }
                        rewritten++
                    }
                }
                // The count is part of the transaction contract: every non-deleted document must have
                // been examined, and every rewrite must affect exactly one row. Pending mutation payloads
                // intentionally remain immutable legacy history; hash normalization keeps them valid and
                // receivers canonicalize them when applying.
                require(scanned == rows.count { !it.deleted }) { "Exact-cent payload migration scan count mismatch" }
                require(rewritten <= scanned) { "Exact-cent payload migration rewrite count mismatch" }
                val audit = JSONObject()
                    .put("scannedDocuments", scanned)
                    .put("rewrittenDocuments", rewritten)
                    .put("skippedTombstones", rows.size - scanned)
                    .toString()
                db.execSQL(
                    "INSERT OR REPLACE INTO `sync_state` (`stateKey`, `value`) VALUES (?, ?)",
                    arrayOf("migration:exactMoneyPayloadV2", audit),
                )
            }
        }

        val MIGRATION_3_4 = object : Migration(3, 4) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE `sync_conflicts` ADD COLUMN `remoteResultRevision` INTEGER NOT NULL DEFAULT 0")
                db.execSQL("ALTER TABLE `sync_conflicts` ADD COLUMN `remoteTransactionId` TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE `sync_conflicts` ADD COLUMN `syncVaultId` TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `resolutionOfMutationId` TEXT NOT NULL DEFAULT ''")
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `resolutionLocalRevision` INTEGER NOT NULL DEFAULT 0")
                db.execSQL("ALTER TABLE `local_mutations` ADD COLUMN `resolutionLocalPayloadHash` TEXT NOT NULL DEFAULT ''")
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
                        arrayOf(canonicalPayloadHash(row.collection, priorPayload), row.mutationId),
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
                .addMigrations(MIGRATION_1_2, MIGRATION_2_3, MIGRATION_3_4)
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

enum class SyncConflictResolution {
    KEEP_LOCAL,
    KEEP_REMOTE,
}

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
                basePayloadHash = existing?.payloadJson?.let { canonicalPayloadHash(collection, it) }.orEmpty(),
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
                basePayloadHash = canonicalPayloadHash(collection, existing.payloadJson),
                transactionId = transactionId,
                resultRevision = existing.revision + 1L,
            )
        )
        return true
    }
}

/**
 * Hash the financial/content payload while normalizing top-level `id`/`userId` ownership metadata.
 * The mutation key carries document identity, and dosync owner mapping normalizes ownership at the
 * vault boundary, so including device-specific values would make otherwise identical cross-device
 * payloads impossible to validate. Presence of those fields remains part of the canonical shape.
 */
internal fun canonicalPayloadHash(collection: String, payloadJson: String): String {
    val ownerIndependentPayload = JSONObject(payloadJson)
    if (ownerIndependentPayload.has("id")) ownerIndependentPayload.put("id", "<document-id>")
    if (ownerIndependentPayload.has("userId")) ownerIndependentPayload.put("userId", "<owner-id>")
    val canonical = LocalBackupJson.canonical(LocalFinanceSerialization.legacyHashPayload(collection, ownerIndependentPayload))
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
    private val localWriteMutex = Mutex()

    internal suspend fun <T> withLocalWriteExclusion(block: suspend () -> T): T = localWriteMutex.withLock { block() }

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
        require(limit in 1..10_001) { "Mutation batch must be 1..10001" }
        return dao.pendingMutations(ownerId, limit)
    }

    suspend fun backupDocuments(ownerId: String): List<LocalDocumentEntity> {
        validateOwner(ownerId)
        return database.withTransaction { dao.listAllDocuments(ownerId) }
    }

    /** Read-only preflight for snapshot installation; never discards or rewrites user data. */
    internal suspend fun canInstallSyncSnapshot(ownerId: String): Boolean {
        validateOwner(ownerId)
        return database.withTransaction {
            val documents = dao.listAllDocuments(ownerId)
            val pending = dao.pendingMutations(ownerId, 2)
            (documents.isEmpty() && pending.isEmpty()) || isUnpublishedSystemGeneratedProfileStateLocked(ownerId)
        }
    }

    /**
     * Prepares an empty joining device for a signed sync snapshot. Only the untouched,
     * unpublished system-generated onboarding profile may be discarded; user data never is.
     */
    internal suspend fun prepareForSyncSnapshotInstall(ownerId: String): Boolean {
        validateOwner(ownerId)
        return database.withTransaction {
            if (dao.listAllDocuments(ownerId).isEmpty() && dao.pendingMutations(ownerId, 1).isEmpty()) return@withTransaction true
            if (!discardUnpublishedSystemGeneratedProfileLocked(ownerId)) return@withTransaction false
            dao.listAllDocuments(ownerId).isEmpty() && dao.pendingMutations(ownerId, 1).isEmpty()
        }
    }

    /** Installs an authenticated sync checkpoint as already-synchronized state, without local outbox rows. */
    internal suspend fun installSyncSnapshotDocuments(ownerId: String, documents: List<LocalBackupDocument>) {
        validateOwner(ownerId)
        require(documents.size <= LocalFinanceBackupCodec.MAX_DOCUMENTS) { "Too many sync snapshot documents" }
        require(documents.map { it.collection to it.documentId }.toSet().size == documents.size) { "Duplicate sync snapshot document" }
        database.withTransaction {
            require(dao.listAllDocuments(ownerId).isEmpty()) { "Sync snapshot cannot overwrite existing local data" }
            require(dao.pendingMutations(ownerId, 1).isEmpty()) { "Sync snapshot cannot overwrite pending local operations" }
            documents.forEach { document ->
                document.validate()
                if (!document.deleted) {
                    LocalBackupPayloadValidator.validate(document.collection, document.documentId, ownerId, document.payloadJson)
                }
                dao.upsertDocument(LocalDocumentEntity(
                    ownerId = ownerId,
                    collection = document.collection,
                    documentId = document.documentId,
                    payloadJson = document.payloadJson,
                    createdAtMillis = document.createdAtMillis,
                    updatedAtMillis = document.updatedAtMillis,
                    revision = document.revision,
                    syncState = LocalSyncStates.SYNCED,
                    deleted = document.deleted,
                ))
            }
        }
    }

    /**
     * Removes only the untouched, unpublished system-created onboarding profile when a remote
     * profile lineage is imported. User-edited or multi-document state returns false so normal
     * conflict preservation applies.
     */
    suspend fun discardUnpublishedSystemGeneratedProfile(ownerId: String): Boolean {
        validateOwner(ownerId)
        return database.withTransaction { discardUnpublishedSystemGeneratedProfileLocked(ownerId) }
    }

    private suspend fun isUnpublishedSystemGeneratedProfileStateLocked(ownerId: String): Boolean {
        val documents = dao.listAllDocuments(ownerId)
        val document = documents.singleOrNull() ?: return false
        if (document.collection != LocalFinanceCollections.PROFILE ||
            document.documentId != ownerId ||
            document.deleted ||
            document.revision != 1L
        ) return false

        val mutation = dao.pendingMutations(ownerId, 2).singleOrNull() ?: return false
        if (mutation.ownerId != ownerId ||
            mutation.collection != LocalFinanceCollections.PROFILE ||
            mutation.documentId != ownerId ||
            mutation.operation != LocalMutationOperations.UPSERT ||
            mutation.baseRevision != 0L ||
            mutation.resultRevision != 1L ||
            mutation.payloadJson == null
        ) return false

        val documentPayload = JSONObject(document.payloadJson)
        val mutationPayload = JSONObject(mutation.payloadJson)
        if (LocalBackupJson.canonical(documentPayload) != LocalBackupJson.canonical(mutationPayload)) return false
        return isExactSystemGeneratedProfile(documentPayload, ownerId)
    }

    private suspend fun discardUnpublishedSystemGeneratedProfileLocked(ownerId: String): Boolean {
        if (!isUnpublishedSystemGeneratedProfileStateLocked(ownerId)) return false
        val mutation = dao.pendingMutations(ownerId, 2).singleOrNull() ?: return false
        check(dao.hardDeleteDocument(ownerId, LocalFinanceCollections.PROFILE, ownerId) == 1) {
            "Could not remove unpublished system-generated profile"
        }
        dao.acknowledgeMutation(mutation.mutationId)
        return true
    }

    private fun isExactSystemGeneratedProfile(payload: JSONObject, ownerId: String): Boolean {
        val createdAtMillis = payload.optLong("createdAtMillis")
        if (createdAtMillis <= 0L || createdAtMillis != payload.optLong("updatedAtMillis")) return false
        val normalized = JSONObject(payload.toString())
        normalized.put("displayName", "")
        normalized.put("createdAtMillis", 1L)
        normalized.put("updatedAtMillis", 1L)
        val timestamp = Timestamp(Date(1L))
        val expected = LocalFinanceSerialization.encodeProfile(UserProfile(
            id = ownerId,
            userId = ownerId,
            displayName = "",
            createdAt = timestamp,
            updatedAt = timestamp,
        ))
        return LocalBackupJson.canonical(normalized) == LocalBackupJson.canonical(expected)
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
        return withLocalWriteExclusion {
            database.withTransaction {
                block(LocalFinanceTransaction(dao, ownerId, nowMillis, randomMutationId()))
            }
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

    suspend fun syncStateValue(ownerId: String, key: String, syncVaultId: String? = null): String? {
        validateOwner(ownerId)
        val scopedKey = validatedSyncStateKey(key, syncVaultId)
        return dao.syncState("$ownerId:$scopedKey")?.value
    }

    suspend fun putSyncStateValues(ownerId: String, values: Map<String, String>, syncVaultId: String? = null) {
        validateOwner(ownerId)
        database.withTransaction {
            values.forEach { (key, value) ->
                require(value.length <= 256) { "Invalid sync state value" }
                val scopedKey = validatedSyncStateKey(key, syncVaultId)
                dao.putSyncState(SyncStateEntity("$ownerId:$scopedKey", value))
            }
        }
    }

    suspend fun deleteSyncStateValues(ownerId: String, keys: List<String>, syncVaultId: String? = null) {
        validateOwner(ownerId)
        database.withTransaction {
            keys.forEach { key ->
                val scopedKey = validatedSyncStateKey(key, syncVaultId)
                dao.deleteSyncState("$ownerId:$scopedKey")
            }
        }
    }

    private fun validatedSyncStateKey(key: String, syncVaultId: String?): String {
        val scopedKey = scopedSyncStateKey(key, syncVaultId)
        require(scopedKey.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{1,63}"))) { "Invalid sync state key" }
        return scopedKey
    }

    fun observeSyncConflicts(ownerId: String, syncVaultId: String? = null): Flow<List<SyncConflictEntity>> {
        validateOwner(ownerId)
        return dao.observeSyncConflicts(ownerId, normalizedSyncVaultId(syncVaultId))
    }

    fun observeSyncConflictCount(ownerId: String): Flow<Long> {
        validateOwner(ownerId)
        return dao.observeSyncConflictCount(ownerId)
    }

    suspend fun getAnyDocument(ownerId: String, collection: String, documentId: String): LocalDocumentEntity? {
        validateOwner(ownerId)
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        return dao.getDocument(ownerId, collection, documentId)
    }

    /**
     * Convert one reviewed fork into exact synchronization operations. Operations carry both
     * reviewed states so receivers can supersede either side without accepting unrelated edits;
     * every document final state in one remote transaction is resolved in one new atomic transaction.
     */
    suspend fun syncConflictCount(ownerId: String): Long {
        validateOwner(ownerId)
        return dao.syncConflictCount(ownerId)
    }

    suspend fun resolveSyncConflict(
        ownerId: String,
        collection: String,
        documentId: String,
        mutationId: String,
        resolution: SyncConflictResolution,
        syncVaultId: String? = null,
        nowMillis: Long = System.currentTimeMillis(),
    ): Boolean {
        validateOwner(ownerId)
        requireValidCollection(collection)
        requireValidDocumentId(documentId)
        val vaultId = normalizedSyncVaultId(syncVaultId)
        return withLocalWriteExclusion {
            database.withTransaction {
                val conflict = dao.syncConflict(ownerId, collection, documentId, mutationId, vaultId) ?: return@withTransaction false
                require(conflict.remoteResultRevision in 1L..999_999_999L) { "Conflict evidence cannot be resolved safely" }
                val conflicts = if (conflict.remoteTransactionId.isNotEmpty()) {
                    dao.syncConflictsForTransaction(ownerId, conflict.remoteTransactionId, vaultId)
                } else {
                    listOf(conflict)
                }
                require(conflicts.isNotEmpty() && conflicts.all { it.remoteTransactionId == conflict.remoteTransactionId }) {
                    "Atomic conflict evidence is inconsistent"
                }
                val resolutionRows = conflicts.groupBy { it.collection to it.documentId }
                    .map { (_, rows) -> rows.maxByOrNull { it.remoteResultRevision }!! }
                require(resolutionRows.size <= 10_000) { "Atomic conflict resolution exceeds the operation ceiling" }
                val keepRemote = resolution == SyncConflictResolution.KEEP_REMOTE
                val resolutionTransactionId = randomMutationId()
                var resolutionOperationBytes = 0L
                resolutionRows.sortedWith(compareBy<SyncConflictEntity> { it.collection }.thenBy { it.documentId }).forEach { row ->
                    require(row.remoteResultRevision in 1L..999_999_999L) { "Conflict evidence cannot be resolved safely" }
                    val remotePayloadJson = when (row.operation) {
                        LocalMutationOperations.UPSERT -> {
                            val payload = row.remotePayloadJson ?: throw IllegalArgumentException("Conflict evidence is missing the remote payload")
                            LocalFinanceSerialization.canonicalPayloadJson(row.collection, payload)
                        }
                        LocalMutationOperations.DELETE -> "{}"
                        else -> throw IllegalArgumentException("Conflict evidence has an unsupported operation")
                    }
                    val remotePayloadHash = canonicalPayloadHash(row.collection, remotePayloadJson)
                    val current = dao.getDocument(ownerId, row.collection, row.documentId)
                    val deleted = if (keepRemote) {
                        row.operation == LocalMutationOperations.DELETE
                    } else {
                        current?.deleted ?: true
                    }
                    val resolvedPayloadJson = if (deleted) {
                        "{}"
                    } else if (keepRemote) {
                        remotePayloadJson
                    } else {
                        val payload = current?.takeUnless { it.deleted }?.payloadJson
                            ?: throw IllegalStateException("The local version is not available for resolution")
                        LocalFinanceSerialization.canonicalPayloadJson(row.collection, payload)
                    }
                    val resolvedRevision = row.remoteResultRevision + 1L
                    val createdAt = current?.createdAtMillis ?: row.detectedAtMillis
                    val updatedAt = maxOf(nowMillis, current?.updatedAtMillis ?: Long.MIN_VALUE, row.detectedAtMillis, createdAt)
                    dao.upsertDocument(LocalDocumentEntity(
                        ownerId = ownerId,
                        collection = row.collection,
                        documentId = row.documentId,
                        payloadJson = resolvedPayloadJson,
                        createdAtMillis = createdAt,
                        updatedAtMillis = updatedAt,
                        revision = resolvedRevision,
                        syncState = LocalSyncStates.PENDING_SYNC,
                        deleted = deleted,
                    ))
                    val mutation = LocalMutationEntity(
                        mutationId = randomMutationId(),
                        ownerId = ownerId,
                        collection = row.collection,
                        documentId = row.documentId,
                        operation = if (deleted) LocalMutationOperations.DELETE else LocalMutationOperations.UPSERT,
                        payloadJson = if (deleted) null else resolvedPayloadJson,
                        baseRevision = row.remoteResultRevision,
                        createdAtMillis = nowMillis,
                        basePayloadHash = remotePayloadHash,
                        transactionId = resolutionTransactionId,
                        resultRevision = resolvedRevision,
                        resolutionOfMutationId = row.mutationId,
                        resolutionLocalRevision = current?.revision ?: 0L,
                        resolutionLocalPayloadHash = current?.let { documentStateHash(row.collection, it) }.orEmpty(),
                    )
                    resolutionOperationBytes += DosyncCodec.serializedOperationBytes(mutation).toLong()
                    require(resolutionOperationBytes <= DosyncCodec.MAX_ATOMIC_GROUP_PLAINTEXT_BYTES) {
                        "Atomic conflict resolution exceeds the plaintext ceiling"
                    }
                    dao.insertMutation(mutation)
                }
                if (conflict.remoteTransactionId.isNotEmpty()) {
                    dao.deleteSyncConflictsForTransaction(ownerId, conflict.remoteTransactionId, vaultId)
                } else {
                    dao.deleteSyncConflict(ownerId, conflict.collection, conflict.documentId, conflict.mutationId, vaultId)
                }
                true
            }
        }
    }

    suspend fun observedSyncHead(ownerId: String, deviceId: String, syncVaultId: String? = null): Pair<Long, String?>? {
        validateOwner(ownerId)
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        val sequenceKey = scopedSyncStateKey("syncHead_${deviceId}_sequence", syncVaultId)
        val batchKey = scopedSyncStateKey("syncHead_${deviceId}_batchId", syncVaultId)
        val sequence = dao.syncState("$ownerId:$sequenceKey")?.value?.toLongOrNull() ?: return null
        val batchId = dao.syncState("$ownerId:$batchKey")?.value
        return sequence to batchId
    }

    suspend fun recordObservedSyncHeads(ownerId: String, heads: Map<String, Pair<Long, String>>, syncVaultId: String? = null) {
        validateOwner(ownerId)
        database.withTransaction {
            heads.forEach { (deviceId, head) ->
                require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
                val sequenceKey = scopedSyncStateKey("syncHead_${deviceId}_sequence", syncVaultId)
                val batchKey = scopedSyncStateKey("syncHead_${deviceId}_batchId", syncVaultId)
                dao.putSyncState(SyncStateEntity("$ownerId:$sequenceKey", head.first.toString()))
                dao.putSyncState(SyncStateEntity("$ownerId:$batchKey", head.second))
            }
        }
    }

    suspend fun markMutationsPublished(
        ownerId: String,
        mutations: List<LocalMutationEntity>,
        lamport: Long,
        batchId: String,
        deviceId: String,
        syncVaultId: String? = null,
        nowMillis: Long = System.currentTimeMillis(),
    ) {
        validateOwner(ownerId)
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        require(lamport > 0L) { "Invalid lamport clock" }
        database.withTransaction {
            mutations.forEach { mutation ->
                require(mutation.ownerId == ownerId) { "Mutation owner mismatch" }
                dao.insertProcessedMutation(SyncProcessedMutationEntity(mutation.mutationId, ownerId, nowMillis))
                dao.acknowledgeMutation(mutation.mutationId)
            }
            putSyncStateLocked(ownerId, scopedSyncStateKey("lastLamport", syncVaultId), lamport.toString())
            putSyncStateLocked(ownerId, scopedSyncStateKey("parentBatchId", syncVaultId), batchId)
            putSyncStateLocked(ownerId, scopedSyncStateKey("parentDeviceId", syncVaultId), deviceId)
        }
    }

    suspend fun applyRemoteMutations(
        ownerId: String,
        mutations: List<LocalMutationEntity>,
        lamportHighWater: Long,
        syncVaultId: String? = null,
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
            val importsProfileLineage = mutations.any {
                it.operation == LocalMutationOperations.UPSERT &&
                    it.collection == LocalFinanceCollections.PROFILE &&
                    it.documentId == ownerId &&
                    it.baseRevision == 0L &&
                    it.payloadJson != null
            }
            if (importsProfileLineage) {
                discardUnpublishedSystemGeneratedProfileLocked(ownerId)
            }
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
                            LocalMutationOperations.UPSERT -> applyRemoteUpsert(ownerId, mutation, nowMillis, syncVaultId, group)
                            LocalMutationOperations.DELETE -> applyRemoteDelete(ownerId, mutation, nowMillis, syncVaultId, group)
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
                        recordConflictSuspended(ownerId, mutation, currentRevision, reason, nowMillis, syncVaultId)
                        dao.getDocument(ownerId, mutation.collection, mutation.documentId)?.let {
                            dao.upsertDocument(it.copy(syncState = LocalSyncStates.CONFLICT))
                        }
                        conflicted++
                        dao.insertProcessedMutation(SyncProcessedMutationEntity(mutation.mutationId, ownerId, nowMillis))
                    }
                }
                index = end
            }
            val lamportKey = scopedSyncStateKey("lastLamport", syncVaultId)
            val currentLamport = dao.syncState("$ownerId:$lamportKey")?.value?.toLongOrNull() ?: 0L
            if (lamportHighWater > currentLamport) {
                putSyncStateLocked(ownerId, lamportKey, lamportHighWater.toString())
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
        return canonicalPayloadHash(mutation.collection, current.payloadJson) == mutation.basePayloadHash
    }


    private suspend fun resolutionLocalStateMatches(current: SimulatedDocument?, mutation: LocalMutationEntity): Boolean {
        if (mutation.resolutionOfMutationId.isEmpty()) return false
        if (dao.processedMutation(mutation.resolutionOfMutationId) == null) return false
        if (current == null) {
            return mutation.resolutionLocalRevision == 0L && mutation.resolutionLocalPayloadHash.isEmpty()
        }
        return current.revision == mutation.resolutionLocalRevision &&
            documentStateHash(mutation.collection, current) == mutation.resolutionLocalPayloadHash
    }

    private fun documentStateHash(collection: String, current: SimulatedDocument): String =
        if (current.deleted) canonicalPayloadHash(collection, "{}") else canonicalPayloadHash(collection, current.payloadJson)

    private fun documentStateHash(collection: String, current: LocalDocumentEntity): String =
        if (current.deleted) canonicalPayloadHash(collection, "{}") else canonicalPayloadHash(collection, current.payloadJson)

    private suspend fun mutationBaseOrResolutionMatches(current: SimulatedDocument?, mutation: LocalMutationEntity): Boolean {
        if (current == null) {
            return mutation.baseRevision == 0L || resolutionLocalStateMatches(null, mutation)
        }
        return baseStateMatches(current, mutation) || resolutionLocalStateMatches(current, mutation)
    }


    private suspend fun deleteMutationMatches(current: SimulatedDocument?, mutation: LocalMutationEntity): Boolean {
        if (!mutationBaseOrResolutionMatches(current, mutation)) return false
        if (current?.deleted == true) return mutation.resolutionOfMutationId.isNotEmpty()
        return true
    }

    private suspend fun clearResolvedConflicts(
        ownerId: String,
        mutation: LocalMutationEntity,
        syncVaultId: String?,
        resolutionGroup: List<LocalMutationEntity>,
    ) {
        if (mutation.resolutionOfMutationId.isEmpty()) return
        val vaultId = normalizedSyncVaultId(syncVaultId)
        val directConflict = dao.syncConflict(ownerId, mutation.collection, mutation.documentId, mutation.resolutionOfMutationId, vaultId)
        if (directConflict != null) {
            deleteResolvedConflictEvidence(ownerId, directConflict, vaultId)
            return
        }
        val resolvedConflict = dao.syncConflictsForDocument(ownerId, mutation.collection, mutation.documentId, vaultId)
            .firstOrNull { row ->
                row.remoteResultRevision == mutation.resolutionLocalRevision &&
                    conflictRemoteStateHash(row) == mutation.resolutionLocalPayloadHash
            } ?: return
        if (resolvedConflict.remoteTransactionId.isEmpty()) {
            dao.deleteSyncConflict(ownerId, resolvedConflict.collection, resolvedConflict.documentId, resolvedConflict.mutationId, vaultId)
            return
        }

        val transactionRows = dao.syncConflictsForTransaction(ownerId, resolvedConflict.remoteTransactionId, vaultId)
        val finalRows = transactionRows.groupBy { it.collection to it.documentId }
            .map { (_, rows) -> rows.maxByOrNull { it.remoteResultRevision }!! }
        val resolutionStates = resolutionGroup
            .filter { it.resolutionOfMutationId.isNotEmpty() }
            .associateBy(
                { it.collection to it.documentId },
                { it.resolutionLocalRevision to it.resolutionLocalPayloadHash },
            )
        val fullySuperseded = finalRows.all { row ->
            val localState = resolutionStates[row.collection to row.documentId]
            localState != null &&
                row.remoteResultRevision == localState.first &&
                conflictRemoteStateHash(row) == localState.second
        }
        if (fullySuperseded) deleteResolvedConflictEvidence(ownerId, resolvedConflict, vaultId)
    }

    private suspend fun deleteResolvedConflictEvidence(ownerId: String, conflict: SyncConflictEntity, syncVaultId: String) {
        if (conflict.remoteTransactionId.isNotEmpty()) {
            dao.deleteSyncConflictsForTransaction(ownerId, conflict.remoteTransactionId, syncVaultId)
        } else {
            dao.deleteSyncConflict(ownerId, conflict.collection, conflict.documentId, conflict.mutationId, syncVaultId)
        }
    }

    private fun conflictRemoteStateHash(conflict: SyncConflictEntity): String {
        val payload = when (conflict.operation) {
            LocalMutationOperations.UPSERT -> conflict.remotePayloadJson?.let {
                LocalFinanceSerialization.canonicalPayloadJson(conflict.collection, it)
            } ?: return ""
            LocalMutationOperations.DELETE -> "{}"
            else -> return ""
        }
        return canonicalPayloadHash(conflict.collection, payload)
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
                    val canApply = mutationBaseOrResolutionMatches(current, mutation)
                    val identical = current != null && !current.deleted &&
                        LocalFinanceSerialization.canonicalPayloadJson(mutation.collection, current.payloadJson) ==
                        LocalFinanceSerialization.canonicalPayloadJson(mutation.collection, payload)
                    val resolutionPayloadMatches = identical && mutation.resolutionOfMutationId.isNotEmpty() &&
                        mutation.resultRevision > current.revision
                    if (canApply || resolutionPayloadMatches) {
                        overlay[mutation.collection to mutation.documentId] = SimulatedDocument(
                            revision = mutation.resultRevision,
                            payloadJson = payload,
                            deleted = false,
                        )
                    } else if (!identical) {
                        return mutation to "REVISION_MISMATCH"
                    }
                }
                LocalMutationOperations.DELETE -> {
                    val current = currentFor(mutation)
                    if (current == null && mutation.baseRevision == 0L) return@forEach
                    if (!deleteMutationMatches(current, mutation)) {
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

    private suspend fun applyRemoteUpsert(
        ownerId: String,
        mutation: LocalMutationEntity,
        nowMillis: Long,
        syncVaultId: String?,
        resolutionGroup: List<LocalMutationEntity>,
    ): Boolean {
        val payload = mutation.payloadJson ?: return false.also {
            recordConflictSuspended(ownerId, mutation, null, "MISSING_PAYLOAD", nowMillis, syncVaultId)
        }
        val payloadObject = JSONObject(payload)
        requireValidPayload(payloadObject)
        val canonicalPayloadJson = LocalFinanceSerialization.canonicalPayloadJson(mutation.collection, payload)
        val storedPayloadJson = canonicalPayloadJson
        val current = dao.getDocument(ownerId, mutation.collection, mutation.documentId)
        var canApply = mutationBaseOrResolutionMatches(current?.let { SimulatedDocument(it.revision, it.payloadJson, it.deleted) }, mutation)
        val identicalPayload = current != null && !current.deleted &&
            LocalFinanceSerialization.canonicalPayloadJson(mutation.collection, current.payloadJson) == canonicalPayloadJson
        if (!canApply && identicalPayload && mutation.resolutionOfMutationId.isNotEmpty() &&
            mutation.resultRevision > current.revision
        ) {
            canApply = true
        }
        if (!canApply && identicalPayload) {
            if (current.syncState == LocalSyncStates.CONFLICT) {
                dao.upsertDocument(current.copy(syncState = LocalSyncStates.SYNCED))
            }
            clearResolvedConflicts(ownerId, mutation, syncVaultId, resolutionGroup)
            return true
        }
        if (!canApply) {
            recordConflictSuspended(ownerId, mutation, current?.revision, "REVISION_MISMATCH", nowMillis, syncVaultId)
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
                payloadJson = storedPayloadJson,
                createdAtMillis = createdAt,
                updatedAtMillis = updatedAt,
                revision = mutation.resultRevision,
                syncState = LocalSyncStates.SYNCED,
                deleted = false,
            )
        )
        clearResolvedConflicts(ownerId, mutation, syncVaultId, resolutionGroup)
        return true
    }

    private suspend fun applyRemoteDelete(
        ownerId: String,
        mutation: LocalMutationEntity,
        nowMillis: Long,
        syncVaultId: String?,
        resolutionGroup: List<LocalMutationEntity>,
    ): Boolean {
        val current = dao.getDocument(ownerId, mutation.collection, mutation.documentId)
        if (current == null && mutation.baseRevision == 0L) return true
        val simulated = current?.let { SimulatedDocument(it.revision, it.payloadJson, it.deleted) }
        if (!deleteMutationMatches(simulated, mutation)) {
            recordConflictSuspended(ownerId, mutation, current?.revision, "DELETE_REVISION_MISMATCH", nowMillis, syncVaultId)
            current?.let { dao.upsertDocument(it.copy(syncState = LocalSyncStates.CONFLICT)) }
            return false
        }
        if (current == null) {
            dao.upsertDocument(LocalDocumentEntity(
                ownerId = ownerId,
                collection = mutation.collection,
                documentId = mutation.documentId,
                payloadJson = "{}",
                createdAtMillis = mutation.createdAtMillis,
                updatedAtMillis = mutation.createdAtMillis,
                revision = mutation.resultRevision,
                syncState = LocalSyncStates.SYNCED,
                deleted = true,
            ))
        } else {
            dao.upsertDocument(
                current.copy(
                    payloadJson = "{}",
                    updatedAtMillis = maxOf(mutation.createdAtMillis, current.createdAtMillis, current.updatedAtMillis),
                    revision = mutation.resultRevision,
                    syncState = LocalSyncStates.SYNCED,
                    deleted = true,
                )
            )
        }
        clearResolvedConflicts(ownerId, mutation, syncVaultId, resolutionGroup)
        return true
    }

    private suspend fun recordConflictSuspended(
        ownerId: String,
        mutation: LocalMutationEntity,
        currentRevision: Long?,
        reason: String,
        nowMillis: Long,
        syncVaultId: String? = null,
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
                remoteResultRevision = mutation.resultRevision,
                remoteTransactionId = mutation.transactionId,
                syncVaultId = normalizedSyncVaultId(syncVaultId),
                reason = reason,
                detectedAtMillis = nowMillis,
            )
        )
    }

    private fun normalizedSyncVaultId(syncVaultId: String?): String {
        if (syncVaultId.isNullOrEmpty()) return ""
        require(syncVaultId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync vault id" }
        return syncVaultId
    }

    private fun scopedSyncStateKey(key: String, syncVaultId: String?): String {
        if (syncVaultId == null) return key
        require(syncVaultId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync vault id" }
        return key + "_vault_" + syncVaultId.removePrefix("sync_")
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
