package com.example

import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.data.local.LocalDatabaseEncryption
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceBackupCodec
import com.example.data.local.LocalFinanceBackupRepository
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.BudgetCategory
import com.example.data.UserProfile
import com.example.data.local.LocalFinanceSerialization
import com.google.firebase.Timestamp
import java.util.Date
import java.io.File
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LocalFinanceBackupInstrumentedTest {
  private val context = InstrumentationRegistry.getInstrumentation().targetContext
  private val sourceName = "kindbudget-backup-source-instrumented.db"
  private val targetName = "kindbudget-backup-target-instrumented.db"

  @After
  fun cleanup() {
    deleteWithSidecars(context.getDatabasePath(sourceName))
    deleteWithSidecars(context.getDatabasePath(targetName))
    context.getSharedPreferences("kindbudget-backup-source-security-test", 0).edit().clear().commit()
    context.getSharedPreferences("kindbudget-backup-target-security-test", 0).edit().clear().commit()
  }

  @Test
  fun encryptedSqlCipherBackupRestoresIntoFreshEncryptedSqlCipherStore() {
    cleanup()
    runBlocking {
      val sourceDb = encryptedDatabase(sourceName, "kindbudget-backup-source-security-test", "kindbudget-backup-source-wrap-test")
      val sourceStore = LocalFinanceStore(sourceDb)
      try {
        sourceStore.upsert(
          SOURCE_OWNER,
          listOf(
            LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", budgetPayload("budget1", SOURCE_OWNER, "Instrumented groceries")),
            LocalDocumentWrite(LocalFinanceCollections.PROFILE, SOURCE_OWNER, profilePayload(SOURCE_OWNER)),
          ),
          nowMillis = 1_000L,
        )
        val backup = LocalFinanceBackupRepository(context, SOURCE_OWNER, sourceStore).collect()
        val password = "instrumented portable passphrase".toCharArray()
        val encrypted = LocalFinanceBackupCodec.encrypt(backup, password)
        val decoded = LocalFinanceBackupCodec.decrypt(encrypted, password)

        val targetDb = encryptedDatabase(targetName, "kindbudget-backup-target-security-test", "kindbudget-backup-target-wrap-test")
        val targetStore = LocalFinanceStore(targetDb)
        try {
          assertEquals(2, LocalFinanceBackupRepository(context, TARGET_OWNER, targetStore).restore(decoded))
          val restored = targetStore.backupDocuments(TARGET_OWNER)
          assertEquals(2, restored.size)
          val profile = restored.single { it.collection == LocalFinanceCollections.PROFILE }
          assertEquals(TARGET_OWNER, profile.documentId)
          assertEquals(TARGET_OWNER, JSONObject(profile.payloadJson).getString("userId"))
          val budget = restored.single { it.collection == LocalFinanceCollections.BUDGETS }
          assertEquals("Instrumented groceries", JSONObject(budget.payloadJson).getString("name"))
          assertEquals(2, targetStore.pendingMutations(TARGET_OWNER, 10).size)
        } finally {
          targetDb.close()
        }
      } finally {
        sourceDb.close()
      }
    }
  }

  private fun encryptedDatabase(name: String, prefs: String, alias: String): LocalFinanceDatabase =
    Room.databaseBuilder(context, LocalFinanceDatabase::class.java, name)
      .openHelperFactory(
        LocalDatabaseEncryption.prepareAndCreateFactory(
          context,
          databaseName = name,
          prefsName = prefs,
          wrappingKeyAlias = alias,
        )
      )
      .addMigrations(LocalFinanceDatabase.MIGRATION_1_2, LocalFinanceDatabase.MIGRATION_2_3, LocalFinanceDatabase.MIGRATION_3_4)
      .allowMainThreadQueries()
      .build()

  private fun budgetPayload(id: String, owner: String, name: String): JSONObject =
    LocalFinanceSerialization.encodeBudget(
      BudgetCategory(id = id, userId = owner, name = name, monthlyLimitCents = 42_575L, createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun profilePayload(owner: String): JSONObject =
    LocalFinanceSerialization.encodeProfile(
      UserProfile(id = owner, userId = owner, displayName = "Instrumented owner", monthlyIncomeCents = 400_000L, createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun timestamp(value: Long) = Timestamp(Date(value))

  private fun deleteWithSidecars(file: File) {
    listOf(
      File(file.absolutePath + "-wal"),
      File(file.absolutePath + "-shm"),
      File(file.absolutePath + "-journal"),
      file,
    ).forEach { it.delete() }
  }

  private companion object {
    const val SOURCE_OWNER = "local_cccccccccccccccccccccccccccccccc"
    const val TARGET_OWNER = "local_dddddddddddddddddddddddddddddddd"
  }
}
