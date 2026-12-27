package com.example.data.sync

import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalMutationEntity
import java.security.MessageDigest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

internal data class DosyncPublishResult(
    val batchId: String,
    val operationCount: Int,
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

/**
 * KindBudget implementation of the dosync/1 foundation: immutable encrypted operation batches,
 * per-device heads, deterministic retry, and conflict-preserving remote application.
 */
internal class DosyncEngine(
    private val store: LocalFinanceStore,
    private val transport: SyncObjectTransport,
    private val vaultKey: ByteArray,
    private val deviceId: String,
) {
    init {
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        require(vaultKey.size == DosyncCrypto.VAULT_KEY_BYTES) { "Invalid sync vault key" }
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

    suspend fun publish(ownerId: String): DosyncPublishResult? = publishMutex.withLock {
        withContext(Dispatchers.IO) {
        initializeVault()
        val pending = store.pendingMutations(ownerId, PUBLISH_MAX_OPERATIONS + 1)
        if (pending.isEmpty()) return@withContext null
        val currentHead = readOwnHead()
        val localLamport = store.syncStateValue(ownerId, "lastLamport")?.toLongOrNull() ?: 0L
        val parent = currentHead?.batchId ?: store.syncStateValue(ownerId, "parentBatchId")
        val lamport = maxOf(localLamport, currentHead?.lamport ?: 0L) + 1L
        var end = minOf(pending.size, PUBLISH_MAX_OPERATIONS)
        var mutations: List<LocalMutationEntity>
        var batch: DosyncBatch
        var plaintext: ByteArray
        while (true) {
            end = trimToCompleteTransactionGroups(pending, end)
            require(end > 0) { "Sync transaction group is too large for one operation batch" }
            mutations = pending.subList(0, end)
            batch = buildBatch(mutations, parent, lamport)
            if (DosyncCodec.serializedSizeUpperBound(batch) <= DosyncCodec.MAX_BATCH_JSON_CHARS) {
                plaintext = DosyncCodec.encodeBatch(batch)
                if (plaintext.size <= PUBLISH_PLAINTEXT_BUDGET_BYTES) break
            }
            require(end > 1) { "Sync transaction group is too large for one operation batch" }
            end = (end / 2).coerceAtLeast(1)
        }
        val batchId = batch.batchId
        val path = batchPath(batchId)
        val encrypted = DosyncCrypto.encrypt(plaintext, vaultKey)
        val written = transport.writeIfAbsent(path, encrypted)
        if (!written) {
            val existingBytes = transport.read(path) ?: throw IllegalStateException("Sync batch disappeared during publish.")
            val existingPlaintext = DosyncCrypto.decrypt(existingBytes, vaultKey)
            require(existingPlaintext.contentEquals(plaintext)) { "Conflicting immutable sync batch object" }
        }

        val head = writeHead(batch, System.currentTimeMillis())
        store.recordObservedSyncHeads(ownerId, mapOf(deviceId to (head.sequence to head.batchId)))
        store.markMutationsPublished(ownerId, mutations, lamport, batchId)
        DosyncPublishResult(batchId, mutations.size)
        }
    }

    suspend fun pull(ownerId: String): DosyncPullResult = withContext(Dispatchers.IO) {
        initializeVault()
        val heads = listAll(HEADS_PREFIX)
            .filter { it.path.endsWith(".head") }
            .map { ref ->
                val encrypted = transport.read(ref.path) ?: throw IllegalStateException("Sync head disappeared: ${ref.path}")
                val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
                require(ref.path == headPath(head.deviceId)) { "Sync head device identifier mismatch" }
                head
            }
        heads.forEach { head ->
            val observed = store.observedSyncHead(ownerId, head.deviceId)
            if (observed != null) {
                val (sequence, batchId) = observed
                require(head.sequence >= sequence) { "Sync head rolled back for device ${head.deviceId}" }
                require(head.sequence != sequence || head.batchId == batchId) { "Sync head forked for device ${head.deviceId}" }
            }
        }
        val batches = heads.flatMap { head -> collectBatchChain(head) }
        val orderedOperations = batches
            .sortedWith(compareBy<DosyncBatch> { it.lamport }.thenBy { it.deviceId }.thenBy { it.batchId })
            .flatMap { batch -> batch.operations.mapIndexed { index, operation -> OrderedOperation(batch, index, operation) } }
            .sortedWith(compareBy<OrderedOperation> { it.batch.lamport }.thenBy { it.batch.deviceId }.thenBy { it.batch.batchId }.thenBy { it.index })
            .map { it.operation }
        val result = if (orderedOperations.isEmpty()) {
            com.example.data.local.LocalMutationApplyResult(0, 0, 0)
        } else {
            require(orderedOperations.all { it.ownerId == ownerId }) { "Sync batch owner mismatch" }
            val highWater = batches.maxOf { it.lamport }
            store.applyRemoteMutations(ownerId, orderedOperations, highWater)
        }
        store.recordObservedSyncHeads(
            ownerId,
            heads.associate { it.deviceId to (it.sequence to it.batchId) },
        )
        DosyncPullResult(batches.size, result.applied, result.skippedDuplicates, result.conflicts)
    }

    suspend fun syncOnce(ownerId: String): DosyncCycleResult {
        val pull = pull(ownerId)
        val publish = publish(ownerId)
        return DosyncCycleResult(pull, publish)
    }

    private suspend fun readOwnHead(): DosyncHead? =
        transport.read(headPath(deviceId))?.let { encrypted ->
            DosyncCodec.decodeHead(DosyncCrypto.decrypt(encrypted, vaultKey, MAX_HEAD_BYTES))
        }

    private suspend fun writeHead(batch: DosyncBatch, nowMillis: Long): DosyncHead {
        val path = headPath(deviceId)
        val prior = readOwnHead()
        if (prior != null && prior.batchId == batch.batchId) return prior
        val head = DosyncHead(
            deviceId = deviceId,
            batchId = batch.batchId,
            sequence = (prior?.sequence ?: 0L) + 1L,
            lamport = batch.lamport,
            updatedAtMillis = nowMillis,
        )
        val plaintext = DosyncCodec.encodeHead(head)
        transport.write(path, DosyncCrypto.encrypt(plaintext, vaultKey, MAX_HEAD_BYTES))
        return head
    }

    private suspend fun collectBatchChain(head: DosyncHead): List<DosyncBatch> {
        val batches = mutableListOf<DosyncBatch>()
        val seen = mutableSetOf<String>()
        var current: String? = head.batchId
        var childLamport: Long? = null
        while (current != null) {
            require(seen.add(current)) { "Sync batch chain contains a cycle" }
            val path = batchPath(current)
            val encrypted = transport.read(path) ?: throw IllegalStateException("Sync chain is missing an immutable batch: $current")
            val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(encrypted, vaultKey))
            require(batch.batchId == current) { "Sync batch identifier mismatch" }
            require(batch.deviceId == head.deviceId) { "Sync batch chain crosses devices" }
            if (childLamport == null) {
                require(batch.lamport == head.lamport) { "Sync head clock mismatch" }
            } else {
                require(batch.lamport < childLamport!!) { "Sync batch chain clock is not increasing" }
            }
            childLamport = batch.lamport
            batches.add(batch)
            require(batch.parents.size <= 1) { "dosync v1 supports linear per-device parents" }
            current = batch.parents.firstOrNull()
        }
        require(batches.size.toLong() == head.sequence) { "Sync head sequence does not match batch chain" }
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

    private fun buildBatch(mutations: List<LocalMutationEntity>, parent: String?, lamport: Long): DosyncBatch {
        val batchId = batchIdFor(mutations, parent, lamport)
        return DosyncBatch(
            batchId = batchId,
            deviceId = deviceId,
            epoch = DOSYNC_EPOCH,
            lamport = lamport,
            parents = listOfNotNull(parent),
            createdAtMillis = mutations.maxOf { it.createdAtMillis },
            operations = mutations,
        )
    }

    private fun batchIdFor(mutations: List<LocalMutationEntity>, parent: String?, lamport: Long): String {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(deviceId.toByteArray(Charsets.UTF_8))
        digest.update(0)
        digest.update(lamport.toString().toByteArray(Charsets.US_ASCII))
        digest.update(0)
        digest.update((parent ?: "root").toByteArray(Charsets.UTF_8))
        mutations.forEach { mutation ->
            digest.update(0)
            digest.update(mutation.mutationId.toByteArray(Charsets.UTF_8))
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private data class OrderedOperation(
        val batch: DosyncBatch,
        val index: Int,
        val operation: LocalMutationEntity,
    )

    companion object {
        private const val PROTOCOL_PATH = "protocol.txt"
        private const val HEADS_PREFIX = "epochs/1/heads"
        private const val MAX_HEAD_BYTES = 64 * 1024
        private const val PUBLISH_MAX_OPERATIONS = 500
        private const val PUBLISH_PLAINTEXT_BUDGET_BYTES = 12 * 1024 * 1024

        fun batchPath(batchId: String): String = "epochs/1/batches/$batchId.op"
        fun headPath(deviceId: String): String = "epochs/1/heads/$deviceId.head"
        const val VAULT_KEY_PATH = "keys/vault.key"
    }
}

/** Creates or unlocks the shared vault key. The passphrase is the explicit user pairing secret. */
internal object DosyncVaultBootstrap {
    suspend fun createOrUnlockVaultKey(transport: SyncObjectTransport, passphrase: CharArray): ByteArray {
        val existing = transport.read(DosyncEngine.VAULT_KEY_PATH)
        if (existing != null) return DosyncCrypto.unwrapVaultKey(existing, passphrase)
        val key = DosyncCrypto.generateVaultKey()
        val wrapped = DosyncCrypto.wrapVaultKey(key, passphrase)
        if (!transport.writeIfAbsent(DosyncEngine.VAULT_KEY_PATH, wrapped)) {
            val raced = transport.read(DosyncEngine.VAULT_KEY_PATH)
                ?: throw IllegalStateException("Sync vault key disappeared during initialization.")
            key.fill(0)
            return DosyncCrypto.unwrapVaultKey(raced, passphrase)
        }
        return key
    }
}
