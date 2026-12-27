@file:Suppress("DEPRECATION") // Material secure text-field migration is tracked separately.

package com.example.ui.screens

import android.app.Activity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.PersonalFinanceStoreFactory
import com.example.data.local.LocalDocumentEntity
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalMutationOperations
import com.example.data.local.SyncConflictEntity
import com.example.data.local.SyncConflictResolution
import com.example.data.sync.GoogleDriveAccountSelection
import com.example.data.sync.GoogleDriveAccountSelectionCancelled
import com.example.data.sync.GoogleDriveAccountSelectionUnavailable
import com.example.data.sync.GoogleDriveAuthorizationRequired
import com.example.data.sync.GoogleDriveSyncConfigurationException
import com.example.data.sync.GoogleDriveSyncNotPairedException
import com.example.data.sync.GoogleDriveSyncRuntime
import com.example.data.sync.GoogleDriveSyncSettings
import com.example.data.sync.DosyncDeviceStatus
import com.example.data.sync.SyncAuthenticationException
import com.example.data.sync.SyncQuotaException
import com.example.data.sync.SyncVaultAlreadyExistsException
import com.example.data.sync.SyncVaultNotFoundException
import com.example.data.sync.SyncVaultPassphraseException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.DateFormat
import java.util.Date
import org.json.JSONObject
import java.math.BigDecimal
import java.text.NumberFormat
import java.util.Locale

private enum class DrivePairingMode { CREATE, JOIN }
private enum class DrivePendingOperation { CREATE, JOIN, SYNC, DEVICES, REVOKE, COMPACT }

private data class DrivePendingAuthorization(
    val operation: DrivePendingOperation,
    val accountEmail: String,
    val targetDeviceId: String? = null,
)

private data class DriveConflictChoice(
    val conflict: SyncConflictEntity,
    val resolution: SyncConflictResolution,
)

private data class DriveConflictGroup(
    val key: String,
    val rows: List<SyncConflictEntity>,
)

@Composable
internal fun GoogleDriveSyncScreen(userId: String, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val isLocalAccount = remember(userId) { PersonalFinanceStoreFactory.isLocalOwner(userId) }
    val runtime = remember(context) { GoogleDriveSyncRuntime(context.applicationContext) }

    var settings by remember(userId) { mutableStateOf<GoogleDriveSyncSettings?>(null) }
    var settingsLoaded by remember(userId) { mutableStateOf(false) }
    var configurationFailed by remember(userId) { mutableStateOf(false) }
    var mode by remember(userId) { mutableStateOf<DrivePairingMode?>(null) }
    var accountEmail by remember(userId) { mutableStateOf("") }
    var passphrase by remember(userId) { mutableStateOf("") }
    var repeatPassphrase by remember(userId) { mutableStateOf("") }
    var busy by remember(userId) { mutableStateOf(false) }
    var message by remember(userId) { mutableStateOf<String?>(null) }
    var confirmUnpair by remember(userId) { mutableStateOf(false) }
    var devices by remember(userId) { mutableStateOf<List<DosyncDeviceStatus>?>(null) }
    var devicePendingRevocation by remember(userId) { mutableStateOf<DosyncDeviceStatus?>(null) }
    var confirmCompact by remember(userId) { mutableStateOf(false) }
    var pendingAuthorization by remember(userId) { mutableStateOf<DrivePendingAuthorization?>(null) }
    var pendingConflictResolution by remember(userId) { mutableStateOf<DriveConflictChoice?>(null) }
    val authorizationLauncherState = remember(userId) { mutableStateOf<((IntentSenderRequest) -> Unit)?>(null) }
    val conflicts by remember(userId, runtime, settings?.vaultOwnerId) { runtime.observeSyncConflicts(userId) }.collectAsState(initial = emptyList())
    val conflictDocuments: suspend (SyncConflictEntity) -> LocalDocumentEntity? = remember(runtime, userId) {
        { conflict: SyncConflictEntity -> runtime.conflictDocument(userId, conflict.collection, conflict.documentId) }
    }

    LaunchedEffect(userId) {
        settingsLoaded = false
        configurationFailed = false
        val loaded = withContext(Dispatchers.IO) {
            try {
                runtime.currentSettings()
            } catch (_: GoogleDriveSyncConfigurationException) {
                configurationFailed = true
                null
            }
        }
        settings = loaded
        accountEmail = loaded?.accountEmail.orEmpty()
        settingsLoaded = true
    }

    fun back() {
        if (!busy) {
            if (mode == null) onBack() else {
                mode = null
                passphrase = ""
                repeatPassphrase = ""
                message = null
            }
        }
    }
    BackHandler { back() }

    suspend fun runPairing(createVault: Boolean) {
        val email = accountEmail.trim()
        var waitingForAuthorization = false
        busy = true
        message = null
        try {
            val secret = passphrase.toCharArray()
            val paired = try {
                runtime.pair(userId, email, secret, createVault)
            } finally {
                secret.fill('\u0000')
            }
            settings = paired
            configurationFailed = false
            mode = null
            passphrase = ""
            repeatPassphrase = ""
            message = resources.getString(if (createVault) R.string.drive_sync_pair_created else R.string.drive_sync_pair_joined)
        } catch (required: GoogleDriveAuthorizationRequired) {
            val launchAuthorization = authorizationLauncherState.value
            if (launchAuthorization == null) {
                message = resources.getString(R.string.drive_sync_auth_failed)
            } else {
                waitingForAuthorization = true
                pendingAuthorization = DrivePendingAuthorization(
                    if (createVault) DrivePendingOperation.CREATE else DrivePendingOperation.JOIN,
                    email,
                )
                launchAuthorization(IntentSenderRequest.Builder(required.pendingIntent.intentSender).build())
            }
        } catch (_: SyncVaultAlreadyExistsException) {
            message = resources.getString(R.string.drive_sync_vault_exists)
        } catch (_: SyncVaultNotFoundException) {
            message = resources.getString(R.string.drive_sync_vault_missing)
        } catch (_: SyncVaultPassphraseException) {
            message = resources.getString(R.string.drive_sync_wrong_passphrase)
        } catch (_: SyncAuthenticationException) {
            message = resources.getString(R.string.drive_sync_auth_failed)
        } catch (_: SyncQuotaException) {
            message = resources.getString(R.string.drive_sync_quota_failed)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            message = resources.getString(R.string.drive_sync_failed)
        } finally {
            if (!waitingForAuthorization) busy = false
        }
    }

    suspend fun runManualSync() {
        val current = settings
        var waitingForAuthorization = false
        busy = true
        message = null
        try {
            val result = runtime.syncNow(userId)
            message = if (result.publish == null) {
                resources.getString(
                    R.string.drive_sync_sync_no_publish,
                    result.pull.batchesRead,
                    result.pull.applied,
                    result.pull.conflicts,
                )
            } else {
                resources.getString(
                    R.string.drive_sync_sync_result,
                    result.pull.batchesRead,
                    result.pull.applied,
                    result.pull.conflicts,
                    result.publish.operationCount,
                )
            }
        } catch (required: GoogleDriveAuthorizationRequired) {
            val email = current?.accountEmail.orEmpty()
            if (email.isBlank()) {
                message = resources.getString(R.string.drive_sync_auth_failed)
            } else {
                val launchAuthorization = authorizationLauncherState.value
                if (launchAuthorization == null) {
                    message = resources.getString(R.string.drive_sync_auth_failed)
                } else {
                    waitingForAuthorization = true
                    pendingAuthorization = DrivePendingAuthorization(DrivePendingOperation.SYNC, email)
                    launchAuthorization(IntentSenderRequest.Builder(required.pendingIntent.intentSender).build())
                }
            }
        } catch (_: SyncAuthenticationException) {
            message = resources.getString(R.string.drive_sync_auth_failed)
        } catch (_: SyncQuotaException) {
            message = resources.getString(R.string.drive_sync_quota_failed)
        } catch (_: GoogleDriveSyncConfigurationException) {
            configurationFailed = true
            settings = null
            message = resources.getString(R.string.drive_sync_config_failed)
        } catch (_: GoogleDriveSyncNotPairedException) {
            settings = null
            message = resources.getString(R.string.drive_sync_not_paired)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            message = resources.getString(R.string.drive_sync_failed)
        } finally {
            if (!waitingForAuthorization) busy = false
        }
    }

    suspend fun runLoadDevices() {
        val current = settings
        var waitingForAuthorization = false
        busy = true
        message = null
        try {
            devices = runtime.listDevices()
        } catch (required: GoogleDriveAuthorizationRequired) {
            val email = current?.accountEmail.orEmpty()
            val launchAuthorization = authorizationLauncherState.value
            if (email.isBlank() || launchAuthorization == null) {
                message = resources.getString(R.string.drive_sync_auth_failed)
            } else {
                waitingForAuthorization = true
                pendingAuthorization = DrivePendingAuthorization(DrivePendingOperation.DEVICES, email)
                launchAuthorization(IntentSenderRequest.Builder(required.pendingIntent.intentSender).build())
            }
        } catch (_: SyncAuthenticationException) {
            message = resources.getString(R.string.drive_sync_auth_failed)
        } catch (_: SyncQuotaException) {
            message = resources.getString(R.string.drive_sync_quota_failed)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            message = resources.getString(R.string.drive_sync_devices_failed)
        } finally {
            if (!waitingForAuthorization) busy = false
        }
    }

    suspend fun runRevokeDevice(targetDeviceId: String) {
        val current = settings
        var waitingForAuthorization = false
        busy = true
        message = null
        try {
            runtime.revokeDevice(targetDeviceId)
            devices = runtime.listDevices()
            message = resources.getString(R.string.drive_sync_device_revoked_message)
        } catch (required: GoogleDriveAuthorizationRequired) {
            val email = current?.accountEmail.orEmpty()
            val launchAuthorization = authorizationLauncherState.value
            if (email.isBlank() || launchAuthorization == null) {
                message = resources.getString(R.string.drive_sync_auth_failed)
            } else {
                waitingForAuthorization = true
                pendingAuthorization = DrivePendingAuthorization(DrivePendingOperation.REVOKE, email, targetDeviceId)
                launchAuthorization(IntentSenderRequest.Builder(required.pendingIntent.intentSender).build())
            }
        } catch (_: SyncAuthenticationException) {
            message = resources.getString(R.string.drive_sync_auth_failed)
        } catch (_: SyncQuotaException) {
            message = resources.getString(R.string.drive_sync_quota_failed)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            message = resources.getString(R.string.drive_sync_device_revoke_failed)
        } finally {
            if (!waitingForAuthorization) busy = false
        }
    }

    suspend fun runCompactVault() {
        val current = settings
        var waitingForAuthorization = false
        busy = true
        message = null
        try {
            val result = runtime.compactVault(userId)
            message = resources.getString(
                R.string.drive_sync_compact_result,
                result.documentCount,
                result.coverageDeviceCount,
                result.deletedBatchCount,
                result.pendingAcknowledgementCount,
            )
        } catch (required: GoogleDriveAuthorizationRequired) {
            val email = current?.accountEmail.orEmpty()
            val launchAuthorization = authorizationLauncherState.value
            if (email.isBlank() || launchAuthorization == null) {
                message = resources.getString(R.string.drive_sync_auth_failed)
            } else {
                waitingForAuthorization = true
                pendingAuthorization = DrivePendingAuthorization(DrivePendingOperation.COMPACT, email)
                launchAuthorization(IntentSenderRequest.Builder(required.pendingIntent.intentSender).build())
            }
        } catch (_: SyncAuthenticationException) {
            message = resources.getString(R.string.drive_sync_auth_failed)
        } catch (_: SyncQuotaException) {
            message = resources.getString(R.string.drive_sync_quota_failed)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            message = resources.getString(R.string.drive_sync_compact_failed)
        } finally {
            if (!waitingForAuthorization) busy = false
        }
    }

    fun runConflictResolution(choice: DriveConflictChoice) {
        scope.launch {
            busy = true
            message = null
            try {
                val resolved = runtime.resolveConflict(userId, choice.conflict, choice.resolution)
                message = resources.getString(
                    if (resolved) R.string.drive_sync_conflict_resolved else R.string.drive_sync_conflict_missing
                )
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                message = resources.getString(R.string.drive_sync_conflict_failed)
            } finally {
                busy = false
            }
        }
    }

    val authorizationLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { result ->
        val pending = pendingAuthorization
        val data = result.data
        pendingAuthorization = null
        if (pending == null || result.resultCode != Activity.RESULT_OK || data == null) {
            busy = false
            message = resources.getString(R.string.drive_sync_auth_cancelled)
        } else {
            scope.launch {
                try {
                    runtime.accessTokenProvider(pending.accountEmail).acceptAuthorizationResult(data)
                    when (pending.operation) {
                        DrivePendingOperation.CREATE -> runPairing(true)
                        DrivePendingOperation.JOIN -> runPairing(false)
                        DrivePendingOperation.SYNC -> runManualSync()
                        DrivePendingOperation.DEVICES -> runLoadDevices()
                        DrivePendingOperation.REVOKE -> pending.targetDeviceId?.let { runRevokeDevice(it) }
                        DrivePendingOperation.COMPACT -> runCompactVault()
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    busy = false
                    message = resources.getString(R.string.drive_sync_auth_failed)
                }
            }
        }
    }

    LaunchedEffect(authorizationLauncher) {
        authorizationLauncherState.value = { request -> authorizationLauncher.launch(request) }
    }

    Box(
        modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .statusBarsPadding()
            .navigationBarsPadding(),
        contentAlignment = Alignment.TopCenter
    ) {
        Column(
            Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .padding(horizontal = 20.dp, vertical = 14.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
                ) {
                    IconButton(
                        onClick = ::back,
                        enabled = !busy,
                        modifier = Modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp)
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = stringResource(R.string.drive_sync_back)
                        )
                    }
                }
                Column {
                    Text(
                        text = stringResource(R.string.drive_sync_title),
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.semantics { heading() }
                    )
                    Text(
                        text = stringResource(R.string.drive_sync_subtitle),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }

            Spacer(modifier = Modifier.height(16.dp))
            Column(
                Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                message?.let {
                    Text(
                        it,
                        color = MaterialTheme.colorScheme.onSurface,
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }
                    )
                }

                if (!isLocalAccount) {
                    Text(stringResource(R.string.drive_sync_local_only), style = MaterialTheme.typography.bodyLarge)
                } else if (!settingsLoaded) {
                    Text(stringResource(R.string.drive_sync_loading), style = MaterialTheme.typography.bodyLarge)
                } else if (settings == null) {
                    if (configurationFailed) {
                        Text(stringResource(R.string.drive_sync_config_failed), color = MaterialTheme.colorScheme.error)
                        OutlinedButton(
                            onClick = {
                                runtime.unpair()
                                configurationFailed = false
                                message = resources.getString(R.string.drive_sync_unpaired)
                            },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
                        ) { Text(stringResource(R.string.drive_sync_unpair)) }
                    } else {
                        NotPairedContent(
                            accountEmail = accountEmail,
                            mode = mode,
                            passphrase = passphrase,
                            repeatPassphrase = repeatPassphrase,
                            busy = busy,
                            onMode = {
                                mode = it
                                passphrase = ""
                                repeatPassphrase = ""
                                message = null
                            },
                            onPassphrase = { passphrase = it },
                            onRepeatPassphrase = { repeatPassphrase = it },
                            onChooseAccount = {
                                scope.launch {
                                    busy = true
                                    message = null
                                    try {
                                        accountEmail = GoogleDriveAccountSelection.chooseAccount(context)
                                    } catch (_: GoogleDriveAccountSelectionCancelled) {
                                        message = resources.getString(R.string.drive_sync_account_cancelled)
                                    } catch (_: GoogleDriveAccountSelectionUnavailable) {
                                        message = resources.getString(R.string.drive_sync_account_unavailable)
                                    } catch (e: CancellationException) {
                                        throw e
                                    } catch (_: Exception) {
                                        message = resources.getString(R.string.drive_sync_account_unavailable)
                                    } finally {
                                        busy = false
                                    }
                                }
                            },
                            onSubmit = {
                                val email = accountEmail.trim()
                                if (passphrase.length < 12) {
                                    message = resources.getString(R.string.drive_sync_passphrase_short)
                                } else if (mode == DrivePairingMode.CREATE && passphrase != repeatPassphrase) {
                                    message = resources.getString(R.string.drive_sync_passphrase_mismatch)
                                } else if (email.isBlank()) {
                                    message = resources.getString(R.string.drive_sync_account_missing)
                                } else {
                                    scope.launch { runPairing(mode == DrivePairingMode.CREATE) }
                                }
                            }
                        )
                    }
                } else {
                    PairedContent(
                        settings = settings!!,
                        conflicts = latestConflicts(conflicts),
                        conflictRows = conflicts,
                        busy = busy,
                        loadDocument = conflictDocuments,
                        onSyncNow = { scope.launch { runManualSync() } },
                        onResolveConflict = { conflict, resolution ->
                            pendingConflictResolution = DriveConflictChoice(conflict, resolution)
                        },
                        onUnpair = { confirmUnpair = true },
                        devices = devices,
                        onLoadDevices = { scope.launch { runLoadDevices() } },
                        onRevokeDevice = { devicePendingRevocation = it },
                        onCompact = { confirmCompact = true }
                    )
                }
            }
        }
    }

    if (confirmUnpair) {
        AlertDialog(
            onDismissRequest = { if (!busy) confirmUnpair = false },
            title = { Text(stringResource(R.string.drive_sync_unpair_title)) },
            text = { Text(stringResource(R.string.drive_sync_unpair_body)) },
            confirmButton = {
                Button(onClick = {
                    runtime.unpair()
                    settings = null
                    configurationFailed = false
                    accountEmail = ""
                    passphrase = ""
                    repeatPassphrase = ""
                    mode = null
                    devices = null
                    devicePendingRevocation = null
                    confirmCompact = false
                    confirmUnpair = false
                    message = resources.getString(R.string.drive_sync_unpaired)
                }) { Text(stringResource(R.string.drive_sync_unpair_confirm)) }
            },
            dismissButton = {
                TextButton(onClick = { confirmUnpair = false }) {
                    Text(stringResource(R.string.drive_sync_cancel))
                }
            }
        )
    }

    if (confirmCompact) {
        AlertDialog(
            onDismissRequest = { if (!busy) confirmCompact = false },
            title = { Text(stringResource(R.string.drive_sync_compact_title)) },
            text = { Text(stringResource(R.string.drive_sync_compact_body)) },
            confirmButton = {
                Button(onClick = {
                    confirmCompact = false
                    scope.launch { runCompactVault() }
                }) { Text(stringResource(R.string.drive_sync_compact_confirm)) }
            },
            dismissButton = {
                TextButton(onClick = { confirmCompact = false }) {
                    Text(stringResource(R.string.drive_sync_cancel))
                }
            }
        )
    }

    devicePendingRevocation?.let { device ->
        AlertDialog(
            onDismissRequest = { if (!busy) devicePendingRevocation = null },
            title = { Text(stringResource(R.string.drive_sync_device_revoke_title)) },
            text = { Text(stringResource(R.string.drive_sync_device_revoke_body)) },
            confirmButton = {
                Button(onClick = {
                    val target = device.deviceId
                    devicePendingRevocation = null
                    scope.launch { runRevokeDevice(target) }
                }) { Text(stringResource(R.string.drive_sync_device_revoke_confirm)) }
            },
            dismissButton = {
                TextButton(onClick = { devicePendingRevocation = null }) {
                    Text(stringResource(R.string.drive_sync_cancel))
                }
            }
        )
    }

    pendingConflictResolution?.let { choice ->
        AlertDialog(
            onDismissRequest = { if (!busy) pendingConflictResolution = null },
            title = { Text(stringResource(R.string.drive_sync_conflict_confirm_title)) },
            text = {
                Text(stringResource(
                    if (choice.resolution == SyncConflictResolution.KEEP_LOCAL) {
                        R.string.drive_sync_conflict_confirm_local
                    } else {
                        R.string.drive_sync_conflict_confirm_remote
                    }
                ))
            },
            confirmButton = {
                Button(
                    onClick = {
                        pendingConflictResolution = null
                        runConflictResolution(choice)
                    },
                    modifier = Modifier.testTag("drive_sync_conflict_confirm")
                ) { Text(stringResource(R.string.drive_sync_conflict_confirm_button)) }
            },
            dismissButton = {
                TextButton(onClick = { pendingConflictResolution = null }) {
                    Text(stringResource(R.string.drive_sync_cancel))
                }
            }
        )
    }
}

@Composable
private fun NotPairedContent(
    accountEmail: String,
    mode: DrivePairingMode?,
    passphrase: String,
    repeatPassphrase: String,
    busy: Boolean,
    onMode: (DrivePairingMode) -> Unit,
    onPassphrase: (String) -> Unit,
    onRepeatPassphrase: (String) -> Unit,
    onChooseAccount: () -> Unit,
    onSubmit: () -> Unit,
) {
    Text(stringResource(R.string.drive_sync_not_paired), style = MaterialTheme.typography.bodyLarge)
    Text(stringResource(R.string.drive_sync_privacy), style = MaterialTheme.typography.bodyMedium)
    Text(
        stringResource(R.string.drive_sync_manual_note),
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )

    OutlinedButton(
        onClick = onChooseAccount,
        enabled = !busy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_choose_account")
    ) { Text(stringResource(R.string.drive_sync_choose_account)) }

    if (accountEmail.isNotBlank()) {
        Text(
            stringResource(R.string.drive_sync_account_label) + ": " + accountEmail,
            style = MaterialTheme.typography.bodyLarge,
            fontWeight = FontWeight.Medium
        )
    }

    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
        OutlinedButton(
            onClick = { onMode(DrivePairingMode.CREATE) },
            enabled = !busy,
            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_create_mode")
        ) { Text(stringResource(R.string.drive_sync_create_vault)) }
        OutlinedButton(
            onClick = { onMode(DrivePairingMode.JOIN) },
            enabled = !busy,
            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_join_mode")
        ) { Text(stringResource(R.string.drive_sync_join_vault)) }
    }

    if (mode != null) {
        Text(
            stringResource(if (mode == DrivePairingMode.CREATE) R.string.drive_sync_create_description else R.string.drive_sync_join_description),
            style = MaterialTheme.typography.bodyMedium
        )
        Text(
            stringResource(R.string.drive_sync_passphrase_help),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        OutlinedTextField(
            value = passphrase,
            onValueChange = onPassphrase,
            label = { Text(stringResource(R.string.drive_sync_passphrase)) },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            enabled = !busy,
            modifier = Modifier.fillMaxWidth().testTag("drive_sync_passphrase")
        )
        if (mode == DrivePairingMode.CREATE) {
            OutlinedTextField(
                value = repeatPassphrase,
                onValueChange = onRepeatPassphrase,
                label = { Text(stringResource(R.string.drive_sync_repeat_passphrase)) },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                enabled = !busy,
                modifier = Modifier.fillMaxWidth().testTag("drive_sync_repeat_passphrase")
            )
        }
        Button(
            onClick = onSubmit,
            enabled = !busy,
            shape = RoundedCornerShape(18.dp),
            modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_submit")
        ) {
            Text(
                stringResource(
                    when {
                        busy -> R.string.drive_sync_pairing
                        mode == DrivePairingMode.CREATE -> R.string.drive_sync_create_button
                        else -> R.string.drive_sync_join_button
                    }
                )
            )
        }
    }
}

@Composable
private fun PairedContent(
    settings: GoogleDriveSyncSettings,
    conflicts: List<DriveConflictGroup>,
    conflictRows: List<SyncConflictEntity>,
    busy: Boolean,
    loadDocument: suspend (SyncConflictEntity) -> LocalDocumentEntity?,
    onSyncNow: () -> Unit,
    onResolveConflict: (SyncConflictEntity, SyncConflictResolution) -> Unit,
    onUnpair: () -> Unit,
    devices: List<DosyncDeviceStatus>?,
    onLoadDevices: () -> Unit,
    onRevokeDevice: (DosyncDeviceStatus) -> Unit,
    onCompact: () -> Unit,
) {
    Card(
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)
    ) {
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(stringResource(R.string.drive_sync_status_ready), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(stringResource(R.string.drive_sync_account_label) + ": " + settings.accountEmail)
            Text(stringResource(R.string.drive_sync_device_label) + ": " + settings.deviceId.takeLast(8))
        }
    }
    Text(stringResource(R.string.drive_sync_privacy), style = MaterialTheme.typography.bodyMedium)
    Text(
        stringResource(R.string.drive_sync_manual_note),
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
    Text(
        stringResource(R.string.drive_sync_conflicts_note),
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
    if (conflicts.isNotEmpty()) {
        Text(
            stringResource(R.string.drive_sync_conflicts_title, conflicts.size),
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.SemiBold
        )
        conflicts.forEach { group ->
            key(group.key, conflictRows) {
                ConflictCard(
                    group = group,
                    busy = busy,
                    loadDocument = loadDocument,
                    conflictRows = conflictRows,
                    onResolveConflict = onResolveConflict,
                )
            }
        }
    }
    Button(
        onClick = onSyncNow,
        enabled = !busy,
        shape = RoundedCornerShape(18.dp),
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_now")
    ) {
        Text(stringResource(if (busy) R.string.drive_sync_syncing else R.string.drive_sync_sync_now))
    }
    OutlinedButton(
        onClick = onLoadDevices,
        enabled = !busy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_devices_load")
    ) {
        Text(stringResource(
            if (busy) R.string.drive_sync_devices_loading
            else if (devices == null) R.string.drive_sync_devices_load
            else R.string.drive_sync_devices_refresh
        ))
    }
    devices?.let { rows ->
        Card(
            shape = RoundedCornerShape(20.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow)
        ) {
            Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.drive_sync_devices_title), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                rows.forEach { device ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                (if (device.currentDevice) stringResource(R.string.drive_sync_device_current) + " • " else "") +
                                    device.deviceLabel.ifBlank { device.deviceId.takeLast(8) },
                                style = MaterialTheme.typography.bodyLarge,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                stringResource(if (device.revoked) R.string.drive_sync_device_revoked else R.string.drive_sync_device_active) +
                                    " • " + stringResource(R.string.drive_sync_device_key, device.keyFingerprint.take(12)),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        if (!device.currentDevice && !device.revoked) {
                            TextButton(
                                onClick = { onRevokeDevice(device) },
                                enabled = !busy,
                                modifier = Modifier.testTag("drive_sync_revoke_" + device.deviceId.takeLast(8))
                            ) { Text(stringResource(R.string.drive_sync_device_revoke)) }
                        }
                    }
                }
            }
        }
    }
    OutlinedButton(
        onClick = onCompact,
        enabled = !busy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_compact")
    ) { Text(stringResource(if (busy) R.string.drive_sync_compacting else R.string.drive_sync_compact)) }
    OutlinedButton(
        onClick = onUnpair,
        enabled = !busy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("drive_sync_unpair")
    ) { Text(stringResource(R.string.drive_sync_unpair)) }
}


private fun latestConflicts(conflicts: List<SyncConflictEntity>): List<DriveConflictGroup> =
    conflicts.groupBy { conflict -> conflict.remoteTransactionId.ifEmpty { conflict.mutationId } }
        .map { (key, rows) ->
            val finalRows = rows.groupBy { it.collection to it.documentId }
                .map { (_, documentRows) -> documentRows.maxByOrNull { it.remoteResultRevision }!! }
            DriveConflictGroup(
                key = key,
                rows = finalRows.sortedWith(compareBy<SyncConflictEntity> { it.collection }.thenBy { it.documentId }),
            )
        }
        .sortedByDescending { group -> group.rows.maxOf { it.detectedAtMillis } }

@Composable
private fun ConflictCard(
    group: DriveConflictGroup,
    busy: Boolean,
    loadDocument: suspend (SyncConflictEntity) -> LocalDocumentEntity?,
    conflictRows: List<SyncConflictEntity>,
    onResolveConflict: (SyncConflictEntity, SyncConflictResolution) -> Unit,
) {
    val loadedDocuments by produceState<Pair<Boolean, Map<String, LocalDocumentEntity?>>>(false to emptyMap(), group.key, conflictRows) {
        val documents = mutableMapOf<String, LocalDocumentEntity?>()
        group.rows.forEach { conflict -> documents[conflictKey(conflict)] = loadDocument(conflict) }
        value = true to documents
    }
    val representative = group.rows.first()
    val representativeDocument = loadedDocuments.second[conflictKey(representative)]
    val title = if (group.rows.size > 1) {
        stringResource(R.string.drive_sync_conflict_atomic_title, group.rows.size)
    } else {
        payloadTitle(representative.remotePayloadJson)
            ?: payloadTitle(representativeDocument?.payloadJson)
            ?: stringResource(conflictCollectionLabel(representative.collection))
    }
    Card(
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer),
        modifier = Modifier.fillMaxWidth().testTag("drive_sync_conflict_card")
    ) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
            if (group.rows.size > 1) {
                Text(
                    stringResource(R.string.drive_sync_conflict_atomic_note),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            group.rows.forEachIndexed { index, conflict ->
                if (index > 0) HorizontalDivider()
                ConflictVersionComparison(
                    conflict = conflict,
                    document = loadedDocuments.second[conflictKey(conflict)],
                    loaded = loadedDocuments.first,
                )
            }
            Text(
                stringResource(R.string.drive_sync_conflict_resolution_note),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (group.rows.all { it.remoteResultRevision > 0L }) {
                OutlinedButton(
                    onClick = { onResolveConflict(representative, SyncConflictResolution.KEEP_LOCAL) },
                    enabled = !busy && loadedDocuments.first,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("drive_sync_conflict_keep_local")
                ) { Text(stringResource(R.string.drive_sync_conflict_keep_local)) }
                Button(
                    onClick = { onResolveConflict(representative, SyncConflictResolution.KEEP_REMOTE) },
                    enabled = !busy && loadedDocuments.first,
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("drive_sync_conflict_keep_remote")
                ) { Text(stringResource(R.string.drive_sync_conflict_keep_remote)) }
            } else {
                Text(
                    stringResource(R.string.drive_sync_conflict_legacy_unresolved),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
}

@Composable
private fun ConflictVersionComparison(
    conflict: SyncConflictEntity,
    document: LocalDocumentEntity?,
    loaded: Boolean,
) {
    val recordType = stringResource(conflictCollectionLabel(conflict.collection))
    val remoteSummary = if (conflict.operation == LocalMutationOperations.DELETE) {
        stringResource(R.string.drive_sync_conflict_deleted_version)
    } else {
        conflict.remotePayloadJson?.let { summarizeConflictPayload(it, conflictFieldLabels(), stringResource(R.string.drive_sync_conflict_details_unavailable), conflictCadenceLabels()) }
            ?: stringResource(R.string.drive_sync_conflict_unavailable_version)
    }
    val localSummary = when {
        !loaded -> stringResource(R.string.drive_sync_loading)
        document == null -> stringResource(R.string.drive_sync_conflict_no_local_copy)
        document.deleted -> stringResource(R.string.drive_sync_conflict_deleted_version)
        else -> summarizeConflictPayload(document.payloadJson, conflictFieldLabels(), stringResource(R.string.drive_sync_conflict_details_unavailable), conflictCadenceLabels())
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
        Text(
            stringResource(
                if (conflict.operation == LocalMutationOperations.DELETE) R.string.drive_sync_conflict_remote_delete else R.string.drive_sync_conflict_remote_update,
                recordType,
            ),
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.Medium
        )
        Text(stringResource(R.string.drive_sync_conflict_local_version), style = MaterialTheme.typography.labelLarge)
        Text(localSummary, style = MaterialTheme.typography.bodySmall)
        Text(stringResource(R.string.drive_sync_conflict_remote_version), style = MaterialTheme.typography.labelLarge)
        Text(remoteSummary, style = MaterialTheme.typography.bodySmall)
    }
}

private fun conflictKey(conflict: SyncConflictEntity): String = conflict.collection + "/" + conflict.documentId

private fun conflictCollectionLabel(collection: String): Int = when (collection) {
    LocalFinanceCollections.PROFILE -> R.string.drive_sync_record_profile
    LocalFinanceCollections.BUDGETS -> R.string.drive_sync_record_budget
    LocalFinanceCollections.TRANSACTIONS -> R.string.drive_sync_record_transaction
    LocalFinanceCollections.SAVINGS_GOALS -> R.string.drive_sync_record_savings_goal
    LocalFinanceCollections.DEBTS -> R.string.drive_sync_record_debt
    LocalFinanceCollections.IMPULSE_ITEMS -> R.string.drive_sync_record_impulse_item
    LocalFinanceCollections.REMINDERS -> R.string.drive_sync_record_reminder
    LocalFinanceCollections.COACH_MESSAGES -> R.string.drive_sync_record_coach_message
    LocalFinanceCollections.CASH_ACCOUNTS -> R.string.drive_sync_record_cash_account
    LocalFinanceCollections.RECURRING_RULES -> R.string.drive_sync_record_recurring_rule
    else -> R.string.drive_sync_record_unknown
}

private fun payloadTitle(payloadJson: String?): String? {
    if (payloadJson.isNullOrBlank() || payloadJson == "{}") return null
    return runCatching {
        val payload = JSONObject(payloadJson)
        listOf("name", "title", "displayName", "merchant", "description", "note")
            .firstNotNullOfOrNull { key -> payload.optString(key).takeIf { it.isNotBlank() } }
    }.getOrNull()
}

@Composable
private fun conflictFieldLabels(): Map<String, String> = mapOf(
    "name" to stringResource(R.string.drive_sync_field_name),
    "title" to stringResource(R.string.drive_sync_field_title),
    "displayName" to stringResource(R.string.drive_sync_field_display_name),
    "merchant" to stringResource(R.string.drive_sync_field_merchant),
    "description" to stringResource(R.string.drive_sync_field_description),
    "note" to stringResource(R.string.drive_sync_field_note),
    "amountCents" to stringResource(R.string.drive_sync_field_amount),
    "monthlyLimitCents" to stringResource(R.string.drive_sync_field_monthly_limit),
    "balanceCents" to stringResource(R.string.drive_sync_field_balance),
    "currentBalanceCents" to stringResource(R.string.drive_sync_field_current_balance),
    "targetAmountCents" to stringResource(R.string.drive_sync_field_target_amount),
    "originalBalanceCents" to stringResource(R.string.drive_sync_field_original_balance),
    "minimumPaymentCents" to stringResource(R.string.drive_sync_field_minimum_payment),
    "estimatedPriceCents" to stringResource(R.string.drive_sync_field_estimated_price),
    "currentAmountCents" to stringResource(R.string.drive_sync_field_current_amount),
    "monthlyIncomeCents" to stringResource(R.string.drive_sync_field_monthly_income),
    "incomeBaselineMonthlyCents" to stringResource(R.string.drive_sync_field_income_baseline),
    "currency" to stringResource(R.string.drive_sync_field_currency),
    "categoryName" to stringResource(R.string.drive_sync_field_category),
    "status" to stringResource(R.string.drive_sync_field_status),
    "cadence" to stringResource(R.string.drive_sync_field_cadence),
    "dueDayOfMonth" to stringResource(R.string.drive_sync_field_due_day),
    "nextDueAtMillis" to stringResource(R.string.drive_sync_field_next_due_date),
    "aprBasisPoints" to stringResource(R.string.drive_sync_field_apr),
    "taxSetAsideBasisPoints" to stringResource(R.string.drive_sync_field_tax_set_aside),
)

@Composable
private fun conflictCadenceLabels(): Map<String, String> = mapOf(
    "WEEKLY" to stringResource(R.string.ui_acct_cadence_short_weekly),
    "BIWEEKLY" to stringResource(R.string.ui_acct_cadence_short_biweekly),
    "SEMIMONTHLY" to stringResource(R.string.ui_acct_cadence_short_semimonthly),
    "MONTHLY" to stringResource(R.string.ui_acct_cadence_short_monthly),
)

private fun summarizeConflictPayload(
    payloadJson: String,
    labels: Map<String, String>,
    unavailable: String,
    cadenceLabels: Map<String, String>,
): String = runCatching {
    val payload = JSONObject(payloadJson)
    val excluded = setOf("payloadVersion", "id", "userId", "createdAtMillis", "updatedAtMillis")
    val priority = listOf(
        "name", "title", "displayName", "merchant", "description", "note",
        "amountCents", "monthlyLimitCents", "balanceCents", "currentBalanceCents",
        "targetAmountCents", "originalBalanceCents", "minimumPaymentCents", "estimatedPriceCents",
        "nextDueAtMillis",
    )
    val keys = payload.keys().asSequence()
        .filter { it !in excluded && it in labels && !payload.isNull(it) }
        .sortedWith(compareBy({ priority.indexOf(it).let { index -> if (index < 0) Int.MAX_VALUE else index } }, { it }))
        .take(5)
        .toList()
    if (keys.isEmpty()) return@runCatching unavailable
    keys.joinToString("\n") { key -> labels.getValue(key) + ": " + formatConflictValue(key, payload.get(key), cadenceLabels) }
}.getOrDefault(payloadJson)

private fun formatConflictValue(key: String, value: Any, cadenceLabels: Map<String, String>): String = when {
    value == JSONObject.NULL -> "—"
    key.endsWith("Cents") && value is Number -> formatConflictCad(value.toLong())
    key.endsWith("BasisPoints") && value is Number -> NumberFormat.getPercentInstance().apply {
        maximumFractionDigits = 2
    }.format(value.toLong() / 10_000.0)
    key == "cadence" && value is String -> cadenceLabels[value] ?: value
    key.endsWith("AtMillis") && value is Number -> DateFormat.getDateInstance(
        DateFormat.MEDIUM,
        if (Locale.getDefault().language == "fr") Locale.CANADA_FRENCH else Locale.CANADA,
    ).format(Date(value.toLong()))
    else -> value.toString()
}

private fun formatConflictCad(cents: Long): String {
    val locale = if (Locale.getDefault().language == "fr") Locale.CANADA_FRENCH else Locale.CANADA
    val amount = NumberFormat.getNumberInstance(locale).apply {
        minimumFractionDigits = 2
        maximumFractionDigits = 2
    }.format(BigDecimal.valueOf(cents, 2))
    return if (locale.language == "fr") amount + "\u202F$\u202FCA" else "CA$" + amount
}
