package com.example.data.sync

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.LocalDocumentDelete
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalMutationEntity
import com.example.data.local.LocalMutationOperations
import com.example.data.local.SyncConflictEntity
import com.example.data.local.SyncConflictResolution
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
    val vault = DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, passphrase)
    val unwrapped = DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, passphrase)
    assertTrue(vault.vaultKey.contentEquals(unwrapped.vaultKey))
    assertEquals(vault.ownerId, unwrapped.ownerId)
    val key = vault.vaultKey

    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test", vault.ownerId)
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test", vault.ownerId)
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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
  fun `keeping the local conflict version republishes an exact resolution and converges devices`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A local edit"))), nowMillis = 2000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("B local edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_LOCAL,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))

    assertEquals(0L, storeB.observeSyncConflictCount(OWNER).first())
    val resolution = storeB.pendingMutations(OWNER, 10).single()
    assertEquals(conflict.mutationId, resolution.resolutionOfMutationId)
    assertEquals(conflict.remoteResultRevision, resolution.baseRevision)
    assertEquals(conflict.remoteResultRevision + 1L, resolution.resultRevision)
    assertEquals(2L, resolution.resolutionLocalRevision)
    assertTrue(resolution.resolutionLocalPayloadHash.length == 64)

    val resolutionPublish = engineB.publish(OWNER)
    assertNotNull(resolutionPublish)
    val resolutionBatch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(
      File(root, DosyncEngine.batchPath(resolutionPublish!!.batchId)).readBytes(),
      key,
    ))
    assertEquals(DOSYNC_RESOLUTION_EPOCH, resolutionBatch.epoch)
    val pullA = engineA.pull(OWNER)

    assertEquals(1, pullA.applied)
    assertEquals(0L, storeA.observeSyncConflictCount(OWNER).first())
    val documentA = storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single()
    val documentB = storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single()
    assertEquals("B local edit", JSONObject(documentA.payloadJson).getString("name"))
    assertEquals(documentA.payloadJson, documentB.payloadJson)
    assertEquals(3L, documentA.revision)
    assertEquals(3L, documentB.revision)
  }

  @Test
  fun `keeping the remote conflict version still publishes explicit convergence`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A remote edit"))), nowMillis = 2000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("B local edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))
    assertEquals("A remote edit", JSONObject(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))

    engineB.publish(OWNER)
    engineA.pull(OWNER)

    assertEquals(0L, storeA.observeSyncConflictCount(OWNER).first())
    val documentA = storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single()
    assertEquals("A remote edit", JSONObject(documentA.payloadJson).getString("name"))
    assertEquals(3L, documentA.revision)
  }

  @Test
  fun `conflict resolution preserves the remote transaction as one atomic unit`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote one")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("remote two")),
      ),
      nowMillis = 2000L,
    )
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("local fork"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    assertEquals(2L, storeB.observeSyncConflictCount(OWNER).first())
    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().first { it.documentId == "budget1" }
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))

    assertEquals(0L, storeB.observeSyncConflictCount(OWNER).first())
    val resolutions = storeB.pendingMutations(OWNER, 10)
    assertEquals(2, resolutions.size)
    assertEquals(1, resolutions.map { it.transactionId }.distinct().size)
    assertEquals(setOf("budget1", "budget2"), resolutions.map { it.documentId }.toSet())
    assertTrue(resolutions.all { it.resolutionOfMutationId.isNotEmpty() })

    engineB.publish(OWNER)
    engineA.pull(OWNER)

    val documents = storeA.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().associateBy { it.documentId }
    assertEquals("remote one", JSONObject(documents.getValue("budget1").payloadJson).getString("name"))
    assertEquals("remote two", JSONObject(documents.getValue("budget2").payloadJson).getString("name"))
    assertEquals(0L, storeA.observeSyncConflictCount(OWNER).first())
  }

  @Test
  fun `resolution coalesces repeated remote writes to one final document state`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(
      OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote intermediate")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote final")),
      ),
      nowMillis = 2000L,
    )
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("local fork"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineB.pull(OWNER)

    assertEquals(2L, storeB.observeSyncConflictCount(OWNER).first())
    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().maxByOrNull { it.remoteResultRevision }!!
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))

    val resolutions = storeB.pendingMutations(OWNER, 10)
    assertEquals(1, resolutions.size)
    assertEquals("remote final", JSONObject(resolutions.single().payloadJson!!).getString("name"))
    assertEquals(0L, storeB.observeSyncConflictCount(OWNER).first())
  }

  @Test
  fun `resolving one transaction preserves independent unreviewed conflict evidence`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("local fork"))), nowMillis = 2000L)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote first"))), nowMillis = 2000L)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote second"))), nowMillis = 3000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    assertEquals(2L, storeB.observeSyncConflictCount(OWNER).first())
    val firstConflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().minByOrNull { it.remoteResultRevision }!!
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      firstConflict.collection,
      firstConflict.documentId,
      firstConflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 4000L,
    ))

    assertEquals(1L, storeB.observeSyncConflictCount(OWNER).first())
    assertEquals("remote second", JSONObject(storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single().remotePayloadJson!!).getString("name"))
  }

  @Test
  fun `resolution does not overwrite a third unreviewed state`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val storeC = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    val engineC = testDosyncEngine(storeC, transport, key, "device-c-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    engineC.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("A edit"))), nowMillis = 2000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("B edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineB.pull(OWNER)
    engineC.pull(OWNER)

    storeC.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("C later edit"))), nowMillis = 3000L)
    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))
    engineB.publish(OWNER)

    engineC.pull(OWNER)

    val documentC = storeC.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single()
    assertEquals("C later edit", JSONObject(documentC.payloadJson).getString("name"))
    assertTrue(storeC.observeSyncConflictCount(OWNER).first() > 0L)
  }

  @Test
  fun `keeping a remote delete resolution converges tombstones`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "rule1", payload("shared rule"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.RECURRING_RULES, "rule1")), nowMillis = 2000L)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "rule1", payload("local edit"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first().isEmpty())

    engineB.publish(OWNER)
    engineA.pull(OWNER)

    assertTrue(storeA.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first().isEmpty())
    assertEquals(0L, storeA.observeSyncConflictCount(OWNER).first())
  }

  @Test
  fun `keeping a local delete resolution clears the opposite delete conflict evidence`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "rule1", payload("shared rule"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.RECURRING_RULES, "rule1", payload("remote edit"))), nowMillis = 2000L)
    storeB.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.RECURRING_RULES, "rule1")), nowMillis = 2000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    val conflict = storeB.observeSyncConflicts(OWNER, DosyncOwnerMapping.sharedOwnerId(key)).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_LOCAL,
      syncVaultId = DosyncOwnerMapping.sharedOwnerId(key),
      nowMillis = 3000L,
    ))

    engineB.publish(OWNER)
    engineA.pull(OWNER)

    assertTrue(storeA.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first().isEmpty())
    assertEquals(0L, storeA.observeSyncConflictCount(OWNER).first())
  }

  @Test
  fun `conflict resolution fails closed before exceeding the atomic plaintext ceiling`() = runTest {
    val database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    databases.add(database)
    val store = LocalFinanceStore(database)
    val largePayload = JSONObject()
      .put("payloadVersion", 2)
      .put("id", "oversized-conflict")
      .put("userId", OWNER)
      .put("name", "Oversized conflict")
      .put("note", "x".repeat(64 * 1024))
      .toString()

    repeat(513) { index ->
      database.dao().insertSyncConflict(SyncConflictEntity(
        ownerId = OWNER,
        collection = LocalFinanceCollections.BUDGETS,
        documentId = "oversized-$index",
        mutationId = "oversized-mutation-$index",
        operation = LocalMutationOperations.UPSERT,
        remotePayloadJson = largePayload,
        baseRevision = 1L,
        currentRevision = null,
        remoteResultRevision = 2L,
        remoteTransactionId = "oversized-resolution",
        reason = "REVISION_MISMATCH",
        detectedAtMillis = 1000L + index,
      ))
    }

    val result = runCatching {
      store.resolveSyncConflict(
        OWNER,
        LocalFinanceCollections.BUDGETS,
        "oversized-0",
        "oversized-mutation-0",
        SyncConflictResolution.KEEP_REMOTE,
        nowMillis = 3000L,
      )
    }

    assertTrue(result.isFailure)
    assertTrue(result.exceptionOrNull()?.message.orEmpty().contains("plaintext ceiling"))
    assertEquals(0L, store.observePendingMutationCount(OWNER).first())
    assertEquals(513L, database.dao().syncConflictCount(OWNER))
  }

  @Test
  fun `dependent edits do not reuse a matching revision number across diverged content`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
    val engineRestored = testDosyncEngine(restored, transport, key, "device-a-test")
    val engineReceiver = testDosyncEngine(emptyReceiver, transport, key, "device-b-test")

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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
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
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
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
  fun `resolution covering one side of a transfer preserves companion conflict evidence`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val vaultId = DosyncOwnerMapping.sharedOwnerId(key)
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.upsert(
      OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared one")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("shared two")),
      ),
      nowMillis = 1000L,
    )
    engineA.publish(OWNER)
    engineB.pull(OWNER)

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("remote one"))), nowMillis = 2000L)
    storeB.upsert(
      OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("local one")),
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("local two")),
      ),
      nowMillis = 2000L,
    )
    engineA.publish(OWNER)
    engineB.publish(OWNER)
    engineA.pull(OWNER)
    engineB.pull(OWNER)

    val conflict = storeB.observeSyncConflicts(OWNER, vaultId).first().single()
    assertTrue(storeB.resolveSyncConflict(
      OWNER,
      conflict.collection,
      conflict.documentId,
      conflict.mutationId,
      SyncConflictResolution.KEEP_REMOTE,
      syncVaultId = vaultId,
      nowMillis = 3000L,
    ))
    engineB.publish(OWNER)
    engineA.pull(OWNER)

    assertEquals("remote one", JSONObject(storeA.getAnyDocument(OWNER, LocalFinanceCollections.BUDGETS, "budget1")!!.payloadJson).getString("name"))
    assertEquals("shared two", JSONObject(storeA.getAnyDocument(OWNER, LocalFinanceCollections.BUDGETS, "budget2")!!.payloadJson).getString("name"))
    assertEquals(2L, storeA.observeSyncConflictCount(OWNER).first())
    assertEquals(setOf("budget1", "budget2"), storeA.observeSyncConflicts(OWNER, vaultId).first().map { it.documentId }.toSet())
  }

  @Test
  fun `identical independent resolutions converge on the highest result revision`() = runTest {
    val databaseStore = store()
    databaseStore.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("shared"))), nowMillis = 1000L)
    databaseStore.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("same choice"))), nowMillis = 2000L)
    val payloadJson = databaseStore.getAnyDocument(OWNER, LocalFinanceCollections.BUDGETS, "budget1")!!.payloadJson

    fun resolution(id: String, resultRevision: Long) = LocalMutationEntity(
      mutationId = id,
      ownerId = OWNER,
      collection = LocalFinanceCollections.BUDGETS,
      documentId = "budget1",
      operation = LocalMutationOperations.UPSERT,
      payloadJson = payloadJson,
      baseRevision = resultRevision - 1L,
      createdAtMillis = 3000L,
      transactionId = "resolution-$id",
      resultRevision = resultRevision,
      resolutionOfMutationId = "reviewed-$id",
      resolutionLocalRevision = 2L,
      resolutionLocalPayloadHash = "0".repeat(64),
    )

    databaseStore.applyRemoteMutations(OWNER, listOf(resolution("higher", 4L)), 4L)
    assertEquals(4L, databaseStore.getAnyDocument(OWNER, LocalFinanceCollections.BUDGETS, "budget1")!!.revision)
    databaseStore.applyRemoteMutations(OWNER, listOf(resolution("lower", 3L)), 5L)
    assertEquals(4L, databaseStore.getAnyDocument(OWNER, LocalFinanceCollections.BUDGETS, "budget1")!!.revision)
  }

  @Test
  fun `sync conflict evidence is isolated by vault`() = runTest {
    val database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    databases.add(database)
    val databaseStore = LocalFinanceStore(database)
    val vaultA = "sync_" + "a".repeat(32)
    val vaultB = "sync_" + "b".repeat(32)
    listOf(vaultA to "mutation-a", vaultB to "mutation-b").forEach { (vaultId, mutationId) ->
      database.dao().insertSyncConflict(SyncConflictEntity(
        ownerId = OWNER,
        collection = LocalFinanceCollections.BUDGETS,
        documentId = "budget1",
        mutationId = mutationId,
        operation = LocalMutationOperations.UPSERT,
        remotePayloadJson = payload(vaultId).toString(),
        baseRevision = 1L,
        currentRevision = 1L,
        remoteResultRevision = 2L,
        remoteTransactionId = "transaction-$mutationId",
        syncVaultId = vaultId,
        reason = "REVISION_MISMATCH",
        detectedAtMillis = 1000L,
      ))
    }

    assertEquals(listOf("mutation-a"), databaseStore.observeSyncConflicts(OWNER, vaultA).first().map { it.mutationId })
    assertEquals(listOf("mutation-b"), databaseStore.observeSyncConflicts(OWNER, vaultB).first().map { it.mutationId })
    assertTrue(databaseStore.observeSyncConflicts(OWNER, "sync_" + "c".repeat(32)).first().isEmpty())
  }

  @Test
  fun `corrupted immutable batch ciphertext fails closed without applying partial state`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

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
  fun `concurrent edits stay conflicting across independent owner namespaces`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val ownerA = "local_" + "c".repeat(32)
    val ownerB = "local_" + "d".repeat(32)
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-fork-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-fork-test")

    fun budget(owner: String, name: String) = JSONObject()
      .put("payloadVersion", 1)
      .put("id", "budget1")
      .put("userId", owner)
      .put("name", name)

    storeA.upsert(ownerA, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", budget(ownerA, "shared"))), nowMillis = 1000L)
    engineA.publish(ownerA)
    engineB.pull(ownerB)

    val currentA = storeA.observeDocuments(ownerA, LocalFinanceCollections.BUDGETS).first().single().payloadJson
    val currentB = storeB.observeDocuments(ownerB, LocalFinanceCollections.BUDGETS).first().single().payloadJson
    storeA.upsert(ownerA, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", JSONObject(currentA).put("name", "A edit"))), nowMillis = 2000L)
    storeB.upsert(ownerB, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", JSONObject(currentB).put("name", "B edit"))), nowMillis = 2000L)
    engineA.publish(ownerA)
    engineB.publish(ownerB)

    val pullA = engineA.pull(ownerA)
    val pullB = engineB.pull(ownerB)

    assertEquals(1, pullA.conflicts)
    assertEquals(1, pullB.conflicts)
    assertEquals("A edit", JSONObject(storeA.observeDocuments(ownerA, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
    assertEquals("B edit", JSONObject(storeB.observeDocuments(ownerB, LocalFinanceCollections.BUDGETS).first().single().payloadJson).getString("name"))
    assertEquals(1L, storeA.observeSyncConflictCount(ownerA).first())
    assertEquals(1L, storeB.observeSyncConflictCount(ownerB).first())
  }

  @Test
  fun `same vault links independent local owner namespaces`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val passphrase = "shared pairing passphrase".toCharArray()
    val vaultA = DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, passphrase)
    val vaultB = DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, passphrase)
    assertTrue(vaultA.vaultKey.contentEquals(vaultB.vaultKey))
    assertEquals(vaultA.ownerId, vaultB.ownerId)
    val keyA = vaultA.vaultKey
    val ownerA = "local_" + "a".repeat(32)
    val ownerB = "local_" + "b".repeat(32)
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, keyA, "device-a-owner-test", vaultA.ownerId)
    val engineB = testDosyncEngine(storeB, transport, vaultB.vaultKey, "device-b-owner-test", vaultB.ownerId)
    val profileA = JSONObject()
      .put("payloadVersion", 1)
      .put("id", ownerA)
      .put("userId", ownerA)
      .put("displayName", "A device")

    storeA.upsert(ownerA, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, ownerA, profileA)), nowMillis = 1000L)
    val published = engineA.publish(ownerA)

    assertNotNull(published)
    val batchBytes = File(root, DosyncEngine.batchPath(published!!.batchId)).readBytes()
    val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(batchBytes, keyA))
    val sharedOperation = batch.operations.single()
    assertEquals(vaultA.ownerId, sharedOperation.ownerId)
    assertEquals(vaultA.ownerId, sharedOperation.documentId)
    assertFalse(sharedOperation.payloadJson!!.contains(ownerA))

    val pullB = engineB.pull(ownerB)
    assertEquals(1, pullB.applied)
    val documentB = storeB.observeDocuments(ownerB, LocalFinanceCollections.PROFILE).first().single()
    assertEquals(ownerB, documentB.documentId)
    assertEquals(ownerB, JSONObject(documentB.payloadJson).getString("userId"))
    assertEquals(2, JSONObject(documentB.payloadJson).getInt("payloadVersion"))

    val editB = JSONObject(documentB.payloadJson).put("displayName", "B edit")
    storeB.upsert(ownerB, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, ownerB, editB)), nowMillis = 2000L)
    engineB.publish(ownerB)
    val pullA = engineA.pull(ownerA)

    assertEquals(1, pullA.applied)
    val documentA = storeA.observeDocuments(ownerA, LocalFinanceCollections.PROFILE).first().single()
    assertEquals(ownerA, documentA.documentId)
    assertEquals(ownerA, JSONObject(documentA.payloadJson).getString("userId"))
    assertEquals("B edit", JSONObject(documentA.payloadJson).getString("displayName"))
  }


  @Test
  fun `sync once drains all queued publish batches`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-drain-test")

    repeat(501) { index ->
      storeA.upsert(
        OWNER,
        listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "drain$index", payload("drain $index"))),
        nowMillis = 1_000L + index,
      )
    }

    val result = engineA.syncOnce(OWNER)

    assertNotNull(result.publish)
    assertEquals(501, result.publish!!.operationCount)
    assertEquals(2, result.publish.batchCount)
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `new device identity never chains through another device head`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val oldEngine = testDosyncEngine(storeA, transport, key, "device-old-chain-test")
    val newEngine = testDosyncEngine(storeA, transport, key, "device-new-chain-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("first"))), nowMillis = 1000L)
    assertNotNull(oldEngine.publish(OWNER))
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", payload("second"))), nowMillis = 2000L)

    val published = newEngine.publish(OWNER)

    assertNotNull(published)
    val batchBytes = File(root, DosyncEngine.batchPath(published!!.batchId)).readBytes()
    val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(batchBytes, key))
    assertTrue(batch.parents.isEmpty())
    newEngine.pull(OWNER)
  }


  @Test
  fun `same device can rejoin independent vaults without checkpoint contamination`() = runTest {
    val transportA = LocalFilesystemSyncTransport(File(root, "vault-a"))
    val transportB = LocalFilesystemSyncTransport(File(root, "vault-b"))
    val keyA = DosyncCrypto.generateVaultKey()
    val keyB = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val deviceId = "device-vault-switch-test"
    val engineA = testDosyncEngine(storeA, transportA, keyA, deviceId)
    val engineB = testDosyncEngine(storeA, transportB, keyB, deviceId)

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "vault-a-budget", payload("vault A"))), nowMillis = 1000L)
    val firstA = engineA.publish(OWNER)
    assertNotNull(firstA)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "vault-b-budget", payload("vault B"))), nowMillis = 2000L)
    assertNotNull(engineB.publish(OWNER))

    val rejoinPull = engineA.pull(OWNER)

    assertEquals(0, rejoinPull.conflicts)
    assertEquals(1, rejoinPull.skippedDuplicates)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "vault-a-second", payload("vault A second"))), nowMillis = 3000L)
    val secondA = engineA.publish(OWNER)
    assertNotNull(secondA)
    val batchBytes = File(root, "vault-a/" + DosyncEngine.batchPath(secondA!!.batchId)).readBytes()
    val batch = DosyncCodec.decodeBatch(DosyncCrypto.decrypt(batchBytes, keyA))
    assertEquals(listOf(firstA!!.batchId), batch.parents)
  }

  @Test
  fun `large restore candidates are shrunk below the codec ceiling instead of stalling`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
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
  fun `multi batch atomic group publishes complete parts and applies exactly once`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")

    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "bulk$index", payload("bulk $index"))
      }
    }

    val published = engineA.publish(OWNER)!!

    assertEquals(501, published.operationCount)
    assertEquals(2, published.batchCount)
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
    val batchFiles = File(root, "epochs/1/batches").listFiles().orEmpty()
    assertEquals(2, batchFiles.size)
    val parts = batchFiles
      .map { DosyncCodec.decodeBatch(DosyncCrypto.decrypt(it.readBytes(), key)) }
      .sortedBy { it.lamport }
    assertEquals(listOf(0, 1), parts.map { it.atomicGroup!!.partIndex })
    assertTrue(parts.all { it.atomicGroup!!.partCount == 2 })
    assertTrue(parts.all { it.atomicGroup!!.operationCount == 501 })
    assertTrue(parts.all { it.atomicGroup!!.groupId == parts.first().atomicGroup!!.groupId })
    assertEquals(500, parts[0].operations.size)
    assertEquals(1, parts[1].operations.size)
    assertEquals(listOf(parts[0].batchId), parts[1].parents)
    val head = DosyncCodec.decodeHead(
      DosyncCrypto.decrypt(transport.read(DosyncEngine.headPath("device-a-test"))!!, key, 64 * 1024)
    )
    assertEquals(2L, head.sequence)
    assertEquals(parts[1].batchId, head.batchId)
    assertEquals(parts[1].lamport, head.lamport)

    val pull = engineB.pull(OWNER)

    assertEquals(501, pull.applied)
    assertEquals(0, pull.conflicts)
    assertEquals(501, storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().size)
    assertTrue(engineB.pull(OWNER).skippedDuplicates > 0)
  }

  @Test
  fun `interrupted multi batch publish reuses immutable part objects`() = runTest {
    val delegate = LocalFilesystemSyncTransport(root)
    val transport = FailFirstHeadWriteTransport(delegate)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "prior", payload("prior"))), nowMillis = 500L)
    testDosyncEngine(storeA, delegate, key, "device-a-test").publish(OWNER)
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "retry$index", payload("retry $index"))
      }
    }

    try {
      engineA.publish(OWNER)
      fail("Expected first head write failure")
    } catch (_: java.io.IOException) {
    }
    val orphaned = File(root, "epochs/1/batches").listFiles().orEmpty().map { it.name }.toSet()
    assertEquals(3, orphaned.size)

    val published = engineA.publish(OWNER)!!

    assertEquals(501, published.operationCount)
    assertEquals(2, published.batchCount)
    assertTrue("${published.batchId}.op" in orphaned)
    assertEquals(orphaned, File(root, "epochs/1/batches").listFiles().orEmpty().map { it.name }.toSet())
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `visible multi batch head proves completion after missing acknowledgement`() = runTest {
    val delegate = LocalFilesystemSyncTransport(root)
    val transport = WriteThenFailFirstHeadTransport(delegate)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "prior", payload("prior"))), nowMillis = 500L)
    testDosyncEngine(storeA, delegate, key, "device-a-test").publish(OWNER)
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "ack$index", payload("ack $index"))
      }
    }

    try {
      engineA.publish(OWNER)
      fail("Expected post-write head acknowledgement failure")
    } catch (_: java.io.IOException) {
    }
    assertTrue(delegate.read(DosyncEngine.headPath("device-a-test")) != null)
    assertEquals(501L, storeA.observePendingMutationCount(OWNER).first())
    val pullBeforeRetry = engineA.pull(OWNER)
    assertEquals(501, pullBeforeRetry.applied)
    val batchNames = File(root, "epochs/1/batches").listFiles().orEmpty().map { it.name }.toSet()
    assertEquals(3, batchNames.size)

    val published = engineA.publish(OWNER)!!

    assertEquals(501, published.operationCount)
    assertEquals(2, published.batchCount)
    assertEquals(batchNames, File(root, "epochs/1/batches").listFiles().orEmpty().map { it.name }.toSet())
    assertEquals(0L, storeA.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `concurrent operations do not interleave inside a multi batch atomic group`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val storeC = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    val engineC = testDosyncEngine(storeC, transport, key, "device-c-test")

    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "atomic$index", payload("atomic $index"))
      }
    }
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "independent", payload("independent"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.publish(OWNER)

    val pull = engineC.pull(OWNER)

    assertEquals(502, pull.applied)
    assertEquals(0, pull.conflicts)
    assertEquals(502, storeC.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().size)
  }

  @Test
  fun `ordinary operations stay outside multi batch atomic group parts`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "before", payload("before"))), nowMillis = 1000L)
    storeA.transact(OWNER, nowMillis = 2000L) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "ordered$index", payload("ordered $index"))
      }
    }
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "after", payload("after"))), nowMillis = 3000L)

    val result = engineA.syncOnce(OWNER)

    assertEquals(503, result.publish!!.operationCount)
    assertEquals(4, result.publish.batchCount)
    val chain = File(root, "epochs/1/batches").listFiles().orEmpty()
      .map { DosyncCodec.decodeBatch(DosyncCrypto.decrypt(it.readBytes(), key)) }
      .sortedBy { it.lamport }
    assertEquals(4, chain.size)
    assertEquals(null, chain[0].atomicGroup)
    assertEquals(listOf("before"), chain[0].operations.map { it.documentId })
    assertEquals(listOf(0, 1), chain.subList(1, 3).map { it.atomicGroup!!.partIndex })
    assertTrue(chain.subList(1, 3).all { batch -> batch.operations.all { it.documentId.startsWith("ordered") } })
    assertEquals(null, chain[3].atomicGroup)
    assertEquals(listOf("after"), chain[3].operations.map { it.documentId })
    assertEquals(listOf(chain[2].batchId), chain[3].parents)
  }

  @Test
  fun `inconsistent multi batch group metadata fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.transact(OWNER) { tx ->
      repeat(501) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "metadata$index", payload("metadata $index"))
      }
    }
    engineA.publish(OWNER)
    val firstPart = File(root, "epochs/1/batches").listFiles().orEmpty()
      .map { it to DosyncCodec.decodeBatch(DosyncCrypto.decrypt(it.readBytes(), key)) }
      .minByOrNull { it.second.lamport }!!
    val corrupted = firstPart.second.copy(
      atomicGroup = firstPart.second.atomicGroup!!.copy(operationCount = 500)
    )
    firstPart.first.writeBytes(DosyncCrypto.encrypt(DosyncCodec.encodeBatch(corrupted), key))

    try {
      engineB.pull(OWNER)
      fail("inconsistent atomic group metadata should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("Atomic transaction group"))
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `atomic group above plaintext aggregate ceiling fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val largeName = "x".repeat(120 * 1024)

    storeA.transact(OWNER) { tx ->
      repeat(300) { index ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "ceiling$index", payload(largeName))
      }
    }

    try {
      engineA.publish(OWNER)
      fail("oversized transaction group should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("plaintext ceiling"))
    }
    assertEquals(300L, storeA.observePendingMutationCount(OWNER).first())
    assertTrue(File(root, "epochs/1/batches").listFiles().orEmpty().isEmpty())
  }


  @Test
  fun `device registrations and signed heads authenticate sync writers`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)

    val published = engineA.publish(OWNER)!!

    val registrationBytes = File(root, DosyncEngine.devicePath("device-a-test")).readBytes()
    val registration = DosyncDeviceRegistryCodec.decodeRegistration(
      DosyncCrypto.decrypt(registrationBytes, key, 64 * 1024)
    )
    assertEquals("device-a-test", registration.deviceId)
    assertTrue(registration.publicKeyBytes.contentEquals(testDeviceIdentity("device-a-test").publicKeyBytes))
    val headBytes = File(root, DosyncEngine.headPath("device-a-test")).readBytes()
    val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(headBytes, key, 64 * 1024))
    assertEquals(published.batchId, head.batchId)
    assertTrue(DosyncDeviceCrypto.verify(
      registration.publicKeyBytes,
      DosyncDeviceCrypto.headPayload(head),
      DosyncDeviceCrypto.decodeKey(head.signature),
    ))
  }

  @Test
  fun `tampered signed head fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    val headFile = File(root, DosyncEngine.headPath("device-a-test"))
    val head = DosyncCodec.decodeHead(DosyncCrypto.decrypt(headFile.readBytes(), key, 64 * 1024))
    val tampered = head.copy(sequence = head.sequence + 1L)
    headFile.writeBytes(DosyncCrypto.encrypt(DosyncCodec.encodeHead(tampered), key, 64 * 1024))

    try {
      engineB.pull(OWNER)
      fail("tampered signed head should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("signature"))
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `unregistered device head fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload("Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    File(root, DosyncEngine.devicePath("device-a-test")).delete()

    try {
      engineB.pull(OWNER)
      fail("unregistered device head should fail closed")
    } catch (expected: IllegalStateException) {
      assertTrue(expected.message.orEmpty().contains("not registered"))
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
  }

  @Test
  fun `revocation preserves prior history and blocks the revoked device`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "before", payload("before"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    assertEquals(1, engineB.pull(OWNER).applied)

    engineB.revokeDevice("device-a-test")

    assertTrue(File(root, DosyncEngine.revocationPath("device-a-test")).isFile)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "after", payload("after"))), nowMillis = 2000L)
    try {
      engineA.publish(OWNER)
      fail("revoked device should not publish")
    } catch (_: DosyncDeviceRevokedException) {
    }
    assertEquals(1L, storeA.observePendingMutationCount(OWNER).first())
    val pull = engineB.pull(OWNER)
    assertEquals(0, pull.applied)
    assertTrue(pull.skippedDuplicates > 0)
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().none { it.documentId == "after" })
  }

  @Test
  fun `post revocation head advancement fails closed on receivers`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "before", payload("before"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    engineB.revokeDevice("device-a-test")
    val revocationFile = File(root, DosyncEngine.revocationPath("device-a-test"))
    val revocationBytes = revocationFile.readBytes()
    revocationFile.delete()
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "after", payload("after"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    revocationFile.writeBytes(revocationBytes)

    try {
      engineB.pull(OWNER)
      fail("post-revocation head advancement should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("Revoked sync device"))
    }
    assertTrue(storeB.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().none { it.documentId == "after" })
  }

  @Test
  fun `changed registered device key fails closed after first observation`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "before", payload("before"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    val replacement = DosyncDeviceCrypto.generateIdentity("device-a-test")
    val registration = DosyncDeviceRegistryCodec.signedRegistration(replacement, System.currentTimeMillis())
    File(root, DosyncEngine.devicePath("device-a-test")).writeBytes(
      DosyncCrypto.encrypt(DosyncDeviceRegistryCodec.encodeRegistration(registration), key, 64 * 1024)
    )

    try {
      engineB.pull(OWNER)
      fail("changed registered device key should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("key changed"))
    }
  }


  @Test
  fun `tampered device registry signatures fail closed`() {
    val identity = testDeviceIdentity("device-a-test")
    val registration = DosyncDeviceRegistryCodec.signedRegistration(identity, 1000L, "Pixel test")
    val registrationJson = JSONObject(String(DosyncDeviceRegistryCodec.encodeRegistration(registration), Charsets.UTF_8))
    registrationJson.put("deviceLabel", "Changed label")
    try {
      DosyncDeviceRegistryCodec.decodeRegistration(registrationJson.toString().toByteArray(Charsets.UTF_8))
      fail("tampered registration should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("registration signature"))
    }

    val revoker = testDeviceIdentity("device-b-test")
    val revocation = DosyncDeviceRegistryCodec.signedRevocation(revoker, identity.deviceId, 2L, "batch1", 2000L)
    try {
      DosyncDeviceRegistryCodec.decodeRevocation(
        DosyncDeviceRegistryCodec.encodeRevocation(revocation),
        identity.publicKeyBytes,
      )
      fail("wrong signer key should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("revocation signature"))
    }
  }


  @Test
  fun `acknowledged snapshot compacts history and fresh device installs checkpoint`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val storeC = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    val engineC = testDosyncEngine(storeC, transport, key, "device-c-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    val firstBatch = engineA.publish(OWNER)!!.batchId
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", canonicalBudgetPayload("budget2", "Rent"))), nowMillis = 1100L)
    val secondBatch = engineB.publish(OWNER)!!.batchId

    val compaction = engineA.compactVault(OWNER)

    assertEquals(2, compaction.documentCount)
    assertEquals(2, compaction.coverageDeviceCount)
    assertEquals(1, compaction.pendingAcknowledgementCount)
    assertEquals(0, compaction.deletedBatchCount)
    assertTrue(File(root, DosyncEngine.batchPath(firstBatch)).isFile)
    assertTrue(File(root, DosyncEngine.batchPath(secondBatch)).isFile)

    engineB.pull(OWNER)

    assertFalse(File(root, DosyncEngine.batchPath(firstBatch)).exists())
    assertFalse(File(root, DosyncEngine.batchPath(secondBatch)).exists())
    assertTrue(File(root, DosyncEngine.snapshotPath(compaction.snapshotId)).isFile)

    engineB.revokeDevice("device-a-test")
    val freshPull = engineC.pull(OWNER)
    assertEquals(0, freshPull.applied)
    val documents = storeC.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first()
    assertEquals(setOf("budget1", "budget2"), documents.map { it.documentId }.toSet())
    assertEquals(1L, documents.single { it.documentId == "budget1" }.revision)
    assertEquals(1L, documents.single { it.documentId == "budget2" }.revision)
    assertEquals(0L, storeC.observePendingMutationCount(OWNER).first())

    val storeD = store()
    val engineD = testDosyncEngine(storeD, transport, key, "device-d-test")
    storeD.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "local-only", canonicalBudgetPayload("local-only", "Local only"))), nowMillis = 1200L)
    try {
      engineD.pull(OWNER)
      fail("a never-synced non-empty device should fail closed after compaction")
    } catch (expected: IllegalStateException) {
      assertTrue(expected.message.orEmpty().contains("missing an immutable batch"))
    }
    assertEquals(1, storeD.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().size)
    assertEquals(1L, storeD.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `fresh device applies post snapshot operations after compaction`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val storeC = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    val engineC = testDosyncEngine(storeC, transport, key, "device-c-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", canonicalBudgetPayload("budget2", "Rent"))), nowMillis = 1100L)
    engineB.publish(OWNER)
    engineA.compactVault(OWNER)
    engineB.pull(OWNER)

    val updated = canonicalBudgetPayload("budget2", "Rent and utilities")
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", updated)), nowMillis = 2000L)
    val postSnapshotBatch = engineB.publish(OWNER)!!.batchId

    val pull = engineC.pull(OWNER)

    assertEquals(1, pull.applied)
    assertTrue(File(root, DosyncEngine.batchPath(postSnapshotBatch)).isFile)
    val document = storeC.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().single { it.documentId == "budget2" }
    assertEquals(2L, document.revision)
    assertEquals("Rent and utilities", JSONObject(document.payloadJson).getString("name"))
  }


  @Test
  fun `snapshot preserves tombstone revisions for exact post compaction recreation`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeC = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineC = testDosyncEngine(storeC, transport, key, "device-c-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    storeA.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.BUDGETS, "budget1")), nowMillis = 1100L)
    engineA.publish(OWNER)
    engineA.compactVault(OWNER)

    engineC.pull(OWNER)

    val tombstone = storeC.backupDocuments(OWNER).single { it.documentId == "budget1" }
    assertTrue(tombstone.deleted)
    assertEquals(2L, tombstone.revision)
    assertEquals("{}", tombstone.payloadJson)

    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries again"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    val pull = engineC.pull(OWNER)

    assertEquals(1, pull.applied)
    val recreated = storeC.backupDocuments(OWNER).single { it.documentId == "budget1" }
    assertFalse(recreated.deleted)
    assertEquals(3L, recreated.revision)
    assertEquals("Groceries again", JSONObject(recreated.payloadJson).getString("name"))
  }


  @Test
  fun `snapshot compaction fails closed with unresolved conflicts`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    engineA.publish(OWNER)
    engineB.pull(OWNER)
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Local groceries"))), nowMillis = 2000L)
    engineA.publish(OWNER)
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Remote groceries"))), nowMillis = 2000L)
    engineB.publish(OWNER)

    try {
      engineA.compactVault(OWNER)
      fail("compaction should fail closed with unresolved conflicts")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("unresolved conflicts"))
    }
    assertFalse(File(root, "epochs/1/snapshots").listFiles()?.any { it.extension == "snap" } == true)
  }


  @Test
  fun `snapshot compaction waits for registered devices without published heads`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    val batchId = engineA.publish(OWNER)!!.batchId
    engineB.ensureDeviceRegistered()

    val compaction = engineA.compactVault(OWNER)

    assertEquals(1, compaction.pendingAcknowledgementCount)
    assertTrue(File(root, DosyncEngine.batchPath(batchId)).isFile)

    engineB.pull(OWNER)

    assertFalse(File(root, DosyncEngine.batchPath(batchId)).exists())
  }

  @Test
  fun `snapshot compaction waits for covered active device acknowledgements`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    val key = DosyncCrypto.generateVaultKey()
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, key, "device-a-test")
    val engineB = testDosyncEngine(storeB, transport, key, "device-b-test")
    storeA.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", canonicalBudgetPayload("budget1", "Groceries"))), nowMillis = 1000L)
    val firstBatch = engineA.publish(OWNER)!!.batchId
    storeB.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget2", canonicalBudgetPayload("budget2", "Rent"))), nowMillis = 1100L)
    val secondBatch = engineB.publish(OWNER)!!.batchId

    val compaction = engineA.compactVault(OWNER)

    assertEquals(1, compaction.pendingAcknowledgementCount)
    assertTrue(File(root, DosyncEngine.batchPath(firstBatch)).isFile)
    assertTrue(File(root, DosyncEngine.batchPath(secondBatch)).isFile)
  }


  @Test
  fun `tampered snapshot and acknowledgement signatures fail closed`() {
    val key = DosyncCrypto.generateVaultKey()
    val sharedOwner = DosyncOwnerMapping.sharedOwnerId(key)
    val identity = testDeviceIdentity("device-a-test")
    val payload = canonicalBudgetPayload("budget1", "Groceries").put("userId", sharedOwner)
    val document = DosyncSnapshotDocument(
      collection = LocalFinanceCollections.BUDGETS,
      documentId = "budget1",
      payloadJson = payload.toString(),
      createdAtMillis = 1000L,
      updatedAtMillis = 1000L,
      revision = 1L,
      deleted = false,
    )
    val snapshot = DosyncSnapshotCodec.signedSnapshot(
      identity = identity,
      ownerId = sharedOwner,
      createdAtMillis = 2000L,
      heads = emptyMap(),
      registeredDeviceIds = listOf(identity.deviceId),
      documents = listOf(document),
    )
    val encoded = DosyncSnapshotCodec.encodeSnapshot(snapshot)
    DosyncSnapshotCodec.decodeSnapshot(encoded, identity.publicKeyBytes, sharedOwner)
    val tampered = JSONObject(String(encoded, Charsets.UTF_8))
    tampered.getJSONArray("documents").getJSONObject(0).getJSONObject("payload").put("name", "Changed")
    try {
      DosyncSnapshotCodec.decodeSnapshot(tampered.toString().toByteArray(Charsets.UTF_8), identity.publicKeyBytes, sharedOwner)
      fail("tampered snapshot should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("snapshot signature"))
    }

    val ack = DosyncSnapshotCodec.signedAck(identity, snapshot, 3000L)
    val encodedAck = DosyncSnapshotCodec.encodeAck(ack)
    val tamperedAck = JSONObject(String(encodedAck, Charsets.UTF_8))
    tamperedAck.put("snapshotDigest", "0".repeat(64))
    try {
      DosyncSnapshotCodec.decodeAck(tamperedAck.toString().toByteArray(Charsets.UTF_8), identity.publicKeyBytes)
      fail("tampered acknowledgement should fail closed")
    } catch (expected: IllegalArgumentException) {
      assertTrue(expected.message.orEmpty().contains("acknowledgement signature"))
    }
  }

  @Test
  fun `wrong vault passphrase fails closed`() = runTest {
    val transport = LocalFilesystemSyncTransport(root)
    DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, "correct sync passphrase".toCharArray())

    try {
      DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, "wrong sync passphrase".toCharArray())
      fail("Expected vault key unwrap failure")
    } catch (_: Exception) {
    }
  }

  private fun canonicalBudgetPayload(documentId: String, name: String): JSONObject {
    val raw = JSONObject()
      .put("payloadVersion", 2)
      .put("id", documentId)
      .put("userId", OWNER)
      .put("name", name)
      .put("iconKey", "groceries")
      .put("colorKey", "sage")
      .put("monthlyLimitCents", 12345L)
      .put("createdAtMillis", 1000L)
      .put("updatedAtMillis", 1000L)
    return com.example.data.local.LocalFinanceSerialization.encodeBudget(
      com.example.data.local.LocalFinanceSerialization.decodeBudget(raw)
    )
  }

  private fun payload(name: String): JSONObject = JSONObject()
    .put("payloadVersion", 2)
    .put("id", "budget1")
    .put("userId", OWNER)
    .put("name", name)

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

  private class WriteThenFailFirstHeadTransport(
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
        delegate.write(path, bytes)
        throw java.io.IOException("injected post-write head acknowledgement failure")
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
