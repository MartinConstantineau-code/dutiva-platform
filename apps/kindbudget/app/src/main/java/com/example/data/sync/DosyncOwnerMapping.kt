package com.example.data.sync

import com.example.data.local.LocalMutationEntity
import java.security.MessageDigest
import java.security.SecureRandom
import org.json.JSONObject

/**
 * Maps the canonical shared vault identity into each device's independent local-owner namespace.
 *
 * Local owner IDs remain device/cloud-account specific. Sync payloads instead use one owner identity
 * derived inside the encrypted vault, then translate only the contract-level owner fields (`id` and
 * `userId`) at the vault boundary. Document identity stays in the mutation key.
 */
internal object DosyncOwnerMapping {
    private val random = SecureRandom()

    fun newOwnerId(): String {
        val bytes = ByteArray(16).also(random::nextBytes)
        return "sync_" + bytes.joinToString("") { byte -> "%02x".format(byte) }
    }

    fun sharedOwnerId(vaultKey: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update("dosync-owner-v1".toByteArray(Charsets.US_ASCII))
        digest.update(0)
        digest.update(vaultKey)
        val hex = digest.digest().joinToString("") { byte -> "%02x".format(byte) }
        return "sync_" + hex.take(32)
    }

    fun mapMutation(mutation: LocalMutationEntity, sourceOwner: String, targetOwner: String): LocalMutationEntity {
        if (sourceOwner == targetOwner) return mutation
        return mutation.copy(
            ownerId = targetOwner,
            documentId = mapDocumentId(mutation.documentId, sourceOwner, targetOwner),
            payloadJson = mutation.payloadJson?.let { mapPayloadOwner(it, sourceOwner, targetOwner) },
        )
    }

    fun mapDocumentId(documentId: String, sourceOwner: String, targetOwner: String): String =
        if (documentId == sourceOwner) targetOwner else documentId

    fun mapPayloadOwner(payloadJson: String, sourceOwner: String, targetOwner: String): String {
        val payload = JSONObject(payloadJson)
        for (key in listOf("id", "userId")) {
            if (payload.optString(key) == sourceOwner) payload.put(key, targetOwner)
        }
        return payload.toString()
    }
}
