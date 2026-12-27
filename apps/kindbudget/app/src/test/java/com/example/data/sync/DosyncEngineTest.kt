package com.example.data.sync

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.LocalDocumentDelete
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import java.io.File
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class DosyncEngineTest {
  private lateinit var context: Context
  private lateinit var root: File
  private val databases = mutableListOf<LocalFinanceDatabase>()

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    root = File(context.cacheDir, "dosync-test-${System.nanoTime()}")
  }

  @After
  fun tearDown() {
    databases.forEach { it.close() }
    root.deleteRecursively()
  }

  @Test
  fun `encrypted operation batches synchronize two independent local stores exactly once`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val passphrase = "correct sync passphrase".toCharArray()
    val key = DosyncVaultBootstrap.createOrUnlockVaultKey(transport, passphrase)
    val unwrapped = DosyncVaultBootstrap.createOrUnlockVaultKey(transport, passphrase)
    assertTrue(key.contentEquals(unwrapped))

    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)

    val published = engineA.publish(OWNER)

    assertNotNull(published)
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
    val batchFile = File(root, DosyncEngine.batchPath(published!!.batchId))
    assertTrue(batchFile.isFile)
    assertFalse(batchFile.readBytes().toString(Charsets.UTF_8).contains("Groceries"))

    val firstPull = engineB.pull(OWNER)
    assertEquals(1, firstPull.applied)
    assertEquals(0, firstPull.conflicts)
    val document = storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single()
    assertEquals("Groceries", JSONObject(document.payloadJson).getString("name"))
    assertEquals(1L, document.revision)

    val secondPull = engineB.pull(OWNER)
    assertEquals(0, secondPull.applied)
    assertTrue(secondPull.skippedDuplicates > 0)
  }

  @Test
  fun `updates and deletes propagate without overwriting newer local work`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Food"))), nowMillis = 2000L)
    engineB.publish(OWNER)
    val pullA = engineA.pull(OWNER)
    assertEquals(1, pullA.applied)
    assertEquals("Food", JSONObject(storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))

    storeB.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.BUDGETS, "budget1")), nowMillis = 3000L)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    assertTrue(storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `concurrent revision forks are preserved as explicit conflicts`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A local edit"))), nowMillis = 2000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("B local edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)

    val pullA = engineA.pull(OWNER)
    val pullB = engineB.pull(OWNER)

    assertEquals(1, pullA.conflicts)
    assertEquals(1, pullB.conflicts)
    assertEquals("A local edit", JSONObject(storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
    assertEquals("B local edit", JSONObject(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
    assertEquals(1L, storeA.observeSyncConflictCount(OWNER).first())
    assertEquals(1L, storeB.observeSyncConflictCount(OWNER).first())
  }

  @Test
  fun `dependent edits do not reuse a matching revision number across diverged content`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A first edit"))), nowMillis = 2000L)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A dependent edit"))), nowMillis = 3000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("B local edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)

    val result = engineB.pull(OWNER)

    assertEquals(2, result.conflicts)
    assertEquals("B local edit", JSONObject(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
  }

  @Test
  fun `one conflicting write rejects the whole atomic transaction group`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(
      OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("one")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("two")),
      ),
      nowMillis = 1000L,
    )
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    storeA.upsert(
      OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("atomic one")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("atomic two")),
      ),
      nowMillis = 2000L,
    )
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("local fork"))), nowMillis = 2000L)
    engineA.publish(OWNER)

    val result = engineB.pull(OWNER)

    assertEquals(2, result.conflicts)
    val documents = storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().associateBy { it.documentId }
    assertEquals("one", JSONObject(documents.getValue("budget1").payloadJson).getString("name"))
    assertEquals("local fork", JSONObject(documents.getValue("budget2").payloadJson).getString("name"))
  }

  @Test
  fun `recreating a deleted document converges through the exact tombstone base`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "payday", payload("old plan"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.RECURRING_RULES, "payday")), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first().isEmpty())

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "payday", payload("recreated plan"))), nowMillis = 3000L)
    engineA.publish(OWNER)
    val result = engineB.pull(OWNER)

    assertEquals(1, result.applied)
    assertEquals(0, result.conflicts)
    assertEquals("recreated plan", JSONObject(storeB.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first().single().payloadJson).getString("name"))
  }

  @Test
  fun `clock skewed remote edits keep backup timestamp ordering`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("created"))), nowMillis = 5000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("skewed update"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    val updated = storeB.backupDocuments(OWNER).single()
    assertTrue(updated.createdAtMillis <= updated.updatedAtMillis)

    storeA.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.BUDGETS, "budget1")), nowMillis = 500L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    val deleted = storeB.backupDocuments(OWNER).single()
    assertTrue(deleted.createdAtMillis <= deleted.updatedAtMillis)
  }

  @Test
  fun `provider rollback of an authenticated device head fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")
    val headFile = File(root, "epochs/1/heads/device-a-test.head")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("one"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    val firstHeadBytes = headFile.readBytes()
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("two"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    headFile.writeBytes(firstHeadBytes)

    try {
      engineB.pull(OWNER)
      fail("Expected sync head rollback failure")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("rolled back"))
    }
  }

  @Test
  fun `missing immutable parent fails closed instead of applying descendant operations`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("one"))), nowMillis = 1000L)
    val first = engineA.publish(OWNER)!!
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("two"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    assertTrue(File(root, DosyncEngine.batchPath(first.batchId)).delete())

    try {
      engineB.pull(OWNER)
      fail("Expected missing parent failure")
    } catch (expected: IllegalStateException) {
      assertTrue(expected.message.orEmpty().contains("missing an immutable batch"))
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `backup snapshot mutations preserve final revisions on an empty receiving device`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val restored = store()
    val emptyReceiver = store()
    val engineRestored = DosyncEngine(restored, transport, key, "device-a-test")
    val engineReceiver = DosyncEngine(emptyReceiver, transport, key, "device-b-test")

    restored.transact(OWNER, nowMillis = 1000L) { tx ->
      tx.restoreDocument(
        collection = LocalFinanceCollections.BUDGETS,
        documentId = "budget1",
        payload = payload("restored"),
        createdAtMillis = 100L,
        updatedAtMillis = 900L,
        revision = 3L,
        deleted = false,
      )
      tx.restoreDocument(
        collection = LocalFinanceCollections.BUDGETS,
        documentId = "deleted-budget",
        payload = payload("deleted"),
        createdAtMillis = 100L,
        updatedAtMillis = 900L,
        revision = 4L,
        deleted = true,
      )
    }

    engineRestored.publish(OWNER)
    val result = engineReceiver.pull(OWNER)

    assertEquals(2, result.applied)
    assertEquals(0, result.conflicts)
    val documents = emptyReceiver.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first()
    assertEquals(1, documents.size)
    assertEquals(3L, documents.single().revision)
  }

  @Test
  fun `head-write failure leaves an orphan batch that exact retry reuses`() = runTest {
    val delegate = LocalFilesystemSyncTransport(root)
    val transport = FailFirstHeadWriteTransport(delegate)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("retry"))), nowMillis = 1000L)

    try {
      engineA.publish(OWNER)
      fail("Expected first head write failure")
    } catch (_: java.io.IOException) {
    }
    val orphanedId = File(root, "epochs/1/batches").listFiles().orEmpty().single().name.removeSuffix(".op")

    val published = engineA.publish(OWNER)

    assertEquals(orphanedId, published!!.batchId)
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `retry after missing publish acknowledgement extends the visible device chain`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val databaseA = databases.last()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("retry chain"))), nowMillis = 1000L)
    val originalMutations = storeA.pendingMutations(OWNER, 10)

    val first = engineA.publish(OWNER)!!
    databaseA.openHelper.writableDatabase.execSQL("DELETE FROM sync_state")
    databaseA.openHelper.writableDatabase.execSQL("DELETE FROM sync_processed_mutations")
    originalMutations.forEach { databaseA.dao().insertMutation(it) }

    val second = engineA.publish(OWNER)!!

    assertTrue(first.batchId != second.batchId)
    val secondBatch = DosyncCodec.decodeBatch(
      DosyncCrypto.decrypt(transport.read(DosyncEngine.batchPath(second.batchId))!!, key)
    )
    assertEquals(listOf(first.batchId), secondBatch.parents)
    assertEquals(2L, secondBatch.lamport)
    val pull = engineB.pull(OWNER)
    assertEquals(1, pull.applied)
    assertTrue(pull.skippedDuplicates > 0)
    assertEquals("retry chain", JSONObject(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
  }

  @Test
  fun `corrupted immutable batch ciphertext fails closed without applying partial state`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = DosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("ciphertext integrity"))), nowMillis = 1000L)
    val published = engineA.publish(OWNER)!!
    val batchFile = File(root, DosyncEngine.batchPath(published.batchId))
    val corrupted = batchFile.readBytes()
    corrupted[corrupted.lastIndex] = (corrupted.last().toInt() xor 1).toByte()
    batchFile.writeBytes(corrupted)

    try {
      engineB.pull(OWNER)
      fail("corrupted sync batch should fail closed")
    } catch (_: Exception) {
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `large restore candidates are shrunk below the codec ceiling instead of stalling`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")
    val largeName = "x".repeat(120 * 1024)

    repeat(120) { index ->
      storeA.upsert(
        OWNER,
        listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "large$index", payload(largeName))),
        nowMillis = 1_000L + index,
      )
    }

    val published = engineA.publish(OWNER)

    assertNotNull(published)
    assertTrue(published!!.operationCount in 1..119)
    assertEquals((120 - published.operationCount).toLong(), storeA.observePendingMutationCount(OWNER).first())
    assertTrue(File(root, DosyncEngine.batchPath(published.batchId)).length() < DosyncCrypto.MAX_BATCH_BYTES)
  }

  @Test
  fun `oversized atomic group fails closed instead of publishing a partial reset`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = DosyncEngine(storeA, transport, key, "device-a-test")

    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "bulk$index", payload("bulk $index"))
      }
    }

    try {
      engineA.publish(OWNER)
      fail("oversized transaction group should fail closed")
    } catch (_: IllegalArgumentException) {
    }
    assertEquals(501L, storeA.observePendingMutationCount(OWNER).first())
    assertTrue(File(root, "epochs/1/batches").listFiles().orEmpty().isEmpty())
  }

  @Test
  fun `wrong vault passphrase fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    DosyncVaultBootstrap.createOrUnlockVaultKey(transport, "correct sync passphrase".toCharArray())

    try {
      DosyncVaultBootstrap.createOrUnlockVaultKey(transport, "wrong sync passphrase".toCharArray())
      fail("Expected vault key unwrap failure")
    } catch (_: Exception) {
    }
  }

  private fun payload(name: String): JSONObject = JSONObject().put("name", name)

  private fun store(): LocalFinanceStore {
    val database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    databases.add(database)
    return LocalFinanceStore(database)
  }


  private class FailFirstHeadWriteTransport(
    private val delegate: LocalFilesystemSyncTransport,
  ) : SyncObjectTransport {
    private var failed = false
    override val conditionalWriteScope = delegate.conditionalWriteScope

    override suspend fun list(prefix: String, cursor: String?, limit: Int): SyncObjectPage = delegate.list(prefix, cursor, limit)
    override suspend fun read(path: String): ByteArray? = delegate.read(path)
    override suspend fun writeIfAbsent(path: String, bytes: ByteArray): Boolean = delegate.writeIfAbsent(path, bytes)
    override suspend fun write(path: String, bytes: ByteArray): String {
      if (!failed && path.endsWith(".head")) {
        failed = true
        throw java.io.IOException("injected head write failure")
      }
      return delegate.write(path, bytes)
    }
    override suspend fun writeIfMatch(path: String, expectedToken: String, bytes: ByteArray): SyncWriteResult =
      delegate.writeIfMatch(path, expectedToken, bytes)
    override suspend fun delete(path: String): Boolean = delegate.delete(path)
  }

  private companion object {
    const val OWNER = "local_0123456789abcdef0123456789abcdef"
  }
}
