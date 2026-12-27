package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.tooling.preview.Preview
import com.example.ui.theme.KindBudgetTheme
import com.example.R
import com.example.data.*
import com.example.finance.*
import com.example.ui.KindBudgetUiState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

private enum class PlannerPage { MENU, ITEMS, EDIT, CASH, GOALS, ACCOUNTS }
private data class CashAssumptions(val today: LocalDate, val days: Int, val opening: Long, val flows: List<ForecastFlow>)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PersonalForecastScreen(
    state: KindBudgetUiState.Ready,
    remote: ForecastEventsState?,
    loadError: Boolean,
    repository: ForecastEventStore,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    openItemsFirst: Boolean = false
) {
    val uid = state.profile.userId
    val today = Instant.ofEpochMilli(state.asOfMillis).atZone(ZoneId.systemDefault()).toLocalDate()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val registeredRepo = remember(context, uid) { PersonalFinanceStoreFactory.registered(context, uid) }
    var registered by remember(uid) { mutableStateOf<RegisteredFinanceState?>(null) }
    var page by remember(uid) { mutableStateOf(if (openItemsFirst) PlannerPage.ITEMS else PlannerPage.MENU) }
    var busy by remember(uid) { mutableStateOf(false) }
    var notice by remember(uid) { mutableIntStateOf(0) }
    var old by remember(uid) { mutableStateOf<SavedForecastEvent?>(null) }
    var draftId by remember(uid) { mutableStateOf("") }
    var title by remember(uid) { mutableStateOf("") }
    var amount by remember(uid) { mutableStateOf("") }
    var dateText by remember(uid) { mutableStateOf("") }
    var kind by remember(uid) { mutableStateOf(ForecastKind.EXPENSE) }
    var pickerOpen by remember { mutableStateOf(false) }
    var kindMenu by remember { mutableStateOf(false) }
    var discard by remember { mutableStateOf(false) }
    var delete by remember { mutableStateOf(false) }
    var olderOpen by remember { mutableStateOf(false) }
    var opening by remember(uid, today) { mutableStateOf("") }
    var useSchedules by remember(uid, today) { mutableStateOf(false) }
    var horizon by remember(uid) { mutableIntStateOf(30) }
    var selections by remember(uid, today, horizon) { mutableStateOf(emptySet<String>()) }
    var refsOpen by remember { mutableStateOf(false) }
    var assumptionsOpen by remember { mutableStateOf(false) }
    var timelineOpen by remember { mutableStateOf(false) }
    var calculated by remember(uid, today) { mutableStateOf<CashAssumptions?>(null) }
    var needsRecalculation by remember(uid, today) { mutableStateOf(false) }
    var focusGoal by remember(uid) { mutableStateOf<String?>(null) }
    var goalsOpen by remember(uid) { mutableStateOf(false) }

    val confirmed = !loadError && remote?.serverConfirmed == true
    val mainConfirmed = state.syncStatus == FinancialSyncStatus.CONFIRMED
    val records = remote?.records.orEmpty()
    val events = records.map { it.event }
    val through = PersonalForecast.through(today, horizon)
    val upcoming = PersonalForecast.upcoming(events, today, horizon)
    val older = records.filter { it.event.date < today }
    val due = PersonalForecast.reviewDue(events, today)
    val conflict = page == PlannerPage.EDIT && confirmed &&
        records.firstOrNull { it.event.id == draftId }?.editToken != old?.editToken

    LaunchedEffect(registeredRepo, page) {
        registered = null
        if (page == PlannerPage.GOALS || page == PlannerPage.CASH) {
            try { registeredRepo.observe().collect { registered = it } }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { registered = null }
        }
    }

    fun edit(record: SavedForecastEvent?) {
        old = record
        draftId = record?.event?.id ?: repository.newId()
        title = record?.event?.title.orEmpty()
        amount = record?.event?.amountCents?.let(::paydayAmountInput).orEmpty()
        dateText = (record?.event?.date ?: today).toString()
        kind = record?.event?.kind ?: ForecastKind.EXPENSE
        notice = 0
        page = PlannerPage.EDIT
    }

    fun back() {
        if (busy) return
        when (page) {
            PlannerPage.MENU -> onBack()
            PlannerPage.EDIT -> discard = true
            PlannerPage.ACCOUNTS -> page = PlannerPage.GOALS
            else -> { notice = 0; page = PlannerPage.MENU }
        }
    }
    BackHandler { back() }

    fun write(action: suspend () -> Unit, after: (() -> Unit)? = null) {
        if (busy || !confirmed) return
        busy = true
        notice = 0
        scope.launch {
            try {
                action()
                notice = R.string.forecast_saved
                after?.invoke()
            } catch (_: TimeoutCancellationException) {
                notice = R.string.forecast_uncertain
                onRetry()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                notice = R.string.forecast_failed
                onRetry()
            } finally { busy = false }
        }
    }

    if (page == PlannerPage.ACCOUNTS) {
        RegisteredAccountsScreen(uid, onBack = { page = PlannerPage.GOALS }, modifier = modifier)
        return
    }

    // Explicit dated references, not automatic monthly budget or balance deductions.
    val references = remember(state.reminders, state.debts, state.transactions, today, horizon) {
        val month = YearMonth.from(today)
        val bills = state.reminders.filterNot { it.isFreeTrial }.mapNotNull {
            val cents = existingAmountCents(it.amountCents) ?: return@mapNotNull null
            val handled = month.takeIf { _ -> state.upcomingBillsThisMonth.none { bill -> bill.id == it.id } }
                ?: runCatching { YearMonth.parse(it.lastHandledMonthKey) }.getOrNull()
            RecurringObligation(it.id, it.name, ObligationKind.BILL, it.dueDayOfMonth.toInt(), cents, listOfNotNull(handled).toSet())
        }
        (PaydayObligations.references(today, through, bills) +
            com.example.finance.PersonalCashPlan.debtReferences(state.debts, state.transactions, state.asOfMillis, through)).sortedBy { it.date }
    }
    fun refKey(ref: DatedObligation) = "${ref.key}:${ref.source.amountCents}"
    val includedRefs = references.filter { refKey(it) in selections }
    val scheduledFlows = if (useSchedules && state.scheduleSyncStatus == FinancialSyncStatus.CONFIRMED) {
        com.example.finance.PersonalCashPlan.scheduledFlows(state.schedules, today, through).filterNot { flow ->
            // A manually selected obligation may describe the same monthly schedule.
            val rule = state.schedules.firstOrNull { flow.key.startsWith("schedule:${it.id}:") }
            rule != null && includedRefs.any { ref -> maxOf(today, ref.date) == flow.date &&
                ref.source.name.equals(rule.title, true) && ref.source.amountCents == flow.amountCents } ||
                rule != null && upcoming.any { event -> event.date == flow.date && event.title.equals(rule.title, true) &&
                    event.amountCents == flow.amountCents && (event.kind == ForecastKind.INCOME) == flow.incoming }
        }
    } else emptyList()
    val flows = upcoming.map(PersonalForecast::eventFlow) + includedRefs.map { PersonalForecast.referenceFlow(it, today) } + scheduledFlows
    val input = parseOpeningCents(opening)?.let { CashAssumptions(today, horizon, it, flows) }
    LaunchedEffect(input, confirmed, mainConfirmed) {
        if (calculated != null && (!confirmed || !mainConfirmed || calculated != input)) {
            calculated = null
            needsRecalculation = true
        }
    }
    val result = if (confirmed && mainConfirmed && calculated != null && calculated == input)
        runCatching { PersonalForecast.calculate(today, horizon, requireNotNull(input).opening, flows) }.getOrNull()
    else null
    val registeredChecks = if (confirmed && (page == PlannerPage.GOALS || page == PlannerPage.CASH)) {
        val rows = if (page == PlannerPage.CASH) upcoming else PersonalForecast.upcoming(events, today, 60)
        forecastRoomChecks(rows, today, registered?.rooms.orEmpty(), registered?.entries.orEmpty(), registered?.serverConfirmed == true)
    } else emptyList()

    val date = runCatching { LocalDate.parse(dateText) }.getOrNull()
    val validDate = date != null && (date in today..today.plusDays(365) || date == old?.event?.date) && date.year in 2000..2100
    val cents = parsePaydayCents(amount)?.takeIf { it > 0L }

    Box(modifier.fillMaxSize().imePadding().testTag("personal_forecast_screen"), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 780.dp).fillMaxSize().padding(horizontal = 20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            TextButton(onClick = ::back, enabled = !busy, modifier = Modifier.heightIn(min = 48.dp)) {
                Text(stringResource(R.string.reg_back))
            }
            Text(stringResource(when (page) {
                PlannerPage.MENU -> R.string.forecast_title
                PlannerPage.ITEMS -> R.string.forecast_items
                PlannerPage.EDIT -> if (old == null) R.string.forecast_add else R.string.forecast_edit
                PlannerPage.CASH -> R.string.forecast_cash
                PlannerPage.GOALS -> R.string.forecast_goals
                PlannerPage.ACCOUNTS -> R.string.forecast_goals
            }), style = MaterialTheme.typography.headlineMedium, modifier = Modifier.semantics { heading() })
            if (notice != 0) Text(stringResource(notice), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            key(page) {
                LazyColumn(Modifier.weight(1f).fillMaxWidth(),
                    contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (!confirmed) item {
                        Text(stringResource(if (loadError) R.string.forecast_load_failed else R.string.forecast_sync),
                            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                        if (loadError) OutlinedButton(onClick = onRetry, enabled = !busy,
                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_retry)) }
                    }
                    when (page) {
                        PlannerPage.MENU -> {
                            item {
                                Text(stringResource(R.string.forecast_intro), style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (confirmed && due) item {
                                Button(onClick = { page = PlannerPage.ITEMS }, modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                                    Text(stringResource(R.string.forecast_review_due))
                                }
                            }
                            item {
                                PlannerMenuLinks(
                                    onCash = { page = PlannerPage.CASH },
                                    onItems = { page = PlannerPage.ITEMS },
                                    onGoals = { page = PlannerPage.GOALS }
                                )
                            }
                        }
                        PlannerPage.ITEMS -> {
                            item {
                                Text(stringResource(R.string.forecast_item_hint))
                                Button(onClick = { edit(null) }, enabled = confirmed && !busy,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("forecast_add_event")) { Text(stringResource(R.string.forecast_add)) }
                                if (confirmed && events.isEmpty()) Text(stringResource(R.string.forecast_empty), style = MaterialTheme.typography.bodyMedium)
                            }
                            records.filter { it.event.date >= today }.forEach { row ->
                                item(key = row.event.id) {
                                    PlannedItem(row, confirmed && !busy, onEdit = { edit(row) }, onReview = {
                                        write({ repository.save(row.event.copy(reviewed = true), row.editToken) })
                                    })
                                }
                            }
                            if (older.isNotEmpty()) {
                                item {
                                    OutlinedButton(onClick = { olderOpen = !olderOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                        Text(stringResource(if (olderOpen) R.string.forecast_hide_past else R.string.forecast_show_past, older.size))
                                    }
                                    if (olderOpen) Text(stringResource(R.string.forecast_past_hint))
                                }
                                if (olderOpen) older.forEach { row ->
                                    item(key = row.event.id) { PlannedItem(row, confirmed && !busy, { edit(row) }, {
                                        write({ repository.save(row.event.copy(reviewed = true), row.editToken) })
                                    }) }
                                }
                            }
                        }
                        PlannerPage.EDIT -> {
                            if (conflict) item { Text(stringResource(R.string.forecast_conflict), color = MaterialTheme.colorScheme.error) }
                            item {
                                OutlinedTextField(title, { if (it.length <= 80 && it.none { ch -> ch.isISOControl() }) title = it }, enabled = !busy, singleLine = true,
                                    label = { Text(stringResource(R.string.forecast_item_name)) }, modifier = Modifier.fillMaxWidth())
                            }
                            item {
                                OutlinedTextField(amount, { if (it.length <= 20) amount = it }, enabled = !busy, singleLine = true,
                                    label = { Text(stringResource(R.string.forecast_amount)) }, isError = amount.isNotBlank() && cents == null,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                    supportingText = { if (amount.isNotBlank() && cents == null) Text(stringResource(R.string.payday_invalid_amount)) },
                                    modifier = Modifier.fillMaxWidth())
                            }
                            item {
                                OutlinedTextField(dateText, { if (it.length <= 10) dateText = it }, enabled = !busy, singleLine = true,
                                    label = { Text(stringResource(R.string.forecast_date)) }, isError = dateText.isNotBlank() && !validDate,
                                    supportingText = { Text(stringResource(R.string.forecast_date_hint)) }, modifier = Modifier.fillMaxWidth())
                                OutlinedButton(onClick = { pickerOpen = true }, enabled = !busy,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.payday_choose_date)) }
                            }
                            item {
                                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text(stringResource(R.string.forecast_kind), style = MaterialTheme.typography.titleMedium)
                                    Box {
                                        OutlinedButton(onClick = { kindMenu = true }, enabled = !busy,
                                            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                            Text(stringResource(kind.label()), modifier = Modifier.weight(1f))
                                            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = null)
                                        }
                                        DropdownMenu(expanded = kindMenu, onDismissRequest = { kindMenu = false }) {
                                            ForecastKind.entries.forEach { type ->
                                                DropdownMenuItem(text = { Text(stringResource(type.label())) }, onClick = {
                                                    kind = type; kindMenu = false
                                                })
                                            }
                                        }
                                    }
                                }
                            }
                            item {
                                if (kind == ForecastKind.TAX_RESERVE) Text(stringResource(R.string.forecast_tax_hint))
                                if (kind.accountType != null) Text(stringResource(R.string.forecast_room_hint))
                                if (kind == ForecastKind.INCOME) Text(stringResource(R.string.forecast_income_hint))
                                Button(onClick = {
                                    val proposed = ForecastEvent(draftId, title.trim(), requireNotNull(date), kind, requireNotNull(cents))
                                    val draft = proposed.copy(reviewed = old?.event?.copy(reviewed = false) == proposed && old?.event?.reviewed == true)
                                    write({ repository.save(draft, old?.editToken) }) { page = PlannerPage.ITEMS }
                                }, enabled = confirmed && !busy && !conflict && title.isNotBlank() && validDate && cents != null,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("forecast_save_event")) { Text(stringResource(R.string.forecast_save)) }
                                if (old != null) OutlinedButton(onClick = { delete = true }, enabled = confirmed && !busy && !conflict,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.forecast_delete)) }
                            }
                        }
                        PlannerPage.CASH -> {
                            item {
                                Text(stringResource(R.string.forecast_cash_hint))
                                val observed = state.cashPosition.openingSpendableCents
                                OutlinedButton(onClick = {
                                    if (observed != null) opening = paydayAmountInput(observed)
                                    selections = references.map(::refKey).toSet()
                                    useSchedules = state.scheduleSyncStatus == FinancialSyncStatus.CONFIRMED
                                }, enabled = mainConfirmed && (observed != null || references.isNotEmpty() ||
                                    state.scheduleSyncStatus == FinancialSyncStatus.CONFIRMED && state.schedules.isNotEmpty()),
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(R.string.forecast_prefill_tracked))
                                }
                                Text(stringResource(R.string.forecast_prefill_hint), style = MaterialTheme.typography.bodySmall)
                                OutlinedTextField(opening, { if (it.length <= 20) opening = it }, singleLine = true,
                                    label = { Text(stringResource(R.string.forecast_opening)) },
                                    isError = opening.isNotBlank() && input == null,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text), // permits a negative opening balance
                                    supportingText = { Text(stringResource(R.string.forecast_opening_hint)) },
                                    modifier = Modifier.fillMaxWidth().testTag("forecast_opening"))
                            }
                            item { Text(stringResource(R.string.forecast_horizon), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() }) }
                            PersonalForecast.horizons.forEach { days ->
                                item(key = "horizon_$days") { SelectRow(stringResource(R.string.forecast_days, days), horizon == days, true) { horizon = days } }
                            }
                            item {
                                Text(stringResource(R.string.forecast_through, forecastDate(through)))
                                Text(stringResource(R.string.forecast_items_count, upcoming.size))
                                SelectRow(stringResource(R.string.forecast_use_schedules), useSchedules,
                                    state.scheduleSyncStatus == FinancialSyncStatus.CONFIRMED) { useSchedules = !useSchedules }
                                if (useSchedules) Text(stringResource(R.string.forecast_schedule_count, scheduledFlows.size))
                                TextButton(onClick = { assumptionsOpen = !assumptionsOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(if (assumptionsOpen) R.string.forecast_hide_assumptions else R.string.forecast_show_assumptions))
                                }
                                if (assumptionsOpen && useSchedules) scheduledFlows.forEach { flow ->
                                    val title = state.schedules.firstOrNull { flow.key.startsWith("schedule:${it.id}:") }?.title ?: ""
                                    Text(stringResource(R.string.forecast_assumption_line, title, forecastDate(flow.date),
                                        registeredCurrency(if (flow.incoming) flow.amountCents else -flow.amountCents)))
                                }
                                if (assumptionsOpen) upcoming.forEach { e ->
                                    Text(stringResource(R.string.forecast_assumption_line, e.title, forecastDate(e.date),
                                        registeredCurrency(if (e.kind == ForecastKind.INCOME) e.amountCents else -e.amountCents)))
                                }
                                if (older.isNotEmpty()) Text(stringResource(R.string.forecast_past_count, older.size), style = MaterialTheme.typography.bodySmall)
                                OutlinedButton(onClick = { page = PlannerPage.ITEMS }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(R.string.forecast_items))
                                }
                            }
                            item {
                                OutlinedButton(onClick = { refsOpen = !refsOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(if (refsOpen) R.string.payday_hide_refs else R.string.payday_show_refs))
                                }
                                Text(stringResource(R.string.forecast_selected_refs, includedRefs.size))
                                if (!mainConfirmed) Text(stringResource(R.string.forecast_sync))
                                if (refsOpen) {
                                    Text(stringResource(R.string.forecast_refs_hint))
                                    if (references.isEmpty()) Text(stringResource(R.string.payday_no_refs))
                                }
                            }
                            if (refsOpen) references.forEach { ref ->
                                item(key = ref.key) {
                                    val selected = refKey(ref) in selections
                                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(selected, enabled = mainConfirmed,
                                        role = Role.Checkbox, onValueChange = {
                                            selections = if (it) selections + refKey(ref) else selections - refKey(ref)
                                        }).padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Checkbox(selected, onCheckedChange = null, enabled = mainConfirmed)
                                        Column(Modifier.weight(1f)) {
                                            Text(ref.source.name)
                                            Text(stringResource(R.string.forecast_ref_line, forecastDate(ref.date), registeredCurrency(ref.source.amountCents)),
                                                style = MaterialTheme.typography.bodySmall)
                                            if (ref.pastDueDate) Text(stringResource(R.string.forecast_ref_earlier), style = MaterialTheme.typography.bodySmall)
                                        }
                                    }
                                }
                            }
                            item {
                                Text(stringResource(R.string.forecast_calculate_hint), style = MaterialTheme.typography.bodyMedium)
                                Button(onClick = { calculated = input; needsRecalculation = false }, enabled = confirmed && mainConfirmed && input != null,
                                    modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).testTag("forecast_calculate")) {
                                    Text(stringResource(R.string.forecast_calculate))
                                }
                                if (needsRecalculation || (calculated != null && result == null)) Text(stringResource(R.string.forecast_recalculate),
                                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                            }
                            if (result != null) {
                                item { ForecastSummary(result, through) }
                                if (registeredChecks.isNotEmpty()) item { RoomChecks(registeredChecks) }
                                item {
                                    TextButton(onClick = { timelineOpen = !timelineOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                        Text(stringResource(if (timelineOpen) R.string.forecast_hide_timeline else R.string.forecast_show_timeline))
                                    }
                                }
                                if (timelineOpen) result.days.filter { it.incomingCents != 0L || it.outgoingCents != 0L || it.date == today || it.date == through }.forEach { day ->
                                    item(key = "day_${day.date}") {
                                        Text(forecastDate(day.date), style = MaterialTheme.typography.titleSmall)
                                        Text(stringResource(R.string.forecast_day_line, registeredCurrency(day.incomingCents), registeredCurrency(day.outgoingCents), registeredCurrency(day.closingCents)))
                                        if (day.lowCents < 0) Text(stringResource(R.string.forecast_day_low, registeredCurrency(day.lowCents)))
                                        HorizontalDivider()
                                    }
                                }
                            }
                        }
                        PlannerPage.GOALS -> {
                            val zone = ZoneId.systemDefault()
                            val goals = state.savingsGoals.mapNotNull { goal ->
                                val target = goal.targetDateMillis.takeIf { it > 0L }?.let { Instant.ofEpochMilli(it).atZone(zone).toLocalDate() }
                                val pace = goalPace(goal.targetAmountCents, goal.currentAmountCents, target, today) ?: return@mapNotNull null
                                if (pace.gapCents == 0L) null else goal to pace
                            }.sortedWith(compareBy<Pair<SavingsGoal, GoalPace>> { it.second.target == null }.thenBy { it.second.target }.thenBy { it.first.id })
                            val selected = goals.firstOrNull { it.first.id == focusGoal } ?: goals.firstOrNull()
                            item {
                                Text(stringResource(R.string.forecast_goal_hint))
                                if (!mainConfirmed) Text(stringResource(R.string.forecast_sync))
                                else if (selected == null) Text(stringResource(R.string.forecast_no_goals))
                                else {
                                    val (goal, pace) = selected
                                    Surface(color = MaterialTheme.colorScheme.primaryContainer, contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
                                        shape = MaterialTheme.shapes.large, modifier = Modifier.fillMaxWidth()) {
                                        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                            Text(goal.name, style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading() })
                                            Text(stringResource(R.string.forecast_goal_gap, registeredCurrency(pace.gapCents)), style = MaterialTheme.typography.titleMedium)
                                            if (pace.target != null) Text(stringResource(R.string.forecast_goal_date, forecastDate(pace.target)))
                                            if (pace.weeklyCents != null) Text(stringResource(R.string.forecast_goal_weekly, registeredCurrency(pace.weeklyCents)))
                                            else Text(stringResource(if (pace.target == null) R.string.forecast_goal_no_date else R.string.forecast_goal_review_date))
                                        }
                                    }
                                    if (goals.size > 1) OutlinedButton(onClick = { goalsOpen = !goalsOpen }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                        Text(stringResource(R.string.forecast_choose_goal))
                                    }
                                }
                            }
                            if (mainConfirmed && goalsOpen) goals.forEach { (goal, _) -> item(key = goal.id) {
                                SelectRow(goal.name, selected?.first?.id == goal.id, true) { focusGoal = goal.id; goalsOpen = false }
                            } }
                            item {
                                Text(stringResource(R.string.forecast_accounts_scope), style = MaterialTheme.typography.bodySmall)
                                if (registeredChecks.isEmpty()) {
                                    ForecastHeading(R.string.forecast_accounts_heading)
                                    Text(stringResource(if (confirmed) R.string.forecast_no_contributions else R.string.forecast_sync))
                                } else RoomChecks(registeredChecks)
                                OutlinedButton(onClick = { page = PlannerPage.ACCOUNTS }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                                    Text(stringResource(R.string.payday_open_accounts))
                                }
                                Text(stringResource(R.string.forecast_tax_hint), style = MaterialTheme.typography.bodySmall)
                            }
                        }
                        PlannerPage.ACCOUNTS -> Unit
                    }
                }
            }
        }
    }

    if (pickerOpen) {
        val initial = date?.takeIf { validDate }?.atStartOfDay(ZoneOffset.UTC)?.toInstant()?.toEpochMilli()
        val picker = rememberDatePickerState(initialSelectedDateMillis = initial)
        val chosen = picker.selectedDateMillis?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate() }
        DatePickerDialog(onDismissRequest = { pickerOpen = false },
            confirmButton = { TextButton(onClick = { dateText = requireNotNull(chosen).toString(); pickerOpen = false },
                enabled = chosen != null && chosen in today..today.plusDays(365) && chosen.year <= 2100) { Text(stringResource(R.string.payday_use_date)) } },
            dismissButton = { TextButton(onClick = { pickerOpen = false }) { Text(stringResource(R.string.reg_cancel)) } }) {
            DatePicker(state = picker)
        }
    }
    if (discard) AlertDialog(onDismissRequest = { discard = false }, title = { Text(stringResource(R.string.payday_discard_draft)) },
        text = { Text(stringResource(R.string.payday_discard_hint)) },
        confirmButton = { TextButton(onClick = { discard = false; page = PlannerPage.ITEMS; notice = 0 }) { Text(stringResource(R.string.payday_discard)) } },
        dismissButton = { TextButton(onClick = { discard = false }) { Text(stringResource(R.string.reg_cancel)) } })
    if (delete) AlertDialog(onDismissRequest = { delete = false }, title = { Text(stringResource(R.string.forecast_delete)) },
        text = { Text(stringResource(R.string.forecast_delete_hint)) },
        confirmButton = { TextButton(onClick = {
            delete = false
            old?.let { row -> write({ repository.delete(row) }) { page = PlannerPage.ITEMS } }
        }, enabled = confirmed && !busy && !conflict) { Text(stringResource(R.string.forecast_delete)) } },
        dismissButton = { TextButton(onClick = { delete = false }) { Text(stringResource(R.string.reg_cancel)) } })
}

private fun forecastDate(date: LocalDate) = date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(CanadianLocale.current()))
private fun ForecastKind.label(): Int = when (this) {
    ForecastKind.EXPENSE -> R.string.forecast_expense
    ForecastKind.INCOME -> R.string.forecast_income
    ForecastKind.TAX_RESERVE -> R.string.payday_tax
    ForecastKind.SAVINGS -> R.string.payday_savings
    ForecastKind.TFSA -> R.string.payday_tfsa
    ForecastKind.FHSA -> R.string.payday_fhsa
    ForecastKind.RRSP -> R.string.payday_rrsp
}

@Composable private fun ForecastHeading(label: Int) {
    Text(stringResource(label), style = MaterialTheme.typography.titleLarge, modifier = Modifier.semantics { heading() })
}

@Composable private fun SelectRow(label: String, selected: Boolean, enabled: Boolean, onSelect: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(selected, enabled = enabled, role = Role.RadioButton,
        onClick = onSelect).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        RadioButton(selected, onClick = null, enabled = enabled)
        Text(label, modifier = Modifier.weight(1f))
    }
}

@Composable private fun PlannedItem(row: SavedForecastEvent, enabled: Boolean, onEdit: () -> Unit, onReview: () -> Unit) {
    val event = row.event
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surface) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(event.title, style = MaterialTheme.typography.titleMedium)
            Text(stringResource(R.string.forecast_item_line, stringResource(event.kind.label()), forecastDate(event.date)))
            Text(registeredCurrency(event.amountCents), style = MaterialTheme.typography.titleLarge)
            if (event.reviewed) Text(stringResource(R.string.forecast_reviewed), style = MaterialTheme.typography.bodySmall)
            if (!event.reviewed && event.kind != ForecastKind.INCOME) TextButton(onClick = onReview, enabled = enabled,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.forecast_mark_reviewed)) }
            TextButton(onClick = onEdit, enabled = enabled, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text(stringResource(R.string.forecast_edit))
            }
        }
    }
}

@Composable private fun ForecastSummary(result: ForecastResult, through: LocalDate) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.testTag("forecast_result")) {
        Surface(color = if (result.firstShortfall == null) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.errorContainer,
            contentColor = if (result.firstShortfall == null) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onErrorContainer,
            shape = MaterialTheme.shapes.large, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.forecast_lowest), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
                Text(registeredCurrency(result.lowestCents), style = MaterialTheme.typography.displaySmall)
                Text(if (result.firstShortfall == null) stringResource(R.string.forecast_no_shortfall)
                    else stringResource(R.string.forecast_first_shortfall, forecastDate(result.firstShortfall)),
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                Text(stringResource(R.string.forecast_end, forecastDate(through), registeredCurrency(result.endingCents)))
            }
        }
        Text(stringResource(R.string.forecast_totals, registeredCurrency(result.totalIncomingCents), registeredCurrency(result.totalOutgoingCents)))
        if (result.totalIncomingCents > 0) {
            Text(stringResource(R.string.forecast_stress, registeredCurrency(result.endingWithoutIncomeCents)), style = MaterialTheme.typography.titleMedium)
            result.firstShortfallWithoutIncome?.let { Text(stringResource(R.string.forecast_first_shortfall, forecastDate(it))) }
        }
        Text(stringResource(R.string.forecast_not_balance), style = MaterialTheme.typography.bodySmall)
    }
}

@Composable private fun RoomChecks(checks: List<ForecastRoomCheck>) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ForecastHeading(R.string.forecast_accounts_heading)
        checks.forEach { item ->
            Text(stringResource(R.string.forecast_room_line, item.type.abbreviation(), registeredCurrency(item.amountCents)), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(when (item.status) {
                PlannedRoomStatus.EXCEEDS_RECORDED_ROOM -> R.string.forecast_room_excess
                PlannedRoomStatus.WITHIN_RECORDED_ESTIMATE -> R.string.forecast_room_within
                else -> R.string.forecast_room_verify
            }))
        }
        Text(stringResource(R.string.forecast_room_hint), style = MaterialTheme.typography.bodySmall)
    }
}

/** A single tappable row rather than three equally prominent buttons. */
@Composable
private fun PlannerLink(label: Int, description: Int, onClick: () -> Unit) {
    Surface(onClick = onClick, modifier = Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.surface) {
        Row(Modifier.fillMaxWidth().heightIn(min = 72.dp).padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(stringResource(label), style = MaterialTheme.typography.titleMedium)
                Text(stringResource(description), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun PlannerMenuLinks(onCash: () -> Unit, onItems: () -> Unit, onGoals: () -> Unit) {
    Surface(color = MaterialTheme.colorScheme.surface, shape = MaterialTheme.shapes.large,
        modifier = Modifier.fillMaxWidth()) {
        Column {
            PlannerLink(R.string.forecast_cash, R.string.forecast_cash_description, onCash)
            HorizontalDivider(Modifier.padding(horizontal = 18.dp), color = MaterialTheme.colorScheme.outlineVariant)
            PlannerLink(R.string.forecast_items, R.string.forecast_items_description, onItems)
            HorizontalDivider(Modifier.padding(horizontal = 18.dp), color = MaterialTheme.colorScheme.outlineVariant)
            PlannerLink(R.string.forecast_goals, R.string.forecast_goals_description, onGoals)
        }
    }
}

/** Layout-only previews, no Firebase session, network, or personal financial data. */
@Preview(name = "Plan ahead – light", widthDp = 390, showBackground = true)
@Composable
private fun ForecastMenuPreview() {
    KindBudgetTheme(darkTheme = false) {
        Surface(color = MaterialTheme.colorScheme.background) {
            Column(Modifier.fillMaxWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                TextButton(onClick = {}) { Text(stringResource(R.string.reg_back)) }
                Text(stringResource(R.string.forecast_title), style = MaterialTheme.typography.headlineMedium)
                Text(stringResource(R.string.forecast_intro), style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                PlannerMenuLinks({}, {}, {})
            }
        }
    }
}

@Preview(name = "Cash preview – dark / large text", widthDp = 390, fontScale = 1.5f, showBackground = true)
@Composable
private fun ForecastResultPreview() {
    val date = LocalDate.of(2026, 12, 20)
    val result = PersonalForecast.calculate(date, 7, 100000L, listOf(
        ForecastFlow("demo_expense", date.plusDays(1), 37500L, false),
        ForecastFlow("demo_income", date.plusDays(3), 80000L, true)))
    KindBudgetTheme(darkTheme = true) {
        Surface(color = MaterialTheme.colorScheme.background) {
            Column(Modifier.fillMaxWidth().padding(20.dp)) {
                ForecastSummary(result, date.plusDays(6))
            }
        }
    }
}
