package com.example.data.local

import android.content.Context
import com.example.data.BackupPreview
import com.example.data.BackupRestoreConflictException
import com.example.data.KindBudgetBackupPayload
import com.example.data.KindBudgetBackupRepository
import org.json.JSONObject

/**
 * Portable backup service for the encrypted local-first store.
 *
 * The backup intentionally captures documents rather than mutation history. Restore recreates one
 * idempotent sync mutation per document, so a fresh device can later publish the restored final
 * state without depending on Dutiva infrastructure or replaying superseded writes.
 */
internal class LocalFinanceBackupRepository(
    context: Context,
    private val ownerId: String,
    private val store: LocalFinanceStore = LocalFinanceStore.get(context),
) : KindBudgetBackupRepository {
    override suspend fun collect(): LocalFinanceBackup {
        val documents = store.backupDocuments(ownerId).map { entity ->
            LocalBackupDocument(
                collection = entity.collection,
                documentId = entity.documentId,
                payloadJson = entity.payloadJson,
                createdAtMillis = entity.createdAtMillis,
                updatedAtMillis = entity.updatedAtMillis,
                revision = entity.revision,
                deleted = entity.deleted,
            )
        }
        return LocalFinanceBackup(ownerId, System.currentTimeMillis(), documents).also { it.validate() }
    }

    override suspend fun preview(backup: KindBudgetBackupPayload): BackupPreview {
        require(backup is LocalFinanceBackup) { "Unsupported backup format." }
        backup.validate()
        val existing = store.backupDocuments(ownerId).associateBy { it.collection to it.documentId }
        val mappedDocuments = backup.documents.map { mapDocument(backup.owner, ownerId, it) }.sortedWith(restorationOrder)
        require(mappedDocuments.map { it.collection to it.documentId }.toSet().size == mappedDocuments.size) {
            "Backup owner mapping would merge two documents."
        }
        var missing = 0
        var identical = 0
        mappedDocuments.forEach { document ->
            val current = existing[document.collection to document.documentId]
            when {
                current == null -> missing += 1
                sameRestoredContent(current, document) -> identical += 1
                else -> throw conflict(document.collection, document.documentId)
            }
        }
        return BackupPreview(backup, missing, identical)
    }

    override suspend fun restore(backup: KindBudgetBackupPayload): Int {
        require(backup is LocalFinanceBackup) { "Unsupported backup format." }
        backup.validate()
        return store.transact(ownerId) { tx ->
            val mapped = backup.documents.map { mapDocument(backup.owner, ownerId, it) }.sortedWith(restorationOrder)
            require(mapped.map { it.collection to it.documentId }.toSet().size == mapped.size) {
                "Backup owner mapping would merge two documents."
            }
            val existing = mapped.associate { mappedDocument ->
                val key = mappedDocument.collection to mappedDocument.documentId
                key to tx.getAnyDocument(mappedDocument.collection, mappedDocument.documentId)
            }
            mapped.forEach { mappedDocument ->
                val current = existing[mappedDocument.collection to mappedDocument.documentId]
                if (current != null && !sameRestoredContent(current, mappedDocument)) {
                    throw conflict(mappedDocument.collection, mappedDocument.documentId)
                }
            }
            var created = 0
            mapped.forEach { mappedDocument ->
                if (existing[mappedDocument.collection to mappedDocument.documentId] == null) {
                    tx.restoreDocument(
                        collection = mappedDocument.collection,
                        documentId = mappedDocument.documentId,
                        payload = JSONObject(mappedDocument.payloadJson),
                        createdAtMillis = mappedDocument.createdAtMillis,
                        updatedAtMillis = mappedDocument.updatedAtMillis,
                        revision = mappedDocument.revision,
                        deleted = mappedDocument.deleted,
                    )
                    created += 1
                }
            }
            created
        }
    }

    private val restorationOrder = compareBy<LocalBackupDocument> { document ->
        when (document.collection) {
            LocalFinanceCollections.PROFILE -> 0
            LocalFinanceCollections.CASH_ACCOUNTS -> 10
            LocalFinanceCollections.DEBTS -> 20
            LocalFinanceCollections.BUDGETS -> 30
            LocalFinanceCollections.RECURRING_RULES -> 40
            LocalFinanceCollections.TRANSACTIONS -> 50
            "registeredFinance" -> 60
            else -> 70
        }
    }.thenBy { document ->
        if (document.collection != "registeredFinance") 0 else when (JSONObject(document.payloadJson).optString("recordType")) {
            "account" -> 0
            "entry" -> 1
            else -> 2
        }
    }.thenBy { it.collection }.thenBy { it.documentId }

    private fun mapDocument(sourceOwner: String, targetOwner: String, document: LocalBackupDocument): LocalBackupDocument {
        val payload = JSONObject(document.payloadJson)
        for (key in listOf("id", "userId")) {
            if (payload.optString(key) == sourceOwner) payload.put(key, targetOwner)
        }
        return document.copy(
            documentId = if (document.documentId == sourceOwner) targetOwner else document.documentId,
            payloadJson = payload.toString(),
        )
    }

    private fun sameRestoredContent(existing: LocalDocumentEntity, restored: LocalBackupDocument): Boolean {
        if (existing.deleted != restored.deleted) return false
        if (existing.deleted && restored.deleted) return true
        return LocalBackupJson.canonical(JSONObject(existing.payloadJson)) == LocalBackupJson.canonical(JSONObject(restored.payloadJson))
    }

    private fun conflict(collection: String, documentId: String): BackupRestoreConflictException =
        BackupRestoreConflictException(
            IllegalArgumentException(
                "An existing local record differs from the backup. Restore will not overwrite it; reconcile $collection/$documentId first."
            )
        )
}
