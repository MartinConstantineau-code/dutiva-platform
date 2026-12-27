package com.example.data.sync

import com.example.data.local.LocalMutationEntity
import com.example.data.local.LocalMutationOperations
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
