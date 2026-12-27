package com.example.data.sync

import com.example.data.local.LocalBackupDocument
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalMutationEntity
import java.security.MessageDigest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

internal data class DosyncPublishResult(
    val batchId: String,
    val operationCount: Int,
    val batchCount: Int = 1,
)

internal data class DosyncPullResult(
    val batchesRead: Int,
    val applied: Int,
    val skippedDuplicates: Int,
    val conflicts: Int,
)

internal data class DosyncCycleResult(
    val pull: DosyncPullResult,
    val publish: DosyncPublishResult?,
)

internal data class DosyncCompactionResult(
    val snapshotId: String,
    val documentCount: Int,
    val coverageDeviceCount: Int,
    val deletedBatchCount: Int,
    val pendingAcknowledgementCount: Int,
)

/**
 * KindBudget implementation of the dosync/1 foundation: immutable encrypted operation batches,
 * per-device heads, deterministic retry, and conflict-preserving remote application.
 */
internal class DosyncEngine(
    private val store: LocalFinanceStore,
    private val transport: SyncObjectTransport,
    private val vaultKey: ByteArray,
    private val deviceId: String,
    vaultOwnerId: String? = null,
    private val deviceIdentity: DosyncDeviceIdentity,
    private val deviceLabel: String = "",
) {
    init {
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        require(deviceIdentity.deviceId == deviceId) { "Sync device identity mismatch" }
        require(vaultKey.size == DosyncCrypto.VAULT_KEY_BYTES) { "Invalid sync vault key" }
        require(vaultOwnerId == null || vaultOwnerId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync owner id" }
    }

    suspend fun initializeVault() = withContext(Dispatchers.IO) {
        val expected = DOSYNC_PROTOCOL.toByteArray(Charsets.US_ASCII)
        when (val existing = transport.read(PROTOCOL_PATH)) {
            null -> {
                transport.writeIfAbsent(PROTOCOL_PATH, expected)
                val raced = transport.read(PROTOCOL_PATH)
                require(raced != null && raced.contentEquals(expected)) { "Sync vault protocol is unsupported" }
            }
            else -> require(existing.contentEquals(expected)) { "Sync vault protocol is unsupported" }
        }
    }

    private val publishMutex = Mutex()
    private val sharedOwnerId = vaultOwnerId ?: DosyncOwnerMapping.sharedOwnerId(vaultKey)

    suspend fun publish(ownerId: String): DosyncPublishResult? = publishMutex.withLock {
        withContext(Dispatchers.IO) {
        initializeVault()
        ensureDeviceRegistered()
        val registry = readDeviceRegistry()
        requireDeviceActive(registry)
        recordObservedDeviceKeys(ownerId, registry)
        var pending = store.pendingMutations(ownerId, PUBLISH_MAX_OPERATIONS + 1)
        if (pending.isEmpty()) return@withContext null
        var sharedPending = pending.map { DosyncOwnerMapping.mapMutation(it, ownerId, sharedOwnerId) }
        var firstGroupEnd = firstTransactionGroupEnd(sharedPending)
        if (sharedPending.first().transactionId.isNotEmpty() &&
            firstGroupEnd == pending.size &&
            pending.size == PUBLISH_MAX_OPERATIONS + 1
        ) {
            pending = store.pendingMutations(ownerId, ATOMIC_GROUP_PUBLISH_LIMIT)
            sharedPending = pending.map { DosyncOwnerMapping.mapMutation(it, ownerId, sharedOwnerId) }
            firstGroupEnd = firstTransactionGroupEnd(sharedPending)
            require(!(firstGroupEnd == pending.size && pending.size == ATOMIC_GROUP_PUBLISH_LIMIT)) {
                "Sync transaction group exceeds the atomic operation ceiling"
            }
        }
        require(firstGroupEnd <= DosyncCodec.MAX_ATOMIC_GROUP_OPERATIONS) {
            "Sync transaction group exceeds the atomic operation ceiling"
        }

        val currentHead = readOwnHead()
        val localLamport = store.syncStateValue(ownerId, "lastLamport", sharedOwnerId)?.toLongOrNull() ?: 0L
        val storedParentBatchId = store.syncStateValue(ownerId, "parentBatchId", sharedOwnerId)
        val storedParentDeviceId = store.syncStateValue(ownerId, "parentDeviceId", sharedOwnerId)
        val durableParent = storedParentBatchId.takeIf { storedParentDeviceId == deviceId }
        val parent = currentHead?.batchId ?: durableParent
        val lamport = maxOf(localLamport, currentHead?.lamport ?: 0L) + 1L
        val firstTransactionId = sharedPending.first().transactionId
        if (firstTransactionId.isNotEmpty()) {
            val localGroup = pending.subList(0, firstGroupEnd)
            val sharedGroup = sharedPending.subList(0, firstGroupEnd)
            val oneBatch = buildBatch(sharedGroup, parent, lamport)
            val fitsOneBatch = firstGroupEnd <= PUBLISH_MAX_OPERATIONS &&
                DosyncCodec.serializedSizeUpperBound(oneBatch) <= DosyncCodec.MAX_BATCH_JSON_CHARS &&
                DosyncCodec.encodeBatch(oneBatch).size <= PUBLISH_PLAINTEXT_BUDGET_BYTES
            if (!fitsOneBatch) {
                return@withContext publishAtomicGroup(
                    ownerId = ownerId,
                    localGroup = localGroup,
                    sharedGroup = sharedGroup,
                    durableParent = durableParent,
                    localLamport = localLamport,
                    currentHead = currentHead,
                )
            }
        }

        var end = minOf(pending.size, PUBLISH_MAX_OPERATIONS)
        var mutations: List<LocalMutationEntity>
        var sharedMutations: List<LocalMutationEntity>
        var batch: DosyncBatch
        var plaintext: ByteArray
        while (true) {
            end = trimToCompleteTransactionGroups(sharedPending, end)
            if (end == 0) end = firstGroupEnd
            mutations = pending.subList(0, end)
            sharedMutations = sharedPending.subList(0, end)
            batch = buildBatch(sharedMutations, parent, lamport)
            if (DosyncCodec.serializedSizeUpperBound(batch) <= DosyncCodec.MAX_BATCH_JSON_CHARS) {
                plaintext = DosyncCodec.encodeBatch(batch)
                if (plaintext.size <= PUBLISH_PLAINTEXT_BUDGET_BYTES) break
            }
            require(end > 1) { "Sync transaction group is too large for one operation batch" }
            end = (end / 2).coerceAtLeast(1)
        }
        writeImmutableBatch(batch, plaintext)

        val head = writeHead(batch, System.currentTimeMillis())
        store.recordObservedSyncHeads(ownerId, mapOf(deviceId to (head.sequence to head.batchId)), sharedOwnerId)
        store.markMutationsPublished(ownerId, mutations, lamport, batch.batchId, deviceId, sharedOwnerId)
        DosyncPublishResult(batch.batchId, mutations.size)
        }
    }

    private suspend fun publishAtomicGroup(
        ownerId: String,
        localGroup: List<LocalMutationEntity>,
        sharedGroup: List<LocalMutationEntity>,
        durableParent: String?,
        localLamport: Long,
        currentHead: DosyncHead?,
    ): DosyncPublishResult {
        val operationBytes = sharedGroup.sumOf { DosyncCodec.serializedOperationBytes(it).toLong() }
        require(sharedGroup.size <= DosyncCodec.MAX_ATOMIC_GROUP_OPERATIONS) {
            "Sync transaction group exceeds the atomic operation ceiling"
        }
        require(operationBytes <= DosyncCodec.MAX_ATOMIC_GROUP_PLAINTEXT_BYTES) {
            "Sync transaction group exceeds the atomic plaintext ceiling"
        }

        val groupId = sharedGroup.first().transactionId
        val storedGroupId = store.syncStateValue(ownerId, ATOMIC_PUBLISH_GROUP_KEY, sharedOwnerId)
        if (storedGroupId != null && storedGroupId != groupId) {
            throw IllegalStateException("Interrupted atomic publication does not match the pending transaction group")
        }
        val publicationParent: String?
        val startLamport: Long
        if (storedGroupId == groupId) {
            publicationParent = store.syncStateValue(ownerId, ATOMIC_PUBLISH_PARENT_KEY, sharedOwnerId)?.ifEmpty { null }
            startLamport = store.syncStateValue(ownerId, ATOMIC_PUBLISH_LAMPORT_KEY, sharedOwnerId)?.toLongOrNull()
                ?: throw IllegalStateException("Interrupted atomic publication is missing its starting clock")
        } else {
            publicationParent = currentHead?.batchId ?: durableParent
            startLamport = maxOf(localLamport, currentHead?.lamport ?: 0L) + 1L
            store.putSyncStateValues(
                ownerId,
                mapOf(
                    ATOMIC_PUBLISH_GROUP_KEY to groupId,
                    ATOMIC_PUBLISH_PARENT_KEY to publicationParent.orEmpty(),
                    ATOMIC_PUBLISH_LAMPORT_KEY to startLamport.toString(),
                ),
                sharedOwnerId,
            )
        }
        require(startLamport > 0L) { "Invalid atomic publication clock" }

        val plans = buildAtomicPartPlans(sharedGroup, publicationParent, startLamport)
        val finalBatch = plans.last().batch
        if (currentHead != null && currentHead.batchId == finalBatch.batchId && currentHead.lamport == finalBatch.lamport) {
            store.recordObservedSyncHeads(ownerId, mapOf(deviceId to (currentHead.sequence to currentHead.batchId)), sharedOwnerId)
            store.markMutationsPublished(ownerId, localGroup, finalBatch.lamport, finalBatch.batchId, deviceId, sharedOwnerId)
            clearAtomicPublishIntent(ownerId)
            return DosyncPublishResult(finalBatch.batchId, localGroup.size, plans.size)
        }
        if (currentHead != null && currentHead.batchId != publicationParent) {
            throw IllegalStateException("Visible sync head does not prove interrupted atomic group publication")
        }

        plans.forEach { plan -> writeImmutableBatch(plan.batch, plan.plaintext) }
        val head = writeHead(finalBatch, System.currentTimeMillis(), plans.size.toLong())
        store.recordObservedSyncHeads(ownerId, mapOf(deviceId to (head.sequence to head.batchId)), sharedOwnerId)
        store.markMutationsPublished(ownerId, localGroup, finalBatch.lamport, finalBatch.batchId, deviceId, sharedOwnerId)
        clearAtomicPublishIntent(ownerId)
        return DosyncPublishResult(finalBatch.batchId, localGroup.size, plans.size)
    }

    private suspend fun clearAtomicPublishIntent(ownerId: String) {
        store.deleteSyncStateValues(
            ownerId,
            listOf(ATOMIC_PUBLISH_GROUP_KEY, ATOMIC_PUBLISH_PARENT_KEY, ATOMIC_PUBLISH_LAMPORT_KEY),
            sharedOwnerId,
        )
    }

    private data class AtomicPartPlan(
        val batch: DosyncBatch,
        val plaintext: ByteArray,
    )

    private fun buildAtomicPartPlans(
        sharedGroup: List<LocalMutationEntity>,
        parent: String?,
        startLamport: Long,
    ): List<AtomicPartPlan> {
        val ranges = mutableListOf<Pair<Int, Int>>()
        var start = 0
        var operationBytes = 2L
        var index = 0
        while (index < sharedGroup.size) {
            val operation = sharedGroup[index]
            val additional = DosyncCodec.serializedOperationBytes(operation).toLong() + if (index > start) 1L else 0L
            val count = index - start
            if (count > 0 && (count >= PUBLISH_MAX_OPERATIONS || operationBytes + additional > ATOMIC_PART_OPERATION_BUDGET_BYTES)) {
                ranges.add(start to index)
                start = index
                operationBytes = 2L
            }
            operationBytes += DosyncCodec.serializedOperationBytes(operation).toLong() + if (index > start) 1L else 0L
            index++
        }
        if (start < sharedGroup.size) ranges.add(start to sharedGroup.size)
        require(ranges.size >= 2) { "Atomic transaction group does not require multiple batches" }

        val plans = mutableListOf<AtomicPartPlan>()
        var partParent = parent
        ranges.forEachIndexed { partIndex, range ->
            val operations = sharedGroup.subList(range.first, range.second)
            val batch = buildBatch(
                operations,
                partParent,
                startLamport + partIndex,
                DosyncAtomicGroup(
                    groupId = operations.first().transactionId,
                    partIndex = partIndex,
                    partCount = ranges.size,
                    operationCount = sharedGroup.size,
                ),
            )
            val plaintext = DosyncCodec.encodeBatch(batch)
            require(plaintext.size <= PUBLISH_PLAINTEXT_BUDGET_BYTES) { "Atomic group part is too large" }
            plans.add(AtomicPartPlan(batch, plaintext))
            partParent = batch.batchId
        }
        return plans
    }

    private suspend fun writeImmutableBatch(batch: DosyncBatch, plaintext: ByteArray) {
        val path = batchPath(batch.batchId)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey)
        val written = transport.writeIfAbsent(path, encrypted)
        if (!written) {
            val existingBytes = transport.read(path) ?: throw IllegalStateException("Sync batch disappeared during publish.")
            val existingPlaintext = DosyncCrypto.decrypt(existingBytes, vaultKey)
            require(existingPlaintext.contentEquals(plaintext)) { "Conflicting immutable sync batch object" }
        }
    }

    suspend fun pull(ownerId: String): DosyncPullResult = withContext(Dispatchers.IO) {
        initializeVault()
        ensureDeviceRegistered()
        val registry = readDeviceRegistry()
        requireDeviceActive(registry)
        recordObservedDeviceKeys(ownerId, registry)
        val heads = readVerifiedHeads(registry)
        val snapshot = selectSnapshot(readSnapshots(registry))
        val canInstallSnapshot = snapshot?.let { store.canInstallSyncSnapshot(ownerId) } ?: false
        val useSnapshotBoundary = snapshot != null &&
            (canInstallSnapshot || observedHeadsCoverSnapshot(ownerId, snapshot))
        if (snapshot != null) validateHeadsAgainstSnapshot(heads, snapshot)
        heads.forEach { head ->
            val observed = store.observedSyncHead(ownerId, head.deviceId, sharedOwnerId)
            if (observed != null) {
                val (sequence, batchId) = observed
                require(head.sequence >= sequence) { "Sync head rolled back for device ${head.deviceId}" }
                require(head.sequence != sequence || head.batchId == batchId) { "Sync head forked for device ${head.deviceId}" }
            }
        }
        val batches = heads.flatMap { head ->
            collectBatchChain(head, snapshot?.takeIf { useSnapshotBoundary }?.heads?.get(head.deviceId))
        }
        if (snapshot != null && canInstallSnapshot) installSnapshotOnEmptyDevice(ownerId, snapshot)
        val orderedOperations = orderOperationsAtomically(batches)
        val result = if (orderedOperations.isEmpty()) {
            com.example.data.local.LocalMutationApplyResult(0, 0, 0)
        } else {
            require(orderedOperations.all { it.ownerId == sharedOwnerId }) { "Sync batch owner mismatch" }
            val highWater = batches.maxOf { it.lamport }
            val localOperations = orderedOperations.map {
                DosyncOwnerMapping.mapMutation(it, sharedOwnerId, ownerId)
            }
            store.applyRemoteMutations(ownerId, localOperations, highWater, sharedOwnerId)
        }
        store.recordObservedSyncHeads(
            ownerId,
            heads.associate { it.deviceId to (it.sequence to it.batchId) },
            sharedOwnerId,
        )
        if (snapshot != null && snapshot.registeredDeviceIds.contains(deviceId) && headsCoverSnapshot(heads, snapshot)) {
            writeSnapshotAck(snapshot)
            try {
                compactAcknowledgedSnapshot(snapshot, registry)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                // Compaction is retention maintenance. A failure leaves objects in place and must not invalidate completed operations.
            }
        }
        DosyncPullResult(batches.size, result.applied, result.skippedDuplicates, result.conflicts)
    }

    suspend fun syncOnce(ownerId: String): DosyncCycleResult {
        val pull = pull(ownerId)
        val initiallyPending = store.observePendingMutationCount(ownerId).first()
        var operationCount = 0
        var batchCount = 0
        var lastBatchId: String? = null
        while (operationCount < initiallyPending) {
            val published = publish(ownerId) ?: break
            operationCount += published.operationCount
            batchCount += published.batchCount
            lastBatchId = published.batchId
        }
        val publish = lastBatchId?.let { DosyncPublishResult(it, operationCount, batchCount) }
        return DosyncCycleResult(pull, publish)
    }


    internal suspend fun compactVault(ownerId: String): DosyncCompactionResult = withContext(Dispatchers.IO) {
        syncOnce(ownerId)
        initializeVault()
        ensureDeviceRegistered()
        val registry = readDeviceRegistry()
        requireDeviceActive(registry)
        val heads = readVerifiedHeads(registry)
        val coverage = heads.associate {
            it.deviceId to DosyncSnapshotHead(it.deviceId, it.batchId, it.sequence, it.lamport)
        }
        val snapshotDocuments = store.withLocalWriteExclusion {
            require(store.observePendingMutationCount(ownerId).first() == 0L) {
                "Sync vault cannot be compacted with unpublished local operations"
            }
            require(store.syncConflictCount(ownerId) == 0L) {
                "Sync vault cannot be compacted with unresolved conflicts"
            }
            store.backupDocuments(ownerId)
        }
        val documents = snapshotDocuments.map { document ->
            val sharedDocumentId = DosyncOwnerMapping.mapDocumentId(document.documentId, ownerId, sharedOwnerId)
            DosyncSnapshotDocument(
                collection = document.collection,
                documentId = sharedDocumentId,
                payloadJson = DosyncOwnerMapping.mapPayloadOwner(document.payloadJson, ownerId, sharedOwnerId),
                createdAtMillis = document.createdAtMillis,
                updatedAtMillis = document.updatedAtMillis,
                revision = document.revision,
                deleted = document.deleted,
            )
        }
        val snapshot = DosyncSnapshotCodec.signedSnapshot(
            identity = deviceIdentity,
            ownerId = sharedOwnerId,
            createdAtMillis = System.currentTimeMillis(),
            heads = coverage,
            registeredDeviceIds = registry.registrations.keys.sorted(),
            documents = documents,
        )
        val plaintext = DosyncSnapshotCodec.encodeSnapshot(snapshot)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey, DosyncSnapshotCodec.MAX_SNAPSHOT_ENCRYPTED_BYTES)
        if (!transport.writeIfAbsent(snapshotPath(snapshot.snapshotId), encrypted)) {
            val existingBytes = transport.read(snapshotPath(snapshot.snapshotId))
                ?: throw IllegalStateException("Sync snapshot disappeared during compaction")
            val existingPlaintext = DosyncCrypto.decrypt(existingBytes, vaultKey, DosyncSnapshotCodec.MAX_SNAPSHOT_ENCRYPTED_BYTES)
            require(existingPlaintext.contentEquals(plaintext)) { "Conflicting sync snapshot object" }
        }
        writeSnapshotAck(snapshot)
        val deleted = compactAcknowledgedSnapshot(snapshot, registry)
        val pendingAcks = pendingSnapshotAcknowledgements(snapshot, registry).size
        DosyncCompactionResult(
            snapshotId = snapshot.snapshotId,
            documentCount = documents.size,
            coverageDeviceCount = coverage.size,
            deletedBatchCount = deleted,
            pendingAcknowledgementCount = pendingAcks,
        )
    }


    private fun validateHeadsAgainstSnapshot(heads: List<DosyncHead>, snapshot: DosyncSnapshot) {
        snapshot.heads.values.forEach { covered ->
            val head = heads.firstOrNull { it.deviceId == covered.deviceId }
                ?: throw IllegalStateException("Sync head disappeared behind a signed snapshot boundary: ${covered.deviceId}")
            require(head.sequence >= covered.sequence) { "Sync head rolled back behind a signed snapshot boundary" }
            if (head.sequence == covered.sequence) {
                require(head.batchId == covered.batchId && head.lamport == covered.lamport) {
                    "Sync head conflicts with a signed snapshot boundary"
                }
            }
        }
    }

    private suspend fun readVerifiedHeads(registry: DosyncDeviceRegistry): List<DosyncHead> =
        listAll(HEADS_PREFIX)
            .filter { it.path.endsWith(".head") }
            .map { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync head disappeared: ${ref.path}")
                val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
                require(ref.path == headPath(head.deviceId)) { "Sync head device identifier mismatch" }
                verifyHeadSignature(head, registry)
                val revocation = registry.revocations[head.deviceId]
                if (revocation != null) {
                    require(head.sequence <= revocation.targetHeadSequence) {
                        "Revoked sync device published after revocation: ${head.deviceId}"
                    }
                }
                head
            }

    private suspend fun readSnapshots(registry: DosyncDeviceRegistry): List<DosyncSnapshot> =
        listAll(SNAPSHOTS_PREFIX)
            .filter { it.path.endsWith(".snap") }
            .mapNotNull { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync snapshot disappeared: ${ref.path}")
                val plaintext = DosyncCrypto.decrypt(encrypted, vaultKey, DosyncSnapshotCodec.MAX_SNAPSHOT_ENCRYPTED_BYTES)
                val signerId = DosyncSnapshotCodec.decodeSnapshotSignerId(plaintext)
                val registration = registry.registrations[signerId]
                    ?: throw IllegalStateException("Sync snapshot signer is not registered: $signerId")
                val snapshot = DosyncSnapshotCodec.decodeSnapshot(plaintext, registration.publicKeyBytes, sharedOwnerId)
                require(ref.path == snapshotPath(snapshot.snapshotId)) { "Sync snapshot path mismatch" }
                if (registry.isRevoked(signerId) && pendingSnapshotAcknowledgements(snapshot, registry).isNotEmpty()) {
                    return@mapNotNull null
                }
                snapshot
            }

    private fun selectSnapshot(snapshots: List<DosyncSnapshot>): DosyncSnapshot? =
        snapshots.maxWithOrNull(compareBy<DosyncSnapshot> { it.heads.values.sumOf { head -> head.sequence } }
            .thenBy { it.createdAtMillis }
            .thenBy { it.snapshotId })

    private suspend fun installSnapshotOnEmptyDevice(ownerId: String, snapshot: DosyncSnapshot): Boolean {
        if (!store.prepareForSyncSnapshotInstall(ownerId)) return false
        val documents = snapshot.documents.map { document ->
            val localDocumentId = DosyncOwnerMapping.mapDocumentId(document.documentId, sharedOwnerId, ownerId)
            LocalBackupDocument(
                collection = document.collection,
                documentId = localDocumentId,
                payloadJson = DosyncOwnerMapping.mapPayloadOwner(document.payloadJson, sharedOwnerId, ownerId),
                createdAtMillis = document.createdAtMillis,
                updatedAtMillis = document.updatedAtMillis,
                revision = document.revision,
                deleted = document.deleted,
            )
        }
        store.installSyncSnapshotDocuments(ownerId, documents)
        return true
    }

    private suspend fun observedHeadsCoverSnapshot(ownerId: String, snapshot: DosyncSnapshot): Boolean {
        snapshot.heads.values.forEach { covered ->
            val observed = store.observedSyncHead(ownerId, covered.deviceId, sharedOwnerId) ?: return false
            val (sequence, batchId) = observed
            if (sequence < covered.sequence) return false
            if (sequence == covered.sequence && batchId != covered.batchId) return false
        }
        return true
    }

    private fun headsCoverSnapshot(heads: List<DosyncHead>, snapshot: DosyncSnapshot): Boolean =
        snapshot.heads.values.all { covered ->
            val head = heads.firstOrNull { it.deviceId == covered.deviceId } ?: return@all false
            head.sequence > covered.sequence ||
                (head.sequence == covered.sequence && head.batchId == covered.batchId && head.lamport == covered.lamport)
        }

    private suspend fun writeSnapshotAck(snapshot: DosyncSnapshot) {
        val ack = DosyncSnapshotCodec.signedAck(deviceIdentity, snapshot, System.currentTimeMillis())
        val plaintext = DosyncSnapshotCodec.encodeAck(ack)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey, MAX_REGISTRY_BYTES)
        val path = snapshotAckPath(snapshot.snapshotId, deviceId)
        try {
            if (!transport.writeIfAbsent(path, encrypted)) {
                val existingBytes = transport.read(path) ?: throw IllegalStateException("Sync snapshot acknowledgement disappeared")
                val existingPlaintext = DosyncCrypto.decrypt(existingBytes, vaultKey, MAX_REGISTRY_BYTES)
                val existing = DosyncSnapshotCodec.decodeAck(existingPlaintext, deviceIdentity.publicKeyBytes)
                require(existing.snapshotId == snapshot.snapshotId && existing.snapshotDigest == DosyncSnapshotCodec.snapshotDigest(snapshot)) {
                    "Conflicting sync snapshot acknowledgement"
                }
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            // Acknowledgements are retention metadata. Losing one delays compaction but must not invalidate a completed sync pull.
        }
    }

    private suspend fun pendingSnapshotAcknowledgements(snapshot: DosyncSnapshot, registry: DosyncDeviceRegistry): List<String> {
        val digest = DosyncSnapshotCodec.snapshotDigest(snapshot)
        return snapshot.registeredDeviceIds.filter { coveredDeviceId ->
            if (registry.isRevoked(coveredDeviceId)) return@filter false
            val registration = registry.registrations[coveredDeviceId]
                ?: throw IllegalStateException("Sync snapshot coverage device is not registered: $coveredDeviceId")
            val encrypted = transport.read(snapshotAckPath(snapshot.snapshotId, coveredDeviceId)) ?: return@filter true
            val plaintext = DosyncCrypto.decrypt(encrypted, vaultKey, MAX_REGISTRY_BYTES)
            val signerId = DosyncSnapshotCodec.decodeAckDeviceId(plaintext)
            require(signerId == coveredDeviceId) { "Sync snapshot acknowledgement device mismatch" }
            val ack = DosyncSnapshotCodec.decodeAck(plaintext, registration.publicKeyBytes)
            !(ack.snapshotId == snapshot.snapshotId && ack.snapshotDigest == digest)
        }
    }

    /**
     * Deletes operation batches at or before a fully acknowledged snapshot boundary. Post-boundary
     * objects are never candidates, so a concurrent publish/head-write race cannot make a new object
     * eligible for deletion.
     */
    private suspend fun compactAcknowledgedSnapshot(snapshot: DosyncSnapshot, registry: DosyncDeviceRegistry): Int {
        if (pendingSnapshotAcknowledgements(snapshot, registry).isNotEmpty()) return 0
        var deleted = 0
        listAll(BATCHES_PREFIX)
            .filter { it.path.endsWith(".op") }
            .forEach { ref ->
                val encrypted = transport.read(ref.path) ?: return@forEach
                val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(encrypted, vaultKey))
                val covered = snapshot.heads[batch.deviceId] ?: return@forEach
                if (batch.lamport <= covered.lamport && transport.delete(ref.path)) deleted++
            }
        listAll(SNAPSHOTS_PREFIX)
            .filter { it.path.endsWith(".snap") && it.path != snapshotPath(snapshot.snapshotId) }
            .forEach { ref ->
                val obsoleteId = ref.path.removePrefix(SNAPSHOTS_PREFIX + "/").removeSuffix(".snap")
                if (transport.delete(ref.path)) {
                    listAll("$SNAPSHOT_ACKS_PREFIX/$obsoleteId")
                        .filter { it.path.endsWith(".ack") }
                        .forEach { ack -> transport.delete(ack.path) }
                }
            }
        return deleted
    }

    internal suspend fun ensureDeviceRegistered(): DosyncDeviceRegistration = withContext(Dispatchers.IO) {
        initializeVault()
        val path = devicePath(deviceId)
        transport.read(path)?.let { encrypted ->
            val existing = DosyncDeviceRegistryCodec.decodeRegistration(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_REGISTRY_BYTES))
            require(existing.deviceId == deviceId) { "Sync device registration identity mismatch" }
            require(existing.publicKeyBytes.contentEquals(deviceIdentity.publicKeyBytes)) { "Sync device signing key changed" }
            return@withContext existing
        }
        val registration = DosyncDeviceRegistryCodec.signedRegistration(deviceIdentity, System.currentTimeMillis(), deviceLabel)
        val plaintext = DosyncDeviceRegistryCodec.encodeRegistration(registration)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey, MAX_REGISTRY_BYTES)
        if (!transport.writeIfAbsent(path, encrypted)) {
            val existingBytes = transport.read(path) ?: throw IllegalStateException("Sync device registration disappeared during registration")
            val existing = DosyncDeviceRegistryCodec.decodeRegistration(DosyncCrypto.decrypt(existingBytes, vaultKey, MAX_REGISTRY_BYTES))
            require(existing.deviceId == deviceId) { "Sync device registration identity mismatch" }
            require(existing.publicKeyBytes.contentEquals(deviceIdentity.publicKeyBytes)) { "Conflicting sync device registration object" }
            return@withContext existing
        }
        registration
    }

    internal suspend fun readDeviceRegistry(): DosyncDeviceRegistry = withContext(Dispatchers.IO) {
        initializeVault()
        val registrations = listAll(DEVICES_PREFIX)
            .filter { it.path.endsWith(".device") }
            .map { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync device registration disappeared: ${ref.path}")
                val registration = DosyncDeviceRegistryCodec.decodeRegistration(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_REGISTRY_BYTES))
                require(ref.path == devicePath(registration.deviceId)) { "Sync device registration path mismatch" }
                registration
            }
            .associateBy { it.deviceId }
        val revocations = listAll(REVOCATIONS_PREFIX)
            .filter { it.path.endsWith(".revocation") }
            .map { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync device revocation disappeared: ${ref.path}")
                val targetId = ref.path.removePrefix(REVOCATIONS_PREFIX + "/").removeSuffix(".revocation")
                val revokerId = DosyncDeviceRegistryCodec.decodeRevocationRevokerId(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_REGISTRY_BYTES))
                val revoker = registrations[revokerId]
                    ?: throw IllegalStateException("Sync device revocation signer is not registered: $revokerId")
                val revocation = DosyncDeviceRegistryCodec.decodeRevocation(
                    DosyncCrypto.decrypt(encrypted, vaultKey, MAX_REGISTRY_BYTES),
                    revoker.publicKeyBytes,
                )
                require(revocation.targetDeviceId == targetId) { "Sync device revocation path mismatch" }
                revocation
            }
            .associateBy { it.targetDeviceId }
        DosyncDeviceRegistry(registrations, revocations)
    }

    private fun requireDeviceActive(registry: DosyncDeviceRegistry) {
        require(registry.registrations.containsKey(deviceId)) { "Sync device is not registered" }
        if (registry.isRevoked(deviceId)) throw DosyncDeviceRevokedException(deviceId)
    }

    private suspend fun recordObservedDeviceKeys(ownerId: String, registry: DosyncDeviceRegistry) {
        val additions = mutableMapOf<String, String>()
        registry.registrations.forEach { (syncDeviceId, registration) ->
            val fingerprint = DosyncDeviceCrypto.fingerprint(registration.publicKeyBytes)
            val deviceKeyDigest = MessageDigest.getInstance("SHA-256").digest(syncDeviceId.toByteArray(Charsets.UTF_8))
            val key = "dk_" + deviceKeyDigest.joinToString("") { "%02x".format(it.toInt() and 0xff) }.take(20)
            val observed = store.syncStateValue(ownerId, key, sharedOwnerId)
            if (observed == null) additions[key] = fingerprint
            else require(observed == fingerprint) { "Registered sync device key changed for $syncDeviceId" }
        }
        if (additions.isNotEmpty()) store.putSyncStateValues(ownerId, additions, sharedOwnerId)
    }

    private fun verifyHeadSignature(head: DosyncHead, registry: DosyncDeviceRegistry) {
        val registration = registry.registrations[head.deviceId]
            ?: throw IllegalStateException("Sync head device is not registered: ${head.deviceId}")
        require(DosyncDeviceCrypto.verify(
            registration.publicKeyBytes,
            DosyncDeviceCrypto.headPayload(head),
            DosyncDeviceCrypto.decodeKey(head.signature),
        )) { "Invalid sync head signature" }
    }

    private fun signedHead(head: DosyncHead): DosyncHead =
        head.copy(signature = DosyncDeviceCrypto.encodeKey(DosyncDeviceCrypto.sign(deviceIdentity, DosyncDeviceCrypto.headPayload(head))))


    internal suspend fun deviceStatuses(): List<DosyncDeviceStatus> = withContext(Dispatchers.IO) {
        ensureDeviceRegistered()
        val registry = readDeviceRegistry()
        requireDeviceActive(registry)
        val heads = listAll(HEADS_PREFIX)
            .filter { it.path.endsWith(".head") }
            .map { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync head disappeared: ${ref.path}")
                val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
                require(ref.path == headPath(head.deviceId)) { "Sync head device identifier mismatch" }
                verifyHeadSignature(head, registry)
                head
            }
            .associateBy { it.deviceId }
        registry.registrations.values.sortedBy { it.deviceId }.map { registration ->
            val head = heads[registration.deviceId]
            val revocation = registry.revocations[registration.deviceId]
            if (revocation != null && head != null) {
                require(head.sequence <= revocation.targetHeadSequence) {
                    "Revoked sync device published after revocation: ${registration.deviceId}"
                }
            }
            DosyncDeviceStatus(
                deviceId = registration.deviceId,
                keyFingerprint = DosyncDeviceCrypto.fingerprint(registration.publicKeyBytes),
                deviceLabel = registration.deviceLabel,
                registeredAtMillis = registration.createdAtMillis,
                headSequence = head?.sequence ?: 0L,
                headBatchId = head?.batchId.orEmpty(),
                revoked = revocation != null,
                currentDevice = registration.deviceId == deviceId,
            )
        }
    }

    internal suspend fun revokeDevice(targetDeviceId: String): Unit = withContext(Dispatchers.IO) {
        require(targetDeviceId != deviceId) { "Use another paired device to revoke this sync device" }
        ensureDeviceRegistered()
        val registry = readDeviceRegistry()
        requireDeviceActive(registry)
        val targetRegistration = registry.registrations[targetDeviceId]
            ?: throw IllegalStateException("Sync device is not registered: $targetDeviceId")
        if (registry.isRevoked(targetDeviceId)) return@withContext
        val targetHead = transport.read(headPath(targetDeviceId))?.let { encrypted ->
            val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
            require(head.deviceId == targetDeviceId) { "Sync head device identifier mismatch" }
            require(DosyncDeviceCrypto.verify(
                targetRegistration.publicKeyBytes,
                DosyncDeviceCrypto.headPayload(head),
                DosyncDeviceCrypto.decodeKey(head.signature),
            )) { "Invalid sync head signature" }
            head
        }
        val revocation = DosyncDeviceRegistryCodec.signedRevocation(
            revoker = deviceIdentity,
            targetDeviceId = targetDeviceId,
            targetHeadSequence = targetHead?.sequence ?: 0L,
            targetHeadBatchId = targetHead?.batchId.orEmpty(),
            revokedAtMillis = System.currentTimeMillis(),
        )
        val plaintext = DosyncDeviceRegistryCodec.encodeRevocation(revocation)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey, MAX_REGISTRY_BYTES)
        if (!transport.writeIfAbsent(revocationPath(targetDeviceId), encrypted)) {
            val now = readDeviceRegistry()
            require(now.isRevoked(targetDeviceId)) { "Conflicting sync device revocation object" }
        }
    }


    private suspend fun readOwnHead(): DosyncHead? =
        transport.read(headPath(deviceId))?.let { encrypted ->
            val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
            require(head.deviceId == deviceId) { "Sync head device identifier mismatch" }
            require(DosyncDeviceCrypto.verify(
                deviceIdentity.publicKeyBytes,
                DosyncDeviceCrypto.headPayload(head),
                DosyncDeviceCrypto.decodeKey(head.signature),
            )) { "Invalid sync head signature" }
            head
        }

    private suspend fun writeHead(batch: DosyncBatch, nowMillis: Long, sequenceAdvance: Long = 1L): DosyncHead {
        val path = headPath(deviceId)
        requireDeviceActive(readDeviceRegistry())
        val prior = readOwnHead()
        if (prior != null && prior.batchId == batch.batchId) return prior
        val head = DosyncHead(
            deviceId = deviceId,
            batchId = batch.batchId,
            sequence = (prior?.sequence ?: 0L) + sequenceAdvance,
            lamport = batch.lamport,
            updatedAtMillis = nowMillis,
        )
        val signed = signedHead(head)
        val plaintext = DosyncCodec.encodeHead(signed)
        transport.write(path, DosyncCrypto.encrypt(plaintext, vaultKey, MAX_HEAD_BYTES))
        return signed
    }

    private suspend fun collectBatchChain(head: DosyncHead, boundary: DosyncSnapshotHead? = null): List<DosyncBatch> {
        val batches = mutableListOf<DosyncBatch>()
        val seen = mutableSetOf<String>()
        var current: String? = head.batchId
        var childLamport: Long? = null
        var reachedBoundary = false
        if (boundary != null) {
            require(head.sequence >= boundary.sequence) { "Sync head rolled back behind a signed snapshot boundary" }
            if (head.sequence == boundary.sequence) {
                require(head.batchId == boundary.batchId && head.lamport == boundary.lamport) {
                    "Sync head conflicts with a signed snapshot boundary"
                }
            }
        }
        while (current != null) {
            if (boundary != null && current == boundary.batchId) {
                if (batches.isEmpty()) {
                    require(head.sequence == boundary.sequence && head.lamport == boundary.lamport) {
                        "Sync snapshot boundary head mismatch"
                    }
                } else {
                    require(boundary.lamport < (childLamport ?: Long.MIN_VALUE)) {
                        "Sync batch chain does not advance beyond the snapshot boundary"
                    }
                }
                reachedBoundary = true
                break
            }
            require(seen.add(current)) { "Sync batch chain contains a cycle" }
            val path = batchPath(current)
            val encrypted = transport.read(path) ?: throw IllegalStateException("Sync chain is missing an immutable batch: $current")
            val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(encrypted, vaultKey))
            require(batch.batchId == current) { "Sync batch identifier mismatch" }
            require(batch.deviceId == head.deviceId) { "Sync batch chain crosses devices" }
            if (childLamport == null) {
                require(batch.lamport == head.lamport) { "Sync head clock mismatch" }
            } else {
                require(batch.lamport < childLamport) { "Sync batch chain clock is not increasing" }
            }
            childLamport = batch.lamport
            batches.add(batch)
            require(batch.parents.size <= 1) { "dosync v1 supports linear per-device parents" }
            current = batch.parents.firstOrNull()
        }
        if (boundary == null) {
            require(batches.size.toLong() == head.sequence) { "Sync head sequence does not match batch chain" }
        } else {
            require(reachedBoundary) { "Sync batch chain does not reach its signed snapshot boundary" }
            require(batches.size.toLong() + boundary.sequence == head.sequence) {
                "Sync head sequence does not match batch chain after the snapshot boundary"
            }
        }
        validateAtomicGroupChain(batches)
        return batches
    }

    private suspend fun listAll(prefix: String): List<SyncObjectRef> {
        val output = mutableListOf<SyncObjectRef>()
        var cursor: String? = null
        while (true) {
            val page = transport.list(prefix, cursor, 500)
            output.addAll(page.objects)
            cursor = page.nextCursor ?: break
        }
        return output
    }

    private fun validateAtomicGroupChain(newestFirst: List<DosyncBatch>) {
        val chronological = newestFirst.asReversed()
        val seenGroups = mutableSetOf<String>()
        var index = 0
        while (index < chronological.size) {
            val first = chronological[index]
            val firstGroup = first.atomicGroup
            if (firstGroup == null) {
                index++
                continue
            }
            require(seenGroups.add(firstGroup.groupId)) { "Atomic transaction group is reused outside its contiguous part run" }
            require(firstGroup.partIndex == 0) { "Atomic transaction group is missing its first part" }
            var expectedPart = 0
            var totalOperations = 0
            var totalOperationBytes = 0L
            val firstLamport = first.lamport
            while (index < chronological.size) {
                val batch = chronological[index]
                val group = batch.atomicGroup
                if (group == null || group.groupId != firstGroup.groupId) break
                require(group.partIndex == expectedPart) { "Atomic transaction group part sequence is incomplete" }
                require(group.partCount == firstGroup.partCount && group.operationCount == firstGroup.operationCount) {
                    "Atomic transaction group metadata is inconsistent"
                }
                require(batch.lamport == firstLamport + expectedPart) { "Atomic transaction group clocks are not consecutive" }
                totalOperations += batch.operations.size
                totalOperationBytes += batch.operations.sumOf { DosyncCodec.serializedOperationBytes(it).toLong() }
                expectedPart++
                index++
            }
            require(expectedPart == firstGroup.partCount) { "Atomic transaction group is missing a part" }
            require(totalOperations == firstGroup.operationCount) { "Atomic transaction group operation count mismatch" }
            require(totalOperationBytes <= DosyncCodec.MAX_ATOMIC_GROUP_PLAINTEXT_BYTES) {
                "Atomic transaction group exceeds the plaintext ceiling"
            }
        }
    }

    private data class OperationUnit(
        val lamport: Long,
        val deviceId: String,
        val batchId: String,
        val index: Int,
        val operations: List<LocalMutationEntity>,
    )

    private fun orderOperationsAtomically(batches: List<DosyncBatch>): List<LocalMutationEntity> {
        val units = mutableListOf<OperationUnit>()
        val atomicBatches = batches.filter { it.atomicGroup != null }
        atomicBatches
            .groupBy { batch -> batch.deviceId to batch.atomicGroup!!.groupId }
            .values
            .forEach { parts ->
                val orderedParts = parts.sortedBy { it.atomicGroup!!.partIndex }
                val first = orderedParts.first()
                units.add(
                    OperationUnit(
                        lamport = first.lamport,
                        deviceId = first.deviceId,
                        batchId = first.batchId,
                        index = 0,
                        operations = orderedParts.flatMap { it.operations },
                    ),
                )
            }
        batches
            .filter { it.atomicGroup == null }
            .forEach { batch ->
                batch.operations.forEachIndexed { index, operation ->
                    units.add(
                        OperationUnit(
                            lamport = batch.lamport,
                            deviceId = batch.deviceId,
                            batchId = batch.batchId,
                            index = index,
                            operations = listOf(operation),
                        ),
                    )
                }
            }
        return units
            .sortedWith(compareBy<OperationUnit> { it.lamport }.thenBy { it.deviceId }.thenBy { it.batchId }.thenBy { it.index })
            .flatMap { it.operations }
    }

    private fun firstTransactionGroupEnd(pending: List<LocalMutationEntity>): Int {
        val first = pending.firstOrNull() ?: return 0
        if (first.transactionId.isEmpty()) return 1
        var end = 1
        while (end < pending.size && pending[end].transactionId == first.transactionId) end++
        return end
    }

    private fun transactionGroupKey(mutation: LocalMutationEntity): String =
        mutation.transactionId.ifEmpty { mutation.mutationId }

    private fun trimToCompleteTransactionGroups(pending: List<LocalMutationEntity>, end: Int): Int {
        var trimmed = end.coerceIn(0, pending.size)
        if (trimmed == 0 || trimmed == pending.size) return trimmed
        val boundaryGroup = transactionGroupKey(pending[trimmed])
        if (transactionGroupKey(pending[trimmed - 1]) != boundaryGroup) return trimmed
        while (trimmed > 0 && transactionGroupKey(pending[trimmed - 1]) == boundaryGroup) trimmed--
        return trimmed
    }

    private fun buildBatch(
        mutations: List<LocalMutationEntity>,
        parent: String?,
        lamport: Long,
        atomicGroup: DosyncAtomicGroup? = null,
    ): DosyncBatch {
        val epoch = epochFor(mutations)
        val batchId = batchIdFor(mutations, parent, lamport, atomicGroup)
        return DosyncBatch(
            batchId = batchId,
            deviceId = deviceId,
            epoch = epoch,
            lamport = lamport,
            parents = listOfNotNull(parent),
            createdAtMillis = mutations.maxOf { it.createdAtMillis },
            operations = mutations,
            atomicGroup = atomicGroup,
        )
    }

    private fun epochFor(mutations: List<LocalMutationEntity>): Long =
        if (mutations.any { it.resolutionOfMutationId.isNotEmpty() }) DOSYNC_RESOLUTION_EPOCH else DOSYNC_EPOCH

    private fun batchIdFor(
        mutations: List<LocalMutationEntity>,
        parent: String?,
        lamport: Long,
        atomicGroup: DosyncAtomicGroup?,
    ): String {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(deviceId.toByteArray(Charsets.UTF_8))
        digest.update(0)
        digest.update(epochFor(mutations).toString().toByteArray(Charsets.US_ASCII))
        digest.update(0)
        digest.update(lamport.toString().toByteArray(Charsets.US_ASCII))
        digest.update(0)
        digest.update((parent ?: "root").toByteArray(Charsets.UTF_8))
        atomicGroup?.let { group ->
            digest.update(0)
            digest.update(group.groupId.toByteArray(Charsets.UTF_8))
            digest.update(0)
            digest.update(group.partIndex.toString().toByteArray(Charsets.US_ASCII))
            digest.update(0)
            digest.update(group.partCount.toString().toByteArray(Charsets.US_ASCII))
            digest.update(0)
            digest.update(group.operationCount.toString().toByteArray(Charsets.US_ASCII))
        }
        mutations.forEach { mutation ->
            digest.update(0)
            digest.update(mutation.mutationId.toByteArray(Charsets.UTF_8))
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    companion object {
        private const val PROTOCOL_PATH = "protocol.txt"
        private const val BATCHES_PREFIX = "epochs/1/batches"
        private const val HEADS_PREFIX = "epochs/1/heads"
        private const val DEVICES_PREFIX = "epochs/1/devices"
        private const val REVOCATIONS_PREFIX = "epochs/1/revocations"
        private const val SNAPSHOTS_PREFIX = "epochs/1/snapshots"
        private const val SNAPSHOT_ACKS_PREFIX = "epochs/1/snapshot-acks"
        private const val MAX_HEAD_BYTES = 64 * 1024
        private const val MAX_REGISTRY_BYTES = 64 * 1024
        private const val PUBLISH_MAX_OPERATIONS = 500
        private const val PUBLISH_PLAINTEXT_BUDGET_BYTES = 12 * 1024 * 1024
        private const val ATOMIC_PART_OPERATION_BUDGET_BYTES = 10L * 1024L * 1024L
        private const val ATOMIC_GROUP_PUBLISH_LIMIT = DosyncCodec.MAX_ATOMIC_GROUP_OPERATIONS + 1
        private const val ATOMIC_PUBLISH_GROUP_KEY = "apGroup"
        private const val ATOMIC_PUBLISH_PARENT_KEY = "apParent"
        private const val ATOMIC_PUBLISH_LAMPORT_KEY = "apLamport"

        fun batchPath(batchId: String): String = "epochs/1/batches/$batchId.op"
        fun headPath(deviceId: String): String = "epochs/1/heads/$deviceId.head"
        fun devicePath(deviceId: String): String = "epochs/1/devices/$deviceId.device"
        fun revocationPath(deviceId: String): String = "epochs/1/revocations/$deviceId.revocation"
        fun snapshotPath(snapshotId: String): String = "$SNAPSHOTS_PREFIX/$snapshotId.snap"
        fun snapshotAckPath(snapshotId: String, deviceId: String): String = "$SNAPSHOT_ACKS_PREFIX/$snapshotId/$deviceId.ack"
        const val VAULT_KEY_PATH = "keys/vault.key"
    }
}

/** Creates or unlocks the shared vault identity. The passphrase is the explicit user pairing secret. */
internal object DosyncVaultBootstrap {
    suspend fun createOrUnlockVaultIdentity(transport: SyncObjectTransport, passphrase: CharArray): DosyncVaultIdentity {
        val existing = transport.read(DosyncEngine.VAULT_KEY_PATH)
        if (existing != null) return DosyncCrypto.unwrapVaultIdentity(existing, passphrase)
        val key = DosyncCrypto.generateVaultKey()
        val ownerId = DosyncOwnerMapping.newOwnerId()
        val wrapped = DosyncCrypto.wrapVaultIdentity(key, ownerId, passphrase)
        if (!transport.writeIfAbsent(DosyncEngine.VAULT_KEY_PATH, wrapped)) {
            val raced = transport.read(DosyncEngine.VAULT_KEY_PATH)
                ?: throw IllegalStateException("Sync vault key disappeared during initialization.")
            key.fill(0)
            return DosyncCrypto.unwrapVaultIdentity(raced, passphrase)
        }
        return DosyncVaultIdentity(key, ownerId)
    }
}
