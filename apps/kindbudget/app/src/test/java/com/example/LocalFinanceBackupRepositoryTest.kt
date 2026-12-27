package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.BackupRestoreConflictException
import com.example.data.KindBudgetBackupCodec
import com.example.data.PassphraseBackupCrypto
import com.example.data.local.LocalBackupDocument
import com.example.data.local.LocalDocumentDelete
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceBackup
import com.example.data.local.LocalFinanceBackupCodec
import com.example.data.local.LocalFinanceBackupRepository
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalMutationOperations
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.CoachChatEntry
import com.example.data.DebtItem
import com.example.data.ImpulseItem
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.SavingsGoal
import com.example.data.SubscriptionReminder
import com.example.data.SpendTransaction
import com.example.data.UserProfile
import com.example.data.local.LocalFinanceSerialization
import com.example.data.local.LocalBackupPayloadValidator
import com.example.finance.CanadianAccountType
import com.example.finance.ForecastEvent
import com.example.finance.ForecastKind
import com.example.finance.PaydayAllocation
import com.example.finance.PaydayPlan
import com.example.finance.RegisteredAccount
import com.example.finance.RegisteredEntry
import com.example.finance.RegisteredEntryKind
import com.example.finance.RoomSnapshot
import java.time.LocalDate
import com.google.firebase.Timestamp
import java.util.Date
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class LocalFinanceBackupRepositoryTest {
  private lateinit var context: Context
  private lateinit var sourceDatabase: LocalFinanceDatabase
  private lateinit var targetDatabase: LocalFinanceDatabase
  private lateinit var sourceStore: LocalFinanceStore
  private lateinit var targetStore: LocalFinanceStore

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    sourceDatabase = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java).allowMainThreadQueries().build()
    targetDatabase = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java).allowMainThreadQueries().build()
    sourceStore = LocalFinanceStore(sourceDatabase)
    targetStore = LocalFinanceStore(targetDatabase)
  }

  @After
  fun tearDown() {
    sourceDatabase.close()
    targetDatabase.close()
  }

  @Test
  fun `encrypted local backup restores into fresh owner with final sync mutations`() = runTest {
    seedSourceStore()
    val source = LocalFinanceBackupRepository(context, SOURCE_OWNER, sourceStore)
    val backup = source.collect()
    val password = "correct portable passphrase".toCharArray()
    val encrypted = KindBudgetBackupCodec.encrypt(backup, password)

    assertFalse(String(encrypted, Charsets.UTF_8).contains("Groceries"))
    val decoded = KindBudgetBackupCodec.decrypt(encrypted, password)
    assertTrue(decoded is LocalFinanceBackup)

    val target = LocalFinanceBackupRepository(context, TARGET_OWNER, targetStore)
    val preview = target.preview(decoded)
    assertEquals(6, preview.missing)
    assertEquals(0, preview.existing)
    assertEquals(6, target.restore(decoded))

    val restored = targetStore.backupDocuments(TARGET_OWNER)
    assertEquals(6, restored.size)
    val profile = restored.single { it.collection == LocalFinanceCollections.PROFILE }
    assertEquals(TARGET_OWNER, profile.documentId)
    assertEquals(TARGET_OWNER, JSONObject(profile.payloadJson).getString("userId"))
    val budget = restored.single { it.collection == LocalFinanceCollections.BUDGETS }
    assertEquals("Groceries", JSONObject(budget.payloadJson).getString("name"))
    assertEquals(TARGET_OWNER, JSONObject(budget.payloadJson).getString("userId"))
    assertEquals(1L, budget.revision)
    val deleted = restored.single { it.documentId == "deleted1" }
    assertTrue(deleted.deleted)

    val mutations = targetStore.pendingMutations(TARGET_OWNER, 10)
    assertEquals(6, mutations.size)
    assertEquals(1, mutations.count { it.operation == LocalMutationOperations.DELETE })
    fun mutationIndex(collection: String, id: String) = mutations.indexOfFirst { it.collection == collection && it.documentId == id }
    assertTrue(mutationIndex(LocalFinanceCollections.CASH_ACCOUNTS, "account1") < mutationIndex(LocalFinanceCollections.TRANSACTIONS, "deleted1"))
    assertTrue(mutationIndex("registeredFinance", "registered1") < mutationIndex("registeredFinance", "entry1"))
    assertEquals(mutations.size, mutations.map { it.transactionId }.distinct().size)
    mutations.forEach { mutation ->
      val document = restored.single { it.collection == mutation.collection && it.documentId == mutation.documentId }
      assertEquals(document.revision, mutation.resultRevision)
    }
    assertEquals(0, target.restore(decoded))
  }

  @Test
  fun `conflicting restore is refused atomically before any document is written`() = runTest {
    seedSourceStore()
    val backup = LocalFinanceBackupRepository(context, SOURCE_OWNER, sourceStore).collect()
    targetStore.upsert(
      TARGET_OWNER,
      listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", budgetPayload("budget1", TARGET_OWNER, "Different"))),
      nowMillis = 5_000L,
    )

    val target = LocalFinanceBackupRepository(context, TARGET_OWNER, targetStore)
    val result = runCatching { target.restore(backup) }

    assertTrue(result.exceptionOrNull() is BackupRestoreConflictException)
    val remaining = targetStore.backupDocuments(TARGET_OWNER)
    assertEquals(1, remaining.size)
    assertEquals("Different", JSONObject(remaining.single().payloadJson).getString("name"))
    assertEquals(1, targetStore.pendingMutations(TARGET_OWNER, 10).size)
  }

  @Test
  fun `wrong passphrase and tampering are rejected`() = runTest {
    seedSourceStore()
    val backup = LocalFinanceBackupRepository(context, SOURCE_OWNER, sourceStore).collect()
    val password = "correct portable passphrase".toCharArray()
    val encrypted = LocalFinanceBackupCodec.encrypt(backup, password)

    assertTrue(runCatching { LocalFinanceBackupCodec.decrypt(encrypted, "wrong portable passphrase".toCharArray()) }.isFailure)
    val tampered = encrypted.copyOf()
    tampered[tampered.lastIndex] = (tampered.last().toInt() xor 1).toByte()
    assertTrue(runCatching { LocalFinanceBackupCodec.decrypt(tampered, password) }.isFailure)
  }

  @Test
  fun `validator accepts canonical payloads for every local collection`() {
    val created = timestamp(100L)
    val cases = listOf(
      Triple(LocalFinanceCollections.PROFILE, SOURCE_OWNER, profilePayload(SOURCE_OWNER)),
      Triple(LocalFinanceCollections.BUDGETS, "budget1", budgetPayload("budget1", SOURCE_OWNER, "Groceries")),
      Triple(LocalFinanceCollections.TRANSACTIONS, "transaction1", transactionPayload("transaction1", SOURCE_OWNER, "Lunch")),
      Triple(LocalFinanceCollections.SAVINGS_GOALS, "goal1", LocalFinanceSerialization.encodeSavingsGoal(
        SavingsGoal(id = "goal1", userId = SOURCE_OWNER, name = "Emergency", targetAmountCents = testCents(2_000.0), currentAmountCents = testCents(250.25), targetDateMillis = 1_800_000_000_000L, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.DEBTS, "debt1", LocalFinanceSerialization.encodeDebt(
        DebtItem(id = "debt1", userId = SOURCE_OWNER, name = "Card", originalBalanceCents = testCents(1_000.0), currentBalanceCents = testCents(450.5), dueDayOfMonth = 12L, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.IMPULSE_ITEMS, "impulse1", LocalFinanceSerialization.encodeImpulse(
        ImpulseItem(id = "impulse1", userId = SOURCE_OWNER, itemName = "Game", estimatedPriceCents = testCents(89.99), startedAtMillis = 4L, unlockAtMillis = 5L, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.REMINDERS, "reminder1", LocalFinanceSerialization.encodeReminder(
        SubscriptionReminder(id = "reminder1", userId = SOURCE_OWNER, name = "Streaming", amountCents = testCents(12.99), dueDayOfMonth = 9L, isFreeTrial = true, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.COACH_MESSAGES, "coach1", LocalFinanceSerialization.encodeCoachMessage(
        CoachChatEntry(id = "coach1", userId = SOURCE_OWNER, isUser = true, text = "Log lunch", actionAmountCents = testCents(14.5), sentAtMillis = 6L, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.CASH_ACCOUNTS, "account1", LocalFinanceSerialization.encodeCashAccount(
        CashAccount(id = "account1", userId = SOURCE_OWNER, name = "Chequing", accountType = CashAccountType.CHEQUING.name, balanceCents = testCents(250.75), defaultAccount = true, lastReconciledAtMillis = 7L, createdAt = created, updatedAt = created)
      )),
      Triple(LocalFinanceCollections.RECURRING_RULES, "rule1", LocalFinanceSerialization.encodeRecurringRule(
        RecurringRule(id = "rule1", userId = SOURCE_OWNER, title = "Rent", amountCents = testCents(1_200.0), categoryId = "home", categoryName = "Housing", accountId = "account1", cadence = RecurringCadence.MONTHLY.name, nextDueAtMillis = 8L, lastLoggedPeriodKey = "2026-11-01", anchorDayOfMonth = 1, createdAt = created, updatedAt = created)
      )),
      Triple("paydayPlans", "current", LocalFinanceSerialization.encodePaydayPlan(
        PaydayPlan(LocalDate.of(2026, 1, 1), LocalDate.of(2026, 1, 15), 250_000L, PaydayAllocation.entries.associateWith { 0L }), 1L, "token1"
      )),
      Triple("plannedEvents", "event1", LocalFinanceSerialization.encodeForecastEvent(
        ForecastEvent("event1", "Insurance", LocalDate.of(2026, 1, 10), ForecastKind.EXPENSE, 12_000L, reviewed = true), 1L, "token1"
      )),
      Triple("registeredFinance", "registered1", LocalFinanceSerialization.encodeRegisteredAccount(
        RegisteredAccount("registered1", "TFSA savings", CanadianAccountType.TFSA)
      )),
      Triple("registeredFinance", "entry1", LocalFinanceSerialization.encodeRegisteredEntry(
        RegisteredEntry("entry1", "registered1", CanadianAccountType.TFSA, RegisteredEntryKind.CONTRIBUTION, 10_000L, LocalDate.of(2026, 1, 2))
      )),
      Triple("registeredFinance", "room_TFSA", LocalFinanceSerialization.encodeRegisteredRoom(
        RoomSnapshot(CanadianAccountType.TFSA, 700_000L, LocalDate.of(2026, 1, 1))
      )),
    )

    cases.forEach { (collection, id, payload) ->
      LocalBackupPayloadValidator.validate(collection, id, SOURCE_OWNER, payload.toString())
    }

    val valid = cases.first { it.first == LocalFinanceCollections.BUDGETS }
    val withExtra = JSONObject(valid.third.toString()).put("unexpected", true)
    assertTrue(runCatching { LocalBackupPayloadValidator.validate(valid.first, valid.second, SOURCE_OWNER, withExtra.toString()) }.isFailure)
    assertTrue(runCatching { LocalBackupPayloadValidator.validate(valid.first, valid.second, TARGET_OWNER, valid.third.toString()) }.isFailure)
    assertTrue(runCatching { LocalBackupPayloadValidator.validate("unknownCollection", "id", SOURCE_OWNER, valid.third.toString()) }.isFailure)
  }

  @Test
  fun `backup validation rejects duplicate documents and invalid payloads`() {
    val valid = LocalBackupDocument(LocalFinanceCollections.BUDGETS, "one", budgetPayload("one", SOURCE_OWNER, "One").toString(), 1L, 1L, 1L, false)
    assertTrue(runCatching {
      LocalFinanceBackup(SOURCE_OWNER, 1L, listOf(valid, valid.copy())).validate()
    }.isFailure)
    assertTrue(runCatching { valid.copy(payloadJson = JSONObject().put("name", "missing version").toString()).validate() }.isFailure)
    val negativeAmount = JSONObject(valid.payloadJson).put("monthlyLimitCents", -1L)
    assertTrue(runCatching {
      LocalFinanceBackup(SOURCE_OWNER, 1L, listOf(valid.copy(payloadJson = negativeAmount.toString()))).validate()
    }.isFailure)
  }

  @Test
  fun `encrypted v1 backup migrates exact decimal money to payload v2`() {
    val legacyPayload = LocalFinanceSerialization.legacyHashPayload(
      LocalFinanceCollections.BUDGETS,
      budgetPayload("budget1", SOURCE_OWNER, "Groceries"),
    )
    val encrypted = encryptLegacyLocalBackup(legacyPayload)

    val decoded = LocalFinanceBackupCodec.decrypt(encrypted, password())

    val migrated = JSONObject(decoded.documents.single().payloadJson)
    assertEquals(2, migrated.getInt("payloadVersion"))
    assertEquals(42575L, migrated.getLong("monthlyLimitCents"))
    assertFalse(migrated.has("monthlyLimit"))
  }

  @Test
  fun `encrypted v1 backup with fractional cents is rejected without rounding`() {
    val legacyPayload = LocalFinanceSerialization.legacyHashPayload(
      LocalFinanceCollections.BUDGETS,
      budgetPayload("budget1", SOURCE_OWNER, "Groceries"),
    ).put("monthlyLimit", 425.756)
    val encrypted = encryptLegacyLocalBackup(legacyPayload)

    assertTrue(runCatching { LocalFinanceBackupCodec.decrypt(encrypted, password()) }.isFailure)
  }

  private suspend fun seedSourceStore() {
    sourceStore.upsert(
      SOURCE_OWNER,
      listOf(
        LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", budgetPayload("budget1", SOURCE_OWNER, "Groceries")),
        LocalDocumentWrite(LocalFinanceCollections.PROFILE, SOURCE_OWNER, profilePayload(SOURCE_OWNER)),
        LocalDocumentWrite(LocalFinanceCollections.TRANSACTIONS, "deleted1", transactionPayload("deleted1", SOURCE_OWNER, "Deleted transaction")),
        LocalDocumentWrite(LocalFinanceCollections.CASH_ACCOUNTS, "account1", cashAccountPayload("account1", SOURCE_OWNER)),
        LocalDocumentWrite("registeredFinance", "registered1", registeredAccountPayload()),
        LocalDocumentWrite("registeredFinance", "entry1", registeredEntryPayload()),
      ),
      nowMillis = 1_000L,
    )
    sourceStore.delete(SOURCE_OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.TRANSACTIONS, "deleted1")), nowMillis = 2_000L)
  }

  private fun budgetPayload(id: String, owner: String, name: String): JSONObject =
    LocalFinanceSerialization.encodeBudget(
      BudgetCategory(id = id, userId = owner, name = name, monthlyLimitCents = testCents(425.75), createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun profilePayload(owner: String): JSONObject =
    LocalFinanceSerialization.encodeProfile(
      UserProfile(id = owner, userId = owner, displayName = "Martin", monthlyIncomeCents = testCents(4_000.0), createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun transactionPayload(id: String, owner: String, title: String): JSONObject =
    LocalFinanceSerialization.encodeTransaction(
      SpendTransaction(id = id, userId = owner, title = title, amountCents = testCents(12.50), categoryId = "food", categoryName = "Food", occurredAtMillis = 1_000L, createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun cashAccountPayload(id: String, owner: String): JSONObject =
    LocalFinanceSerialization.encodeCashAccount(
      CashAccount(id = id, userId = owner, name = "Chequing", accountType = CashAccountType.CHEQUING.name, balanceCents = testCents(250.75), defaultAccount = true, createdAt = timestamp(100L), updatedAt = timestamp(100L))
    )

  private fun registeredAccountPayload(): JSONObject =
    LocalFinanceSerialization.encodeRegisteredAccount(RegisteredAccount("registered1", "TFSA savings", CanadianAccountType.TFSA))

  private fun registeredEntryPayload(): JSONObject =
    LocalFinanceSerialization.encodeRegisteredEntry(
      RegisteredEntry("entry1", "registered1", CanadianAccountType.TFSA, RegisteredEntryKind.CONTRIBUTION, 10_000L, LocalDate.of(2026, 1, 2))
    )

  private fun encryptLegacyLocalBackup(payload: JSONObject): ByteArray {
    val plain = JSONObject()
      .put("version", 1)
      .put("format", "kindbudget-local-documents")
      .put("owner", SOURCE_OWNER)
      .put("createdAtMillis", 1_000L)
      .put("coverage", JSONObject()
        .put("local_documents", "included_including_tombstones")
        .put("local_mutations", "derived_on_restore")
        .put("external_attachments", "excluded_not_in_local_database"))
      .put("documents", org.json.JSONArray().put(JSONObject()
        .put("collection", LocalFinanceCollections.BUDGETS)
        .put("id", "budget1")
        .put("payload", payload)
        .put("createdAtMillis", 100L)
        .put("updatedAtMillis", 100L)
        .put("revision", 1L)
        .put("deleted", false)))
      .toString().toByteArray(Charsets.UTF_8)
    return PassphraseBackupCrypto.encrypt(
      plain,
      password(),
      "KINDBUDGET-LOCAL-BACKUP-1".toByteArray(Charsets.US_ASCII),
      LocalFinanceBackupCodec.MAX_FILE_BYTES,
    )
  }

  private fun password() = "correct portable passphrase".toCharArray()

  private fun timestamp(value: Long) = Timestamp(Date(value))

  private companion object {
    const val SOURCE_OWNER = "local_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    const val TARGET_OWNER = "local_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  }
}
