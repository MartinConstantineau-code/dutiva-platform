package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.CoachChatEntry
import com.example.data.DebtItem
import com.example.data.ImpulseItem
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.UserProfile
import com.example.data.local.LocalDocumentDelete
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceSerialization
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalIdentityStore
import com.example.data.local.LocalMutationOperations
import com.example.data.local.canonicalPayloadHash
import com.google.firebase.Timestamp
import java.util.Date
import kotlinx.coroutines.flow.first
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
class LocalFinanceStoreTest {
  private lateinit var context: Context
  private lateinit var database: LocalFinanceDatabase
  private lateinit var store: LocalFinanceStore

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    store = LocalFinanceStore(database)
  }

  @After
  fun tearDown() {
    database.close()
  }

  @Test
  fun `upsert observes document and writes outbox atomically`() = runTest {
    val payload = LocalFinanceSerialization.encodeBudget(
      BudgetCategory(
        id = "budget1",
        userId = OWNER,
        name = "Groceries",
        monthlyLimitCents = testCents(425.75),
        createdAt = timestamp(1_000L),
        updatedAt = timestamp(2_000L),
      )
    )

    val documents = store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload)), nowMillis = 3_000L)

    assertEquals(1, documents.size)
    assertEquals(1L, documents.single().revision)
    assertEquals(3_000L, documents.single().createdAtMillis)
    val emitted = store.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first()
    assertEquals(1, emitted.size)
    val decoded = LocalFinanceSerialization.decodeBudget(JSONObject(emitted.single().payloadJson))
    assertEquals("Groceries", decoded.name)
    assertEquals(42_575L, decoded.monthlyLimitCents)
    assertEquals(1L, store.observePendingMutationCount(OWNER).first())
    val mutation = store.pendingMutations(OWNER).single()
    assertEquals(LocalMutationOperations.UPSERT, mutation.operation)
    assertEquals(0L, mutation.baseRevision)
  }

  @Test
  fun `failed mixed transaction rolls back documents and outbox rows`() = runTest {
    val first = LocalFinanceSerialization.encodeBudget(BudgetCategory(id = "budget1", userId = OWNER, name = "One"))
    val second = LocalFinanceSerialization.encodeBudget(BudgetCategory(id = "budget2", userId = OWNER, name = "Two"))

    val result = runCatching {
      store.transact(OWNER) { tx ->
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "budget1", first)
        tx.upsertDocument(LocalFinanceCollections.BUDGETS, "budget2", second)
        throw IllegalStateException("simulated crash before commit")
      }
    }

    assertTrue(result.isFailure)
    assertTrue(store.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
    assertEquals(0L, store.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `more than one hundred atomic writes can commit as one bulk operation`() = runTest {
    val result = runCatching {
      store.transact(OWNER) { tx ->
        repeat(LocalFinanceStore.MAX_TRANSACTION_WRITES + 1) { index ->
          tx.upsertDocument(
            LocalFinanceCollections.BUDGETS,
            "budget$index",
            LocalFinanceSerialization.encodeBudget(BudgetCategory(id = "budget$index", userId = OWNER, name = "Budget $index")),
          )
        }
      }
    }

    assertTrue(result.isSuccess)
    assertEquals(LocalFinanceStore.MAX_TRANSACTION_WRITES + 1, store.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().size)
    assertEquals((LocalFinanceStore.MAX_TRANSACTION_WRITES + 1).toLong(), store.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `second upsert increments revision and deletion leaves tombstone plus delete outbox`() = runTest {
    val payload = LocalFinanceSerialization.encodeBudget(BudgetCategory(id = "budget1", userId = OWNER, name = "Groceries"))
    store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload)), nowMillis = 1_000L)
    store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", payload.put("name", "Food"))), nowMillis = 2_000L)

    store.delete(OWNER, listOf(LocalDocumentDelete(LocalFinanceCollections.BUDGETS, "budget1")), nowMillis = 3_000L)

    assertTrue(store.observeDocuments(OWNER, LocalFinanceCollections.BUDGETS).first().isEmpty())
    val mutations = store.pendingMutations(OWNER)
    assertEquals(3, mutations.size)
    assertEquals(LocalMutationOperations.DELETE, mutations.last().operation)
    assertEquals(2L, mutations.last().baseRevision)
    assertEquals(3L, store.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `core model payload round trips preserve financial fields`() {
    val created = timestamp(1_700_000_000_000L)
    val profile = UserProfile(
      id = OWNER,
      userId = OWNER,
      displayName = "Martin",
      monthlyIncomeCents = testCents(4321.55),
      sparkTokens = 77L,
      totalTokensEarned = 120L,
      onboardingCompleted = true,
      recentCheckInDays = listOf("2026-12-22", "2026-12-23"),
      canadianProvinceCode = "ON",
      createdAt = created,
      updatedAt = created,
    )
    val transaction = SpendTransaction(
      id = "tx1",
      userId = OWNER,
      title = "Paycheque",
      amountCents = testCents(1234.56),
      categoryId = "income",
      categoryName = "Income",
      occurredAtMillis = 1_700_000_100_000L,
      entryType = "INCOME",
      isPreTaxIncome = true,
      accountId = "acct1",
      accountBalanceDeltaCents = 123456L,
      createdAt = created,
      updatedAt = created,
    )

    val decodedProfile = LocalFinanceSerialization.decodeProfile(LocalFinanceSerialization.encodeProfile(profile))
    val decodedTransaction = LocalFinanceSerialization.decodeTransaction(LocalFinanceSerialization.encodeTransaction(transaction))

    assertEquals(profile, decodedProfile)
    assertEquals(transaction, decodedTransaction)
  }

  @Test
  fun `remaining core payload codecs round trip`() {
    val created = timestamp(1_700_000_000_000L)
    val goal = SavingsGoal(id = "goal", userId = OWNER, name = "Emergency", targetAmountCents = testCents(2000.0), currentAmountCents = testCents(250.25), targetDateMillis = 1_800_000_000_000L, createdAt = created, updatedAt = created)
    val debt = DebtItem(id = "debt", userId = OWNER, name = "Card", originalBalanceCents = testCents(1000.0), currentBalanceCents = testCents(450.5), dueDayOfMonth = 12L, createdAt = created, updatedAt = created)
    val impulse = ImpulseItem(id = "impulse", userId = OWNER, itemName = "Game", estimatedPriceCents = testCents(89.99), startedAtMillis = 4L, unlockAtMillis = 5L, createdAt = created, updatedAt = created)
    val reminder = SubscriptionReminder(id = "reminder", userId = OWNER, name = "Streaming", amountCents = testCents(12.99), dueDayOfMonth = 9L, isFreeTrial = true, createdAt = created, updatedAt = created)
    val coach = CoachChatEntry(id = "coach", userId = OWNER, isUser = true, text = "Log lunch", actionAmountCents = testCents(14.5), sentAtMillis = 6L, createdAt = created, updatedAt = created)
    val account = CashAccount(id = "acct", userId = OWNER, name = "Chequing", accountType = CashAccountType.CHEQUING.name, balanceCents = testCents(250.75), defaultAccount = true, lastReconciledAtMillis = 7L, createdAt = created, updatedAt = created)
    val recurring = RecurringRule(id = "rule", userId = OWNER, title = "Rent", amountCents = testCents(1200.0), categoryId = "home", categoryName = "Housing", accountId = "acct", cadence = RecurringCadence.MONTHLY.name, nextDueAtMillis = 8L, lastLoggedPeriodKey = "2026-11-01", anchorDayOfMonth = 1, createdAt = created, updatedAt = created)

    assertEquals(goal, LocalFinanceSerialization.decodeSavingsGoal(LocalFinanceSerialization.encodeSavingsGoal(goal)))
    assertEquals(debt, LocalFinanceSerialization.decodeDebt(LocalFinanceSerialization.encodeDebt(debt)))
    assertEquals(impulse, LocalFinanceSerialization.decodeImpulse(LocalFinanceSerialization.encodeImpulse(impulse)))
    assertEquals(reminder, LocalFinanceSerialization.decodeReminder(LocalFinanceSerialization.encodeReminder(reminder)))
    assertEquals(coach, LocalFinanceSerialization.decodeCoachMessage(LocalFinanceSerialization.encodeCoachMessage(coach)))
    assertEquals(account, LocalFinanceSerialization.decodeCashAccount(LocalFinanceSerialization.encodeCashAccount(account)))
    assertEquals(recurring, LocalFinanceSerialization.decodeRecurringRule(LocalFinanceSerialization.encodeRecurringRule(recurring)))
  }

  @Test
  fun `local identity is stable random and cloud link is optional metadata`() {
    context.getSharedPreferences("kindbudget_local_identity", Context.MODE_PRIVATE).edit().clear().commit()
    val identities = LocalIdentityStore(context)

    val first = identities.getOrCreateAccount(nowMillis = 123L)
    val second = identities.getOrCreateAccount(nowMillis = 456L)

    assertEquals(first, second)
    assertTrue(first.ownerId.matches(Regex("local_[a-f0-9]{32}")))
    assertEquals(123L, first.createdAtMillis)
    identities.linkCloudAccount("firebase_user")
    assertEquals("firebase_user", identities.currentAccount()?.linkedCloudUserId)
    identities.unlinkCloudAccount()
    assertEquals(null, identities.currentAccount()?.linkedCloudUserId)
  }


  @Test
  fun `unpublished system generated profile can be discarded for vault join`() = runTest {
    val payload = LocalFinanceSerialization.encodeProfile(UserProfile(
      id = OWNER,
      userId = OWNER,
      displayName = "Friend",
      createdAt = timestamp(1_000L),
      updatedAt = timestamp(1_000L),
    ))
    store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, OWNER, payload)), nowMillis = 1_000L)

    assertTrue(store.discardUnpublishedSystemGeneratedProfile(OWNER))

    assertTrue(store.observeDocuments(OWNER, LocalFinanceCollections.PROFILE).first().isEmpty())
    assertEquals(0L, store.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `user edited profile is never silently discarded for vault join`() = runTest {
    val payload = LocalFinanceSerialization.encodeProfile(UserProfile(
      id = OWNER,
      userId = OWNER,
      displayName = "Friend",
      createdAt = timestamp(1_000L),
      updatedAt = timestamp(1_000L),
    ))
    store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, OWNER, payload)), nowMillis = 1_000L)
    val edited = LocalFinanceSerialization.encodeProfile(UserProfile(
      id = OWNER,
      userId = OWNER,
      displayName = "Friend",
      monthlyIncomeCents = testCents(3200.0),
      createdAt = timestamp(1_000L),
      updatedAt = timestamp(2_000L),
    ))
    store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.PROFILE, OWNER, edited)), nowMillis = 2_000L)

    assertFalse(store.discardUnpublishedSystemGeneratedProfile(OWNER))

    assertEquals(1, store.observeDocuments(OWNER, LocalFinanceCollections.PROFILE).first().size)
    assertEquals(2L, store.observePendingMutationCount(OWNER).first())
  }

  @Test
  fun `invalid owner and oversized payloads are rejected`() = runTest {
    var ownerRejected = false
    try {
      store.upsert("bad owner", listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "id", JSONObject())))
    } catch (_: IllegalArgumentException) {
      ownerRejected = true
    }
    assertTrue(ownerRejected)

    var sizeRejected = false
    try {
      store.upsert(OWNER, listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "id", JSONObject().put("large", "x".repeat(129 * 1024)))))
    } catch (_: IllegalArgumentException) {
      sizeRejected = true
    }
    assertTrue(sizeRejected)
    assertFalse(store.pendingMutations(OWNER).isNotEmpty())
  }

  @Test
  fun `legacy exact cent payload migration preserves unknown fields and base hashes`() {
    val legacy = JSONObject()
      .put("payloadVersion", 1)
      .put("id", "budget1")
      .put("userId", OWNER)
      .put("createdAtMillis", 1L)
      .put("updatedAtMillis", 2L)
      .put("name", "Groceries")
      .put("iconKey", "groceries")
      .put("colorKey", "sage")
      .put("monthlyLimit", 123.45)
      .put("futureCompatibleField", "preserved")

    val migrated = LocalFinanceSerialization.canonicalPayload(LocalFinanceCollections.BUDGETS, legacy)

    assertEquals(2, migrated.getInt("payloadVersion"))
    assertEquals(12345L, migrated.getLong("monthlyLimitCents"))
    assertFalse(migrated.has("monthlyLimit"))
    assertEquals("preserved", migrated.getString("futureCompatibleField"))
    assertEquals(
      canonicalPayloadHash(LocalFinanceCollections.BUDGETS, legacy.toString()),
      canonicalPayloadHash(LocalFinanceCollections.BUDGETS, migrated.toString()),
    )
  }

  @Test
  fun `exact cent migration preserves base hashes across financial collections`() {
    val created = timestamp(1_700_000_000_000L)
    val cases = listOf(
      LocalFinanceCollections.PROFILE to LocalFinanceSerialization.encodeProfile(UserProfile(id = OWNER, userId = OWNER, monthlyIncomeCents = testCents(4321.55), totalImpulseSavedCents = testCents(12.34), taxSetAsideBasisPoints = testBasisPoints(25.25), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.BUDGETS to LocalFinanceSerialization.encodeBudget(BudgetCategory(id = "budget", userId = OWNER, monthlyLimitCents = testCents(425.75), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.TRANSACTIONS to LocalFinanceSerialization.encodeTransaction(SpendTransaction(id = "tx", userId = OWNER, amountCents = testCents(12.99), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.SAVINGS_GOALS to LocalFinanceSerialization.encodeSavingsGoal(SavingsGoal(id = "goal", userId = OWNER, targetAmountCents = testCents(2000.0), currentAmountCents = testCents(250.25), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.DEBTS to LocalFinanceSerialization.encodeDebt(DebtItem(id = "debt", userId = OWNER, originalBalanceCents = testCents(1000.0), currentBalanceCents = testCents(450.5), aprBasisPoints = testBasisPoints(19.99), minimumPaymentCents = testCents(35.0), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.IMPULSE_ITEMS to LocalFinanceSerialization.encodeImpulse(ImpulseItem(id = "impulse", userId = OWNER, estimatedPriceCents = testCents(89.99), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.REMINDERS to LocalFinanceSerialization.encodeReminder(SubscriptionReminder(id = "reminder", userId = OWNER, amountCents = testCents(12.99), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.COACH_MESSAGES to LocalFinanceSerialization.encodeCoachMessage(CoachChatEntry(id = "coach", userId = OWNER, actionAmountCents = testCents(14.5), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.CASH_ACCOUNTS to LocalFinanceSerialization.encodeCashAccount(CashAccount(id = "acct", userId = OWNER, balanceCents = testCents(-250.75), creditLimitCents = testCents(500.0), createdAt = created, updatedAt = created)),
      LocalFinanceCollections.RECURRING_RULES to LocalFinanceSerialization.encodeRecurringRule(RecurringRule(id = "rule", userId = OWNER, amountCents = testCents(1200.0), createdAt = created, updatedAt = created)),
    )

    cases.forEach { (collection, currentPayload) ->
      val legacyPayload = LocalFinanceSerialization.legacyHashPayload(collection, currentPayload)
      val migrated = LocalFinanceSerialization.canonicalPayload(collection, legacyPayload)
      assertEquals(
        canonicalPayloadHash(collection, legacyPayload.toString()),
        canonicalPayloadHash(collection, migrated.toString()),
      )
      assertEquals(
        canonicalPayloadHash(collection, currentPayload.toString()),
        canonicalPayloadHash(collection, migrated.toString()),
      )
    }
  }

  @Test
  fun `fractional legacy cents fail closed instead of rounding during migration`() {
    val legacy = JSONObject()
      .put("payloadVersion", 1)
      .put("id", "budget1")
      .put("userId", OWNER)
      .put("name", "Groceries")
      .put("monthlyLimit", 123.456)

    assertTrue(runCatching {
      LocalFinanceSerialization.canonicalPayload(LocalFinanceCollections.BUDGETS, legacy)
    }.isFailure)
  }

  private fun timestamp(millis: Long) = Timestamp(Date(millis))

  private companion object {
    const val OWNER = "local_0123456789abcdef0123456789abcdef"
  }
}
