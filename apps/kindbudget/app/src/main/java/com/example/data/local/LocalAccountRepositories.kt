package com.example.data.local

import com.example.data.CashAccount
import com.example.data.CashAccountStore
import com.example.data.CashAccountType
import com.example.data.FinancialSnapshot
import com.example.data.MoodTag
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.RecurringRuleStore
import com.example.data.SpendTransaction
import com.example.data.TransactionEntryType
import com.example.data.localDayOfMonth
import com.example.finance.BudgetMoney
import com.google.firebase.Timestamp
import java.util.Date
import java.util.UUID
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONObject

private fun localTimestamp(nowMillis: Long): Timestamp = Timestamp(Date(nowMillis))

private fun decodeAccount(document: LocalDocumentEntity): CashAccount =
    LocalFinanceSerialization.decodeCashAccount(JSONObject(document.payloadJson))

private fun decodeRule(document: LocalDocumentEntity): RecurringRule =
    LocalFinanceSerialization.decodeRecurringRule(JSONObject(document.payloadJson))

private fun decodeTransaction(document: LocalDocumentEntity): SpendTransaction =
    LocalFinanceSerialization.decodeTransaction(JSONObject(document.payloadJson))

/** Room-backed account backend preserving the Firestore account invariants without requiring cloud sign-in. */
class LocalCashAccountRepository(
    private val store: LocalFinanceStore,
    private val ownerId: String,
) : CashAccountStore {
    override fun observeAccounts(userId: String): Flow<List<CashAccount>> =
        observeAccountsSnapshot(userId).map { it.value }

    override fun observeAccountsSnapshot(userId: String): Flow<FinancialSnapshot<List<CashAccount>>> {
        require(userId == ownerId) { "Account changed." }
        return store.observeDocuments(ownerId, LocalFinanceCollections.CASH_ACCOUNTS).map { documents ->
            FinancialSnapshot(
                documents.map(::decodeAccount).sortedWith(
                    compareBy<CashAccount> { it.createdAt?.toDate()?.time ?: 0L }.thenBy { it.id }
                ),
                fromCache = false,
                pendingWrites = false,
            )
        }
    }

    override suspend fun addAccount(
        name: String,
        type: CashAccountType,
        balance: Double,
        creditLimit: Double,
        defaultAccount: Boolean,
    ): String {
        val cleanName = name.trim().take(60)
        require(cleanName.isNotEmpty()) { "Account name cannot be empty." }
        val balanceCents = BudgetMoney.exactSignedCents(balance)
        require(kotlin.math.abs(balanceCents) <= 1_000_000_000L) { "Account balance is too large." }
        val limitCents = BudgetMoney.nonNegativeCents(creditLimit)
        require(limitCents <= 1_000_000_000L) { "Credit limit is too large." }
        val nowMillis = System.currentTimeMillis()
        val id = LocalFinanceStore.newDocumentId()
        val account = CashAccount(
            id = id,
            userId = ownerId,
            name = cleanName,
            accountType = type.name,
            balance = BudgetMoney.dollars(balanceCents),
            creditLimit = BudgetMoney.dollars(limitCents),
            defaultAccount = defaultAccount,
            lastReconciledAtMillis = nowMillis,
            createdAt = localTimestamp(nowMillis),
            updatedAt = localTimestamp(nowMillis),
        )
        store.upsert(ownerId, listOf(LocalDocumentWrite(
            LocalFinanceCollections.CASH_ACCOUNTS,
            id,
            LocalFinanceSerialization.encodeCashAccount(account),
        )), nowMillis)
        return id
    }

    override suspend fun reconcileBalance(accountId: String, actualBalance: Double): Double =
        store.transact(ownerId) { tx ->
            val document = tx.getDocument(LocalFinanceCollections.CASH_ACCOUNTS, accountId)
                ?: throw IllegalStateException("Account no longer exists.")
            val account = decodeAccount(document)
            val previousCents = BudgetMoney.signedCents(account.balance)
            val actualCents = BudgetMoney.exactSignedCents(actualBalance)
            require(kotlin.math.abs(actualCents) <= 1_000_000_000L) { "Account balance is too large." }
            val nowMillis = System.currentTimeMillis()
            tx.upsertDocument(
                LocalFinanceCollections.CASH_ACCOUNTS,
                accountId,
                LocalFinanceSerialization.encodeCashAccount(account.copy(
                    balance = BudgetMoney.dollars(actualCents),
                    lastReconciledAtMillis = nowMillis,
                    updatedAt = localTimestamp(nowMillis),
                )),
            )
            BudgetMoney.dollars(actualCents - previousCents)
        }

    override suspend fun recordCreditCardPayment(
        fromLiquidAccountId: String,
        toCreditCardId: String,
        amount: Double,
        operationId: String?,
        rewardTokens: Long,
    ): String {
        val paymentCents = BudgetMoney.positiveCents(amount)
        require(paymentCents <= 1_000_000_000L) { "Payment is too large." }
        val cleanOperationId = operationId?.trim()?.takeIf { it.isNotEmpty() }
        require(cleanOperationId == null || cleanOperationId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid payment operation." }
        require(rewardTokens in 0..1_000L) { "Invalid reward." }
        val transactionId = cleanOperationId?.let {
            "cardpay_" + UUID.nameUUIDFromBytes(it.toByteArray(Charsets.UTF_8)).toString()
        } ?: LocalFinanceStore.newDocumentId()
        return store.transact(ownerId) { tx ->
            tx.getDocument(LocalFinanceCollections.TRANSACTIONS, transactionId)?.let { existingDocument ->
                val existing = decodeTransaction(existingDocument)
                val samePayment = existing.transferToAccountId == toCreditCardId &&
                    existing.accountId == fromLiquidAccountId &&
                    existing.entryType == TransactionEntryType.TRANSFER.name &&
                    runCatching { BudgetMoney.cents(existing.amount) }.getOrNull() == paymentCents &&
                    existing.accountBalanceDeltaCents == -paymentCents
                require(samePayment) { "A different card payment already uses this operation. Start a new reviewed payment." }
                return@transact transactionId
            }
            val fromDocument = tx.getDocument(LocalFinanceCollections.CASH_ACCOUNTS, fromLiquidAccountId)
            val cardDocument = tx.getDocument(LocalFinanceCollections.CASH_ACCOUNTS, toCreditCardId)
            if (fromDocument == null || cardDocument == null) {
                throw IllegalStateException("Select both a chequing account and a credit card.")
            }
            val from = decodeAccount(fromDocument)
            val card = decodeAccount(cardDocument)
            if (!from.parsedType().isLiquidSpendingCash || card.parsedType() != CashAccountType.CREDIT_CARD) {
                throw IllegalStateException("Choose a chequing or cash account and a credit card.")
            }
            val fromCents = BudgetMoney.signedCents(from.balance)
            val cardCents = BudgetMoney.signedCents(card.balance)
            if (cardCents <= 0L) {
                throw IllegalStateException("This credit card already has no balance owed. Confirm the balance before recording another payment.")
            }
            val nowMillis = System.currentTimeMillis()
            tx.upsertDocument(
                LocalFinanceCollections.CASH_ACCOUNTS,
                from.id,
                LocalFinanceSerialization.encodeCashAccount(from.copy(
                    balance = BudgetMoney.dollars(fromCents - paymentCents),
                    updatedAt = localTimestamp(nowMillis),
                )),
            )
            tx.upsertDocument(
                LocalFinanceCollections.CASH_ACCOUNTS,
                card.id,
                LocalFinanceSerialization.encodeCashAccount(card.copy(
                    balance = BudgetMoney.dollars(cardCents - paymentCents),
                    updatedAt = localTimestamp(nowMillis),
                )),
            )
            if (rewardTokens > 0L) {
                val profileDocument = tx.getDocument(LocalFinanceCollections.PROFILE, ownerId)
                    ?: throw IllegalStateException("Profile not ready.")
                val profile = LocalFinanceSerialization.decodeProfile(JSONObject(profileDocument.payloadJson))
                require(profile.sparkTokens in 0..(1_000_000_000L - rewardTokens) &&
                    profile.totalTokensEarned in 0..(1_000_000_000L - rewardTokens)) { "Invalid reward balance." }
                tx.upsertDocument(
                    LocalFinanceCollections.PROFILE,
                    ownerId,
                    LocalFinanceSerialization.encodeProfile(profile.copy(
                        sparkTokens = profile.sparkTokens + rewardTokens,
                        totalTokensEarned = profile.totalTokensEarned + rewardTokens,
                        updatedAt = localTimestamp(nowMillis),
                    )),
                )
            }
            val payment = SpendTransaction(
                id = transactionId,
                userId = ownerId,
                title = "Card payment: ${card.name.ifBlank { "Credit Card" }}".take(80),
                amount = BudgetMoney.dollars(paymentCents),
                categoryId = "transfer",
                categoryName = "Transfer",
                moodTag = MoodTag.PLANNED.name,
                note = "Paid ${card.name.ifBlank { "Credit Card" }} from ${from.name.ifBlank { "Account" }}".take(200),
                occurredAtMillis = nowMillis,
                entryType = TransactionEntryType.TRANSFER.name,
                isPreTaxIncome = false,
                isTaxDeductible = false,
                accountId = fromLiquidAccountId,
                accountBalanceDeltaCents = -paymentCents,
                transferToAccountId = toCreditCardId,
                createdAt = localTimestamp(nowMillis),
                updatedAt = localTimestamp(nowMillis),
            )
            tx.upsertDocument(
                LocalFinanceCollections.TRANSACTIONS,
                transactionId,
                LocalFinanceSerialization.encodeTransaction(payment),
            )
            transactionId
        }
    }

    override suspend fun reverseCreditCardPayment(paymentTransactionId: String) {
        require(paymentTransactionId.matches(Regex("[a-zA-Z0-9_-]{1,128}"))) { "Invalid payment record." }
        store.transact(ownerId) { tx ->
            val paymentDocument = tx.getDocument(LocalFinanceCollections.TRANSACTIONS, paymentTransactionId)
            require(paymentDocument != null) { "That card payment was already removed or changed. Review activity." }
            val payment = decodeTransaction(paymentDocument)
            val fromId = payment.accountId
            val cardId = payment.transferToAccountId
            require(!fromId.isNullOrBlank() && !cardId.isNullOrBlank() &&
                payment.entryType == TransactionEntryType.TRANSFER.name) {
                "That payment is missing its account linkage and cannot be safely reversed."
            }
            val amountCents = BudgetMoney.positiveCents(payment.amount)
            require(payment.accountBalanceDeltaCents == -amountCents) {
                "That payment was changed. Review activity instead of reversing it."
            }
            val fromDocument = tx.getDocument(LocalFinanceCollections.CASH_ACCOUNTS, fromId)
            val cardDocument = tx.getDocument(LocalFinanceCollections.CASH_ACCOUNTS, cardId)
            require(fromDocument != null && cardDocument != null) {
                "An account was removed. Reconcile it manually instead of reversing."
            }
            val from = decodeAccount(fromDocument)
            val card = decodeAccount(cardDocument)
            require(from.parsedType().isLiquidSpendingCash && card.parsedType() == CashAccountType.CREDIT_CARD) {
                "Account types changed. Review activity instead of reversing."
            }
            val nowMillis = System.currentTimeMillis()
            tx.upsertDocument(
                LocalFinanceCollections.CASH_ACCOUNTS,
                from.id,
                LocalFinanceSerialization.encodeCashAccount(from.copy(
                    balance = BudgetMoney.dollars(BudgetMoney.signedCents(from.balance) + amountCents),
                    updatedAt = localTimestamp(nowMillis),
                )),
            )
            tx.upsertDocument(
                LocalFinanceCollections.CASH_ACCOUNTS,
                card.id,
                LocalFinanceSerialization.encodeCashAccount(card.copy(
                    balance = BudgetMoney.dollars(BudgetMoney.signedCents(card.balance) + amountCents),
                    updatedAt = localTimestamp(nowMillis),
                )),
            )
            tx.deleteDocument(LocalFinanceCollections.TRANSACTIONS, paymentTransactionId)
        }
    }

    override suspend fun deleteAccount(accountId: String, linkedRecurringRuleIds: List<String>) {
        require(linkedRecurringRuleIds.size <= 450) { "Too many schedules are linked to this account." }
        store.transact(ownerId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.CASH_ACCOUNTS, accountId)
            linkedRecurringRuleIds.distinct().forEach { ruleId ->
                tx.deleteDocument(LocalFinanceCollections.RECURRING_RULES, ruleId)
            }
        }
    }
}

/** Room-backed recurring-schedule backend; actual transaction logging stays in the core repository invariant path. */
class LocalRecurringRuleRepository(
    private val store: LocalFinanceStore,
    private val ownerId: String,
) : RecurringRuleStore {
    override fun observeRules(userId: String): Flow<List<RecurringRule>> =
        observeRulesSnapshot(userId).map { it.value }

    override fun observeRulesSnapshot(userId: String): Flow<FinancialSnapshot<List<RecurringRule>>> {
        require(userId == ownerId) { "Account changed." }
        return store.observeDocuments(ownerId, LocalFinanceCollections.RECURRING_RULES).map { documents ->
            FinancialSnapshot(
                documents.map(::decodeRule).sortedWith(compareBy<RecurringRule> { it.nextDueAtMillis }.thenBy { it.id }),
                fromCache = false,
                pendingWrites = false,
            )
        }
    }

    override suspend fun getRulesOnce(userId: String): List<RecurringRule> {
        require(userId == ownerId) { "Account changed." }
        var rules: List<RecurringRule> = emptyList()
        store.transact(ownerId) { tx ->
            rules = tx.listDocuments(LocalFinanceCollections.RECURRING_RULES)
                .map(::decodeRule)
                .sortedWith(compareBy<RecurringRule> { it.nextDueAtMillis }.thenBy { it.id })
        }
        return rules
    }

    override suspend fun addRule(
        title: String,
        amount: Double,
        entryType: TransactionEntryType,
        categoryId: String,
        categoryName: String,
        accountId: String,
        cadence: RecurringCadence,
        nextDueAtMillis: Long,
        autoLogEnabled: Boolean,
    ): String {
        val cleanTitle = title.trim().take(80)
        require(cleanTitle.isNotEmpty()) { "Schedule title cannot be empty." }
        val amountCents = BudgetMoney.positiveCents(amount)
        require(amountCents <= 100_000_000L) { "Amount must be $1,000,000 or less." }
        val nowMillis = System.currentTimeMillis()
        val id = LocalFinanceStore.newDocumentId()
        val rule = RecurringRule(
            id = id,
            userId = ownerId,
            title = cleanTitle,
            amount = BudgetMoney.dollars(amountCents),
            entryType = entryType.name,
            categoryId = categoryId.ifBlank { "general" }.take(128),
            categoryName = categoryName.ifBlank { "General" }.take(40),
            accountId = accountId.take(128),
            cadence = cadence.name,
            nextDueAtMillis = nextDueAtMillis.coerceAtLeast(1L),
            anchorDayOfMonth = localDayOfMonth(nextDueAtMillis),
            autoLogEnabled = autoLogEnabled,
            active = true,
            lastLoggedPeriodKey = "",
            createdAt = localTimestamp(nowMillis),
            updatedAt = localTimestamp(nowMillis),
        )
        store.upsert(ownerId, listOf(LocalDocumentWrite(
            LocalFinanceCollections.RECURRING_RULES,
            id,
            LocalFinanceSerialization.encodeRecurringRule(rule),
        )), nowMillis)
        return id
    }

    override suspend fun skipNextOccurrence(ruleId: String, nextDueAtMillis: Long) {
        updateRule(ruleId) { rule, nowMillis ->
            rule.copy(nextDueAtMillis = nextDueAtMillis.coerceAtLeast(1L), updatedAt = localTimestamp(nowMillis))
        }
    }

    override suspend fun setAutoLogEnabled(ruleId: String, enabled: Boolean) {
        updateRule(ruleId) { rule, nowMillis ->
            rule.copy(autoLogEnabled = enabled, updatedAt = localTimestamp(nowMillis))
        }
    }

    override suspend fun deleteRule(ruleId: String) {
        store.transact(ownerId) { tx ->
            tx.deleteDocument(LocalFinanceCollections.RECURRING_RULES, ruleId)
        }
    }

    private suspend fun updateRule(ruleId: String, update: (RecurringRule, Long) -> RecurringRule) {
        store.transact(ownerId) { tx ->
            val document = tx.getDocument(LocalFinanceCollections.RECURRING_RULES, ruleId)
                ?: throw IllegalStateException("Schedule no longer exists.")
            val nowMillis = System.currentTimeMillis()
            val updated = update(decodeRule(document), nowMillis)
            tx.upsertDocument(
                LocalFinanceCollections.RECURRING_RULES,
                ruleId,
                LocalFinanceSerialization.encodeRecurringRule(updated),
            )
        }
    }
}
