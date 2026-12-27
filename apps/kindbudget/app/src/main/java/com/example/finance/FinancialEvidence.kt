package com.example.finance

/** Reviewed references for decision policy, not a claim that KindBudget itself has been validated. */
object FinancialEvidence {
    const val REVIEWED_ON = "2026-12-21"
    const val FCAC_DEBT = "https://www.canada.ca/en/financial-consumer-agency/services/debt/paying-debt.html"
    const val FCAC_STATEMENT = "https://www.canada.ca/en/financial-consumer-agency/services/rights-responsibilities/rights-credit-cards/right-to-information.html"
    const val FCAC_BUFFER = "https://www.canada.ca/en/financial-consumer-agency/services/savings-investments/setting-up-emergency-funds.html"
    const val CASH_FLOW = "https://files-prod.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_cash_flow_budget_tool_2018-11_ADA.pdf"
    const val COACHING = "https://www.consumerfinance.gov/data-research/research-reports/financial-coaching-strategy-improve-financial-well-being/"
    const val REMINDERS = "https://www.nber.org/papers/w16205"
    const val ADHD = "https://pmc.ncbi.nlm.nih.gov/articles/PMC10001631/"

    val coachRules = """
        Evidence-informed decision order: first protect housing, food, utilities, health and essential obligations.
        Check known overdue obligations and minimum debt payments, then a user-chosen accessible emergency cushion.
        Compare highest-interest debt repayment against the person's preferences and actual capacity; never assign
        an arbitrary repayment or savings percentage. The FCAC debt guide is $FCAC_DEBT; emergency fund guide is $FCAC_BUFFER.
        Use the actual statement cycle and minimum due when known ($FCAC_STATEMENT). Do not infer amount applied
        to principal, interest or fees from payment amount or APR alone; a jar allocation is not an extra asset.
        Cash-flow timing matters: $CASH_FLOW. Expected income and scheduled bills are assumptions, not actual payments.
        Financial coaching is individualized: $COACHING. Offer one concrete, optional next step, explain why it
        applies to the recorded circumstances, and give the evidence source when requested. Never claim this AI
        has the same demonstrated outcomes as the human coaching programs in that study.
        Timely goal-specific reminders have evidence in savings field experiments ($REMINDERS), but no universal
        reminder timing or purchase threshold is established. Users may dismiss, change, or disable reminders.
        Group-level ADHD research ($ADHD) motivates accessible bill and goal support, not a diagnosis or
        assumption about any individual's spending, preferences, ability, or motivation. Never infer dopamine,
        impulsivity, shame, executive capacity, or a medical condition from a merchant, timestamp or small purchase.
        Distinguish recorded data, arithmetic, hypotheses, and official guidance. No fabricated citations,
        guaranteed outcomes, unconfirmed cash, transfers or individualized securities/tax recommendations.
    """.trimIndent()
}
