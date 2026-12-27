package com.example

import com.example.ai.AdhdPatternDetector
import com.example.ai.AdhdPatternKind
import com.example.ai.AdhdTaxRadarEngine
import com.example.ai.CoachChatTurn
import com.example.ai.KindBudgetAiService
import com.example.ai.RadarKind
import com.example.ai.SmartDropApplySummary
import com.example.ai.SmartDropBillDraft
import com.example.ai.SmartDropBucketDraft
import com.example.ai.SmartDropDebtDraft
import com.example.ai.SmartDropExpenseDraft
import com.example.ai.SmartDropIncomeDraft
import com.example.ai.SmartDropPlan
import com.example.ai.SmartDropSavingsDraft
import com.example.coach.ScreenGlanceSnapshot
import com.example.coach.ScreenGlanceStateHolder
import com.example.data.BudgetCategory
import com.example.data.CoachActionType
import com.example.data.DebtItem
import com.example.data.DebtStrategy
import com.example.data.ImpulseItem
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.TransactionEntryType
import com.example.data.UserProfile
import com.example.data.currentCalendarMonthKey
import com.example.ui.KindBudgetUiState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.concurrent.TimeUnit

class KindBudgetAiLogicTest {

    private fun millisFor(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0): Long {
        return Calendar.getInstance().apply {
            set(Calendar.YEAR, year)
            set(Calendar.MONTH, month)
            set(Calendar.DAY_OF_MONTH, day)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }

    // ---- AdhdPatternDetector ----

    @Test
    fun adhdPatternDetector_ignoresEmptyAndNonExpenseTransactions() {
        assertTrue(AdhdPatternDetector.analyze(emptyList()).isEmpty())

        val nonExpenses = listOf(
            SpendTransaction(
                id = "inc1", title = "Freelance", amountCents = testCents(500.0),
                entryType = TransactionEntryType.INCOME.name,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 2, 23, 0)
            ),
            SpendTransaction(
                id = "ref1", title = "Amazon Return", amountCents = testCents(10.0),
                entryType = TransactionEntryType.REFUND.name,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 2, 23, 30)
            )
        )
        assertTrue(AdhdPatternDetector.analyze(nonExpenses, taxAwareEnabled = true).isEmpty())
    }

    @Test
    fun adhdPatternDetector_exactlyFifteenDollarsIsNotAnUnderFifteenDrip() {
        val txs = listOf(
            SpendTransaction(id = "1", title = "Bookshop", amountCents = testCents(15.0), moodTag = MoodTag.TREAT.name, occurredAtMillis = millisFor(2026, Calendar.MAY, 4, 10, 0)),
            SpendTransaction(id = "2", title = "Bakery", amountCents = testCents(6.0), moodTag = MoodTag.TREAT.name, occurredAtMillis = millisFor(2026, Calendar.MAY, 4, 11, 0)),
            SpendTransaction(id = "3", title = "Tea Shop", amountCents = testCents(5.0), moodTag = MoodTag.TREAT.name, occurredAtMillis = millisFor(2026, Calendar.MAY, 4, 12, 0))
        )

        assertFalse(AdhdPatternDetector.analyze(txs, asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0)).any { it.kind == AdhdPatternKind.DOPAMINE_DRIPS })
    }

    @Test
    fun adhdPatternDetector_repeatedMerchantRequiresThreeConsistentDatedObservations() {
        val insufficient = listOf(
            SpendTransaction(id = "1", title = "Corner Coffee", amountCents = testCents(6.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 17, 10, 0)),
            SpendTransaction(id = "2", title = "Corner Coffee", amountCents = testCents(5.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 17, 14, 0)),
            SpendTransaction(id = "3", title = "Corner Coffee", amountCents = testCents(5.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 24, 14, 0))
        )
        assertFalse(AdhdPatternDetector.analyze(insufficient, asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0))
            .any { it.kind == AdhdPatternKind.RECURRING_DRAIN })

        val irregular = listOf(
            SpendTransaction(id = "1", title = "Corner Coffee", amountCents = testCents(6.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 1, 10, 0)),
            SpendTransaction(id = "2", title = "Corner Coffee", amountCents = testCents(5.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 2, 14, 0)),
            SpendTransaction(id = "3", title = "Corner Coffee", amountCents = testCents(5.0), occurredAtMillis = millisFor(2026, Calendar.APRIL, 24, 14, 0))
        )
        assertFalse(AdhdPatternDetector.analyze(irregular, asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0))
            .any { it.kind == AdhdPatternKind.RECURRING_DRAIN })
    }

    @Test
    fun adhdPatternDetector_requiresSufficientEvidenceForTimePatterns() {
        // 2026-05-01 is Friday (weekday), 2026-05-02 is Saturday (weekend), 2026-05-03 is Sunday (weekend)
        val txs = listOf(
            // Late-night impulse spend (11:30 PM Friday) + deductible
            SpendTransaction(
                id = "1", title = "Late Ramen", amountCents = testCents(12.0),
                moodTag = MoodTag.IMPULSE.name,
                isTaxDeductible = true,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 1, 23, 30)
            ),
            // Two more small dopamine drips under $15 on weekday (average weekday total = $12 + $6 + $5 = $23)
            SpendTransaction(
                id = "2", title = "Corner Coffee", amountCents = testCents(6.0),
                moodTag = MoodTag.TREAT.name,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 1, 10, 0)
            ),
            SpendTransaction(
                id = "3", title = "Corner Coffee", amountCents = testCents(5.0),
                moodTag = MoodTag.TREAT.name,
                occurredAtMillis = millisFor(2026, Calendar.APRIL, 24, 14, 0)
            ),
            SpendTransaction(
                id = "3b", title = "Corner Coffee", amountCents = testCents(5.0),
                moodTag = MoodTag.TREAT.name,
                occurredAtMillis = millisFor(2026, Calendar.APRIL, 17, 14, 0)
            ),
            // Big Saturday spend ($80 -> avg weekend $80 > 1.25 * $23 and >= $20)
            SpendTransaction(
                id = "4", title = "Weekend Market", amountCents = testCents(80.0),
                moodTag = MoodTag.PLANNED.name,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 2, 13, 0)
            )
        )

        val patterns = AdhdPatternDetector.analyze(txs, taxAwareEnabled = true,
            asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0))
        assertEquals(
            listOf(AdhdPatternKind.DOPAMINE_DRIPS, AdhdPatternKind.RECURRING_DRAIN, AdhdPatternKind.TAX_READY),
            patterns.map { it.kind }
        )
        assertTrue(patterns[1].headlineMetric.contains("Corner Coffee"))
    }

    @Test
    fun adhdPatternDetector_surfacesTaxReadyWhenUnderFourPatternsAndTaxAwareEnabled() {
        val txs = listOf(
            SpendTransaction(
                id = "1", title = "Home Office Desk", amountCents = testCents(180.0),
                isTaxDeductible = true,
                occurredAtMillis = millisFor(2026, Calendar.MAY, 4, 11, 0) // Monday 11 AM
            )
        )

        assertTrue(AdhdPatternDetector.analyze(txs, taxAwareEnabled = false, asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0)).isEmpty())

        val enabledPatterns = AdhdPatternDetector.analyze(txs, taxAwareEnabled = true, asOfMillis = millisFor(2026, Calendar.MAY, 5, 12, 0))
        assertEquals(1, enabledPatterns.size)
        assertEquals(AdhdPatternKind.TAX_READY, enabledPatterns.first().kind)
        assertTrue(enabledPatterns.first().headlineMetric.contains("$180"))
    }

    // ---- AdhdTaxRadarEngine ----

    @Test
    fun adhdTaxRadarEngine_combinesTrialsBillsDebtsLocalRecurringAndSortsByUrgency() {
        val now = System.currentTimeMillis()
        val currentMonthKey = currentCalendarMonthKey(now)
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val todayDom = cal.get(Calendar.DAY_OF_MONTH).toLong()

        val reminders = listOf(
            // Free trial ending in 2 days -> urgent (needsAttentionSoon = true)
            SubscriptionReminder(
                id = "trial_soon",
                name = "Cloud Pro Trial",
                amountCents = testCents(19.99),
                isFreeTrial = true,
                trialEndMillis = now + TimeUnit.DAYS.toMillis(2),
                handled = false
            ),
            // Already handled free trial -> ignored
            SubscriptionReminder(
                id = "trial_done",
                name = "Old Trial",
                amountCents = testCents(9.99),
                isFreeTrial = true,
                trialEndMillis = now + TimeUnit.DAYS.toMillis(1),
                handled = true
            ),
            // Monthly bill handled THIS month -> ignored
            SubscriptionReminder(
                id = "bill_paid",
                name = "Water Bill",
                amountCents = testCents(45.0),
                dueDayOfMonth = todayDom,
                isFreeTrial = false,
                handled = true,
                lastHandledMonthKey = currentMonthKey
            ),
            // Monthly bill handled LAST month -> auto-resets and shows up!
            SubscriptionReminder(
                id = "bill_reset",
                name = "Netflix",
                amountCents = testCents(15.99),
                dueDayOfMonth = todayDom,
                isFreeTrial = false,
                handled = true,
                lastHandledMonthKey = "2020-01"
            )
        )

        val debts = listOf(
            // Debt due today -> urgent (daysLeft = 0 <= 4)
            DebtItem(
                id = "d_due",
                name = "Sapphire Card",
                currentBalanceCents = testCents(1200.0),
                minimumPaymentCents = testCents(45.0),
                dueDayOfMonth = todayDom,
                paidOff = false
            ),
            // Paid off debt -> excluded
            DebtItem(
                id = "d_paid",
                name = "Old Card",
                currentBalanceCents = testCents(0.0),
                minimumPaymentCents = testCents(25.0),
                dueDayOfMonth = todayDom,
                paidOff = true
            )
        )

        val transactions = listOf(
            // Already tracked as "Netflix" -> must NOT duplicate as DETECTED_RECURRING
            SpendTransaction(id = "tx1", title = "Netflix!", amountCents = testCents(15.99), occurredAtMillis = now),
            // Three regularly spaced transactions -> suggestion, not automatic subscription
            SpendTransaction(id = "tx2", title = "Spotify Duo", amountCents = testCents(14.99), occurredAtMillis = now),
            SpendTransaction(id = "tx6", title = "Spotify Duo", amountCents = testCents(14.99), occurredAtMillis = now - TimeUnit.DAYS.toMillis(30)),
            SpendTransaction(id = "tx7", title = "Spotify Duo", amountCents = testCents(14.99), occurredAtMillis = now - TimeUnit.DAYS.toMillis(60)),
            // Repeated similar amounts (2x within 15%) -> detected locally
            SpendTransaction(id = "tx3", title = "Yoga Studio", amountCents = testCents(40.0), occurredAtMillis = now),
            SpendTransaction(id = "tx4", title = "Yoga Studio", amountCents = testCents(42.0), occurredAtMillis = now),
            // Refund should NEVER be detected as a recurring charge
            SpendTransaction(
                id = "tx5", title = "Amazon Prime", amountCents = testCents(14.99),
                entryType = TransactionEntryType.REFUND.name,
                occurredAtMillis = now
            )
        )

        val summary = AdhdTaxRadarEngine.analyze(reminders, debts, transactions, nowMillis = now)

        // Monthly recurring total includes paid monthly bills, excludes free trials.
        assertEquals(6_099L, summary.monthlyRecurringTotalCents)
        // Only Spotify has enough distinct, regularly spaced dates.
        assertEquals(1, summary.detectedRecurringCount)
        // Urgent items: Sapphire Card (0d), Netflix (0d), Cloud Pro Trial (~3d)
        assertEquals(3, summary.urgentCount)
        assertEquals(4, summary.alerts.size)

        // Urgent alerts come first, sorted by daysUntil asc, then amount desc
        val firstThree = summary.alerts.take(3)
        assertTrue(firstThree.all { it.needsAttentionSoon })
        // Both Sapphire Card ($45, 0d) and Netflix ($15.99, 0d) are 0 days away -> $45 comes first
        assertEquals(RadarKind.DEBT_DUE, firstThree[0].kind)
        assertEquals(RadarKind.TRACKED_BILL, firstThree[1].kind)
        assertEquals(RadarKind.FREE_TRIAL, firstThree[2].kind)

        // Detected recurring alerts come last (daysUntil = null, needsAttentionSoon = false)
        assertTrue(summary.alerts.drop(3).all { it.kind == RadarKind.DETECTED_RECURRING })
    }

    // ---- KindBudgetAiService speech cleanup & Coach action parser ----

    @Test
    fun speechTranscriptCleaner_normalizesFillersAndSpokenCurrencyPatterns() {
        assertEquals("", KindBudgetAiService.cleanSpokenSpendTranscript("   "))
        assertEquals(
            "spent $6.50 on iced matcha",
            KindBudgetAiService.cleanSpokenSpendTranscript("um, uh spent 6 50 on iced matcha")
        )
        assertEquals(
            "coffee $6.50 and bagel $1.50",
            KindBudgetAiService.cleanSpokenSpendTranscript("coffee 6 dollars and 50 cents and bagel a buck fifty")
        )
        assertEquals(
            "tacos $12.75",
            KindBudgetAiService.cleanSpokenSpendTranscript("er tacos 12:75")
        )
        // Clock time with pm/am and quantities like minutes should NOT be turned into dollars
        assertEquals(
            "met friend at 6:50 pm for 10 30 minutes",
            KindBudgetAiService.cleanSpokenSpendTranscript("met friend at 6:50 pm for 10 30 minutes")
        )
    }

    @Test
    fun localBrainDumpParser_extractsSimpleEntriesOnDevice() {
        val parsed = KindBudgetAiService.parseBrainDumpLocally(
            "coffee $6.50 and bagel $1.50",
            listOf("Dining", "Groceries")
        )

        assertNotNull(parsed)
        assertEquals(2, parsed!!.items.size)
        assertEquals("Coffee", parsed.items[0].title)
        assertEquals(650L, parsed.items[0].amountCents)
        assertEquals("Dining", parsed.items[0].categoryName)
        assertEquals("Bagel", parsed.items[1].title)
        assertEquals(150L, parsed.items[1].amountCents)
        assertTrue(parsed.items.all { it.note == "Parsed on-device" })
    }

    @Test
    fun localBrainDumpParser_preservesOnDeviceAmountBounds() {
        assertTrue(KindBudgetAiService.parseBrainDumpLocally("house $100001", listOf("Home")) == null)
        assertTrue(KindBudgetAiService.parseBrainDumpLocally("coffee $6.505", listOf("Dining")) == null)
    }

    @Test
    fun localBrainDumpParser_extractsSpokenCleanupShapeOnDevice() {
        val cleaned = KindBudgetAiService.cleanSpokenSpendTranscript("um spent 6 50 on iced matcha")
        val parsed = KindBudgetAiService.parseBrainDumpLocally(cleaned, listOf("Dining"))

        assertNotNull(parsed)
        assertEquals(1, parsed!!.items.size)
        assertEquals("Iced Matcha", parsed.items[0].title)
        assertEquals(650L, parsed.items[0].amountCents)
        assertEquals(MoodTag.TREAT, parsed.items[0].moodTag)
    }

    @Test
    fun localReceiptParser_usesExplicitFinalTotalOnly() {
        val parsed = KindBudgetAiService.parseReceiptTextLocally(
            """
            LOBLAWS #123
            1x Milk 4.29
            SUBTOTAL 20.00
            TAX 2.60
            TOTAL $22.60
            THANK YOU
            """.trimIndent(),
            listOf("Groceries")
        )

        assertNotNull(parsed)
        assertEquals("Loblaws #123", parsed!!.merchant)
        assertEquals(2_260L, parsed.totalAmountCents)
        assertEquals("Groceries", parsed.categoryName)
        assertTrue(parsed.itemSummary.contains("on-device"))

        assertNull(
            KindBudgetAiService.parseReceiptTextLocally(
                "LOBLAWS\nMilk 4.29\nAmount due soon",
                listOf("Groceries")
            )
        )
    }

    @Test
    fun pickBestSpokenHypothesis_prefersFormattedPriceInTopFourCandidates() {
        assertEquals("", KindBudgetAiService.pickBestSpokenHypothesis(null))
        assertEquals("", KindBudgetAiService.pickBestSpokenHypothesis(listOf("  ", "")))

        val candidates = listOf(
            "um spent six fifty on coffee",
            "spent $6.50 on coffee",
            "spent 650 on coffee"
        )
        assertEquals("spent $6.50 on coffee", KindBudgetAiService.pickBestSpokenHypothesis(candidates))

        // Falls back to cleaning first non-blank when none have formatted currency
        val fallback = listOf("uh lunch 14 25", "lunch fourteen twenty five")
        assertEquals("lunch $14.25", KindBudgetAiService.pickBestSpokenHypothesis(fallback))
    }

    @Test
    fun coachReplyParser_stripsStreamingActionTailAndExtractsValidatedActionCards() {
        val service = KindBudgetAiService()

        // Streaming partial bracket stripping
        assertEquals("Take a calm breath.", service.stripCoachActionTail("Take a calm breath. [["))
        assertEquals(
            "Let's log that snack.",
            service.stripCoachActionTail("Let's log that snack.\n[[ACTION:LOG_SPEND|Tacos|12.50|Dining]]")
        )
        assertEquals(
            "No action here at all.",
            service.stripCoachActionTail("No action here at all.")
        )

        // Valid LOG_SPEND action with $ prefix
        val spendReply = service.parseCoachReply(
            "You're doing great! [[ACTION:LOG_SPEND|Iced Matcha|$6.50|Treats]]"
        )
        assertEquals("You're doing great!", spendReply.replyText)
        val spendAction = spendReply.suggestedAction
        assertNotNull(spendAction)
        assertEquals(CoachActionType.LOG_SPEND, spendAction!!.type)
        assertEquals("Iced Matcha", spendAction.title)
        assertEquals(650L, spendAction.amountCents)
        assertEquals("Treats", spendAction.categoryName)

        // Valid IMPULSE_PAUSE with lowercase type and fallback text when reply body is empty
        val pauseReply = service.parseCoachReply("[[ACTION:impulse_pause|Mechanical Keyboard|120|Fun]]")
        assertTrue(pauseReply.replyText.isNotBlank())
        assertEquals(CoachActionType.IMPULSE_PAUSE, pauseReply.suggestedAction?.type)
        assertEquals(12_000L, pauseReply.suggestedAction!!.amountCents)

        // Invalid amount (0 or non-numeric) drops suggestedAction cleanly
        val badAmount = service.parseCoachReply("Nice job! [[ACTION:SAVINGS_DEPOSIT|Emergency|0|Savings]]")
        assertEquals("Nice job!", badAmount.replyText)
        assertNull(badAmount.suggestedAction)
    }

    // ---- SmartDropModels metrics & summaries ----

    @Test
    fun smartDropModels_planCountsAndApplySummaryFormatting() {
        val plan = SmartDropPlan(
            sourceSummary = "Bank PDF",
            warmSummary = "Found everything cleanly.",
            expenses = listOf(
                SmartDropExpenseDraft(
                    title = "Trader Joe's", amountCents = testCents(54.0), categoryName = "Groceries",
                    moodTag = MoodTag.ESSENTIAL, isLikelyDuplicate = false, selected = true
                ),
                SmartDropExpenseDraft(
                    title = "Duplicate Coffee", amountCents = testCents(5.0), categoryName = "Treats",
                    moodTag = MoodTag.TREAT, isLikelyDuplicate = true, selected = false
                )
            ),
            bills = listOf(
                SmartDropBillDraft(
                    name = "Internet", amountCents = testCents(65.0), dueDayOfMonth = 15,
                    isLikelyDuplicate = true, selected = false
                )
            ),
            savings = listOf(
                SmartDropSavingsDraft(jarName = "Rainy Day", amountCents = testCents(100.0), selected = true)
            ),
            debts = listOf(
                SmartDropDebtDraft(name = "Visa", amountCents = testCents(250.0), selected = true)
            ),
            suggestedBuckets = listOf(
                SmartDropBucketDraft(name = "Pets", monthlyLimitCents = testCents(120.0), selected = false)
            ),
            incomeUpdate = SmartDropIncomeDraft(sourceLabel = "Payroll", monthlyAmountCents = testCents(3200.0), selected = true)
        )

        assertEquals(7, plan.totalDiscoveredCount)
        assertEquals(4, plan.selectedCount) // 1 expense + 1 savings + 1 debt + 1 income
        assertEquals(2, plan.duplicateCount) // 1 duplicate expense + 1 duplicate bill
        assertEquals(4, plan.destinationAreaCount)

        val singleSummary = SmartDropApplySummary(
            expensesAdded = 1,
            billsAdded = 1,
            savingsUpdated = 1,
            debtsUpdated = 1,
            bucketsCreated = 1,
            incomeUpdated = true,
            totalTokensEarned = 60L
        )
        assertEquals(6, singleSummary.totalItemsApplied)
        assertEquals(
            "1 expense • 1 Radar bill • 1 savings jar • 1 debt update • 1 new bucket • monthly income",
            singleSummary.buildBreakdownLine()
        )

        val pluralSummary = SmartDropApplySummary(
            expensesAdded = 3,
            billsAdded = 2,
            savingsUpdated = 0,
            debtsUpdated = 2,
            bucketsCreated = 0,
            incomeUpdated = false,
            totalTokensEarned = 40L
        )
        assertEquals(7, pluralSummary.totalItemsApplied)
        assertEquals("3 expenses • 2 Radar bills • 2 debt updates", pluralSummary.buildBreakdownLine())

        val emptySummary = SmartDropApplySummary(0, 0, 0, 0, 0, false, 0L)
        assertEquals("Everything synced calmly", emptySummary.buildBreakdownLine())
    }

    // ---- Calm Coach continuous memory, live context, and Screen Glance state ----

    @Test
    fun normalizeChatHistory_enforcesStrictAlternationDropsBlanksAndBridgesTrailingUserTurn() {
        val service = KindBudgetAiService()

        val raw = listOf(
            CoachChatTurn(isUser = false, text = "Welcome back!"), // leading model turn -> dropped
            CoachChatTurn(isUser = true, text = "   "),            // blank -> dropped
            CoachChatTurn(isUser = true, text = "Hi Coach"),
            CoachChatTurn(isUser = true, text = "I saw a $65 lamp"), // adjacent user -> merged
            CoachChatTurn(isUser = false, text = "Take a breath."),
            CoachChatTurn(isUser = false, text = "Let's check your Fun bucket."), // adjacent model -> merged
            CoachChatTurn(isUser = true, text = "Can I afford it?") // trailing user -> bridged with model turn
        )

        val normalized = service.normalizeChatHistory(raw)

        assertEquals(4, normalized.size)
        assertTrue(normalized[0].isUser)
        assertEquals("Hi Coach\nI saw a $65 lamp", normalized[0].text)
        assertFalse(normalized[1].isUser)
        assertEquals("Take a breath.\nLet's check your Fun bucket.", normalized[1].text)
        assertTrue(normalized[2].isUser)
        assertEquals("Can I afford it?", normalized[2].text)
        assertFalse(normalized[3].isUser)
        assertTrue(normalized[3].text.isNotBlank())
    }

    @Test
    fun buildEarlierConversationDigest_condensesOlderTurnsAndRespectsCap() {
        val service = KindBudgetAiService()

        assertEquals("", service.buildEarlierConversationDigest(emptyList()))

        val turns = (1..25).map { idx ->
            CoachChatTurn(
                isUser = idx % 2 == 1,
                text = "Turn $idx   about   groceries and saving for Japan trip   " + "x".repeat(160)
            )
        }
        val digest = service.buildEarlierConversationDigest(turns)

        assertTrue(digest.isNotBlank())
        assertTrue(digest.length <= 1650)
        assertTrue(digest.contains("- User: "))
        assertTrue(digest.contains("- Coach: "))
        // Takes last 18 turns, so early turn 1 is omitted while later turns are kept
        assertFalse(digest.contains("Turn 1 "))
        assertTrue(digest.contains("Turn 20 "))
    }

    @Test
    fun buildLiveContextBlock_includesDebtsRadarPatternsTaxMemoryAndScreenContext() {
        val service = KindBudgetAiService()
        val now = System.currentTimeMillis()
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val todayDom = cal.get(Calendar.DAY_OF_MONTH).toLong()

        val state = KindBudgetUiState.Ready(
            profile = UserProfile(
                displayName = "Sam Rivera",
                monthlyIncomeCents = testCents(4200.0),
                taxAwareEnabled = true,
                taxSetAsideBasisPoints = testBasisPoints(25.0)
            ),
            budgets = listOf(
                BudgetCategory(id = "b1", name = "Groceries", monthlyLimitCents = testCents(400.0)),
                BudgetCategory(id = "b2", name = "Fun & Dopamine", monthlyLimitCents = testCents(100.0))
            ),
            transactions = listOf(
                SpendTransaction(
                    id = "tx1",
                    title = "Late Night Arcade",
                    amountCents = testCents(85.0),
                    categoryId = "b2",
                    categoryName = "Fun & Dopamine",
                    moodTag = MoodTag.IMPULSE.name,
                    occurredAtMillis = millisFor(2026, Calendar.MAY, 1, 23, 15)
                ),
                SpendTransaction(
                    id = "tx2",
                    title = "Freelance Invoice",
                    amountCents = testCents(600.0),
                    entryType = TransactionEntryType.INCOME.name,
                    isPreTaxIncome = true,
                    occurredAtMillis = now
                )
            ),
            impulseItems = listOf(
                ImpulseItem(id = "imp1", itemName = "Standing Desk", estimatedPriceCents = testCents(240.0))
            ),
            reminders = listOf(
                SubscriptionReminder(
                    id = "sub1",
                    name = "Design Pro Trial",
                    amountCents = testCents(29.0),
                    isFreeTrial = true,
                    trialEndMillis = now + TimeUnit.DAYS.toMillis(2),
                    handled = false
                )
            ),
            savingsGoals = listOf(
                SavingsGoal(id = "g1", name = "Japan Trip", targetAmountCents = testCents(2000.0), currentAmountCents = testCents(500.0))
            ),
            debts = listOf(
                DebtItem(
                    id = "d1",
                    name = "Blue Card",
                    currentBalanceCents = testCents(1450.0),
                    aprBasisPoints = testBasisPoints(21.5),
                    minimumPaymentCents = testCents(45.0),
                    dueDayOfMonth = todayDom,
                    paidOff = false
                )
            ),
            debtStrategy = DebtStrategy.AVALANCHE
        )

        val block = service.buildLiveContextBlock(
            state = state,
            aiEngineNote = "Cloud Firebase AI Logic",
            olderConversationDigest = "- User: Saving for Japan in October",
            screenContextNote = "Live Screen Glance OCR:\nCheckout total $79.99",
            requestText = "Review budget category savings debt subscription tax pause spending patterns"
        )

        assertFalse(block.contains("Name: Sam"))
        assertTrue(block.contains("Tax-Aware Mode: ON"))
        assertTrue(block.contains("Fun & Dopamine"))
        assertTrue(block.contains("Japan Trip: $500.00/$2000.00 (25%)"))
        assertTrue(block.contains("Blue Card $1450.00 @ 21.5% APR"))
        assertTrue(block.contains("Design Pro Trial"))
        assertTrue(block.contains("Standing Desk ($240.00)"))
        assertTrue(block.contains("[Earlier Conversation Memory"))
        assertTrue(block.contains("Saving for Japan in October"))
        assertTrue(block.contains("[Live Screen Context]"))
        assertTrue(block.contains("Checkout total $79.99"))
    }


    @Test
    fun weeklyMoneyStoryPrompt_formatsExactSavingsTotals() {
        val now = System.currentTimeMillis()
        val state = KindBudgetUiState.Ready(
            profile = UserProfile(displayName = "Sam Rivera", monthlyIncomeCents = 420_000L),
            budgets = listOf(BudgetCategory(id = "b1", name = "Groceries", monthlyLimitCents = 40_000L)),
            transactions = listOf(
                SpendTransaction(
                    id = "tx1", title = "Coffee", amountCents = 650L,
                    categoryId = "b1", categoryName = "Groceries", occurredAtMillis = now
                )
            ),
            savingsGoals = listOf(
                SavingsGoal(id = "g1", name = "Emergency", targetAmountCents = 10_000L, currentAmountCents = 2_567L)
            ),
            debts = emptyList(),
            impulseItems = emptyList(),
            reminders = emptyList(),
            debtStrategy = DebtStrategy.AVALANCHE,
            asOfMillis = now
        )

        val prompt = KindBudgetAiService.buildWeeklyMoneyStoryPrompt(state)

        assertTrue(prompt.contains("total $6.50"))
        assertTrue(prompt.contains("savings allocations (not extra cash): $25.67 across 1 jars"))
    }

    @Test
    fun screenGlanceStateHolder_managesSessionCaptureSnapshotAndResetCleanly() {
        try {
            ScreenGlanceStateHolder.resetAll()
            assertFalse(ScreenGlanceStateHolder.isSessionActive.value)
            assertFalse(ScreenGlanceStateHolder.isCapturing.value)
            assertNull(ScreenGlanceStateHolder.latestSnapshot.value)

            ScreenGlanceStateHolder.setSessionActive(true)
            ScreenGlanceStateHolder.setCapturing(true)
            assertTrue(ScreenGlanceStateHolder.isSessionActive.value)
            assertTrue(ScreenGlanceStateHolder.isCapturing.value)

            val snap = ScreenGlanceSnapshot(
                bitmap = null,
                ocrText = "Cart Subtotal: $54.99",
                sourceLabel = "Live Screen Glance"
            )
            ScreenGlanceStateHolder.updateSnapshot(snap)
            assertFalse(ScreenGlanceStateHolder.isCapturing.value)
            assertEquals("Cart Subtotal: $54.99", ScreenGlanceStateHolder.latestSnapshot.value?.ocrText)

            ScreenGlanceStateHolder.setStatusNotice("Glance paused")
            assertEquals("Glance paused", ScreenGlanceStateHolder.statusNotice.value)

            ScreenGlanceStateHolder.clearSnapshot()
            assertNull(ScreenGlanceStateHolder.latestSnapshot.value)

            ScreenGlanceStateHolder.resetAll()
            assertFalse(ScreenGlanceStateHolder.isSessionActive.value)
            assertNull(ScreenGlanceStateHolder.statusNotice.value)
        } finally {
            ScreenGlanceStateHolder.resetAll()
        }
    }
}
