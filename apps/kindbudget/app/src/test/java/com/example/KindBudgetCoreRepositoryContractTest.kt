package com.example

import com.example.data.KindBudgetCoreRepository
import com.example.data.KindBudgetRepository
import java.lang.reflect.Method
import kotlin.coroutines.Continuation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KindBudgetCoreRepositoryContractTest {
  @Test
  fun `firestore repository exposes every core contract method with matching JVM signature`() {
    val firestoreMethods = KindBudgetRepository::class.java.declaredMethods
      .filter { !it.name.contains("\$default") }
      .associateBy { it.contractName() }

    val missing = mutableListOf<String>()
    val mismatched = mutableListOf<String>()

    KindBudgetCoreRepository::class.java.declaredMethods
      .filter { !it.name.contains("\$default") }
      .sortedBy { it.contractName() }
      .forEach { contractMethod ->
        val firestoreMethod = firestoreMethods[contractMethod.contractName()]
        if (firestoreMethod == null) {
          missing += contractMethod.contractName()
        } else if (!sameSignature(contractMethod, firestoreMethod)) {
          mismatched += "${contractMethod.contractName()}: contract=${contractMethod.signature()} firestore=${firestoreMethod.signature()}"
        }
      }

    assertEquals("Missing Firestore methods: $missing", emptyList<String>(), missing)
    assertEquals("Mismatched Firestore signatures: $mismatched", emptyList<String>(), mismatched)
    assertTrue(KindBudgetCoreRepository::class.java.isAssignableFrom(KindBudgetRepository::class.java))
    assertNotNull(firestoreMethods["addTransaction"])
  }

  private fun Method.contractName(): String = name.substringBefore("-").substringBefore('$')

  private fun sameSignature(contract: Method, implementation: Method): Boolean =
    contract.parameterTypes.toList() == implementation.parameterTypes.toList() &&
      contract.returnType == implementation.returnType

  private fun Method.signature(): String =
    parameterTypes.joinToString(",", prefix = "$name(", postfix = "):${returnType.name}") {
      if (Continuation::class.java.isAssignableFrom(it)) "Continuation" else it.name
    }
}
