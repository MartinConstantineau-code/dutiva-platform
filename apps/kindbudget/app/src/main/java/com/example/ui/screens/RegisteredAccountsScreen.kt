package com.example.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.ui.components.WorkflowSheetDialog
import com.example.R
import com.example.data.PersonalFinanceStoreFactory
import com.example.data.RegisteredFinanceState
import com.example.finance.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.LocalDate

/** A quiet, optional workspace; only one account type and one editing task at a time. */
@Composable
fun RegisteredAccountsScreen(userId: String, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val repository = remember(userId, context) { PersonalFinanceStoreFactory.registered(context, userId) }
    var data by remember(userId) { mutableStateOf<RegisteredFinanceState?>(null) }
    var error by remember(userId) { mutableStateOf(false) }
    var retry by remember(userId) { mutableIntStateOf(0) }
    var selected by rememberSaveable(userId) { mutableStateOf(CanadianAccountType.TFSA.name) }
    val type = CanadianAccountType.valueOf(selected)
    var editor by rememberSaveable(userId) { mutableStateOf("") }
    var accountId by rememberSaveable(userId) { mutableStateOf("") }
    var busy by remember(userId) { mutableStateOf(false) }
    var notice by remember(userId) { mutableIntStateOf(0) }
    var historyExpanded by rememberSaveable(userId, selected) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val uri = LocalUriHandler.current
    val today = LocalDate.now()
    LaunchedEffect(repository, retry) {
        data = null
        error = false
        try {
            repository.observe().collect { data = it }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            error = true
            data = null
        }
    }

    fun write(action: suspend () -> Unit) {
        if (busy || data?.serverConfirmed != true) return
        busy = true
        notice = 0
        scope.launch {
            try {
                action()
                editor = ""
                notice = R.string.reg_saved
            } catch (_: kotlinx.coroutines.TimeoutCancellationException) {
                notice = R.string.reg_write_uncertain
                editor = ""
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                notice = R.string.reg_write_failed
            } finally {
                busy = false
            }
        }
    }

    val current = data
    val accounts = current?.accounts.orEmpty().filter { it.type == type }
    val entries = current?.entries.orEmpty().filter { it.type == type }
    val snapshot = current?.rooms?.firstOrNull { it.type == type }
    val room = RegisteredRoomEstimator.estimate(type, snapshot, entries, today)
    val editable = current?.serverConfirmed == true && !busy
    Box(
        modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background),
        contentAlignment = Alignment.TopCenter
    ) {
        LazyColumn(
            modifier = Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .statusBarsPadding()
                .testTag("registered_accounts_screen"),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 104.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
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
                                onClick = onBack,
                                modifier = Modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                                    contentDescription = stringResource(R.string.reg_back)
                                )
                            }
                        }
                        Text(
                            text = stringResource(R.string.reg_title),
                            style = MaterialTheme.typography.headlineSmall,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .weight(1f)
                                .semantics { heading() }
                        )
                    }
                    Text(
                        text = stringResource(R.string.reg_intro),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            item {
                RegisteredChoice(
                    label = stringResource(R.string.reg_choose_type),
                    selected = type,
                    options = trackedRegisteredTypes,
                    optionLabel = { it.abbreviation() },
                    onSelected = { selected = it.name }
                )
                Text(type.explanation(), style = MaterialTheme.typography.bodyMedium)
            }
            if (current == null) {
                item {
                    Text(stringResource(if (error) R.string.reg_load_failed else R.string.reg_loading),
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                    if (error) OutlinedButton(onClick = { retry++ }, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(stringResource(R.string.reg_retry))
                    }
                }
            } else {
                if (!current.serverConfirmed) {
                    item {
                        Text(stringResource(R.string.reg_offline), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                    }
                }
                if (notice != 0) {
                    item { Text(stringResource(notice), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
                }
                item {
                    Card(modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(stringResource(R.string.reg_room_title), style = MaterialTheme.typography.titleMedium,
                                modifier = Modifier.semantics { heading() })
                            if (current.serverConfirmed) {
                                when (room.status) {
                                    RoomStatus.NEEDS_SNAPSHOT -> Text(stringResource(R.string.reg_no_room))
                                    RoomStatus.NEEDS_REVIEW -> Text(stringResource(R.string.reg_review_room))
                                    RoomStatus.ESTIMATE -> {
                                        Text(registeredCurrency(requireNotNull(room.remainingCents)), style = MaterialTheme.typography.headlineMedium)
                                        Text(stringResource(R.string.reg_estimate_note))
                                    }
                                    RoomStatus.POTENTIAL_EXCESS -> {
                                        Text(stringResource(R.string.reg_potential_excess, registeredCurrency(-requireNotNull(room.remainingCents))),
                                            style = MaterialTheme.typography.titleLarge)
                                        Text(stringResource(R.string.reg_excess_note))
                                    }
                                }
                            } else Text(stringResource(R.string.reg_room_unconfirmed))
                            if (snapshot != null) Text(stringResource(R.string.reg_snapshot_detail, snapshot.asOf.toString(), registeredCurrency(snapshot.amountCents)))
                            Text(stringResource(when (type) {
                                CanadianAccountType.TFSA -> R.string.reg_tfsa_note
                                CanadianAccountType.FHSA -> R.string.reg_fhsa_note
                                else -> R.string.reg_rrsp_note
                            }), style = MaterialTheme.typography.bodyMedium)
                            Button(onClick = { editor = "room" }, enabled = editable,
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("registered_set_room")) {
                                Text(stringResource(R.string.reg_set_room))
                            }
                            if (snapshot != null) TextButton(onClick = { editor = "clear_room" }, enabled = editable,
                                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_clear_room)) }
                            val sourceUrl = when (type) {
                                CanadianAccountType.TFSA -> "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/tax-free-savings-account/withdraw.html"
                                CanadianAccountType.FHSA -> "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account/contributing-your-fhsa.html"
                                else -> "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/rrsps-related-plans/contributing-a-rrsp-prpp/contributions-affect-your-rrsp-prpp-deduction-limit.html"
                            }
                            TextButton(onClick = { uri.openUri(sourceUrl) }, modifier = Modifier.heightIn(min = 48.dp)) {
                                Text(stringResource(R.string.ca_cra_account_rules, type.abbreviation()))
                            }
                        }
                    }
                }
                item {
                    Text(stringResource(R.string.reg_your_accounts), style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.semantics { heading() })
                    if (accounts.isEmpty()) Text(stringResource(R.string.reg_no_accounts))
                    OutlinedButton(onClick = { editor = "account" }, enabled = editable,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("registered_add_account")) {
                        Text(stringResource(R.string.reg_add_account))
                    }
                }
                items(accounts, key = { it.id }) { account ->
                    OutlinedCard(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(account.name, style = MaterialTheme.typography.titleMedium)
                            Button(onClick = { accountId = account.id; editor = "entry" }, enabled = editable,
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_add_entry)) }
                            if (entries.none { it.accountId == account.id }) TextButton(onClick = { accountId = account.id; editor = "delete_account" },
                                enabled = editable, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_remove_account)) }
                        }
                    }
                }
                item {
                    OutlinedButton(onClick = { historyExpanded = !historyExpanded },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Text(stringResource(if (historyExpanded) R.string.reg_hide_history else R.string.reg_show_history, entries.size))
                    }
                }
                if (historyExpanded) {
                    if (entries.isEmpty()) item { Text(stringResource(R.string.reg_no_entries)) }
                    items(entries, key = { it.id }) { entry ->
                        OutlinedCard(Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(registeredKindLabel(entry.kind), style = MaterialTheme.typography.titleSmall)
                                Text(registeredCurrency(entry.amountCents), style = MaterialTheme.typography.titleMedium)
                                Text("${accounts.firstOrNull { it.id == entry.accountId }?.name ?: stringResource(R.string.reg_removed_account)} · ${entry.date}")
                                if (snapshot != null && entry.date <= snapshot.asOf) Text(stringResource(R.string.reg_included_in_snapshot))
                                TextButton(onClick = { accountId = entry.id; editor = "delete_entry" }, enabled = editable,
                                    modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_remove_entry)) }
                            }
                        }
                    }
                }
                item { Text(stringResource(R.string.reg_privacy), style = MaterialTheme.typography.bodySmall) }
            }
        }

    }

    when (editor) {
        "account" -> RegisteredAccountDialog(busy, editable, notice, { editor = "" }) { name -> write { repository.addAccount(name, type) } }
        "room" -> RegisteredRoomDialog(type, busy, editable, notice, { editor = "" }) { cents, date -> write { repository.saveRoom(type, cents, date) } }
        "entry" -> accounts.firstOrNull { it.id == accountId }?.let { account ->
            RegisteredEntryDialog(account, snapshot, busy, editable, notice, { editor = "" }) { kind, cents, date ->
                write { repository.addEntry(account, kind, cents, date) }
            }
        }
        "clear_room", "delete_entry", "delete_account" -> {
            val operation = editor
            WorkflowSheetDialog(
                onDismissRequest = { if (!busy) editor = "" },
                title = { Text(stringResource(R.string.reg_confirm_remove)) },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(stringResource(if (operation == "delete_entry") R.string.reg_remove_entry_warning else R.string.reg_remove_warning))
                        RegisteredDialogFeedback(busy, editable, notice)
                    }
                },
                confirmButton = {
                    TextButton(enabled = editable, onClick = {
                        write {
                            when (operation) {
                                "clear_room" -> repository.clearRoom(type)
                                "delete_entry" -> repository.deleteEntry(entries.first { it.id == accountId })
                                else -> repository.deleteAccount(accountId)
                            }
                        }
                    }) { Text(stringResource(R.string.reg_remove)) }
                },
                dismissButton = { TextButton(enabled = !busy, onClick = { editor = "" }) { Text(stringResource(R.string.reg_cancel)) } }
            )
        }
    }
}

@Composable
private fun <T> RegisteredChoice(label: String, selected: T, options: List<T>, optionLabel: @Composable (T) -> String, onSelected: (T) -> Unit, enabled: Boolean = true) {
    var expanded by remember { mutableStateOf(false) }
    Column {
        Box {
            OutlinedButton(onClick = { expanded = true }, enabled = enabled, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text("$label: ${optionLabel(selected)}")
            }
            DropdownMenu(expanded, onDismissRequest = { expanded = false }, modifier = Modifier.heightIn(max = 320.dp)) {
                options.forEach { choice ->
                    DropdownMenuItem(text = { Text(optionLabel(choice)) }, onClick = { expanded = false; onSelected(choice) },
                        modifier = Modifier.heightIn(min = 48.dp))
                }
            }
        }
    }
}

@Composable
private fun RegisteredDialogFeedback(busy: Boolean, editable: Boolean, notice: Int) {
    val message = when {
        busy -> R.string.reg_saving
        !editable -> R.string.reg_offline
        notice == R.string.reg_write_failed -> notice
        else -> 0
    }
    if (message != 0) Text(stringResource(message), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
}

@Composable private fun registeredKindLabel(kind: RegisteredEntryKind) = stringResource(when (kind) {
    RegisteredEntryKind.CONTRIBUTION -> R.string.reg_kind_contribution
    RegisteredEntryKind.WITHDRAWAL -> R.string.reg_kind_withdrawal
    RegisteredEntryKind.DIRECT_SAME_TYPE_TRANSFER -> R.string.reg_kind_direct
    RegisteredEntryKind.RRSP_TO_FHSA_TRANSFER -> R.string.reg_kind_rrsp_to_fhsa
    RegisteredEntryKind.NEEDS_REVIEW -> R.string.reg_kind_review
})

@Composable
private fun RegisteredAccountDialog(busy: Boolean, editable: Boolean, notice: Int, dismiss: () -> Unit, save: (String) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    WorkflowSheetDialog(onDismissRequest = { if (!busy) dismiss() }, title = { Text(stringResource(R.string.reg_add_account)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RegisteredDialogFeedback(busy, editable, notice)
                Text(stringResource(R.string.reg_nickname_hint))
                OutlinedTextField(name, { name = it.take(60) }, label = { Text(stringResource(R.string.reg_nickname)) },
                    singleLine = true, modifier = Modifier.fillMaxWidth(), enabled = !busy)
            }
        },
        confirmButton = { Button(onClick = { save(name.trim()) }, enabled = editable && name.isNotBlank()) { Text(stringResource(R.string.reg_save)) } },
        dismissButton = { TextButton(onClick = dismiss, enabled = !busy) { Text(stringResource(R.string.reg_cancel)) } })
}

@Composable
private fun RegisteredRoomDialog(type: CanadianAccountType, busy: Boolean, editable: Boolean, notice: Int, dismiss: () -> Unit, save: (Long, LocalDate) -> Unit) {
    var amount by rememberSaveable { mutableStateOf("") }
    val today = LocalDate.now()
    var date by rememberSaveable { mutableStateOf(today.toString()) }
    var confirmed by rememberSaveable { mutableStateOf(false) }
    val cents = parseRegisteredCents(amount)
    val asOf = runCatching { LocalDate.parse(date) }.getOrNull()?.takeIf { it.year == today.year && it <= today }
    WorkflowSheetDialog(onDismissRequest = { if (!busy) dismiss() }, title = { Text(stringResource(R.string.reg_set_room)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                RegisteredDialogFeedback(busy, editable, notice)
                Text(stringResource(R.string.reg_snapshot_instruction, type.abbreviation()))
                if (type == CanadianAccountType.RRSP) Text(stringResource(R.string.reg_rrsp_snapshot))
                RegisteredAmountField(amount, { amount = it; confirmed = false }, !busy)
                RegisteredDateField(date, { date = it; confirmed = false }, !busy, asOf != null)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(
                        value = confirmed, enabled = !busy, role = Role.Checkbox, onValueChange = { confirmed = it })) {
                    Checkbox(checked = confirmed, onCheckedChange = null, enabled = !busy)
                    Text(stringResource(R.string.reg_confirm_snapshot), modifier = Modifier.weight(1f).padding(top = 12.dp))
                }
            }
        },
        confirmButton = { Button(onClick = { save(requireNotNull(cents), requireNotNull(asOf)) },
            enabled = editable && confirmed && cents != null && asOf != null) { Text(stringResource(R.string.reg_save)) } },
        dismissButton = { TextButton(onClick = dismiss, enabled = !busy) { Text(stringResource(R.string.reg_cancel)) } })
}

@Composable
private fun RegisteredEntryDialog(account: RegisteredAccount, snapshot: RoomSnapshot?, busy: Boolean, editable: Boolean, notice: Int,
    dismiss: () -> Unit, save: (RegisteredEntryKind, Long, LocalDate) -> Unit) {
    var kindName by rememberSaveable { mutableStateOf(RegisteredEntryKind.CONTRIBUTION.name) }
    val kind = RegisteredEntryKind.valueOf(kindName)
    var amount by rememberSaveable { mutableStateOf("") }
    val today = LocalDate.now()
    var date by rememberSaveable { mutableStateOf(today.toString()) }
    val cents = parseRegisteredCents(amount)?.takeIf { it > 0 }
    val occurred = runCatching { LocalDate.parse(date) }.getOrNull()?.takeIf { it <= today && it.year >= 1957 }
    WorkflowSheetDialog(onDismissRequest = { if (!busy) dismiss() }, title = { Text(stringResource(R.string.reg_add_entry)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                RegisteredDialogFeedback(busy, editable, notice)
                Text(account.name)
                RegisteredChoice(stringResource(R.string.reg_kind), kind, RegisteredEntryKind.entries.filter { it.validFor(account.type) },
                    { registeredKindLabel(it) }, { kindName = it.name }, enabled = !busy)
                Text(stringResource(when (kind) {
                    RegisteredEntryKind.DIRECT_SAME_TYPE_TRANSFER -> R.string.reg_direct_hint
                    RegisteredEntryKind.RRSP_TO_FHSA_TRANSFER -> R.string.reg_transfer_hint
                    RegisteredEntryKind.NEEDS_REVIEW -> R.string.reg_review_hint
                    else -> R.string.reg_entry_hint
                }))
                RegisteredAmountField(amount, { amount = it }, !busy, allowZero = false)
                RegisteredDateField(date, { date = it }, !busy, occurred != null)
                if (occurred != null && snapshot != null && occurred <= snapshot.asOf) Text(stringResource(R.string.reg_historical_warning))
            }
        },
        confirmButton = { Button(onClick = { save(kind, requireNotNull(cents), requireNotNull(occurred)) },
            enabled = editable && cents != null && occurred != null) { Text(stringResource(R.string.reg_save)) } },
        dismissButton = { TextButton(onClick = dismiss, enabled = !busy) { Text(stringResource(R.string.reg_cancel)) } })
}

@Composable
private fun RegisteredAmountField(value: String, onChange: (String) -> Unit, enabled: Boolean, allowZero: Boolean = true) {
    OutlinedTextField(value, { onChange(it.take(20)) }, label = { Text(stringResource(R.string.reg_amount)) },
        supportingText = { Text(stringResource(if (!allowZero && parseRegisteredCents(value) == 0L) R.string.reg_positive_amount else R.string.reg_amount_hint)) },
        isError = value.isNotEmpty() && (parseRegisteredCents(value) == null || (!allowZero && parseRegisteredCents(value) == 0L)),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        singleLine = true, enabled = enabled, modifier = Modifier.fillMaxWidth())
}

@Composable
private fun RegisteredDateField(value: String, onChange: (String) -> Unit, enabled: Boolean, valid: Boolean) {
    OutlinedTextField(value, { onChange(it.take(10)) }, label = { Text(stringResource(R.string.reg_date)) },
        supportingText = { Text(stringResource(if (valid) R.string.reg_date_hint else R.string.reg_date_invalid)) },
        isError = !valid, singleLine = true, enabled = enabled, modifier = Modifier.fillMaxWidth())
}
