package com.example.data.sync

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential.Companion.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
import kotlinx.coroutines.CancellationException

internal class GoogleDriveAccountSelectionUnavailable : IllegalStateException("Google account selection is unavailable")
internal class GoogleDriveAccountSelectionCancelled : IllegalStateException("Google account selection was cancelled")

/** Selects the Google account locally for Drive binding; this does not sign the user into Firebase. */
internal object GoogleDriveAccountSelection {
    @SuppressLint("DiscouragedApi") // google-services.json is optional in offline/unit-test builds.
    fun configuredWebClientId(context: Context): String? {
        val resourceId = context.resources.getIdentifier("default_web_client_id", "string", context.packageName)
        if (resourceId == 0) return null
        return runCatching { context.getString(resourceId).takeIf { it.isNotBlank() } }.getOrNull()
    }

    suspend fun chooseAccount(context: Context): String {
        val activity = context.findActivity() ?: throw GoogleDriveAccountSelectionUnavailable()
        val clientId = configuredWebClientId(context) ?: throw GoogleDriveAccountSelectionUnavailable()
        val googleIdOption = GetGoogleIdOption.Builder()
            .setFilterByAuthorizedAccounts(false)
            .setServerClientId(clientId)
            .setAutoSelectEnabled(false)
            .build()
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(googleIdOption)
            .build()
        val credential = try {
            CredentialManager.create(context).getCredential(activity, request).credential
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: GetCredentialCancellationException) {
            throw GoogleDriveAccountSelectionCancelled()
        } catch (_: NoCredentialException) {
            throw GoogleDriveAccountSelectionUnavailable()
        } catch (_: Exception) {
            throw GoogleDriveAccountSelectionUnavailable()
        }
        if (credential !is CustomCredential || credential.type != TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
            throw GoogleDriveAccountSelectionUnavailable()
        }
        val googleCredential = GoogleIdTokenCredential.createFrom(credential.data)
        val email = googleCredential.email?.trim().orEmpty()
        if (!email.matches(Regex("[^@\\s]+@[^@\\s]+"))) throw GoogleDriveAccountSelectionUnavailable()
        return email
    }

    private tailrec fun Context.findActivity(): Activity? = when (this) {
        is Activity -> this
        is ContextWrapper -> baseContext.findActivity()
        else -> null
    }
}
