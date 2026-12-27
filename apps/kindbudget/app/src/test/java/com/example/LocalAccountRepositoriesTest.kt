package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.CashAccountType
import com.example.data.RecurringCadence
import com.example.data.TransactionEntryType
import com.example.data.local.LocalCashAccountRepository
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalRecurringRuleRepository
import com.example.finance.BudgetMoney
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
class LocalAccountRepositoriesTest {
  private lateinit var database: LocalFinanceDatabase
  private lateinit var store: LocalFinanceStore
  private lateinit var accounts: LocalCashAccountRepository
  private lateinit var rules: LocalRecurringRuleRepository

  @Before
  fun setUp() {
    val context = ApplicationProvider.getApplicationContext<Context>()
    database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    store = LocalFinanceStore(database)
    accounts = LocalCashAccountRepository(store, OWNER)
    rules = LocalRecurringRuleRepository(store, OWNER)
  }

  @After
  fun tearDown() {
    database.close()
  }

  @Test
  fun `card payment updates both accounts atomically and reverse restores exact cents`() = runTest {
    val chequing = accounts.addAccount("Everyday", CashAccountType.CHEQUING, 1000.0)
    val card = accounts.addAccount("Visa", CashAccountType.CREDIT_CARD, 200.0, creditLimit = 3000.0)

    val paymentId = accounts.recordCreditCardPayment(chequing, card, 125.50, operationId = "reviewed-payment-1")

    var current = accounts.observeAccounts(OWNER).first().associateBy { it.id }
    assertEquals(87450L, BudgetMoney.signedCents(current.getValue(chequing).balance))
    assertEquals(7450L, BudgetMoney.signedCents(current.getValue(card).balance))
    val payment = store.transact(OWNER) { it.getDocument(LocalFinanceCollections.TRANSACTIONS, paymentId) }
    assertNotNull(payment)

    val repeatedId = accounts.recordCreditCardPayment(chequing, card, 125.50, operationId = "reviewed-payment-1")
    assertEquals(paymentId, repeatedId)
    current = accounts.observeAccounts(OWNER).first().associateBy { it.id }
    assertEquals(87450L, BudgetMoney.signedCents(current.getValue(chequing).balance))
    assertEquals(7450L, BudgetMoney.signedCents(current.getValue(card).balance))

    accounts.reverseCreditCardPayment(paymentId)

    current = accounts.observeAccounts(OWNER).first().associateBy { it.id }
    assertEquals(100000L, BudgetMoney.signedCents(current.getValue(chequing).balance))
    assertEquals(20000L, BudgetMoney.signedCents(current.getValue(card).balance))
    assertNull(store.transact(OWNER) { it.getDocument(LocalFinanceCollections.TRANSACTIONS, paymentId) })
  }

  @Test
  fun `recurring rules persist skip auto-log and delete locally`() = runTest {
    val accountId = accounts.addAccount("Bills", CashAccountType.CHEQUING, 500.0)
    val ruleId = rules.addRule(
      title = " Internet ",
      amount = 79.99,
      entryType = TransactionEntryType.EXPENSE,
      categoryId = "bills",
      categoryName = "Bills",
      accountId = accountId,
      cadence = RecurringCadence.MONTHLY,
      nextDueAtMillis = 1_777_777_777_000L,
      autoLogEnabled = true,
    )

    var rule = rules.getRulesOnce(OWNER).single()
    assertEquals(ruleId, rule.id)
    assertEquals("Internet", rule.title)
    assertTrue(rule.autoLogEnabled)
    assertEquals(accountId, rule.accountId)

    rules.skipNextOccurrence(ruleId, 1_888_888_888_000L)
    rules.setAutoLogEnabled(ruleId, false)
    rule = rules.getRulesOnce(OWNER).single()
    assertEquals(1_888_888_888_000L, rule.nextDueAtMillis)
    assertFalse(rule.autoLogEnabled)

    rules.deleteRule(ruleId)
    assertTrue(rules.getRulesOnce(OWNER).isEmpty())
    assertTrue(store.pendingMutations(OWNER).isNotEmpty())
  }

  companion object {
    private const val OWNER = "local_0123456789abcdef0123456789abcdef"
  }
}
