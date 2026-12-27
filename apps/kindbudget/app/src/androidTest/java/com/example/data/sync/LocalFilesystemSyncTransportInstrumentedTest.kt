package com.example.data.sync

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LocalFilesystemSyncTransportInstrumentedTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val root = File(context.cacheDir, "filesystem-transport-test")

    @After
    fun cleanup() {
        root.deleteRecursively()
    }

    @Test
    fun writeIfAbsentIsAtomicEnoughForAndroidApplicationStorage() {
        cleanup()
        val transport = LocalFilesystemSyncTransport(root)
        runBlocking {
            assertTrue(transport.writeIfAbsent("keys/vault.key", byteArrayOf(1, 2, 3)))
            assertFalse(transport.writeIfAbsent("keys/vault.key", byteArrayOf(4, 5, 6)))
            assertArrayEquals(byteArrayOf(1, 2, 3), transport.read("keys/vault.key"))
        }
    }
}
