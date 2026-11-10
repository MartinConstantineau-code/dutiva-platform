package ca.dutiva.invest.wear

/**
 * Formats an exact decimal string from the core as text, the same way the
 * Flutter app does: `$1,234.50` / `1 234,50 $` (narrow no-break space),
 * other currencies with their code. Never parsed into a floating point.
 */
fun formatMoney(amount: String, currency: String, french: Boolean): String {
    val negative = amount.startsWith("-")
    val digits = if (negative) amount.substring(1) else amount
    val parts = digits.split('.')
    val whole = parts[0].ifEmpty { "0" }
    val frac = (parts.getOrNull(1) ?: "").padEnd(2, '0').take(2)

    val sep = if (french) " " else ","
    val grouped = buildString {
        whole.forEachIndexed { i, c ->
            if (i > 0 && (whole.length - i) % 3 == 0) append(sep)
            append(c)
        }
    }
    val number = grouped + (if (french) "," else ".") + frac
    val sign = if (negative) "−" else ""
    return when {
        currency == "CAD" && french -> "$sign$number \$"
        currency == "CAD" -> "$sign\$$number"
        else -> "$sign$number $currency"
    }
}
