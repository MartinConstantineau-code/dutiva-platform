package com.example.data

import android.util.Log
import com.example.finance.BudgetMoney
import com.google.firebase.Firebase
import com.google.firebase.auth.auth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.MetadataChanges
import com.google.firebase.firestore.Query
import com.google.firebase.firestore.snapshots
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await

interface CashAccountStore {
    fun observeAccounts(userId: String): Flow<List<CashAccount>>
    fun observeAccountsSnapshot(userId: String): Flow<FinancialSnapshot<List<CashAccount>>>
    suspend fun addAccount(
        name: String,
        type: CashAccountType,
        balance: Double,
        creditLimit: Double = 0.0,
        defaultAccount: Boolean = false
    ): String
    suspend fun reconcileBalance(accountId: String, actualBalance: Double): Double
    suspend fun recordCreditCardPayment(
        fromLiquidAccountId: String,
        toCreditCardId: String,
        amount: Double,
        operationId: String? = null,
        rewardTokens: Long = 0L
    ): String
    suspend fun reverseCreditCardPayment(paymentTransactionId: String)
    suspend fun deleteAccount(accountId: String, linkedRecurringRuleIds: List<String> = emptyList())
}

/**
 * Standalone Firestore repository for real user accounts (Chequing, Credit Card, Savings, Cash)
 * under `/users/{userId}/cashAccounts/{accountId}`.
 */
class CashAccountRepository(private val db: FirebaseFirestore) : CashAccountStore {

    private fun requireUserId(): String =
        Firebase.auth.currentUser?.uid
            ?: throw IllegalStateException("Please sign in with Google to manage your accounts.")

    private fun accountsCollection(userId: String) =
        db.collection("users").document(userId).collection("cashAccounts")

    override fun observeAccounts(userId: String): Flow<List<CashAccount>> = observeAccountsSnapshot(userId).map { it.value }

    override fun observeAccountsSnapshot(userId: String): Flow<FinancialSnapshot<List<CashAccount>>> =
        accountsCollection(userId)
            .orderBy("createdAt", Query.Direction.ASCENDING)
            .snapshots(MetadataChanges.INCLUDE)
            .map { snapshot ->
                val value = snapshot.documents.mapNotNull { doc ->
                    doc.toObject(CashAccount::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
                }
                FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
            }
            .catch { error ->
                Log.w(TAG, "Cash accounts stream paused: " + error.javaClass.simpleName)
                emit(FinancialSnapshot(emptyList(), true, false))
            }

    override suspend fun addAccount(
        name: String,
        type: CashAccountType,
        balance: Double,
        creditLimit: Double,
        defaultAccount: Boolean
    ): String {
        val uid = requireUserId()
        val cleanName = name.trim().take(60)
        require(cleanName.isNotEmpty()) { "Account name cannot be empty." }
        val balanceCents = BudgetMoney.exactSignedCents(balance)
        require(kotlin.math.abs(balanceCents) <= 1_000_000_000L) { "Account balance is too large." }
        val limitCents = BudgetMoney.nonNegativeCents(creditLimit)
        require(limitCents <= 1_000_000_000L) { "Credit limit is too large." }
        val safeBalance = BudgetMoney.dollars(balanceCents)
        val safeLimit = BudgetMoney.dollars(limitCents)
        val docRef = accountsCollection(uid).document()
        val nowMillis = System.currentTimeMillis()
        try {
            docRef.set(
                hashMapOf(
                    "userId" to uid,
                    "name" to cleanName,
                    "accountType" to type.name,
                    "balance" to safeBalance,
                    "creditLimit" to safeLimit,
                    "defaultAccount" to defaultAccount,
                    "lastReconciledAtMillis" to nowMillis,
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            return docRef.id
        } catch (e: Exception) {
            throw handleFirestoreError(e, "addAccount")
        }
    }

    /**
     * Reconciles an account to [actualBalance] inside a transaction and returns the delta
     * (`actualBalance - previousBalance`) so the caller can optionally record an adjustment entry.
     */
    override suspend fun reconcileBalance(accountId: String, actualBalance: Double): Double {
        val uid = requireUserId()
        val ref = accountsCollection(uid).document(accountId)
        val nowMillis = System.currentTimeMillis()
        try {
            return db.runTransaction { tx ->
                val snap = tx.get(ref)
                if (!snap.exists()) throw IllegalStateException("Account no longer exists.")
                val previousCents = BudgetMoney.signedCents(snap.getDouble("balance") ?: 0.0)
                val actualCents = BudgetMoney.exactSignedCents(actualBalance)
                require(kotlin.math.abs(actualCents) <= 1_000_000_000L) { "Account balance is too large." }
                val clamped = BudgetMoney.dollars(actualCents)
                tx.update(
                    ref,
                    mapOf(
                        "balance" to clamped,
                        "lastReconciledAtMillis" to nowMillis,
                        "updatedAt" to FieldValue.serverTimestamp()
                    )
                )
                BudgetMoney.dollars(actualCents - previousCents)
            }.await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "reconcileBalance")
        }
    }

    /**
     * Records a credit card payment from a liquid chequing/cash account to a credit card account
     * inside a single Firestore transaction so both balances stay in sync atomically.
     */
    override suspend fun recordCreditCardPayment(
        fromLiquidAccountId: String,
        toCreditCardId: String,
        amount: Double,
        operationId: String?,
        rewardTokens: Long
    ): String {
        val uid = requireUserId()
        val paymentCents = BudgetMoney.positiveCents(amount)
        require(paymentCents <= 1_000_000_000L) { "Payment is too large." }
        val fromRef = accountsCollection(uid).document(fromLiquidAccountId)
        val toRef = accountsCollection(uid).document(toCreditCardId)
        val cleanOperationId = operationId?.trim()?.takeIf { it.isNotEmpty() }
        require(cleanOperationId == null || cleanOperationId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid payment operation." }
        require(rewardTokens in 0..1_000L) { "Invalid reward." }
        val transactions = db.collection("users").document(uid).collection("transactions")
        val txRef = if (cleanOperationId != null) {
            transactions.document("cardpay_" + java.util.UUID.nameUUIDFromBytes(cleanOperationId.toByteArray(Charsets.UTF_8)))
        } else transactions.document()
        try {
            return db.runTransaction { tx ->
                val priorPayment = tx.get(txRef)
                if (priorPayment.exists()) {
                    val samePayment = priorPayment.getString("transferToAccountId") == toCreditCardId &&
                        priorPayment.getString("accountId") == fromLiquidAccountId &&
                        priorPayment.getString("entryType") == TransactionEntryType.TRANSFER.name &&
                        runCatching { BudgetMoney.cents(requireNotNull(priorPayment.getDouble("amount"))) }.getOrNull() == paymentCents &&
                        priorPayment.getLong("accountBalanceDeltaCents") == -paymentCents
                    require(samePayment) { "A different card payment already uses this operation. Start a new reviewed payment." }
                    return@runTransaction txRef.id
                }
                val fromSnap = tx.get(fromRef)
                val toSnap = tx.get(toRef)
                if (!fromSnap.exists() || !toSnap.exists()) {
                    throw IllegalStateException("Select both a chequing account and a credit card.")
                }
                val fromType = CashAccountType.fromRaw(fromSnap.getString("accountType"))
                val toType = CashAccountType.fromRaw(toSnap.getString("accountType"))
                if (!fromType.isLiquidSpendingCash || toType != CashAccountType.CREDIT_CARD) {
                    throw IllegalStateException("Choose a chequing or cash account and a credit card.")
                }
                val fromCents = BudgetMoney.signedCents(fromSnap.getDouble("balance") ?: 0.0)
                val cardCents = BudgetMoney.signedCents(toSnap.getDouble("balance") ?: 0.0)
                if (cardCents <= 0L) {
                    throw IllegalStateException("This credit card already has no balance owed. Confirm the balance before recording another payment.")
                }
                val nextFromCents = fromCents - paymentCents
                val nextCardCents = cardCents - paymentCents
                val fromName = fromSnap.getString("name")?.trim().orEmpty().ifBlank { "Account" }
                val toName = toSnap.getString("name")?.trim().orEmpty().ifBlank { "Credit Card" }
                val profileSnapshot = if (rewardTokens > 0L) tx.get(db.collection("users").document(uid)) else null
                val nowMillis = System.currentTimeMillis()
                tx.update(
                    fromRef,
                    mapOf(
                        "balance" to BudgetMoney.dollars(nextFromCents),
                        "updatedAt" to FieldValue.serverTimestamp()
                    )
                )
                tx.update(
                    toRef,
                    mapOf(
                        "balance" to BudgetMoney.dollars(nextCardCents),
                        "updatedAt" to FieldValue.serverTimestamp()
                    )
                )
                if (rewardTokens > 0L) {
                    require(profileSnapshot?.exists() == true) { "Profile not ready." }
                    val currentTokens = profileSnapshot.getLong("sparkTokens") ?: 0L
                    val currentEarned = profileSnapshot.getLong("totalTokensEarned") ?: 0L
                    require(currentTokens >= 0L && currentEarned >= 0L &&
                        currentTokens <= 1_000_000_000L - rewardTokens &&
                        currentEarned <= 1_000_000_000L - rewardTokens) { "Invalid reward balance." }
                    tx.update(db.collection("users").document(uid), mapOf(
                        "sparkTokens" to currentTokens + rewardTokens,
                        "totalTokensEarned" to currentEarned + rewardTokens,
                        "updatedAt" to FieldValue.serverTimestamp()
                    ))
                }
                tx.set(
                    txRef,
                    mapOf(
                        "userId" to uid,
                        "title" to "Card payment: $toName".take(80),
                        "amount" to BudgetMoney.dollars(paymentCents),
                        "categoryId" to "transfer",
                        "categoryName" to "Transfer",
                        "moodTag" to MoodTag.PLANNED.name,
                        "note" to "Paid $toName from $fromName".take(200),
                        "occurredAtMillis" to nowMillis,
                        "entryType" to TransactionEntryType.TRANSFER.name,
                        "isPreTaxIncome" to false,
                        "isTaxDeductible" to false,
                        "accountId" to fromLiquidAccountId,
                        "accountBalanceDeltaCents" to -paymentCents,
                        "transferToAccountId" to toCreditCardId,
                        "createdAt" to FieldValue.serverTimestamp(),
                        "updatedAt" to FieldValue.serverTimestamp()
                    )
                )
                txRef.id
            }.await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "recordCreditCardPayment")
        }
    }

    /** Atomically reverses a tracked card payment only while its exact ledger row remains intact. */
    override suspend fun reverseCreditCardPayment(paymentTransactionId: String) {
        val uid = requireUserId()
        require(paymentTransactionId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid payment record." }
        val transactions = db.collection("users").document(uid).collection("transactions")
        val paymentRef = transactions.document(paymentTransactionId)
        try {
            db.runTransaction { tx ->
                val payment = tx.get(paymentRef)
                require(payment.exists()) { "That card payment was already removed or changed. Review activity." }
                val fromId = payment.getString("accountId")
                val cardId = payment.getString("transferToAccountId")
                require(!fromId.isNullOrBlank() && !cardId.isNullOrBlank() &&
                    payment.getString("entryType") == TransactionEntryType.TRANSFER.name) {
                    "That payment is missing its account linkage and cannot be safely reversed."
                }
                val amountCents = BudgetMoney.positiveCents(payment.getDouble("amount") ?: 0.0)
                require(payment.getLong("accountBalanceDeltaCents") == -amountCents) {
                    "That payment was changed. Review activity instead of reversing it."
                }
                val fromRef = accountsCollection(uid).document(fromId)
                val cardRef = accountsCollection(uid).document(cardId)
                val fromSnap = tx.get(fromRef)
                val cardSnap = tx.get(cardRef)
                require(fromSnap.exists() && cardSnap.exists()) { "An account was removed. Reconcile it manually instead of reversing." }
                require(CashAccountType.fromRaw(fromSnap.getString("accountType")).isLiquidSpendingCash &&
                    CashAccountType.fromRaw(cardSnap.getString("accountType")) == CashAccountType.CREDIT_CARD) {
                    "Account types changed. Review activity instead of reversing."
                }
                val fromCents = BudgetMoney.signedCents(fromSnap.getDouble("balance") ?: 0.0)
                val cardCents = BudgetMoney.signedCents(cardSnap.getDouble("balance") ?: 0.0)
                tx.update(fromRef, mapOf(
                    "balance" to BudgetMoney.dollars(fromCents + amountCents),
                    "updatedAt" to FieldValue.serverTimestamp()
                ))
                tx.update(cardRef, mapOf(
                    "balance" to BudgetMoney.dollars(cardCents + amountCents),
                    "updatedAt" to FieldValue.serverTimestamp()
                ))
                tx.delete(paymentRef)
            }.await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "reverseCreditCardPayment")
        }
    }

    /**
     * Deletes an account and its recurring schedules in one batch. Historical transactions are kept:
     * once the account document is gone they remain activity records rather than balance mutations.
     */
    override suspend fun deleteAccount(accountId: String, linkedRecurringRuleIds: List<String>) {
        val uid = requireUserId()
        require(linkedRecurringRuleIds.size <= 450) { "Too many schedules are linked to this account." }
        try {
            val batch = db.batch()
            batch.delete(accountsCollection(uid).document(accountId))
            linkedRecurringRuleIds.distinct().forEach { ruleId ->
                batch.delete(db.collection("users").document(uid).collection("recurringRules").document(ruleId))
            }
            batch.commit().await()
        } catch (e: Exception) {
            throw handleFirestoreError(e, "deleteAccount")
        }
    }

    private fun handleFirestoreError(e: Exception, op: String): Exception {
        if (e is FirebaseFirestoreException) {
            Log.e(TAG, "Firestore error in $op: ${e.code}")
            return when (e.code) {
                FirebaseFirestoreException.Code.PERMISSION_DENIED ->
                    IllegalStateException("Account sync permissions are updating. Please retry in a moment.")
                FirebaseFirestoreException.Code.UNAVAILABLE ->
                    IllegalStateException("Connection paused. Your account update will retry when online.")
                else -> IllegalStateException("Could not update account right now.")
            }
        }
        return e
    }

    companion object {
        private const val TAG = "CashAccountRepository"
    }
}
