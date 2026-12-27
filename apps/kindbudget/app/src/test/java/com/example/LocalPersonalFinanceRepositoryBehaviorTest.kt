package com.example

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.example.data.local.LocalForecastEventRepository
import com.example.data.local.LocalPaydayPlanRepository
import com.example.data.local.LocalRegisteredFinanceRepository
import org.junit.After
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class LocalPersonalFinanceRepositoryBehaviorTest : PersonalFinanceRepositoryBehaviorTest() {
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
    val ownerId = "local_" + "abcdef1234567890".repeat(2)
    return RepositorySubject(
      LocalPaydayPlanRepository(store, ownerId),
      LocalForecastEventRepository(store, ownerId),
      LocalRegisteredFinanceRepository(store, ownerId),
    )
  }
}
