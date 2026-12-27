package com.example.data

import android.content.Context
import android.content.Intent
import android.net.Uri
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Zero-permission RFC-4180 CSV exporter & plain-text summary sharer
 * for KindBudget expenses and savings goals.
 */
object CsvExportUtils {

    private fun escapeCsv(raw: String?): String {
        val original = raw.orEmpty()
        // A quoted spreadsheet cell can still be interpreted as a formula.
        val first = original.trimStart { it.isWhitespace() || it.isISOControl() || it == '\uFEFF' }.firstOrNull()
        val value = if (first in listOf('=', '+', '-', '@', '＝', '＋', '－', '＠') ||
            original.startsWith('\t') || original.startsWith('\r') || original.startsWith('\n'))
            "'$original" else original
        return if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
            "\"${value.replace("\"", "\"\"")}\""
        } else {
            value
        }
    }

    fun buildExpensesAndSavingsCsv(
        transactions: List<SpendTransaction>,
        savingsGoals: List<SavingsGoal>,
        periodLabel: String,
        taxSetAsideBasisPoints: Long = 2_500L
    ): String {
        val dateFmt = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US)
        val sb = StringBuilder()
        sb.appendLine("KindBudget Export,${escapeCsv(periodLabel)}")
        sb.appendLine()
        sb.appendLine("Section,Date,Title,Bucket,Entry Type,Amount (CAD),Mood,Flagged for Tax Review,Tax Category,Untaxed Income,Note")
        transactions.sortedByDescending { it.occurredAtMillis }.forEach { tx ->
            val dateStr = if (tx.occurredAtMillis > 0L) dateFmt.format(Date(tx.occurredAtMillis)) else ""
            val entryLabel = tx.parsedEntryType().label
            sb.appendLine(
                listOf(
                    "Transaction",
                    escapeCsv(dateStr),
                    escapeCsv(tx.title),
                    escapeCsv(tx.categoryName),
                    escapeCsv(entryLabel),
                    "%.2f".format(Locale.US, tx.amountCents / 100.0),
                    escapeCsv(tx.parsedMoodTag().label),
                    if (tx.isTaxDeductible) "Yes" else "No",
                    escapeCsv(tx.taxCategory),
                    if (tx.isPreTaxIncome) "Yes" else "No",
                    escapeCsv(tx.note)
                ).joinToString(",")
            )
        }

        val deductibleTxs = transactions.filter {
            it.parsedEntryType() == TransactionEntryType.EXPENSE && it.isTaxDeductible
        }
        val preTaxIncomeCents = transactions
            .filter { it.parsedEntryType() == TransactionEntryType.INCOME && it.isPreTaxIncome }
            .fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) }
        if (deductibleTxs.isNotEmpty() || preTaxIncomeCents > 0L) {
            val totalDeductibleCents = deductibleTxs.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) }
            val reserveCents = com.example.finance.BudgetMoney.reserve(preTaxIncomeCents, taxSetAsideBasisPoints)
            sb.appendLine()
            sb.appendLine("Section,Tax Metric,Amount (CAD)")
            sb.appendLine("Tax Summary,Total Expenses Flagged for Tax Review,${"%.2f".format(Locale.US, com.example.finance.BudgetMoney.dollars(totalDeductibleCents))}")
            sb.appendLine("Tax Summary,Total Untaxed Income Logged,${"%.2f".format(Locale.US, com.example.finance.BudgetMoney.dollars(preTaxIncomeCents))}")
            sb.appendLine("Tax Summary,Planning Tax Reserve (${"%.2f".format(Locale.US, taxSetAsideBasisPoints / 100.0).trimEnd('0').trimEnd('.')}%),${"%.2f".format(Locale.US, com.example.finance.BudgetMoney.dollars(reserveCents))}")
            deductibleTxs.groupBy { it.taxCategory?.takeIf { c -> c.isNotBlank() } ?: "Uncategorized" }
                .entries
                .sortedByDescending { it.value.fold(0L) { sum, tx -> Math.addExact(sum, tx.amountCents) } }
                .forEach { (cat, list) ->
                    val categoryCents = list.fold(0L) { total, tx -> Math.addExact(total, tx.amountCents) }
                    sb.appendLine("Tax Review Category,${escapeCsv(cat)},${"%.2f".format(Locale.US, com.example.finance.BudgetMoney.dollars(categoryCents))}")
                }
        }

        if (savingsGoals.isNotEmpty()) {
            sb.appendLine()
            sb.appendLine("Section,Goal Name,Saved Amount (CAD),Target Amount (CAD),Progress Percent")
            savingsGoals.forEach { goal ->
                val pct = (goal.progressFraction() * 100f).toInt()
                sb.appendLine(
                    listOf(
                        "Savings Jar",
                        escapeCsv(goal.name),
                        "%.2f".format(Locale.US, goal.currentAmountCents / 100.0),
                        "%.2f".format(Locale.US, goal.targetAmountCents / 100.0),
                        "$pct%"
                    ).joinToString(",")
                )
            }
        }
        return sb.toString()
    }

    fun suggestedFileName(periodSlug: String): String {
        val clean = periodSlug.lowercase(Locale.US)
            .replace(Regex("[^a-z0-9]+"), "_")
            .trim('_')
            .ifEmpty { "export" }
        return "kindbudget_$clean.csv"
    }

    fun writeCsvToUri(context: Context, uri: Uri, csvContent: String): Boolean {
        return try {
            val output = context.contentResolver.openOutputStream(uri, "wt") ?: return false
            output.use { stream ->
                stream.write(csvContent.toByteArray(Charsets.UTF_8))
                stream.flush()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun shareCsvText(context: Context, title: String, csvContent: String) {
        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/csv"
            putExtra(Intent.EXTRA_SUBJECT, title)
            putExtra(Intent.EXTRA_TEXT, csvContent)
        }
        val chooser = Intent.createChooser(sendIntent, "Share KindBudget CSV")
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(chooser)
    }
}
