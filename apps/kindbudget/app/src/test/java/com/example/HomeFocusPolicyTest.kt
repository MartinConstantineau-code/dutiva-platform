package com.example

import com.example.data.UserProfile
import com.example.ui.HomeFocusPolicy
import com.example.ui.HomeNextAction
import org.junit.Assert.*
import org.junit.Test

class HomeFocusPolicyTest {
    @Test fun personalDefaultsDoNotAssumeMoneyOrRewards() {
        val profile = UserProfile()
        assertEquals(0L, profile.monthlyIncomeCents)
        assertTrue(HomeFocusPolicy.isFocusHome(profile.personalHomeMode))
        assertFalse(profile.showRewardFeedback)
        assertFalse(HomeFocusPolicy.isFocusHome("DETAIL"))
        assertTrue(HomeFocusPolicy.isFocusHome("unknown"))
    }

    @Test fun choosesExactlyOneActionInPriorityOrder() {
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(false, 1, -2_000L))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0L))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(true, 0, null))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -1L))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 0L))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 15000L))
    }

    @Test fun expiredSavedPaydayPlanIsOneActionAfterMoreUrgentNeeds() {
        assertEquals(HomeNextAction.REVIEW_PAYDAY_PLAN, HomeFocusPolicy.nextAction(true, 0, 1000L, true))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 1000L, false))
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(true, 1, 1000L, true))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0L, true))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -100L, true))
    }

    @Test fun forecastReviewDoesNotReplaceMoreUrgentActions() {
        assertEquals(HomeNextAction.REVIEW_FORECAST, HomeFocusPolicy.nextAction(true, 0, 1000L, false, true))
        assertEquals(HomeNextAction.REVIEW_PAYDAY_PLAN, HomeFocusPolicy.nextAction(true, 0, 1000L, true, true))
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(true, 1, 1000L, false, true))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -100L, false, true))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0L, false, true))
    }

    @Test fun positiveFinitePlanIsRequired() {
        listOf(0L, -100L).forEach {
            assertFalse(HomeFocusPolicy.hasPlan(it))
        }
        assertFalse(HomeFocusPolicy.hasPlan(null))
        assertTrue(HomeFocusPolicy.hasPlan(10000L))
    }
}
