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
    val updateResult = repository.updatePreferences(OWNER, monthlyIncomeCents = testCents(4321.55), onboardingCompleted = true)
    assertTrue(updateResult.exceptionOrNull()?.stackTraceToString() ?: "", updateResult.isSuccess)

    val profile = repository.observeUserProfile(OWNER).first().value

    assertNotNull(profile)
    assertEquals("Martin", profile!!.displayName)
    assertEquals(432_155L, profile.monthlyIncomeCents)
    assertTrue(profile.onboardingCompleted)
    assertFalse(repository.observeUserProfile(OWNER).first().fromCache)
    assertTrue(repository.isSignedInAs(OWNER))
    assertFalse(repository.isSignedInAs("local_" + "0".repeat(32)))
    assertTrue(store.pendingMutations(OWNER).isNotEmpty())
  }

  @Test
  fun `budget transfer is atomic and rejects overdraw without partial write`() = runTest {
    val first = repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 10_000L).getOrThrow()
    val second = repository.addBudgetCategory(OWNER, "Fun", "sparkles", "honey", 5_000L).getOrThrow()
    val before = repository.observeBudgets(OWNER).first().value
    val from = before.single { it.id == first }
    val to = before.single { it.id == second }

    assertTrue(repository.transferBudgetBetweenBuckets(OWNER, from, to, 2_500L).isSuccess)
    val mutationCountBeforeFailure = store.pendingMutations(OWNER).size
    val failed = repository.transferBudgetBetweenBuckets(OWNER, from.copy(monthlyLimitCents = testCents(75.0)), to.copy(monthlyLimitCents = testCents(75.0)), 7_500L)
    assertTrue(failed.isFailure)

    assertEquals(mutationCountBeforeFailure, store.pendingMutations(OWNER).size)
    val after = repository.observeBudgets(OWNER).first().value.associateBy { it.id }
    assertEquals(7_500L, after.getValue(first).monthlyLimitCents)
    assertEquals(7_500L, after.getValue(second).monthlyLimitCents)
  }

  @Test
  fun `transaction add update and delete preserve exact cash account balance`() = runTest {
    seedCashAccount("acct", 20_000L)
    val transactionId = repository.addTransaction(
      OWNER, "Groceries", 2_525L, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_700_000_000_000L, accountId = "acct",
    ).getOrThrow()
    assertEquals(17_475L, cashAccount("acct").balanceCents)

    assertTrue(repository.updateTransaction(
      OWNER, transactionId, "Groceries", 3_025L, "food", "Food", MoodTag.ESSENTIAL, null,
    ).isSuccess)
    assertEquals(16_975L, cashAccount("acct").balanceCents)

    assertTrue(repository.deleteTransaction(OWNER, transactionId).isSuccess)
    assertEquals(20_000L, cashAccount("acct").balanceCents)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
  }

  @Test
  fun `editing or deleting a pre-reconciliation entry preserves the reconciled balance`() = runTest {
    seedCashAccount("acct", 10_000L)
    val transactionId = repository.addTransaction(
      OWNER, "Old groceries", 2_000L, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_000L, accountId = "acct",
    ).getOrThrow()
    assertEquals(8_000L, cashAccount("acct").balanceCents)

    val reconciled = cashAccount("acct").copy(balanceCents = 10_000L, lastReconciledAtMillis = 2_000L)
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      "acct",
      LocalFinanceSerialization.encodeCashAccount(reconciled),
    )))

    assertTrue(repository.updateTransaction(
      OWNER, transactionId, "Old groceries", 1_000L, "food", "Food", MoodTag.ESSENTIAL, null,
      occurredAtMillis = 1_000L,
    ).isSuccess)
    assertEquals(10_000L, cashAccount("acct").balanceCents)
    assertNull(repository.observeTransactions(OWNER).first().value.single().accountBalanceDeltaCents)

    assertTrue(repository.deleteTransaction(OWNER, transactionId).isSuccess)
    assertEquals(10_000L, cashAccount("acct").balanceCents)
  }

  @Test
  fun `editing or deleting a card payment keeps both account balances linked`() = runTest {
    val accounts = LocalCashAccountRepository(store, OWNER)
    val chequing = accounts.addAccount("Everyday", CashAccountType.CHEQUING, 100_000L)
    val card = accounts.addAccount("Visa", CashAccountType.CREDIT_CARD, 20_000L, creditLimitCents = testCents(3000.0))
    val paymentId = accounts.recordCreditCardPayment(chequing, card, 12_550L, operationId = "reviewed-payment-edit")

    assertTrue(repository.updateTransaction(
      OWNER, paymentId, "Card payment: Visa", 10_000L, "transfer", "Transfer", MoodTag.PLANNED,
      "Paid Visa from Everyday", entryType = TransactionEntryType.TRANSFER,
    ).isSuccess)
    assertEquals(90_000L, cashAccount(chequing).balanceCents)
    assertEquals(10_000L, cashAccount(card).balanceCents)
    assertEquals(-10_000L, repository.observeTransactions(OWNER).first().value.single().accountBalanceDeltaCents)

    assertTrue(repository.deleteTransaction(OWNER, paymentId).isSuccess)
    assertEquals(100_000L, cashAccount(chequing).balanceCents)
    assertEquals(20_000L, cashAccount(card).balanceCents)
  }

  @Test
  fun `savings milestones and reversal use exact cents`() = runTest {
    val goal = repository.addSavingsGoal(OWNER, "Emergency", "savings", 100_000L, 20_000L).getOrThrow()
    val created = repository.observeSavingsGoals(OWNER).first().value.single { it.id == goal }

    val milestone = repository.contributeToSavingsGoal(OWNER, created, 5_000L).getOrThrow()

    assertEquals(25L, milestone)
    assertEquals(25_000L, repository.observeSavingsGoals(OWNER).first().value.single().currentAmountCents)
    assertTrue(repository.revertSavingsContribution(OWNER, goal, 5_000L).isSuccess)
    val reverted = repository.observeSavingsGoals(OWNER).first().value.single()
    assertEquals(20_000L, reverted.currentAmountCents)
    assertEquals(0L, reverted.highestMilestonePct)
  }

  @Test
  fun `debt payment writes linked transaction atomically and undo reverses both`() = runTest {
    seedCashAccount("acct", 50_000L)
    val debtId = repository.addDebt(OWNER, "Card", 100_000L, 40_000L, 1_999L, 3_500L, 15).getOrThrow()
    val debt = repository.observeDebts(OWNER).first().value.single { it.id == debtId }

    val outcome = repository.logDebtPayment(
      OWNER, debt, 12_500L, fromAccountId = "acct",
      budgetCategoryId = "bills", budgetCategoryName = "Bills",
    ).getOrThrow()

    assertEquals(27_500L, repository.observeDebts(OWNER).first().value.single().currentBalanceCents)
    assertEquals(37_500L, cashAccount("acct").balanceCents)
    val payment = repository.observeTransactions(OWNER).first().value.single { it.id == outcome.createdTransactionId }
    assertEquals(TransactionEntryType.EXPENSE.name, payment.entryType)
    assertEquals(-12500L, payment.accountBalanceDeltaCents)

    assertTrue(repository.revertDebtPayment(
      OWNER, debtId, outcome.balanceReductionAmountCents, outcome.createdTransactionId, outcome.previousLastPaidMonthKey,
    ).isSuccess)
    assertEquals(40_000L, repository.observeDebts(OWNER).first().value.single().currentBalanceCents)
    assertEquals(50_000L, cashAccount("acct").balanceCents)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
  }

  @Test
  fun `handling a bill is idempotent for the current month`() = runTest {
    val reminderId = repository.addSubscriptionReminder(OWNER, "Internet", 6_500L, 12, false, 0L).getOrThrow()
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
    val budgetId = repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 30_000L).getOrThrow()
    val messageId = repository.addCoachMessage(
      OWNER, false, "I can log lunch", CoachActionType.LOG_SPEND,
      "Lunch", 1_450L, "Food", sentAtMillis = 10_000L, messageId = "msg1",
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
    assertEquals(1_450L, transaction.amountCents)
    assertTrue(repository.observeCoachMessages(OWNER).first().entries.single().actionExecuted)
    assertEquals(40L, repository.observeUserProfile(OWNER).first().value!!.sparkTokens)

    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = true).isSuccess)
    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = false).isSuccess)
    assertEquals(1, repository.observeTransactions(OWNER).first().value.size)
  }

  @Test
  fun `recurring transaction marks exact schedule once and repeat period fails atomically`() = runTest {
    seedCashAccount("acct", 50_000L)
    seedRecurringRule("rule")
    val mutationCount = store.pendingMutations(OWNER).size

    val transactionId = repository.addTransaction(
      OWNER, "Paycheque", 100_000L, "income", "Income", MoodTag.PLANNED, null,
      occurredAtMillis = 1_700_000_000_000L, entryType = TransactionEntryType.INCOME,
      accountId = "acct", recurringRuleId = "rule", recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L, recurringExpectedDueAtMillis = 1_700_000_000_000L,
    ).getOrThrow()

    assertEquals(150_000L, cashAccount("acct").balanceCents)
    val rule = recurringRule("rule")
    assertEquals("2026-12-15", rule.lastLoggedPeriodKey)
    assertEquals(1_800_000_000_000L, rule.nextDueAtMillis)

    val repeat = repository.addTransaction(
      OWNER, "Paycheque", 100_000L, "income", "Income", MoodTag.PLANNED, null,
      occurredAtMillis = 1_700_000_100_000L, entryType = TransactionEntryType.INCOME,
      accountId = "acct", recurringRuleId = "rule", recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L, recurringExpectedDueAtMillis = 1_800_000_000_000L,
    )
    assertTrue(repeat.isFailure)
    assertEquals(1, repository.observeTransactions(OWNER).first().value.count { it.id == transactionId })
    assertEquals(150_000L, cashAccount("acct").balanceCents)
    assertEquals(mutationCount + 3, store.pendingMutations(OWNER).size)
    assertEquals(
      listOf(LocalFinanceCollections.TRANSACTIONS, LocalFinanceCollections.CASH_ACCOUNTS, LocalFinanceCollections.RECURRING_RULES),
      store.pendingMutations(OWNER).takeLast(3).map { it.collection },
    )
  }

  @Test
  fun `coach savings confirmation updates goal reward and card in one commit`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, "Martin").isSuccess)
    val goalId = repository.addSavingsGoal(OWNER, "Emergency", "savings", 10_000L, 0L).getOrThrow()
    val messageId = repository.addCoachMessage(
      OWNER, false, "I can move money", CoachActionType.SAVINGS_DEPOSIT,
      "Emergency deposit", 2_500L, "Savings", sentAtMillis = 10_000L, messageId = "save1",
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
    assertEquals(2_500L, goal.currentAmountCents)
    assertEquals(25L, goal.highestMilestonePct)
    assertEquals(95L, repository.observeUserProfile(OWNER).first().value!!.sparkTokens)
    assertTrue(repository.observeCoachMessages(OWNER).first().entries.single().actionExecuted)

    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = true).isSuccess)
    assertEquals(0L, repository.observeSavingsGoals(OWNER).first().value.single().currentAmountCents)
    assertTrue(repository.reverseCoachAction(OWNER, confirmation, receipt, undo = false).isSuccess)
    assertEquals(2_500L, repository.observeSavingsGoals(OWNER).first().value.single().currentAmountCents)
  }

  @Test
  fun `reset clears financial records but preserves budgets profile and account shells`() = runTest {
    assertTrue(repository.ensureUserProfile(OWNER, "Martin").isSuccess)
    seedCashAccount("acct", 20_000L)
    repository.addBudgetCategory(OWNER, "Food", "groceries", "sage", 30_000L)
    repository.addSavingsGoal(OWNER, "Emergency", "savings", 100_000L, 20_000L)
    repository.addTransaction(OWNER, "Groceries", 2_500L, "food", "Food", MoodTag.ESSENTIAL, null, accountId = "acct")

    assertTrue(repository.resetAllFinancialNumbers(OWNER, 123_000L, newBaselineBudgetCents = 250_000L).isSuccess)

    assertTrue(repository.observeTransactions(OWNER).first().value.isEmpty())
    assertEquals(1, repository.observeBudgets(OWNER).first().value.size)
    assertEquals(0L, repository.observeSavingsGoals(OWNER).first().value.single().currentAmountCents)
    assertEquals(0L, cashAccount("acct").balanceCents)
    assertEquals(123_000L, cashAccount("acct").lastReconciledAtMillis)
    val profile = repository.observeUserProfile(OWNER).first().value!!
    assertEquals(250_000L, profile.monthlyIncomeCents)
    assertEquals(123_000L, profile.freshStartMillis)
  }

  private suspend fun seedCashAccount(id: String, balanceCents: Long) {
    val now = Timestamp(Date(1_000L))
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.CASH_ACCOUNTS,
      id,
      LocalFinanceSerialization.encodeCashAccount(CashAccount(
        id = id, userId = OWNER, name = "Chequing", accountType = CashAccountType.CHEQUING.name,
        balanceCents = balanceCents, createdAt = now, updatedAt = now,
      )),
    )))
  }

  private suspend fun seedRecurringRule(id: String) {
    val now = Timestamp(Date(1_000L))
    store.upsert(OWNER, listOf(LocalDocumentWrite(
      LocalFinanceCollections.RECURRING_RULES,
      id,
      LocalFinanceSerialization.encodeRecurringRule(RecurringRule(
        id = id, userId = OWNER, title = "Paycheque", amountCents = testCents(1000.0),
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
