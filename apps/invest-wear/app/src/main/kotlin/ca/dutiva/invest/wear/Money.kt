package ca.dutiva.invest.wear

/** No-break space: French groups thousands with it, and it keeps a currency marker with its amount. */
private const val NBSP = " "

/**
 * Formats an exact decimal string from the core as text, exactly as the
 * Flutter app does (packages/dutiva_l10n): a currency is never a bare `$`.
 * `CA$1,234.50` / `1 234,50 $ CA`, `US$…` / `… $ US`, others with their code.
 * Never parsed into a floating point.
 */
/** A percent the core already rounded (`2.3`): `2.3%` / `2,3 %`, as the Flutter app. */
fun formatPct(pct: String, french: Boolean): String =
    if (french) "${pct.replace('.', ',')}\u202F%" else "$pct%"

fun formatMoney(amount: String, currency: String, french: Boolean): String {
    val negative = amount.startsWith("-")
    val digits = if (negative) amount.substring(1) else amount
    val parts = digits.split('.')
    val whole = parts[0].ifEmpty { "0" }
    val frac = (parts.getOrNull(1) ?: "").padEnd(2, '0').take(2)

    val sep = if (french) NBSP else ","
    val grouped = buildString {
        whole.forEachIndexed { i, c ->
            if (i > 0 && (whole.length - i) % 3 == 0) append(sep)
            append(c)
        }
    }
    val number = grouped + (if (french) "," else ".") + frac
    val sign = if (negative) "−" else ""
    return if (french) {
        val marker = when (currency) {
            "CAD" -> "\$${NBSP}CA"
            "USD" -> "\$${NBSP}US"
            else -> currency
        }
        "$sign$number$NBSP$marker"
    } else {
        val marker = when (currency) {
            "CAD" -> "CA\$"
            "USD" -> "US\$"
            else -> "$currency$NBSP"
        }
        "$sign$marker$number"
    }
}
