package com.example.data

import android.util.Log
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.CancellationException
import org.json.JSONObject

enum class OperationType(val value: String) {
    CREATE("create"),
    UPDATE("update"),
    DELETE("delete"),
    LIST("list"),
    GET("get"),
    WRITE("write"),
}

fun handleFirestoreError(
    exception: Throwable,
    operationType: OperationType,
    path: String?
): String {
    val causes = generateSequence(exception) { it.cause }.toList()
    val firestoreError = causes.filterIsInstance<FirebaseFirestoreException>().firstOrNull()
    val rootError = firestoreError
        ?: causes.firstOrNull { it !is CancellationException }
        ?: exception

    val signedIn = runCatching { FirebaseAuth.getInstance().currentUser != null }.getOrDefault(false)
    val errorInfoJson = JSONObject().apply {
        put("errorType", rootError.javaClass.simpleName.ifBlank { "Throwable" })
        put("errorCode", firestoreError?.code?.name)
        put("operationType", operationType.value)
        put("pathShape", redactedPathShape(path))
        put("signedIn", signedIn)
    }

    val jsonString = errorInfoJson.toString()
    Log.e("FirestoreError", "Firestore Error: $jsonString")
    return jsonString
}

private fun redactedPathShape(path: String?): String? {
    if (path.isNullOrBlank()) return null
    return path.split('/')
        .filter { it.isNotBlank() }
        .mapIndexed { index, segment -> if (index % 2 == 0) segment else "<id>" }
        .joinToString("/")
}
