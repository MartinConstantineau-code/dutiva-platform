package com.example.data.sync

import com.example.data.local.LocalMutationEntity
import com.example.data.local.LocalMutationOperations
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class DosyncCodecTest {
  @Test
  fun `batch codec preserves atomic group and resulting revision metadata`() {
    val batch = batch(listOf(mutation("m1", transactionId = "tx1", resultRevision = 7L, basePayloadHash = "a".repeat(64))))

    val decoded = DosyncCodec.decodeBatch(DosyncCodec.encodeBatch(batch))

    assertEquals("tx1", decoded.operations.single().transactionId)
    assertEquals(7L, decoded.operations.single().resultRevision)
    assertEquals("a".repeat(64), decoded.operations.single().basePayloadHash)
  }

  @Test
  fun `batch codec rejects non contiguous atomic transaction groups`() {
    val batch = batch(listOf(
      mutation("m1", transactionId = "tx1"),
      mutation("m2", transactionId = "tx2"),
      mutation("m3", transactionId = "tx1"),
    ))

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("not contiguous"))
  }

  @Test
  fun `batch codec rejects non advancing result revisions`() {
    val batch = batch(listOf(mutation("m1", baseRevision = 2L, resultRevision = 2L)))

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("result revision"))
  }

  @Test
  fun `batch codec preserves multi batch atomic group metadata`() {
    val batch = batch(listOf(mutation("m1", transactionId = "tx-atomic"))).copy(
      atomicGroup = DosyncAtomicGroup(
        groupId = "tx-atomic",
        partIndex = 0,
        partCount = 2,
        operationCount = 501,
      )
    )

    val decoded = DosyncCodec.decodeBatch(DosyncCodec.encodeBatch(batch))

    assertEquals(DosyncAtomicGroup("tx-atomic", 0, 2, 501), decoded.atomicGroup)
  }

  @Test
  fun `multi batch atomic group part rejects mixed transaction groups`() {
    val batch = batch(listOf(
      mutation("m1", transactionId = "tx-atomic"),
      mutation("m2", transactionId = "tx-other"),
    )).copy(
      atomicGroup = DosyncAtomicGroup(
        groupId = "tx-atomic",
        partIndex = 0,
        partCount = 2,
        operationCount = 501,
      )
    )

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("only its own transaction group"))
  }

  @Test
  fun `multi batch atomic group metadata requires multiple parts`() {
    val batch = batch(listOf(mutation("m1", transactionId = "tx-atomic"))).copy(
      atomicGroup = DosyncAtomicGroup(
        groupId = "tx-atomic",
        partIndex = 0,
        partCount = 1,
        operationCount = 1,
      )
    )

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("part count"))
  }

  @Test
  fun `batch codec reads epoch one and rejects future epochs`() {
    val legacy = batch(listOf(mutation("m1"))).copy(epoch = DOSYNC_MIN_READ_EPOCH)
    assertEquals(DOSYNC_MIN_READ_EPOCH, DosyncCodec.decodeBatch(DosyncCodec.encodeBatch(legacy)).epoch)

    val future = batch(listOf(mutation("m1"))).copy(epoch = DOSYNC_RESOLUTION_EPOCH + 1L)
    val failure = runCatching { DosyncCodec.encodeBatch(future) }.exceptionOrNull()
    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("Unsupported sync epoch"))
  }

  @Test
  fun `batch codec preserves conflict resolution metadata`() {
    val resolved = mutation(
      "m-resolution",
      baseRevision = 2L,
      resultRevision = 3L,
      basePayloadHash = "b".repeat(64),
    ).copy(
      resolutionOfMutationId = "m-conflict",
      resolutionLocalRevision = 2L,
      resolutionLocalPayloadHash = "c".repeat(64),
    )
    val batch = batch(listOf(resolved)).copy(epoch = DOSYNC_RESOLUTION_EPOCH)

    val decoded = DosyncCodec.decodeBatch(DosyncCodec.encodeBatch(batch))

    assertEquals("m-conflict", decoded.operations.single().resolutionOfMutationId)
    assertEquals(2L, decoded.operations.single().resolutionLocalRevision)
    assertEquals("c".repeat(64), decoded.operations.single().resolutionLocalPayloadHash)
  }

  @Test
  fun `ordinary operations keep upgrade stable serialized metadata`() {
    val batch = batch(listOf(mutation("m1")))

    val encoded = String(DosyncCodec.encodeBatch(batch), Charsets.UTF_8)
    val root = JSONObject(encoded)
    val operation = root.getJSONArray("operations").getJSONObject(0)

    assertEquals(3, root.getJSONObject("schemaVersions").getInt("kindbudget-local"))
    assertTrue(!operation.has("resolutionOfMutationId"))
    assertTrue(!operation.has("resolutionLocalRevision"))
    assertTrue(!operation.has("resolutionLocalPayloadHash"))
  }

  @Test
  fun `epoch one rejects atomic group metadata`() {
    val batch = batch(listOf(mutation("m1", transactionId = "tx-atomic"))).copy(
      epoch = DOSYNC_MIN_READ_EPOCH,
      atomicGroup = DosyncAtomicGroup(
        groupId = "tx-atomic",
        partIndex = 0,
        partCount = 2,
        operationCount = 501,
      )
    )

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("epoch 2"))
  }

  @Test
  fun `epoch two rejects conflict resolution metadata`() {
    val resolved = mutation("m-resolution").copy(
      resolutionOfMutationId = "m-conflict",
      resolutionLocalRevision = 1L,
      resolutionLocalPayloadHash = "c".repeat(64),
    )
    val batch = batch(listOf(resolved)).copy(epoch = DOSYNC_EPOCH)

    val failure = runCatching { DosyncCodec.encodeBatch(batch) }.exceptionOrNull()

    assertTrue(failure is IllegalArgumentException)
    assertTrue(failure!!.message.orEmpty().contains("epoch 3"))
  }

  private fun batch(operations: List<LocalMutationEntity>) = DosyncBatch(
    batchId = "a".repeat(64),
    deviceId = "device-a-test",
    epoch = DOSYNC_EPOCH,
    lamport = 1L,
    parents = emptyList(),
    createdAtMillis = 1_000L,
    operations = operations,
  )

  private fun mutation(
    id: String,
    transactionId: String = id,
    baseRevision: Long = 0L,
    resultRevision: Long = baseRevision + 1L,
    basePayloadHash: String = "",
  ) = LocalMutationEntity(
    mutationId = id,
    ownerId = "local_0123456789abcdef0123456789abcdef",
    collection = "budgets",
    documentId = "budget1",
    operation = LocalMutationOperations.UPSERT,
    payloadJson = "{\"name\":\"test\"}",
    baseRevision = baseRevision,
    createdAtMillis = 1_000L,
    basePayloadHash = basePayloadHash,
    transactionId = transactionId,
    resultRevision = resultRevision,
  )
}
