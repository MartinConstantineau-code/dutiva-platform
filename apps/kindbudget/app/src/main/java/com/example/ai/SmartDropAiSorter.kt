package com.example.ai

import android.util.Log
import com.example.data.MoodTag
import com.example.finance.CanadianFinancialContext
import com.example.data.TransactionEntryType
import com.example.ui.KindBudgetUiState
import com.google.firebase.Firebase
import com.google.firebase.ai.GenerativeModel
import com.google.firebase.ai.ai
import com.google.firebase.ai.type.Content
import com.google.firebase.ai.type.QuotaExceededException
import com.google.firebase.ai.type.RequestTimeoutException
import com.google.firebase.ai.type.Schema
import com.google.firebase.ai.type.ServerException
import com.google.firebase.ai.type.ThinkingLevel
import com.google.firebase.ai.type.content
import com.google.firebase.ai.type.generationConfig
import com.google.firebase.ai.type.thinkingConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import kotlin.math.abs

/**
 * Multimodal universal financial sorter for KindBudget Smart Drop.
 * Takes extracted text + keyframes/screenshots/PDF page bitmaps and automatically
 * sorts every discovered financial item across Expenses, ADHD Tax Radar (Bills/Trials),
 * Savings Jars, Debt Map, Monthly Income, and suggested Budget Buckets.
 */
class SmartDropAiSorter {

    private val systemInstruction: Content = content {
        text(
            "You are KindBudget's calm, neurodivergent-affirming automatic financial organizer. " +
                "Extract and sort EVERY distinct financial item from screenshots, screen recordings, " +
                "PDF statements, spreadsheets, receipts, or pasted alerts into the right areas of KindBudget " +
                "with zero manual input needed. Never invent amounts not present in the input. " +
                "Deduplicate items that appear across multiple scrolling video frames or overlapping screenshots." + "\n" + CanadianFinancialContext.importGuidance
        )
    }

    private val smartDropSchema = Schema.obj(
        properties = mapOf(
            "warmSummary" to Schema.string(
                description = "Warm, concise 1-sentence shame-free summary of what was found and sorted (max 140 chars)"
            ),
            "expenses" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "title" to Schema.string(description = "Clean, concise Title Case merchant or item name (e.g. 'Loblaws', 'Iced Matcha'), max 60 chars"),
                        "amount" to Schema.double(description = "Positive dollar amount spent"),
                        "categoryName" to Schema.string(description = "Best matching bucket name from the user's existing buckets, or a clean suggested bucket name"),
                        "moodTag" to Schema.enumeration(
                            values = listOf("PLANNED", "ESSENTIAL", "TREAT", "IMPULSE"),
                            description = "PLANNED unless the source explicitly supplies the person's own mood tag; never infer impulse or emotional state from merchant or amount"
                        ),
                        "occurredDateIso" to Schema.string(
                            description = "Date in YYYY-MM-DD format if visible in the source, otherwise null",
                            nullable = true
                        ),
                        "note" to Schema.string(
                            description = "Optional short helpful context (e.g. 'From bank statement' or item details)",
                            nullable = true
                        ),
                        "entryType" to Schema.enumeration(
                            values = listOf("EXPENSE", "REFUND", "INCOME"),
                            description = "EXPENSE for purchases, REFUND for returns/credits/cashback, INCOME for side-gig/freelance/bonus payouts"
                        ),
                        "isPreTaxIncome" to Schema.boolean(
                            description = "True only if entryType is INCOME and it looks like explicitly untaxed Canadian self-employment or business income",
                            nullable = true
                        ),
                        "isTaxDeductible" to Schema.boolean(
                            description = "True only if the source explicitly flags the expense for user tax review; not confirmation of eligibility",
                            nullable = true
                        ),
                        "taxCategory" to Schema.string(
                            description = "Short tax category if isTaxDeductible is true (e.g. 'Software & Tools', 'Home Office', 'Medical & Health', 'Supplies & Gear', 'Travel & Mileage', 'Charity & Giving'), else null",
                            nullable = true
                        )
                    ),
                    optionalProperties = listOf("occurredDateIso", "note", "entryType", "isPreTaxIncome", "isTaxDeductible", "taxCategory")
                ),
                description = "Individual purchases, refunds/credits, freelance payouts, or receipt totals"
            ),
            "bills" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "name" to Schema.string(description = "Recurring subscription, utility, rent, or free trial name, max 50 chars"),
                        "amount" to Schema.double(description = "Monthly recurring cost in dollars (0 allowed for free trials)"),
                        "dueDayOfMonth" to Schema.integer(description = "Day of month 1..31 when due or renewed"),
                        "isFreeTrial" to Schema.boolean(description = "True if this is a free trial that will auto-renew"),
                        "trialDaysFromNow" to Schema.integer(
                            description = "Days until free trial ends if mentioned, otherwise null",
                            nullable = true
                        )
                    ),
                    optionalProperties = listOf("trialDaysFromNow")
                ),
                description = "Recurring bills, subscriptions, memberships, or free trials for ADHD Tax Radar"
            ),
            "savings" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "jarName" to Schema.string(description = "Matching existing savings jar name or clean new jar name (e.g. 'Emergency Fund', 'High-Yield Savings')"),
                        "amount" to Schema.double(description = "Explicit positive new deposit only; never a balance"),
                        "targetAmount" to Schema.double(
                            description = "User-stated savings target only; null if missing",
                            nullable = true
                        ),
                        "isNewJar" to Schema.boolean(description = "False if matching an existing savings jar; true if a new jar should be created"),
                        "note" to Schema.string(description = "Short context", nullable = true)
                    ),
                    optionalProperties = listOf("targetAmount", "note")
                ),
                description = "Explicit deposits into tracked savings goals; not account balances or unrepresentable registered-account transfers"
            ),
            "debts" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "name" to Schema.string(description = "Credit card, loan, or BNPL name (e.g. 'Canadian credit card', 'Student Loan')"),
                        "amount" to Schema.double(description = "Current total balance (if new debt) OR payment amount (if isPaymentOnExisting is true)"),
                        "aprPercent" to Schema.double(description = "APR percentage if visible (e.g. 21.99), otherwise 0"),
                        "minimumPayment" to Schema.double(description = "Minimum monthly payment if visible, otherwise 0"),
                        "dueDayOfMonth" to Schema.integer(description = "Payment due day 1..31 if visible, otherwise 15"),
                        "isPaymentOnExisting" to Schema.boolean(description = "True if this is a payment toward an existing debt in the user's Debt Map; false if it's a debt balance to add")
                    )
                ),
                description = "Credit card balances, loan balances, or debt payments"
            ),
            "suggestedBuckets" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "name" to Schema.string(description = "Clean flexible bucket name, max 32 chars"),
                        "iconKey" to Schema.enumeration(
                            values = listOf("groceries", "home", "sparkles", "heart", "umbrella", "dining", "car", "wallet"),
                            description = "Best icon key for this bucket"
                        ),
                        "monthlyLimit" to Schema.double(description = "Sensible positive monthly target in dollars")
                    )
                ),
                description = "Optional new flexible budget buckets ONLY if the user has no buckets yet or a major recurring category isn't covered"
            ),
            "incomeUpdate" to Schema.obj(
                properties = mapOf(
                    "sourceLabel" to Schema.string(description = "Paycheck or income source label (e.g. 'Direct Deposit Payroll')"),
                    "monthlyAmount" to Schema.double(description = "Estimated monthly take-home income amount in dollars")
                ),
                description = "Detected paycheck or monthly income baseline if a clear payroll/salary deposit appears",
                nullable = true
            )
        ),
        optionalProperties = listOf("incomeUpdate")
    )

    private fun createModel(modelName: String, level: ThinkingLevel): GenerativeModel =
        Firebase.ai.generativeModel(
            modelName = modelName,
            generationConfig = generationConfig {
                responseMimeType = "application/json"
                responseSchema = smartDropSchema
                maxOutputTokens = 8192
                thinkingConfig = thinkingConfig {
                    thinkingLevel = level
                }
            },
            systemInstruction = systemInstruction
        )

    private val primaryModel by lazy {
        createModel("gemini-4-hydrogen", ThinkingLevel.LOW)
    }

    private val fallbackModel by lazy {
        createModel("gemini-3.5-flash-lite", ThinkingLevel.MINIMAL)
    }

    private fun jsonMoneyCents(obj: JSONObject, key: String, minCents: Long, maxCents: Long): Long? = runCatching {
        com.example.finance.BudgetMoney.exactSignedCents(java.math.BigDecimal(obj.opt(key)?.toString().orEmpty()))
    }.getOrNull()?.takeIf { it in minCents..maxCents }

    private fun jsonBasisPoints(obj: JSONObject, key: String): Long = runCatching {
        com.example.finance.BudgetMoney.exactBasisPoints(java.math.BigDecimal(obj.opt(key)?.toString() ?: "0"))
    }.getOrDefault(0L).coerceIn(0L, 10_000L)

    suspend fun analyzeUniversalDrop(
        payload: UniversalDropPayload,
        state: KindBudgetUiState.Ready
    ): SmartDropPlan {
        require(payload.detectedCanadianDocuments().isEmpty()) { "Sensitive Canadian document: use the local document check instead." }
        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Calendar.getInstance().time)
        val bucketsContext = if (state.budgets.isEmpty()) {
            "None created yet (suggest up to 4 calm flexible buckets if helpful)"
        } else {
            state.budgets.joinToString(", ") { "${it.name} ($${"%.0f".format(it.monthlyLimitCents / 100.0)}/mo)" }
        }
        val jarsContext = if (state.savingsGoals.isEmpty()) {
            "None yet"
        } else {
            state.savingsGoals.joinToString(", ") { "${it.name} ($${"%.0f".format(it.currentAmountCents / 100.0)}/$${"%.0f".format(it.targetAmountCents / 100.0)})" }
        }
        val debtsContext = if (state.debts.isEmpty()) {
            "None yet"
        } else {
            state.debts.joinToString(", ") { "${it.name} ($${"%.0f".format(it.currentBalanceCents / 100.0)} bal)" }
        }
        val billsContext = if (state.reminders.isEmpty()) {
            "None yet"
        } else {
            state.reminders.joinToString(", ") { "${it.name} ($${"%.2f".format(it.amountCents / 100.0)}, day ${it.dueDayOfMonth})" }
        }

        val promptText = """
            Today's date is $todayIso.
            Analyze ALL attached screenshots, screen-recording frames, PDF pages, CSV rows, and extracted text below, and automatically sort EVERY financial item into KindBudget's sections.

            User's existing KindBudget setup:
            - Existing Budget Buckets: [$bucketsContext]
            - Existing Savings Jars: [$jarsContext]
            - Existing Debts: [$debtsContext]
            - Existing Radar Bills/Trials: [$billsContext]
            - Current Monthly Income Baseline: $${"%.2f".format(state.profile.incomeBaselineMonthlyCents / 100.0)}
            - Fallback Monthly Plan/Budget: $${"%.2f".format(state.profile.monthlyIncomeCents / 100.0)}
            - Tax-Aware Mode: ${if (state.profile.taxAwareEnabled) "ON (withholding target ${"%.0f".format(state.profile.taxSetAsideBasisPoints / 100.0)}%)" else "OFF"}

            Sorting & Quality Rules:
            1. DEDUPLICATE across scrolling video frames or multiple screenshots! If the same transaction/date/amount appears in Frame 1 and Frame 2, emit it ONLY ONCE.
            2. Clean merchant titles into natural Title Case (e.g., "AMZN Mktp US*2K9" -> "Amazon", "SQ *BLUE BOTTLE" -> "Blue Bottle Coffee", "LOBLAWS #124" -> "Loblaws").
            3. EXPENSES, REFUNDS & ONE-OFF INCOME:
               - Match each item to the BEST existing Budget Bucket name from the user's list above whenever possible.
               - Set entryType="REFUND" for store returns, chargebacks, or credit refunds; set entryType="INCOME" for one-off freelance/client/bonus payouts (set isPreTaxIncome=true if it appears to be explicitly untaxed Canadian self-employment income); otherwise use entryType="EXPENSE".
               - Set isTaxDeductible=true only when the source explicitly marks the transaction for tax review; this is not a determination of deductibility.
               - Preserve exact transaction dates as YYYY-MM-DD in occurredDateIso (infer current year if only month/day like "Dec 14" is shown).
               - Ignore pending balance totals, account summary headers, or running balances — only extract actual transactions.
               - Limit to at most 40 cleanest transactions if a huge CSV is uploaded (prioritize the most recent).
            4. BILLS & SUBSCRIPTIONS (ADHD Tax Radar):
               - Any recurring subscription, utility bill, rent, phone/internet bill, streaming service, insurance, or free trial belongs in "bills" with its dueDayOfMonth (1..31).
               - If a recurring bill charge ALREADY appeared as a paid transaction in the statement, you may include the past charge in "expenses" AND add the recurring bill in "bills" (if not already in Existing Radar Bills).
            5. SAVINGS:
               - Only explicit savings deposits or goal contributions go in "savings"; do not import existing balances as new deposits. Match an existing jar name when close (isNewJar=false), otherwise set isNewJar=true and include targetAmount only if explicitly provided.
            6. DEBTS:
               - Credit card statements showing total balance/APR/minimum payment go in "debts" with isPaymentOnExisting=false.
               - Payments toward an existing debt in the user's Debt Map go in "debts" with isPaymentOnExisting=true.
            7. INCOME:
               - Only set "incomeUpdate" if a clear paycheck, direct deposit salary, or monthly income total is shown (if clearly biweekly pay, multiply by 26/12 for monthlyAmount and mention biweekly in sourceLabel). Otherwise omit/null.
            8. SUGGESTED BUCKETS:
               - Only suggest new buckets if the user has 0 buckets OR if multiple expenses clearly need a new bucket not in their list (max 4).
            9. Return valid JSON matching the schema with a warm, calm, encouraging "warmSummary".

            Extracted text from dropped files:
            ${payload.combinedText.ifBlank { "(No OCR text — inspect the attached visual frames carefully.)" }}
        """.trimIndent()

        val promptContent = content {
            payload.visualBitmaps.take(6).forEach { bmp ->
                image(bmp)
            }
            text(promptText)
        }

        val jsonString = runWithFallback { model ->
            val buffer = StringBuilder()
            model.generateContentStream(promptContent).collect { chunk ->
                buffer.append(chunk.text.orEmpty())
            }
            buffer.toString()
        }

        if (jsonString.isBlank()) {
            throw IllegalStateException("Couldn't find clear financial items in that drop. Try a sharper screenshot, PDF, or CSV.")
        }

        return parsePlan(jsonString, payload.summaryLabel, state)
    }

    internal fun parsePlan(
        jsonString: String,
        sourceSummary: String,
        state: KindBudgetUiState.Ready
    ): SmartDropPlan {
        val root = JSONObject(jsonString)
        val warmSummary = root.optString("warmSummary", "").trim()
            .ifBlank { "Sorted your drop cleanly across KindBudget — ready for 1-tap save." }

        val expenses = mutableListOf<SmartDropExpenseDraft>()
        val seenExpenseKeys = mutableSetOf<String>()
        val expensesArr = root.optJSONArray("expenses")
        if (expensesArr != null) {
            for (i in 0 until expensesArr.length()) {
                val obj = expensesArr.optJSONObject(i) ?: continue
                val title = obj.optString("title", "").trim().take(80)
                val amountCents = jsonMoneyCents(obj, "amount", 1L, 100_000_000L) ?: continue
                if (title.isEmpty()) continue

                val rawCategory = obj.optString("categoryName", "General").trim().ifEmpty { "General" }.take(40)
                val matchedBucket = state.budgets.firstOrNull {
                    it.name.equals(rawCategory, ignoreCase = true)
                }?.name ?: rawCategory
                val mood = MoodTag.PLANNED // A merchant or amount is not the client's emotional state.
                val iso = if (obj.isNull("occurredDateIso")) null else obj.optString("occurredDateIso", "").trim().takeIf { it.isNotEmpty() }
                val millis = parseIsoDateToMillis(iso)
                if (iso != null && runCatching { java.time.LocalDate.parse(iso) }.getOrNull()
                    ?.let { date -> date.year in 2000..2100 && date <= java.time.LocalDate.now() } != true) continue
                val note = if (obj.isNull("note")) null else obj.optString("note", "").trim().take(180).takeIf { it.isNotEmpty() }
                val entryType = TransactionEntryType.entries.firstOrNull { it.name == obj.optString("entryType", TransactionEntryType.EXPENSE.name) }
                    ?.takeIf { it != TransactionEntryType.TRANSFER } ?: continue
                val isPreTax = entryType == TransactionEntryType.INCOME && obj.optBoolean("isPreTaxIncome", false)
                val isDeductible = entryType == TransactionEntryType.EXPENSE && obj.optBoolean("isTaxDeductible", false)
                val taxCategory = if (!isDeductible || obj.isNull("taxCategory")) {
                    null
                } else {
                    obj.optString("taxCategory", "").trim().take(40).takeIf { it.isNotEmpty() }
                }

                val dedupeKey = "${title.lowercase()}|$amountCents|${iso.orEmpty()}|${entryType.name}"
                if (!seenExpenseKeys.add(dedupeKey)) continue

                val isExistingDuplicate = state.transactions.any { existing ->
                    val sameAmt = existing.amountCents == amountCents
                    val similarTitle = existing.title.equals(title, ignoreCase = true) ||
                        existing.title.lowercase().contains(title.lowercase().take(10)) ||
                        title.lowercase().contains(existing.title.lowercase().take(10))
                    val closeInTime = abs(existing.occurredAtMillis - millis) <= 2L * 86_400_000L
                    sameAmt && similarTitle && closeInTime && existing.parsedEntryType() == entryType
                }

                expenses.add(
                    SmartDropExpenseDraft(
                        title = title,
                        amountCents = amountCents,
                        categoryName = matchedBucket,
                        moodTag = mood,
                        occurredDateIso = iso,
                        occurredAtMillis = millis,
                        note = note,
                        entryType = entryType,
                        isPreTaxIncome = isPreTax,
                        isTaxDeductible = isDeductible,
                        taxCategory = taxCategory,
                        isLikelyDuplicate = isExistingDuplicate,
                        selected = !isExistingDuplicate && (iso != null || sourceSummary.contains("Pasted Note", true))
                    )
                )
            }
        }

        val bills = mutableListOf<SmartDropBillDraft>()
        val seenBills = mutableSetOf<String>()
        val billsArr = root.optJSONArray("bills")
        if (billsArr != null) {
            for (i in 0 until billsArr.length()) {
                val obj = billsArr.optJSONObject(i) ?: continue
                val name = obj.optString("name", "").trim().take(60)
                val amountCents = jsonMoneyCents(obj, "amount", 0L, 100_000_000L) ?: continue
                if (name.isEmpty()) continue
                if (!seenBills.add(name.lowercase())) continue

                val dueDay = obj.optLong("dueDayOfMonth", 1L).coerceIn(1L, 31L)
                val isFreeTrial = obj.optBoolean("isFreeTrial", false)
                val trialDays = if (obj.isNull("trialDaysFromNow")) null else obj.optInt("trialDaysFromNow", -1).takeIf { it in 1..365 }
                val isExistingDuplicate = state.reminders.any { rem ->
                    rem.name.equals(name, ignoreCase = true) && rem.amountCents == amountCents
                }
                bills.add(
                    SmartDropBillDraft(
                        name = name,
                        amountCents = amountCents,
                        dueDayOfMonth = dueDay,
                        isFreeTrial = isFreeTrial,
                        trialDaysFromNow = trialDays,
                        isLikelyDuplicate = isExistingDuplicate,
                        selected = !isExistingDuplicate
                    )
                )
            }
        }

        val savings = mutableListOf<SmartDropSavingsDraft>()
        val savingsArr = root.optJSONArray("savings")
        if (savingsArr != null) {
            for (i in 0 until savingsArr.length()) {
                val obj = savingsArr.optJSONObject(i) ?: continue
                val jarName = obj.optString("jarName", "").trim().take(60)
                val amountCents = jsonMoneyCents(obj, "amount", 1L, 1_000_000_000L) ?: continue
                if (jarName.isEmpty()) continue

                val matchedGoal = state.savingsGoals.filter { it.name.equals(jarName, ignoreCase = true) }.singleOrNull()
                val rawTargetCents = if (obj.isNull("targetAmount")) null else jsonMoneyCents(obj, "targetAmount", 1L, 1_000_000_000L)
                val note = if (obj.isNull("note")) null else obj.optString("note", "").trim().take(120).takeIf { it.isNotEmpty() }

                savings.add(
                    SmartDropSavingsDraft(
                        jarName = matchedGoal?.name ?: jarName,
                        amountCents = amountCents,
                        targetAmountCents = rawTargetCents,
                        isNewJar = matchedGoal == null,
                        matchedGoalId = matchedGoal?.id,
                        note = note,
                        selected = false
                    )
                )
            }
        }

        val debts = mutableListOf<SmartDropDebtDraft>()
        val debtsArr = root.optJSONArray("debts")
        if (debtsArr != null) {
            for (i in 0 until debtsArr.length()) {
                val obj = debtsArr.optJSONObject(i) ?: continue
                val name = obj.optString("name", "").trim().take(60)
                val amountCents = jsonMoneyCents(obj, "amount", 1L, 1_000_000_000L) ?: continue
                if (name.isEmpty()) continue

                val matchedDebt = state.debts.filter { it.name.equals(name, ignoreCase = true) }.singleOrNull()
                if (obj.optBoolean("isPaymentOnExisting", false) && matchedDebt == null) continue
                val isPayment = matchedDebt != null && obj.optBoolean("isPaymentOnExisting", false)
                if (matchedDebt != null && !isPayment) continue // observed balance is not a payment or duplicate debt
                val aprBasisPoints = jsonBasisPoints(obj, "aprPercent")
                val minimumPaymentCents = jsonMoneyCents(obj, "minimumPayment", 0L, 100_000_000L) ?: 0L
                val dueDay = obj.optLong("dueDayOfMonth", 15L).coerceIn(1L, 31L)

                debts.add(
                    SmartDropDebtDraft(
                        name = matchedDebt?.name ?: name,
                        amountCents = amountCents,
                        aprBasisPoints = aprBasisPoints,
                        minimumPaymentCents = minimumPaymentCents,
                        dueDayOfMonth = dueDay,
                        isPaymentOnExisting = isPayment,
                        matchedDebtId = matchedDebt?.id,
                        selected = false
                    )
                )
            }
        }

        val suggestedBuckets = mutableListOf<SmartDropBucketDraft>()
        val bucketsArr = root.optJSONArray("suggestedBuckets")
        if (bucketsArr != null) {
            for (i in 0 until bucketsArr.length()) {
                val obj = bucketsArr.optJSONObject(i) ?: continue
                val name = obj.optString("name", "").trim().take(40)
                val limitCents = jsonMoneyCents(obj, "monthlyLimit", 1L, 100_000_000L) ?: continue
                if (name.isEmpty()) continue
                val alreadyExists = state.budgets.any { it.name.equals(name, ignoreCase = true) }
                if (alreadyExists) continue
                val iconKey = obj.optString("iconKey", "wallet").trim().ifEmpty { "wallet" }
                suggestedBuckets.add(
                    SmartDropBucketDraft(
                        name = name,
                        iconKey = iconKey,
                        monthlyLimitCents = limitCents,
                        selected = false
                    )
                )
            }
        }

        val incomeObj = if (root.isNull("incomeUpdate")) null else root.optJSONObject("incomeUpdate")
        val incomeUpdate = incomeObj?.let { obj ->
            val label = obj.optString("sourceLabel", "Paycheck").trim().ifEmpty { "Paycheck" }.take(60)
            val amountCents = jsonMoneyCents(obj, "monthlyAmount", 1L, 1_000_000_000L)
            if (amountCents != null) {
                SmartDropIncomeDraft(sourceLabel = label, monthlyAmountCents = amountCents, selected = false)
            } else null
        }

        return SmartDropPlan(
            sourceSummary = sourceSummary,
            warmSummary = warmSummary,
            expenses = expenses,
            bills = bills,
            savings = savings,
            debts = debts,
            suggestedBuckets = suggestedBuckets.take(4),
            incomeUpdate = incomeUpdate
        )
    }

    internal fun parseIsoDateToMillis(iso: String?): Long {
        val now = System.currentTimeMillis()
        if (iso.isNullOrBlank()) return now
        return runCatching {
            val sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { isLenient = false }
            val parsed = sdf.parse(iso.take(10)) ?: return now
            val cal = Calendar.getInstance().apply {
                time = parsed
                set(Calendar.HOUR_OF_DAY, 12)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val millis = cal.timeInMillis
            // Guard against wild dates far in the future or decades in the past
            if (cal.get(Calendar.YEAR) >= 2000) millis.coerceAtMost(now) else now
        }.getOrDefault(now)
    }

    private fun isTransientAiFailure(e: Exception): Boolean {
        if (e is RequestTimeoutException || e is QuotaExceededException) return true
        if (e is ServerException) {
            val message = e.message.orEmpty().lowercase()
            if ("app check" in message || NON_TRANSIENT_HTTP_STATUS_REGEX.containsMatchIn(message)) {
                return false
            }
            return TRANSIENT_HTTP_STATUS_REGEX.containsMatchIn(message) ||
                TRANSIENT_SERVER_ERROR_PHRASES.any { it in message }
        }
        return false
    }

    private suspend fun <T> runWithFallback(
        block: suspend (GenerativeModel) -> T
    ): T {
        try {
            return withTimeout(PRIMARY_TIMEOUT_MS) { block(primaryModel) }
        } catch (e: TimeoutCancellationException) {
            currentCoroutineContext().ensureActive()
            Log.w(TAG, "Smart Drop primary model timed out; falling back", e)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (!isTransientAiFailure(e)) throw e
            Log.w(TAG, "Smart Drop primary model hit transient error; falling back", e)
        }
        return withTimeout(FALLBACK_TIMEOUT_MS) { block(fallbackModel) }
    }

    companion object {
        private const val TAG = "SmartDropAiSorter"
        private const val PRIMARY_TIMEOUT_MS = 28_000L
        private const val FALLBACK_TIMEOUT_MS = 32_000L
        private val TRANSIENT_HTTP_STATUS_REGEX = Regex("\\b(?:429|503|504)\\b")
        private val NON_TRANSIENT_HTTP_STATUS_REGEX = Regex("\\b(?:400|401|403)\\b")
        private val TRANSIENT_SERVER_ERROR_PHRASES = listOf(
            "unavailable",
            "overloaded",
            "high demand",
            "resource exhausted",
            "resource_exhausted",
            "quota",
            "rate limit",
            "too many requests",
            "deadline exceeded"
        )
    }
}
