@file:Suppress("DEPRECATION") // Material secure text-field migration is tracked separately.

package com.example.ui.screens

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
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
import com.example.data.BackupPartialRestoreException
import com.example.data.BackupRestoreConflictException
import com.example.data.BackupPreview
import com.example.data.FinanceBackupRepository
import com.example.data.KindBudgetBackupCodec
import com.example.data.KindBudgetBackupPayload
import com.example.data.local.LocalFinanceBackupRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

private enum class BackupMode { EXPORT, RESTORE }

@Composable
internal fun FinanceBackupScreen(userId: String, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val resources = LocalResources.current
    val isLocalAccount = userId.startsWith("local_")
    val repository = remember(context, userId) {
        if (isLocalAccount) LocalFinanceBackupRepository(context, userId) else FinanceBackupRepository(context, userId)
    }
    val scope = rememberCoroutineScope()
    var mode by remember(userId) { mutableStateOf<BackupMode?>(null) }
    var passphrase by remember(userId) { mutableStateOf("") }
    var repeat by remember(userId) { mutableStateOf("") }
    var bytes by remember(userId) { mutableStateOf<ByteArray?>(null) }
    var preview by remember(userId) { mutableStateOf<BackupPreview?>(null) }
    var resumableBackup by remember(userId) { mutableStateOf<KindBudgetBackupPayload?>(null) }
    var busy by remember(userId) { mutableStateOf(false) }
    var confirm by remember(userId) { mutableStateOf(false) }
    var message by remember(userId) { mutableStateOf<String?>(null) }

    fun reset() {
        bytes?.fill(0)
        bytes = null
        passphrase = ""
        repeat = ""
        preview = null
        resumableBackup = null
        confirm = false
        message = null
        mode = null
    }

    fun back() { if (!busy) { if (mode == null) onBack() else reset() } }
    BackHandler { back() }

    val saveFile = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri: Uri? ->
        val encrypted = bytes
        bytes = null
        if (uri == null) {
            encrypted?.fill(0)
            busy = false
        } else scope.launch {
            try {
                requireNotNull(encrypted)
                withContext(Dispatchers.IO) {
                    requireNotNull(context.contentResolver.openOutputStream(uri, "wt")).use { it.write(encrypted) }
                }
                reset()
                message = resources.getString(R.string.backup_exported)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed)
            } finally {
                encrypted?.fill(0)
                busy = false
            }
        }
    }

    val openFile = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri == null) { busy = false }
        else {
            val secret = passphrase.toCharArray()
            passphrase = ""
            repeat = ""
            scope.launch {
                try {
                    val backup = withContext(Dispatchers.IO) {
                        val encrypted = requireNotNull(context.contentResolver.openInputStream(uri)).use { input ->
                            val output = ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                require(output.size() + count <= KindBudgetBackupCodec.MAX_FILE_BYTES)
                                output.write(buffer, 0, count)
                            }
                            output.toByteArray()
                        }
                        try { KindBudgetBackupCodec.decrypt(encrypted, secret) }
                        finally { encrypted.fill(0) }
                    }
                    preview = repository.preview(backup)
                    resumableBackup = null
                    message = null
                } catch (e: TimeoutCancellationException) {
                    message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: BackupRestoreConflictException) {
                    message = resources.getString(R.string.backup_linked_conflict)
                } catch (_: Exception) {
                    message = resources.getString(if (isLocalAccount) R.string.backup_open_failed_local else R.string.backup_open_failed)
                } finally { secret.fill('\u0000'); busy = false }
            }
        }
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
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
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
                            contentDescription = stringResource(R.string.backup_back)
                        )
                    }
                }
                Text(
                    text = stringResource(R.string.backup_title),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .weight(1f)
                        .semantics { heading() }
                )
            }
            Surface(
                shape = RoundedCornerShape(22.dp),
                color = MaterialTheme.colorScheme.surface,
                border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                modifier = Modifier.fillMaxWidth()
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(stringResource(if (isLocalAccount) R.string.backup_scope_local else R.string.backup_scope), style = MaterialTheme.typography.bodyMedium)
                    Text(
                        stringResource(if (isLocalAccount) R.string.backup_excludes_local else R.string.backup_excludes),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            message?.let {
                Surface(color = MaterialTheme.colorScheme.surfaceVariant, shape = MaterialTheme.shapes.medium) {
                    Text(it, modifier = Modifier.fillMaxWidth().padding(16.dp).semantics { liveRegion = LiveRegionMode.Polite })
                }
            }
            val pendingResume = resumableBackup
            if (pendingResume != null && !busy && preview == null) {
                Button(
                    onClick = {
                        busy = true
                        message = null
                        scope.launch {
                            try {
                                mode = BackupMode.RESTORE
                                preview = repository.preview(pendingResume)
                                resumableBackup = null
                            } catch (e: TimeoutCancellationException) {
                                message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: BackupRestoreConflictException) {
                                message = resources.getString(R.string.backup_linked_conflict)
                            } catch (_: Exception) {
                                message = resources.getString(if (isLocalAccount) R.string.backup_open_failed_local else R.string.backup_open_failed)
                            } finally {
                                busy = false
                            }
                        }
                    },
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
                ) {
                    Text(stringResource(R.string.backup_resume_review))
                }
            }
            if (busy) {
                LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                Text(stringResource(R.string.backup_working), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
            } else if (mode == null) {
                Button(
                    onClick = { mode = BackupMode.EXPORT; message = null },
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
                ) {
                    Text(stringResource(R.string.backup_create))
                }
                OutlinedButton(
                    onClick = { mode = BackupMode.RESTORE; message = null },
                    shape = RoundedCornerShape(16.dp),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)
                ) {
                    Text(stringResource(R.string.backup_restore))
                }
            } else {
            val current = preview
            if (current != null) {
                Text(stringResource(R.string.backup_review), style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.semantics { heading() })
                Text(
                    pluralStringResource(R.plurals.backup_missing_count, current.missing, current.missing) +
                        " · " + pluralStringResource(R.plurals.backup_existing_count, current.existing, current.existing)
                )
                Text(stringResource(if (isLocalAccount) R.string.backup_restore_note_local else R.string.backup_restore_note))
                Button(onClick = { confirm = true }, enabled = current.missing > 0,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                    Text(stringResource(R.string.backup_restore_missing))
                }
                TextButton(onClick = ::reset, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.backup_cancel)) }
            } else {
                Text(stringResource(R.string.backup_passphrase_hint))
                OutlinedTextField(value = passphrase, onValueChange = { if (it.length <= 256) passphrase = it; message = null },
                    label = { Text(stringResource(R.string.backup_passphrase)) }, singleLine = true,
                    visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth())
                if (mode == BackupMode.EXPORT) {
                    OutlinedTextField(value = repeat, onValueChange = { if (it.length <= 256) repeat = it },
                        label = { Text(stringResource(R.string.backup_repeat)) }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        modifier = Modifier.fillMaxWidth())
                    Button(onClick = {
                        val secret = passphrase.toCharArray()
                        passphrase = ""
                        repeat = ""
                        busy = true
                        message = null
                        scope.launch {
                            try {
                                val backup = repository.collect()
                                bytes = withContext(Dispatchers.IO) { KindBudgetBackupCodec.encrypt(backup, secret) }
                                saveFile.launch("KindBudget-backup-${java.time.LocalDate.now()}.kbb")
                            } catch (e: TimeoutCancellationException) {
                                message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed)
                                busy = false
                            } catch (e: CancellationException) {
                                throw e
                            } catch (_: Exception) {
                                bytes?.fill(0); bytes = null
                                message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed)
                                busy = false
                            } finally { secret.fill('\u0000') }
                        }
                    }, enabled = passphrase.length >= 12 && passphrase == repeat,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) { Text(stringResource(R.string.backup_create)) }
                } else {
                    Button(onClick = {
                        busy = true
                        try { openFile.launch(arrayOf("*/*")) }
                        catch (_: Exception) { busy = false; message = resources.getString(if (isLocalAccount) R.string.backup_failed_local else R.string.backup_failed) }
                    }, enabled = passphrase.length >= 12, modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                        Text(stringResource(R.string.backup_choose_file))
                    }
                }
            }
        }
        }
    }
    if (confirm) {
        AlertDialog(onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.backup_restore_missing)) },
            text = { Text(stringResource(if (isLocalAccount) R.string.backup_restore_note_local else R.string.backup_restore_note)) },
            confirmButton = {
                Button(onClick = {
                    val backup = preview?.backup ?: return@Button
                    confirm = false
                    busy = true
                    preview = null
                    scope.launch {
                        try {
                            val count = repository.restore(backup)
                            reset()
                            message = resources.getQuantityString(R.plurals.backup_restored, count, count)
                        } catch (e: BackupRestoreConflictException) {
                            resumableBackup = backup
                            message = resources.getString(R.string.backup_linked_conflict)
                        } catch (e: BackupPartialRestoreException) {
                            resumableBackup = backup
                            message = if (e.createdCount > 0) {
                                resources.getString(R.string.backup_partial_created, e.createdCount)
                            } else {
                                resources.getString(R.string.backup_partial)
                            }
                        } catch (e: TimeoutCancellationException) {
                            resumableBackup = backup
                            message = resources.getString(R.string.backup_partial)
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            resumableBackup = backup
                            message = resources.getString(R.string.backup_partial)
                        } finally { busy = false }
                    }
                }) { Text(stringResource(R.string.backup_restore_missing)) }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.backup_cancel)) } })
    }
}
