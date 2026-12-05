package ca.dutiva.invest.wear

import androidx.annotation.StringRes
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import ca.dutiva.core.Account
import ca.dutiva.core.CashMove
import ca.dutiva.core.CashTotal
import ca.dutiva.core.InvestCore
import ca.dutiva.core.DutivaException
import ca.dutiva.core.Entry
import ca.dutiva.core.ValueChange
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the screens show. Every figure comes from the core as exact text. */
data class BookState(
    val totals: List<CashTotal> = emptyList(),
    val accounts: List<Account> = emptyList(),
    val entries: Map<String, List<Entry>> = emptyMap(),
    /** Today: the whole portfolio's value and its change since the last check. */
    val value: String? = null,
    val valueCurrency: String? = null,
    val sinceLast: ValueChange? = null,
    /** Trades waiting for the holder's OK. */
    val tradesWaiting: Int = 0,
    /** Drop mode, the server's verdict: the line crossed and the holder's own words. */
    val dropLine: String? = null,
    val dropWords: String? = null,
    @StringRes val error: Int? = null,
)

/**
 * The watch's view of the book. Holds one core for the app's life; every
 * core call runs on [Dispatchers.IO], never the UI thread.
 *
 * For now the watch opens the core's preview book: watch sign-in and sync
 * through the paired phone (ADR-0001, section 6) come later.
 */
class BookViewModel : ViewModel() {
    private val core: InvestCore = InvestCore.preview()
    private val _state = MutableStateFlow(BookState())
    val state: StateFlow<BookState> = _state.asStateFlow()

    init {
        reload()
    }

    fun record(accountId: String, kind: CashMove, amount: String) =
        act { core.recordCash(accountId, kind, amount, null) }

    fun cancel(opId: String) = act { core.cancelPending(opId) }

    private fun act(call: () -> Unit) {
        viewModelScope.launch {
            val error =
                withContext(Dispatchers.IO) {
                    try {
                        call()
                        null
                    } catch (e: DutivaException) {
                        messageFor(e)
                    }
                }
            reload(error)
        }
    }

    private fun reload(@StringRes error: Int? = null) {
        viewModelScope.launch {
            _state.value =
                withContext(Dispatchers.IO) {
                    val accounts = core.accounts()
                    val portfolio = core.portfolio()
                    val trend = core.valueTrend(30u)
                    val charter = core.charter("")
                    val fired = charter.fired.takeIf { charter.state == "stress" }
                    BookState(
                        totals = core.cashTotals(),
                        accounts = accounts,
                        entries = accounts.associate { it.id to core.entries(it.id) },
                        value = portfolio.total,
                        valueCurrency = portfolio.baseCurrency,
                        sinceLast = trend.sinceLast,
                        tradesWaiting = core.trades("").waiting.size,
                        dropLine = fired?.drawdownPct,
                        dropWords = fired?.words,
                        error = error,
                    )
                }
        }
    }

    override fun onCleared() {
        core.close()
    }
}

@StringRes
fun messageFor(e: DutivaException): Int =
    when (e) {
        is DutivaException.Overdraft -> R.string.err_overdraft
        is DutivaException.AlreadySent -> R.string.err_already_sent
        else -> R.string.err_other
    }
