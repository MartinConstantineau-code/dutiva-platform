package ca.dutiva.invest.wear

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyListScope
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.AppScaffold
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ColorScheme
import androidx.wear.compose.material3.FilledTonalButton
import androidx.wear.compose.material3.ListHeader
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.OutlinedButton
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.TitleCard
import androidx.wear.compose.navigation.SwipeDismissableNavHost
import androidx.wear.compose.navigation.composable
import androidx.wear.compose.navigation.rememberSwipeDismissableNavController
import ca.dutiva.core.CashMove
import ca.dutiva.core.coreVersion
import ca.dutiva.design.DutivaTokens

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { InvestWearApp() }
    }
}

@Composable
fun InvestWearApp(model: BookViewModel = viewModel()) {
    val state by model.state.collectAsStateWithLifecycle()
    val nav = rememberSwipeDismissableNavController()
    MaterialTheme(colorScheme = investColors) {
        AppScaffold {
            SwipeDismissableNavHost(navController = nav, startDestination = "home") {
                composable("home") {
                    HomeScreen(state, onAccount = { nav.navigate("account/$it") })
                }
                composable("account/{id}") { entry ->
                    val id = entry.arguments?.getString("id").orEmpty()
                    AccountScreen(state, id, model)
                }
            }
        }
    }
}

/** Watch faces are dark: the signature theme, from the shared tokens. */
private val investColors =
    DutivaTokens.dark.let { t ->
        ColorScheme(
            primary = t.signal,
            onPrimary = t.onFill,
            secondary = t.info,
            onSecondary = t.onFill,
            background = t.void,
            onBackground = t.text1,
            surfaceContainerLow = t.floor,
            surfaceContainer = t.panel,
            surfaceContainerHigh = t.raised,
            onSurface = t.text1,
            onSurfaceVariant = t.text2,
            outline = t.lineStrong,
            outlineVariant = t.line,
            error = t.neg,
            onError = t.onFill,
        )
    }

@Composable
private fun french(): Boolean = LocalConfiguration.current.locales[0].language == "fr"

@Composable
private fun List(content: ScalingLazyListScope.() -> Unit) {
    val listState = rememberScalingLazyListState()
    ScreenScaffold(scrollState = listState) {
        ScalingLazyColumn(state = listState, modifier = Modifier.fillMaxWidth(), content = content)
    }
}

/** Today first (drop mode's own words, the value, the one next step), then cash and each account. */
@Composable
fun HomeScreen(state: BookState, onAccount: (String) -> Unit) {
    val fr = french()
    List {
        val words = state.dropWords
        val line = state.dropLine
        if (words != null && line != null) {
            item { ListHeader { Text(stringResource(R.string.drop_kicker)) } }
            item {
                Text(
                    stringResource(R.string.drop_line, formatPct(line, fr)),
                    style = MaterialTheme.typography.bodySmall,
                    textAlign = TextAlign.Center,
                )
            }
            item {
                Text(
                    "\u201C$words\u201D",
                    style = MaterialTheme.typography.titleMedium,
                    textAlign = TextAlign.Center,
                )
            }
            item {
                Text(
                    stringResource(R.string.drop_calm),
                    style = MaterialTheme.typography.bodySmall,
                    textAlign = TextAlign.Center,
                )
            }
        }
        val value = state.value
        val ccy = state.valueCurrency
        if (value != null && ccy != null) {
            item { ListHeader { Text(stringResource(R.string.portfolio_value)) } }
            item {
                Text(formatMoney(value, ccy, fr), style = MaterialTheme.typography.displaySmall)
            }
            state.sinceLast?.let { change ->
                item {
                    val text =
                        when (change.direction) {
                            "up" -> stringResource(R.string.up_since_last, formatPct(change.pct, fr))
                            "down" ->
                                stringResource(R.string.down_since_last, formatPct(change.pct, fr))
                            else -> stringResource(R.string.flat_since_last)
                        }
                    Text(text, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
                }
            }
        }
        if (state.tradesWaiting > 0) {
            item {
                Text(
                    pluralStringResource(
                        R.plurals.trades_waiting,
                        state.tradesWaiting,
                        state.tradesWaiting,
                    ),
                    textAlign = TextAlign.Center,
                )
            }
        }
        item { ListHeader { Text(stringResource(R.string.cash)) } }
        state.totals.forEach { total ->
            item {
                Text(
                    formatMoney(total.synced, total.currency, fr),
                    style = MaterialTheme.typography.displaySmall,
                )
            }
            item {
                val line =
                    if (total.pendingCount > 0u) {
                        stringResource(
                            R.string.after_pending,
                            formatMoney(total.projected, total.currency, fr),
                            total.pendingCount.toInt(),
                        )
                    } else {
                        pluralStringResource(
                            R.plurals.accounts_count,
                            total.accounts.toInt(),
                            total.accounts.toInt(),
                        )
                    }
                Text(line, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
            }
        }
        state.accounts.forEach { a ->
            item {
                TitleCard(
                    onClick = { onAccount(a.id) },
                    title = { Text(a.name) },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(formatMoney(a.syncedBalance, a.currency, fr))
                }
            }
        }
        item {
            Text(
                stringResource(R.string.preview_note),
                style = MaterialTheme.typography.bodySmall,
                textAlign = TextAlign.Center,
            )
        }
        item {
            Text(
                stringResource(R.string.core_version, coreVersion()),
                style = MaterialTheme.typography.labelSmall,
            )
        }
    }
}

/** Quick capture on the wrist: preset amounts, pending entries, recent history. */
@Composable
fun AccountScreen(state: BookState, accountId: String, model: BookViewModel) {
    val fr = french()
    val account = state.accounts.firstOrNull { it.id == accountId } ?: return
    val entries = state.entries[accountId].orEmpty()
    List {
        item { ListHeader { Text(account.name) } }
        item {
            Text(
                formatMoney(account.syncedBalance, account.currency, fr),
                style = MaterialTheme.typography.displaySmall,
            )
        }
        if (account.pendingCount > 0u) {
            item {
                Text(
                    stringResource(
                        R.string.after_pending,
                        formatMoney(account.projectedBalance, account.currency, fr),
                        account.pendingCount.toInt(),
                    ),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        }
        state.error?.let { error ->
            item {
                Text(
                    stringResource(error),
                    color = MaterialTheme.colorScheme.error,
                    textAlign = TextAlign.Center,
                )
            }
        }
        listOf("20", "50").forEach { amount ->
            item {
                Button(
                    onClick = { model.record(accountId, CashMove.DEPOSIT, amount) },
                    modifier = Modifier.fillMaxWidth(),
                    label = {
                        Text(stringResource(R.string.deposit_amount, formatMoney(amount, account.currency, fr)))
                    },
                )
            }
        }
        item {
            FilledTonalButton(
                onClick = { model.record(accountId, CashMove.WITHDRAWAL, "20") },
                modifier = Modifier.fillMaxWidth(),
                label = {
                    Text(stringResource(R.string.withdraw_amount, formatMoney("20", account.currency, fr)))
                },
            )
        }
        entries.filter { it.state == "pending" }.forEach { e ->
            item {
                TitleCard(
                    onClick = {},
                    title = { Text(stringResource(R.string.waiting)) },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(kindAndAmount(e.kind, e.amount, e.currency, fr))
                }
            }
            if (e.cancellable) {
                item {
                    OutlinedButton(
                        onClick = { model.cancel(e.id) },
                        modifier = Modifier.fillMaxWidth(),
                        label = { Text(stringResource(R.string.cancel_entry)) },
                    )
                }
            }
        }
        val recent = entries.filter { it.state == "synced" }.take(5)
        if (recent.isNotEmpty()) {
            item { ListHeader { Text(stringResource(R.string.recent)) } }
            recent.forEach { e ->
                item { Text(kindAndAmount(e.kind, e.amount, e.currency, fr)) }
            }
        }
    }
}

@Composable
private fun kindAndAmount(kind: String, amount: String, currency: String, fr: Boolean): String {
    val label = stringResource(if (kind == "withdrawal") R.string.withdrawal else R.string.deposit)
    val sign = if (kind == "withdrawal") "−" else ""
    return "$label $sign${formatMoney(amount, currency, fr)}"
}
