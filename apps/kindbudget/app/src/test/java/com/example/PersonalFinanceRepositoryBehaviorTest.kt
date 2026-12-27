package com.example

import com.example.data.ForecastEventStore
import com.example.data.PaydayPlanStore
import com.example.data.RegisteredFinanceStore
import com.example.finance.CanadianAccountType
import com.example.finance.ForecastEvent
import com.example.finance.ForecastKind
import com.example.finance.PaydayAllocation
import com.example.finance.PaydayPlan
import com.example.finance.RegisteredEntryKind
import java.time.LocalDate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Shared compare-write and atomic registered-room behavior expected from every backend. */
abstract class PersonalFinanceRepositoryBehaviorTest {
  protected data class RepositorySubject(
    val payday: PaydayPlanStore,
    val forecast: ForecastEventStore,
    val registered: RegisteredFinanceStore,
  )

  protected abstract suspend fun newSubject(): RepositorySubject

  protected fun behaviorTest(block: suspend () -> Unit): Unit = runBlocking { block() }

  protected suspend fun assertFails(block: suspend () -> Unit) {
    var failed = false
    try {
      block()
    } catch (_: Exception) {
      failed = true
    }
    assertTrue("operation should have failed", failed)
  }

  @Test
  fun `payday plan compare writes rotate tokens reject stale writers and delete exactly`() = behaviorTest {
    val (payday, _, _) = newSubject()
    val start = LocalDate.of(2026, 12, 24)
    val initial = PaydayPlan(
      start = start,
      through = start.plusDays(13),
      cashCents = 200_055,
      allocations = mapOf(
        PaydayAllocation.BILLS to 80_025,
        PaydayAllocation.ESSENTIALS to 50_000,
        PaydayAllocation.TAX_RESERVE to 20_030,
      ),
    )

    payday.save(initial, null)
    val first = withTimeout(10_000) {
      payday.observe().first { it.saved != null }
    }.saved!!
    assertEquals(1L, first.revision)
    assertTrue(first.editToken.matches(Regex("[a-f0-9]{32}")))
    assertEquals(200_055L, first.plan.cashCents)
    assertEquals(80_025L, first.plan.amount(PaydayAllocation.BILLS))
    assertEquals(20_030L, first.plan.amount(PaydayAllocation.TAX_RESERVE))

    assertFails { payday.save(initial.copy(cashCents = 1), null) }
    assertFails { payday.save(initial.copy(cashCents = 1), "0".repeat(32)) }

    val updatedPlan = initial.copy(
      cashCents = 210_000,
      allocations = initial.allocations + (PaydayAllocation.BUFFER to 9_975),
    )
    payday.save(updatedPlan, first.editToken)
    val second = withTimeout(10_000) {
      payday.observe().first { it.saved?.revision == 2L }
    }.saved!!
    assertEquals(210_000L, second.plan.cashCents)
    assertEquals(9_975L, second.plan.amount(PaydayAllocation.BUFFER))
    assertTrue(second.editToken != first.editToken)

    assertFails { payday.delete(first.editToken) }
    payday.delete(second.editToken)
    withTimeout(10_000) {
      payday.observe().first { it.saved == null }
    }
  }

  @Test
  fun `forecast events compare write review state sort deterministically and delete exactly`() = behaviorTest {
    val (_, forecast, _) = newSubject()
    val date = LocalDate.of(2027, 1, 15)
    val later = ForecastEvent("event-later", "Rent", date.plusDays(2), ForecastKind.EXPENSE, 150_000)
    val earlier = ForecastEvent("event-earlier", "Paycheque", date, ForecastKind.INCOME, 250_000)

    forecast.save(later, null)
    forecast.save(earlier, null)
    val initial = withTimeout(10_000) {
      forecast.observe().first { it.records.size == 2 }
    }.records
    assertEquals(listOf("event-earlier", "event-later"), initial.map { it.event.id })
    val saved = initial.single { it.event.id == "event-later" }
    assertEquals(1L, saved.revision)
    assertEquals(150_000L, saved.event.amountCents)

    assertFails { forecast.save(later.copy(title = "Stale"), null) }
    assertFails { forecast.save(later.copy(title = "Stale"), "0".repeat(32)) }
    forecast.save(later.copy(title = "Rent reviewed", reviewed = true), saved.editToken)
    val updated = withTimeout(10_000) {
      forecast.observe().first { state ->
        state.records.singleOrNull { it.event.id == later.id }?.revision == 2L
      }
    }.records.single { it.event.id == later.id }
    assertEquals("Rent reviewed", updated.event.title)
    assertTrue(updated.event.reviewed)
    assertTrue(updated.editToken != saved.editToken)

    assertFails { forecast.delete(saved) }
    forecast.delete(updated)
    withTimeout(10_000) {
      forecast.observe().first { state -> state.records.none { it.event.id == later.id } }
    }
  }

  @Test
  fun `registered entries invalidate exact room snapshots atomically`() = behaviorTest {
    val (_, _, registered) = newSubject()
    val today = LocalDate.now()
    registered.addAccount("Wealthsimple TFSA", CanadianAccountType.TFSA)
    val account = withTimeout(10_000) {
      registered.observe().first { it.accounts.isNotEmpty() }
    }.accounts.single()

    registered.saveRoom(CanadianAccountType.TFSA, 500_000, today)
    withTimeout(10_000) {
      registered.observe().first { it.rooms.singleOrNull()?.amountCents == 500_000L }
    }

    registered.addEntry(account, RegisteredEntryKind.CONTRIBUTION, 25_025, today)
    val afterEntry = withTimeout(10_000) {
      registered.observe().first { it.entries.size == 1 && it.rooms.isEmpty() }
    }
    val entry = afterEntry.entries.single()
    assertEquals(25_025L, entry.amountCents)
    assertEquals(account.id, entry.accountId)

    registered.saveRoom(CanadianAccountType.TFSA, 474_975, today)
    withTimeout(10_000) {
      registered.observe().first { it.rooms.singleOrNull()?.amountCents == 474_975L }
    }
    registered.deleteEntry(entry)
    withTimeout(10_000) {
      registered.observe().first { it.entries.isEmpty() && it.rooms.isEmpty() }
    }

    registered.deleteAccount(account.id)
    withTimeout(10_000) {
      registered.observe().first { it.accounts.isEmpty() }
    }
  }
}
