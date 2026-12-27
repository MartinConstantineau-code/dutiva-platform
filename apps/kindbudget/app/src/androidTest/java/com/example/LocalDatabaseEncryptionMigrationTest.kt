package com.example

import androidx.room.Room
import androidx.sqlite.db.SupportSQLiteOpenHelper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.data.local.LocalDatabaseEncryption
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.canonicalPayloadHash
import java.io.File
import kotlinx.coroutines.runBlocking
import android.database.sqlite.SQLiteDatabase
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LocalDatabaseEncryptionMigrationTest {
  private val context = InstrumentationRegistry.getInstrumentation().targetContext
  private val databaseName = "kindbudget-local-migration-test.db"
  private val database = context.getDatabasePath(databaseName)

  @After
  fun cleanup() {
    deleteWithSidecars(database)
    deleteWithSidecars(retiredFile())
    deleteWithSidecars(encryptingFile())
    context.getSharedPreferences("kindbudget-local-security-instrumented-test", 0).edit().clear().commit()
  }

  @Test
  fun plaintextRoomDatabaseMigratesToVerifiableEncryptedSqlCipherStore() {
    cleanup()
    createPlaintextRoomDatabase()

    val factory = prepareFactory()

    assertMigratedFiles()
    assertMigratedRoomReadable(factory)
  }

  @Test
  fun interruptedMigrationDiscardsIncompleteCandidateAndRetriesFromPlaintext() {
    cleanup()
    createPlaintextRoomDatabase()
    assertTrue(database.renameTo(retiredFile()))
    encryptingFile().writeBytes(byteArrayOf(1, 2, 3, 4))

    val factory = prepareFactory()

    assertMigratedFiles()
    assertMigratedRoomReadable(factory)
  }

  private fun createPlaintextRoomDatabase() {
    database.parentFile?.mkdirs()
    SQLiteDatabase.openDatabase(
      database.absolutePath,
      null as SQLiteDatabase.CursorFactory?,
      SQLiteDatabase.CREATE_IF_NECESSARY,
    ).use { plaintext ->
      plaintext.enableWriteAheadLogging()
      plaintext.execSQL("CREATE TABLE IF NOT EXISTS `local_documents` (`ownerId` TEXT NOT NULL, `collection` TEXT NOT NULL, `documentId` TEXT NOT NULL, `payloadJson` TEXT NOT NULL, `createdAtMillis` INTEGER NOT NULL, `updatedAtMillis` INTEGER NOT NULL, `revision` INTEGER NOT NULL, `syncState` TEXT NOT NULL, `deleted` INTEGER NOT NULL, PRIMARY KEY(`ownerId`, `collection`, `documentId`));")
      plaintext.execSQL("CREATE INDEX IF NOT EXISTS `index_local_documents_ownerId_collection_updatedAtMillis` ON `local_documents` (`ownerId`, `collection`, `updatedAtMillis`);")
      plaintext.execSQL("CREATE TABLE IF NOT EXISTS `local_mutations` (`mutationId` TEXT NOT NULL, `ownerId` TEXT NOT NULL, `collection` TEXT NOT NULL, `documentId` TEXT NOT NULL, `operation` TEXT NOT NULL, `payloadJson` TEXT, `baseRevision` INTEGER NOT NULL, `createdAtMillis` INTEGER NOT NULL, `attemptCount` INTEGER NOT NULL, `lastAttemptAtMillis` INTEGER NOT NULL, `lastError` TEXT, PRIMARY KEY(`mutationId`));")
      plaintext.execSQL("CREATE INDEX IF NOT EXISTS `index_local_mutations_ownerId_createdAtMillis` ON `local_mutations` (`ownerId`, `createdAtMillis`);")
      plaintext.execSQL("CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT);")
      plaintext.execSQL("INSERT OR REPLACE INTO room_master_table (id,identity_hash) VALUES(42,'2f79f1db6fefeefc6fa843fafa4b22ff');")
      val budgetPayload = legacyBudgetPayload("budget1", 123.45)
      val restoredPayload = legacyBudgetPayload("restored", 55.0)
      plaintext.execSQL("INSERT INTO local_documents(ownerId, collection, documentId, payloadJson, createdAtMillis, updatedAtMillis, revision, syncState, deleted) VALUES('owner','budgets','budget1','$budgetPayload',1,2,4,'LOCAL_ONLY',0);")
      plaintext.execSQL("INSERT INTO local_documents(ownerId, collection, documentId, payloadJson, createdAtMillis, updatedAtMillis, revision, syncState, deleted) VALUES('owner','budgets','restored','$restoredPayload',1,2,3,'LOCAL_ONLY',0);")
      plaintext.execSQL("INSERT INTO local_mutations(mutationId, ownerId, collection, documentId, operation, payloadJson, baseRevision, createdAtMillis, attemptCount, lastAttemptAtMillis, lastError) VALUES('mutation1','owner','budgets','budget1','UPSERT','$budgetPayload',0,4,0,0,NULL);")
      plaintext.execSQL("INSERT INTO local_mutations(mutationId, ownerId, collection, documentId, operation, payloadJson, baseRevision, createdAtMillis, attemptCount, lastAttemptAtMillis, lastError) VALUES('mutation2','owner','budgets','budget1','UPSERT','$budgetPayload',3,5,0,0,NULL);")
      plaintext.execSQL("INSERT INTO local_mutations(mutationId, ownerId, collection, documentId, operation, payloadJson, baseRevision, createdAtMillis, attemptCount, lastAttemptAtMillis, lastError) VALUES('restored-mutation','owner','budgets','restored','UPSERT','$restoredPayload',0,6,0,0,NULL);")
      plaintext.execSQL("PRAGMA user_version = 1;")
    }
    assertTrue(LocalDatabaseEncryption.isPlaintextSqliteFile(database))
  }

  private fun legacyBudgetPayload(id: String, monthlyLimit: Double): String =
    "{\"payloadVersion\":1,\"id\":\"$id\",\"userId\":\"owner\",\"createdAtMillis\":1,\"updatedAtMillis\":2,\"name\":\"Groceries\",\"iconKey\":\"groceries\",\"colorKey\":\"sage\",\"monthlyLimit\":$monthlyLimit}"

  private fun prepareFactory(): SupportSQLiteOpenHelper.Factory =
    LocalDatabaseEncryption.prepareAndCreateFactory(
      context,
      databaseName = databaseName,
      prefsName = "kindbudget-local-security-instrumented-test",
      wrappingKeyAlias = "kindbudget-local-db-wrap-instrumented-test",
    )

  private fun assertMigratedFiles() {
    assertTrue(database.exists())
    assertFalse(LocalDatabaseEncryption.isPlaintextSqliteFile(database))
    assertFalse(retiredFile().exists())
    assertFalse(encryptingFile().exists())
  }

  private fun assertMigratedRoomReadable(factory: SupportSQLiteOpenHelper.Factory) {
    val encryptedRoom = Room.databaseBuilder(context, LocalFinanceDatabase::class.java, databaseName)
      .openHelperFactory(factory)
      .addMigrations(LocalFinanceDatabase.MIGRATION_1_2, LocalFinanceDatabase.MIGRATION_2_3, LocalFinanceDatabase.MIGRATION_3_4)
      .allowMainThreadQueries()
      .build()
    try {
      val document = runBlocking {
        encryptedRoom.dao().getDocument("owner", "budgets", "budget1")
      }
      assertNotNull(document)
      val migratedPayload = org.json.JSONObject(document!!.payloadJson)
      assertEquals(2, migratedPayload.getInt("payloadVersion"))
      assertEquals(12345L, migratedPayload.getLong("monthlyLimitCents"))
      assertFalse(migratedPayload.has("monthlyLimit"))
      assertEquals(4L, document.revision)
      val mutations = runBlocking {
        encryptedRoom.dao().pendingMutations("owner", 10)
      }
      assertEquals(listOf("mutation1", "mutation2", "restored-mutation"), mutations.map { it.mutationId })
      assertEquals(listOf(3L, 4L, 3L), mutations.map { it.resultRevision })
      assertEquals("", mutations[0].basePayloadHash)
      assertEquals(canonicalPayloadHash("budgets", legacyBudgetPayload("budget1", 123.45)), mutations[1].basePayloadHash)
      assertEquals("", mutations[2].basePayloadHash)
      assertTrue(mutations.all { it.resolutionOfMutationId == "" && it.resolutionLocalRevision == 0L && it.resolutionLocalPayloadHash == "" })
      val migrationAudit = org.json.JSONObject(runBlocking {
        encryptedRoom.dao().syncState("migration:exactMoneyPayloadV2")!!.value
      })
      assertEquals(2, migrationAudit.getInt("scannedDocuments"))
      assertEquals(2, migrationAudit.getInt("rewrittenDocuments"))
    } finally {
      encryptedRoom.close()
    }
  }

  private fun retiredFile() = File(database.absolutePath + ".pre-encryption")
  private fun encryptingFile() = File(database.absolutePath + ".encrypting")

  private fun deleteWithSidecars(file: File) {
    listOf(
      File(file.absolutePath + "-wal"),
      File(file.absolutePath + "-shm"),
      File(file.absolutePath + "-journal"),
      file,
    ).forEach { it.delete() }
  }
}
