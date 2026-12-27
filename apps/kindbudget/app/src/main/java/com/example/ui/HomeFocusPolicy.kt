package com.example.ui

/** No ML, no ranking by inferred condition, and no invented financial information.
 * Select exactly one useful voluntary action from the user's recorded state. */
enum class HomeNextAction { REVIEW_BILLS, SET_PLAN, REVIEW_SPENDING, REVIEW_PAYDAY_PLAN, REVIEW_FORECAST, LOG_ACTIVITY }

object HomeFocusPolicy {
    fun isFocusHome(personalHomeMode: String): Boolean = personalHomeMode != "DETAIL"

    fun nextAction(hasPlan: Boolean, urgentReminderCount: Int, remainingPlan: Double, paydayReviewDue: Boolean = false, forecastReviewDue: Boolean = false): HomeNextAction =
        when {
            urgentReminderCount > 0 -> HomeNextAction.REVIEW_BILLS
            !hasPlan || !remainingPlan.isFinite() -> HomeNextAction.SET_PLAN
            remainingPlan < 0.0 -> HomeNextAction.REVIEW_SPENDING
            paydayReviewDue -> HomeNextAction.REVIEW_PAYDAY_PLAN
            forecastReviewDue -> HomeNextAction.REVIEW_FORECAST
            else -> HomeNextAction.LOG_ACTIVITY
        }

    fun hasPlan(totalPlan: Double): Boolean = totalPlan.isFinite() && totalPlan > 0.0
}
