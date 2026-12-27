package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.background
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.FinancialSyncStatus
import com.example.data.PersonalFinanceStoreFactory
import com.example.data.PaydayPlanState
import com.example.data.RegisteredFinanceState
import com.example.finance.*
import com.example.ui.KindBudgetUiState
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneOffset
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.launch

private val essentials = listOf(PaydayAllocation.BILLS, PaydayAllocation.DEBT, PaydayAllocation.ESSENTIALS, PaydayAllocation.TAX_RESERVE)
private val future = listOf(PaydayAllocation.BUFFER, PaydayAllocation.SAVINGS)
private val investments = listOf(PaydayAllocation.TFSA, PaydayAllocation.FHSA, PaydayAllocation.RRSP, PaydayAllocation.OTHER_INVESTMENTS)

/** A voluntary, four-step cash allocation plan. No automatic charges, movement of funds,
 * account entries, tax calculations or monthly-budget resets. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PaydayPlanScreen(state: KindBudgetUiState.Ready, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val userId = state.profile.userId
    val today = com.example.finance.PersonalCashPlan.date(state.asOfMillis)
    val context = LocalContext.current
    val repository = remember(context, userId) { PersonalFinanceStoreFactory.payday(context, userId) }
    val registeredRepository = remember(context, userId) { PersonalFinanceStoreFactory.registered(context, userId) }
    val scope = rememberCoroutineScope()
    var remote by remember(userId) { mutableStateOf<PaydayPlanState?>(null) }
    var registered by remember(userId) { mutableStateOf<RegisteredFinanceState?>(null) }
    var loadError by remember(userId) { mutableStateOf(false) }
    var retry by remember(userId) { mutableIntStateOf(0) }
    var busy by remember(userId) { mutableStateOf(false) }
    var notice by rememberSaveable(userId) { mutableIntStateOf(0) }

    var editing by rememberSaveable(userId) { mutableStateOf(false) }
    var step by rememberSaveable(userId) { mutableIntStateOf(0) }
    var startText by rememberSaveable(userId) { mutableStateOf(today.toString()) }
    var throughText by rememberSaveable(userId) { mutableStateOf("") }
    var cashText by rememberSaveable(userId) { mutableStateOf("") }
    var amounts by rememberSaveable(userId) {
        mutableStateOf(PaydayAllocation.entries.map { "" })
    }
    var baseEditToken by rememberSaveable(userId) { mutableStateOf<String?>(null) }
    var showDatePicker by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var referencesOpen by rememberSaveable(userId) { mutableStateOf(false) }
    var investmentsOpen by rememberSaveable(userId) { mutableStateOf(false) }
    var goalsOpen by rememberSaveable(userId) { mutableStateOf(false) }
    var registeredOpen by rememberSaveable(userId) { mutableStateOf(false) }
    // Reference selections are suggestions only. Stored allocations are explicit amounts.
    var selectedReferences by remember(userId, throughText) { mutableStateOf(emptySet<String>()) }

    LaunchedEffect(repository, retry) {
        remote = null
        loadError = false
        try { repository.observe().collect { remote = it } }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { loadError = true; remote = null }
    }
    LaunchedEffect(registeredRepository, registeredOpen) {
        registered = null
        try { registeredRepository.observe().collect { registered = it } }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { registered = null }
    }

    val saved = remote?.saved
    val confirmed = remote?.serverConfirmed == true
    val conflict = editing && confirmed && saved?.editToken != baseEditToken
    fun startEdit(existing: PaydayPlan?) {
        baseEditToken = saved?.editToken
        startText = (existing?.start ?: today).toString()
        val nextPayday = if (state.scheduleSyncStatus == FinancialSyncStatus.CONFIRMED)
            com.example.data.findNextPayday(state.schedules, state.asOfMillis) else null
        val suggestedThrough = nextPayday?.daysUntil?.takeIf { it in 1..62 }?.let { today.plusDays(it.toLong() - 1) }
        throughText = (existing?.through ?: suggestedThrough)?.toString().orEmpty()
        cashText = (existing?.cashCents ?: state.cashPosition.openingSpendableCents?.coerceAtLeast(0))?.let(::paydayAmountInput).orEmpty()
        amounts = PaydayAllocation.entries.map { existing?.amount(it)?.takeIf { cents -> cents != 0L }?.let(::paydayAmountInput).orEmpty() }
        investmentsOpen = existing?.let { plan -> investments.any { plan.amount(it) > 0L } } ?: false
        referencesOpen = false
        goalsOpen = false
        selectedReferences = emptySet()
        notice = 0
        step = 0
        editing = true
    }
    fun setAmount(type: PaydayAllocation, value: String) {
        amounts = amounts.mapIndexed { index, current -> if (index == type.ordinal) value else current }
    }
    fun requestBack() {
        if (busy) return
        if (editing && step > 0) step--
        else if (editing) confirmDiscard = true
        else onBack()
    }
    BackHandler(enabled = !registeredOpen) { requestBack() }
    BackHandler(enabled = registeredOpen) { registeredOpen = false }

    if (registeredOpen) {
        RegisteredAccountsScreen(userId, onBack = { registeredOpen = false }, modifier = modifier)
        return
    }

    val start = runCatching { LocalDate.parse(startText) }.getOrNull()
    val through = runCatching { LocalDate.parse(throughText) }.getOrNull()
    val cash = parsePaydayCents(cashText)
    val dateValid = start != null && through != null && through >= today && PaydayPlan.validDates(start, through)
    val allocationValues = PaydayAllocation.entries.associateWith {
        amounts[it.ordinal].let { raw -> if (raw.isBlank()) 0L else parsePaydayCents(raw) }
    }
    val essentialsValid = essentials.all { allocationValues[it] != null }
    val futureValid = (future + investments).all { allocationValues[it] != null }
    val plan = if (dateValid && cash != null && essentialsValid && futureValid) PaydayPlan(
        requireNotNull(start), requireNotNull(through), cash, allocationValues.mapValues { requireNotNull(it.value) }
    ) else null

    val references = if (through != null && dateValid) {
        val month = YearMonth.from(today)
        val bills = state.reminders.filter { !it.isFreeTrial }.mapNotNull { reminder ->
            val cents = existingAmountCents(reminder.amountCents) ?: return@mapNotNull null
            val handled = month.takeIf { state.upcomingBillsThisMonth.none { bill -> bill.id == reminder.id } }
                ?: runCatching { YearMonth.parse(reminder.lastHandledMonthKey) }.getOrNull()
            RecurringObligation(reminder.id, reminder.name, ObligationKind.BILL, reminder.dueDayOfMonth.toInt(), cents, listOfNotNull(handled).toSet())
        }
        (PaydayObligations.references(today, through, bills) +
            com.example.finance.PersonalCashPlan.debtReferences(state.debts, state.transactions, state.asOfMillis, through)).sortedBy { it.date }
    } else emptyList()

    fun write(action: suspend () -> Unit, successNotice: Int) {
        if (!confirmed || busy || conflict) return
        busy = true
        notice = 0
        scope.launch {
            try {
                action()
                notice = successNotice
                editing = false
                step = 0
            } catch (_: TimeoutCancellationException) {
                // The transaction may have committed; reload before another attempt.
                notice = R.string.payday_write_uncertain
                retry++
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                notice = R.string.payday_write_failed
                retry++
            } finally { busy = false }
        }
    }

    Box(
        modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .statusBarsPadding()
            .navigationBarsPadding()
            .imePadding()
            .testTag("payday_plan_screen"),
        contentAlignment = Alignment.TopCenter
    ) {
        Column(
            Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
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
                        onClick = { requestBack() },
                        enabled = !busy,
                        modifier = Modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp)
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = stringResource(
                                if (editing && step > 0) R.string.payday_previous_step else R.string.reg_back
                            )
                        )
                    }
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = stringResource(R.string.payday_title),
                        style = MaterialTheme.typography.headlineSmall,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.semantics { heading() }
                    )
                    if (editing) {
                        Text(
                            text = stringResource(R.string.payday_step, step + 1),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.primary,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }
            key(editing, step) {
                LazyColumn(
                    Modifier.weight(1f).fillMaxWidth(),
                    contentPadding = PaddingValues(top = 4.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    if (notice != 0) item {
                        Surface(
                            shape = RoundedCornerShape(16.dp),
                            color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.6f),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text(
                                text = stringResource(notice),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                                modifier = Modifier
                                    .padding(14.dp)
                                    .semantics { liveRegion = LiveRegionMode.Polite }
                            )
                        }
                    }
                    if (remote == null || !confirmed) item {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(stringResource(when {
                                loadError -> R.string.payday_load_failed
                                remote != null -> R.string.payday_offline
                                else -> R.string.payday_loading
                            }), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                            if (loadError) OutlinedButton(onClick = { retry++ }, enabled = !busy,
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_retry)) }
                        }
                    }
                    if (!editing) {
                        item {
                            Text(
                                text = stringResource(R.string.payday_intro),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                        if (saved != null) {
                            item {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    PaydaySummary(saved.plan)
                                    if (saved.plan.through < today) {
                                        Text(stringResource(R.string.payday_expired), style = MaterialTheme.typography.bodyMedium)
                                    }
                                    // Saved plan amounts are not permission to contribute.
                                    if (investments.any { saved.plan.amount(it) > 0L }) {
                                        Text(stringResource(R.string.payday_verify_investments), style = MaterialTheme.typography.bodySmall)
                                    }
                                }
                            }
                        }
                        if (confirmed) item {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                if (saved != null && saved.plan.through >= today) {
                                    Button(
                                        onClick = { startEdit(saved.plan) },
                                        enabled = !busy,
                                        shape = RoundedCornerShape(16.dp),
                                        modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp)
                                    ) { Text(stringResource(R.string.payday_edit)) }
                                }
                                val newPlanModifier = Modifier.fillMaxWidth().heightIn(min = 50.dp).testTag("payday_new_plan")
                                if (saved == null || saved.plan.through < today) {
                                    Button(
                                        onClick = { startEdit(null) },
                                        enabled = !busy,
                                        shape = RoundedCornerShape(16.dp),
                                        modifier = newPlanModifier
                                    ) {
                                        Text(stringResource(if (saved == null) R.string.payday_new else R.string.payday_new_replaces))
                                    }
                                } else {
                                    OutlinedButton(
                                        onClick = { startEdit(null) },
                                        enabled = !busy,
                                        shape = RoundedCornerShape(16.dp),
                                        modifier = newPlanModifier
                                    ) {
                                        Text(stringResource(R.string.payday_new_replaces))
                                    }
                                }
                                if (saved != null) TextButton(
                                    onClick = { confirmDelete = true },
                                    enabled = !busy,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                ) { Text(stringResource(R.string.payday_delete)) }
                            }
                        }
                    } else {
                        if (conflict) item {
                            Text(stringResource(R.string.payday_conflict), color = MaterialTheme.colorScheme.error)
                            OutlinedButton(onClick = { confirmDiscard = true }, enabled = !busy,
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.payday_discard_draft)) }
                        }
                        when (step) {
                            0 -> item {
                                PaydayHeading(R.string.payday_cash_heading)
                                Text(stringResource(R.string.payday_cash_hint))
                                PaydayAmountField(R.string.payday_cash, cashText, { cashText = it }, false, !busy, "payday_cash")
                                OutlinedTextField(
                                    throughText, { throughText = it }, enabled = !busy, singleLine = true,
                                    label = { Text(stringResource(R.string.payday_through)) },
                                    isError = throughText.isNotBlank() && !dateValid,
                                    supportingText = { Text(stringResource(if (throughText.isNotBlank() && !dateValid)
                                        R.string.payday_invalid_date else R.string.payday_date_hint)) },
                                    modifier = Modifier.fillMaxWidth().testTag("payday_date")
                                )
                                OutlinedButton(onClick = { showDatePicker = true }, enabled = !busy,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(R.string.payday_choose_date))
                                }
                            }
                            1 -> {
                                item {
                                    PaydayHeading(R.string.payday_obligations_heading)
                                    Text(stringResource(R.string.payday_obligations_hint))
                                }
                                item {
                                    OutlinedButton(onClick = { referencesOpen = !referencesOpen },
                                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                        Text(stringResource(if (referencesOpen) R.string.payday_hide_refs else R.string.payday_show_refs))
                                    }
                                    if (referencesOpen) {
                                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                            Text(stringResource(R.string.payday_reference_hint))
                                            if (references.isEmpty()) Text(stringResource(R.string.payday_no_refs))
                                            references.forEach { ref ->
                                                val checked = ref.key in selectedReferences
                                                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(
                                                    value = checked, role = Role.Checkbox, enabled = !busy,
                                                    onValueChange = { selectedReferences = if (it) selectedReferences + ref.key else selectedReferences - ref.key }
                                                ).padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                                    Checkbox(checked, onCheckedChange = null, enabled = !busy)
                                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                                        Text(ref.source.name, style = MaterialTheme.typography.titleSmall)
                                                        Text(stringResource(
                                                            if (ref.source.kind == ObligationKind.BILL) R.string.payday_ref_bill else R.string.payday_ref_debt,
                                                            paydayDate(ref.date), registeredCurrency(ref.source.amountCents)
                                                        ), style = MaterialTheme.typography.bodySmall)
                                                        if (ref.pastDueDate) Text(stringResource(R.string.payday_earlier_date), style = MaterialTheme.typography.bodySmall)
                                                    }
                                                }
                                            }
                                            if (references.isNotEmpty()) {
                                                val billTotal = PaydayObligations.selectedTotal(references, selectedReferences, ObligationKind.BILL)
                                                val debtTotal = PaydayObligations.selectedTotal(references, selectedReferences, ObligationKind.DEBT_MINIMUM)
                                                if (billTotal != null && debtTotal != null) {
                                                    Text(stringResource(R.string.payday_ref_totals, registeredCurrency(billTotal), registeredCurrency(debtTotal)))
                                                    OutlinedButton(
                                                        onClick = {
                                                            if (references.any { it.key in selectedReferences && it.source.kind == ObligationKind.BILL })
                                                                setAmount(PaydayAllocation.BILLS, paydayAmountInput(billTotal))
                                                            if (references.any { it.key in selectedReferences && it.source.kind == ObligationKind.DEBT_MINIMUM })
                                                                setAmount(PaydayAllocation.DEBT, paydayAmountInput(debtTotal))
                                                            referencesOpen = false
                                                        },
                                                        enabled = !busy && references.any { it.key in selectedReferences },
                                                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("payday_use_references")
                                                    ) { Text(stringResource(R.string.payday_copy_refs)) }
                                                } else Text(stringResource(R.string.payday_invalid_amount), color = MaterialTheme.colorScheme.error)
                                            }
                                        }
                                    }
                                }
                                essentials.forEach { type ->
                                    item(key = type.field) {
                                        PaydayAmountField(type.label(), amounts[type.ordinal], { setAmount(type, it) }, true, !busy, "payday_${type.field}")
                                    }
                                }
                            }
                            2 -> {
                                item {
                                    PaydayHeading(R.string.payday_future_heading)
                                    Text(stringResource(R.string.payday_future_hint))
                                }
                                future.forEach { type ->
                                    item(key = type.field) {
                                        PaydayAmountField(type.label(), amounts[type.ordinal], { setAmount(type, it) }, true, !busy, "payday_${type.field}")
                                    }
                                }
                                if (state.savingsGoals.isNotEmpty()) item {
                                    OutlinedButton(onClick = { goalsOpen = !goalsOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                        Text(stringResource(if (goalsOpen) R.string.payday_hide_goals else R.string.payday_show_goals))
                                    }
                                    if (goalsOpen) {
                                        state.savingsGoals.forEach { goal ->
                                            Text(goal.name, style = MaterialTheme.typography.titleSmall)
                                            val remaining = (goal.targetAmountCents - goal.currentAmountCents).coerceAtLeast(0L)
                                            if (true) Text(stringResource(R.string.payday_goal_remaining, CanadianLocale.formatCurrency(remaining)))
                                        }
                                    }
                                }
                                item {
                                    OutlinedButton(onClick = { investmentsOpen = !investmentsOpen },
                                        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("payday_investments")) {
                                        Text(stringResource(if (investmentsOpen) R.string.payday_hide_investments else R.string.payday_show_investments))
                                    }
                                    if (!investmentsOpen && investments.any { (allocationValues[it] ?: 0L) != 0L })
                                        Text(stringResource(R.string.payday_investment_amounts_present), style = MaterialTheme.typography.bodySmall)
                                }
                                if (investmentsOpen) {
                                    item { Text(stringResource(R.string.payday_verify_investments)) }
                                    investments.forEach { type ->
                                        item(key = type.field) {
                                            PaydayAmountField(type.label(), amounts[type.ordinal], { setAmount(type, it) }, true, !busy, "payday_${type.field}")
                                            if (type.accountType != null && (allocationValues[type] ?: 0L) > 0)
                                                RoomReview(type, requireNotNull(allocationValues[type]), through ?: today, today, registered)
                                        }
                                    }
                                    item {
                                        TextButton(onClick = { registeredOpen = true }, enabled = !busy,
                                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                            Text(stringResource(R.string.payday_open_accounts))
                                        }
                                    }
                                }
                            }
                            3 -> {
                                item {
                                    PaydayHeading(R.string.payday_review_heading)
                                    if (plan == null) Text(stringResource(R.string.payday_invalid_plan))
                                    else {
                                        PaydaySummary(plan)
                                        investments.filter { it.accountType != null && plan.amount(it) > 0 }.forEach {
                                            RoomReview(it, plan.amount(it), plan.through, today, registered)
                                        }
                                        Text(stringResource(R.string.payday_no_moves), style = MaterialTheme.typography.bodyMedium)
                                        if (saved != null) Text(stringResource(R.string.payday_replacement_note), style = MaterialTheme.typography.bodySmall)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if (editing) {
                val enabled = !busy && !conflict && confirmed && when (step) {
                    0 -> cash != null && dateValid
                    1 -> essentialsValid
                    2 -> futureValid
                    else -> plan != null
                }
                Button(onClick = {
                    if (step < 3) step++
                    else plan?.let { draft -> write({ repository.save(draft, baseEditToken) }, R.string.payday_saved) }
                }, enabled = enabled, modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(bottom = 4.dp).testTag("payday_continue")) {
                    Text(stringResource(if (step == 3) R.string.payday_save else R.string.payday_continue))
                }
            }
        }
    }

    if (showDatePicker) {
        val initial = through?.takeIf { PaydayPlan.validDates(today, it) }
            ?.atStartOfDay(ZoneOffset.UTC)?.toInstant()?.toEpochMilli()
        val picker = rememberDatePickerState(initialSelectedDateMillis = initial)
        val selected = picker.selectedDateMillis?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate() }
        DatePickerDialog(onDismissRequest = { showDatePicker = false }, confirmButton = {
            TextButton(onClick = {
                throughText = requireNotNull(selected).toString()
                showDatePicker = false
            }, enabled = selected != null && start != null && selected >= today && PaydayPlan.validDates(start, selected)) {
                Text(stringResource(R.string.payday_use_date))
            }
        }, dismissButton = { TextButton(onClick = { showDatePicker = false }) { Text(stringResource(R.string.reg_cancel)) } }) {
            DatePicker(state = picker)
        }
    }
    if (confirmDiscard) AlertDialog(onDismissRequest = { confirmDiscard = false },
        title = { Text(stringResource(R.string.payday_discard_draft)) },
        text = { Text(stringResource(R.string.payday_discard_hint)) },
        confirmButton = { TextButton(onClick = {
            confirmDiscard = false
            editing = false
            step = 0
            notice = 0
        }) { Text(stringResource(R.string.payday_discard)) } },
        dismissButton = { TextButton(onClick = { confirmDiscard = false }) { Text(stringResource(R.string.reg_cancel)) } })
    if (confirmDelete) AlertDialog(onDismissRequest = { confirmDelete = false },
        title = { Text(stringResource(R.string.payday_delete)) },
        text = { Text(stringResource(R.string.payday_delete_hint)) },
        confirmButton = { TextButton(onClick = {
            confirmDelete = false
            saved?.let { existing -> write({ repository.delete(existing.editToken) }, R.string.payday_deleted) }
        }, enabled = confirmed && !busy) { Text(stringResource(R.string.payday_delete)) } },
        dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.reg_cancel)) } })
}

private fun paydayDate(date: LocalDate) = date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(CanadianLocale.current()))

private fun PaydayAllocation.label(): Int = when (this) {
    PaydayAllocation.BILLS -> R.string.payday_bills
    PaydayAllocation.DEBT -> R.string.payday_debt
    PaydayAllocation.ESSENTIALS -> R.string.payday_essentials
    PaydayAllocation.TAX_RESERVE -> R.string.payday_tax
    PaydayAllocation.BUFFER -> R.string.payday_buffer
    PaydayAllocation.SAVINGS -> R.string.payday_savings
    PaydayAllocation.TFSA -> R.string.payday_tfsa
    PaydayAllocation.FHSA -> R.string.payday_fhsa
    PaydayAllocation.RRSP -> R.string.payday_rrsp
    PaydayAllocation.OTHER_INVESTMENTS -> R.string.payday_other_investments
}

@Composable
private fun PaydayHeading(label: Int) {
    Text(stringResource(label), style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading() })
}

@Composable
private fun PaydayAmountField(label: Int, text: String, onChange: (String) -> Unit, optional: Boolean, enabled: Boolean, tag: String) {
    val invalid = text.isNotBlank() && parsePaydayCents(text) == null
    OutlinedTextField(text, onChange, label = { Text(stringResource(label)) }, singleLine = true,
        enabled = enabled, isError = invalid, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        supportingText = { if (invalid) Text(stringResource(R.string.payday_invalid_amount))
        else if (optional) Text(stringResource(R.string.payday_optional)) },
        modifier = Modifier.fillMaxWidth().testTag(tag))
}

@Composable
private fun PaydaySummary(plan: PaydayPlan) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Surface(color = if (plan.isShortfall) MaterialTheme.colorScheme.errorContainer else MaterialTheme.colorScheme.primaryContainer,
            contentColor = if (plan.isShortfall) MaterialTheme.colorScheme.onErrorContainer else MaterialTheme.colorScheme.onPrimaryContainer,
            shape = MaterialTheme.shapes.large, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                Text(stringResource(if (plan.isShortfall) R.string.payday_shortfall else R.string.payday_unallocated),
                    style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
                Text(registeredCurrency(if (plan.isShortfall) -plan.remainderCents else plan.remainderCents),
                    style = MaterialTheme.typography.displaySmall)
                Text(stringResource(R.string.payday_period, paydayDate(plan.start), paydayDate(plan.through)))
                Text(stringResource(if (plan.isShortfall) R.string.payday_shortfall_hint else R.string.payday_not_balance),
                    style = MaterialTheme.typography.bodySmall)
            }
        }
        Text(stringResource(R.string.payday_available_line, registeredCurrency(plan.cashCents)), style = MaterialTheme.typography.titleMedium)
        PaydayAllocation.entries.filter { plan.amount(it) > 0L }.forEach {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(stringResource(it.label()), style = MaterialTheme.typography.bodyMedium)
                Text(registeredCurrency(plan.amount(it)), style = MaterialTheme.typography.titleMedium)
            }
        }
        HorizontalDivider()
        Text(stringResource(R.string.payday_total_allocated, registeredCurrency(plan.allocatedCents)), style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
private fun RoomReview(type: PaydayAllocation, amount: Long, through: LocalDate, today: LocalDate, data: RegisteredFinanceState?) {
    val accountType = type.accountType ?: return
    val room = data?.let {
        RegisteredRoomEstimator.estimate(accountType, it.rooms.firstOrNull { snapshot -> snapshot.type == accountType }, it.entries, today)
    }
    val result = plannedRoomStatus(amount, through, today, room, data?.serverConfirmed == true)
    val label = stringResource(type.label())
    if (result != PlannedRoomStatus.NOT_ALLOCATED) {
        Text(stringResource(when (result) {
            PlannedRoomStatus.VERIFY_ROOM -> R.string.payday_room_unknown
            PlannedRoomStatus.EXCEEDS_RECORDED_ROOM -> R.string.payday_room_exceeds
            PlannedRoomStatus.WITHIN_RECORDED_ESTIMATE -> R.string.payday_room_estimated
            PlannedRoomStatus.NOT_ALLOCATED -> R.string.payday_verify_investments
        }, label), color = if (result == PlannedRoomStatus.EXCEEDS_RECORDED_ROOM) MaterialTheme.colorScheme.error
            else MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
    }
}
