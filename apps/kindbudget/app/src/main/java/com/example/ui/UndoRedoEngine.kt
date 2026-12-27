package com.example.ui

import com.example.data.BudgetCategory
import com.example.data.CoachActionReceipt
import com.example.data.CoachConfirmation
import com.example.data.DebtItem
import com.example.data.ImpulseItem
import com.example.data.MoodTag
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.SubscriptionReminder
import com.example.data.TransactionEntryType
import java.util.UUID

/**
 * Actionable snackbar event supporting 1-tap Undo or Redo right from the bottom toast.
 */
data class SnackbarEvent(
    val id: String = UUID.randomUUID().toString(),
    val message: String,
    val actionLabel: String? = null,
    val actionType: SnackbarActionType = SnackbarActionType.NONE
)

enum class SnackbarActionType {
    NONE,
    UNDO,
    REDO
}

/**
 * Represents any reversible user mutation in KindBudget so nothing is ever lost by an accidental tap.
 */
data class UndoRecord(
    val id: String = UUID.randomUUID().toString(),
    val label: String,
    val timestampMillis: Long = System.currentTimeMillis(),
    val action: UndoAction
)

sealed interface UndoAction {
    data class CoachConfirmed(val confirmation: CoachConfirmation, val receipt: CoachActionReceipt) : UndoAction

    data class TransactionCreated(
        val transactionId: String,
        val snapshot: SpendTransaction
    ) : UndoAction

    data class TransactionDeleted(
        val snapshot: SpendTransaction
    ) : UndoAction

    data class TransactionsBulkDeleted(
        val snapshots: List<SpendTransaction>
    ) : UndoAction

    data class TransactionsBatchCreated(
        val items: List<Pair<String, SpendTransaction>>
    ) : UndoAction

    data class TransactionUpdated(
        val transactionId: String,
        val before: SpendTransaction,
        val after: SpendTransaction
    ) : UndoAction

    data class TransactionsBulkUpdated(
        val beforeList: List<SpendTransaction>,
        val afterList: List<SpendTransaction>
    ) : UndoAction

    data class BucketCreated(
        val bucketId: String,
        val snapshot: BudgetCategory
    ) : UndoAction

    data class BucketDeleted(
        val snapshot: BudgetCategory
    ) : UndoAction

    data class BucketLimitChanged(
        val bucketId: String,
        val bucketName: String,
        val oldLimitCents: Long,
        val newLimitCents: Long
    ) : UndoAction

    data class BucketTransfer(
        val fromBucket: BudgetCategory,
        val toBucket: BudgetCategory,
        val amountCents: Long
    ) : UndoAction

    data class SavingsGoalCreated(
        val goalId: String,
        val snapshot: SavingsGoal
    ) : UndoAction

    data class SavingsGoalDeleted(
        val snapshot: SavingsGoal
    ) : UndoAction

    data class SavingsContributed(
        val goal: SavingsGoal,
        val amountCents: Long
    ) : UndoAction

    data class DebtCreated(
        val debtId: String,
        val snapshot: DebtItem
    ) : UndoAction

    data class DebtDeleted(
        val snapshot: DebtItem
    ) : UndoAction

    data class DebtPaymentLogged(
        val debt: DebtItem,
        val paymentAmountCents: Long,
        val fromAccountId: String? = null,
        val budgetCategoryId: String? = null,
        val budgetCategoryName: String? = null,
        val createdTransactionId: String? = null,
        val previousLastPaidMonthKey: String = "",
        val balanceReductionAmountCents: Long? = null
    ) : UndoAction

    data class ReminderHandledToggled(
        val reminderId: String,
        val reminderName: String,
        val previousHandled: Boolean,
        val newHandled: Boolean,
        val createdExpenseId: String? = null,
        val createdExpenseSnapshot: SpendTransaction? = null
    ) : UndoAction

    data class ReminderDeleted(
        val snapshot: SubscriptionReminder
    ) : UndoAction

    data class ImpulseDeleted(
        val snapshot: ImpulseItem
    ) : UndoAction
}
