package com.example.data

import java.util.Locale

data class ParsedInteracEntry(
    val title: String,
    val amountCents: Long,
    val entryType: TransactionEntryType,
    val suggestedCategory: String,
    val suggestedAccountType: CashAccountType,
    val moodTag: MoodTag,
    val sourceLabel: String,
    val confidence: Float
)

/**
 * Pure, deterministic, zero-permission parser for Canadian Interac e-Transfer and bank alert text
 * shared via Android's Share Sheet or pasted from clipboard.
 */
object InteracTextParser {

    private val AMOUNT_REGEX = Regex(
        """(?i)(?:CA\$|CAD\s*\$?|C\$|\$)\s*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)"""
    )

    private val BARE_AMOUNT_AFTER_VERB = Regex(
        """(?i)(?:sent|received|deposited|spent|purchase(?:d)?\s+of|charge(?:d)?\s+of|refund(?:ed)?\s+of|paid)\s+(?:CA\$|CAD\s*\$?|\$)?\s*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{2})?)"""
    )

    private val MERCHANT_AT_REGEX = Regex(
        """(?i)\b(?:at|from|to)\s+([A-Za-z0-9&'.,\- ]{2,44}?)(?:\s+(?:on|via|using|with|for|was|has|ending|card|account|interac|e-?transfer)\b|[.!?\n]|$)"""
    )

    private val BANK_PREFIX_REGEX = Regex(
        """(?i)\b(TD|RBC|BMO|CIBC|Scotiabank|Scotia|Tangerine|Simplii|Wealthsimple|Desjardins|EQ Bank|Interac)\b"""
    )

    fun parse(rawText: String, availableBuckets: List<String> = emptyList()): ParsedInteracEntry? {
        val text = rawText.replace('\u00A0', ' ').trim()
        if (text.length < 6) return null

        val lower = text.lowercase(Locale.ROOT)
        val amountMatch = AMOUNT_REGEX.find(text) ?: BARE_AMOUNT_AFTER_VERB.find(text) ?: return null
        val amountCents = runCatching {
            com.example.finance.BudgetMoney.exactSignedCents(java.math.BigDecimal(amountMatch.groupValues[1].replace(",", "")))
        }.getOrNull()
        if (amountCents == null || amountCents !in 1..100_000_000L) return null

        val isInterac = "interac" in lower || "e-transfer" in lower || "etransfer" in lower
        val isRefund = "refund" in lower || "credited back" in lower || "return from" in lower || "cashback" in lower
        val isIncome = !isRefund && (
            "you received" in lower ||
                "received $" in lower ||
                "received ca" in lower ||
                "has sent you" in lower ||
                "sent you $" in lower ||
                "sent you ca" in lower ||
                "direct deposit" in lower ||
                "payroll" in lower ||
                "deposited into" in lower ||
                "deposit of" in lower ||
                "automatically deposited" in lower
            )

        val entryType = when {
            isRefund -> TransactionEntryType.REFUND
            isIncome -> TransactionEntryType.INCOME
            else -> TransactionEntryType.EXPENSE
        }

        val bankLabel = BANK_PREFIX_REGEX.find(text)?.groupValues?.getOrNull(1)
        val sourceLabel = when {
            isInterac -> "Interac e-Transfer"
            bankLabel != null -> "$bankLabel Alert"
            else -> "Quick Text"
        }

        val isCreditCard = !isInterac && (
            "credit card" in lower ||
                "visa" in lower ||
                "mastercard" in lower ||
                "amex" in lower ||
                "card ending" in lower ||
                "ending in" in lower
            )
        val suggestedAccountType = when {
            isCreditCard -> CashAccountType.CREDIT_CARD
            else -> CashAccountType.CHEQUING
        }

        val title = extractCleanTitle(text, lower, entryType, isInterac)
        val suggestedCategory = guessCategory(title, lower, entryType, availableBuckets)
        val moodTag = when {
            entryType == TransactionEntryType.INCOME -> MoodTag.PLANNED
            entryType == TransactionEntryType.REFUND -> MoodTag.PLANNED
            "grocery" in suggestedCategory.lowercase(Locale.ROOT) ||
                "bill" in suggestedCategory.lowercase(Locale.ROOT) ||
                "rent" in lower || "hydro" in lower || "rogers" in lower || "bell" in lower -> MoodTag.ESSENTIAL
            "coffee" in lower || "tim hortons" in lower || "starbucks" in lower || "uber eats" in lower -> MoodTag.TREAT
            else -> MoodTag.PLANNED
        }

        val confidence = when {
            isInterac || bankLabel != null -> 0.94f
            "purchase" in lower || "spent" in lower || "deposited" in lower || "refund" in lower -> 0.85f
            else -> 0.72f
        }

        return ParsedInteracEntry(
            title = title,
            amountCents = amountCents,
            entryType = entryType,
            suggestedCategory = suggestedCategory,
            suggestedAccountType = suggestedAccountType,
            moodTag = moodTag,
            sourceLabel = sourceLabel,
            confidence = confidence
        )
    }

    /**
     * Quick check used when receiving an Android Share intent so we can offer 1-tap instant logging
     * for Interac / bank text notifications without slowing down general Smart Drop text.
     */
    fun looksLikeBankOrInteracAlert(rawText: String): Boolean {
        val lower = rawText.lowercase(Locale.ROOT)
        val hasFinancialCue = "interac" in lower ||
            "e-transfer" in lower ||
            "etransfer" in lower ||
            "direct deposit" in lower ||
            "card ending" in lower ||
            "td alert" in lower ||
            "rbc" in lower ||
            "scotiabank" in lower ||
            "bmo" in lower ||
            "cibc" in lower ||
            "wealthsimple" in lower ||
            "tangerine" in lower ||
            "simplii" in lower ||
            "you sent $" in lower ||
            "you received $" in lower
        return hasFinancialCue && parse(rawText) != null
    }

    private fun extractCleanTitle(
        text: String,
        lower: String,
        entryType: TransactionEntryType,
        isInterac: Boolean
    ): String {
        // Pattern: "Alex Smith sent you $45.00"
        val senderPattern = Regex("""(?i)^(?:interac\s+e-?transfer[:\s\-]*)?([A-Za-z][A-Za-z .'-]{1,36}?)\s+(?:has\s+)?sent\s+you\b""")
        senderPattern.find(text)?.groupValues?.getOrNull(1)?.trim()?.let { sender ->
            if (sender.length in 2..36 && !sender.equals("you", ignoreCase = true)) {
                return "Interac from ${toNiceTitle(sender)}".take(60)
            }
        }

        val match = MERCHANT_AT_REGEX.find(text)?.groupValues?.getOrNull(1)?.trim()
        if (!match.isNullOrBlank()) {
            val cleaned = toNiceTitle(match.trimEnd('.', ',', '-', ' '))
            if (cleaned.length >= 2) {
                return when {
                    isInterac && entryType == TransactionEntryType.EXPENSE && !cleaned.startsWith("Interac", ignoreCase = true) ->
                        "Interac to $cleaned".take(60)
                    isInterac && entryType == TransactionEntryType.INCOME && !cleaned.startsWith("Interac", ignoreCase = true) ->
                        "Interac from $cleaned".take(60)
                    else -> cleaned.take(60)
                }
            }
        }

        return when {
            isInterac && entryType == TransactionEntryType.INCOME -> "Interac e-Transfer Received"
            isInterac -> "Interac e-Transfer Sent"
            entryType == TransactionEntryType.INCOME -> "Direct Deposit"
            entryType == TransactionEntryType.REFUND -> "Card Refund"
            "purchase" in lower -> "Card Purchase"
            else -> "Quick Text Entry"
        }
    }

    private fun toNiceTitle(raw: String): String {
        val compact = raw.replace(Regex("\\s+"), " ").trim()
        val isAllCaps = compact.length >= 3 && compact == compact.uppercase(Locale.ROOT)
        return if (isAllCaps) {
            compact.lowercase(Locale.ROOT)
                .split(" ")
                .joinToString(" ") { word ->
                    word.replaceFirstChar { ch ->
                        if (ch.isLowerCase()) ch.titlecase(Locale.ROOT) else ch.toString()
                    }
                }
        } else {
            compact.replaceFirstChar { ch ->
                if (ch.isLowerCase()) ch.titlecase(Locale.ROOT) else ch.toString()
            }
        }
    }

    private fun guessCategory(
        title: String,
        lower: String,
        entryType: TransactionEntryType,
        availableBuckets: List<String>
    ): String {
        if (entryType == TransactionEntryType.INCOME) return "Income"
        val combined = "$title $lower".lowercase(Locale.ROOT)
        val keywordPairs = listOf(
            listOf("tim hortons", "starbucks", "coffee", "second cup", "uber eats", "doordash", "skip the dishes", "restaurant", "pizza", "cafe", "bistro") to listOf("dining", "coffee", "restaurant", "eat", "food"),
            listOf("loblaws", "no frills", "metro", "sobeys", "freshco", "walmart", "costco", "safeway", "superstore", "food basics", "grocery") to listOf("grocer", "food", "essential"),
            listOf("rogers", "bell", "telus", "fido", "koodo", "hydro", "enbridge", "rent", "internet", "utility", "insurance") to listOf("bill", "utilit", "hous", "rent", "essential"),
            listOf("shell", "esso", "petro", "gas", "uber", "lyft", "ttc", "translink", "stm", "presto", "parking") to listOf("transit", "transport", "gas", "commut", "car"),
            listOf("shoppers", "rexall", "pharmacy", "dental", "clinic", "health") to listOf("health", "medical", "care"),
            listOf("netflix", "spotify", "steam", "cinema", "amazon", "indigo", "apple") to listOf("fun", "dopamine", "treat", "shop", "entertain")
        )
        for ((signals, bucketHints) in keywordPairs) {
            if (signals.any { it in combined }) {
                val match = availableBuckets.firstOrNull { bucket ->
                    val b = bucket.lowercase(Locale.ROOT)
                    bucketHints.any { hint -> hint in b }
                }
                if (match != null) return match
            }
        }
        return availableBuckets.firstOrNull() ?: "General"
    }
}
