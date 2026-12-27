package com.example.data.local

import android.content.Context
import java.util.UUID

/** Stable on-device account identity. It is not a credential and grants no cloud access. */
data class LocalAccountIdentity(
    val ownerId: String,
    val displayName: String,
    val createdAtMillis: Long,
    val linkedCloudUserId: String?,
)

class LocalIdentityStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun currentAccount(): LocalAccountIdentity? {
        val ownerId = prefs.getString(KEY_OWNER, null) ?: return null
        val created = prefs.getLong(KEY_CREATED, 0L)
        if (!ownerId.matches(Regex("local_[a-f0-9]{32}")) || created <= 0L) return null
        return LocalAccountIdentity(
            ownerId = ownerId,
            displayName = prefs.getString(KEY_DISPLAY_NAME, DEFAULT_DISPLAY_NAME) ?: DEFAULT_DISPLAY_NAME,
            createdAtMillis = created,
            linkedCloudUserId = prefs.getString(KEY_LINKED_CLOUD, null),
        )
    }

    fun getOrCreateAccount(nowMillis: Long = System.currentTimeMillis()): LocalAccountIdentity =
        currentAccount() ?: run {
            val identity = LocalAccountIdentity(
                ownerId = "local_" + UUID.randomUUID().toString().replace("-", ""),
                displayName = DEFAULT_DISPLAY_NAME,
                createdAtMillis = nowMillis,
                linkedCloudUserId = null,
            )
            prefs.edit()
                .putString(KEY_OWNER, identity.ownerId)
                .putString(KEY_DISPLAY_NAME, identity.displayName)
                .putLong(KEY_CREATED, identity.createdAtMillis)
                .apply()
            identity
        }

    fun isEntryEnabled(): Boolean = prefs.getBoolean(KEY_ENTRY_ENABLED, false)

    fun markEntryEnabled() {
        prefs.edit().putBoolean(KEY_ENTRY_ENABLED, true).apply()
    }

    fun markEntryDisabled() {
        prefs.edit().putBoolean(KEY_ENTRY_ENABLED, false).apply()
    }

    fun rename(displayName: String) {
        val clean = displayName.trim().take(60).ifBlank { DEFAULT_DISPLAY_NAME }
        prefs.edit().putString(KEY_DISPLAY_NAME, clean).apply()
    }

    fun linkCloudAccount(cloudUserId: String) {
        require(cloudUserId.matches(Regex("[a-zA-Z0-9_-]{3,128}"))) { "Invalid cloud user id" }
        prefs.edit().putString(KEY_LINKED_CLOUD, cloudUserId).apply()
    }

    fun unlinkCloudAccount() {
        prefs.edit().remove(KEY_LINKED_CLOUD).apply()
    }

    private companion object {
        const val PREFS = "kindbudget_local_identity"
        const val KEY_OWNER = "owner_id"
        const val KEY_DISPLAY_NAME = "display_name"
        const val KEY_CREATED = "created_at"
        const val KEY_LINKED_CLOUD = "linked_cloud_user_id"
        const val KEY_ENTRY_ENABLED = "local_entry_enabled"
        const val DEFAULT_DISPLAY_NAME = "Friend"
    }
}
