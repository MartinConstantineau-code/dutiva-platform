package com.example.data

import android.content.Context
import com.example.R
import com.google.firebase.Timestamp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.DocumentReference
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.Source
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import java.util.Date

internal class BackupRestoreConflictException(cause: Throwable) : Exception(cause)
private class BackupRecordMismatchException(message: String) : IllegalArgumentException(message)

internal data class BackupPreview(val backup: KindBudgetBackupPayload, val missing: Int, val existing: Int)

internal class BackupPartialRestoreException(
    val createdCount: Int,
    cause: Throwable
) : Exception(cause)

internal fun backupRestorePayload(record: BackupRecord, uid: String): Map<String, Any?> {
    val decoded = record.fields.mapValues { (key, value) ->
        when (key) {
            "createdAt", "updatedAt" -> Timestamp(Date((value as Number).toLong()))
            "occurredAtMillis", "targetDateMillis", "dueDayOfMonth", "trialEndMillis", "highestMilestonePct", "amountCents", "dateDay", "revision", "lastReconciledAtMillis", "nextDueAtMillis", "anchorDayOfMonth", "accountBalanceDeltaCents", "debtBalanceReductionCents", "statementClosedEpochDay", "statementDueEpochDay" ->
                (value as Number).toLong()
            "monthlyLimitCents", "targetAmountCents", "currentAmountCents", "originalBalanceCents", "currentBalanceCents",
            "minimumPaymentCents", "aprBasisPoints", "creditLimitCents", "balanceCents" -> (value as Number).toLong()
            else -> value
        }
    }
    // Firestore forecast create rules start recreated documents at revision 1; the original
    // edit token is harmless because a missing document has no concurrent version to protect.
    val normalized = if (record.collection == BackupCollection.FORECAST_EVENTS) decoded + ("revision" to 1L) else decoded
    return if (record.collection.registered) normalized else normalized + ("userId" to uid)
}

/** All restored documents must still pass the ordinary owner-only Firestore create rules. */
internal class FinanceBackupRepository(context: Context, private val uid: String) : KindBudgetBackupRepository {
    private val db = FirebaseFirestore.getInstance(context.applicationContext.getString(R.string.firestore_database_id))
    private fun checkOwner() { check(FirebaseAuth.getInstance().currentUser?.uid == uid) }
    private fun collection(path: String) = db.collection("users").document(uid).collection(path)

    private suspend fun confirmed(path: String): List<DocumentSnapshot> {
        checkOwner()
        val result = withTimeout(20_000) { collection(path).get(Source.SERVER).await() }
        check(!result.metadata.isFromCache && !result.metadata.hasPendingWrites()) { "Sync data before making a backup." }
        checkOwner()
        return result.documents
    }

    private suspend fun collectRows(): List<BackupRecord> {
        val rows = mutableListOf<BackupRecord>()
        for ((path, types) in BackupCollection.entries.groupBy { it.path }) {
            for (doc in confirmed(path)) {
                val type = if (types.size == 1) types.first() else when (doc.getString("recordType")) {
                    "account" -> BackupCollection.REGISTERED_ACCOUNTS
                    "entry" -> BackupCollection.REGISTERED_ENTRIES
                    "room" -> continue // contribution-room statements deliberately never restored
                    else -> error("Unknown registered record")
                }
                val source = requireNotNull(doc.data)
                val fields = source.filterKeys { it in type.allowedFields }.mapValues { (_, v) ->
                    if (v is Timestamp) v.toDate().time else v
                }.toMutableMap()
                // Canonicalize older field spellings used by earlier versions.
                if (type == BackupCollection.TRANSACTIONS) {
                    if ("isPreTaxIncome" !in fields) source["preTaxIncome"]?.let { fields["isPreTaxIncome"] = it }
                    if ("isTaxDeductible" !in fields) source["taxDeductible"]?.let { fields["isTaxDeductible"] = it }
                }
                if (type == BackupCollection.REMINDERS && "isFreeTrial" !in fields)
                    source["freeTrial"]?.let { fields["isFreeTrial"] = it }
                rows += BackupRecord(type, doc.id, fields).also { it.validate() }
                require(rows.size <= FinanceBackupCodec.MAX_RECORDS)
            }
        }
        checkOwner()
        return rows
    }

    override suspend fun collect(): FinanceBackup {
        // Sequential collection reads can straddle an atomic write. Verify a second pass
        // before exposing a backup snapshot; never export pending or changing data as final.
        val rows = collectRows()
        val verified = collectRows()
        require(rows.toSet() == verified.toSet()) { "Financial records changed during backup. Retry after they sync." }
        return FinanceBackup(uid, System.currentTimeMillis(), rows).also { it.validate() }
    }

    override suspend fun preview(backup: KindBudgetBackupPayload): BackupPreview {
        require(backup is FinanceBackup) { "Unsupported backup format." }
        return preview(backup)
    }

    suspend fun preview(backup: FinanceBackup): BackupPreview {
        checkOwner()
        backup.validate()
        require(backup.owner == uid) { "This backup belongs to a different account." }
        val existingSnapshots = existingSnapshots(backup)
        val existing = existingSnapshots.keys
        backup.records.forEach { row ->
            try {
                existingSnapshots[BackupRestorePlanner.key(row)]?.let { requireMatchingExisting(row, it) }
            } catch (e: BackupRecordMismatchException) { throw BackupRestoreConflictException(e) }
        }
        val components = runCatching { BackupRestorePlanner.components(backup.records) }.getOrElse {
            throw BackupRestoreConflictException(it)
        }
        try { BackupRestorePlanner.missingComponents(components, existing) }
        catch (e: IllegalArgumentException) { throw BackupRestoreConflictException(e) }
        return BackupPreview(backup, backup.records.size - existing.size, existing.size)
    }

    private suspend fun existingSnapshots(backup: FinanceBackup): Map<BackupRestorePlanner.Key, DocumentSnapshot> = buildMap {
        for ((path, records) in backup.records.groupBy { it.collection.path }) {
            val byId = confirmed(path).associateBy { it.id }
            records.forEach { row ->
                byId[row.id]?.let { put(BackupRestorePlanner.key(row), it) }
            }
        }
    }

    private suspend fun existingKeys(backup: FinanceBackup): Set<BackupRestorePlanner.Key> = existingSnapshots(backup).keys

    private fun snapshotMatchesBackup(row: BackupRecord, snapshot: DocumentSnapshot): Boolean {
        val payload = backupRestorePayload(row, uid)
        return payload.all { (key, value) ->
            val actual = snapshot.get(key)
            when {
                value is Timestamp && actual is Timestamp -> actual.toDate().time == value.toDate().time
                value is Number && actual is Number -> value.toDouble() == actual.toDouble()
                else -> actual == value
            }
        }
    }

    private fun requireMatchingExisting(row: BackupRecord, snapshot: DocumentSnapshot) {
        if (!snapshotMatchesBackup(row, snapshot)) {
            throw BackupRecordMismatchException(
                "An existing record differs from the backup. Restore will not overwrite it; reconcile ${row.collection.path}/${row.id} first."
            )
        }
    }

    /** Create missing IDs only; identical existing data is an idempotent skip. Conflicts are refused.
     * Registered accounts are committed before entries (rules require pre-existing accounts).
     * Clear the matching room check in the same transaction as each restored entry.
     * Earlier confirmed batches remain if a later one fails. Re-preview to resume safely.
     */
    override suspend fun restore(backup: KindBudgetBackupPayload): Int {
        require(backup is FinanceBackup) { "Unsupported backup format." }
        return restore(backup)
    }

    suspend fun restore(backup: FinanceBackup): Int {
        checkOwner()
        backup.validate()
        require(backup.owner == uid)
        val components = try {
            BackupRestorePlanner.missingComponents(BackupRestorePlanner.components(backup.records), existingKeys(backup))
        } catch (e: IllegalArgumentException) { throw BackupRestoreConflictException(e) }
        // Pack whole components, never split one account/debt snapshot across transactions.
        val batches = mutableListOf<MutableList<List<BackupRecord>>>()
        for (component in components) {
            val previous = batches.lastOrNull()
            if (previous == null || previous.sumOf { it.size } + component.size > BackupRestorePlanner.MAX_ATOMIC_ROWS) {
                batches.add(mutableListOf(component))
            } else previous.add(component)
        }
        val createdRefs = mutableListOf<DocumentReference>()
        try {
            for (batch in batches) {
                checkOwner()
                val added = withTimeout(45_000) {
                    db.runTransaction { tx ->
                        checkOwner()
                        val refs = batch.flatten().associateWith { collection(it.collection.path).document(it.id) }
                        val snapshots = refs.mapValues { tx.get(it.value) }
                        refs.forEach { (row, _) ->
                            snapshots.getValue(row).takeIf { it.exists() }?.let { requireMatchingExisting(row, it) }
                        }
                        val exists = snapshots.mapValues { it.value.exists() }
                        val missing = BackupRestorePlanner.missingComponents(batch, exists.filterValues { it }.keys.map(BackupRestorePlanner::key).toSet())
                        missing.flatten().map { row ->
                            val ref = refs.getValue(row)
                            tx.set(ref, backupRestorePayload(row,uid))
                            ref
                        }
                    }.await()
                }
                createdRefs.addAll(added)
            }
            for ((type, rows) in backup.records.filter { it.collection.registered }.groupBy { it.collection }.toSortedMap()) {
                val records = collection(type.path)
                for (chunk in rows.chunked(if (type == BackupCollection.REGISTERED_ENTRIES) 1 else 50)) {
                    checkOwner()
                    val addedRefs = withTimeout(30_000) {
                        db.runTransaction { tx ->
                            checkOwner()
                            val snapshots = chunk.associateWith { tx.get(records.document(it.id)) }
                            chunk.forEach { row ->
                                snapshots.getValue(row).takeIf { it.exists() }?.let { requireMatchingExisting(row, it) }
                            }
                            val missing = chunk.filter { !snapshots.getValue(it).exists() }
                            if (type == BackupCollection.REGISTERED_ENTRIES && missing.isNotEmpty()) {
                                val row = missing.single()
                                val account = tx.get(records.document(row.fields.getValue("accountId") as String))
                                require(account.getString("recordType") == "account" && account.getString("type") == row.fields["type"])
                                val room = records.document("room_" + row.fields["type"])
                                tx.get(room)
                                tx.delete(room)
                            }
                            missing.map { row ->
                                val ref = records.document(row.id)
                                tx.set(ref, backupRestorePayload(row, uid))
                                ref
                            }
                        }.await()
                    }
                    createdRefs.addAll(addedRefs)
                }
            }
            checkOwner()
            return createdRefs.size
        } catch (e: Exception) {
            if (e is CancellationException && e !is TimeoutCancellationException) throw e
            if (e.cause is BackupRecordMismatchException || e is BackupRecordMismatchException) throw BackupRestoreConflictException(e)
            if (createdRefs.isNotEmpty() || e is TimeoutCancellationException) {
                // Keep confirmed creates. A blind rollback could delete entries another device
                // edited after restore, and cannot reliably undo room invalidation.
                throw BackupPartialRestoreException(
                    createdCount = createdRefs.size,
                    cause = e
                )
            }
            throw e
        }
    }
}
