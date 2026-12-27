package com.example.data

import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/** Shared authenticated passphrase envelope used by KindBudget backup formats. */
internal object PassphraseBackupCrypto {
    private const val SALT_BYTES = 16
    private const val IV_BYTES = 12
    private const val TAG_BYTES = 16
    private const val ITERATIONS = 600_000

    fun encrypt(plain: ByteArray, password: CharArray, magic: ByteArray, maxFileBytes: Int): ByteArray {
        require(password.size in 12..256)
        require(plain.size <= maxFileBytes - magic.size - SALT_BYTES - IV_BYTES - TAG_BYTES)
        val rng = SecureRandom()
        val salt = ByteArray(SALT_BYTES).also(rng::nextBytes)
        val iv = ByteArray(IV_BYTES).also(rng::nextBytes)
        val header = magic + salt + iv
        val cipher = cipher(Cipher.ENCRYPT_MODE, password, salt, iv)
        cipher.updateAAD(header)
        return header + cipher.doFinal(plain)
    }

    fun decrypt(bytes: ByteArray, password: CharArray, magic: ByteArray, maxFileBytes: Int): ByteArray {
        val headerSize = magic.size + SALT_BYTES + IV_BYTES
        require(password.size in 12..256 && bytes.size in (headerSize + TAG_BYTES)..maxFileBytes)
        require(bytes.copyOfRange(0, magic.size).contentEquals(magic)) { "Unsupported backup format." }
        val salt = bytes.copyOfRange(magic.size, magic.size + SALT_BYTES)
        val iv = bytes.copyOfRange(magic.size + SALT_BYTES, headerSize)
        val cipher = cipher(Cipher.DECRYPT_MODE, password, salt, iv)
        cipher.updateAAD(bytes.copyOfRange(0, headerSize))
        return cipher.doFinal(bytes, headerSize, bytes.size - headerSize)
    }

    fun headerSize(magic: ByteArray): Int = magic.size + SALT_BYTES + IV_BYTES

    private fun cipher(mode: Int, password: CharArray, salt: ByteArray, iv: ByteArray): Cipher {
        val spec = PBEKeySpec(password, salt, ITERATIONS, 256)
        val key = try { SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded }
            finally { spec.clearPassword() }
        return try {
            Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(mode, SecretKeySpec(key, "AES"), GCMParameterSpec(128, iv))
            }
        } finally { key.fill(0) }
    }
}
