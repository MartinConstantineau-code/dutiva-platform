package com.example

import com.example.data.UserProfile
import com.example.ui.HomeFocusPolicy
import com.example.ui.HomeNextAction
import org.junit.Assert.*
import org.junit.Test

class HomeFocusPolicyTest {
    @Test fun personalDefaultsDoNotAssumeMoneyOrRewards() {
        val profile = UserProfile()
        assertEquals(0.0, profile.monthlyIncome, 0.0)
        assertTrue(HomeFocusPolicy.isFocusHome(profile.personalHomeMode))
        assertFalse(profile.showRewardFeedback)
        assertFalse(HomeFocusPolicy.isFocusHome("DETAIL"))
        assertTrue(HomeFocusPolicy.isFocusHome("unknown"))
    }

    @Test fun choosesExactlyOneActionInPriorityOrder() {
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(false, 1, -20.0))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0.0))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(true, 0, Double.NaN))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -0.01))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 0.0))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 150.0))
    }

    @Test fun expiredSavedPaydayPlanIsOneActionAfterMoreUrgentNeeds() {
        assertEquals(HomeNextAction.REVIEW_PAYDAY_PLAN, HomeFocusPolicy.nextAction(true, 0, 10.0, true))
        assertEquals(HomeNextAction.LOG_ACTIVITY, HomeFocusPolicy.nextAction(true, 0, 10.0, false))
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(true, 1, 10.0, true))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0.0, true))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -1.0, true))
    }

    @Test fun forecastReviewDoesNotReplaceMoreUrgentActions() {
        assertEquals(HomeNextAction.REVIEW_FORECAST, HomeFocusPolicy.nextAction(true, 0, 10.0, false, true))
        assertEquals(HomeNextAction.REVIEW_PAYDAY_PLAN, HomeFocusPolicy.nextAction(true, 0, 10.0, true, true))
        assertEquals(HomeNextAction.REVIEW_BILLS, HomeFocusPolicy.nextAction(true, 1, 10.0, false, true))
        assertEquals(HomeNextAction.REVIEW_SPENDING, HomeFocusPolicy.nextAction(true, 0, -1.0, false, true))
        assertEquals(HomeNextAction.SET_PLAN, HomeFocusPolicy.nextAction(false, 0, 0.0, false, true))
    }

    @Test fun positiveFinitePlanIsRequired() {
        listOf(0.0, -1.0, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY).forEach {
            assertFalse(HomeFocusPolicy.hasPlan(it))
        }
        assertTrue(HomeFocusPolicy.hasPlan(100.0))
    }
}
