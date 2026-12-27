package com.example.data

import android.content.Context
import com.example.R
import com.example.finance.BudgetMoney
import com.example.finance.PersonalCashPlan
import com.google.firebase.firestore.MetadataChanges
import com.google.firebase.Firebase
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.auth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.Query
import com.google.firebase.firestore.Source
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.snapshots
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout

data class CoachHistorySnapshot(
    val entries: List<CoachChatEntry>,
    val fromCache: Boolean,
    val pendingIds: Set<String>
)

class KindBudgetRepository(
    private val db: FirebaseFirestore,
    private val auth: FirebaseAuth = Firebase.auth
) : KindBudgetCoreRepository {
    override suspend fun reconnect() {
        try {
            withTimeout(5_000L) {
                db.enableNetwork().await()
            }
        } catch (_: Exception) {
            // Best-effort network nudge
        }
    }
    constructor(context: Context) : this(
        FirebaseFirestore.getInstance(
            context.applicationContext.getString(R.string.firestore_database_id)
        )
    )

    override fun isSignedInAs(expectedUserId: String): Boolean = auth.currentUser?.uid == expectedUserId

    private fun requireUserId(expectedUserId: String? = null): String {
        val uid = auth.currentUser?.uid
            ?: throw IllegalStateException("User must be signed in with Google before accessing Firestore.")
        if (expectedUserId != null) {
            check(uid == expectedUserId) { "Signed-in user changed; refusing cross-user access." }
        }
        return uid
    }

    private fun milestone(current: Long, target: Long): Long {
        require(target > 0L)
        return listOf(100L, 75L, 50L, 25L).firstOrNull { current * 100 >= target * it } ?: 0L
    }

    private fun userDoc(uid: String) = db.collection("users").document(uid)

    // --- REALTIME STREAMS (User-Scoped Subcollections) ---

    override fun observeUserProfile(userId: String): Flow<FinancialSnapshot<UserProfile?>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid"
        emitAll(
            userDoc(uid)
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = if (snapshot.exists()) {
                        snapshot.toObject(
                            UserProfile::class.java,
                            DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                        )
                    } else null
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.GET, path, uid)
                    throw error
                }
        )
    }

    override fun observeBudgets(userId: String): Flow<FinancialSnapshot<List<BudgetCategory>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/budgets"
        emitAll(
            userDoc(uid).collection("budgets")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.toObjects(
                        BudgetCategory::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).sortedBy { it.name.lowercase() }
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeReminders(userId: String): Flow<FinancialSnapshot<List<SubscriptionReminder>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/reminders"
        emitAll(
            userDoc(uid).collection("reminders")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.documents.mapNotNull { doc ->
                        val parsed = doc.toObject(
                            SubscriptionReminder::class.java,
                            DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                        ) ?: return@mapNotNull null
                        val freeTrial = doc.getBoolean("isFreeTrial")
                            ?: doc.getBoolean("freeTrial")
                            ?: parsed.isFreeTrial
                        parsed.copy(isFreeTrial = freeTrial)
                    }.sortedWith(compareBy<SubscriptionReminder> { it.handled }.thenBy { it.dueDayOfMonth })
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeTransactions(userId: String): Flow<FinancialSnapshot<List<SpendTransaction>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/transactions"
        emitAll(
            userDoc(uid).collection("transactions")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.documents.mapNotNull { doc ->
                        val parsed = doc.toObject(
                            SpendTransaction::class.java,
                            DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                        ) ?: return@mapNotNull null
                        val preTax = doc.getBoolean("isPreTaxIncome")
                            ?: doc.getBoolean("preTaxIncome")
                            ?: parsed.isPreTaxIncome
                        val deductible = doc.getBoolean("isTaxDeductible")
                            ?: doc.getBoolean("taxDeductible")
                            ?: parsed.isTaxDeductible
                        parsed.copy(
                            isPreTaxIncome = preTax,
                            isTaxDeductible = deductible
                        )
                    }.sortedByDescending { it.occurredAtMillis }
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeSavingsGoals(userId: String): Flow<FinancialSnapshot<List<SavingsGoal>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/savingsGoals"
        emitAll(
            userDoc(uid).collection("savingsGoals")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.toObjects(
                        SavingsGoal::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).sortedByDescending { it.progressFraction() }
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeDebts(userId: String): Flow<FinancialSnapshot<List<DebtItem>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/debts"
        emitAll(
            userDoc(uid).collection("debts")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.toObjects(
                        DebtItem::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    )
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeImpulseItems(userId: String): Flow<FinancialSnapshot<List<ImpulseItem>>> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/impulseItems"
        emitAll(
            userDoc(uid).collection("impulseItems")
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val value = snapshot.toObjects(
                        ImpulseItem::class.java,
                        DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                    ).sortedByDescending { it.startedAtMillis }
                    FinancialSnapshot(value, snapshot.metadata.isFromCache, snapshot.metadata.hasPendingWrites())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    override fun observeCoachMessages(userId: String, limit: Long): Flow<CoachHistorySnapshot> = flow {
        val uid = requireUserId(userId)
        val path = "users/$uid/coachMessages"
        emitAll(
            userDoc(uid).collection("coachMessages")
                .orderBy("sentAtMillis", Query.Direction.DESCENDING).limit(limit)
                .snapshots(MetadataChanges.INCLUDE)
                .map { snapshot ->
                    val entries = snapshot.documents.mapNotNull { doc ->
                        val parsed = doc.toObject(
                            CoachChatEntry::class.java,
                            DocumentSnapshot.ServerTimestampBehavior.ESTIMATE
                        ) ?: return@mapNotNull null
                        val fromUser = doc.getBoolean("isUser")
                            ?: doc.getBoolean("user")
                            ?: parsed.isUser
                        parsed.copy(isUser = fromUser)
                    }.sortedBy { it.sentAtMillis }
                    CoachHistorySnapshot(entries, snapshot.metadata.isFromCache,
                        snapshot.documents.filter { it.metadata.hasPendingWrites() }.map { it.id }.toSet())
                }
                .catch { error ->
                    handleStreamError(error, OperationType.LIST, path, uid)
                    throw error
                }
        )
    }

    private fun handleStreamError(
        error: Throwable,
        operationType: OperationType,
        path: String,
        uid: String
    ) {
        val firestoreError = generateSequence(error) { it.cause }
            .filterIsInstance<FirebaseFirestoreException>()
            .firstOrNull()
        if (firestoreError == null && error is CancellationException) throw error
        val exceptionToLog = firestoreError ?: (error as? Exception)
        if (exceptionToLog != null && auth.currentUser?.uid == uid) {
            handleFirestoreError(exceptionToLog, operationType, path)
        }
    }

    // --- PROFILE & REWARDS MUTATIONS ---

    override suspend fun ensureUserProfile(userId: String, displayName: String): Result<Unit> {
        val path = "users/$userId"
        return try {
            val uid = requireUserId(userId)
            val docRef = userDoc(uid)
            withTimeout(FIRESTORE_TIMEOUT_MS) { db.runTransaction { tx ->
            if (!tx.get(docRef).exists()) {
                val safeName = displayName.trim().take(60)
                val payload = mapOf(
                    "userId" to uid,
                    "displayName" to safeName,
                    "monthlyIncome" to 0.0,
                    "incomeBaselineMonthly" to 0.0,
                    "sparkTokens" to 25L,
                    "totalTokensEarned" to 25L,
                    "totalImpulseSaved" to 0.0,
                    "activeAnimation" to RewardAnimation.STARBURST.name,
                    "unlockedAnimations" to listOf(RewardAnimation.STARBURST.name),
                    "lowStimMode" to false,
                    "focusMode" to true,
                    "personalHomeMode" to "FOCUS",
                    "showRewardFeedback" to false,
                    "defaultCoolingHours" to 24L,
                    "calmPalette" to CalmPalette.SAGE.name,
                    "themeMode" to ThemeMode.SYSTEM.name,
                    "dyslexiaSpacing" to false,
                    "textScaleLevel" to 0L,
                    "hapticsEnabled" to true,
                    "onboardingCompleted" to false,
                    "freshStartMillis" to 0L,
                    "freshStartResetsNumbers" to false,
                    "paydayCadence" to PaydayCadence.MONTHLY.name,
                    "showLoggingStrip" to true,
                    "showImpulseCard" to true,
                    "showSnapshotTrio" to true,
                    "showRecentMoments" to true,
                    "showSavingsReminderCard" to true,
                    "showStreakCalendar" to true,
                    "reserveBillsInSafeToSpend" to true,
                    "recentCheckInDays" to emptyList<String>(),
                    "gentleRemindersEnabled" to false,
                    "taxAwareEnabled" to false,
                    "taxSetAsidePercent" to 25.0,
                    "canadianProvinceCode" to "",
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
                tx.set(docRef, payload)
            }
            Unit
            }.await() }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Firebase sync timed out. Please check your connection and tap Retry."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    override suspend fun updatePreferences(
        userId: String,
        monthlyIncome: Double?,
        incomeBaselineMonthly: Double?,
        lowStimMode: Boolean?,
        focusMode: Boolean?,
        defaultCoolingHours: Long?,
        calmPalette: CalmPalette?,
        themeMode: ThemeMode?,
        dyslexiaSpacing: Boolean?,
        textScaleLevel: Long?,
        hapticsEnabled: Boolean?,
        onboardingCompleted: Boolean?,
        freshStartMillis: Long?,
        freshStartResetsNumbers: Boolean?,
        paydayCadence: PaydayCadence?,
        showLoggingStrip: Boolean?,
        showImpulseCard: Boolean?,
        showSnapshotTrio: Boolean?,
        showRecentMoments: Boolean?,
        showSavingsReminderCard: Boolean?,
        showStreakCalendar: Boolean?,
        reserveBillsInSafeToSpend: Boolean?,
        recentCheckInDays: List<String>?,
        gentleRemindersEnabled: Boolean?,
        taxAwareEnabled: Boolean?,
        taxSetAsidePercent: Double?,
        canadianProvinceCode: String?,
        showRewardFeedback: Boolean?
    ): Result<Unit> {
        val path = "users/$userId"
        return try {
            val uid = requireUserId(userId)
            val updates = mutableMapOf<String, Any>(
                "updatedAt" to FieldValue.serverTimestamp()
            )
            if (monthlyIncome != null) {
                val incomeCents = BudgetMoney.nonNegativeCents(monthlyIncome)
                require(incomeCents <= 1_000_000_000L) { "Monthly budget must be between 0 and 10,000,000" }
                updates["monthlyIncome"] = BudgetMoney.dollars(incomeCents)
            }
            if (incomeBaselineMonthly != null) {
                val baselineCents = BudgetMoney.nonNegativeCents(incomeBaselineMonthly)
                require(baselineCents <= 1_000_000_000L) { "Monthly income baseline must be between 0 and 10,000,000" }
                updates["incomeBaselineMonthly"] = BudgetMoney.dollars(baselineCents)
            }
            if (lowStimMode != null) updates["lowStimMode"] = lowStimMode
            if (focusMode != null) {
                updates["focusMode"] = focusMode
                updates["personalHomeMode"] = if (focusMode) "FOCUS" else "DETAIL"
            }
            if (showRewardFeedback != null) updates["showRewardFeedback"] = showRewardFeedback
            if (defaultCoolingHours != null) {
                require(defaultCoolingHours in 1L..168L) { "Cooling hours must be between 1 and 168" }
                updates["defaultCoolingHours"] = defaultCoolingHours
            }
            if (calmPalette != null) updates["calmPalette"] = calmPalette.name
            if (themeMode != null) updates["themeMode"] = themeMode.name
            if (dyslexiaSpacing != null) updates["dyslexiaSpacing"] = dyslexiaSpacing
            if (textScaleLevel != null) {
                require(textScaleLevel in 0L..2L) { "Text scale level must be 0..2" }
                updates["textScaleLevel"] = textScaleLevel
            }
            if (hapticsEnabled != null) updates["hapticsEnabled"] = hapticsEnabled
            if (onboardingCompleted != null) updates["onboardingCompleted"] = onboardingCompleted
            if (freshStartMillis != null) {
                require(freshStartMillis >= 0L) { "Fresh start millis must be non-negative" }
                updates["freshStartMillis"] = freshStartMillis
            }
            if (freshStartResetsNumbers != null) {
                updates["freshStartResetsNumbers"] = freshStartResetsNumbers
            }
            if (paydayCadence != null) updates["paydayCadence"] = paydayCadence.name
            if (showLoggingStrip != null) updates["showLoggingStrip"] = showLoggingStrip
            if (showImpulseCard != null) updates["showImpulseCard"] = showImpulseCard
            if (showSnapshotTrio != null) updates["showSnapshotTrio"] = showSnapshotTrio
            if (showRecentMoments != null) updates["showRecentMoments"] = showRecentMoments
            if (showSavingsReminderCard != null) updates["showSavingsReminderCard"] = showSavingsReminderCard
            if (showStreakCalendar != null) updates["showStreakCalendar"] = showStreakCalendar
            if (reserveBillsInSafeToSpend != null) updates["reserveBillsInSafeToSpend"] = reserveBillsInSafeToSpend
            if (recentCheckInDays != null) {
                updates["recentCheckInDays"] = recentCheckInDays
                    .map { it.trim().take(12) }
                    .filter { it.isNotEmpty() }
                    .distinct()
                    .takeLast(35)
            }
            if (gentleRemindersEnabled != null) updates["gentleRemindersEnabled"] = gentleRemindersEnabled
            if (taxAwareEnabled != null) updates["taxAwareEnabled"] = taxAwareEnabled
            if (canadianProvinceCode != null) {
                require(canadianProvinceCode.isEmpty() || com.example.finance.CanadianProvince.fromCode(canadianProvinceCode) != null)
                updates["canadianProvinceCode"] = canadianProvinceCode
            }
            if (taxSetAsidePercent != null) {
                updates["taxSetAsidePercent"] = taxSetAsidePercent.coerceIn(0.0, 60.0)
            }
            try {
                withTimeout(FIRESTORE_TIMEOUT_MS) { userDoc(uid).update(updates).await() }
            } catch (notFound: FirebaseFirestoreException) {
                if (notFound.code == FirebaseFirestoreException.Code.NOT_FOUND) {
                    ensureUserProfile(uid, auth.currentUser?.displayName ?: "Friend").getOrThrow()
                    withTimeout(FIRESTORE_TIMEOUT_MS) { userDoc(uid).update(updates).await() }
                } else {
                    throw notFound
                }
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Saving preference timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun awardTokens(
        userId: String,
        deltaTokens: Long,
        extraImpulseSaved: Double
    ): Result<Unit> {
        val path = "users/$userId"
        return try {
            val uid = requireUserId(userId)
            require(deltaTokens >= 0L) { "Delta tokens must be non-negative" }
            require(extraImpulseSaved >= 0.0) { "Impulse saved must be non-negative" }
            val updates = mutableMapOf<String, Any>(
                "sparkTokens" to FieldValue.increment(deltaTokens),
                "totalTokensEarned" to FieldValue.increment(deltaTokens),
                "updatedAt" to FieldValue.serverTimestamp()
            )
            if (extraImpulseSaved > 0.0) {
                updates["totalImpulseSaved"] = FieldValue.increment(extraImpulseSaved)
            }
            try {
                withTimeout(FIRESTORE_TIMEOUT_MS) { userDoc(uid).update(updates).await() }
            } catch (notFound: FirebaseFirestoreException) {
                if (notFound.code == FirebaseFirestoreException.Code.NOT_FOUND) {
                    ensureUserProfile(uid, auth.currentUser?.displayName ?: "Friend").getOrThrow()
                    withTimeout(FIRESTORE_TIMEOUT_MS) { userDoc(uid).update(updates).await() }
                } else {
                    throw notFound
                }
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Syncing Spark Tokens timed out."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun unlockAndEquipAnimation(
        userId: String,
        animation: RewardAnimation,
        currentProfile: UserProfile
    ): Result<Unit> {
        val path = "users/$userId"
        return try {
            val uid = requireUserId(userId)
            val alreadyUnlocked = currentProfile.unlockedAnimations.contains(animation.name)
            val newBalance = if (alreadyUnlocked) {
                currentProfile.sparkTokens
            } else {
                require(currentProfile.sparkTokens >= animation.costTokens) {
                    "Need ${animation.costTokens} Spark Tokens to unlock ${animation.title}"
                }
                currentProfile.sparkTokens - animation.costTokens
            }
            val newUnlocked = if (alreadyUnlocked) {
                currentProfile.unlockedAnimations
            } else {
                (currentProfile.unlockedAnimations + animation.name).distinct().take(10)
            }
            userDoc(uid).update(
                mapOf(
                    "sparkTokens" to newBalance,
                    "activeAnimation" to animation.name,
                    "unlockedAnimations" to newUnlocked,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    // --- BUDGET BUCKET MUTATIONS ---

    override suspend fun addBudgetCategory(
        userId: String,
        name: String,
        iconKey: String,
        colorKey: String,
        monthlyLimit: Double
    ): Result<String> {
        val cleanName = name.trim().take(40)
        var path = "users/$userId/budgets"
        return try {
            val uid = requireUserId(userId)
            require(cleanName.isNotEmpty()) { "Bucket name cannot be empty" }
            val limitCents = BudgetMoney.positiveCents(monthlyLimit)
            require(limitCents <= 100_000_000L) { "Limit must be positive" }
            val exactLimit = BudgetMoney.dollars(limitCents)
            val docRef = userDoc(uid).collection("budgets").document()
            path = docRef.path
            docRef.set(
                mapOf(
                    "userId" to uid,
                    "name" to cleanName,
                    "iconKey" to iconKey.trim().ifEmpty { "groceries" }.take(30),
                    "colorKey" to colorKey.trim().ifEmpty { "sage" }.take(20),
                    "monthlyLimit" to exactLimit,
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(docRef.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    override suspend fun seedCalmStarterBuckets(userId: String): Result<Unit> {
        val french = java.util.Locale.getDefault().language == "fr"
        val starters = listOf(
            Triple(if (french) "Essentiels et factures" else "Essentials & Bills", "home", 1100.0) to "sage",
            Triple(if (french) "Épicerie et alimentation" else "Groceries & Food", "groceries", 450.0) to "honey",
            Triple(if (french) "Plaisir et dopamine" else "Fun & Dopamine", "sparkles", 200.0) to "lavender",
            Triple(if (french) "Santé et soins" else "Health & Care", "heart", 150.0) to "terracotta",
            Triple(if (french) "Réserve flexible" else "Flexible Buffer", "umbrella", 200.0) to "sage"
        )
        return try {
            val uid = requireUserId(userId)
            val batch = db.batch()
            starters.forEach { (triple, color) ->
                val docRef = userDoc(uid).collection("budgets").document()
                batch.set(
                    docRef,
                    mapOf(
                        "userId" to uid,
                        "name" to triple.first,
                        "iconKey" to triple.second,
                        "colorKey" to color,
                        "monthlyLimit" to triple.third,
                        "createdAt" to FieldValue.serverTimestamp(),
                        "updatedAt" to FieldValue.serverTimestamp()
                    )
                )
            }
            batch.commit().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.WRITE, "users/$userId/budgets")
            Result.failure(e)
        }
    }

    override suspend fun updateBudgetLimit(userId: String, budgetId: String, monthlyLimit: Double): Result<Unit> {
        val path = "users/$userId/budgets/$budgetId"
        return try {
            val uid = requireUserId(userId)
            require(budgetId.isNotBlank()) { "Budget ID is required" }
            val limitCents = BudgetMoney.positiveCents(monthlyLimit)
            require(limitCents <= 100_000_000L) { "Limit must be positive" }
            userDoc(uid).collection("budgets").document(budgetId).update(
                mapOf(
                    "monthlyLimit" to BudgetMoney.dollars(limitCents),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun transferBudgetBetweenBuckets(
        userId: String,
        fromBucket: BudgetCategory,
        toBucket: BudgetCategory,
        amount: Double
    ): Result<Unit> {
        val path = "users/$userId/budgets"
        return try {
            val uid = requireUserId(userId)
            require(fromBucket.id.isNotBlank() && toBucket.id.isNotBlank()) { "Both buckets must be valid." }
            require(fromBucket.id != toBucket.id) { "Pick two different buckets to transfer between." }
            val moved = BudgetMoney.positiveCents(amount)
            val fromRef = userDoc(uid).collection("budgets").document(fromBucket.id)
            val toRef = userDoc(uid).collection("budgets").document(toBucket.id)
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val from = BudgetMoney.cents(requireNotNull(tx.get(fromRef).getDouble("monthlyLimit")))
                    val to = BudgetMoney.cents(requireNotNull(tx.get(toRef).getDouble("monthlyLimit")))
                    require(from - moved >= 1L) { "Leave at least one cent in the source bucket." }
                    require(to <= 100_000_000L - moved) { "The receiving bucket would exceed its limit." }
                    tx.update(fromRef, mapOf("monthlyLimit" to BudgetMoney.dollars(from - moved), "updatedAt" to FieldValue.serverTimestamp()))
                    tx.update(toRef, mapOf("monthlyLimit" to BudgetMoney.dollars(to + moved), "updatedAt" to FieldValue.serverTimestamp()))
                }.await()
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Bucket transfer timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.WRITE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteBudgetCategory(userId: String, budgetId: String): Result<Unit> {
        val path = "users/$userId/budgets/$budgetId"
        return try {
            val uid = requireUserId(userId)
            require(budgetId.isNotBlank()) { "Budget ID is required" }
            userDoc(uid).collection("budgets").document(budgetId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- SPENDING TRANSACTION MUTATIONS ---

    override suspend fun addTransaction(
        userId: String,
        title: String,
        amount: Double,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        occurredAtMillis: Long,
        entryType: TransactionEntryType,
        isPreTaxIncome: Boolean,
        isTaxDeductible: Boolean,
        taxCategory: String?,
        accountId: String?,
        recurringRuleId: String?,
        recurringPeriodKey: String?,
        recurringNextDueAtMillis: Long?,
        recurringExpectedDueAtMillis: Long?,
        accountBalanceDeltaOverrideCents: Long?
    ): Result<String> {
        val cleanTitle = title.trim().take(80)
        var path = "users/$userId/transactions"
        return try {
            val uid = requireUserId(userId)
            require(cleanTitle.isNotEmpty()) { "Title cannot be empty" }
            val amountCents = BudgetMoney.positiveCents(amount)
            require(amountCents <= 100_000_000L) { "Amount must be positive" }
            val exactAmount = BudgetMoney.dollars(amountCents)
            val safeOccurredAt = occurredAtMillis.takeIf { it > 0L } ?: System.currentTimeMillis()
            val transactions = userDoc(uid).collection("transactions")
            val docRef = transactions.document()
            path = docRef.path
            val cleanNote = note?.trim()?.take(200)?.takeIf { it.isNotEmpty() }
            val cleanTaxCat = if (isTaxDeductible) taxCategory?.trim()?.take(40)?.takeIf { it.isNotEmpty() } else null
            val rawMap = mapOf(
                "userId" to uid,
                "title" to cleanTitle,
                "amount" to exactAmount,
                "categoryId" to categoryId.ifBlank { "general" }.take(128),
                "categoryName" to categoryName.trim().ifEmpty { "General" }.take(40),
                "moodTag" to moodTag.name,
                "note" to cleanNote,
                "occurredAtMillis" to safeOccurredAt,
                "entryType" to entryType.name,
                "isPreTaxIncome" to (entryType == TransactionEntryType.INCOME && isPreTaxIncome),
                "isTaxDeductible" to (entryType == TransactionEntryType.EXPENSE && isTaxDeductible),
                "taxCategory" to cleanTaxCat,
                "accountId" to accountId?.takeIf { it.isNotBlank() },
                "accountBalanceDeltaCents" to null,
                "createdAt" to FieldValue.serverTimestamp(),
                "updatedAt" to FieldValue.serverTimestamp()
            )
            @Suppress("UNCHECKED_CAST")
            val payload = rawMap.filterValues { it != null } as Map<String, Any>
            val accountRef = accountId?.takeIf { it.isNotBlank() }?.let {
                userDoc(uid).collection("cashAccounts").document(it)
            }
            val recurringRef = recurringRuleId?.takeIf { it.isNotBlank() }?.let {
                userDoc(uid).collection("recurringRules").document(it)
            }
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    require(!tx.get(docRef).exists()) { "This entry already exists." }
                    val accountSnapshot = accountRef?.let(tx::get)
                    val account = accountSnapshot?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                    if (accountRef != null && account == null) {
                        throw IllegalStateException("Selected account no longer exists.")
                    }
                    val recurringSnapshot = recurringRef?.let(tx::get)
                    if (recurringRef != null) {
                        val recurring = recurringSnapshot ?: throw IllegalStateException("Schedule no longer exists.")
                        require(recurring.exists()) { "Schedule no longer exists." }
                        require(recurring.getBoolean("active") != false) { "This schedule is paused." }
                        require(!recurringPeriodKey.isNullOrBlank()) { "Schedule period is required." }
                        require(recurringExpectedDueAtMillis != null &&
                            recurring.getLong("nextDueAtMillis") == recurringExpectedDueAtMillis) {
                            "This schedule changed. Review it again."
                        }
                        require(recurring.getString("title") == cleanTitle &&
                            recurring.getDouble("amount") == exactAmount &&
                            recurring.getString("entryType") == entryType.name &&
                            recurring.getString("categoryId") == (categoryId.ifBlank { "general" }.take(128)) &&
                            recurring.getString("categoryName") == categoryName.trim().ifEmpty { "General" }.take(40) &&
                            recurring.getString("accountId").orEmpty() == accountId.orEmpty()) {
                            "This schedule changed. Review it again."
                        }
                        require(recurring.getString("lastLoggedPeriodKey").orEmpty() != recurringPeriodKey) {
                            "This scheduled occurrence was already logged."
                        }
                    }
                    val requestedAccountDelta = account?.let {
                        accountBalanceDeltaOverrideCents
                            ?: transactionAccountBalanceDeltaCents(it, exactAmount, entryType)
                    }
                    val accountDelta = if (account != null && safeOccurredAt > account.lastReconciledAtMillis) {
                        requestedAccountDelta
                    } else {
                        null
                    }
                    val writePayload = if (accountDelta == null) payload else payload + ("accountBalanceDeltaCents" to accountDelta)
                    tx.set(docRef, writePayload)
                    if (accountRef != null && account != null && accountDelta != null) {
                        tx.update(
                            accountRef,
                            mapOf(
                                "balance" to BudgetMoney.dollars(BudgetMoney.signedCents(account.balance) + accountDelta),
                                "updatedAt" to FieldValue.serverTimestamp()
                            )
                        )
                    }
                    if (recurringRef != null && recurringPeriodKey != null) {
                        tx.update(
                            recurringRef,
                            mapOf(
                                "lastLoggedPeriodKey" to recurringPeriodKey,
                                "nextDueAtMillis" to (recurringNextDueAtMillis ?: System.currentTimeMillis()).coerceAtLeast(1L),
                                "updatedAt" to FieldValue.serverTimestamp()
                            )
                        )
                    }
                }.await()
            }
            Result.success(docRef.id)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Logging entry timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    override suspend fun updateTransaction(
        userId: String,
        transactionId: String,
        title: String,
        amount: Double,
        categoryId: String,
        categoryName: String,
        moodTag: MoodTag,
        note: String?,
        entryType: TransactionEntryType,
        isPreTaxIncome: Boolean,
        isTaxDeductible: Boolean,
        taxCategory: String?,
        occurredAtMillis: Long?
    ): Result<Unit> {
        val cleanTitle = title.trim().take(80)
        val path = "users/$userId/transactions/$transactionId"
        return try {
            val uid = requireUserId(userId)
            require(transactionId.isNotBlank()) { "Transaction ID is required" }
            require(cleanTitle.isNotEmpty()) { "Title cannot be empty" }
            val amountCents = BudgetMoney.positiveCents(amount)
            require(amountCents <= 100_000_000L) { "Amount must be positive" }
            val exactAmount = BudgetMoney.dollars(amountCents)
            val cleanNote = note?.trim()?.take(200)?.takeIf { it.isNotEmpty() }
            val cleanTaxCat = if (isTaxDeductible && entryType == TransactionEntryType.EXPENSE) {
                taxCategory?.trim()?.take(40)?.takeIf { it.isNotEmpty() }
            } else null
            val updates = mutableMapOf<String, Any>(
                "title" to cleanTitle,
                "amount" to exactAmount,
                "categoryId" to categoryId.ifBlank { "general" }.take(128),
                "categoryName" to categoryName.trim().ifEmpty { "General" }.take(40),
                "moodTag" to moodTag.name,
                "note" to (cleanNote ?: FieldValue.delete()),
                "entryType" to entryType.name,
                "isPreTaxIncome" to (entryType == TransactionEntryType.INCOME && isPreTaxIncome),
                "isTaxDeductible" to (entryType == TransactionEntryType.EXPENSE && isTaxDeductible),
                "taxCategory" to (cleanTaxCat ?: FieldValue.delete()),
                "updatedAt" to FieldValue.serverTimestamp()
            )
            if (occurredAtMillis != null && occurredAtMillis > 0L) {
                updates["occurredAtMillis"] = occurredAtMillis
            }
            val transactionRef = userDoc(uid).collection("transactions").document(transactionId)
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val existingSnapshot = tx.get(transactionRef)
                    val existing = existingSnapshot.toObject(SpendTransaction::class.java)
                        ?: throw IllegalStateException("This entry no longer exists.")
                    val accountRef = existing.accountId?.takeIf { it.isNotBlank() }?.let {
                        userDoc(uid).collection("cashAccounts").document(it)
                    }
                    val transferRef = existing.transferToAccountId?.takeIf { it.isNotBlank() }?.let {
                        userDoc(uid).collection("cashAccounts").document(it)
                    }
                    val accountSnapshot = accountRef?.let(tx::get)
                    val transferSnapshot = transferRef?.let(tx::get)
                    val account = accountSnapshot?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                    val transferAccount = transferSnapshot?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                    var writeUpdates: Map<String, Any> = updates
                    if (!existing.transferToAccountId.isNullOrBlank()) {
                        require(existing.entryType == TransactionEntryType.TRANSFER.name && entryType == TransactionEntryType.TRANSFER) {
                            "Linked card payments must stay transfers. Reverse or reconcile the payment instead."
                        }
                        require(accountRef != null && account != null && transferRef != null && transferAccount != null) {
                            "A linked payment account is missing. Reconcile it manually instead of editing."
                        }
                        val accountState = planEditedTransactionAccountState(account, existing, exactAmount, entryType, occurredAtMillis)
                        val transferState = planEditedTransactionAccountState(transferAccount, existing, exactAmount, entryType, occurredAtMillis)
                        require(accountState.nextDeltaCents == transferState.nextDeltaCents) {
                            "This payment crosses different reconciliation dates. Reconcile the accounts instead of editing it."
                        }
                        writeUpdates = accountState.nextDeltaCents?.let {
                            updates + ("accountBalanceDeltaCents" to it)
                        } ?: (updates + ("accountBalanceDeltaCents" to FieldValue.delete()))
                        tx.update(transactionRef, writeUpdates)
                        accountState.nextBalance?.let { balance ->
                            tx.update(accountRef, mapOf("balance" to balance, "updatedAt" to FieldValue.serverTimestamp()))
                        }
                        transferState.nextBalance?.let { balance ->
                            tx.update(transferRef, mapOf("balance" to balance, "updatedAt" to FieldValue.serverTimestamp()))
                        }
                    } else {
                        val accountState = if (account != null) {
                            planEditedTransactionAccountState(account, existing, exactAmount, entryType, occurredAtMillis)
                        } else null
                        if (accountState != null) {
                            writeUpdates = accountState.nextDeltaCents?.let {
                                updates + ("accountBalanceDeltaCents" to it)
                            } ?: (updates + ("accountBalanceDeltaCents" to FieldValue.delete()))
                        }
                        tx.update(transactionRef, writeUpdates)
                        if (accountRef != null && accountState?.nextBalance != null) {
                            tx.update(
                                accountRef,
                                mapOf(
                                    "balance" to accountState.nextBalance,
                                    "updatedAt" to FieldValue.serverTimestamp()
                                )
                            )
                        }
                    }
                }.await()
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Updating entry timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteTransaction(userId: String, transactionId: String): Result<Unit> {
        val path = "users/$userId/transactions/$transactionId"
        return try {
            val uid = requireUserId(userId)
            require(transactionId.isNotBlank()) { "Transaction ID is required" }
            val transactionRef = userDoc(uid).collection("transactions").document(transactionId)
            db.runTransaction { tx ->
                val existingSnapshot = tx.get(transactionRef)
                val existing = existingSnapshot.toObject(SpendTransaction::class.java)
                    ?: throw IllegalStateException("This entry no longer exists.")
                val accountRef = existing.accountId?.takeIf { it.isNotBlank() }?.let {
                    userDoc(uid).collection("cashAccounts").document(it)
                }
                val transferRef = existing.transferToAccountId?.takeIf { it.isNotBlank() }?.let {
                    userDoc(uid).collection("cashAccounts").document(it)
                }
                val accountSnapshot = accountRef?.let(tx::get)
                val transferSnapshot = transferRef?.let(tx::get)
                val account = accountSnapshot?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                val transferAccount = transferSnapshot?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                tx.delete(transactionRef)
                val delta = existing.accountBalanceDeltaCents
                if (!existing.transferToAccountId.isNullOrBlank()) {
                    require(account != null && transferAccount != null) {
                        "A linked payment account is missing. Reconcile it manually instead of deleting."
                    }
                    val accountHasEffect = transactionHasPostReconciliationBalanceEffect(account, existing)
                    val transferHasEffect = transactionHasPostReconciliationBalanceEffect(transferAccount, existing)
                    require(accountHasEffect == transferHasEffect) {
                        "This payment crosses different reconciliation dates. Reconcile the accounts instead of deleting it."
                    }
                    if (accountHasEffect && delta != null) {
                        tx.update(accountRef, mapOf(
                            "balance" to reverseTransactionAccountDelta(account, delta),
                            "updatedAt" to FieldValue.serverTimestamp()
                        ))
                        tx.update(transferRef, mapOf(
                            "balance" to reverseTransactionAccountDelta(transferAccount, delta),
                            "updatedAt" to FieldValue.serverTimestamp()
                        ))
                    }
                } else if (accountRef != null && account != null && delta != null && transactionHasPostReconciliationBalanceEffect(account, existing)) {
                    tx.update(
                        accountRef,
                        mapOf(
                            "balance" to reverseTransactionAccountDelta(account, delta),
                            "updatedAt" to FieldValue.serverTimestamp()
                        )
                    )
                }
            }.await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- SAVINGS GOAL MUTATIONS ---

    override suspend fun addSavingsGoal(
        userId: String,
        name: String,
        iconKey: String,
        targetAmount: Double,
        initialAmount: Double,
        targetDateMillis: Long
    ): Result<String> {
        val cleanName = name.trim().take(60)
        var path = "users/$userId/savingsGoals"
        return try {
            val uid = requireUserId(userId)
            require(cleanName.isNotEmpty()) { "Goal name cannot be empty" }
            val targetCents = BudgetMoney.positiveCents(targetAmount)
            require(targetCents <= 1_000_000_000L) { "Target must be positive" }
            val initialCents = BudgetMoney.nonNegativeCents(initialAmount)
            require(initialCents <= targetCents) { "Starting savings cannot exceed the goal target." }
            val exactTarget = BudgetMoney.dollars(targetCents)
            val safeInitial = BudgetMoney.dollars(initialCents)
            val safeTargetDate = targetDateMillis.coerceAtLeast(0L)
            val pct = ((initialCents * 100L) / targetCents).toInt()
            val initialMilestone = when {
                pct >= 100 -> 100L
                pct >= 75 -> 75L
                pct >= 50 -> 50L
                pct >= 25 -> 25L
                else -> 0L
            }
            val docRef = userDoc(uid).collection("savingsGoals").document()
            path = docRef.path
            docRef.set(
                mapOf(
                    "userId" to uid,
                    "name" to cleanName,
                    "iconKey" to iconKey.trim().ifEmpty { "savings" }.take(30),
                    "targetAmount" to exactTarget,
                    "currentAmount" to safeInitial,
                    "highestMilestonePct" to initialMilestone,
                    "targetDateMillis" to safeTargetDate,
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(docRef.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    /**
     * Adds funds to a savings jar and returns the newly reached milestone percentage (25/50/75/100) or 0L if none crossed.
     */
    override suspend fun contributeToSavingsGoal(
        userId: String,
        goal: SavingsGoal,
        depositAmount: Double
    ): Result<Long> {
        val path = "users/$userId/savingsGoals/${goal.id}"
        return try {
            val uid = requireUserId(userId)
            require(goal.id.isNotBlank()) { "Goal ID is required" }
            val deposit = BudgetMoney.positiveCents(depositAmount)
            require(deposit <= 100_000_000L)
            val ref = userDoc(uid).collection("savingsGoals").document(goal.id)
            val crossedMilestone = withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val latest = tx.get(ref)
                    val current = BudgetMoney.cents(requireNotNull(latest.getDouble("currentAmount")))
                    val target = BudgetMoney.cents(requireNotNull(latest.getDouble("targetAmount")))
                    val previous = latest.getLong("highestMilestonePct") ?: 0L
                    require(current <= 1_000_000_000L - deposit) { "Deposit would exceed the savings limit." }
                    val updated = current + deposit
                    val reached = milestone(updated, target)
                    tx.update(ref, mapOf("currentAmount" to BudgetMoney.dollars(updated),
                        "highestMilestonePct" to maxOf(previous, reached), "updatedAt" to FieldValue.serverTimestamp()))
                    if (reached > previous) reached else 0L
                }.await()
            }
            Result.success(crossedMilestone)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Savings update timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun revertSavingsContribution(
        userId: String,
        goalId: String,
        amountToSubtract: Double
    ): Result<Unit> {
        val path = "users/$userId/savingsGoals/$goalId"
        return try {
            val uid = requireUserId(userId)
            val docRef = userDoc(uid).collection("savingsGoals").document(goalId)
            val subtract = BudgetMoney.positiveCents(amountToSubtract)
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val latest = tx.get(docRef)
                    val current = BudgetMoney.cents(requireNotNull(latest.getDouble("currentAmount")))
                    val target = BudgetMoney.cents(requireNotNull(latest.getDouble("targetAmount")))
                    require(current >= subtract) { "Savings balance has changed; this undo cannot be applied." }
                    val updated = current - subtract
                    tx.update(docRef, mapOf("currentAmount" to BudgetMoney.dollars(updated),
                        "highestMilestonePct" to milestone(updated, target), "updatedAt" to FieldValue.serverTimestamp()))
                }.await()
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Savings undo timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteSavingsGoal(userId: String, goalId: String): Result<Unit> {
        val path = "users/$userId/savingsGoals/$goalId"
        return try {
            val uid = requireUserId(userId)
            require(goalId.isNotBlank()) { "Goal ID is required" }
            userDoc(uid).collection("savingsGoals").document(goalId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- DEBT MUTATIONS ---

    override suspend fun addDebt(
        userId: String,
        name: String,
        originalBalance: Double,
        currentBalance: Double,
        aprPercent: Double,
        minimumPayment: Double,
        dueDayOfMonth: Long
    ): Result<String> {
        val cleanName = name.trim().take(60)
        var path = "users/$userId/debts"
        return try {
            val uid = requireUserId(userId)
            require(cleanName.isNotEmpty()) { "Debt name cannot be empty" }
            val originalCents = BudgetMoney.positiveCents(originalBalance)
            require(originalCents <= 1_000_000_000L) { "Balance must be positive" }
            val currentCents = BudgetMoney.nonNegativeCents(currentBalance)
            require(currentCents <= originalCents) { "Current balance cannot exceed the original balance." }
            val exactOriginal = BudgetMoney.dollars(originalCents)
            val safeCurrent = BudgetMoney.dollars(currentCents)
            val safeApr = aprPercent.coerceIn(0.0, 100.0)
            val minCents = BudgetMoney.nonNegativeCents(minimumPayment)
            require(minCents <= 100_000_000L) { "Minimum payment is too large." }
            val safeMin = BudgetMoney.dollars(minCents)
            val safeDue = dueDayOfMonth.coerceIn(1L, 31L)
            val docRef = userDoc(uid).collection("debts").document()
            path = docRef.path
            docRef.set(
                mapOf(
                    "userId" to uid,
                    "name" to cleanName,
                    "originalBalance" to exactOriginal,
                    "currentBalance" to safeCurrent,
                    "aprPercent" to safeApr,
                    "minimumPayment" to safeMin,
                    "dueDayOfMonth" to safeDue,
                    "paidOff" to (safeCurrent <= 0.0),
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(docRef.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    /**
     * Logs a debt payment atomically with optional source account balance debit, optional
     * budget category tracking, and explicit balance-reduction separation (cash paid vs
     * tracked balance reduction), returning whether this payment paid off the debt and any
     * linked transaction ID for atomic Undo.
     */
    override suspend fun logDebtPayment(
        userId: String,
        debt: DebtItem,
        paymentAmount: Double,
        fromAccountId: String?,
        budgetCategoryId: String?,
        budgetCategoryName: String?,
        balanceReductionAmount: Double?
    ): Result<DebtPaymentOutcome> {
        val path = "users/$userId/debts/${debt.id}"
        return try {
            val uid = requireUserId(userId)
            require(debt.id.isNotBlank()) { "Debt ID is required" }
            val paid = BudgetMoney.positiveCents(paymentAmount)
            require(paid <= 100_000_000L)
            val requestedReduction = balanceReductionAmount?.let { BudgetMoney.nonNegativeCents(it) }
            val reduction = PersonalCashPlan.debtReductionCents(paid, requestedReduction)
            val cleanAccountId = fromAccountId?.trim()?.takeIf { it.isNotEmpty() }
            val cleanBudgetId = budgetCategoryId?.trim()?.takeIf { it.isNotEmpty() }
            val cleanBudgetName = budgetCategoryName?.trim()?.takeIf { it.isNotEmpty() }
            val hasBudget = cleanBudgetId != null && cleanBudgetName != null
            val ref = userDoc(uid).collection("debts").document(debt.id)
            val accountRef = cleanAccountId?.let { userDoc(uid).collection("cashAccounts").document(it) }
            val txRef = userDoc(uid).collection("transactions").document()
            val paidMonthKey = currentCalendarMonthKey()
            val outcome = withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val debtSnap = tx.get(ref)
                    val current = BudgetMoney.cents(requireNotNull(debtSnap.getDouble("currentBalance")))
                    val previousLastPaidMonthKey = debtSnap.getString("lastPaidMonthKey").orEmpty()
                    val debtName = debtSnap.getString("name")?.trim()?.takeIf { it.isNotEmpty() } ?: debt.name
                    require(reduction <= current) { "Balance reduction exceeds the latest debt balance. Review the amount." }
                    val account = accountRef?.let { aRef ->
                        val aSnap = tx.get(aRef)
                        val loaded = aSnap.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                            ?: throw IllegalStateException("Selected account no longer exists.")
                        require(!loaded.parsedType().isLiability) {
                            "Choose a chequing, savings, or cash account to pay this debt."
                        }
                        loaded
                    }
                    val updatedAccountCents = account?.let {
                        val nextCents = BudgetMoney.signedCents(it.balance) - paid
                        require(kotlin.math.abs(nextCents) <= 1_000_000_000L) { "Account balance is too large." }
                        nextCents
                    }
                    val updated = current - reduction
                    val timestamp = FieldValue.serverTimestamp()
                    tx.update(
                        ref,
                        mapOf(
                            "currentBalance" to BudgetMoney.dollars(updated),
                            "paidOff" to (updated == 0L),
                            "lastPaidMonthKey" to paidMonthKey,
                            "updatedAt" to timestamp
                        )
                    )
                    if (accountRef != null && updatedAccountCents != null) {
                        tx.update(
                            accountRef,
                            mapOf(
                                "balance" to BudgetMoney.dollars(updatedAccountCents),
                                "updatedAt" to timestamp
                            )
                        )
                    }
                    val entryType = if (hasBudget) TransactionEntryType.EXPENSE else TransactionEntryType.TRANSFER
                    val txPayload = mutableMapOf<String, Any>(
                        "userId" to uid,
                        "title" to "Debt payment: $debtName".take(80),
                        "amount" to BudgetMoney.dollars(paid),
                        "categoryId" to (if (hasBudget) cleanBudgetId.take(128) else "transfer"),
                        "categoryName" to (if (hasBudget) cleanBudgetName.take(40) else "Transfer"),
                        "moodTag" to MoodTag.PLANNED.name,
                        "note" to "Logged from Debt Plan",
                        "occurredAtMillis" to System.currentTimeMillis(),
                        "entryType" to entryType.name,
                        "isPreTaxIncome" to false,
                        "isTaxDeductible" to false,
                        "linkedDebtId" to debt.id,
                        "debtBalanceReductionCents" to reduction,
                        "createdAt" to timestamp,
                        "updatedAt" to timestamp
                    )
                    if (cleanAccountId != null) {
                        txPayload["accountId"] = cleanAccountId
                        txPayload["accountBalanceDeltaCents"] = -paid
                    }
                    tx.set(txRef, txPayload)
                    DebtPaymentOutcome(
                        paidOff = updated == 0L,
                        createdTransactionId = txRef.id,
                        previousLastPaidMonthKey = previousLastPaidMonthKey,
                        balanceReductionAmount = BudgetMoney.dollars(reduction)
                    )
                }.await()
            }
            Result.success(outcome)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Debt payment timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun recordDebtStatement(
        userId: String,
        debt: DebtItem,
        statementClosedEpochDay: Long,
        statementDueEpochDay: Long,
        minimumPayment: Double
    ): Result<Unit> {
        val path = "users/$userId/debts/${debt.id}"
        return try {
            val uid = requireUserId(userId)
            require(debt.id.isNotBlank()) { "Debt ID is required" }
            val todayEpochDay = java.time.LocalDate.now().toEpochDay()
            require(statementClosedEpochDay in 10_957L..todayEpochDay) { "Statement close date must be today or earlier." }
            require(statementDueEpochDay > statementClosedEpochDay && statementDueEpochDay <= statementClosedEpochDay + 90L) {
                "Statement due date must be within 90 days after the closing date."
            }
            val minCents = BudgetMoney.nonNegativeCents(minimumPayment)
            require(minCents <= 100_000_000L) { "Minimum payment must be valid." }
            val docRef = userDoc(uid).collection("debts").document(debt.id)
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    require(tx.get(docRef).exists()) { "Debt no longer exists." }
                    tx.update(
                        docRef,
                        mapOf(
                            "statementClosedEpochDay" to statementClosedEpochDay,
                            "statementDueEpochDay" to statementDueEpochDay,
                            "minimumPayment" to BudgetMoney.dollars(minCents),
                            "updatedAt" to FieldValue.serverTimestamp()
                        )
                    )
                }.await()
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Saving debt statement timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun revertDebtPayment(
        userId: String,
        debtId: String,
        amountToAddBack: Double,
        linkedTransactionId: String?,
        previousLastPaidMonthKey: String
    ): Result<Unit> {
        val path = "users/$userId/debts/$debtId"
        return try {
            val uid = requireUserId(userId)
            val docRef = userDoc(uid).collection("debts").document(debtId)
            val add = BudgetMoney.nonNegativeCents(amountToAddBack)
            val linkedTxRef = linkedTransactionId?.trim()?.takeIf { it.isNotEmpty() }?.let {
                userDoc(uid).collection("transactions").document(it)
            }
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val current = BudgetMoney.cents(requireNotNull(tx.get(docRef).getDouble("currentBalance")))
                    require(current <= 1_000_000_000L - add) { "Undo would exceed the debt balance limit." }
                    val linkedTxSnap = linkedTxRef?.let(tx::get)
                    val linkedAccountId = linkedTxSnap?.takeIf { it.exists() }?.getString("accountId")?.takeIf { it.isNotBlank() }
                    val linkedDeltaCents = linkedTxSnap?.takeIf { it.exists() }?.getLong("accountBalanceDeltaCents")
                    val linkedAccountRef = linkedAccountId?.let { userDoc(uid).collection("cashAccounts").document(it) }
                    val linkedAccount = linkedAccountRef?.let(tx::get)?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                    val updated = current + add
                    val timestamp = FieldValue.serverTimestamp()
                    tx.update(
                        docRef,
                        mapOf(
                            "currentBalance" to BudgetMoney.dollars(updated),
                            "paidOff" to (updated == 0L),
                            "lastPaidMonthKey" to previousLastPaidMonthKey.take(10),
                            "updatedAt" to timestamp
                        )
                    )
                    if (linkedTxRef != null && linkedTxSnap?.exists() == true) {
                        tx.delete(linkedTxRef)
                    }
                    if (linkedAccountRef != null && linkedAccount != null && linkedDeltaCents != null) {
                        tx.update(
                            linkedAccountRef,
                            mapOf(
                                "balance" to reverseTransactionAccountDelta(linkedAccount, linkedDeltaCents),
                                "updatedAt" to timestamp
                            )
                        )
                    }
                }.await()
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Debt undo timed out — check your connection."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteDebt(userId: String, debtId: String): Result<Unit> {
        val path = "users/$userId/debts/$debtId"
        return try {
            val uid = requireUserId(userId)
            require(debtId.isNotBlank()) { "Debt ID is required" }
            userDoc(uid).collection("debts").document(debtId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- IMPULSE SHIELD MUTATIONS ---

    override suspend fun createImpulsePause(
        userId: String,
        itemName: String,
        estimatedPrice: Double,
        categoryName: String,
        reasonOne: String,
        reasonTwo: String,
        reasonThree: String,
        coolingHours: Long,
        startedAtMillis: Long?,
        unlockAtMillis: Long?,
        status: ImpulseStatus
    ): Result<String> {
        var path = "users/$userId/impulseItems"
        return try {
            val uid = requireUserId(userId)
            val cleanName = itemName.trim().take(80)
            val r1 = reasonOne.trim().take(160)
            val r2 = reasonTwo.trim().take(160)
            val r3 = reasonThree.trim().take(160)
            val safeHours = coolingHours.coerceIn(1L, 168L)
            require(cleanName.isNotEmpty()) { "Item name cannot be empty" }
            val priceCents = BudgetMoney.positiveCents(estimatedPrice)
            require(priceCents <= 100_000_000L) { "Estimated price must be positive" }
            val exactPrice = BudgetMoney.dollars(priceCents)
            require(r1.isNotEmpty() && r2.isNotEmpty() && r3.isNotEmpty()) {
                "Please enter all three reasons before starting the cooling timer"
            }
            val now = startedAtMillis?.takeIf { it > 0L } ?: System.currentTimeMillis()
            val unlockAt = unlockAtMillis?.takeIf { it > 0L } ?: (now + safeHours * 3_600_000L)
            val docRef = userDoc(uid).collection("impulseItems").document()
            path = docRef.path
            docRef.set(
                mapOf(
                    "userId" to uid,
                    "itemName" to cleanName,
                    "estimatedPrice" to exactPrice,
                    "categoryName" to categoryName.trim().ifEmpty { "Fun & Dopamine" }.take(40),
                    "reasonOne" to r1,
                    "reasonTwo" to r2,
                    "reasonThree" to r3,
                    "coolingHours" to safeHours,
                    "startedAtMillis" to now,
                    "unlockAtMillis" to unlockAt,
                    "status" to status.name,
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(docRef.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    override suspend fun resolveImpulseItem(
        userId: String,
        impulseId: String,
        newStatus: ImpulseStatus
    ): Result<Unit> {
        val path = "users/$userId/impulseItems/$impulseId"
        return try {
            val uid = requireUserId(userId)
            require(impulseId.isNotBlank()) { "Impulse ID is required" }
            require(newStatus == ImpulseStatus.RESISTED || newStatus == ImpulseStatus.PURCHASED) {
                "Terminal status must be RESISTED or PURCHASED"
            }
            userDoc(uid).collection("impulseItems").document(impulseId).update(
                mapOf(
                    "status" to newStatus.name,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun extendImpulseCooling(
        userId: String,
        item: ImpulseItem,
        additionalHours: Long
    ): Result<Unit> {
        val path = "users/$userId/impulseItems/${item.id}"
        return try {
            val uid = requireUserId(userId)
            require(item.id.isNotBlank()) { "Impulse ID is required" }
            val newHours = (item.coolingHours + additionalHours).coerceIn(1L, 168L)
            val newUnlock = maxOf(item.unlockAtMillis, System.currentTimeMillis()) + additionalHours * 3_600_000L
            userDoc(uid).collection("impulseItems").document(item.id).update(
                mapOf(
                    "coolingHours" to newHours,
                    "unlockAtMillis" to newUnlock,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteImpulseItem(userId: String, impulseId: String): Result<Unit> {
        val path = "users/$userId/impulseItems/$impulseId"
        return try {
            val uid = requireUserId(userId)
            require(impulseId.isNotBlank()) { "Impulse ID is required" }
            userDoc(uid).collection("impulseItems").document(impulseId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- SUBSCRIPTION & FREE TRIAL REMINDER MUTATIONS (ADHD TAX RADAR) ---

    override suspend fun addSubscriptionReminder(
        userId: String,
        name: String,
        amount: Double,
        dueDayOfMonth: Long,
        isFreeTrial: Boolean,
        trialEndMillis: Long,
        handled: Boolean,
        lastHandledMonthKey: String
    ): Result<String> {
        val cleanName = name.trim().take(60)
        var path = "users/$userId/reminders"
        return try {
            val uid = requireUserId(userId)
            require(cleanName.isNotEmpty()) { "Reminder name cannot be empty" }
            require(amount in 0.0..1_000_000.0) { "Amount must be non-negative" }
            val safeDay = dueDayOfMonth.coerceIn(1L, 31L)
            val safeTrialEnd = trialEndMillis.coerceAtLeast(0L)
            val docRef = userDoc(uid).collection("reminders").document()
            path = docRef.path
            docRef.set(
                mapOf(
                    "userId" to uid,
                    "name" to cleanName,
                    "amount" to amount,
                    "dueDayOfMonth" to safeDay,
                    "isFreeTrial" to isFreeTrial,
                    "trialEndMillis" to safeTrialEnd,
                    "handled" to handled,
                    "lastHandledMonthKey" to lastHandledMonthKey.take(10),
                    "createdAt" to FieldValue.serverTimestamp(),
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(docRef.id)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    /** Mark a reminder handled and optionally record an actual payment in one transaction.
     * The current-month handled check prevents repeated taps/retries from logging a second entry. */
    override suspend fun handleBill(
        userId: String,
        reminder: SubscriptionReminder,
        logExpense: Boolean,
        categoryId: String,
        categoryName: String
    ): Result<BillHandlingResult> {
        val path = "users/$userId/reminders/${reminder.id}"
        return try {
            val uid = requireUserId(userId)
            require(reminder.id.isNotBlank())
            val now = System.currentTimeMillis()
            val month = currentCalendarMonthKey(now)
            val user = userDoc(uid)
            val reminderRef = user.collection("reminders").document(reminder.id)
            val expenseRef = user.collection("transactions").document()
            val result = withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val current = requireNotNull(tx.get(reminderRef).toObject(SubscriptionReminder::class.java)) { "Reminder no longer exists" }
                    if (current.isHandledForMonth(month)) return@runTransaction BillHandlingResult(false)
                    check(current.name == reminder.name && current.amount == reminder.amount &&
                        current.dueDayOfMonth == reminder.dueDayOfMonth && current.isFreeTrial == reminder.isFreeTrial &&
                        current.trialEndMillis == reminder.trialEndMillis) { "Reminder changed; review it again" }
                    val expense = if (logExpense) {
                        require(!current.isFreeTrial && current.amount > 0.0 && current.amount <= 1_000_000.0)
                        val item = SpendTransaction(
                            id = expenseRef.id, userId = uid, title = current.name.trim().take(80),
                            amount = current.amount, categoryId = categoryId.ifBlank { "general" }.take(128),
                            categoryName = categoryName.trim().ifEmpty { "General" }.take(40),
                            moodTag = MoodTag.ESSENTIAL.name, note = "Payment recorded from bill reminder",
                            occurredAtMillis = now
                        )
                        tx.set(expenseRef, mapOf(
                            "userId" to uid, "title" to item.title, "amount" to item.amount,
                            "categoryId" to item.categoryId, "categoryName" to item.categoryName,
                            "moodTag" to item.moodTag, "note" to requireNotNull(item.note),
                            "occurredAtMillis" to now, "entryType" to TransactionEntryType.EXPENSE.name,
                            "isPreTaxIncome" to false, "isTaxDeductible" to false,
                            "createdAt" to FieldValue.serverTimestamp(), "updatedAt" to FieldValue.serverTimestamp()
                        ))
                        item
                    } else null
                    tx.update(reminderRef, mapOf("handled" to true, "lastHandledMonthKey" to month,
                        "updatedAt" to FieldValue.serverTimestamp()))
                    BillHandlingResult(true, expense)
                }.await()
            }
            Result.success(result)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Bill update was not confirmed; check the reminder and activity before retrying."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.WRITE, path)
            Result.failure(e)
        }
    }

    override suspend fun setReminderHandled(
        userId: String,
        reminderId: String,
        handled: Boolean
    ): Result<Unit> {
        val path = "users/$userId/reminders/$reminderId"
        return try {
            val uid = requireUserId(userId)
            require(reminderId.isNotBlank()) { "Reminder ID is required" }
            val monthKey = if (handled) currentCalendarMonthKey() else ""
            userDoc(uid).collection("reminders").document(reminderId).update(
                mapOf(
                    "handled" to handled,
                    "lastHandledMonthKey" to monthKey,
                    "updatedAt" to FieldValue.serverTimestamp()
                )
            ).await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    override suspend fun deleteSubscriptionReminder(userId: String, reminderId: String): Result<Unit> {
        val path = "users/$userId/reminders/$reminderId"
        return try {
            val uid = requireUserId(userId)
            require(reminderId.isNotBlank()) { "Reminder ID is required" }
            userDoc(uid).collection("reminders").document(reminderId).delete().await()
            Result.success(Unit)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    // --- CALM MONEY COACH CHAT PERSISTENCE ---

    override suspend fun addCoachMessage(
        userId: String,
        isUser: Boolean,
        text: String,
        actionType: CoachActionType?,
        actionTitle: String?,
        actionAmount: Double?,
        actionCategory: String?,
        sentAtMillis: Long,
        messageId: String?
    ): Result<String> {
        val cleanText = text.trim().take(4000)
        var path = "users/$userId/coachMessages"
        return try {
            val uid = requireUserId(userId)
            require(cleanText.isNotEmpty()) { "Chat message cannot be empty" }
            val messages = userDoc(uid).collection("coachMessages")
            val docRef = if (messageId == null) messages.document() else {
                require(messageId.isNotBlank() && '/' !in messageId) { "Invalid Coach message ID" }
                messages.document(messageId)
            }
            path = docRef.path
            val rawMap = mutableMapOf<String, Any?>(
                "userId" to uid,
                "isUser" to isUser,
                "text" to cleanText,
                "actionExecuted" to false,
                "sentAtMillis" to sentAtMillis.coerceAtLeast(1L),
                "createdAt" to FieldValue.serverTimestamp(),
                "updatedAt" to FieldValue.serverTimestamp()
            )
            if (!isUser && actionType != null && actionAmount != null &&
                exactCoachCents(actionAmount) != null && !actionTitle.isNullOrBlank() &&
                actionTitle.length <= 80 && !actionCategory.isNullOrBlank() && actionCategory.length <= 40) {
                rawMap["actionType"] = actionType.name
                rawMap["actionTitle"] = actionTitle.trim()
                rawMap["actionAmount"] = actionAmount
                rawMap["actionCategory"] = actionCategory.trim()
            }
            @Suppress("UNCHECKED_CAST")
            val payload = rawMap.filterValues { it != null } as Map<String, Any>
            // A timed-out transaction may already have committed. Reusing the same
            // message ID must not overwrite text or reopen a consumed action.
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val existing = tx.get(docRef)
                    if (existing.exists()) {
                        require(payload.filterKeys { it !in setOf("createdAt", "updatedAt", "actionExecuted") }.all { (key, value) ->
                            val stored = existing.get(key)
                            if (stored is Number && value is Number) stored.toDouble() == value.toDouble()
                            else stored == value
                        } && existing.data?.keys?.filter { it.startsWith("action") && it != "actionExecuted" }?.toSet() ==
                            payload.keys.filter { it.startsWith("action") && it != "actionExecuted" }.toSet()) {
                            "Coach message ID is already in use."
                        }
                    } else tx.set(docRef, payload)
                }.await()
            }
            Result.success(docRef.id)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Saving chat message timed out."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.CREATE, path)
            Result.failure(e)
        }
    }

    /**
     * One Firestore commit for the reviewed mutation and the consumed Coach card.
     * The model cannot choose a fallback destination or silently make a new bucket/jar.
     */
    override suspend fun confirmCoachAction(userId: String, confirmation: CoachConfirmation): Result<CoachActionReceipt> {
        val path = "users/$userId/coachMessages/${confirmation.messageId}"
        return try {
            val uid = requireUserId(userId)
            val draft = confirmation.validate()
            val user = userDoc(uid)
            val messageRef = user.collection("coachMessages").document(draft.messageId)
            val actionId = "coach_${draft.messageId}"
            val now = System.currentTimeMillis()
            val timestamp = FieldValue.serverTimestamp()
            withTimeout(FIRESTORE_TIMEOUT_MS) {
                db.runTransaction { tx ->
                    val message = tx.get(messageRef)
                    require(message.exists() && message.getBoolean("isUser") == false &&
                        message.getString("actionType") == draft.type.name &&
                        message.getString("actionTitle") == draft.title &&
                        message.getString("actionCategory") == draft.proposedCategory &&
                        message.getDouble("actionAmount")?.let(::exactCoachCents) == draft.amountCents) { "This Coach action is no longer available." }
                    check(message.getBoolean("actionExecuted") == false) { "This Coach action was already confirmed." }

                    var savingsMajor = 0L
                    var savingsGoalCents: Long? = null
                    var reward = when (draft.type) {
                        CoachActionType.LOG_SPEND -> 15L
                        CoachActionType.SAVINGS_DEPOSIT -> 20L
                        CoachActionType.IMPULSE_PAUSE -> 30L
                        else -> 0L
                    }
                    val rewardProfile = if (reward > 0) tx.get(user) else null
                    val target = draft.target
                    val category = if (draft.type in listOf(CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE)) {
                        if (target.id == "general") {
                            require(target.name == "General")
                            "General"
                        } else {
                            val snapshot = tx.get(user.collection("budgets").document(target.id))
                            require(snapshot.exists() && snapshot.getString("name") == target.name) {
                                "The category changed. Please review again."
                            }
                            target.name
                        }
                    } else target.name

                    var accountBalanceDeltaCents: Long? = null
                    when (draft.type) {
                        CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE -> {
                            val collection = if (draft.type == CoachActionType.LOG_SPEND) "transactions" else "impulseItems"
                            val ref = user.collection(collection).document(actionId)
                            require(!tx.get(ref).exists()) { "This Coach record already exists." }
                            val selectedAccountRef = if (draft.type == CoachActionType.LOG_SPEND && draft.accountId != null) {
                                user.collection("cashAccounts").document(draft.accountId)
                            } else null
                            val selectedAccount = selectedAccountRef?.let { aRef ->
                                val snap = tx.get(aRef)
                                val loaded = snap.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                                require(loaded != null && loaded.name == draft.accountName) {
                                    "The selected account changed. Review again."
                                }
                                loaded
                            }
                            if (draft.type == CoachActionType.IMPULSE_PAUSE) {
                                require(rewardProfile?.exists() == true &&
                                    rewardProfile.getLong("defaultCoolingHours") == draft.coolingHours) {
                                    "The pause duration changed. Review again."
                                }
                            }
                            if (selectedAccountRef != null && selectedAccount != null) {
                                val delta = transactionAccountBalanceDeltaCents(
                                    selectedAccount,
                                    draft.amount,
                                    TransactionEntryType.EXPENSE
                                )
                                accountBalanceDeltaCents = delta
                                tx.update(
                                    selectedAccountRef,
                                    mapOf(
                                        "balance" to BudgetMoney.dollars(BudgetMoney.signedCents(selectedAccount.balance) + delta),
                                        "updatedAt" to timestamp
                                    )
                                )
                            }
                            tx.set(ref, coachCreatedRecord(uid, draft, category, now, accountBalanceDeltaCents))
                        }
                        CoachActionType.SAVINGS_DEPOSIT -> {
                            val ref = user.collection("savingsGoals").document(target.id)
                            val latest = tx.get(ref)
                            require(latest.exists() && latest.getString("name") == target.name) { "The goal changed. Review again." }
                            val prior = requireNotNull(exactStoredCoachCents(requireNotNull(latest.getDouble("currentAmount"))))
                            val goal = requireNotNull(exactStoredCoachCents(requireNotNull(latest.getDouble("targetAmount"))))
                            require(prior == target.expectedCents) { "The savings amount changed. Review again." }
                            require(prior <= 1_000_000_000L - draft.amountCents) { "Deposit would exceed the savings limit." }
                            val next = prior + draft.amountCents
                            val previousMilestone = latest.getLong("highestMilestonePct") ?: 0L
                            val nextMilestone = maxOf(previousMilestone, milestone(next, goal))
                            savingsMajor = nextMilestone.takeIf { it > previousMilestone } ?: 0L
                            savingsGoalCents = goal
                            val micro = SavingsMilestones.newlyCrossed(
                                (prior.toDouble() / goal).toFloat().coerceIn(0f, 1f),
                                (next.toDouble() / goal).toFloat().coerceIn(0f, 1f))
                            reward += when (savingsMajor) {
                                100L -> 100L
                                25L, 50L, 75L -> 50L
                                else -> micro?.bonusTokens ?: 0L
                            }
                            tx.update(ref, mapOf("currentAmount" to BudgetMoney.dollars(next),
                                "highestMilestonePct" to nextMilestone,
                                "updatedAt" to timestamp))
                        }
                        CoachActionType.UPDATE_BUCKET_LIMIT -> {
                            val ref = user.collection("budgets").document(target.id)
                            val latest = tx.get(ref)
                            require(latest.exists() && latest.getString("name") == target.name &&
                                requireNotNull(exactStoredCoachCents(requireNotNull(latest.getDouble("monthlyLimit")))) == target.expectedCents) {
                                "The budget limit changed. Review again."
                            }
                            tx.update(ref, mapOf("monthlyLimit" to draft.amount, "updatedAt" to timestamp))
                        }
                        CoachActionType.UPDATE_MONTHLY_BUDGET -> {
                            require(target.id == "incomeBaselineMonthly")
                            val latest = tx.get(user)
                            val storedBaseline = latest.getDouble("incomeBaselineMonthly") ?: 0.0
                            require(latest.exists() &&
                                requireNotNull(exactStoredCoachCents(storedBaseline)) == target.expectedCents) {
                                "The monthly income baseline changed. Review again."
                            }
                            tx.update(user, mapOf("incomeBaselineMonthly" to draft.amount, "updatedAt" to timestamp))
                        }
                    }

                    // Couple the existing reward to the same commit; no duplicate or lost
                    // reward on a delayed acknowledgement. The reward cap must not block money writes.
                    val spark = rewardProfile?.getLong("sparkTokens")
                    val total = rewardProfile?.getLong("totalTokensEarned")
                    if (spark != null && total != null && spark in 0L..10_000_000L && total in 0L..10_000_000L) {
                        val earned = minOf(reward, 10_000_000L - spark, 10_000_000L - total)
                        if (earned > 0L) tx.update(user, mapOf("sparkTokens" to spark + earned,
                            "totalTokensEarned" to total + earned, "updatedAt" to timestamp))
                    }
                    tx.update(messageRef, mapOf("actionExecuted" to true, "updatedAt" to timestamp))
                    CoachActionReceipt(actionId, now, savingsMajor, savingsGoalCents, accountBalanceDeltaCents)
                }.await()
            }.let { Result.success(it) }
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Confirmation timed out. Check the saved action before trying again."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.UPDATE, path)
            Result.failure(e)
        }
    }

    private fun coachCreatedRecord(
        uid: String,
        draft: CoachConfirmation,
        category: String,
        now: Long,
        accountBalanceDeltaCents: Long? = null
    ): Map<String, Any> {
        val timestamp = FieldValue.serverTimestamp()
        return when (draft.type) {
            CoachActionType.LOG_SPEND -> buildMap {
                put("userId", uid)
                put("title", draft.title.trim())
                put("amount", draft.amount)
                put("categoryId", draft.target.id)
                put("categoryName", category)
                put("moodTag", MoodTag.PLANNED.name)
                put("note", "Logged from Calm Coach")
                put("occurredAtMillis", now)
                put("entryType", TransactionEntryType.EXPENSE.name)
                put("isPreTaxIncome", false)
                put("isTaxDeductible", false)
                if (draft.accountId != null) {
                    put("accountId", draft.accountId)
                    if (accountBalanceDeltaCents != null) {
                        put("accountBalanceDeltaCents", accountBalanceDeltaCents)
                    }
                }
                put("createdAt", timestamp)
                put("updatedAt", timestamp)
            }
            CoachActionType.IMPULSE_PAUSE -> mapOf(
                "userId" to uid, "itemName" to draft.title.trim(), "estimatedPrice" to draft.amount,
                "categoryName" to category, "reasonOne" to "Paused from Calm Coach",
                "reasonTwo" to "Time to consider the purchase", "reasonThree" to "Review after the timer",
                "coolingHours" to draft.coolingHours, "startedAtMillis" to now,
                "unlockAtMillis" to now + draft.coolingHours * 3_600_000L,
                "status" to ImpulseStatus.COOLING.name, "createdAt" to timestamp, "updatedAt" to timestamp
            )
            else -> error("Only new Coach records have a creation payload.")
        }
    }

    /**
     * Undo/redo the reviewed ledger change, never reopen the original AI card.
     * Compare the live record before writing so later user edits are not overwritten.
     */
    override suspend fun reverseCoachAction(
        userId: String, confirmation: CoachConfirmation, receipt: CoachActionReceipt, undo: Boolean
    ): Result<Unit> = try {
        val uid = requireUserId(userId)
        val draft = confirmation.validate()
        val target = draft.target
        require(receipt.id == "coach_${draft.messageId}")
        val user = userDoc(uid)
        withTimeout(FIRESTORE_TIMEOUT_MS) {
            db.runTransaction { tx ->
                val changed = "This record changed since confirmation. Review it in KindBudget instead."
                when (draft.type) {
                    CoachActionType.LOG_SPEND, CoachActionType.IMPULSE_PAUSE -> {
                        val collection = if (draft.type == CoachActionType.LOG_SPEND) "transactions" else "impulseItems"
                        val ref = user.collection(collection).document(receipt.id)
                        val existing = tx.get(ref)
                        val accountRef = if (draft.type == CoachActionType.LOG_SPEND &&
                            draft.accountId != null && receipt.accountBalanceDeltaCents != null
                        ) {
                            user.collection("cashAccounts").document(draft.accountId)
                        } else null
                        val accountSnap = accountRef?.let(tx::get)
                        val expected = coachCreatedRecord(
                            uid,
                            draft,
                            target.name,
                            receipt.occurredAtMillis,
                            receipt.accountBalanceDeltaCents
                        )
                        if (undo) {
                            require(existing.exists() && expected.filterKeys { it != "createdAt" && it != "updatedAt" }
                                .all { (key, value) ->
                                    val actual = existing.get(key)
                                    if (value is Number && actual is Number) actual.toDouble() == value.toDouble()
                                    else actual == value
                                } && existing.data?.keys == expected.keys) { changed }
                            tx.delete(ref)
                            if (accountRef != null && receipt.accountBalanceDeltaCents != null && accountSnap?.exists() == true) {
                                val account = accountSnap.toObject(CashAccount::class.java)
                                if (account != null) {
                                    tx.update(
                                        accountRef,
                                        mapOf(
                                            "balance" to reverseTransactionAccountDelta(account, receipt.accountBalanceDeltaCents),
                                            "updatedAt" to FieldValue.serverTimestamp()
                                        )
                                    )
                                }
                            }
                        } else {
                            require(!existing.exists()) { changed }
                            if (target.id != "general") {
                                val category = tx.get(user.collection("budgets").document(target.id))
                                require(category.exists() && category.getString("name") == target.name) { changed }
                            }
                            if (accountRef != null && receipt.accountBalanceDeltaCents != null) {
                                val account = accountSnap?.takeIf { it.exists() }?.toObject(CashAccount::class.java)
                                require(account != null && account.name == draft.accountName) { changed }
                                tx.update(
                                    accountRef,
                                    mapOf(
                                        "balance" to BudgetMoney.dollars(
                                            BudgetMoney.signedCents(account.balance) + receipt.accountBalanceDeltaCents
                                        ),
                                        "updatedAt" to FieldValue.serverTimestamp()
                                    )
                                )
                            }
                            tx.set(ref, expected)
                        }
                    }
                    CoachActionType.SAVINGS_DEPOSIT, CoachActionType.UPDATE_BUCKET_LIMIT, CoachActionType.UPDATE_MONTHLY_BUDGET -> {
                        val before = requireNotNull(target.expectedCents)
                        val after = if (draft.type == CoachActionType.SAVINGS_DEPOSIT) before + draft.amountCents else draft.amountCents
                        val ref = when (draft.type) {
                            CoachActionType.SAVINGS_DEPOSIT -> user.collection("savingsGoals").document(target.id)
                            CoachActionType.UPDATE_BUCKET_LIMIT -> user.collection("budgets").document(target.id)
                            else -> user
                        }
                        val key = when (draft.type) {
                            CoachActionType.SAVINGS_DEPOSIT -> "currentAmount"
                            CoachActionType.UPDATE_BUCKET_LIMIT -> "monthlyLimit"
                            else -> "incomeBaselineMonthly"
                        }
                        val latest = tx.get(ref)
                        val liveValue = if (draft.type == CoachActionType.UPDATE_MONTHLY_BUDGET) {
                            latest.getDouble(key) ?: 0.0
                        } else {
                            requireNotNull(latest.getDouble(key))
                        }
                        require(latest.exists() && (draft.type == CoachActionType.UPDATE_MONTHLY_BUDGET ||
                            latest.getString("name") == target.name) &&
                            exactStoredCoachCents(liveValue) == (if (undo) after else before)) { changed }
                        val amount = if (undo) before else after
                        val updates = mutableMapOf<String, Any>(key to BudgetMoney.dollars(amount),
                            "updatedAt" to FieldValue.serverTimestamp())
                        if (draft.type == CoachActionType.SAVINGS_DEPOSIT) {
                            val goal = requireNotNull(exactStoredCoachCents(requireNotNull(latest.getDouble("targetAmount"))))
                            updates["highestMilestonePct"] = maxOf(latest.getLong("highestMilestonePct") ?: 0L, milestone(amount, goal))
                        }
                        tx.update(ref, updates)
                    }
                }
                Unit
            }.await()
        }
        Result.success(Unit)
    } catch (e: TimeoutCancellationException) {
        Result.failure(IllegalStateException("Undo or redo timed out. Check your saved records before trying again."))
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Result.failure(e)
    }

    override suspend fun clearCoachMessages(userId: String): Result<Unit> {
        val path = "users/$userId/coachMessages"
        return try {
            val uid = requireUserId(userId)
            // Wait for locally queued writes and require a server view: a cached empty list is
            // never evidence that cloud history has been erased.
            withTimeout(FIRESTORE_TIMEOUT_MS) { db.waitForPendingWrites().await() }
            val messages = userDoc(uid).collection("coachMessages")
            // Page deletions, including messages outside the current visible history window.
            var pages = 0
            while (true) {
                require(pages++ < 100) { "History is still changing. Retry clearing after other devices stop sending." }
                requireUserId(uid)
                val page = withTimeout(FIRESTORE_TIMEOUT_MS) { messages.limit(400).get(Source.SERVER).await() }
                if (page.isEmpty) break
                val batch = db.batch()
                page.documents.forEach { batch.delete(it.reference) }
                withTimeout(FIRESTORE_TIMEOUT_MS) { batch.commit().await() }
            }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Could not confirm that every message was cleared. Reconnect and retry."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    /**
     * Explicit, opt-in full clean-slate reset of financial numbers.
     * Clears logged transactions, debts, bills/reminders, recurring schedules, impulse items,
     * forecast events, and current payday plan; zeroes savings jar progress and cash account
     * balances; preserves profile settings, budget categories, and CRA registered account records.
     */
    override suspend fun resetAllFinancialNumbers(
        userId: String,
        nowMillis: Long,
        newBaselineBudget: Double?
    ): Result<Unit> {
        val path = "users/$userId"
        return try {
            val uid = requireUserId(userId)
            require(nowMillis >= 0L) { "Fresh start millis must be non-negative" }
            val normalizedBaseline = newBaselineBudget?.let {
                val cents = BudgetMoney.nonNegativeCents(it)
                require(cents <= 1_000_000_000L) { "Monthly budget must be between 0 and 10,000,000" }
                BudgetMoney.dollars(cents)
            }
            withTimeout(FIRESTORE_TIMEOUT_MS) { db.waitForPendingWrites().await() }

            val collectionsToClear = listOf(
                "transactions",
                "debts",
                "impulseItems",
                "reminders",
                "recurringRules",
                "plannedEvents"
            )
            for (collectionName in collectionsToClear) {
                val col = userDoc(uid).collection(collectionName)
                var pages = 0
                while (true) {
                    require(pages++ < 100) { "Records are still changing. Retry after other devices stop syncing." }
                    requireUserId(uid)
                    val page = withTimeout(FIRESTORE_TIMEOUT_MS) { col.limit(400).get(Source.SERVER).await() }
                    if (page.isEmpty) break
                    val batch = db.batch()
                    page.documents.forEach { batch.delete(it.reference) }
                    withTimeout(FIRESTORE_TIMEOUT_MS) { batch.commit().await() }
                }
            }

            // Payday plan only allows direct get/delete on 'current' (no list permission).
            val paydayDocRef = userDoc(uid).collection("paydayPlans").document("current")
            val paydaySnap = withTimeout(FIRESTORE_TIMEOUT_MS) { paydayDocRef.get(Source.SERVER).await() }
            if (paydaySnap.exists()) {
                withTimeout(FIRESTORE_TIMEOUT_MS) { paydayDocRef.delete().await() }
            }

            // Reset savings jar balances to $0 while keeping jar names and targets.
            val goalsSnap = withTimeout(FIRESTORE_TIMEOUT_MS) {
                userDoc(uid).collection("savingsGoals").get(Source.SERVER).await()
            }
            goalsSnap.documents.chunked(400).forEach { chunk ->
                val batch = db.batch()
                chunk.forEach { doc ->
                    batch.update(
                        doc.reference,
                        mapOf(
                            "currentAmount" to 0.0,
                            "highestMilestonePct" to 0L,
                            "updatedAt" to FieldValue.serverTimestamp()
                        )
                    )
                }
                withTimeout(FIRESTORE_TIMEOUT_MS) { batch.commit().await() }
            }

            // Reset cash/card account balances to $0 while keeping account names.
            val accountsSnap = withTimeout(FIRESTORE_TIMEOUT_MS) {
                userDoc(uid).collection("cashAccounts").get(Source.SERVER).await()
            }
            accountsSnap.documents.chunked(400).forEach { chunk ->
                val batch = db.batch()
                chunk.forEach { doc ->
                    batch.update(
                        doc.reference,
                        mapOf(
                            "balance" to 0.0,
                            "lastReconciledAtMillis" to nowMillis,
                            "updatedAt" to FieldValue.serverTimestamp()
                        )
                    )
                }
                withTimeout(FIRESTORE_TIMEOUT_MS) { batch.commit().await() }
            }

            val profileUpdates = mutableMapOf<String, Any>(
                "freshStartMillis" to nowMillis,
                "freshStartResetsNumbers" to false,
                "updatedAt" to FieldValue.serverTimestamp()
            )
            if (normalizedBaseline != null) {
                profileUpdates["monthlyIncome"] = normalizedBaseline
            }
            withTimeout(FIRESTORE_TIMEOUT_MS) { userDoc(uid).update(profileUpdates).await() }
            Result.success(Unit)
        } catch (e: TimeoutCancellationException) {
            Result.failure(IllegalStateException("Clean-slate reset timed out — reconnect and retry."))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            handleFirestoreError(e, OperationType.DELETE, path)
            Result.failure(e)
        }
    }

    companion object {
        private const val FIRESTORE_TIMEOUT_MS = 12_000L
    }
}
