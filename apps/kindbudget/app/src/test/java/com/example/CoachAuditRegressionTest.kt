package com.example

import com.example.ai.CoachSuggestedAction
import com.example.ai.KindBudgetAiService
import com.example.ai.isCompleteForCoach
import com.example.coach.ScreenGlanceSnapshot
import com.example.coach.ScreenGlanceStateHolder
import com.example.data.*
import com.example.ui.CoachChatMessage
import com.example.ui.KindBudgetUiState
import com.example.ui.resolveCoachAction
import org.junit.Assert.*
import org.junit.Test

class CoachAuditRegressionTest {
    private fun state(
        budgets: List<BudgetCategory> = emptyList(),
        goals: List<SavingsGoal> = emptyList()
    ) = KindBudgetUiState.Ready(
        profile = UserProfile(displayName = "Private Name", monthlyIncomeCents = testCents(1000.0)),
        budgets = budgets, transactions = emptyList(), savingsGoals = goals,
        debts = emptyList(), impulseItems = emptyList(), reminders = emptyList(), debtStrategy = DebtStrategy.AVALANCHE
    )

    private fun card(type: CoachActionType, title: String, amountCents: Long, category: String) =
        CoachChatMessage(id = "card", isUser = false, text = "Review", isPersisted = true,
            suggestedAction = CoachSuggestedAction(type, title, amountCents, category))

    @Test fun amountMustBeExactFinitePositiveAndWithinCardLimit() {
        assertEquals(1234L, parseCoachAmount("12.34"))
        assertEquals(1234L, parseCoachAmount("12,34"))
        for (bad in listOf("0", "-1", "1.234", "1e3", "1,000.00", "Infinity", "NaN", "1000000.01"))
            assertNull(bad, parseCoachAmount(bad))
        assertNull(exactCoachCents(0L))
        assertNull(exactCoachCents(100_000_001L))
    }

    @Test fun unresolvedDestinationsNeverFallBackOrCreateRecords() {
        val goal = SavingsGoal(id = "goal", name = "Trip", currentAmountCents = testCents(50.0), targetAmountCents = testCents(500.0))
        val budget = BudgetCategory(id = "food", name = "Food", monthlyLimitCents = testCents(300.0))
        val ready = state(listOf(budget), listOf(goal))
        assertNull(resolveCoachAction(card(CoachActionType.SAVINGS_DEPOSIT, "Missing", testCents(20.0), "Savings"), ready))
        assertNull(resolveCoachAction(card(CoachActionType.UPDATE_BUCKET_LIMIT, "Missing", testCents(100.0), "Missing"), ready))
        assertNull(resolveCoachAction(card(CoachActionType.LOG_SPEND, "Coffee", testCents(5.0), "Missing"), ready))
        assertNull(resolveCoachAction(card(CoachActionType.LOG_SPEND, "Coffee", testCents(5.0), "Food"),
            ready.copy(budgets = listOf(budget, budget.copy(id = "duplicate")))))
        val deposit = requireNotNull(resolveCoachAction(card(CoachActionType.SAVINGS_DEPOSIT, "Trip", testCents(12.34), "Savings"), ready))
        assertEquals("goal", deposit.target.id)
        assertEquals(5000L, deposit.target.expectedCents)
        assertEquals(1234L, deposit.amountCents)
    }

    @Test fun cardUsesExplicitReviewedDestinationAndConfirmedRecords() {
        val ready = state(listOf(BudgetCategory(id = "food", name = "Food", monthlyLimitCents = testCents(300.0))))
        val valid = card(CoachActionType.LOG_SPEND, "Coffee", testCents(5.25), "Food")
        val review = requireNotNull(resolveCoachAction(valid, ready))
        assertEquals("food", review.target.id)
        assertNull(resolveCoachAction(valid.copy(isPersisted = false), ready))
        assertNull(resolveCoachAction(valid.copy(actionExecuted = true), ready))
        assertNull(resolveCoachAction(valid.copy(isUser = true), ready))
        val nonConfirmed = FinancialSyncStatus.entries.first { it != FinancialSyncStatus.CONFIRMED }
        assertNull(resolveCoachAction(valid, ready.copy(syncStatus = nonConfirmed)))
        val incomeBaseline = requireNotNull(resolveCoachAction(
            card(CoachActionType.UPDATE_MONTHLY_BUDGET, "Monthly income", testCents(2000.0), "Monthly Income"), ready))
        assertEquals("incomeBaselineMonthly", incomeBaseline.target.id)
        assertEquals(0L, incomeBaseline.target.expectedCents)
    }

    @Test fun rejectMultipleMalformedAndNonFinalActionTags() {
        val service = KindBudgetAiService()
        val base = "[[ACTION:LOG_SPEND|Coffee|5.25|Food]]"
        assertNotNull(service.parseCoachReply("Review.\n$base").suggestedAction)
        assertNull(service.parseCoachReply("$base\n$base").suggestedAction)
        assertNull(service.parseCoachReply("$base\nMore text").suggestedAction)
        assertNull(service.parseCoachReply("[[ACTION:LOG_SPEND|Coffee|5.251|Food]]").suggestedAction)
        assertNull(service.parseCoachReply("[[ACTION:LOG_SPEND|Coffee|1e3|Food]]").suggestedAction)
        assertFalse(service.userRequestedCoachAction("What is on my screen?", CoachActionType.LOG_SPEND))
        assertTrue(service.userRequestedCoachAction("Log this purchase", CoachActionType.LOG_SPEND))
    }

    @Test fun unrelatedQuestionsOmitPrivateDetailsAndUnconfirmedEstimates() {
        val service = KindBudgetAiService()
        val base = state(goals = listOf(SavingsGoal(id = "goal", name = "Private Trip", currentAmountCents = testCents(50.0), targetAmountCents = testCents(200.0))))
        val generic = service.buildLiveContextBlock(base, "test", requestText = "Hello")
        assertFalse(generic.contains("Private Name"))
        assertFalse(generic.contains("Private Trip"))
        assertFalse(generic.contains("1000.00"))
        val relevant = service.buildLiveContextBlock(base, "test", requestText = "How is my savings goal?")
        assertTrue(relevant.contains("Private Trip"))
        val nonConfirmed = FinancialSyncStatus.entries.first { it != FinancialSyncStatus.CONFIRMED }
        val stale = service.buildLiveContextBlock(base.copy(syncStatus = nonConfirmed), "test", requestText = "How is my savings goal?")
        assertFalse(stale.contains("Private Trip"))
        assertFalse(stale.contains("1000.00"))
    }

    @Test fun olderCaptureCannotRepublishAfterNewCaptureOrSessionReset() {
        val holder = ScreenGlanceStateHolder
        try {
            holder.resetAll()
            val first = holder.beginCapture()
            val second = holder.beginCapture()
            val snapshot = ScreenGlanceSnapshot(bitmap = null, ocrText = "example")
            assertFalse(holder.completeCapture(first, snapshot))
            assertTrue(holder.completeCapture(second, snapshot))
            holder.setSessionActive(false)
            assertNull(holder.latestSnapshot.value)
            assertFalse(holder.completeCapture(second, snapshot))
            val third = holder.beginCapture()
            holder.resetAll()
            assertFalse(holder.completeCapture(third, snapshot))
        } finally { holder.resetAll() }
    }
    @Test fun exactExistingBalancesStayWithinStoredBoundsAndAmbiguousDestinationsFailClosed() {
        assertEquals(0L, exactStoredCoachCents(0L))
        assertEquals(100_000_001L, exactStoredCoachCents(100_000_001L))
        assertNull(exactStoredCoachCents(-1L))
        assertNull(exactStoredCoachCents(1_000_000_001L))
        val invalid = BudgetCategory(id = "food", name = "Food", monthlyLimitCents = 3_100L)
        assertNotNull(resolveCoachAction(card(CoachActionType.UPDATE_BUCKET_LIMIT, "Food", 3_500L, "Food"), state(listOf(invalid))))
        val valid = invalid.copy(id = "second", monthlyLimitCents = 3_000L)
        assertNull(resolveCoachAction(card(CoachActionType.UPDATE_BUCKET_LIMIT, "Food", 3_500L, "Food"), state(listOf(invalid, valid))))
    }

    @Test fun explicitlyNegativeRequestsDoNotOfferFinancialActions() {
        val service = KindBudgetAiService()
        assertFalse(service.userRequestedCoachAction("Don't log this purchase", CoachActionType.LOG_SPEND))
        assertFalse(service.userRequestedCoachAction("Do not pause this purchase", CoachActionType.IMPULSE_PAUSE))
        assertFalse(service.userRequestedCoachAction("How do I change a budget limit?", CoachActionType.UPDATE_BUCKET_LIMIT))
        assertTrue(service.userRequestedCoachAction("Please log this purchase", CoachActionType.LOG_SPEND))
    }

    @Test fun staleServiceCannotClearSharedAttachmentOrNewSession() {
        val holder = ScreenGlanceStateHolder
        try {
            holder.resetAll()
            val old = holder.startLiveSession()
            val oldCapture = requireNotNull(holder.beginLiveCapture(old))
            val shared = holder.beginCapture()
            val snapshot = ScreenGlanceSnapshot(bitmap = null, ocrText = "Shared")
            assertTrue(holder.completeCapture(shared, snapshot))
            holder.endLiveSession(old)
            assertEquals(snapshot.id, holder.latestSnapshot.value?.id)
            val current = holder.startLiveSession()
            holder.endLiveSession(old)
            assertTrue(holder.isLiveSession(current))
            assertNull(holder.beginLiveCapture(old))
            assertFalse(holder.completeCapture(oldCapture, snapshot))
            holder.resetAll()
            assertFalse(holder.isLiveSession(current))
        } finally { holder.resetAll() }
    }

    @Test fun incompleteCoachPayloadRejectsMissingFilesAndOverlongText() {
        val source = com.example.ai.ExtractedSourceChunk("Note", com.example.ai.DropMediaKind.CSV_OR_TEXT_FILE, "Hello", 1)
        val payload = com.example.ai.UniversalDropPayload(listOf(source), "Hello", emptyList())
        assertTrue(payload.isCompleteForCoach(1, 4, 4000))
        assertFalse(payload.isCompleteForCoach(2, 4, 4000))
        assertFalse(payload.copy(combinedText = "x".repeat(4001)).isCompleteForCoach(1, 4, 4000))
        val empty = source.copy(extractedText = "")
        assertFalse(payload.copy(sources = listOf(empty)).isCompleteForCoach(1, 4, 4000))
        val missingImage = source.copy(kind = com.example.ai.DropMediaKind.SCREENSHOT_OR_PHOTO)
        assertFalse(payload.copy(sources = listOf(missingImage)).isCompleteForCoach(1, 4, 4000))
    }

    @Test fun followUpContextNamedDestinationsAndMediaIncludeRelevantNumbers() {
        val service = KindBudgetAiService()
        val ready = state(
            budgets = listOf(BudgetCategory(id = "dining", name = "Dining Out", monthlyLimitCents = testCents(250.0))),
            goals = listOf(SavingsGoal(id = "japan", name = "Japan Trip", currentAmountCents = testCents(100.0), targetAmountCents = testCents(2000.0)))
        )
        val followUp = service.buildLiveContextBlock(
            state = ready,
            aiEngineNote = "test",
            requestText = "What about $20 instead?",
            recentTurns = listOf(com.example.ai.CoachChatTurn(isUser = true, text = "Can I afford $35 takeout today?"))
        )
        assertTrue(followUp.contains("Monthly plan:"))

        val namedGoal = service.buildLiveContextBlock(
            state = ready,
            aiEngineNote = "test",
            requestText = "Put $50 toward Japan Trip"
        )
        assertTrue(namedGoal.contains("Japan Trip"))

        val attachedDefault = service.buildLiveContextBlock(
            state = ready,
            aiEngineNote = "test",
            requestText = "Review the selected attachment and help me understand it.",
            hasAttachments = true
        )
        assertTrue(attachedDefault.contains("Monthly plan:"))
        assertTrue(attachedDefault.contains("Dining Out"))
    }

    @Test fun naturalActionPhrasingAndGenericSavingsLabelWorkSafely() {
        val service = KindBudgetAiService()
        assertTrue(service.userRequestedCoachAction("I spent $12 on lunch", CoachActionType.LOG_SPEND))
        assertTrue(service.userRequestedCoachAction("Please log.", CoachActionType.LOG_SPEND))
        assertTrue(service.userRequestedCoachAction("Put $50 toward Japan Trip", CoachActionType.SAVINGS_DEPOSIT, goalNames = listOf("Japan Trip")))
        assertTrue(service.userRequestedCoachAction("Raise Dining Out to 300", CoachActionType.UPDATE_BUCKET_LIMIT, bucketNames = listOf("Dining Out")))
        assertEquals("Here is your note.", service.stripCoachActionTail("Here is your note. [[ACT"))

        val ready = state(
            goals = listOf(
                SavingsGoal(id = "g1", name = "Japan Trip", currentAmountCents = testCents(100.0), targetAmountCents = testCents(1000.0)),
                SavingsGoal(id = "g2", name = "Savings", currentAmountCents = testCents(200.0), targetAmountCents = testCents(1000.0))
            )
        )
        val resolved = requireNotNull(resolveCoachAction(card(CoachActionType.SAVINGS_DEPOSIT, "Japan Trip", testCents(25.0), "Savings"), ready))
        assertEquals("g1", resolved.target.id)
    }

    @Test fun logSpendConfirmationIncludesOptionalSelectedAccountOnlyForLogSpend() {
        val budget = BudgetCategory(id = "food", name = "Food", monthlyLimitCents = testCents(300.0))
        val goal = SavingsGoal(id = "g1", name = "Trip", currentAmountCents = testCents(50.0), targetAmountCents = testCents(500.0))
        val ready = state(budgets = listOf(budget), goals = listOf(goal))
        val account = CashAccount(id = "cheq_1", name = "TD Chequing", accountType = CashAccountType.CHEQUING.name, balanceCents = testCents(800.0))

        val withAccount = requireNotNull(
            resolveCoachAction(card(CoachActionType.LOG_SPEND, "Lunch", testCents(14.50), "Food"), ready, selectedAccount = account)
        )
        assertEquals("cheq_1", withAccount.accountId)
        assertEquals("TD Chequing", withAccount.accountName)

        val depositWithAccount = requireNotNull(
            resolveCoachAction(card(CoachActionType.SAVINGS_DEPOSIT, "Trip", testCents(25.0), "Savings"), ready, selectedAccount = account)
        )
        assertNull(depositWithAccount.accountId)
        assertNull(depositWithAccount.accountName)
    }

}
