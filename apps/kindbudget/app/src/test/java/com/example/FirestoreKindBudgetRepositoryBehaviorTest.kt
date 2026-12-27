package com.example

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.data.CashAccount
import com.example.data.CashAccountType
import com.example.data.KindBudgetRepository
import com.example.data.MoodTag
import com.example.data.RecurringCadence
import com.example.data.RecurringRule
import com.example.data.TransactionEntryType
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import java.util.UUID
import kotlinx.coroutines.tasks.await
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * Runs the shared core-repository behavior suite against the real Firestore implementation.
 * It is active when firebase-tools exports FIRESTORE_EMULATOR_HOST and
 * FIREBASE_AUTH_EMULATOR_HOST, and skipped in ordinary JVM unit-test runs without emulators.
 */
@RunWith(RobolectricTestRunner::class)
class FirestoreKindBudgetRepositoryBehaviorTest : KindBudgetCoreRepositoryBehaviorTest() {
  private lateinit var auth: FirebaseAuth
  private lateinit var firestore: FirebaseFirestore

  @Before
  fun setUpFirebase() {
    val firestoreHost = System.getenv("FIRESTORE_EMULATOR_HOST")
    val authHost = System.getenv("FIREBASE_AUTH_EMULATOR_HOST")
    assumeTrue(
      "Firestore/Auth emulators are not configured",
      !firestoreHost.isNullOrBlank() && !authHost.isNullOrBlank(),
    )

    val context = ApplicationProvider.getApplicationContext<Context>()
    val options = FirebaseOptions.Builder()
      .setProjectId("demo-no-project")
      .setApplicationId("1:1234567890:android:abcdef1234567890")
      .setApiKey("fake-api-key")
      .build()
    val app = FirebaseApp.initializeApp(context, options, "behavior-" + UUID.randomUUID())
    auth = FirebaseAuth.getInstance(app)
    firestore = FirebaseFirestore.getInstance(app)
    firestoreHost!!.hostPort().let { (host, port) -> firestore.useEmulator(host, port) }
    authHost!!.hostPort().let { (host, port) -> auth.useEmulator(host, port) }
  }

  override suspend fun newSubject(): RepositorySubject {
    auth.signOut()
    val credential = auth.signInAnonymously().await()
    val ownerId = checkNotNull(credential.user?.uid) { "Anonymous emulator sign-in did not return a uid" }
    return RepositorySubject(KindBudgetRepository(firestore, auth), ownerId)
  }

  @Test
  fun `firestore linked card payment update and delete keep both balances linked`() = behaviorTest {
    val (repository, ownerId) = newSubject()
    seedAccount(ownerId, "chequing", CashAccountType.CHEQUING, 874.50)
    seedAccount(ownerId, "card", CashAccountType.CREDIT_CARD, 74.50)
    firestore.collection("users").document(ownerId)
      .collection("transactions").document("payment")
      .set(hashMapOf(
        "userId" to ownerId,
        "title" to "Card payment: Visa",
        "amount" to 125.50,
        "categoryId" to "transfer",
        "categoryName" to "Transfer",
        "moodTag" to MoodTag.PLANNED.name,
        "note" to "Paid Visa from Everyday",
        "occurredAtMillis" to 1_700_000_000_000L,
        "entryType" to TransactionEntryType.TRANSFER.name,
        "isPreTaxIncome" to false,
        "isTaxDeductible" to false,
        "accountId" to "chequing",
        "accountBalanceDeltaCents" to -12_550L,
        "transferToAccountId" to "card",
        "createdAt" to FieldValue.serverTimestamp(),
        "updatedAt" to FieldValue.serverTimestamp(),
      )).await()

    repository.updateTransaction(
      userId = ownerId,
      transactionId = "payment",
      title = "Card payment: Visa",
      amount = 100.0,
      categoryId = "transfer",
      categoryName = "Transfer",
      moodTag = MoodTag.PLANNED,
      note = "Paid Visa from Everyday",
      entryType = TransactionEntryType.TRANSFER,
      occurredAtMillis = 1_700_000_000_000L,
    ).requireSuccess()
    org.junit.Assert.assertEquals(900.0, cashAccount(ownerId, "chequing")!!.balance, 0.000001)
    org.junit.Assert.assertEquals(100.0, cashAccount(ownerId, "card")!!.balance, 0.000001)

    repository.deleteTransaction(ownerId, "payment").requireSuccess()
    org.junit.Assert.assertEquals(1000.0, cashAccount(ownerId, "chequing")!!.balance, 0.000001)
    org.junit.Assert.assertEquals(200.0, cashAccount(ownerId, "card")!!.balance, 0.000001)
  }

  private suspend fun seedAccount(ownerId: String, accountId: String, type: CashAccountType, balance: Double) {
    firestore.collection("users").document(ownerId)
      .collection("cashAccounts").document(accountId)
      .set(hashMapOf(
        "userId" to ownerId,
        "name" to accountId,
        "accountType" to type.name,
        "balance" to balance,
        "creditLimit" to 0.0,
        "defaultAccount" to false,
        "lastReconciledAtMillis" to 0L,
        "createdAt" to FieldValue.serverTimestamp(),
        "updatedAt" to FieldValue.serverTimestamp(),
      )).await()
  }

  private fun String.hostPort(): Pair<String, Int> {
    val separator = lastIndexOf(':')
    require(separator > 0) { "Expected host:port, got $this" }
    return substring(0, separator) to substring(separator + 1).toInt()
  }

  override suspend fun seedCashAccount(ownerId: String, accountId: String, balance: Double) {
    firestore.collection("users").document(ownerId)
      .collection("cashAccounts").document(accountId)
      .set(hashMapOf(
        "userId" to ownerId,
        "name" to "Chequing",
        "accountType" to CashAccountType.CHEQUING.name,
        "balance" to balance,
        "creditLimit" to 0.0,
        "defaultAccount" to false,
        "lastReconciledAtMillis" to 0L,
        "createdAt" to FieldValue.serverTimestamp(),
        "updatedAt" to FieldValue.serverTimestamp(),
      )).await()
  }

  override suspend fun reconcileCashAccount(ownerId: String, accountId: String, balance: Double, cutoffMillis: Long) {
    firestore.collection("users").document(ownerId)
      .collection("cashAccounts").document(accountId)
      .update(mapOf(
        "balance" to balance,
        "lastReconciledAtMillis" to cutoffMillis,
        "updatedAt" to FieldValue.serverTimestamp(),
      )).await()
  }

  override suspend fun cashAccount(ownerId: String, accountId: String): CashAccount? {
    val snapshot = firestore.collection("users").document(ownerId)
      .collection("cashAccounts").document(accountId)
      .get(Source.SERVER).await()
    if (!snapshot.exists()) return null
    return snapshot.toObject(CashAccount::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
  }

  override suspend fun seedRecurringRule(ownerId: String, ruleId: String, accountId: String) {
    firestore.collection("users").document(ownerId)
      .collection("recurringRules").document(ruleId)
      .set(hashMapOf(
        "userId" to ownerId,
        "title" to "Paycheque",
        "amount" to 1000.0,
        "entryType" to TransactionEntryType.INCOME.name,
        "categoryId" to "income",
        "categoryName" to "Income",
        "accountId" to accountId,
        "cadence" to RecurringCadence.MONTHLY.name,
        "nextDueAtMillis" to 1_700_000_000_000L,
        "autoLogEnabled" to false,
        "active" to true,
        "lastLoggedPeriodKey" to "",
        "createdAt" to FieldValue.serverTimestamp(),
        "updatedAt" to FieldValue.serverTimestamp(),
      )).await()
  }

  override suspend fun recurringRule(ownerId: String, ruleId: String): RecurringRule? {
    val snapshot = firestore.collection("users").document(ownerId)
      .collection("recurringRules").document(ruleId)
      .get(Source.SERVER).await()
    if (!snapshot.exists()) return null
    return snapshot.toObject(RecurringRule::class.java, DocumentSnapshot.ServerTimestampBehavior.ESTIMATE)
  }

}
