package com.example

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.data.ForecastEventRepository
import com.example.data.PaydayPlanRepository
import com.example.data.RegisteredFinanceRepository
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore
import java.util.UUID
import kotlinx.coroutines.tasks.await
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FirestorePersonalFinanceRepositoryBehaviorTest : PersonalFinanceRepositoryBehaviorTest() {
  private lateinit var auth: FirebaseAuth
  private lateinit var firestore: FirebaseFirestore
  private lateinit var context: Context

  @Before
  fun setUpFirebase() {
    val firestoreHost = System.getenv("FIRESTORE_EMULATOR_HOST")
    val authHost = System.getenv("FIREBASE_AUTH_EMULATOR_HOST")
    assumeTrue(
      "Firestore/Auth emulators are not configured",
      !firestoreHost.isNullOrBlank() && !authHost.isNullOrBlank(),
    )

    context = ApplicationProvider.getApplicationContext()
    val options = FirebaseOptions.Builder()
      .setProjectId("demo-no-project")
      .setApplicationId("1:1234567890:android:abcdef1234567890")
      .setApiKey("fake-api-key")
      .build()
    val app = FirebaseApp.initializeApp(context, options, "personal-behavior-" + UUID.randomUUID())
    auth = FirebaseAuth.getInstance(app)
    firestore = FirebaseFirestore.getInstance(app, context.getString(R.string.firestore_database_id))
    firestoreHost!!.hostPort().let { (host, port) -> firestore.useEmulator(host, port) }
    authHost!!.hostPort().let { (host, port) -> auth.useEmulator(host, port) }
  }

  override suspend fun newSubject(): RepositorySubject {
    auth.signOut()
    val credential = auth.signInAnonymously().await()
    val ownerId = checkNotNull(credential.user?.uid) { "Anonymous emulator sign-in did not return a uid" }
    return RepositorySubject(
      PaydayPlanRepository(context, ownerId, auth, firestore),
      ForecastEventRepository(context, ownerId, auth, firestore),
      RegisteredFinanceRepository(context, ownerId, auth, firestore),
    )
  }

  private fun String.hostPort(): Pair<String, Int> {
    val separator = lastIndexOf(':')
    require(separator > 0) { "Expected host:port, got $this" }
    return substring(0, separator) to substring(separator + 1).toInt()
  }
}
