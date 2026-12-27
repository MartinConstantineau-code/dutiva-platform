package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.TransactionEntryType
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceSerialization
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalKindBudgetRepository
import com.google.firebase.Timestamp
import java.util.Date
import kotlinx.coroutines.flow.first
import org.json.JSONObject
import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class LocalKindBudgetRepositoryBehaviorTest : KindBudgetCoreRepositoryBehaviorTest() {
  private lateinit var database: LocalFinanceDatabase
  private lateinit var store: LocalFinanceStore

  @Before
  fun setUp() {
    val context = ApplicationProvider.getApplicationContext<Context>()
    database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    store = LocalFinanceStore(database)
  }

  @After
  fun tearDown() {
    database.close()
  }

  override suspend fun newSubject(): RepositorySubject {
    val ownerId = "local_" + "1234567890abcdef".repeat(2)
    return RepositorySubject(
      LocalKindBudgetRepository(store, activeOwnerId = { ownerId }),
      ownerId,
    )
  }

  override suspend fun seedCashAccount(ownerId: String, accountId: String, balanceCents: Long) {
    val now = Timestamp(Date(1_000L))
    store.upsert(ownerId, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      accountId,
      LocalFinanceSerialization.encodeCashAccount(CashAccount(
        id = accountId,
        userId = ownerId,
        name = "Chequing",
        accountType = CashAccountType.CHEQUING.name,
        balanceCents = balanceCents,
        createdAt = now,
        updatedAt = now,
      )),
    )))
  }

  override suspend fun reconcileCashAccount(ownerId: String, accountId: String, balanceCents: Long, cutoffMillis: Long) {
    val account = cashAccount(ownerId, accountId) ?: error("Missing account $accountId")
    store.upsert(ownerId, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      accountId,
      LocalFinanceSerialization.encodeCashAccount(account.copy(
        balanceCents = balanceCents,
        lastReconciledAtMillis = cutoffMillis,
      )),
    )))
  }

  override suspend fun cashAccount(ownerId: String, accountId: String): CashAccount? {
    val docs = store.observeDocuments(ownerId, LocalFinanceCollections.CASH_ACCOUNTS).first()
    val document = docs.singleOrNull { it.documentId == accountId } ?: return null
    return LocalFinanceSerialization.decodeCashAccount(JSONObject(document.payloadJson))
  }

  override suspend fun seedRecurringRule(ownerId: String, ruleId: String, accountId: String) {
    val now = Timestamp(Date(1_000L))
    store.upsert(ownerId, listOf(LocalDocumentWrite(
      LocalFinanceCollections.RECURRING_RULES,
      ruleId,
      LocalFinanceSerialization.encodeRecurringRule(RecurringRule(
        id = ruleId,
        userId = ownerId,
        title = "Paycheque",
        amountCents = testCents(1000.0),
        entryType = TransactionEntryType.INCOME.name,
        categoryId = "income",
        categoryName = "Income",
        accountId = accountId,
        cadence = RecurringCadence.MONTHLY.name,
        nextDueAtMillis = 1_700_000_000_000L,
        active = true,
        createdAt = now,
        updatedAt = now,
      )),
    )))
  }

  override suspend fun recurringRule(ownerId: String, ruleId: String): RecurringRule? {
    val docs = store.observeDocuments(ownerId, LocalFinanceCollections.RECURRING_RULES).first()
    val document = docs.singleOrNull { it.documentId == ruleId } ?: return null
    return LocalFinanceSerialization.decodeRecurringRule(JSONObject(document.payloadJson))
  }

}
