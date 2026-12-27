package com.example.data

import com.example.ai.SmartDropApplySummary
import com.example.ai.SmartDropBatchRecord
import com.example.ai.SmartDropPlan
import com.example.finance.BudgetMoney
import com.google.firebase.firestore.DocumentReference
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Query
import com.google.firebase.firestore.Source
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import java.security.MessageDigest
import java.util.Locale

/**
 * An import and its durable receipt commit together, or neither commits. All reads precede writes.
 * Only selected structured rows are persisted; never store source documents, prompts or OCR in receipts.
 * Retries of the same reviewed plan use the same receipt ID, even on ambiguous network completion.
 */
internal class SmartDropAtomicRepository(private val db: FirebaseFirestore, private val owner: (String) -> Boolean) {
    private fun root(uid: String) = db.collection("users").document(uid)
    private fun checkOwner(uid: String) = check(owner(uid)) { "Account changed." }
    private fun key(s: String) = s.trim().lowercase(Locale.ROOT)
    private fun validId(id: String) = id.matches(Regex("[a-zA-Z0-9_-]{1,128}"))
    private fun text(s: String, size: Int) = s.trim().take(size).also { require(it.isNotEmpty()) }
    private fun cents(v: Double, max: Long = 100_000_000L) = BudgetMoney.positiveCents(v).also { require(it <= max) }
    private fun nonNegative(v: Double, max: Long = 100_000_000L) = BudgetMoney.nonNegativeCents(v).also { require(it <= max) }
    private fun dollars(v: Long) = BudgetMoney.dollars(v)
    private fun fingerprint(plan: SmartDropPlan) = MessageDigest.getInstance("SHA-256")
        .digest(plan.toString().toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }

    data class Applied(val summary: SmartDropApplySummary, val record: SmartDropBatchRecord)
    private data class Change(val collection: String, val id: String, val before: Map<String, Any>?, val values: Map<String, Any>)

    private fun record(snap: DocumentSnapshot): Applied {
        fun count(field: String) = requireNotNull(snap.getLong(field)).toInt()
        val summary = SmartDropApplySummary(count("expenses"), count("bills"), count("savings"), count("debts"),
            count("buckets"), snap.getBoolean("income") == true, 0L)
        val created = snap.getTimestamp("createdAt")?.toDate()?.time ?: 0L
        return Applied(summary, SmartDropBatchRecord(id = snap.id, appliedAtMillis = created,
            sourceSummary = "Smart Drop", breakdownLine = summary.buildBreakdownLine(),
            totalItems = summary.totalItemsApplied, atomicReceipt = true))
    }

    suspend fun apply(uid: String, plan: SmartDropPlan, budgets: List<BudgetCategory>,
                      goals: List<SavingsGoal>, debts: List<DebtItem>, incomeBaselineMonthly: Double): Applied {
        checkOwner(uid)
        require(validId(plan.operationId) && plan.selectedCount in 1..MAX_ROWS) { "Choose up to $MAX_ROWS items per import." }
        val user = root(uid)
        val receipt = user.collection(COLLECTION).document(plan.operationId)
        val hash = fingerprint(plan)
        val now = System.currentTimeMillis()
        val palette = listOf("sage", "honey", "lavender", "terracotta")
        // Stable IDs stay the same across SDK transaction retries and explicit retries of this plan.
        fun newId(id: String): String = "sd_${plan.operationId}_$id".also { require(validId(it)) }
        val eb = plan.suggestedBuckets.filter { it.selected }
        val ee = plan.expenses.filter { it.selected }
        val er = plan.bills.filter { it.selected }
        val es = plan.savings.filter { it.selected }
        val ed = plan.debts.filter { it.selected }
        val income = plan.incomeUpdate?.takeIf { it.selected }
        val goalMatches = es.associateWith { if (it.isNewJar) null else (it.matchedGoalId?.let { id -> goals.singleOrNull { g -> g.id == id } }
            ?: if (it.matchedGoalId == null) goals.singleOrNull { g -> key(g.name) == key(it.jarName) } else null) }
        val debtMatches = ed.associateWith { if (!it.isPaymentOnExisting) null else (it.matchedDebtId?.let { id -> debts.singleOrNull { d -> d.id == id } }
            ?: if (it.matchedDebtId == null) debts.singleOrNull { d -> key(d.name) == key(it.name) } else null) }
        val relevantBudgets = budgets.filter { b -> (eb.map { key(it.name) } + ee.map { key(it.categoryName) }).contains(key(b.name)) }
        withTimeout(45_000) {
            db.runTransaction { tx ->
                checkOwner(uid)
                val existingReceipt = tx.get(receipt)
                if (existingReceipt.exists()) {
                    require(existingReceipt.getString("fingerprint") == hash && existingReceipt.getBoolean("undone") != true) {
                        "That reviewed import has already been completed or undone. Check import history."
                    }
                    return@runTransaction false
                }
                val snapshots = mutableMapOf<Pair<String,String>, DocumentSnapshot>()
                fun ref(c: String, id: String) = user.collection(c).document(id)
                fun read(c: String,id: String): DocumentSnapshot = snapshots.getOrPut(c to id) {
                    require(validId(id)); tx.get(ref(c,id))
                }
                val profile = if (income != null) tx.get(user) else null
                val actualBudgets = relevantBudgets.map { b ->
                    val snap = read("budgets",b.id)
                    require(snap.exists() && snap.getString("name") == b.name) { "A budget changed. Review the import again." }
                    b
                }.toMutableList()
                // Read every mutation target, including creates, before writing.
                eb.forEach { read("budgets",newId(it.id)) }
                ee.forEach { read("transactions",newId(it.id)) }
                er.forEach { read("reminders",newId(it.id)) }
                es.forEach { row -> read("savingsGoals",goalMatches[row]?.id ?: newId(row.id)) }
                ed.forEach { row ->
                    read("debts",debtMatches[row]?.id ?: newId(row.id))
                    if (row.isPaymentOnExisting) read("transactions",newId(row.id))
                }
                val changes = linkedMapOf<Pair<String,String>, Change>()
                fun create(c: String,id: String, payload: Map<String,Any>) {
                    require(snapshots[c to id]?.exists() == false && (c to id) !in changes) { "Import item already exists. Review history." }
                    changes[c to id] = Change(c,id,null,payload + ("userId" to uid))
                }
                fun update(c: String,id: String,before: Map<String,Any>,after: Map<String,Any>) {
                    val previous = changes[c to id]
                    changes[c to id] = Change(c,id,previous?.before ?: before,after)
                }
                var bucketCount = 0
                eb.forEachIndexed { i,b ->
                    val name = text(b.name,40)
                    if (actualBudgets.none { key(it.name) == key(name) }) {
                        val id = newId(b.id)
                        create("budgets",id,mapOf("name" to name,"iconKey" to text(b.iconKey.ifBlank { "groceries" },30),
                            "colorKey" to palette[i%palette.size],"monthlyLimit" to dollars(cents(b.monthlyLimit))))
                        actualBudgets += BudgetCategory(id=id,name=name)
                        bucketCount++
                    }
                }
                fun expense(id: String,title: String,amount: Double,categoryId: String,category: String,
                            mood: String,note: String?,occurred: Long,entry: TransactionEntryType,
                            pretax: Boolean = false,deduct: Boolean = false,tax: String? = null,extra: Map<String,Any> = emptyMap()) {
                    require(occurred > 0 && occurred <= now && validId(categoryId))
                    val values = mutableMapOf<String,Any>("title" to text(title,80),"amount" to dollars(cents(amount)),
                        "categoryId" to categoryId,"categoryName" to text(category.ifBlank { "General" },40),
                        "moodTag" to mood,"occurredAtMillis" to occurred,"entryType" to entry.name,
                        "isPreTaxIncome" to (entry == TransactionEntryType.INCOME && pretax),
                        "isTaxDeductible" to (entry == TransactionEntryType.EXPENSE && deduct))
                    note?.trim()?.take(200)?.takeIf { it.isNotEmpty() }?.let { values["note"] = it }
                    if (entry == TransactionEntryType.EXPENSE && deduct) tax?.trim()?.take(40)?.takeIf { it.isNotEmpty() }?.let { values["taxCategory"] = it }
                    create("transactions",id,values+extra)
                }
                ee.forEach { e ->
                    require(e.entryType != TransactionEntryType.TRANSFER)
                    val matched = actualBudgets.filter { key(it.name) == key(e.categoryName) }.singleOrNull()
                    expense(newId(e.id),e.title,e.amount,matched?.id ?: "general",matched?.name ?: e.categoryName,
                        e.moodTag.name,e.note ?: "Sorted by Smart Drop",e.occurredAtMillis,e.entryType,e.isPreTaxIncome,e.isTaxDeductible,e.taxCategory)
                }
                er.forEach { b ->
                    val trial = if (b.isFreeTrial) requireNotNull(b.trialDaysFromNow).also { require(it in 0..365) } else 0
                    require(b.dueDayOfMonth in 1L..31L)
                    create("reminders",newId(b.id),mapOf("name" to text(b.name,60),"amount" to dollars(nonNegative(b.amount)),
                        "dueDayOfMonth" to b.dueDayOfMonth,"isFreeTrial" to b.isFreeTrial,
                        "trialEndMillis" to if (b.isFreeTrial) now+trial*86_400_000L else 0L,
                        "handled" to false,"lastHandledMonthKey" to ""))
                }
                fun milestone(current: Long,target: Long) = listOf(100L,75L,50L,25L).firstOrNull { current*100 >= target*it } ?: 0L
                es.forEach { row ->
                    val amount = cents(row.amount)
                    val match = goalMatches[row]
                    if (!row.isNewJar) {
                        requireNotNull(match) { "Savings jar changed. Review the import again." }
                        val snap = requireNotNull(snapshots["savingsGoals" to match.id])
                        val current = BudgetMoney.cents(requireNotNull(snap.getDouble("currentAmount")))
                        val target = BudgetMoney.cents(requireNotNull(snap.getDouble("targetAmount")))
                        require(snap.getString("name") == match.name && current == BudgetMoney.cents(match.currentAmount) &&
                            target == BudgetMoney.cents(match.targetAmount)) { "Savings jar changed. Review the import again." }
                        val previous = snap.getLong("highestMilestonePct") ?: 0L
                        val prior = changes["savingsGoals" to match.id]?.values
                        val updated = Math.addExact(prior?.get("currentAmount")?.let { BudgetMoney.cents((it as Number).toDouble()) } ?: current,amount)
                        require(updated <= 1_000_000_000L)
                        update("savingsGoals",match.id,mapOf("currentAmount" to dollars(current),"highestMilestonePct" to previous),
                            mapOf("currentAmount" to dollars(updated),"highestMilestonePct" to maxOf(previous,milestone(updated,target))))
                    } else {
                        val target = cents(requireNotNull(row.targetAmount),1_000_000_000L)
                        require(amount <= target)
                        create("savingsGoals",newId(row.id),mapOf("name" to text(row.jarName,60),"iconKey" to "savings",
                            "targetAmount" to dollars(target),"currentAmount" to dollars(amount),"highestMilestonePct" to milestone(amount,target),
                            "targetDateMillis" to 0L))
                    }
                }
                ed.forEach { row ->
                    val amount = cents(row.amount,1_000_000_000L)
                    val match = debtMatches[row]
                    if (row.isPaymentOnExisting) {
                        requireNotNull(match) { "Debt changed. Review the import again." }
                        require(amount <= 100_000_000L)
                        val snap = requireNotNull(snapshots["debts" to match.id])
                        val current = BudgetMoney.cents(requireNotNull(snap.getDouble("currentBalance")))
                        require(snap.getString("name") == match.name && current == BudgetMoney.cents(match.currentBalance))
                        val prior = changes["debts" to match.id]?.values
                        val updated = (prior?.get("currentBalance")?.let { BudgetMoney.cents((it as Number).toDouble()) } ?: current)-amount
                        require(updated >= 0)
                        update("debts",match.id,mapOf("currentBalance" to dollars(current),"paidOff" to (snap.getBoolean("paidOff") == true)),
                            mapOf("currentBalance" to dollars(updated),"paidOff" to (updated == 0L)))
                        expense(newId(row.id),"Debt payment: ${match.name}",row.amount,"transfer","Transfer","PLANNED",
                            "Logged from Debt Plan",now,TransactionEntryType.TRANSFER,extra=mapOf("linkedDebtId" to match.id,"debtBalanceReductionCents" to amount))
                    } else {
                        require(row.aprPercent.isFinite() && row.aprPercent in 0.0..100.0 && row.dueDayOfMonth in 1L..31L)
                        create("debts",newId(row.id),mapOf("name" to text(row.name,60),"originalBalance" to dollars(amount),"currentBalance" to dollars(amount),
                            "aprPercent" to row.aprPercent,"minimumPayment" to dollars(nonNegative(row.minimumPayment)),"dueDayOfMonth" to row.dueDayOfMonth,"paidOff" to false))
                    }
                }
                if (income != null) {
                    require((profile?.getDouble("incomeBaselineMonthly") ?: 0.0) == incomeBaselineMonthly) { "Monthly income baseline changed. Review the import again." }
                    update("profile",uid,mapOf("incomeBaselineMonthly" to incomeBaselineMonthly),mapOf("incomeBaselineMonthly" to dollars(cents(income.monthlyAmount,1_000_000_000L))))
                }
                require(changes.isNotEmpty() && changes.size <= 2*MAX_ROWS)
                val stamp = FieldValue.serverTimestamp()
                for (change in changes.values) {
                    val target = if (change.collection == "profile") user else ref(change.collection,change.id)
                    if (change.before == null) tx.set(target,change.values + mapOf("createdAt" to stamp,"updatedAt" to stamp))
                    else tx.update(target,change.values + ("updatedAt" to stamp))
                }
                val journal = changes.values.map { c ->
                    mapOf("collection" to c.collection,"id" to c.id,"before" to c.before,"created" to (c.before == null))
                }
                tx.set(receipt,mapOf("fingerprint" to hash,"createdAt" to stamp,"undone" to false,"changes" to journal,
                    "expenses" to ee.size,"bills" to er.size,"savings" to es.size,"debts" to ed.size,"buckets" to bucketCount,"income" to (income != null)))
                true
            }.await()
        }
        // The receipt is authoritative, even if local UI history was lost.
        return record(withTimeout(15_000) { receipt.get(Source.SERVER).await() })
    }

    suspend fun history(uid: String): List<SmartDropBatchRecord> {
        checkOwner(uid)
        val result = withTimeout(15_000) { root(uid).collection(COLLECTION).orderBy("createdAt",Query.Direction.DESCENDING).limit(30).get(Source.SERVER).await() }
        checkOwner(uid)
        return result.documents.filter { it.getBoolean("undone") != true }.map { record(it).record }.take(12)
    }

    /** Undo only an unchanged receipt. Any later edit refuses the entire reversal, not a partial one. */
    suspend fun undo(uid: String,id: String) {
        checkOwner(uid)
        require(validId(id))
        val user = root(uid)
        val receipt = user.collection(COLLECTION).document(id)
        withTimeout(45_000) {
            db.runTransaction { tx ->
                checkOwner(uid)
                val saved = tx.get(receipt)
                require(saved.exists())
                if (saved.getBoolean("undone") == true) return@runTransaction false
                val stamp = requireNotNull(saved.getTimestamp("createdAt"))
                val changes = requireNotNull(saved.get("changes") as? List<*>)
                require(changes.isNotEmpty() && changes.size <= 2*MAX_ROWS)
                data class Reversal(val ref: DocumentReference,val before: Map<String,Any>?,val created: Boolean)
                val reversals = changes.map { item ->
                    val row = item as? Map<*,*> ?: error("Invalid receipt")
                    val c = row["collection"] as? String ?: error("Invalid receipt")
                    val targetId = row["id"] as? String ?: error("Invalid receipt")
                    val created = row["created"] as? Boolean ?: error("Invalid receipt")
                    require(validId(targetId) && c in setOf("profile","budgets","transactions","reminders","savingsGoals","debts"))
                    require(c != "profile" || (!created && targetId == uid))
                    val target = if (c == "profile") user else user.collection(c).document(targetId)
                    val snap = tx.get(target)
                    require(snap.exists() && snap.getTimestamp("updatedAt") == stamp) { "An imported record was edited after import. Nothing was undone." }
                    @Suppress("UNCHECKED_CAST")
                    val before = row["before"] as? Map<String,Any>
                    val allowed = when(c) {
                        "profile" -> setOf("incomeBaselineMonthly")
                        "debts" -> setOf("currentBalance","paidOff")
                        "savingsGoals" -> setOf("currentAmount","highestMilestonePct")
                        else -> emptySet()
                    }
                    require(if (created) before == null && targetId.startsWith("sd_${id}_") else before != null && before.keys == allowed && allowed.isNotEmpty())
                    Reversal(target,before,created)
                }
                require(reversals.map { it.ref.path }.distinct().size == reversals.size)
                reversals.forEach { r ->
                    if (r.created) tx.delete(r.ref)
                    else tx.update(r.ref,requireNotNull(r.before) + ("updatedAt" to FieldValue.serverTimestamp()))
                }
                tx.update(receipt,mapOf("undone" to true,"undoneAt" to FieldValue.serverTimestamp()))
                true
            }.await()
        }
    }

    companion object { const val COLLECTION = "smartDropReceipts"; const val MAX_ROWS = 100 }
}
