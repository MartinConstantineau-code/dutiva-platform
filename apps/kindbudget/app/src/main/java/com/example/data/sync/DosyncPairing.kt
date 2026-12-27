package com.example.data.sync

import java.security.GeneralSecurityException

/** The vault already exists, so an explicit create operation must not silently join or overwrite it. */
internal class SyncVaultAlreadyExistsException : IllegalStateException("Sync vault already exists")

/** A join operation was requested before any vault identity exists. */
internal class SyncVaultNotFoundException : IllegalStateException("Sync vault does not exist")

/** The wrapped vault identity could not be authenticated with the supplied passphrase. */
internal class SyncVaultPassphraseException : IllegalStateException("Sync vault passphrase is incorrect")

/**
 * Explicit pairing operations. Unlike the lower-level bootstrap helper, these operations never
 * silently choose between creation and joining. That distinction is user-controlled because cloud
 * object stores cannot provide distributed atomic enrollment semantics.
 */
internal object DosyncPairing {
    suspend fun createVaultIdentity(transport: SyncObjectTransport, passphrase: CharArray): DosyncVaultIdentity {
        require(passphrase.size in 12..256) { "Sync passphrase must contain 12 to 256 characters" }
        if (transport.read(DosyncEngine.VAULT_KEY_PATH) != null) throw SyncVaultAlreadyExistsException()

        val key = DosyncCrypto.generateVaultKey()
        val ownerId = DosyncOwnerMapping.newOwnerId()
        val wrapped = DosyncCrypto.wrapVaultIdentity(key, ownerId, passphrase)
        if (!transport.writeIfAbsent(DosyncEngine.VAULT_KEY_PATH, wrapped)) {
            key.fill(0)
            throw SyncVaultAlreadyExistsException()
        }

        // Read back and authenticate the object before declaring pairing successful. A provider
        // write that is corrupt or immediately unreadable must fail closed instead of leaving the
        // device apparently paired to an unusable vault.
        val written = transport.read(DosyncEngine.VAULT_KEY_PATH)
            ?: throw IllegalStateException("Sync vault identity disappeared immediately after creation")
        return try {
            val identity = DosyncCrypto.unwrapVaultIdentity(written, passphrase)
            require(identity.vaultKey.contentEquals(key) && identity.ownerId == ownerId) {
                "Sync vault identity changed during creation"
            }
            identity
        } finally {
            key.fill(0)
        }
    }

    suspend fun joinVaultIdentity(transport: SyncObjectTransport, passphrase: CharArray): DosyncVaultIdentity {
        require(passphrase.size in 12..256) { "Sync passphrase must contain 12 to 256 characters" }
        val wrapped = transport.read(DosyncEngine.VAULT_KEY_PATH) ?: throw SyncVaultNotFoundException()
        return try {
            DosyncCrypto.unwrapVaultIdentity(wrapped, passphrase)
        } catch (_: GeneralSecurityException) {
            throw SyncVaultPassphraseException()
        } catch (_: IllegalArgumentException) {
            throw SyncVaultPassphraseException()
        }
    }
}
