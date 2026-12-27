package com.example

import com.example.data.OperationType
import com.example.data.handleFirestoreError
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class FirestoreErrorHandlerTest {
  @Test
  fun `error diagnostics omit identifiers secrets and raw exception messages`() {
    val result = handleFirestoreError(
      IllegalStateException("secret token for person@example.com at users/secret-user-id"),
      OperationType.UPDATE,
      "users/secret-user-id/budgets/private-document-id",
    )

    assertFalse(result.contains("secret token"))
    assertFalse(result.contains("person@example.com"))
    assertFalse(result.contains("secret-user-id"))
    assertFalse(result.contains("private-document-id"))
    val json = JSONObject(result)
    assertEquals("IllegalStateException", json.getString("errorType"))
    assertEquals("update", json.getString("operationType"))
    assertEquals("users/<id>/budgets/<id>", json.getString("pathShape"))
  }
}
