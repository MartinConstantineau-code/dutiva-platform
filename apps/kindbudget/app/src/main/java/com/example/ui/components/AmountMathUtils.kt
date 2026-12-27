package com.example.ui.components

import java.util.Locale
import java.math.BigDecimal
import java.math.RoundingMode
import com.example.finance.CanadianLocale

/**
 * Evaluates simple everyday math in amount inputs (e.g. "12.50 + 4.25", "45 / 2", "18.99 * 1.13").
 * Supports +, -, *, /, parentheses-free left-to-right with standard * and / precedence.
 * Returns null if the string cannot be parsed into a valid finite number.
 */
fun evaluateAmountExpressionCents(raw: String, locale: Locale = CanadianLocale.current()): Long? {
    // Do not strip arbitrary commas: French 12,50 must never become 1,250 CAD.
    var invalid = false
    val normalized = Regex("[0-9.,]+").replace(raw) { token ->
        val value = token.value
        when {
            ',' !in value -> value
            locale.language == "fr" && value.matches(Regex("[0-9]+,[0-9]+")) -> value.replace(',', '.')
            locale.language != "fr" && value.matches(Regex("[0-9]{1,3}(,[0-9]{3})+(\\.[0-9]+)?")) ->
                value.replace(",", "")
            else -> { invalid = true; value }
        }
    }
    if (invalid) return null
    val cleaned = normalized
        .replace("$", "")
        .replace("x", "*")
        .replace("X", "*")
        .replace("×", "*")
        .replace("÷", "/")
        .replace(" ", "")
        .replace("\u00a0", "")
        .replace("\u202f", "")
        .trim()

    if (cleaned.isEmpty()) return null

    // Fast path for a plain decimal number
    runCatching { BigDecimal(cleaned) }.getOrNull()?.let { plain ->
        return exactPlainInputCents(plain)
    }

    // Only allow digits, decimal point, and +, -, *, /
    if (cleaned.any { it !in "0123456789.+-*/" }) return null

    val tokens = mutableListOf<String>()
    val current = StringBuilder()
    for (i in cleaned.indices) {
        val c = cleaned[i]
        val isUnaryMinus = c == '-' && (i == 0 || cleaned[i - 1] in "+-*/")
        if (c in "0123456789." || isUnaryMinus) {
            current.append(c)
        } else if (c in "+-*/") {
            if (current.isEmpty()) return null
            tokens.add(current.toString())
            current.clear()
            tokens.add(c.toString())
        }
    }
    if (current.isNotEmpty()) {
        tokens.add(current.toString())
    }
    if (tokens.size < 3 || tokens.size % 2 == 0) return null

    // First pass: * and /
    val collapsed = mutableListOf<String>()
    var idx = 0
    while (idx < tokens.size) {
        val tok = tokens[idx]
        if (tok == "*" || tok == "/") {
            val left = runCatching { BigDecimal(collapsed.removeAt(collapsed.lastIndex)) }.getOrNull() ?: return null
            val right = runCatching { BigDecimal(tokens.getOrNull(idx + 1) ?: return null) }.getOrNull() ?: return null
            val res = if (tok == "*") {
                left.multiply(right)
            } else {
                if (right.compareTo(BigDecimal.ZERO) == 0) return null
                left.divide(right, 10, RoundingMode.HALF_UP)
            }
            collapsed.add(res.stripTrailingZeros().toPlainString())
            idx += 2
        } else {
            collapsed.add(tok)
            idx += 1
        }
    }

    // Second pass: + and -
    var total = runCatching { BigDecimal(collapsed.firstOrNull() ?: return null) }.getOrNull() ?: return null
    var i = 1
    while (i < collapsed.size) {
        val op = collapsed[i]
        val rhs = runCatching { BigDecimal(collapsed.getOrNull(i + 1) ?: return null) }.getOrNull() ?: return null
        total = when (op) {
            "+" -> total.add(rhs)
            "-" -> total.subtract(rhs)
            else -> return null
        }
        i += 2
    }
    return roundedExpressionCents(total)
}

/** Locale-aware amount field without arithmetic. */
fun parseCanadianAmountCents(raw: String, locale: Locale = CanadianLocale.current()): Long? {
    if (isMathExpression(raw)) return null
    return evaluateAmountExpressionCents(raw, locale)
}

/**
 * Returns true if the input contains an arithmetic operator (so UI can show "= $X.XX" preview).
 */
fun isMathExpression(raw: String): Boolean {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return false
    return trimmed.drop(1).any { it in "+-*/xX×÷" }
}

private fun exactPlainInputCents(value: BigDecimal): Long? = runCatching {
    value.movePointRight(2).setScale(0, RoundingMode.UNNECESSARY).longValueExact()
}.getOrNull()

private fun roundedExpressionCents(value: BigDecimal): Long? = runCatching {
    value.setScale(2, RoundingMode.HALF_UP).movePointRight(2).longValueExact()
}.getOrNull()


/** Scales exact cents by an exact rational UI helper ratio, rounding only the final half-cent half-up. */
internal fun scaledAmountCents(amountCents: Long, numerator: Long, denominator: Long): Long? = runCatching {
    require(denominator > 0L)
    BigDecimal.valueOf(amountCents)
        .multiply(BigDecimal.valueOf(numerator))
        .divide(BigDecimal.valueOf(denominator), 0, RoundingMode.HALF_UP)
        .longValueExact()
}.getOrNull()

/** Suggest at most half of exact unspent room for rollover, preferring a $10 minimum without exceeding available room. */
internal fun suggestedRolloverCents(unspentRoomCents: Long): Long {
    if (unspentRoomCents <= 0L) return 0L
    return (unspentRoomCents / 2L).coerceAtLeast(1_000L).coerceAtMost(unspentRoomCents)
}

/** Decimal input representation of exact cents; parsing converts back once at the input boundary. */
fun amountInputString(amountCents: Long): String = BigDecimal.valueOf(amountCents, 2).toPlainString()

fun formatExpressionPreview(valueCents: Long): String {
    return "= " + CanadianLocale.formatCurrency(valueCents)
}

/** Converts local noon/midnight on a calendar date into the UTC-midnight timestamp DatePicker expects. */
fun localDateMillisToUtcPickerMillis(localMillis: Long): Long {
    val localCal = java.util.Calendar.getInstance().apply { timeInMillis = localMillis }
    val utcCal = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply {
        set(java.util.Calendar.YEAR, localCal.get(java.util.Calendar.YEAR))
        set(java.util.Calendar.MONTH, localCal.get(java.util.Calendar.MONTH))
        set(java.util.Calendar.DAY_OF_MONTH, localCal.get(java.util.Calendar.DAY_OF_MONTH))
        set(java.util.Calendar.HOUR_OF_DAY, 0)
        set(java.util.Calendar.MINUTE, 0)
        set(java.util.Calendar.SECOND, 0)
        set(java.util.Calendar.MILLISECOND, 0)
    }
    return utcCal.timeInMillis
}

/**
 * Converts a Material 3 DatePicker UTC midnight timestamp into local 12:00 PM on that same
 * calendar date so entries never drift to the previous day in negative UTC offsets.
 */
fun utcPickerMillisToLocalNoon(utcMillis: Long): Long {
    val utcCal = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply {
        timeInMillis = utcMillis
    }
    val localCal = java.util.Calendar.getInstance().apply {
        set(java.util.Calendar.YEAR, utcCal.get(java.util.Calendar.YEAR))
        set(java.util.Calendar.MONTH, utcCal.get(java.util.Calendar.MONTH))
        set(java.util.Calendar.DAY_OF_MONTH, utcCal.get(java.util.Calendar.DAY_OF_MONTH))
        set(java.util.Calendar.HOUR_OF_DAY, 12)
        set(java.util.Calendar.MINUTE, 0)
        set(java.util.Calendar.SECOND, 0)
        set(java.util.Calendar.MILLISECOND, 0)
    }
    return localCal.timeInMillis
}
