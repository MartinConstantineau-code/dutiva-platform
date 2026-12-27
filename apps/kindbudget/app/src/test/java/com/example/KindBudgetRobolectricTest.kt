package com.example

import android.Manifest
import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import com.example.ai.SmartDropAiSorter
import com.example.ai.SmartDropBatchRecord
import com.example.ai.SmartDropDeltaRecord
import com.example.ai.SmartDropHistoryStore
import com.example.data.AppearancePreferencesStore
import com.example.data.BudgetCategory
import com.example.data.CalmPalette
import com.example.data.CsvExportUtils
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.ThemeMode
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.notifications.GentleReminderManager
import com.example.ui.KindBudgetUiState
import com.example.ui.components.evaluateBudgetLimitCue
import com.example.widget.SafeToSpendWidgetStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class KindBudgetRobolectricTest {

    private lateinit var context: Context
    private lateinit var application: Application

    @Before
    fun setUp() {
        application = ApplicationProvider.getApplicationContext()
        context = application
    }

    // ---- SmartDropAiSorter.parsePlan & parseIsoDateToMillis (uses Android org.json) ----

    @Test
    fun smartDropAiSorter_parsePlanExtractsTaxTagsDeduplicatesAndMatchesExistingEntities() {
        val now = System.currentTimeMillis()
        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(now))

        val existingState = KindBudgetUiState.Ready(
            profile = UserProfile(monthlyIncomeCents = testCents(3000.0), taxAwareEnabled = true),
            budgets = listOf(
                BudgetCategory(id = "b1", name = "Groceries", monthlyLimitCents = testCents(450.0)),
                BudgetCategory(id = "b2", name = "Work Tools", monthlyLimitCents = testCents(150.0))
            ),
            transactions = listOf(
                SpendTransaction(
                    id = "existing_tx",
                    title = "Trader Joe's Market",
                    amountCents = testCents(42.50),
                    categoryId = "b1",
                    categoryName = "Groceries",
                    occurredAtMillis = now
                )
            ),
            savingsGoals = listOf(
                SavingsGoal(id = "goal_1", name = "Emergency Cushion", targetAmountCents = testCents(2000.0), currentAmountCents = testCents(500.0))
            ),
            debts = listOf(
                DebtItem(id = "debt_1", name = "Chase Freedom", currentBalanceCents = testCents(1500.0), aprBasisPoints = testBasisPoints(21.0))
            ),
            impulseItems = emptyList(),
            reminders = listOf(
                SubscriptionReminder(id = "rem_1", name = "Spotify", amountCents = testCents(11.99), dueDayOfMonth = 10)
            ),
            debtStrategy = DebtStrategy.SNOWBALL
        )

        val json = """
            {
              "warmSummary": "Sorted 4 items calmly across your budget.",
              "expenses": [
                {
                  "title": "Trader Joe's Market",
                  "amount": 42.50,
                  "categoryName": "groceries",
                  "moodTag": "ESSENTIAL",
                  "occurredDateIso": "$todayIso",
                  "entryType": "EXPENSE"
                },
                {
                  "title": "Trader Joe's Market",
                  "amount": 42.50,
                  "categoryName": "groceries",
                  "moodTag": "ESSENTIAL",
                  "occurredDateIso": "$todayIso",
                  "entryType": "EXPENSE"
                },
                {
                  "title": "Notion Pro",
                  "amount": 16.00,
                  "categoryName": "work tools",
                  "moodTag": "PLANNED",
                  "occurredDateIso": "$todayIso",
                  "entryType": "EXPENSE",
                  "isTaxDeductible": true,
                  "taxCategory": "Software & Tools",
                  "isPreTaxIncome": true
                },
                {
                  "title": "Client Invoice #42",
                  "amount": 850.00,
                  "categoryName": "Income",
                  "moodTag": "PLANNED",
                  "entryType": "INCOME",
                  "isPreTaxIncome": true,
                  "isTaxDeductible": true
                },
                {
                  "title": "Bad Zero Entry",
                  "amount": 0.0,
                  "categoryName": "General",
                  "moodTag": "PLANNED"
                }
              ],
              "bills": [
                { "name": "Spotify", "amount": 11.99, "dueDayOfMonth": 10, "isFreeTrial": false },
                { "name": "Cloud Backup Trial", "amount": 9.99, "dueDayOfMonth": 99, "isFreeTrial": true, "trialDaysFromNow": 7 }
              ],
              "savings": [
                { "jarName": "emergency cushion", "amount": 150.0, "isNewJar": false },
                { "jarName": "Japan Trip", "amount": 200.0, "isNewJar": true }
              ],
              "debts": [
                { "name": "Chase Freedom", "amount": 100.0, "isPaymentOnExisting": true, "aprPercent": 21.0 },
                { "name": "New Store Card", "amount": 450.0, "isPaymentOnExisting": false, "aprPercent": 150.0, "dueDayOfMonth": 0 }
              ],
              "suggestedBuckets": [
                { "name": "Groceries", "iconKey": "groceries", "monthlyLimit": 400.0 },
                { "name": "Pets", "iconKey": "heart", "monthlyLimit": 90.0 }
              ],
              "incomeUpdate": {
                "sourceLabel": "Biweekly Payroll",
                "monthlyAmount": 4200.0
              }
            }
        """.trimIndent()

        val sorter = SmartDropAiSorter()
        val plan = sorter.parsePlan(json, "Statement PDF", existingState)

        assertEquals("Statement PDF", plan.sourceSummary)
        assertEquals("Sorted 4 items calmly across your budget.", plan.warmSummary)

        // 3 valid expenses: duplicate payload row dropped, zero-amount row dropped
        assertEquals(3, plan.expenses.size)

        // First matches existing Trader Joe's transaction -> flagged duplicate & unselected
        val tj = plan.expenses[0]
        assertEquals("Groceries", tj.categoryName) // canonical casing from existing bucket
        assertTrue(tj.isLikelyDuplicate)
        assertFalse(tj.selected)

        // Second is tax-deductible expense -> isPreTaxIncome stripped because it's an EXPENSE
        val notion = plan.expenses[1]
        assertEquals("Work Tools", notion.categoryName)
        assertTrue(notion.isTaxDeductible)
        assertEquals("Software & Tools", notion.taxCategory)
        assertFalse(notion.isPreTaxIncome)
        assertTrue(notion.selected)

        // Third is pre-tax income -> isTaxDeductible stripped because it's INCOME
        val invoice = plan.expenses[2]
        assertEquals(TransactionEntryType.INCOME, invoice.entryType)
        assertTrue(invoice.isPreTaxIncome)
        assertFalse(invoice.isTaxDeductible)
        assertNull(invoice.taxCategory)

        // Bills: Spotify flagged duplicate & unselected; trial dueDay clamped to 31
        assertEquals(2, plan.bills.size)
        assertTrue(plan.bills[0].isLikelyDuplicate)
        assertFalse(plan.bills[0].selected)
        assertEquals(31L, plan.bills[1].dueDayOfMonth)
        assertTrue(plan.bills[1].isFreeTrial)
        assertEquals(7, plan.bills[1].trialDaysFromNow)

        // Savings: first matched existing goal_1; second requires an explicit goal target
        assertEquals(2, plan.savings.size)
        assertEquals("goal_1", plan.savings[0].matchedGoalId)
        assertFalse(plan.savings[0].isNewJar)
        assertNull(plan.savings[1].matchedGoalId)
        assertTrue(plan.savings[1].isNewJar)
        assertNull(plan.savings[1].targetAmountCents)
        assertTrue(plan.savings.none { it.selected })
        assertTrue(plan.debts.none { it.selected })
        assertFalse(invoice.selected)

        // Debts: first matched existing debt_1 as payment; second clamped APR to 100 and dueDay to 1
        assertEquals(2, plan.debts.size)
        assertTrue(plan.debts[0].isPaymentOnExisting)
        assertEquals("debt_1", plan.debts[0].matchedDebtId)
        assertFalse(plan.debts[1].isPaymentOnExisting)
        assertEquals(10_000L, plan.debts[1].aprBasisPoints)
        assertEquals(1L, plan.debts[1].dueDayOfMonth)

        // Suggested buckets: "Groceries" skipped because it already exists; "Pets" kept
        assertEquals(1, plan.suggestedBuckets.size)
        assertEquals("Pets", plan.suggestedBuckets.first().name)

        // Income update parsed
        assertNotNull(plan.incomeUpdate)
        assertEquals("Biweekly Payroll", plan.incomeUpdate?.sourceLabel)
        assertEquals(420_000L, plan.incomeUpdate!!.monthlyAmountCents)
    }

    @Test
    fun smartDropAiSorter_parseIsoDateToMillisHandlesValidAndOutOfRangeDates() {
        val sorter = SmartDropAiSorter()
        val yesterdayCal = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, -1) }
        val yesterdayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(yesterdayCal.time)

        val parsedMillis = sorter.parseIsoDateToMillis(yesterdayIso)
        val parsedCal = Calendar.getInstance().apply { timeInMillis = parsedMillis }
        assertEquals(yesterdayCal.get(Calendar.YEAR), parsedCal.get(Calendar.YEAR))
        assertEquals(yesterdayCal.get(Calendar.DAY_OF_YEAR), parsedCal.get(Calendar.DAY_OF_YEAR))
        assertEquals(12, parsedCal.get(Calendar.HOUR_OF_DAY))

        // Out-of-range decade-old or invalid dates fall back to ~now
        val now = System.currentTimeMillis()
        val ancientFallback = sorter.parseIsoDateToMillis("1999-01-01")
        assertTrue(kotlin.math.abs(ancientFallback - now) < 5_000L)

        val malformedFallback = sorter.parseIsoDateToMillis("not-a-date")
        assertTrue(kotlin.math.abs(malformedFallback - now) < 5_000L)
    }

    // ---- SmartDropHistoryStore (SharedPreferences persistence) ----

    @Test
    fun smartDropHistoryStore_persistsIsolatesUsersRemovesAndCapsAtTwelve() {
        val store = SmartDropHistoryStore(context)
        assertTrue(store.loadForUser("user_a").isEmpty())

        val richBatch = SmartDropBatchRecord(
            id = "batch_1",
            appliedAtMillis = 1_700_000_000_000L,
            sourceSummary = "Chase CSV",
            breakdownLine = "3 expenses • 1 savings jar",
            totalItems = 4,
            createdTransactionIds = listOf("tx1", "tx2", "tx3"),
            createdReminderIds = listOf("rem1"),
            createdBucketIds = listOf("b1"),
            createdSavingsGoalIds = listOf("sg1"),
            createdDebtIds = listOf("d1"),
            savingsDepositDeltas = listOf(SmartDropDeltaRecord("sg_existing", 7_500L)),
            debtPaymentDeltas = listOf(SmartDropDeltaRecord("d_existing", 12_000L)),
            previousMonthlyIncomeCents = 340_000L
        )

        store.recordBatch("user_a", richBatch)
        val loadedA = store.loadForUser("user_a")
        assertEquals(1, loadedA.size)
        assertEquals(richBatch, loadedA.first())

        // User B is completely isolated
        assertTrue(store.loadForUser("user_b").isEmpty())

        // Record 14 more batches -> history caps cleanly at 12 most recent
        for (i in 2..15) {
            store.recordBatch(
                "user_a",
                SmartDropBatchRecord(
                    id = "batch_$i",
                    appliedAtMillis = 1_700_000_000_000L + i * 1000L,
                    sourceSummary = "Drop $i",
                    breakdownLine = "1 expense",
                    totalItems = 1
                )
            )
        }
        val capped = store.loadForUser("user_a")
        assertEquals(12, capped.size)
        assertEquals("batch_15", capped.first().id)

        // Removing a batch removes only that batch
        val afterRemove = store.removeBatch("user_a", "batch_15")
        assertEquals(11, afterRemove.size)
        assertFalse(afterRemove.any { it.id == "batch_15" })
    }

    // ---- SafeToSpendWidgetStore ----

    @Test
    fun safeToSpendWidgetStore_hidesUnsignedAndExpiredEstimates() {
        SafeToSpendWidgetStore.clear(context)
        assertEquals("—", SafeToSpendWidgetStore.read(context).safeToSpendFormatted)
        val now = System.currentTimeMillis()
        assertTrue(SafeToSpendWidgetStore.isFresh("a", "a", now, now))
        assertFalse(SafeToSpendWidgetStore.isFresh("a", "b", now, now))
        assertFalse(SafeToSpendWidgetStore.isFresh("a", null, now, now))
        assertFalse(SafeToSpendWidgetStore.isFresh("a", "a", now - 3_600_000L, now))
        assertFalse(SafeToSpendWidgetStore.isFresh("a", "a", now + 1L, now))
        SafeToSpendWidgetStore.update(context, "signed-out-test", 4_250L, 20_000L, 10)
        assertEquals("—", SafeToSpendWidgetStore.read(context).safeToSpendFormatted)
    }

    @Test
    fun csvExport_neutralizesSpreadsheetFormulasInTextFields() {
        val csv = CsvExportUtils.buildExpensesAndSavingsCsv(
            listOf(SpendTransaction(title = "=2+2", amountCents = testCents(12.5), categoryName = "  +1", note = "@SUM(A1)")),
            emptyList(), "-test"
        )
        assertTrue(csv.contains("KindBudget Export,'-test"))
        assertTrue(csv.contains("'=2+2"))
        assertTrue(csv.contains("'  +1"))
        assertTrue(csv.contains("'@SUM(A1)"))
        assertTrue(csv.contains(",12.50,"))
    }

    // ---- CsvExportUtils ----

    @Test
    fun csvExportUtils_buildsEscapedTaxReadyCsvWritesToUriAndLaunchesShareIntent() {
        val txs = listOf(
            SpendTransaction(
                id = "t1",
                title = "Joe's \"Best\" Coffee, LLC",
                amountCents = testCents(18.50),
                categoryName = "Work Tools",
                moodTag = MoodTag.PLANNED.name,
                entryType = TransactionEntryType.EXPENSE.name,
                isTaxDeductible = true,
                taxCategory = "Home Office",
                note = "Line 1\nLine 2",
                occurredAtMillis = 1_700_000_000_000L
            ),
            SpendTransaction(
                id = "t2",
                title = "Freelance Retainer",
                amountCents = testCents(1000.0),
                categoryName = "Income",
                entryType = TransactionEntryType.INCOME.name,
                isPreTaxIncome = true,
                occurredAtMillis = 1_700_000_100_000L
            )
        )
        val goals = listOf(
            SavingsGoal(id = "s1", name = "Emergency, Fund", currentAmountCents = testCents(250.0), targetAmountCents = testCents(1000.0))
        )

        val csv = CsvExportUtils.buildExpensesAndSavingsCsv(
            transactions = txs,
            savingsGoals = goals,
            periodLabel = "May 2026",
            taxSetAsideBasisPoints = testBasisPoints(25.0)
        )

        // RFC-4180 escaping checks
        assertTrue(csv.contains("\"Joe's \"\"Best\"\" Coffee, LLC\""))
        assertTrue(csv.contains("\"Line 1\nLine 2\""))
        // Tax summary & category breakdown checks
        assertTrue(csv.contains("Tax Summary,Total Expenses Flagged for Tax Review,18.50"))
        assertTrue(csv.contains("Tax Summary,Total Untaxed Income Logged,1000.00"))
        assertTrue(csv.contains("Tax Summary,Planning Tax Reserve (25%),250.00"))
        assertTrue(csv.contains("Tax Review Category,Home Office,18.50"))
        // Savings jar section checks
        assertTrue(csv.contains("Savings Jar,\"Emergency, Fund\",250.00,1000.00,25%"))

        // Filename sanitization
        assertEquals("kindbudget_may_2026_taxes.csv", CsvExportUtils.suggestedFileName("May 2026 / Taxes!"))
        assertEquals("kindbudget_export.csv", CsvExportUtils.suggestedFileName("   "))

        // writeCsvToUri writes cleanly to a file URI
        val tempFile = File(context.cacheDir, "test_export.csv")
        val uri = Uri.fromFile(tempFile)
        assertTrue(CsvExportUtils.writeCsvToUri(context, uri, csv))
        assertEquals(csv, tempFile.readText(Charsets.UTF_8))

        // shareCsvText fires an ACTION_CHOOSER wrapping ACTION_SEND with text/csv
        CsvExportUtils.shareCsvText(context, "KindBudget May 2026", csv)
        val started = Shadows.shadowOf(application).nextStartedActivity
        assertNotNull(started)
        assertEquals(Intent.ACTION_CHOOSER, started.action)
        @Suppress("DEPRECATION")
        val innerIntent = started.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
        assertNotNull(innerIntent)
        assertEquals(Intent.ACTION_SEND, innerIntent!!.action)
        assertEquals("text/csv", innerIntent.type)
        assertEquals("KindBudget May 2026", innerIntent.getStringExtra(Intent.EXTRA_SUBJECT))
    }

    // ---- GentleReminderManager (Notifications channel, dedup & sensory grouping) ----

    @Test
    fun gentleReminderManager_createsChannelDeduplicatesBudgetCuesAndGroupsSensoryOverload() {
        Shadows.shadowOf(application).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val shadowNm = Shadows.shadowOf(notificationManager)

        GentleReminderManager.ensureChannel(context)
        assertNotNull(notificationManager.getNotificationChannel(GentleReminderManager.CHANNEL_ID))

        val b1 = BudgetCategory(id = "b_groceries", name = "Groceries", monthlyLimitCents = testCents(400.0))
        val b2 = BudgetCategory(id = "b_dining", name = "Dining", monthlyLimitCents = testCents(200.0))
        val b3 = BudgetCategory(id = "b_fun", name = "Fun", monthlyLimitCents = testCents(100.0))
        val b4 = BudgetCategory(id = "b_transit", name = "Transit", monthlyLimitCents = testCents(100.0))

        val cue1 = evaluateBudgetLimitCue(b1, testCents(320.0))!! // 80% APPROACHING

        // Disabled flag posts nothing
        GentleReminderManager.notifyApproachingBudgetLimits(context, enabled = false, cues = listOf(cue1))
        assertEquals(0, shadowNm.allNotifications.size)

        // First call with 1 cue posts 1 notification
        GentleReminderManager.notifyApproachingBudgetLimits(context, enabled = true, cues = listOf(cue1))
        assertEquals(1, shadowNm.allNotifications.size)

        // Repeated call for the same bucket + tier in the same month is deduplicated (no nagging!)
        GentleReminderManager.notifyApproachingBudgetLimits(context, enabled = true, cues = listOf(cue1))
        assertEquals(1, shadowNm.allNotifications.size)

        // 3 new buckets crossing simultaneously get grouped into 1 calm summary notification (total 2)
        val batchCues = listOf(
            evaluateBudgetLimitCue(b2, testCents(195.0))!!, // NEAR_CAP
            evaluateBudgetLimitCue(b3, testCents(120.0))!!, // SHIFTED
            evaluateBudgetLimitCue(b4, testCents(80.0))!!   // APPROACHING
        )
        GentleReminderManager.notifyApproachingBudgetLimits(context, enabled = true, cues = batchCues)
        assertEquals(2, shadowNm.allNotifications.size)
    }

    @Test
    fun appearancePreferencesStore_persistsPerUserAndLastUsedPaletteAcrossRestarts() {
        val store = AppearancePreferencesStore(context)
        assertNull(store.loadForUser("user_alpha").calmPalette)

        store.saveForUser(
            userId = "user_alpha",
            calmPalette = CalmPalette.LAVENDER,
            themeMode = ThemeMode.DARK,
            lowStimMode = false,
            textScaleLevel = 1L
        )

        val alpha = store.loadForUser("user_alpha")
        assertEquals(CalmPalette.LAVENDER, alpha.calmPalette)
        assertEquals(ThemeMode.DARK, alpha.themeMode)
        assertEquals(false, alpha.lowStimMode)
        assertEquals(1L, alpha.textScaleLevel)

        // Different user stays isolated
        assertNull(store.loadForUser("user_beta").calmPalette)

        // Last-used cache reflects most recent choice for Auth/Loading screens
        val lastUsed = store.loadLastUsed()
        assertEquals(CalmPalette.LAVENDER, lastUsed.calmPalette)
        assertEquals(ThemeMode.DARK, lastUsed.themeMode)
    }
}
