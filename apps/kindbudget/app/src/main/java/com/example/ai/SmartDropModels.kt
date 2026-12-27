package com.example.ai

import com.example.data.MoodTag
import com.example.data.TransactionEntryType
import java.util.UUID

data class SmartDropExpenseDraft(
    val id: String = UUID.randomUUID().toString(),
    val title: String,
    val amountCents: Long,
    val categoryName: String,
    val moodTag: MoodTag,
    val occurredDateIso: String? = null,
    val occurredAtMillis: Long = System.currentTimeMillis(),
    val note: String? = null,
    val entryType: TransactionEntryType = TransactionEntryType.EXPENSE,
    val isPreTaxIncome: Boolean = false,
    val isTaxDeductible: Boolean = false,
    val taxCategory: String? = null,
    val isLikelyDuplicate: Boolean = false,
    val selected: Boolean = !isLikelyDuplicate
)

data class SmartDropBillDraft(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val amountCents: Long,
    val dueDayOfMonth: Long,
    val isFreeTrial: Boolean = false,
    val trialDaysFromNow: Int? = null,
    val isLikelyDuplicate: Boolean = false,
    val selected: Boolean = !isLikelyDuplicate
)

data class SmartDropSavingsDraft(
    val id: String = UUID.randomUUID().toString(),
    val jarName: String,
    val amountCents: Long,
    val targetAmountCents: Long? = null,
    val isNewJar: Boolean = false,
    val matchedGoalId: String? = null,
    val note: String? = null,
    val selected: Boolean = true
)

data class SmartDropDebtDraft(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val amountCents: Long,
    val aprBasisPoints: Long = 0L,
    val minimumPaymentCents: Long = 0L,
    val dueDayOfMonth: Long = 15L,
    val isPaymentOnExisting: Boolean = false,
    val matchedDebtId: String? = null,
    val selected: Boolean = true
)

data class SmartDropBucketDraft(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val iconKey: String = "wallet",
    val monthlyLimitCents: Long,
    val selected: Boolean = true
)

data class SmartDropIncomeDraft(
    val sourceLabel: String,
    val monthlyAmountCents: Long,
    val selected: Boolean = true
)

data class SmartDropPlan(
    val sourceSummary: String,
    val warmSummary: String,
    val expenses: List<SmartDropExpenseDraft> = emptyList(),
    val bills: List<SmartDropBillDraft> = emptyList(),
    val savings: List<SmartDropSavingsDraft> = emptyList(),
    val debts: List<SmartDropDebtDraft> = emptyList(),
    val suggestedBuckets: List<SmartDropBucketDraft> = emptyList(),
    val incomeUpdate: SmartDropIncomeDraft? = null,
    val operationId: String = UUID.randomUUID().toString()
) {
    val totalDiscoveredCount: Int
        get() = expenses.size + bills.size + savings.size + debts.size + suggestedBuckets.size +
            (if (incomeUpdate != null) 1 else 0)

    val selectedCount: Int
        get() = expenses.count { it.selected } +
            bills.count { it.selected } +
            savings.count { it.selected } +
            debts.count { it.selected } +
            suggestedBuckets.count { it.selected } +
            (if (incomeUpdate?.selected == true) 1 else 0)

    val duplicateCount: Int
        get() = expenses.count { it.isLikelyDuplicate } + bills.count { it.isLikelyDuplicate }

    val destinationAreaCount: Int
        get() = listOf(
            expenses.any { it.selected },
            bills.any { it.selected },
            savings.any { it.selected },
            debts.any { it.selected },
            suggestedBuckets.any { it.selected },
            incomeUpdate?.selected == true
        ).count { it }
}

data class SmartDropApplySummary(
    val expensesAdded: Int,
    val billsAdded: Int,
    val savingsUpdated: Int,
    val debtsUpdated: Int,
    val bucketsCreated: Int,
    val incomeUpdated: Boolean,
    val totalTokensEarned: Long,
    val failedCount: Int = 0,
    val failureMessage: String? = null
) {
    val totalItemsApplied: Int
        get() = expensesAdded + billsAdded + savingsUpdated + debtsUpdated + bucketsCreated +
            (if (incomeUpdated) 1 else 0)

    fun buildBreakdownLine(): String {
        val parts = buildList {
            if (expensesAdded > 0) add("$expensesAdded ${if (expensesAdded == 1) "expense" else "expenses"}")
            if (billsAdded > 0) add("$billsAdded Radar ${if (billsAdded == 1) "bill" else "bills"}")
            if (savingsUpdated > 0) add("$savingsUpdated savings ${if (savingsUpdated == 1) "jar" else "jars"}")
            if (debtsUpdated > 0) add("$debtsUpdated debt ${if (debtsUpdated == 1) "update" else "updates"}")
            if (bucketsCreated > 0) add("$bucketsCreated new ${if (bucketsCreated == 1) "bucket" else "buckets"}")
            if (incomeUpdated) add("monthly income")
        }
        return if (parts.isEmpty()) "Everything synced calmly" else parts.joinToString(" • ")
    }
}
