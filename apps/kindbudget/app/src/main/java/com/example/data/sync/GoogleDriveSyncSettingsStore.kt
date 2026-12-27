package com.example.data.sync

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

internal class GoogleDriveSyncConfigurationException : IllegalStateException("Google Drive sync configuration cannot be unlocked")

internal data class GoogleDriveSyncSettings(
    val deviceId: String,
    val accountEmail: String,
    val vaultOwnerId: String,
    val pairedAtMillis: Long,
)

internal data class StoredGoogleDriveSyncSettings(
    val settings: GoogleDriveSyncSettings,
    val vaultKey: ByteArray,
)

/**
 * Device-local Google Drive sync configuration. The vault key and bound account email are wrapped
 * by Android Keystore; the user passphrase itself is never persisted. Losing this configuration
 * never destroys the remote vault, but the passphrase is required to join it again.
 */
internal class GoogleDriveSyncSettingsStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun save(settings: GoogleDriveSyncSettings, vaultKey: ByteArray) {
        validate(settings)
        require(vaultKey.size == DosyncCrypto.VAULT_KEY_BYTES) { "Invalid sync vault key" }
        val wrappedKey = encrypt(vaultKey)
        val wrappedEmail = encrypt(settings.accountEmail.toByteArray(Charsets.UTF_8))
        val json = JSONObject()
            .put("version", VERSION)
            .put("deviceId", settings.deviceId)
            .put("vaultOwnerId", settings.vaultOwnerId)
            .put("pairedAtMillis", settings.pairedAtMillis)
            .put("vaultKey", wrappedKey.first.encode())
            .put("vaultKeyIv", wrappedKey.second.encode())
            .put("accountEmail", wrappedEmail.first.encode())
            .put("accountEmailIv", wrappedEmail.second.encode())
            .toString()
        check(prefs.edit().putString(KEY_CONFIG, json).commit()) {
            "Could not persist Google Drive sync configuration"
        }
    }

    fun loadMetadata(): GoogleDriveSyncSettings? {
        val json = prefs.getString(KEY_CONFIG, null) ?: return null
        try {
            val encoded = parse(json)
            val email = String(decrypt(encoded.accountEmail, encoded.accountEmailIv), Charsets.UTF_8)
            val settings = GoogleDriveSyncSettings(
                deviceId = encoded.deviceId,
                accountEmail = email,
                vaultOwnerId = encoded.vaultOwnerId,
                pairedAtMillis = encoded.pairedAtMillis,
            )
            validate(settings)
            return settings
        } catch (failure: Exception) {
            throw GoogleDriveSyncConfigurationException()
        }
    }

    fun loadFull(): StoredGoogleDriveSyncSettings? {
        val json = prefs.getString(KEY_CONFIG, null) ?: return null
        try {
            val encoded = parse(json)
            val email = String(decrypt(encoded.accountEmail, encoded.accountEmailIv), Charsets.UTF_8)
            val key = decrypt(encoded.vaultKey, encoded.vaultKeyIv)
            val settings = GoogleDriveSyncSettings(
                deviceId = encoded.deviceId,
                accountEmail = email,
                vaultOwnerId = encoded.vaultOwnerId,
                pairedAtMillis = encoded.pairedAtMillis,
            )
            validate(settings)
            require(key.size == DosyncCrypto.VAULT_KEY_BYTES) { "Invalid stored sync vault key" }
            return StoredGoogleDriveSyncSettings(settings, key)
        } catch (failure: Exception) {
            throw GoogleDriveSyncConfigurationException()
        }
    }

    fun clear() {
        prefs.edit().remove(KEY_CONFIG).apply()
    }

    /**
     * Stable random identity for this app installation. It intentionally survives unpairing because
     * unpairing is not remote revocation and the local mutation lineage belongs to the same device.
     */
    fun getOrCreateDeviceId(): String {
        prefs.getString(KEY_DEVICE_ID, null)?.takeIf { it.matches(Regex("syncdev_[a-f0-9]{32}")) }?.let { return it }
        val migrated = runCatching { loadMetadata()?.deviceId }.getOrNull()
            ?.takeIf { it.matches(Regex("syncdev_[a-f0-9]{32}")) }
        val deviceId = migrated ?: newDeviceId()
        check(prefs.edit().putString(KEY_DEVICE_ID, deviceId).commit()) {
            "Could not persist Google Drive sync device identity"
        }
        return deviceId
    }


    /**
     * Stable signing identity for this app installation. Like the random device ID, it intentionally
     * survives unpairing: unpairing is not remote revocation and historical heads remain attributable
     * to the same device key.
     */
    fun getOrCreateDeviceIdentity(): DosyncDeviceIdentity {
        val deviceId = getOrCreateDeviceId()
        prefs.getString(KEY_DEVICE_SIGNING_KEY, null)?.let { json ->
            try {
                val obj = JSONObject(json)
                require(obj.getInt("version") == VERSION) { "Unsupported sync device key version" }
                require(obj.getString("deviceId") == deviceId) { "Sync device key identity mismatch" }
                val publicKey = obj.getString("publicKey").decode()
                val privateKey = decrypt(
                    obj.getString("privateKey").decode(),
                    obj.getString("privateKeyIv").decode(),
                )
                return DosyncDeviceCrypto.identityFromPersistedKeys(deviceId, publicKey, privateKey)
            } catch (failure: Exception) {
                throw GoogleDriveSyncConfigurationException()
            }
        }
        val identity = DosyncDeviceCrypto.generateIdentity(deviceId)
        val privateKeyBytes = identity.privateKey.encoded
        val wrappedPrivate = encrypt(privateKeyBytes)
        val json = JSONObject()
            .put("version", VERSION)
            .put("deviceId", deviceId)
            .put("publicKey", publicKeyBytesEncode(identity.publicKeyBytes))
            .put("privateKey", wrappedPrivate.first.encode())
            .put("privateKeyIv", wrappedPrivate.second.encode())
            .toString()
        check(prefs.edit().putString(KEY_DEVICE_SIGNING_KEY, json).commit()) {
            "Could not persist Google Drive sync device signing key"
        }
        privateKeyBytes.fill(0)
        return identity
    }

    fun newDeviceId(): String {
        val bytes = ByteArray(16).also(SecureRandom()::nextBytes)
        return "syncdev_" + bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private data class EncodedSettings(
        val deviceId: String,
        val vaultOwnerId: String,
        val pairedAtMillis: Long,
        val vaultKey: ByteArray,
        val vaultKeyIv: ByteArray,
        val accountEmail: ByteArray,
        val accountEmailIv: ByteArray,
    )

    private fun parse(json: String): EncodedSettings {
        val obj = JSONObject(json)
        require(obj.getInt("version") == VERSION) { "Unsupported Google Drive sync configuration" }
        return EncodedSettings(
            deviceId = obj.getString("deviceId"),
            vaultOwnerId = obj.getString("vaultOwnerId"),
            pairedAtMillis = obj.getLong("pairedAtMillis"),
            vaultKey = obj.getString("vaultKey").decode(),
            vaultKeyIv = obj.getString("vaultKeyIv").decode(),
            accountEmail = obj.getString("accountEmail").decode(),
            accountEmailIv = obj.getString("accountEmailIv").decode(),
        )
    }

    private fun validate(settings: GoogleDriveSyncSettings) {
        require(settings.deviceId.matches(Regex("syncdev_[a-f0-9]{32}"))) { "Invalid sync device id" }
        require(settings.vaultOwnerId.matches(Regex("sync_[a-f0-9]{32}"))) { "Invalid sync owner id" }
        require(settings.pairedAtMillis > 0L) { "Invalid sync pairing time" }
        require(settings.accountEmail.length in 3..254 && settings.accountEmail.matches(Regex("[^@\\s]+@[^@\\s]+"))) {
            "Invalid Google account email"
        }
    }

    private fun wrappingKey(): java.security.Key {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        if (!store.containsAlias(KEY_ALIAS)) {
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
            generator.init(
                KeyGenParameterSpec.Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generator.generateKey()
        }
        return store.getKey(KEY_ALIAS, null)
    }

    private fun encrypt(plaintext: ByteArray): Pair<ByteArray, ByteArray> {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, wrappingKey())
        return cipher.doFinal(plaintext) to cipher.iv
    }

    private fun decrypt(ciphertext: ByteArray, iv: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, wrappingKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
        return cipher.doFinal(ciphertext)
    }

    private fun publicKeyBytesEncode(bytes: ByteArray): String = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun ByteArray.encode(): String = Base64.encodeToString(this, Base64.NO_WRAP)
    private fun String.decode(): ByteArray = Base64.decode(this, Base64.NO_WRAP)

    private companion object {
        const val PREFS = "kindbudget_google_drive_sync"
        const val KEY_CONFIG = "configuration"
        const val KEY_DEVICE_ID = "device_id"
        const val KEY_DEVICE_SIGNING_KEY = "device_signing_key"
        const val KEYSTORE = "AndroidKeyStore"
        const val KEY_ALIAS = "kindbudget-drive-sync-wrap-v1"
        const val GCM_TAG_BITS = 128
        const val VERSION = 1
    }
}
