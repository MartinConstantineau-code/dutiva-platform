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
fun evaluateAmountExpression(raw: String, locale: Locale = CanadianLocale.current()): Double? {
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
    cleaned.toDoubleOrNull()?.let { plain ->
        return if (plain.isFinite()) roundTwoDecimals(plain) else null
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
            val left = collapsed.removeAt(collapsed.lastIndex).toDoubleOrNull() ?: return null
            val right = tokens.getOrNull(idx + 1)?.toDoubleOrNull() ?: return null
            val res = if (tok == "*") {
                left * right
            } else {
                if (right == 0.0) return null
                left / right
            }
            if (!res.isFinite()) return null
            collapsed.add(res.toString())
            idx += 2
        } else {
            collapsed.add(tok)
            idx += 1
        }
    }

    // Second pass: + and -
    var total = collapsed.firstOrNull()?.toDoubleOrNull() ?: return null
    var i = 1
    while (i < collapsed.size) {
        val op = collapsed[i]
        val rhs = collapsed.getOrNull(i + 1)?.toDoubleOrNull() ?: return null
        total = when (op) {
            "+" -> total + rhs
            "-" -> total - rhs
            else -> return null
        }
        if (!total.isFinite()) return null
        i += 2
    }
    return roundTwoDecimals(total)
}

/** Locale-aware amount field without arithmetic. */
fun parseCanadianAmount(raw: String, locale: Locale = CanadianLocale.current()): Double? {
    if (isMathExpression(raw)) return null
    return evaluateAmountExpression(raw, locale)
}

/**
 * Returns true if the input contains an arithmetic operator (so UI can show "= $X.XX" preview).
 */
fun isMathExpression(raw: String): Boolean {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return false
    return trimmed.drop(1).any { it in "+-*/xX×÷" }
}

private fun roundTwoDecimals(value: Double): Double {
    return BigDecimal.valueOf(value).setScale(2, RoundingMode.HALF_UP).toDouble()
}

fun formatExpressionPreview(value: Double): String {
    return "= " + CanadianLocale.formatCurrency(value)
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
