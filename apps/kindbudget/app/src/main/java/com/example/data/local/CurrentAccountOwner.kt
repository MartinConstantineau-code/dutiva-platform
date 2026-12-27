package com.example.data.local

import android.content.Context
import com.google.firebase.auth.FirebaseAuth

/** Resolves the owner currently entitled to device-local surfaces: cloud first, then the explicit local account. */
object CurrentAccountOwner {
    fun currentOwnerId(context: Context): String? =
        runCatching { FirebaseAuth.getInstance().currentUser?.uid }.getOrNull()
            ?: LocalIdentityStore(context.applicationContext).currentAccount()?.ownerId
}
