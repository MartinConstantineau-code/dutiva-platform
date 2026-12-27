package com.example.data.sync

import android.accounts.Account
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.google.android.gms.tasks.Task
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** User interaction is required before Drive authorization can continue. */
internal class GoogleDriveAuthorizationRequired(val pendingIntent: PendingIntent) : Exception("Google Drive authorization requires user consent")

/**
 * Play-services authorization backed access-token provider. Access tokens stay in the Google
 * Play services cache; KindBudget does not persist them. Cached values are conservatively reused
 * for only five minutes, invalidated after a 401, and cleared when authorization is revoked or expires.
 * When the pairing flow supplies an account email, authorization is bound to that Google account.
 */
internal class GoogleDriveAccessTokenProvider(
    context: Context,
    scope: String = GoogleDriveSyncTransport.DRIVE_FILE_SCOPE,
    accountEmail: String? = null,
) : SyncAccessTokenProvider {
    private val authorizationClient = Identity.getAuthorizationClient(context.applicationContext)
    private val requestedScopes = listOf(Scope(scope))
    private val boundAccount = accountEmail?.takeIf { it.isNotBlank() }?.let { Account(it, "com.google") }
    private val tokenMutex = Mutex()
    private var cachedToken: String? = null
    private var cachedAtMillis = 0L

    override suspend fun accessToken(): String = tokenMutex.withLock {
        val now = System.currentTimeMillis()
        val cached = cachedToken
        if (!cached.isNullOrBlank() && now - cachedAtMillis < CACHE_VALID_MILLIS) return@withLock cached
        val requestBuilder = AuthorizationRequest.builder()
            .setRequestedScopes(requestedScopes)
        boundAccount?.let(requestBuilder::setAccount)
        val request = requestBuilder.build()
        val result = try {
            authorizationClient.authorize(request).awaitResult()
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            throw SyncAuthenticationException("Google Drive authorization is unavailable")
        }
        val token = result.accessToken
        if (!token.isNullOrBlank()) {
            cachedToken = token
            cachedAtMillis = now
            return@withLock token
        }
        val pendingIntent = result.pendingIntent
        if (result.hasResolution() && pendingIntent != null) throw GoogleDriveAuthorizationRequired(pendingIntent)
        throw SyncAuthenticationException("Google Drive access token is unavailable")
    }

    /** Caches the access token returned by the resolved user-consent intent. */
    suspend fun acceptAuthorizationResult(data: Intent): String {
        val result = authorizationClient.getAuthorizationResultFromIntent(data)
        val token = result.accessToken
        if (token.isNullOrBlank()) throw SyncAuthenticationException("Google Drive authorization did not return an access token")
        tokenMutex.withLock {
            cachedToken = token
            cachedAtMillis = System.currentTimeMillis()
        }
        return token
    }

    override suspend fun invalidateToken() {
        tokenMutex.withLock {
            val token = cachedToken
            cachedToken = null
            cachedAtMillis = 0L
            if (!token.isNullOrBlank()) {
                try {
                    authorizationClient.clearToken(
                        ClearTokenRequest.builder().setToken(token).build()
                    ).awaitResult()
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                }
            }
        }
    }

    private suspend fun <T> Task<T>.awaitResult(): T = suspendCancellableCoroutine { continuation ->
        addOnSuccessListener { value -> continuation.resume(value) }
        addOnFailureListener { failure -> continuation.resumeWithException(failure) }
        addOnCanceledListener { continuation.cancel() }
    }

    private companion object {
        const val CACHE_VALID_MILLIS = 5 * 60 * 1000L
    }
}
