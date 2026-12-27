package com.example.data.sync

import com.example.data.local.LocalMutationEntity
import com.example.data.local.LocalMutationOperations
import org.json.JSONArray
import org.json.JSONObject

internal const val DOSYNC_PROTOCOL = "dosync/1"
internal const val DOSYNC_EPOCH = 2L
internal const val DOSYNC_RESOLUTION_EPOCH = 3L
internal const val DOSYNC_MIN_READ_EPOCH = 1L

internal data class DosyncAtomicGroup(
    val groupId: String,
    val partIndex: Int,
    val partCount: Int,
    val operationCount: Int,
)

internal data class DosyncBatch(
    val batchId: String,
    val deviceId: String,
    val epoch: Long,
    val lamport: Long,
    val parents: List<String>,
    val createdAtMillis: Long,
    val operations: List<LocalMutationEntity>,
    val atomicGroup: DosyncAtomicGroup? = null,
)

internal data class DosyncHead(
    val deviceId: String,
    val batchId: String,
    val sequence: Long,
    val lamport: Long,
    val updatedAtMillis: Long,
    val signature: String = "",
)

/** Strict plaintext JSON codec carried inside authenticated sync objects. */
internal object DosyncCodec {
    private const val MAX_OPERATIONS = 500
    private const val MAX_ID_CHARS = 128
    private const val ROOT_METADATA_BYTES_UPPER_BOUND = 16 * 1024
    internal const val MAX_BATCH_JSON_CHARS = 14 * 1024 * 1024
    internal const val MAX_ATOMIC_GROUP_OPERATIONS = 10_000
    internal const val MAX_ATOMIC_GROUP_PLAINTEXT_BYTES = 32 * 1024 * 1024

    fun encodeBatch(batch: DosyncBatch): ByteArray {
        validateBatch(batch)
        val operations = JSONArray()
        batch.operations.forEach { op -> operations.put(operationJson(op)) }
        val root = JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("batchId", batch.batchId)
            .put("deviceId", batch.deviceId)
            .put("epoch", batch.epoch)
            .put("lamport", batch.lamport)
            .put("parents", JSONArray().also { array -> batch.parents.forEach { array.put(it) } })
            .put("schemaVersions", JSONObject().put("kindbudget-local", schemaVersionFor(batch)))
            .put("createdAtMillis", batch.createdAtMillis)
            .put("operations", operations)
        batch.atomicGroup?.let { group ->
            root.put("atomicGroup", JSONObject()
                .put("groupId", group.groupId)
                .put("partIndex", group.partIndex)
                .put("partCount", group.partCount)
                .put("operationCount", group.operationCount))
        }
        val encoded = root.toString().toByteArray(Charsets.UTF_8)
        require(encoded.size <= MAX_BATCH_JSON_CHARS) { "Sync batch is too large" }
        return encoded
    }

    fun decodeBatch(bytes: ByteArray): DosyncBatch {
        require(bytes.size <= MAX_BATCH_JSON_CHARS) { "Sync batch is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        val parents = root.getJSONArray("parents").let { array ->
            (0 until array.length()).map { array.getString(it) }
        }
        val operations = root.getJSONArray("operations").let { array ->
            (0 until array.length()).map { index ->
                val row = array.getJSONObject(index)
                LocalMutationEntity(
                    mutationId = row.getString("mutationId"),
                    ownerId = row.getString("ownerId"),
                    collection = row.getString("collection"),
                    documentId = row.getString("documentId"),
                    operation = row.getString("operation"),
                    payloadJson = if (row.isNull("payloadJson")) null else row.getString("payloadJson"),
                    baseRevision = row.getLong("baseRevision"),
                    createdAtMillis = row.getLong("createdAtMillis"),
                    basePayloadHash = if (row.has("basePayloadHash")) row.getString("basePayloadHash") else "",
                    transactionId = if (row.has("transactionId")) row.getString("transactionId") else "",
                    resultRevision = if (row.has("resultRevision")) row.getLong("resultRevision") else row.getLong("baseRevision") + 1L,
                    resolutionOfMutationId = if (row.has("resolutionOfMutationId")) row.getString("resolutionOfMutationId") else "",
                    resolutionLocalRevision = if (row.has("resolutionLocalRevision")) row.getLong("resolutionLocalRevision") else 0L,
                    resolutionLocalPayloadHash = if (row.has("resolutionLocalPayloadHash")) row.getString("resolutionLocalPayloadHash") else "",
                )
            }
        }
        val atomicGroup = root.optJSONObject("atomicGroup")?.let { group ->
            DosyncAtomicGroup(
                groupId = group.getString("groupId"),
                partIndex = group.getInt("partIndex"),
                partCount = group.getInt("partCount"),
                operationCount = group.getInt("operationCount"),
            )
        }
        return DosyncBatch(
            batchId = root.getString("batchId"),
            deviceId = root.getString("deviceId"),
            epoch = root.getLong("epoch"),
            lamport = root.getLong("lamport"),
            parents = parents,
            createdAtMillis = root.getLong("createdAtMillis"),
            operations = operations,
            atomicGroup = atomicGroup,
        ).also(::validateBatch)
    }


    private fun schemaVersionFor(batch: DosyncBatch): Long =
        if (batch.operations.any { it.resolutionOfMutationId.isNotEmpty() }) 4L else 3L

    /** Conservative serialized-size ceiling used before allocating one large batch string. */
    fun serializedSizeUpperBound(batch: DosyncBatch): Int {
        validateBatch(batch)
        var operationsBytes = 2
        batch.operations.forEachIndexed { index, op ->
            if (index > 0) operationsBytes += 1
            operationsBytes += serializedOperationBytes(op)
        }
        return operationsBytes + ROOT_METADATA_BYTES_UPPER_BOUND
    }

    fun encodeHead(head: DosyncHead): ByteArray {
        validateHead(head)
        return JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("deviceId", head.deviceId)
            .put("batchId", head.batchId)
            .put("sequence", head.sequence)
            .put("lamport", head.lamport)
            .put("updatedAtMillis", head.updatedAtMillis)
            .put("signatureAlgorithm", "SHA256withECDSA")
            .put("signature", head.signature)
            .toString().toByteArray(Charsets.UTF_8)
    }

    fun decodeHead(bytes: ByteArray): DosyncHead {
        require(bytes.size <= 16 * 1024) { "Sync head is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        return DosyncHead(
            deviceId = root.getString("deviceId"),
            batchId = root.getString("batchId"),
            sequence = root.getLong("sequence"),
            lamport = root.getLong("lamport"),
            updatedAtMillis = root.getLong("updatedAtMillis"),
            signature = root.getString("signature"),
        ).also {
            require(root.getString("signatureAlgorithm") == "SHA256withECDSA") { "Unsupported sync head signature" }
            validateHead(it)
        }
    }


    fun serializedOperationBytes(op: LocalMutationEntity): Int =
        operationJson(op).toString().toByteArray(Charsets.UTF_8).size

    private fun operationJson(op: LocalMutationEntity): JSONObject {
        val row = JSONObject()
            .put("mutationId", op.mutationId)
            .put("ownerId", op.ownerId)
            .put("collection", op.collection)
            .put("documentId", op.documentId)
            .put("operation", op.operation)
            .put("payloadJson", op.payloadJson ?: JSONObject.NULL)
            .put("baseRevision", op.baseRevision)
            .put("createdAtMillis", op.createdAtMillis)
            .put("basePayloadHash", op.basePayloadHash)
            .put("transactionId", op.transactionId)
            .put("resultRevision", op.resultRevision)
        if (op.resolutionOfMutationId.isNotEmpty()) {
            row.put("resolutionOfMutationId", op.resolutionOfMutationId)
                .put("resolutionLocalRevision", op.resolutionLocalRevision)
                .put("resolutionLocalPayloadHash", op.resolutionLocalPayloadHash)
        }
        return row
    }

    private fun validateBatch(batch: DosyncBatch) {
        validId(batch.batchId, "batch")
        validId(batch.deviceId, "device")
        require(batch.epoch in DOSYNC_MIN_READ_EPOCH..DOSYNC_RESOLUTION_EPOCH) { "Unsupported sync epoch" }
        require(batch.atomicGroup == null || batch.epoch >= DOSYNC_EPOCH) { "Atomic group metadata requires epoch 2" }
        require(batch.operations.none { it.resolutionOfMutationId.isNotEmpty() } || batch.epoch >= DOSYNC_RESOLUTION_EPOCH) {
            "Resolution metadata requires epoch 3"
        }
        require(batch.lamport in 1..1_000_000_000_000L) { "Invalid sync clock" }
        require(batch.createdAtMillis > 0L) { "Invalid sync timestamp" }
        require(batch.parents.size <= 4 && batch.parents.all { it.length in 1..MAX_ID_CHARS }) { "Invalid sync parents" }
        require(batch.operations.size in 1..MAX_OPERATIONS) { "Invalid sync operation count" }
        val seenTransactionGroups = mutableSetOf<String>()
        var previousTransactionGroup: String? = null
        batch.operations.forEach { op ->
            validId(op.mutationId, "mutation")
            validId(op.ownerId, "owner")
            validId(op.collection, "collection")
            validId(op.documentId, "document")
            require(op.operation in setOf(LocalMutationOperations.UPSERT, LocalMutationOperations.DELETE)) { "Invalid sync operation" }
            require(op.baseRevision in 0..1_000_000_000L) { "Invalid base revision" }
            require(op.resultRevision in (op.baseRevision + 1L)..1_000_000_001L) { "Invalid result revision" }
            require(op.createdAtMillis > 0L) { "Invalid operation timestamp" }
            require(op.basePayloadHash.isEmpty() || op.basePayloadHash.matches(Regex("[0-9a-f]{64}"))) { "Invalid base payload hash" }
            require(op.baseRevision == 0L || op.basePayloadHash.isNotEmpty()) { "Missing base payload hash" }
            require(op.transactionId.length <= 128) { "Invalid transaction id" }
            if (op.resolutionOfMutationId.isEmpty()) {
                require(op.resolutionLocalRevision == 0L && op.resolutionLocalPayloadHash.isEmpty()) { "Resolution metadata requires a referenced conflict" }
            } else {
                validId(op.resolutionOfMutationId, "resolution mutation")
                require(op.resolutionLocalRevision in 0..1_000_000_000L) { "Invalid resolution local revision" }
                require(op.resolutionLocalPayloadHash.isEmpty() || op.resolutionLocalPayloadHash.matches(Regex("[0-9a-f]{64}"))) { "Invalid resolution local payload hash" }
                require((op.resolutionLocalRevision == 0L) == op.resolutionLocalPayloadHash.isEmpty()) { "Incomplete resolution local state" }
            }
            if (op.transactionId.isNotEmpty()) {
                require(op.transactionId == previousTransactionGroup || op.transactionId !in seenTransactionGroups) {
                    "Atomic transaction group is not contiguous"
                }
                seenTransactionGroups.add(op.transactionId)
                previousTransactionGroup = op.transactionId
            } else {
                previousTransactionGroup = null
            }
            if (op.operation == LocalMutationOperations.UPSERT) {
                require(!op.payloadJson.isNullOrBlank()) { "Upsert is missing a payload" }
            } else {
                require(op.payloadJson == null) { "Delete must not carry a payload" }
            }
        }
        batch.atomicGroup?.let { group ->
            validId(group.groupId, "atomic transaction group")
            require(group.partCount in 2..MAX_ATOMIC_GROUP_OPERATIONS) { "Invalid atomic group part count" }
            require(group.partIndex in 0 until group.partCount) { "Invalid atomic group part index" }
            require(group.operationCount in 1..MAX_ATOMIC_GROUP_OPERATIONS) { "Invalid atomic group operation count" }
            require(batch.operations.isNotEmpty()) { "Atomic group part is empty" }
            require(batch.operations.all { it.transactionId == group.groupId }) {
                "Atomic group part must contain only its own transaction group"
            }
        }
    }

    private fun validateHead(head: DosyncHead) {
        validId(head.deviceId, "device")
        validId(head.batchId, "batch")
        require(head.sequence in 1..1_000_000_000L) { "Invalid head sequence" }
        require(head.lamport in 1..1_000_000_000_000L) { "Invalid head clock" }
        require(head.updatedAtMillis > 0L) { "Invalid head timestamp" }
        require(head.signature.matches(Regex("[A-Za-z0-9+/]+={0,2}")) && head.signature.length in 16..256) { "Invalid sync head signature" }
    }

    private fun validId(value: String, label: String) {
        require(value.isNotBlank() && value.length <= MAX_ID_CHARS) { "Invalid $label id" }
    }
}
