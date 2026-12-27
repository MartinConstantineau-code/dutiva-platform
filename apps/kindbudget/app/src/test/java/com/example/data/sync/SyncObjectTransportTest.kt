package com.example.data.sync

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class SyncObjectTransportTest {
  private lateinit var context: Context
  private lateinit var root: File
  private lateinit var transport: LocalFilesystemSyncTransport

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    root = File(context.cacheDir, "sync-transport-${System.nanoTime()}")
    transport = LocalFilesystemSyncTransport(root)
  }

  @After
  fun tearDown() {
    root.deleteRecursively()
  }

  @Test
  fun `write if absent is atomic and does not overwrite existing objects`() = runTest {
    assertTrue(transport.writeIfAbsent("epochs/1/batches/object.op", "first".toByteArray()))
    assertFalse(transport.writeIfAbsent("epochs/1/batches/object.op", "second".toByteArray()))

    assertArrayEquals("first".toByteArray(), transport.read("epochs/1/batches/object.op"))
    assertTrue(File(root, "epochs/1/batches").listFiles().orEmpty().none { it.name.contains(".tmp-") })
  }

  @Test
  fun `path traversal and platform path separators are rejected`() = runTest {
    listOf("../outside", "epochs/../outside", "/absolute", "epochs\\bad", "epochs//bad").forEach { path ->
      val failure = runCatching { transport.writeIfAbsent(path, byteArrayOf(1)) }.exceptionOrNull()
      assertTrue(failure is IllegalArgumentException)
    }
    assertFalse(File(context.cacheDir, "outside").exists())
  }

  @Test
  fun `conditional write requires the exact current content token`() = runTest {
    val token = transport.write("epochs/1/heads/device.head", "one".toByteArray())

    val conflict = transport.writeIfMatch("epochs/1/heads/device.head", "wrong", "two".toByteArray())
    val written = transport.writeIfMatch("epochs/1/heads/device.head", token, "two".toByteArray())

    assertEquals(SyncWriteResult.Conflict, conflict)
    assertTrue(written is SyncWriteResult.Written)
    assertArrayEquals("two".toByteArray(), transport.read("epochs/1/heads/device.head"))
  }
}
