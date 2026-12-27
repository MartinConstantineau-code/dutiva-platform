package com.example.data.sync

import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.data.local.LocalDatabaseEncryption
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalKindBudgetRepository
import java.io.File
import java.security.MessageDigest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class GoogleDriveSyncRuntimeInstrumentedTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val databaseName = "kindbudget-drive-sync-runtime-test.db"
    private val remoteDatabaseName = "kindbudget-drive-sync-runtime-remote-test.db"

    @After
    fun cleanup() {
        GoogleDriveSyncSettingsStore(context).clear()
        context.getSharedPreferences("kindbudget_google_drive_sync", 0).edit()
            .remove("device_id")
            .remove("device_signing_key")
            .commit()
        deleteWithSidecars(context.getDatabasePath(databaseName))
        deleteWithSidecars(context.getDatabasePath(remoteDatabaseName))
        context.getSharedPreferences("kindbudget-drive-sync-runtime-security-test", 0).edit().clear().commit()
    }

    @Test
    fun explicitPairingAndManualSyncPublishEncryptedOperations() {
        cleanup()
        val database = encryptedDatabase()
        val store = LocalFinanceStore(database)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                val settings = runtime.pair(
                    ownerId = OWNER,
                    accountEmail = "owner@example.com",
                    passphrase = "runtime vault passphrase".toCharArray(),
                    createVault = true,
                )
                assertEquals("owner@example.com", runtime.currentSettings()?.accountEmail)
                assertNotNull(transport.read(DosyncEngine.VAULT_KEY_PATH))
                assertTrue(transport.read("protocol.txt")!!.contentEquals("dosync/1".toByteArray(Charsets.US_ASCII)))

                store.upsert(
                    OWNER,
                    listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", JSONObject().put("name", "Runtime groceries"))),
                    nowMillis = 1000L,
                )
                val result = runtime.syncNow(OWNER)

                val publish = result.publish
                assertNotNull(publish)
                assertEquals(1, publish!!.operationCount)
                assertEquals(0, store.pendingMutations(OWNER, 10).size)
                val batchBytes = transport.read(DosyncEngine.batchPath(publish.batchId))
                assertNotNull(batchBytes)
                assertFalse(batchBytes!!.toString(Charsets.UTF_8).contains("Runtime groceries"))
                assertEquals(settings, runtime.currentSettings())
                val devices = runtime.listDevices()
                assertEquals(1, devices.size)
                assertTrue(devices.single().currentDevice)
                assertFalse(devices.single().revoked)
                assertEquals(64, devices.single().keyFingerprint.length)
                assertTrue(devices.single().deviceLabel.isNotBlank())
            }
        } finally {
            database.close()
        }
    }


    @Test
    fun rejoinAfterUnpairKeepsStableDeviceIdentity() {
        cleanup()
        val database = encryptedDatabase()
        val store = LocalFinanceStore(database)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                val first = runtime.pair(OWNER, "owner@example.com", "runtime vault passphrase".toCharArray(), createVault = true)
                runtime.unpair()
                val second = runtime.pair(OWNER, "owner@example.com", "runtime vault passphrase".toCharArray(), createVault = false)

                assertEquals(first.deviceId, second.deviceId)
            }
        } finally {
            database.close()
        }
    }

    @Test
    fun joiningVaultImportsRemoteProfileAfterDiscardingSystemGeneratedDefault() {
        cleanup()
        val database = encryptedDatabase()
        val remoteDatabase = encryptedDatabase(remoteDatabaseName)
        val store = LocalFinanceStore(database)
        val remoteStore = LocalFinanceStore(remoteDatabase)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                val passphrase = "runtime vault passphrase".toCharArray()
                val identity = DosyncPairing.createVaultIdentity(transport, passphrase)
                val remoteOwner = "local_ffffffffffffffffffffffffffffffff"
                val remoteProfile = JSONObject()
                    .put("payloadVersion", 1)
                    .put("id", remoteOwner)
                    .put("userId", remoteOwner)
                    .put("displayName", "Original device")
                    .put("monthlyIncome", 4200.0)
                    .put("onboardingCompleted", true)
                remoteStore.upsert(remoteOwner, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, remoteOwner, remoteProfile)), nowMillis = 1000L)
                val remoteEngine = DosyncEngine(remoteStore, transport, identity.vaultKey, "device-remote-import-test", identity.ownerId, DosyncDeviceCrypto.generateIdentity("device-remote-import-test"))
                assertNotNull(remoteEngine.publish(remoteOwner))

                assertTrue(LocalKindBudgetRepository(store).ensureUserProfile(OWNER, "Friend").isSuccess)

                runtime.pair(OWNER, "owner@example.com", passphrase, createVault = false)
                val result = runtime.syncNow(OWNER)

                assertEquals(1, result.pull.applied)
                assertEquals(0, result.pull.conflicts)
                val document = store.observeDocuments(OWNER, LocalFinanceCollections.PROFILE).first().single()
                val imported = JSONObject(document.payloadJson)
                assertEquals(OWNER, document.documentId)
                assertEquals(OWNER, imported.getString("userId"))
                assertEquals(2, imported.getInt("payloadVersion"))
                assertEquals(420000L, imported.getLong("monthlyIncomeCents"))
                assertFalse(imported.has("monthlyIncome"))
                assertEquals(0L, store.observePendingMutationCount(OWNER).first())
            }
        } finally {
            database.close()
            remoteDatabase.close()
        }
    }

    @Test
    fun failedJoinDoesNotOverwriteExistingPairing() {
        cleanup()
        val database = encryptedDatabase()
        val store = LocalFinanceStore(database)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                val settings = runtime.pair(OWNER, "owner@example.com", "runtime vault passphrase".toCharArray(), createVault = true)
                var failure: Exception? = null
                try {
                    runtime.pair(OWNER, "owner@example.com", "wrong vault passphrase".toCharArray(), createVault = false)
                } catch (e: SyncVaultPassphraseException) {
                    failure = e
                }
                assertNotNull(failure)
                assertEquals(settings, runtime.currentSettings())
            }
        } finally {
            database.close()
        }
    }

    @Test
    fun unpairedManualSyncFailsClosed() {
        cleanup()
        val database = encryptedDatabase()
        val store = LocalFinanceStore(database)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                runtime.pair(OWNER, "owner@example.com", "runtime vault passphrase".toCharArray(), createVault = true)
                runtime.unpair()
                var failure: Exception? = null
                try {
                    runtime.syncNow(OWNER)
                } catch (e: GoogleDriveSyncNotPairedException) {
                    failure = e
                }
                assertNotNull(failure)
            }
        } finally {
            database.close()
        }
    }



    @Test
    fun manualCompactionCreatesCheckpointAndCollectsAcknowledgedHistory() {
        cleanup()
        val database = encryptedDatabase()
        val store = LocalFinanceStore(database)
        val transport = MemorySyncTransport()
        val settingsStore = GoogleDriveSyncSettingsStore(context)
        val runtime = GoogleDriveSyncRuntime(context, settingsStore, store) { transport }
        try {
            runBlocking {
                runtime.pair(OWNER, "owner@example.com", "runtime vault passphrase".toCharArray(), createVault = true)
                store.upsert(
                    OWNER,
                    listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload())),
                    nowMillis = 1000L,
                )
                val published = runtime.syncNow(OWNER).publish
                assertNotNull(published)
                val batchPath = DosyncEngine.batchPath(published!!.batchId)
                assertNotNull(transport.read(batchPath))

                val result = runtime.compactVault(OWNER)

                assertEquals(1, result.documentCount)
                assertEquals(1, result.coverageDeviceCount)
                assertEquals(0, result.pendingAcknowledgementCount)
                assertEquals(1, result.deletedBatchCount)
                assertEquals(null, transport.read(batchPath))
                val snapshotPath = DosyncEngine.snapshotPath(result.snapshotId)
                assertNotNull(transport.read(snapshotPath))
                assertFalse(transport.read(snapshotPath)!!.toString(Charsets.UTF_8).contains("Runtime compaction groceries"))
            }
        } finally {
            database.close()
        }
    }

    private class MemorySyncTransport : SyncObjectTransport {
        override val conditionalWriteScope = ConditionalWriteScope.PROCESS_LOCAL
        private val lock = Any()
        private val objects = mutableMapOf<String, ByteArray>()

        override suspend fun list(prefix: String, cursor: String?, limit: Int): SyncObjectPage {
            val refs = synchronized(lock) {
                objects.keys.filter { it.startsWith(prefix) }.sorted().map {
                    SyncObjectRef(it, objects.getValue(it).size.toLong(), token(objects.getValue(it)))
                }
            }
            val start = cursor?.let { marker -> refs.indexOfFirst { it.path > marker }.takeIf { it >= 0 } ?: refs.size } ?: 0
            val page = refs.drop(start).take(limit)
            val next = if (start + page.size < refs.size && page.isNotEmpty()) page.last().path else null
            return SyncObjectPage(page, next)
        }

        override suspend fun read(path: String): ByteArray? = synchronized(lock) {
            objects[path]?.copyOf()
        }

        override suspend fun writeIfAbsent(path: String, bytes: ByteArray): Boolean = synchronized(lock) {
            if (objects.containsKey(path)) false else {
                objects[path] = bytes.copyOf()
                true
            }
        }

        override suspend fun write(path: String, bytes: ByteArray): String = synchronized(lock) {
            objects[path] = bytes.copyOf()
            token(bytes)
        }

        override suspend fun writeIfMatch(path: String, expectedToken: String, bytes: ByteArray): SyncWriteResult = synchronized(lock) {
            val current = objects[path]?.let(::token) ?: "absent"
            if (current != expectedToken) return@synchronized SyncWriteResult.Conflict
            objects[path] = bytes.copyOf()
            SyncWriteResult.Written(token(bytes))
        }

        override suspend fun delete(path: String): Boolean = synchronized(lock) {
            objects.remove(path) != null
        }

        private fun token(bytes: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }


    private fun canonicalBudgetPayload(): JSONObject {
        val raw = JSONObject()
            .put("payloadVersion", 2)
            .put("id", "budget1")
            .put("userId", OWNER)
            .put("name", "Runtime compaction groceries")
            .put("iconKey", "groceries")
            .put("colorKey", "sage")
            .put("monthlyLimitCents", 12345L)
            .put("createdAtMillis", 1000L)
            .put("updatedAtMillis", 1000L)
        return com.example.data.local.LocalFinanceSerialization.encodeBudget(
            com.example.data.local.LocalFinanceSerialization.decodeBudget(raw)
        )
    }

    private fun encryptedDatabase(name: String = databaseName): LocalFinanceDatabase =
        Room.databaseBuilder(context, LocalFinanceDatabase::class.java, name)
            .openHelperFactory(
                LocalDatabaseEncryption.prepareAndCreateFactory(
                    context,
                    databaseName = name,
                    prefsName = "kindbudget-drive-sync-runtime-security-test-$name",
                    wrappingKeyAlias = "kindbudget-drive-sync-runtime-wrap-test-$name",
                )
            )
            .addMigrations(LocalFinanceDatabase.MIGRATION_1_2, LocalFinanceDatabase.MIGRATION_2_3, LocalFinanceDatabase.MIGRATION_3_4)
            .allowMainThreadQueries()
            .build()

    private fun deleteWithSidecars(file: File) {
        listOf(
            File(file.absolutePath + "-wal"),
            File(file.absolutePath + "-shm"),
            File(file.absolutePath + "-journal"),
            file,
        ).forEach { it.delete() }
    }

    private companion object {
        const val OWNER = "local_eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
    }
}
