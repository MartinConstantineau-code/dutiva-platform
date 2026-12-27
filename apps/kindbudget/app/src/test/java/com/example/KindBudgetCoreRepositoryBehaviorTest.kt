package com.example

import com.example.data.CashAccount
import com.example.data.CoachActionType
import com.example.data.CoachConfirmation
import com.example.data.CoachTarget
import com.example.data.ImpulseStatus
import com.example.data.KindBudgetCoreRepository
import com.example.data.MoodTag
import com.example.data.RecurringRule
import com.example.data.TransactionEntryType
import com.example.finance.BudgetMoney
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Shared user-visible behavior expected from every core repository backend. Backend-specific
 * subclasses supply a signed-in/isolated owner; these tests avoid backend metadata and compare
 * domain outcomes only.
 */
abstract class KindBudgetCoreRepositoryBehaviorTest {
  protected data class RepositorySubject(
    val repository: KindBudgetCoreRepository,
    val ownerId: String,
  )

  protected abstract suspend fun newSubject(): RepositorySubject

  protected abstract suspend fun seedCashAccount(ownerId: String, accountId: String, balanceCents: Long)
  protected abstract suspend fun reconcileCashAccount(ownerId: String, accountId: String, balanceCents: Long, cutoffMillis: Long)
  protected abstract suspend fun cashAccount(ownerId: String, accountId: String): CashAccount?
  protected abstract suspend fun seedRecurringRule(ownerId: String, ruleId: String, accountId: String)
  protected abstract suspend fun recurringRule(ownerId: String, ruleId: String): RecurringRule?

  protected fun behaviorTest(block: suspend () -> Unit): Unit = runBlocking { block() }

  protected fun <T> Result<T>.requireSuccess(): T {
    assertTrue(exceptionOrNull()?.stackTraceToString() ?: "operation failed", isSuccess)
    return getOrThrow()
  }

  @Test
  fun `profile creation and exact preference update survive observation`() = behaviorTest {
    val (repository, ownerId) = newSubject()

    repository.ensureUserProfile(ownerId, " Shared Tester ").requireSuccess()
    repository.updatePreferences(
      ownerId,
      monthlyIncomeCents = testCents(4321.55),
      onboardingCompleted = true,
    ).requireSuccess()

    val snapshot = withTimeout(10_000) {
      repository.observeUserProfile(ownerId).first { it.value != null }
    }
    val profile = snapshot.value
    assertNotNull(profile)
    assertEquals("Shared Tester", profile!!.displayName)
    assertEquals(432_155L, profile.monthlyIncomeCents)
    assertTrue(profile.onboardingCompleted)
  }

  @Test
  fun `budget transfer preserves exact cents and failed transfer is atomic`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    val foodId = repository.addBudgetCategory(ownerId, "Food", "groceries", "sage", 10_000L).requireSuccess()
    val funId = repository.addBudgetCategory(ownerId, "Fun", "sparkles", "honey", 5_000L).requireSuccess()

    val initial = withTimeout(10_000) {
      repository.observeBudgets(ownerId).first { snapshot ->
        snapshot.value.count { it.id == foodId || it.id == funId } == 2
      }
    }.value
    val food = initial.single { it.id == foodId }
    val funBudget = initial.single { it.id == funId }

    repository.transferBudgetBetweenBuckets(ownerId, food, funBudget, 2_537L).requireSuccess()
    val afterSuccess = withTimeout(10_000) {
      repository.observeBudgets(ownerId).first { snapshot ->
        snapshot.value.single { it.id == foodId }.monthlyLimitCents == 7463L &&
          snapshot.value.single { it.id == funId }.monthlyLimitCents == 7537L
      }
    }.value
    val updatedFood = afterSuccess.single { it.id == foodId }
    val updatedFun = afterSuccess.single { it.id == funId }

    assertTrue(repository.transferBudgetBetweenBuckets(ownerId, updatedFood, updatedFun, 7_464L).isFailure)
    val afterFailure = withTimeout(10_000) {
      repository.observeBudgets(ownerId).first { it.value.isNotEmpty() }
    }.value
    assertEquals(7463L, afterFailure.single { it.id == foodId }.monthlyLimitCents)
    assertEquals(7537L, afterFailure.single { it.id == funId }.monthlyLimitCents)
  }

  @Test
  fun `transaction lifecycle rejects fractional cents and preserves exact amounts`() = behaviorTest {
    val (repository, ownerId) = newSubject()

    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Groceries",
      amountCents = testCents(4321.55),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
    ).requireSuccess()

    val added = withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.any { it.id == transactionId } }
    }.value.single { it.id == transactionId }
    assertEquals(432_155L, added.amountCents)

    repository.updateTransaction(
      userId = ownerId,
      transactionId = transactionId,
      title = "Groceries corrected",
      amountCents = testCents(10.57),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = "corrected",
    ).requireSuccess()
    val updated = withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == transactionId }?.amountCents == 1057L
      }
    }.value.single { it.id == transactionId }
    assertEquals("Groceries corrected", updated.title)

    repository.deleteTransaction(ownerId, transactionId).requireSuccess()
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.none { it.id == transactionId } }
    }
  }

  @Test
  fun `savings contribution and reversal preserve exact cents`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    val goalId = repository.addSavingsGoal(ownerId, "Emergency", "savings", 10_000L, 1_025L).requireSuccess()
    val initial = withTimeout(10_000) {
      repository.observeSavingsGoals(ownerId).first { snapshot -> snapshot.value.any { it.id == goalId } }
    }.value.single { it.id == goalId }

    repository.contributeToSavingsGoal(ownerId, initial, 57L).requireSuccess()
    val afterDeposit = withTimeout(10_000) {
      repository.observeSavingsGoals(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == goalId }?.currentAmountCents == 1082L
      }
    }.value.single { it.id == goalId }
    assertEquals(1_082L, afterDeposit.currentAmountCents)

    repository.revertSavingsContribution(ownerId, goalId, 57L).requireSuccess()
    val afterRevert = withTimeout(10_000) {
      repository.observeSavingsGoals(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == goalId }?.currentAmountCents == 1025L
      }
    }.value.single { it.id == goalId }
    assertEquals(1_025L, afterRevert.currentAmountCents)
  }

  @Test
  fun `debt payment writes linked transaction and reversal restores both records`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    val debtId = repository.addDebt(
      userId = ownerId,
      name = "Card",
      originalBalanceCents = testCents(100.0),
      currentBalanceCents = testCents(100.0),
      aprBasisPoints = testBasisPoints(19.99),
      minimumPaymentCents = testCents(10.0),
      dueDayOfMonth = 15,
    ).requireSuccess()
    val debt = withTimeout(10_000) {
      repository.observeDebts(ownerId).first { snapshot -> snapshot.value.any { it.id == debtId } }
    }.value.single { it.id == debtId }

    val outcome = repository.logDebtPayment(
      userId = ownerId,
      debt = debt,
      paymentAmountCents = 2_537L,
      balanceReductionAmountCents = 2_537L,
    ).requireSuccess()
    assertNotNull(outcome.createdTransactionId)
    assertEquals(2_537L, outcome.balanceReductionAmountCents)

    val updatedDebt = withTimeout(10_000) {
      repository.observeDebts(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == debtId }?.let { it.currentBalanceCents } == 7463L
      }
    }.value.single { it.id == debtId }
    assertEquals(7_463L, updatedDebt.currentBalanceCents)
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot ->
        snapshot.value.any { it.id == outcome.createdTransactionId && it.linkedDebtId == debtId && it.amountCents == 2537L }
      }
    }

    repository.revertDebtPayment(
      userId = ownerId,
      debtId = debtId,
      amountToAddBackCents = outcome.balanceReductionAmountCents,
      linkedTransactionId = outcome.createdTransactionId,
      previousLastPaidMonthKey = outcome.previousLastPaidMonthKey,
    ).requireSuccess()
    withTimeout(10_000) {
      repository.observeDebts(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == debtId }?.let { it.currentBalanceCents } == 10_000L
      }
    }
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot ->
        snapshot.value.none { it.id == outcome.createdTransactionId }
      }
    }
  }

  @Test
  fun `handling a bill logs at most one expense for the current month`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    val reminderId = repository.addSubscriptionReminder(
      userId = ownerId,
      name = "Internet",
      amountCents = testCents(65.49),
      dueDayOfMonth = 20,
      isFreeTrial = false,
      trialEndMillis = 0L,
    ).requireSuccess()
    val reminder = withTimeout(10_000) {
      repository.observeReminders(ownerId).first { snapshot -> snapshot.value.any { it.id == reminderId } }
    }.value.single { it.id == reminderId }

    val first = repository.handleBill(ownerId, reminder, logExpense = true, categoryId = "bills", categoryName = "Bills").requireSuccess()
    assertTrue(first.changed)
    assertNotNull(first.expense)

    val second = repository.handleBill(ownerId, reminder, logExpense = true, categoryId = "bills", categoryName = "Bills").requireSuccess()
    assertFalse(second.changed)
    val transactions = withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.isNotEmpty() }
    }.value.filter { it.title == "Internet" }
    assertEquals(1, transactions.size)
    assertEquals(6_549L, transactions.single().amountCents)
  }


  @Test
  fun `transaction add update and delete preserve exact cash account balance`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    seedCashAccount(ownerId, "acct", 20_000L)

    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Groceries",
      amountCents = testCents(25.25),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      occurredAtMillis = 1_700_000_000_000L,
      accountId = "acct",
    ).requireSuccess()
    assertEquals(17_475L, cashAccount(ownerId, "acct")!!.balanceCents)

    repository.updateTransaction(
      userId = ownerId,
      transactionId = transactionId,
      title = "Groceries",
      amountCents = testCents(30.25),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
    ).requireSuccess()
    assertEquals(16_975L, cashAccount(ownerId, "acct")!!.balanceCents)

    repository.deleteTransaction(ownerId, transactionId).requireSuccess()
    assertEquals(20_000L, cashAccount(ownerId, "acct")!!.balanceCents)
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.none { it.id == transactionId } }
    }
  }

  @Test
  fun `editing or deleting a pre-reconciliation entry preserves the reconciled balance`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    seedCashAccount(ownerId, "acct", 10_000L)

    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Old groceries",
      amountCents = testCents(20.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      occurredAtMillis = 1_000L,
      accountId = "acct",
    ).requireSuccess()
    assertEquals(8_000L, cashAccount(ownerId, "acct")!!.balanceCents)

    reconcileCashAccount(ownerId, "acct", balanceCents = testCents(100.0), cutoffMillis = 2_000L)

    repository.updateTransaction(
      userId = ownerId,
      transactionId = transactionId,
      title = "Old groceries",
      amountCents = testCents(10.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      occurredAtMillis = 1_000L,
    ).requireSuccess()
    assertEquals(10_000L, cashAccount(ownerId, "acct")!!.balanceCents)

    repository.deleteTransaction(ownerId, transactionId).requireSuccess()
    assertEquals(10_000L, cashAccount(ownerId, "acct")!!.balanceCents)
  }

  @Test
  fun `backdating a new entry before reconciliation does not change the reconciled balance`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    seedCashAccount(ownerId, "acct", 10_000L)
    reconcileCashAccount(ownerId, "acct", balanceCents = testCents(100.0), cutoffMillis = 2_000L)

    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Backdated groceries",
      amountCents = testCents(20.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      occurredAtMillis = 1_000L,
      accountId = "acct",
    ).requireSuccess()
    assertEquals(10_000L, cashAccount(ownerId, "acct")!!.balanceCents)

    repository.updateTransaction(
      userId = ownerId,
      transactionId = transactionId,
      title = "Backdated groceries",
      amountCents = testCents(10.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      occurredAtMillis = 1_000L,
    ).requireSuccess()
    assertEquals(10_000L, cashAccount(ownerId, "acct")!!.balanceCents)

    repository.deleteTransaction(ownerId, transactionId).requireSuccess()
    assertEquals(10_000L, cashAccount(ownerId, "acct")!!.balanceCents)
  }

  @Test
  fun `recurring transaction marks exact schedule once and repeat period fails atomically`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    seedCashAccount(ownerId, "acct", 50_000L)
    seedRecurringRule(ownerId, "rule", "acct")

    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Paycheque",
      amountCents = testCents(1000.0),
      categoryId = "income",
      categoryName = "Income",
      moodTag = MoodTag.PLANNED,
      note = null,
      occurredAtMillis = 1_700_000_000_000L,
      entryType = TransactionEntryType.INCOME,
      accountId = "acct",
      recurringRuleId = "rule",
      recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L,
      recurringExpectedDueAtMillis = 1_700_000_000_000L,
    ).requireSuccess()

    assertEquals(150_000L, cashAccount(ownerId, "acct")!!.balanceCents)
    val updatedRule = recurringRule(ownerId, "rule")!!
    assertEquals("2026-12-15", updatedRule.lastLoggedPeriodKey)
    assertEquals(1_800_000_000_000L, updatedRule.nextDueAtMillis)

    val repeat = repository.addTransaction(
      userId = ownerId,
      title = "Paycheque",
      amountCents = testCents(1000.0),
      categoryId = "income",
      categoryName = "Income",
      moodTag = MoodTag.PLANNED,
      note = null,
      occurredAtMillis = 1_700_000_100_000L,
      entryType = TransactionEntryType.INCOME,
      accountId = "acct",
      recurringRuleId = "rule",
      recurringPeriodKey = "2026-12-15",
      recurringNextDueAtMillis = 1_800_000_000_000L,
      recurringExpectedDueAtMillis = 1_800_000_000_000L,
    )
    assertTrue(repeat.isFailure)
    assertEquals(150_000L, cashAccount(ownerId, "acct")!!.balanceCents)
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot ->
        snapshot.value.count { it.id == transactionId } == 1
      }
    }
    val unchangedRule = recurringRule(ownerId, "rule")!!
    assertEquals("2026-12-15", unchangedRule.lastLoggedPeriodKey)
    assertEquals(1_800_000_000_000L, unchangedRule.nextDueAtMillis)
  }

  @Test
  fun `coach spend confirmation consumes card once and undo restores exact ledger state`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    repository.ensureUserProfile(ownerId, "Martin").requireSuccess()
    val budgetId = repository.addBudgetCategory(ownerId, "Food", "groceries", "sage", 30_000L).requireSuccess()
    val messageId = repository.addCoachMessage(
      userId = ownerId,
      isUser = false,
      text = "I can log lunch",
      actionType = CoachActionType.LOG_SPEND,
      actionTitle = "Lunch",
      actionAmountCents = testCents(14.50),
      actionCategory = "Food",
      sentAtMillis = 10_000L,
      messageId = "msg1",
    ).requireSuccess()
    val confirmation = CoachConfirmation(
      messageId = messageId,
      type = CoachActionType.LOG_SPEND,
      title = "Lunch",
      amountCents = 1450L,
      proposedCategory = "Food",
      target = CoachTarget(budgetId, "Food"),
    )

    val receipt = repository.confirmCoachAction(ownerId, confirmation).requireSuccess()
    assertTrue(repository.confirmCoachAction(ownerId, confirmation).isFailure)
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot ->
        snapshot.value.any { it.id == receipt.id && it.amountCents == 1450L }
      }
    }
    withTimeout(10_000) {
      repository.observeCoachMessages(ownerId).first { snapshot -> snapshot.entries.singleOrNull()?.actionExecuted == true }
    }
    withTimeout(10_000) {
      repository.observeUserProfile(ownerId).first { snapshot -> snapshot.value?.sparkTokens == 40L }
    }

    repository.reverseCoachAction(ownerId, confirmation, receipt, undo = true).requireSuccess()
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.none { it.id == receipt.id } }
    }
    repository.reverseCoachAction(ownerId, confirmation, receipt, undo = false).requireSuccess()
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.any { it.id == receipt.id } }
    }
  }


  @Test
  fun `impulse pause lifecycle preserves exact price extension terminal status and delete`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    val start = 1_800_000_000_000L
    val unlock = start + 24L * 3_600_000L

    val impulseId = repository.createImpulsePause(
      userId = ownerId,
      itemName = "Noise-cancelling headphones",
      estimatedPriceCents = testCents(129.99),
      categoryName = "Tech",
      reasonOne = "Want",
      reasonTwo = "Noise",
      reasonThree = "Focus",
      coolingHours = 24,
      startedAtMillis = start,
      unlockAtMillis = unlock,
    ).requireSuccess()

    val cooling = withTimeout(10_000) {
      repository.observeImpulseItems(ownerId).first { snapshot -> snapshot.value.any { it.id == impulseId } }
    }.value.single { it.id == impulseId }
    assertEquals(12_999L, cooling.estimatedPriceCents)
    assertEquals(ImpulseStatus.COOLING, cooling.parsedStatus())
    assertEquals(unlock, cooling.unlockAtMillis)

    repository.extendImpulseCooling(ownerId, cooling, 12).requireSuccess()
    val extended = withTimeout(10_000) {
      repository.observeImpulseItems(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == impulseId }?.coolingHours == 36L
      }
    }.value.single { it.id == impulseId }
    assertEquals(unlock + 12L * 3_600_000L, extended.unlockAtMillis)

    repository.resolveImpulseItem(ownerId, impulseId, ImpulseStatus.RESISTED).requireSuccess()
    withTimeout(10_000) {
      repository.observeImpulseItems(ownerId).first { snapshot ->
        snapshot.value.singleOrNull { it.id == impulseId }?.parsedStatus() == ImpulseStatus.RESISTED
      }
    }

    repository.deleteImpulseItem(ownerId, impulseId).requireSuccess()
    withTimeout(10_000) {
      repository.observeImpulseItems(ownerId).first { snapshot -> snapshot.value.none { it.id == impulseId } }
    }
  }

  @Test
  fun `clearing coach history removes messages without touching ledger records`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    repository.addCoachMessage(ownerId, isUser = true, text = "First", sentAtMillis = 1_000L).requireSuccess()
    repository.addCoachMessage(ownerId, isUser = false, text = "Second", sentAtMillis = 2_000L).requireSuccess()
    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Groceries",
      amountCents = testCents(20.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
    ).requireSuccess()
    withTimeout(10_000) {
      repository.observeCoachMessages(ownerId).first { snapshot -> snapshot.entries.size == 2 }
    }

    repository.clearCoachMessages(ownerId).requireSuccess()

    withTimeout(10_000) {
      repository.observeCoachMessages(ownerId).first { snapshot -> snapshot.entries.isEmpty() }
    }
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.any { it.id == transactionId } }
    }
  }

  @Test
  fun `reset clears financial records but preserves budgets profile and account shells`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    repository.ensureUserProfile(ownerId, "Martin").requireSuccess()
    seedCashAccount(ownerId, "acct", 20_000L)
    seedRecurringRule(ownerId, "rule", "acct")
    repository.addBudgetCategory(ownerId, "Food", "groceries", "sage", 30_000L).requireSuccess()
    repository.addSavingsGoal(ownerId, "Emergency", "savings", 100_000L, 20_000L).requireSuccess()
    val transactionId = repository.addTransaction(
      userId = ownerId,
      title = "Groceries",
      amountCents = testCents(25.0),
      categoryId = "food",
      categoryName = "Food",
      moodTag = MoodTag.ESSENTIAL,
      note = null,
      accountId = "acct",
    ).requireSuccess()
    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.any { it.id == transactionId } }
    }

    repository.resetAllFinancialNumbers(ownerId, 123_000L, newBaselineBudgetCents = 250_000L).requireSuccess()

    withTimeout(10_000) {
      repository.observeTransactions(ownerId).first { snapshot -> snapshot.value.none { it.id == transactionId } }
    }
    withTimeout(10_000) {
      repository.observeBudgets(ownerId).first { snapshot -> snapshot.value.isNotEmpty() }
    }
    withTimeout(10_000) {
      repository.observeSavingsGoals(ownerId).first { snapshot ->
        snapshot.value.singleOrNull()?.currentAmountCents == 0L
      }
    }
    val account = cashAccount(ownerId, "acct")!!
    assertEquals(0L, account.balanceCents)
    assertEquals(123_000L, account.lastReconciledAtMillis)
    assertTrue(recurringRule(ownerId, "rule") == null)
    withTimeout(10_000) {
      repository.observeUserProfile(ownerId).first { snapshot ->
        snapshot.value?.monthlyIncomeCents == 250_000L && snapshot.value.freshStartMillis == 123_000L
      }
    }
  }

}
