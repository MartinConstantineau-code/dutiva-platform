package com.example.data.sync

import android.os.Build

import android.content.Context
import com.example.data.PersonalFinanceStoreFactory
import com.example.data.local.LocalDocumentEntity
import com.example.data.local.LocalFinanceStore
import com.example.data.local.SyncConflictEntity
import com.example.data.local.SyncConflictResolution
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

internal class GoogleDriveSyncNotPairedException : IllegalStateException("Google Drive sync is not paired")

/**
 * Runtime wiring for explicit Google Drive pairing and manual synchronization. The vault key is
 * decrypted only for the duration of pairing or a sync cycle.
 */
internal class GoogleDriveSyncRuntime(
    private val context: Context,
    private val settingsStore: GoogleDriveSyncSettingsStore = GoogleDriveSyncSettingsStore(context),
    private val store: LocalFinanceStore = LocalFinanceStore.get(context),
    private val transportOverride: ((String) -> SyncObjectTransport)? = null,
) {
    private val syncMutex = Mutex()
    private val tokenProviders = mutableMapOf<String, GoogleDriveAccessTokenProvider>()

    internal fun accessTokenProvider(accountEmail: String): GoogleDriveAccessTokenProvider =
        synchronized(tokenProviders) {
            tokenProviders.getOrPut(accountEmail) {
                GoogleDriveAccessTokenProvider(context, accountEmail = accountEmail)
            }
        }

    fun currentSettings(): GoogleDriveSyncSettings? = settingsStore.loadMetadata()

    fun observeSyncConflicts(ownerId: String): Flow<List<SyncConflictEntity>> {
        val vaultOwnerId = try {
            settingsStore.loadMetadata()?.vaultOwnerId
        } catch (_: GoogleDriveSyncConfigurationException) {
            null
        } ?: return flowOf(emptyList())
        return store.observeSyncConflicts(ownerId, vaultOwnerId)
    }

    suspend fun conflictDocument(ownerId: String, collection: String, documentId: String): LocalDocumentEntity? =
        withContext(Dispatchers.IO) { store.getAnyDocument(ownerId, collection, documentId) }

    suspend fun resolveConflict(
        ownerId: String,
        conflict: SyncConflictEntity,
        resolution: SyncConflictResolution,
    ): Boolean = withContext(Dispatchers.IO) {
        val vaultOwnerId = settingsStore.loadMetadata()?.vaultOwnerId ?: throw GoogleDriveSyncNotPairedException()
        store.resolveSyncConflict(ownerId, conflict.collection, conflict.documentId, conflict.mutationId, resolution, syncVaultId = vaultOwnerId)
    }

    fun unpair() {
        settingsStore.clear()
        synchronized(tokenProviders) { tokenProviders.clear() }
    }

    suspend fun pair(
        ownerId: String,
        accountEmail: String,
        passphrase: CharArray,
        createVault: Boolean,
    ): GoogleDriveSyncSettings = syncMutex.withLock {
        withContext(Dispatchers.IO) {
            require(PersonalFinanceStoreFactory.isLocalOwner(ownerId)) { "Google Drive sync currently requires a local KindBudget account" }
            val transport = transport(accountEmail)
            val identity = if (createVault) {
                DosyncPairing.createVaultIdentity(transport, passphrase)
            } else {
                DosyncPairing.joinVaultIdentity(transport, passphrase)
            }
            try {
                val settings = GoogleDriveSyncSettings(
                    deviceId = settingsStore.getOrCreateDeviceId(),
                    accountEmail = accountEmail.trim(),
                    vaultOwnerId = identity.ownerId,
                    pairedAtMillis = System.currentTimeMillis(),
                )
                val engine = engine(transport, identity.vaultKey, settings)
                engine.ensureDeviceRegistered()
                settingsStore.save(settings, identity.vaultKey)
                settings
            } finally {
                identity.vaultKey.fill(0)
            }
        }
    }

    suspend fun syncNow(ownerId: String): DosyncCycleResult = syncMutex.withLock {
        withContext(Dispatchers.IO) {
            require(PersonalFinanceStoreFactory.isLocalOwner(ownerId)) { "Google Drive sync currently requires a local KindBudget account" }
            val stored = settingsStore.loadFull() ?: throw GoogleDriveSyncNotPairedException()
            try {
                val transport = transport(stored.settings.accountEmail)
                engine(transport, stored.vaultKey, stored.settings).syncOnce(ownerId)
            } finally {
                stored.vaultKey.fill(0)
            }
        }
    }


    suspend fun listDevices(): List<DosyncDeviceStatus> = syncMutex.withLock {
        withContext(Dispatchers.IO) {
            val stored = settingsStore.loadFull() ?: throw GoogleDriveSyncNotPairedException()
            try {
                val transport = transport(stored.settings.accountEmail)
                engine(transport, stored.vaultKey, stored.settings).deviceStatuses()
            } finally {
                stored.vaultKey.fill(0)
            }
        }
    }

    suspend fun revokeDevice(targetDeviceId: String) = syncMutex.withLock {
        withContext(Dispatchers.IO) {
            val stored = settingsStore.loadFull() ?: throw GoogleDriveSyncNotPairedException()
            try {
                val transport = transport(stored.settings.accountEmail)
                engine(transport, stored.vaultKey, stored.settings).revokeDevice(targetDeviceId)
            } finally {
                stored.vaultKey.fill(0)
            }
        }
    }


    suspend fun compactVault(ownerId: String): DosyncCompactionResult = syncMutex.withLock {
        withContext(Dispatchers.IO) {
            require(PersonalFinanceStoreFactory.isLocalOwner(ownerId)) { "Google Drive sync currently requires a local KindBudget account" }
            val stored = settingsStore.loadFull() ?: throw GoogleDriveSyncNotPairedException()
            try {
                val transport = transport(stored.settings.accountEmail)
                engine(transport, stored.vaultKey, stored.settings).compactVault(ownerId)
            } finally {
                stored.vaultKey.fill(0)
            }
        }
    }

    private fun engine(
        transport: SyncObjectTransport,
        vaultKey: ByteArray,
        settings: GoogleDriveSyncSettings,
    ): DosyncEngine = DosyncEngine(
        store = store,
        transport = transport,
        vaultKey = vaultKey,
        deviceId = settings.deviceId,
        vaultOwnerId = settings.vaultOwnerId,
        deviceIdentity = settingsStore.getOrCreateDeviceIdentity(),
        deviceLabel = listOf(Build.MANUFACTURER, Build.MODEL).filter { it.isNotBlank() }.joinToString(" ").ifBlank { "Android device" },
    )

    private fun transport(accountEmail: String): SyncObjectTransport =
        transportOverride?.invoke(accountEmail) ?: GoogleDriveSyncTransport(accessTokenProvider(accountEmail))
}
