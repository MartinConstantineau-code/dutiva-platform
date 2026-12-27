package com.example.data.sync

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class GoogleDriveSyncSettingsStoreTest {
    private lateinit var context: Context
    private lateinit var store: GoogleDriveSyncSettingsStore

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        store = GoogleDriveSyncSettingsStore(context)
        store.clear()
    }

    @Test
    fun `corrupt configuration fails closed`() {
        context.getSharedPreferences("kindbudget_google_drive_sync", Context.MODE_PRIVATE)
            .edit().putString("configuration", "not-json").commit()

        var failure: Exception? = null
        try {
            store.loadMetadata()
        } catch (e: Exception) {
            failure = e
        }
        assertNotNull(failure)
    }
    @Test
    fun `corrupt configuration does not crash conflict observation`() = runTest {
        context.getSharedPreferences("kindbudget_google_drive_sync", Context.MODE_PRIVATE)
            .edit().putString("configuration", "not-json").commit()

        val database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java).build()
        try {
            val conflicts = GoogleDriveSyncRuntime(
                context,
                settingsStore = store,
                store = LocalFinanceStore(database),
            ).observeSyncConflicts("local_0123456789abcdef0123456789abcdef")
                .first()

            assertTrue(conflicts.isEmpty())
        } finally {
            database.close()
        }
    }

}
