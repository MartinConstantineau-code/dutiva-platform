package com.example.data.sync

import com.example.data.local.LocalBackupJson
import com.example.data.local.LocalBackupPayloadValidator
import java.security.MessageDigest
import java.security.SecureRandom
import org.json.JSONArray
import org.json.JSONObject

internal data class DosyncSnapshotHead(
    val deviceId: String,
    val batchId: String,
    val sequence: Long,
    val lamport: Long,
)

internal data class DosyncSnapshotDocument(
    val collection: String,
    val documentId: String,
    val payloadJson: String,
    val createdAtMillis: Long,
    val updatedAtMillis: Long,
    val revision: Long,
    val deleted: Boolean,
)

internal data class DosyncSnapshot(
    val snapshotId: String,
    val deviceId: String,
    val ownerId: String,
    val createdAtMillis: Long,
    val heads: Map<String, DosyncSnapshotHead>,
    val registeredDeviceIds: List<String>,
    val documents: List<DosyncSnapshotDocument>,
    val signatureBytes: ByteArray,
)

internal data class DosyncSnapshotAck(
    val snapshotId: String,
    val snapshotDigest: String,
    val deviceId: String,
    val ackedAtMillis: Long,
    val signatureBytes: ByteArray,
)

/** Signed encrypted state checkpoints and acknowledgements used for dosync retention compaction. */
internal object DosyncSnapshotCodec {
    const val MAX_SNAPSHOT_JSON_BYTES = 16 * 1024 * 1024
    const val MAX_SNAPSHOT_ENCRYPTED_BYTES = 17 * 1024 * 1024
    const val MAX_SNAPSHOT_DOCUMENTS = 5_000
    private const val MAX_ACK_BYTES = 16 * 1024
    private val random = SecureRandom()

    fun signedSnapshot(
        identity: DosyncDeviceIdentity,
        ownerId: String,
        createdAtMillis: Long,
        heads: Map<String, DosyncSnapshotHead>,
        registeredDeviceIds: List<String>,
        documents: List<DosyncSnapshotDocument>,
    ): DosyncSnapshot {
        validateOwner(ownerId)
        validateHeads(heads)
        validateRegisteredDevices(registeredDeviceIds)
        validateDocuments(ownerId, documents)
        val snapshotId = newSnapshotId()
        val unsigned = unsignedJson(snapshotId, identity.deviceId, ownerId, createdAtMillis, heads, registeredDeviceIds, documents)
        val signature = DosyncDeviceCrypto.sign(identity, LocalBackupJson.canonical(unsigned))
        return DosyncSnapshot(snapshotId, identity.deviceId, ownerId, createdAtMillis, heads, registeredDeviceIds, documents, signature)
    }

    fun encodeSnapshot(snapshot: DosyncSnapshot): ByteArray {
        validateSnapshot(snapshot)
        val root = unsignedJson(snapshot.snapshotId, snapshot.deviceId, snapshot.ownerId, snapshot.createdAtMillis, snapshot.heads, snapshot.registeredDeviceIds, snapshot.documents)
            .put("signatureAlgorithm", "SHA256withECDSA")
            .put("signature", DosyncDeviceCrypto.encodeKey(snapshot.signatureBytes))
        val bytes = root.toString().toByteArray(Charsets.UTF_8)
        require(bytes.size <= MAX_SNAPSHOT_JSON_BYTES) { "Sync snapshot is too large" }
        return bytes
    }

    fun decodeSnapshotSignerId(bytes: ByteArray): String {
        require(bytes.size <= MAX_SNAPSHOT_JSON_BYTES) { "Sync snapshot is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "state-snapshot") { "Unsupported sync snapshot object" }
        require(root.getInt("snapshotVersion") == 1) { "Unsupported sync snapshot version" }
        return root.getString("deviceId")
    }

    fun decodeSnapshot(bytes: ByteArray, signerPublicKeyBytes: ByteArray, expectedOwnerId: String): DosyncSnapshot {
        require(bytes.size <= MAX_SNAPSHOT_JSON_BYTES) { "Sync snapshot is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "state-snapshot") { "Unsupported sync snapshot object" }
        require(root.getInt("snapshotVersion") == 1) { "Unsupported sync snapshot version" }
        require(root.getString("signatureAlgorithm") == "SHA256withECDSA") { "Unsupported sync snapshot signature" }
        val heads = mutableMapOf<String, DosyncSnapshotHead>()
        val headsJson = root.getJSONArray("heads")
        for (index in 0 until headsJson.length()) {
            val item = headsJson.getJSONObject(index)
            val head = DosyncSnapshotHead(
                deviceId = item.getString("deviceId"),
                batchId = item.getString("batchId"),
                sequence = item.getLong("sequence"),
                lamport = item.getLong("lamport"),
            )
            heads[head.deviceId] = head
        }
        val registeredDeviceIds = mutableListOf<String>()
        val devicesJson = root.getJSONArray("devices")
        for (index in 0 until devicesJson.length()) registeredDeviceIds.add(devicesJson.getString(index))
        val documents = mutableListOf<DosyncSnapshotDocument>()
        val documentsJson = root.getJSONArray("documents")
        for (index in 0 until documentsJson.length()) {
            val item = documentsJson.getJSONObject(index)
            documents.add(DosyncSnapshotDocument(
                collection = item.getString("collection"),
                documentId = item.getString("documentId"),
                payloadJson = item.getJSONObject("payload").toString(),
                createdAtMillis = item.getLong("createdAtMillis"),
                updatedAtMillis = item.getLong("updatedAtMillis"),
                revision = item.getLong("revision"),
                deleted = item.getBoolean("deleted"),
            ))
        }
        val signature = DosyncDeviceCrypto.decodeKey(root.getString("signature"))
        val unsigned = JSONObject(root.toString())
        unsigned.remove("signatureAlgorithm")
        unsigned.remove("signature")
        val snapshot = DosyncSnapshot(
            snapshotId = root.getString("snapshotId"),
            deviceId = root.getString("deviceId"),
            ownerId = root.getString("ownerId"),
            createdAtMillis = root.getLong("createdAtMillis"),
            heads = heads,
            registeredDeviceIds = registeredDeviceIds,
            documents = documents,
            signatureBytes = signature,
        )
        validateSnapshot(snapshot)
        require(snapshot.ownerId == expectedOwnerId) { "Sync snapshot owner mismatch" }
        require(DosyncDeviceCrypto.verify(signerPublicKeyBytes, LocalBackupJson.canonical(unsigned), signature)) {
            "Invalid sync snapshot signature"
        }
        return snapshot
    }

    fun snapshotDigest(snapshot: DosyncSnapshot): String {
        val unsigned = unsignedJson(snapshot.snapshotId, snapshot.deviceId, snapshot.ownerId, snapshot.createdAtMillis, snapshot.heads, snapshot.registeredDeviceIds, snapshot.documents)
        return sha256Hex(LocalBackupJson.canonical(unsigned).toByteArray(Charsets.UTF_8))
    }

    fun signedAck(identity: DosyncDeviceIdentity, snapshot: DosyncSnapshot, ackedAtMillis: Long): DosyncSnapshotAck {
        val digest = snapshotDigest(snapshot)
        val payload = ackPayload(snapshot.snapshotId, digest, identity.deviceId, ackedAtMillis)
        return DosyncSnapshotAck(snapshot.snapshotId, digest, identity.deviceId, ackedAtMillis, DosyncDeviceCrypto.sign(identity, payload))
    }

    fun encodeAck(ack: DosyncSnapshotAck): ByteArray {
        validateAck(ack)
        return JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("type", "state-snapshot-ack")
            .put("ackVersion", 1)
            .put("snapshotId", ack.snapshotId)
            .put("snapshotDigest", ack.snapshotDigest)
            .put("deviceId", ack.deviceId)
            .put("ackedAtMillis", ack.ackedAtMillis)
            .put("signatureAlgorithm", "SHA256withECDSA")
            .put("signature", DosyncDeviceCrypto.encodeKey(ack.signatureBytes))
            .toString().toByteArray(Charsets.UTF_8)
    }

    fun decodeAckDeviceId(bytes: ByteArray): String {
        require(bytes.size <= MAX_ACK_BYTES) { "Sync snapshot acknowledgement is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "state-snapshot-ack") { "Unsupported sync snapshot acknowledgement" }
        require(root.getInt("ackVersion") == 1) { "Unsupported sync acknowledgement version" }
        return root.getString("deviceId")
    }

    fun decodeAck(bytes: ByteArray, signerPublicKeyBytes: ByteArray): DosyncSnapshotAck {
        require(bytes.size <= MAX_ACK_BYTES) { "Sync snapshot acknowledgement is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "state-snapshot-ack") { "Unsupported sync snapshot acknowledgement" }
        require(root.getInt("ackVersion") == 1) { "Unsupported sync acknowledgement version" }
        require(root.getString("signatureAlgorithm") == "SHA256withECDSA") { "Unsupported sync acknowledgement signature" }
        val ack = DosyncSnapshotAck(
            snapshotId = root.getString("snapshotId"),
            snapshotDigest = root.getString("snapshotDigest"),
            deviceId = root.getString("deviceId"),
            ackedAtMillis = root.getLong("ackedAtMillis"),
            signatureBytes = DosyncDeviceCrypto.decodeKey(root.getString("signature")),
        )
        validateAck(ack)
        require(DosyncDeviceCrypto.verify(
            signerPublicKeyBytes,
            ackPayload(ack.snapshotId, ack.snapshotDigest, ack.deviceId, ack.ackedAtMillis),
            ack.signatureBytes,
        )) { "Invalid sync snapshot acknowledgement signature" }
        return ack
    }

    private fun unsignedJson(
        snapshotId: String,
        deviceId: String,
        ownerId: String,
        createdAtMillis: Long,
        heads: Map<String, DosyncSnapshotHead>,
        registeredDeviceIds: List<String>,
        documents: List<DosyncSnapshotDocument>,
    ): JSONObject {
        val headsJson = JSONArray()
        heads.values.sortedBy { it.deviceId }.forEach { head ->
            headsJson.put(JSONObject()
                .put("deviceId", head.deviceId)
                .put("batchId", head.batchId)
                .put("sequence", head.sequence)
                .put("lamport", head.lamport))
        }
        val devicesJson = JSONArray()
        registeredDeviceIds.sorted().forEach { devicesJson.put(it) }
        val documentsJson = JSONArray()
        documents.sortedWith(compareBy<DosyncSnapshotDocument> { it.collection }.thenBy { it.documentId }).forEach { document ->
            documentsJson.put(JSONObject()
                .put("collection", document.collection)
                .put("documentId", document.documentId)
                .put("payload", JSONObject(document.payloadJson))
                .put("createdAtMillis", document.createdAtMillis)
                .put("updatedAtMillis", document.updatedAtMillis)
                .put("revision", document.revision)
                .put("deleted", document.deleted))
        }
        return JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("type", "state-snapshot")
            .put("snapshotVersion", 1)
            .put("snapshotId", snapshotId)
            .put("deviceId", deviceId)
            .put("ownerId", ownerId)
            .put("createdAtMillis", createdAtMillis)
            .put("heads", headsJson)
            .put("devices", devicesJson)
            .put("documents", documentsJson)
    }

    private fun newSnapshotId(): String = "snap_" + randomBytesHex(16)

    private fun ackPayload(snapshotId: String, digest: String, deviceId: String, ackedAtMillis: Long): String =
        "dosync-snapshot-ack-v1\n$snapshotId\n$digest\n$deviceId\n$ackedAtMillis"

    private fun validateSnapshot(snapshot: DosyncSnapshot) {
        require(snapshot.snapshotId.matches(Regex("snap_[a-f0-9]{32}"))) { "Invalid sync snapshot id" }
        require(snapshot.deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync snapshot device" }
        validateOwner(snapshot.ownerId)
        require(snapshot.createdAtMillis > 0L) { "Invalid sync snapshot timestamp" }
        validateHeads(snapshot.heads)
        validateRegisteredDevices(snapshot.registeredDeviceIds)
        require(snapshot.registeredDeviceIds.contains(snapshot.deviceId)) { "Sync snapshot signer is not registered" }
        require(snapshot.registeredDeviceIds.containsAll(snapshot.heads.keys)) { "Sync snapshot coverage device is not registered" }
        validateDocuments(snapshot.ownerId, snapshot.documents)
        require(snapshot.signatureBytes.size in 16..256) { "Invalid sync snapshot signature" }
    }

    private fun validateAck(ack: DosyncSnapshotAck) {
        require(ack.snapshotId.matches(Regex("snap_[a-f0-9]{32}"))) { "Invalid sync snapshot id" }
        require(ack.snapshotDigest.matches(Regex("[a-f0-9]{64}"))) { "Invalid sync snapshot digest" }
        require(ack.deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync acknowledgement device" }
        require(ack.ackedAtMillis > 0L) { "Invalid sync acknowledgement timestamp" }
        require(ack.signatureBytes.size in 16..256) { "Invalid sync acknowledgement signature" }
    }

    private fun validateOwner(ownerId: String) {
        require(ownerId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync snapshot owner" }
    }

    private fun validateHeads(heads: Map<String, DosyncSnapshotHead>) {
        require(heads.size <= 1_000) { "Too many sync snapshot heads" }
        heads.forEach { (key, head) ->
            require(key == head.deviceId) { "Sync snapshot head key mismatch" }
            require(head.deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync snapshot head device" }
            require(head.batchId.isNotBlank() && head.batchId.length <= 128) { "Invalid sync snapshot head batch" }
            require(head.sequence in 1L..1_000_000_000L) { "Invalid sync snapshot head sequence" }
            require(head.lamport in 1L..1_000_000_000_000L) { "Invalid sync snapshot head clock" }
        }
    }


    private fun validateRegisteredDevices(deviceIds: List<String>) {
        require(deviceIds.size <= 1_000) { "Too many sync snapshot devices" }
        require(deviceIds.toSet().size == deviceIds.size) { "Duplicate sync snapshot device" }
        deviceIds.forEach {
            require(it.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync snapshot device" }
        }
    }

    private fun validateDocuments(ownerId: String, documents: List<DosyncSnapshotDocument>) {
        require(documents.size <= MAX_SNAPSHOT_DOCUMENTS) { "Too many sync snapshot documents" }
        require(documents.map { it.collection to it.documentId }.toSet().size == documents.size) { "Duplicate sync snapshot document" }
        documents.forEach { document ->
            require(document.collection.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{1,63}"))) { "Invalid sync snapshot collection" }
            require(document.documentId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid sync snapshot document id" }
            require(document.payloadJson.toByteArray(Charsets.UTF_8).size <= 128 * 1024) { "Sync snapshot document is too large" }
            require(document.createdAtMillis >= 1L && document.createdAtMillis <= document.updatedAtMillis) { "Invalid sync snapshot document timestamps" }
            require(document.revision in 1L..1_000_000_000L) { "Invalid sync snapshot document revision" }
            JSONObject(document.payloadJson)
            if (!document.deleted) {
                LocalBackupPayloadValidator.validate(document.collection, document.documentId, ownerId, document.payloadJson)
            }
        }
    }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private fun randomBytesHex(count: Int): String {
        val bytes = ByteArray(count).also(random::nextBytes)
        return bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }
}
