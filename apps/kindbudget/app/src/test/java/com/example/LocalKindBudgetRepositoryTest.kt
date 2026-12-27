package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.CoachActionType
import com.example.data.CoachConfirmation
import com.example.data.CoachTarget
import com.example.data.ImpulseStatus
import com.example.data.KindBudgetCoreRepository
import com.example.data.MoodTag
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.TransactionEntryType
import com.example.data.local.LocalCashAccountRepository
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceSerialization
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalKindBudgetRepository
import com.google.firebase.Timestamp
import java.util.Date
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class LocalKindBudgetRepositoryTest {
  private lateinit var context: Context
  private lateinit var database: LocalFinanceDatabase
  private lateinit var store: LocalFinanceStore
  private lateinit var repository: KindBudgetCoreRepository

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    store = LocalFinanceStore(database)
    repository = LocalKindBudgetRepository(store, activeOwnerId = { OWNER })
  }

  @After
  fun tearDown() {
    database.close()
  }

  @Test
  fun `profile creation preferences and observation stay local with outbox rows`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, " Martin ").isSuccess)
    val updateResult = repository.updatePreferences(OWNER, monthlyIncome = 4321.55, onboardingCompleted = true)
    assertTrue(updateResult.exceptionOrNull()?.stackTraceToString() ?: "", updateResult.isSuccess)

    val profile = repository.observeUserProfile(OWNER).first().value

    assertNotNull(profile)
    assertEquals("Martin", profile!!.displayName)
    assertEquals(4321.55, profile.monthlyIncome, 0.0001)
    assertTrue(profile.onboardingCompleted)
    assertFalse(repository.observeUserProfile(OWNER).first().fromCache)
    assertTrue(repository.isSignedInAs(OWNER))
    assertFalse(repository.isSignedInAs("local_" + "0".repeat(32)))
    assertTrue(store.pendingMutations(OWNER).isNotEmpty())
  }

  @Test
  fun `budget transfer is atomic and rejects overdraw without partial write`() = runTest {
    val first = repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 100.0).getOrThrow()
    val second = repository.addBudgetCategory(OWNER, "Fun", "sparkles", "honey", 50.0).getOrThrow()
    val before = repository.observeBudgets(OWNER).first().value
    val from = before.single { it.id == first }
    val to = before.single { it.id == second }

    assertTrue(repository.transferBudgetBetweenBuckets(OWNER, from, to, 25.0).isSuccess)
    val mutationCountBeforeFailure = store.pendingMutations(OWNER).size
    val failed = repository.transferBudgetBetweenBuckets(OWNER, from.copy(monthlyLimit = 75.0), to.copy(monthlyLimit = 75.0), 75.0)
    assertTrue(failed.isFailure)

    assertEquals(mutationCountBeforeFailure, store.pendingMutations(OWNER).size)
    val after = repository.observeBudgets(OWNER).first().value.associateBy { it.id }
    assertEquals(75.0, after.getValue(first).monthlyLimit, 0.0001)
    assertEquals(75.0, after.getValue(second).monthlyLimit, 0.0001)
  }

  @Test
  fun `transaction add update and delete preserve exact cash account balance`() = runTest {
    seedCashAccount("acct", 200.0)
    val transactionId = repository.addTransaction(
      OWNER, "Groceries", 25.25, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_700_000_000_000L, accountId = "acct",
    ).getOrThrow()
    assertEquals(174.75, cashAccount("acct").balance, 0.0001)

    assertTrue(repository.updateTransaction(
      OWNER, transactionId, "Groceries", 30.25, "food", "Food", MoodTag.ESSENTIAL, null,
    ).isSuccess)
    assertEquals(169.75, cashAccount("acct").balance, 0.0001)

    assertTrue(repository.deleteTransaction(OWNER, transactionId).isSuccess)
    assertEquals(200.0, cashAccount("acct").balance, 0.0001)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
  }

  @Test
  fun `editing or deleting a pre-reconciliation entry preserves the reconciled balance`() = runTest {
    seedCashAccount("acct", 100.0)
    val transactionId = repository.addTransaction(
      OWNER, "Old groceries", 20.0, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_000L, accountId = "acct",
    ).getOrThrow()
    assertEquals(80.0, cashAccount("acct").balance, 0.0001)

    val reconciled = cashAccount("acct").copy(balance = 100.0, lastReconciledAtMillis = 2_000L)
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      "acct",
      LocalFinanceSerialization.encodeCashAccount(reconciled),
    )))

    assertTrue(repository.updateTransaction(
      OWNER, transactionId, "Old groceries", 10.0, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_000L,
    ).isSuccess)
    assertEquals(100.0, cashAccount("acct").balance, 0.0001)
    assertNull(repository.observeTransactions(OWNER).first().value.single().accountBalanceDeltaCents)

    assertTrue(repository.deleteTransaction(OWNER, transactionId).isSuccess)
    assertEquals(100.0, cashAccount("acct").balance, 0.0001)
  }

  @Test
  fun `editing or deleting a card payment keeps both account balances linked`() = runTest {
    val accounts = LocalCashAccountRepository(store, OWNER)
    val chequing = accounts.addAccount("Everyday", CashAccountType.CHEQUING, 1000.0)
    val card = accounts.addAccount("Visa", CashAccountType.CREDIT_CARD, 200.0, creditLimit = 3000.0)
    val paymentId = accounts.recordCreditCardPayment(chequing, card, 125.50, operationId = "reviewed-payment-edit")

    assertTrue(repository.updateTransaction(
      OWNER, paymentId, "Card payment: Visa", 100.0, "transfer", "Transfer", MoodTag.PLANNED,
      "Paid Visa from Everyday", entryType = TransactionEntryType.TRANSFER,
    ).isSuccess)
    assertEquals(900.0, cashAccount(chequing).balance, 0.0001)
    assertEquals(100.0, cashAccount(card).balance, 0.0001)
    assertEquals(-10_000L, repository.observeTransactions(OWNER).first().value.single().accountBalanceDeltaCents)

    assertTrue(repository.deleteTransaction(OWNER, paymentId).isSuccess)
    assertEquals(1000.0, cashAccount(chequing).balance, 0.0001)
    assertEquals(200.0, cashAccount(card).balance, 0.0001)
  }

  @Test
  fun `savings milestones and reversal use exact cents`() = runTest {
    val goal = repository.addSavingsGoal(OWNER, "Emergency", "savings", 1000.0, 200.0).getOrThrow()
    val created = repository.observeSavingsGoals(OWNER).first().value.single { it.id == goal }

    val milestone = repository.contributeToSavingsGoal(OWNER, created, 50.0).getOrThrow()

    assertEquals(25L, milestone)
    assertEquals(250.0, repository.observeSavingsGoals(OWNER).first().value.single().currentAmount, 0.0001)
    assertTrue(repository.revertSavingsContribution(OWNER, goal, 50.0).isSuccess)
    val reverted = repository.observeSavingsGoals(OWNER).first().value.single()
    assertEquals(200.0, reverted.currentAmount, 0.0001)
    assertEquals(0L, reverted.highestMilestonePct)
  }

  @Test
  fun `debt payment writes linked transaction atomically and undo reverses both`() = runTest {
    seedCashAccount("acct", 500.0)
    val debtId = repository.addDebt(OWNER, "Card", 1000.0, 400.0, 19.99, 35.0, 15).getOrThrow()
    val debt = repository.observeDebts(OWNER).first().value.single { it.id == debtId }

    val outcome = repository.logDebtPayment(
      OWNER, debt, 125.0, fromAccountId = "acct",
      budgetCategoryId = "bills", budgetCategoryName = "Bills",
    ).getOrThrow()

    assertEquals(275.0, repository.observeDebts(OWNER).first().value.single().currentBalance, 0.0001)
    assertEquals(375.0, cashAccount("acct").balance, 0.0001)
    val payment = repository.observeTransactions(OWNER).first().value.single { it.id == outcome.createdTransactionId }
    assertEquals(TransactionEntryType.EXPENSE.name, payment.entryType)
    assertEquals(-12500L, payment.accountBalanceDeltaCents)

    assertTrue(repository.revertDebtPayment(
      OWNER, debtId, outcome.balanceReductionAmount, outcome.createdTransactionId, outcome.previousLastPaidMonthKey,
    ).isSuccess)
    assertEquals(400.0, repository.observeDebts(OWNER).first().value.single().currentBalance, 0.0001)
    assertEquals(500.0, cashAccount("acct").balance, 0.0001)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
  }

  @Test
  fun `handling a bill is idempotent for the current month`() = runTest {
    val reminderId = repository.addSubscriptionReminder(OWNER, "Internet", 65.0, 12, false, 0L).getOrThrow()
    val reminder = repository.observeReminders(OWNER).first().value.single { it.id == reminderId }

    val first = repository.handleBill(OWNER, reminder, true, "bills", "Bills").getOrThrow()
    val second = repository.handleBill(OWNER, reminder, true, "bills", "Bills").getOrThrow()

    assertTrue(first.changed)
    assertFalse(second.changed)
    assertEquals(1, repository.observeTransactions(OWNER).first().value.size)
  }

  @Test
  fun `coach confirmation consumes card once and undo restores exact ledger state`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, "Martin").isSuccess)
    val budgetId = repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 300.0).getOrThrow()
    val messageId = repository.addCoachMessage(
      OWNER, false, "I can log lunch", CoachActionType.LOG_SPEND,
      "Lunch", 14.50, "Food", sentAtMillis = 10_000L, messageId = "msg1",
    ).getOrThrow()
    val confirmation = CoachConfirmation(
      messageId = messageId,
      type = CoachActionType.LOG_SPEND,
      title = "Lunch",
      amountCents = 1450L,
      proposedCategory = "Food",
      target = CoachTarget(budgetId, "Food"),
    )

    val receipt = repository.confirmCoachAction(OWNER, confirmation).getOrThrow()
    val second = repository.confirmCoachAction(OWNER, confirmation)

    assertTrue(second.isFailure)
    val transaction = repository.observeTransactions(OWNER).first().value.single { it.id == receipt.id }
    assertEquals(14.50, transaction.amount, 0.0001)
    assertTrue(repository.observeCoachMessages(OWNER).first().entries.single().actionExecuted)
    assertEquals(40L, repository.observeUserProfile(OWNER).first().value!!.sparkTokens)

    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = true).isSuccess)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = false).isSuccess)
    assertEquals(1, repository.observeTransactions(OWNER).first().value.size)
  }

  @Test
  fun `recurring transaction marks exact schedule once and repeat period fails atomically`() = runTest {
    seedCashAccount("acct", 500.0)
    seedRecurringRule("rule")
    val mutationCount = store.pendingMutations(OWNER).size

    val transactionId = repository.addTransaction(
      OWNER, "Paycheque", 1000.0, "income", "Income", MoodTag.PLANNED, null,
      occurredAtMillis = 1_700_000_000_000L, entryType = TransactionEntryType.INCOME,
      accountId = "acct", recurringRuleId = "rule", recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L, recurringExpectedDueAtMillis = 1_700_000_000_000L,
    ).getOrThrow()

    assertEquals(1500.0, cashAccount("acct").balance, 0.0001)
    val rule = recurringRule("rule")
    assertEquals("2026-12-15", rule.lastLoggedPeriodKey)
    assertEquals(1_800_000_000_000L, rule.nextDueAtMillis)

    val repeat = repository.addTransaction(
      OWNER, "Paycheque", 1000.0, "income", "Income", MoodTag.PLANNED, null,
      occurredAtMillis = 1_700_000_100_000L, entryType = TransactionEntryType.INCOME,
      accountId = "acct", recurringRuleId = "rule", recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L, recurringExpectedDueAtMillis = 1_800_000_000_000L,
    )
    assertTrue(repeat.isFailure)
    assertEquals(1, repository.observeTransactions(OWNER).first().value.count { it.id == transactionId })
    assertEquals(1500.0, cashAccount("acct").balance, 0.0001)
    assertEquals(mutationCount + 3, store.pendingMutations(OWNER).size)
    assertEquals(
      listOf(LocalFinanceCollections.TRANSACTIONS, LocalFinanceCollections.CASH_ACCOUNTS, LocalFinanceCollections.RECURRING_RULES),
      store.pendingMutations(OWNER).takeLast(3).map { it.collection },
    )
  }

  @Test
  fun `coach savings confirmation updates goal reward and card in one commit`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, "Martin").isSuccess)
    val goalId = repository.addSavingsGoal(OWNER, "Emergency", "savings", 100.0, 0.0).getOrThrow()
    val messageId = repository.addCoachMessage(
      OWNER, false, "I can move money", CoachActionType.SAVINGS_DEPOSIT,
      "Emergency deposit", 25.0, "Savings", sentAtMillis = 10_000L, messageId = "save1",
    ).getOrThrow()
    val confirmation = CoachConfirmation(
      messageId = messageId,
      type = CoachActionType.SAVINGS_DEPOSIT,
      title = "Emergency deposit",
      amountCents = 2500L,
      proposedCategory = "Savings",
      target = CoachTarget(goalId, "Emergency", expectedCents = 0L),
    )

    val receipt = repository.confirmCoachAction(OWNER, confirmation).getOrThrow()

    val goal = repository.observeSavingsGoals(OWNER).first().value.single()
    assertEquals(25.0, goal.currentAmount, 0.0001)
    assertEquals(25L, goal.highestMilestonePct)
    assertEquals(95L, repository.observeUserProfile(OWNER).first().value!!.sparkTokens)
    assertTrue(repository.observeCoachMessages(OWNER).first().entries.single().actionExecuted)

    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = true).isSuccess)
    assertEquals(0.0, repository.observeSavingsGoals(OWNER).first().value.single().currentAmount, 0.0001)
    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = false).isSuccess)
    assertEquals(25.0, repository.observeSavingsGoals(OWNER).first().value.single().currentAmount, 0.0001)
  }

  @Test
  fun `reset clears financial records but preserves budgets profile and account shells`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, "Martin").isSuccess)
    seedCashAccount("acct", 200.0)
    repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 300.0)
    repository.addSavingsGoal(OWNER, "Emergency", "savings", 1000.0, 200.0)
    repository.addTransaction(OWNER, "Groceries", 25.0, "food", "Food", MoodTag.ESSENTIAL, null, accountId = "acct")

    assertTrue(repository.resetAllFinancialNumbers(OWNER, 123_000L, newBaselineBudget = 2500.0).isSuccess)

    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
    assertEquals(1, repository.observeBudgets(OWNER).first().value.size)
    assertEquals(0.0, repository.observeSavingsGoals(OWNER).first().value.single().currentAmount, 0.0001)
    assertEquals(0.0, cashAccount("acct").balance, 0.0001)
    assertEquals(123_000L, cashAccount("acct").lastReconciledAtMillis)
    val profile = repository.observeUserProfile(OWNER).first().value!!
    assertEquals(2500.0, profile.monthlyIncome, 0.0001)
    assertEquals(123_000L, profile.freshStartMillis)
  }

  private suspend fun seedCashAccount(id: String, balance: Double) {
    val now = Timestamp(Date(1_000L))
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      id,
      LocalFinanceSerialization.encodeCashAccount(CashAccount(
        id = id, userId = OWNER, name = "Chequing", accountType = CashAccountType.CHEQUING.name,
        balance = balance, createdAt = now, updatedAt = now,
      )),
    )))
  }

  private suspend fun seedRecurringRule(id: String) {
    val now = Timestamp(Date(1_000L))
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.RECURRING_RULES,
      id,
      LocalFinanceSerialization.encodeRecurringRule(RecurringRule(
        id = id, userId = OWNER, title = "Paycheque", amount = 1000.0,
        entryType = TransactionEntryType.INCOME.name, categoryId = "income", categoryName = "Income",
        accountId = "acct", cadence = RecurringCadence.MONTHLY.name,
        nextDueAtMillis = 1_700_000_000_000L, active = true,
        createdAt = now, updatedAt = now,
      )),
    )))
  }

  private suspend fun recurringRule(id: String): RecurringRule {
    val docs = store.observeDocuments(OWNER, LocalFinanceCollections.RECURRING_RULES).first()
    return LocalFinanceSerialization.decodeRecurringRule(org.json.JSONObject(docs.single { it.documentId == id }.payloadJson))
  }

  private suspend fun cashAccount(id: String): CashAccount {
    val docs = store.observeDocuments(OWNER, LocalFinanceCollections.CASH_ACCOUNTS).first()
    return LocalFinanceSerialization.decodeCashAccount(org.json.JSONObject(docs.single { it.documentId == id }.payloadJson))
  }

  private companion object {
    const val OWNER = "local_0123456789abcdef0123456789abcdef"
  }
}
