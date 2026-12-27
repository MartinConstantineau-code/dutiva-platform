package com.example.data.sync

import com.example.data.PassphraseBackupCrypto
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

internal class DosyncVaultIdentity(
    val vaultKey: ByteArray,
    val ownerId: String,
)

/** Authenticated object encryption and passphrase wrapping for Dutiva Object Sync v1. */
internal object DosyncCrypto {
    const val VAULT_KEY_BYTES = 32
    const val MAX_BATCH_BYTES = 16 * 1024 * 1024
    private const val IV_BYTES = 12
    private const val TAG_BYTES = 16
    private const val VAULT_OWNER_ID_BYTES = 37
    private val BATCH_MAGIC = "DOSYNCB1".toByteArray(Charsets.US_ASCII)
    private val KEY_MAGIC = "DOSYNCK1".toByteArray(Charsets.US_ASCII)
    private val random = SecureRandom()

    fun generateVaultKey(): ByteArray = ByteArray(VAULT_KEY_BYTES).also(random::nextBytes)

    fun wrapVaultIdentity(vaultKey: ByteArray, ownerId: String, passphrase: CharArray): ByteArray {
        require(vaultKey.size == VAULT_KEY_BYTES) { "Invalid sync vault key" }
        require(ownerId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync owner id" }
        val plaintext = vaultKey + ownerId.toByteArray(Charsets.US_ASCII)
        return try {
            PassphraseBackupCrypto.encrypt(plaintext, passphrase, KEY_MAGIC, 4 * 1024)
        } finally {
            plaintext.fill(0)
        }
    }

    fun unwrapVaultIdentity(wrapped: ByteArray, passphrase: CharArray): DosyncVaultIdentity {
        val plaintext = PassphraseBackupCrypto.decrypt(wrapped, passphrase, KEY_MAGIC, 4 * 1024)
        return try {
            require(plaintext.size == VAULT_KEY_BYTES + VAULT_OWNER_ID_BYTES) { "Invalid sync vault identity" }
            val ownerId = String(plaintext, VAULT_KEY_BYTES, VAULT_OWNER_ID_BYTES, Charsets.US_ASCII)
            require(ownerId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync owner id" }
            DosyncVaultIdentity(
                vaultKey = plaintext.copyOfRange(0, VAULT_KEY_BYTES),
                ownerId = ownerId,
            )
        } finally {
            plaintext.fill(0)
        }
    }

    fun encrypt(plaintext: ByteArray, vaultKey: ByteArray, maxBytes: Int = MAX_BATCH_BYTES): ByteArray {
        require(vaultKey.size == VAULT_KEY_BYTES) { "Invalid sync vault key" }
        require(plaintext.size <= maxBytes - BATCH_MAGIC.size - IV_BYTES - TAG_BYTES) { "Sync object is too large" }
        val iv = ByteArray(IV_BYTES).also(random::nextBytes)
        val header = BATCH_MAGIC + iv
        val cipher = cipher(Cipher.ENCRYPT_MODE, vaultKey, iv)
        cipher.updateAAD(header)
        return header + cipher.doFinal(plaintext)
    }

    fun decrypt(bytes: ByteArray, vaultKey: ByteArray, maxBytes: Int = MAX_BATCH_BYTES): ByteArray {
        val headerSize = BATCH_MAGIC.size + IV_BYTES
        require(vaultKey.size == VAULT_KEY_BYTES) { "Invalid sync vault key" }
        require(bytes.size in (headerSize + TAG_BYTES)..maxBytes) { "Invalid sync object size" }
        require(bytes.copyOfRange(0, BATCH_MAGIC.size).contentEquals(BATCH_MAGIC)) { "Unsupported sync object format" }
        val iv = bytes.copyOfRange(BATCH_MAGIC.size, headerSize)
        val cipher = cipher(Cipher.DECRYPT_MODE, vaultKey, iv)
        cipher.updateAAD(bytes.copyOfRange(0, headerSize))
        return cipher.doFinal(bytes, headerSize, bytes.size - headerSize)
    }

    private fun cipher(mode: Int, vaultKey: ByteArray, iv: ByteArray): Cipher {
        val key = vaultKey.copyOf()
        return try {
            Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
            }
        } finally {
            key.fill(0)
        }
    }
}
