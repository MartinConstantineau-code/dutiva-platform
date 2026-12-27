package com.example.data.sync

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class DosyncPairingTest {
    private lateinit var root: File

    @Before
    fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        root = File(context.cacheDir, "pairing-test-${System.nanoTime()}")
    }

    @After
    fun tearDown() {
        root.deleteRecursively()
    }

    @Test
    fun `explicit create and join unlock the same vault identity`() = runTest {
        val transport = LocalFilesystemSyncTransport(root)
        val passphrase = "correct vault passphrase".toCharArray()

        val created = DosyncPairing.createVaultIdentity(transport, passphrase)
        val joined = DosyncPairing.joinVaultIdentity(transport, passphrase)

        assertTrue(created.vaultKey.contentEquals(joined.vaultKey))
        assertEquals(created.ownerId, joined.ownerId)
        assertTrue(File(root, DosyncEngine.VAULT_KEY_PATH).isFile)
        assertFalse(File(root, DosyncEngine.VAULT_KEY_PATH).readBytes().toString(Charsets.UTF_8).contains(created.ownerId))
    }

    @Test
    fun `explicit create refuses to silently join an existing vault`() = runTest {
        val transport = LocalFilesystemSyncTransport(root)
        val first = "first vault passphrase".toCharArray()
        val second = "second vault passphrase".toCharArray()
        DosyncPairing.createVaultIdentity(transport, first)
        val before = transport.read(DosyncEngine.VAULT_KEY_PATH)

        var failure: Exception? = null
        try {
            DosyncPairing.createVaultIdentity(transport, second)
        } catch (e: SyncVaultAlreadyExistsException) {
            failure = e
        }

        assertNotNull(failure)
        assertTrue(before!!.contentEquals(transport.read(DosyncEngine.VAULT_KEY_PATH)!!))
    }

    @Test
    fun `join requires an existing vault and rejects the wrong passphrase`() = runTest {
        val transport = LocalFilesystemSyncTransport(root)
        var missing: Exception? = null
        try {
            DosyncPairing.joinVaultIdentity(transport, "correct vault passphrase".toCharArray())
        } catch (e: SyncVaultNotFoundException) {
            missing = e
        }
        assertNotNull(missing)

        DosyncPairing.createVaultIdentity(transport, "correct vault passphrase".toCharArray())
        var wrong: Exception? = null
        try {
            DosyncPairing.joinVaultIdentity(transport, "wrong vault passphrase".toCharArray())
        } catch (e: SyncVaultPassphraseException) {
            wrong = e
        }
        assertNotNull(wrong)
    }
}
