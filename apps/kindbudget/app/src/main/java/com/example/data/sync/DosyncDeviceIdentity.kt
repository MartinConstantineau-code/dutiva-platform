package com.example.data.sync

import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.security.spec.PKCS8EncodedKeySpec
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import org.json.JSONObject

internal class DosyncDeviceRevokedException(deviceId: String) :
    IllegalStateException("Sync device is revoked: $deviceId")

internal data class DosyncDeviceIdentity(
    val deviceId: String,
    val publicKeyBytes: ByteArray,
    val privateKey: PrivateKey,
) {
    init {
        require(deviceId.matches(Regex("[a-zA-Z0-9_-]{8,128}"))) { "Invalid sync device id" }
        require(publicKeyBytes.size in 32..512) { "Invalid sync device public key" }
    }
}

internal data class DosyncDeviceRegistration(
    val deviceId: String,
    val publicKeyBytes: ByteArray,
    val createdAtMillis: Long,
    val signatureBytes: ByteArray,
    val deviceLabel: String = "",
)

internal data class DosyncDeviceRevocation(
    val targetDeviceId: String,
    val revokerDeviceId: String,
    val targetHeadSequence: Long,
    val targetHeadBatchId: String,
    val revokedAtMillis: Long,
    val signatureBytes: ByteArray,
)


internal data class DosyncDeviceStatus(
    val deviceId: String,
    val keyFingerprint: String,
    val deviceLabel: String,
    val registeredAtMillis: Long,
    val headSequence: Long,
    val headBatchId: String,
    val revoked: Boolean,
    val currentDevice: Boolean,
)

internal data class DosyncDeviceRegistry(
    val registrations: Map<String, DosyncDeviceRegistration>,
    val revocations: Map<String, DosyncDeviceRevocation>,
) {
    fun isRevoked(deviceId: String): Boolean = revocations.containsKey(deviceId)
}

/** Device signing keys and authenticated registry objects for dosync/1. */
internal object DosyncDeviceCrypto {
    private const val SIGNATURE_ALGORITHM = "SHA256withECDSA"
    private const val KEY_ALGORITHM = "EC"
    private const val CURVE = "secp256r1"

    fun generateIdentity(deviceId: String): DosyncDeviceIdentity {
        val generator = KeyPairGenerator.getInstance(KEY_ALGORITHM)
        generator.initialize(ECGenParameterSpec(CURVE))
        val pair = generator.generateKeyPair()
        return DosyncDeviceIdentity(deviceId, pair.public.encoded, pair.private)
    }

    fun identityFromPersistedKeys(deviceId: String, publicKeyBytes: ByteArray, privateKeyBytes: ByteArray): DosyncDeviceIdentity {
        val privateKey = try {
            KeyFactory.getInstance(KEY_ALGORITHM).generatePrivate(PKCS8EncodedKeySpec(privateKeyBytes))
        } finally {
            privateKeyBytes.fill(0)
        }
        val identity = DosyncDeviceIdentity(deviceId, publicKeyBytes.copyOf(), privateKey)
        val proof = "dosync-device-key-check-$deviceId"
        require(verify(publicKeyBytes, proof, sign(identity, proof))) { "Sync device signing key pair mismatch" }
        return identity
    }

    fun sign(identity: DosyncDeviceIdentity, payload: String): ByteArray =
        Signature.getInstance(SIGNATURE_ALGORITHM).run {
            initSign(identity.privateKey)
            update(payload.toByteArray(Charsets.UTF_8))
            sign()
        }

    fun verify(publicKeyBytes: ByteArray, payload: String, signatureBytes: ByteArray): Boolean = runCatching {
        val publicKey = KeyFactory.getInstance(KEY_ALGORITHM).generatePublic(X509EncodedKeySpec(publicKeyBytes))
        Signature.getInstance(SIGNATURE_ALGORITHM).run {
            initVerify(publicKey)
            update(payload.toByteArray(Charsets.UTF_8))
            verify(signatureBytes)
        }
    }.getOrDefault(false)

    fun fingerprint(publicKeyBytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(publicKeyBytes)
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }

    fun registrationPayload(deviceId: String, publicKeyBytes: ByteArray, createdAtMillis: Long, deviceLabel: String): String =
        "dosync-device-registration-v1\n$deviceId\n${encodeKey(publicKeyBytes)}\n$createdAtMillis\n$deviceLabel"

    fun headPayload(head: DosyncHead): String =
        "dosync-head-v1\n${head.deviceId}\n${head.batchId}\n${head.sequence}\n${head.lamport}\n${head.updatedAtMillis}"

    fun revocationPayload(
        targetDeviceId: String,
        revokerDeviceId: String,
        targetHeadSequence: Long,
        targetHeadBatchId: String,
        revokedAtMillis: Long,
    ): String =
        "dosync-device-revocation-v1\n$targetDeviceId\n$revokerDeviceId\n$targetHeadSequence\n$targetHeadBatchId\n$revokedAtMillis"

    fun encodeKey(bytes: ByteArray): String = Base64.getEncoder().encodeToString(bytes)
    fun decodeKey(encoded: String): ByteArray = Base64.getDecoder().decode(encoded)
}

internal object DosyncDeviceRegistryCodec {
    private const val MAX_OBJECT_BYTES = 16 * 1024
    private val base64Regex = Regex("[A-Za-z0-9+/]+={0,2}")

    fun encodeRegistration(registration: DosyncDeviceRegistration): ByteArray {
        validateRegistration(registration)
        return JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("type", "device-registration")
            .put("deviceId", registration.deviceId)
            .put("publicKey", DosyncDeviceCrypto.encodeKey(registration.publicKeyBytes))
            .put("createdAtMillis", registration.createdAtMillis)
            .put("signatureAlgorithm", "SHA256withECDSA")
            .put("signature", DosyncDeviceCrypto.encodeKey(registration.signatureBytes))
            .put("deviceLabel", registration.deviceLabel)
            .toString().toByteArray(Charsets.UTF_8)
    }

    fun decodeRegistration(bytes: ByteArray): DosyncDeviceRegistration {
        require(bytes.size <= MAX_OBJECT_BYTES) { "Sync device registration is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "device-registration") { "Unsupported sync device object" }
        require(root.getString("signatureAlgorithm") == "SHA256withECDSA") { "Unsupported sync device signature" }
        return DosyncDeviceRegistration(
            deviceId = root.getString("deviceId"),
            publicKeyBytes = decodeCheckedKey(root.getString("publicKey")),
            createdAtMillis = root.getLong("createdAtMillis"),
            signatureBytes = decodeCheckedKey(root.getString("signature")),
            deviceLabel = root.optString("deviceLabel"),
        ).also {
            validateRegistration(it)
            require(DosyncDeviceCrypto.verify(it.publicKeyBytes, DosyncDeviceCrypto.registrationPayload(it.deviceId, it.publicKeyBytes, it.createdAtMillis, it.deviceLabel), it.signatureBytes)) {
                "Invalid sync device registration signature"
            }
        }
    }

    fun signedRegistration(identity: DosyncDeviceIdentity, createdAtMillis: Long, deviceLabel: String = ""): DosyncDeviceRegistration {
        val payload = DosyncDeviceCrypto.registrationPayload(identity.deviceId, identity.publicKeyBytes, createdAtMillis, deviceLabel)
        return DosyncDeviceRegistration(identity.deviceId, identity.publicKeyBytes.copyOf(), createdAtMillis, DosyncDeviceCrypto.sign(identity, payload), deviceLabel)
    }

    fun encodeRevocation(revocation: DosyncDeviceRevocation): ByteArray {
        validateRevocation(revocation)
        return JSONObject()
            .put("protocol", DOSYNC_PROTOCOL)
            .put("type", "device-revocation")
            .put("targetDeviceId", revocation.targetDeviceId)
            .put("revokerDeviceId", revocation.revokerDeviceId)
            .put("targetHeadSequence", revocation.targetHeadSequence)
            .put("targetHeadBatchId", revocation.targetHeadBatchId)
            .put("revokedAtMillis", revocation.revokedAtMillis)
            .put("signatureAlgorithm", "SHA256withECDSA")
            .put("signature", DosyncDeviceCrypto.encodeKey(revocation.signatureBytes))
            .toString().toByteArray(Charsets.UTF_8)
    }


    fun decodeRevocationRevokerId(bytes: ByteArray): String {
        require(bytes.size <= MAX_OBJECT_BYTES) { "Sync device revocation is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "device-revocation") { "Unsupported sync revocation object" }
        return root.getString("revokerDeviceId")
    }

    fun decodeRevocation(bytes: ByteArray, revokerPublicKeyBytes: ByteArray): DosyncDeviceRevocation {
        require(bytes.size <= MAX_OBJECT_BYTES) { "Sync device revocation is too large" }
        val root = JSONObject(String(bytes, Charsets.UTF_8))
        require(root.getString("protocol") == DOSYNC_PROTOCOL) { "Unsupported sync protocol" }
        require(root.getString("type") == "device-revocation") { "Unsupported sync revocation object" }
        require(root.getString("signatureAlgorithm") == "SHA256withECDSA") { "Unsupported sync device signature" }
        return DosyncDeviceRevocation(
            targetDeviceId = root.getString("targetDeviceId"),
            revokerDeviceId = root.getString("revokerDeviceId"),
            targetHeadSequence = root.getLong("targetHeadSequence"),
            targetHeadBatchId = root.getString("targetHeadBatchId"),
            revokedAtMillis = root.getLong("revokedAtMillis"),
            signatureBytes = decodeCheckedKey(root.getString("signature")),
        ).also {
            validateRevocation(it)
            require(DosyncDeviceCrypto.verify(
                revokerPublicKeyBytes,
                DosyncDeviceCrypto.revocationPayload(it.targetDeviceId, it.revokerDeviceId, it.targetHeadSequence, it.targetHeadBatchId, it.revokedAtMillis),
                it.signatureBytes,
            )) { "Invalid sync device revocation signature" }
        }
    }

    fun signedRevocation(
        revoker: DosyncDeviceIdentity,
        targetDeviceId: String,
        targetHeadSequence: Long,
        targetHeadBatchId: String,
        revokedAtMillis: Long,
    ): DosyncDeviceRevocation {
        val payload = DosyncDeviceCrypto.revocationPayload(targetDeviceId, revoker.deviceId, targetHeadSequence, targetHeadBatchId, revokedAtMillis)
        return DosyncDeviceRevocation(targetDeviceId, revoker.deviceId, targetHeadSequence, targetHeadBatchId, revokedAtMillis, DosyncDeviceCrypto.sign(revoker, payload))
    }

    private fun validateRegistration(registration: DosyncDeviceRegistration) {
        validId(registration.deviceId, "device")
        require(registration.publicKeyBytes.size in 32..512) { "Invalid sync device public key" }
        require(registration.createdAtMillis > 0L) { "Invalid sync device registration timestamp" }
        require(registration.signatureBytes.size in 16..256) { "Invalid sync device signature" }
        require(registration.deviceLabel.length <= 120 && registration.deviceLabel.none { it == '\n' || it == '\r' }) { "Invalid sync device label" }
    }

    private fun validateRevocation(revocation: DosyncDeviceRevocation) {
        validId(revocation.targetDeviceId, "target device")
        validId(revocation.revokerDeviceId, "revoker device")
        require(revocation.targetDeviceId != revocation.revokerDeviceId) { "Sync devices cannot revoke themselves" }
        require(revocation.targetHeadSequence in 0L..1_000_000_000L) { "Invalid revocation head sequence" }
        require(revocation.targetHeadBatchId.length <= 128) { "Invalid revocation head batch" }
        require((revocation.targetHeadSequence == 0L) == revocation.targetHeadBatchId.isEmpty()) { "Incomplete revocation head evidence" }
        require(revocation.revokedAtMillis > 0L) { "Invalid sync revocation timestamp" }
        require(revocation.signatureBytes.size in 16..256) { "Invalid sync device signature" }
    }

    private fun validId(value: String, label: String) {
        require(value.isNotBlank() && value.length <= 128 && value.none { it == '\n' || it == '\r' }) { "Invalid $label id" }
    }

    private fun decodeCheckedKey(encoded: String): ByteArray {
        require(encoded.matches(base64Regex) && encoded.length <= 1024) { "Invalid sync device key encoding" }
        return DosyncDeviceCrypto.decodeKey(encoded)
    }
}
