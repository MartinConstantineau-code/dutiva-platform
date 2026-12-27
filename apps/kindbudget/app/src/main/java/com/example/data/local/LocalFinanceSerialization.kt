package com.example.data.local

import com.example.data.BudgetCategory
import com.example.data.CashAccount
import com.example.data.CoachChatEntry
import com.example.data.DebtItem
import com.example.data.ImpulseItem
import com.example.data.SavingsGoal
import com.example.data.SpendTransaction
import com.example.data.RecurringRule
import com.example.data.SavedForecastEvent
import com.example.data.SavedPaydayPlan
import com.example.data.SubscriptionReminder
import com.example.data.UserProfile
import com.example.finance.CanadianAccountType
import com.example.finance.ForecastEvent
import com.example.finance.ForecastKind
import com.example.finance.PaydayAllocation
import com.example.finance.PaydayPlan
import com.example.finance.RegisteredAccount
import com.example.finance.RegisteredEntry
import com.example.finance.RegisteredEntryKind
import com.example.finance.RoomSnapshot
import com.google.firebase.Timestamp
import java.util.Date
import org.json.JSONArray
import org.json.JSONObject

/**
 * Versioned local payload codecs for the owner-scoped financial record types.
 * Firestore timestamps are represented as epoch milliseconds inside local payloads.
 */
internal object LocalFinanceSerialization {
    const val PAYLOAD_VERSION = 1

    fun encodeProfile(value: UserProfile): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("displayName", value.displayName)
        .put("monthlyIncome", value.monthlyIncome)
        .put("incomeBaselineMonthly", value.incomeBaselineMonthly)
        .put("sparkTokens", value.sparkTokens)
        .put("totalTokensEarned", value.totalTokensEarned)
        .put("totalImpulseSaved", value.totalImpulseSaved)
        .put("activeAnimation", value.activeAnimation)
        .put("unlockedAnimations", strings(value.unlockedAnimations))
        .put("lowStimMode", value.lowStimMode)
        .put("focusMode", value.focusMode)
        .put("personalHomeMode", value.personalHomeMode)
        .put("showRewardFeedback", value.showRewardFeedback)
        .put("defaultCoolingHours", value.defaultCoolingHours)
        .put("calmPalette", value.calmPalette)
        .put("themeMode", value.themeMode)
        .put("dyslexiaSpacing", value.dyslexiaSpacing)
        .put("textScaleLevel", value.textScaleLevel)
        .put("hapticsEnabled", value.hapticsEnabled)
        .put("onboardingCompleted", value.onboardingCompleted)
        .put("freshStartMillis", value.freshStartMillis)
        .put("freshStartResetsNumbers", value.freshStartResetsNumbers)
        .put("paydayCadence", value.paydayCadence)
        .put("showLoggingStrip", value.showLoggingStrip)
        .put("showImpulseCard", value.showImpulseCard)
        .put("showSnapshotTrio", value.showSnapshotTrio)
        .put("showRecentMoments", value.showRecentMoments)
        .put("showSavingsReminderCard", value.showSavingsReminderCard)
        .put("showStreakCalendar", value.showStreakCalendar)
        .put("reserveBillsInSafeToSpend", value.reserveBillsInSafeToSpend)
        .put("recentCheckInDays", strings(value.recentCheckInDays))
        .put("gentleRemindersEnabled", value.gentleRemindersEnabled)
        .put("taxAwareEnabled", value.taxAwareEnabled)
        .put("taxSetAsidePercent", value.taxSetAsidePercent)
        .put("canadianProvinceCode", value.canadianProvinceCode)

    fun decodeProfile(json: JSONObject): UserProfile {
        requirePayloadVersion(json)
        return UserProfile(
            id = json.getString("id"),
            userId = json.getString("userId"),
            displayName = json.optString("displayName"),
            monthlyIncome = json.optDouble("monthlyIncome"),
            incomeBaselineMonthly = json.optDouble("incomeBaselineMonthly"),
            sparkTokens = json.optLong("sparkTokens", 25L),
            totalTokensEarned = json.optLong("totalTokensEarned", 25L),
            totalImpulseSaved = json.optDouble("totalImpulseSaved"),
            activeAnimation = json.optString("activeAnimation"),
            unlockedAnimations = stringList(json.optJSONArray("unlockedAnimations")).ifEmpty { listOf("STARBURST") },
            lowStimMode = json.optBoolean("lowStimMode"),
            focusMode = json.optBoolean("focusMode", true),
            personalHomeMode = json.optString("personalHomeMode", "FOCUS"),
            showRewardFeedback = json.optBoolean("showRewardFeedback"),
            defaultCoolingHours = json.optLong("defaultCoolingHours", 24L),
            calmPalette = json.optString("calmPalette"),
            themeMode = json.optString("themeMode"),
            dyslexiaSpacing = json.optBoolean("dyslexiaSpacing"),
            textScaleLevel = json.optLong("textScaleLevel"),
            hapticsEnabled = json.optBoolean("hapticsEnabled", true),
            onboardingCompleted = json.optBoolean("onboardingCompleted"),
            freshStartMillis = json.optLong("freshStartMillis"),
            freshStartResetsNumbers = json.optBoolean("freshStartResetsNumbers"),
            paydayCadence = json.optString("paydayCadence"),
            showLoggingStrip = json.optBoolean("showLoggingStrip", true),
            showImpulseCard = json.optBoolean("showImpulseCard", true),
            showSnapshotTrio = json.optBoolean("showSnapshotTrio", true),
            showRecentMoments = json.optBoolean("showRecentMoments", true),
            showSavingsReminderCard = json.optBoolean("showSavingsReminderCard", true),
            showStreakCalendar = json.optBoolean("showStreakCalendar", true),
            reserveBillsInSafeToSpend = json.optBoolean("reserveBillsInSafeToSpend", true),
            recentCheckInDays = stringList(json.optJSONArray("recentCheckInDays")),
            gentleRemindersEnabled = json.optBoolean("gentleRemindersEnabled"),
            taxAwareEnabled = json.optBoolean("taxAwareEnabled"),
            taxSetAsidePercent = json.optDouble("taxSetAsidePercent", 25.0),
            canadianProvinceCode = json.optString("canadianProvinceCode"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeBudget(value: BudgetCategory): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("name", value.name)
        .put("iconKey", value.iconKey)
        .put("colorKey", value.colorKey)
        .put("monthlyLimit", value.monthlyLimit)

    fun decodeBudget(json: JSONObject): BudgetCategory {
        requirePayloadVersion(json)
        return BudgetCategory(
            id = json.getString("id"),
            userId = json.getString("userId"),
            name = json.optString("name"),
            iconKey = json.optString("iconKey", "groceries"),
            colorKey = json.optString("colorKey", "sage"),
            monthlyLimit = json.optDouble("monthlyLimit", 300.0),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeTransaction(value: SpendTransaction): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("title", value.title)
        .put("amount", value.amount)
        .put("categoryId", value.categoryId)
        .put("categoryName", value.categoryName)
        .put("moodTag", value.moodTag)
        .putNullable("note", value.note)
        .put("occurredAtMillis", value.occurredAtMillis)
        .put("entryType", value.entryType)
        .put("isPreTaxIncome", value.isPreTaxIncome)
        .put("isTaxDeductible", value.isTaxDeductible)
        .putNullable("taxCategory", value.taxCategory)
        .putNullable("accountId", value.accountId)
        .putNullableLong("accountBalanceDeltaCents", value.accountBalanceDeltaCents)
        .putNullable("linkedDebtId", value.linkedDebtId)
        .putNullableLong("debtBalanceReductionCents", value.debtBalanceReductionCents)
        .putNullable("transferToAccountId", value.transferToAccountId)

    fun decodeTransaction(json: JSONObject): SpendTransaction {
        requirePayloadVersion(json)
        return SpendTransaction(
            id = json.getString("id"),
            userId = json.getString("userId"),
            title = json.optString("title"),
            amount = json.optDouble("amount"),
            categoryId = json.optString("categoryId"),
            categoryName = json.optString("categoryName"),
            moodTag = json.optString("moodTag"),
            note = json.optNullableString("note"),
            occurredAtMillis = json.optLong("occurredAtMillis"),
            entryType = json.optString("entryType"),
            isPreTaxIncome = json.optBoolean("isPreTaxIncome"),
            isTaxDeductible = json.optBoolean("isTaxDeductible"),
            taxCategory = json.optNullableString("taxCategory"),
            accountId = json.optNullableString("accountId"),
            accountBalanceDeltaCents = json.optNullableLong("accountBalanceDeltaCents"),
            linkedDebtId = json.optNullableString("linkedDebtId"),
            debtBalanceReductionCents = json.optNullableLong("debtBalanceReductionCents"),
            transferToAccountId = json.optNullableString("transferToAccountId"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeSavingsGoal(value: SavingsGoal): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("name", value.name)
        .put("iconKey", value.iconKey)
        .put("targetAmount", value.targetAmount)
        .put("currentAmount", value.currentAmount)
        .put("highestMilestonePct", value.highestMilestonePct)
        .put("targetDateMillis", value.targetDateMillis)

    fun decodeSavingsGoal(json: JSONObject): SavingsGoal {
        requirePayloadVersion(json)
        return SavingsGoal(
            id = json.getString("id"),
            userId = json.getString("userId"),
            name = json.optString("name"),
            iconKey = json.optString("iconKey", "savings"),
            targetAmount = json.optDouble("targetAmount", 500.0),
            currentAmount = json.optDouble("currentAmount"),
            highestMilestonePct = json.optLong("highestMilestonePct"),
            targetDateMillis = json.optLong("targetDateMillis"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeDebt(value: DebtItem): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("name", value.name)
        .put("originalBalance", value.originalBalance)
        .put("currentBalance", value.currentBalance)
        .put("aprPercent", value.aprPercent)
        .put("minimumPayment", value.minimumPayment)
        .put("dueDayOfMonth", value.dueDayOfMonth)
        .putNullableLong("statementClosedEpochDay", value.statementClosedEpochDay)
        .putNullableLong("statementDueEpochDay", value.statementDueEpochDay)
        .put("paidOff", value.paidOff)
        .put("lastPaidMonthKey", value.lastPaidMonthKey)

    fun decodeDebt(json: JSONObject): DebtItem {
        requirePayloadVersion(json)
        return DebtItem(
            id = json.getString("id"),
            userId = json.getString("userId"),
            name = json.optString("name"),
            originalBalance = json.optDouble("originalBalance", 1000.0),
            currentBalance = json.optDouble("currentBalance", 1000.0),
            aprPercent = json.optDouble("aprPercent", 18.0),
            minimumPayment = json.optDouble("minimumPayment", 35.0),
            dueDayOfMonth = json.optLong("dueDayOfMonth", 15L),
            statementClosedEpochDay = json.optNullableLong("statementClosedEpochDay"),
            statementDueEpochDay = json.optNullableLong("statementDueEpochDay"),
            paidOff = json.optBoolean("paidOff"),
            lastPaidMonthKey = json.optString("lastPaidMonthKey"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeImpulse(value: ImpulseItem): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("itemName", value.itemName)
        .put("estimatedPrice", value.estimatedPrice)
        .put("categoryName", value.categoryName)
        .put("reasonOne", value.reasonOne)
        .put("reasonTwo", value.reasonTwo)
        .put("reasonThree", value.reasonThree)
        .put("coolingHours", value.coolingHours)
        .put("startedAtMillis", value.startedAtMillis)
        .put("unlockAtMillis", value.unlockAtMillis)
        .put("status", value.status)

    fun decodeImpulse(json: JSONObject): ImpulseItem {
        requirePayloadVersion(json)
        return ImpulseItem(
            id = json.getString("id"),
            userId = json.getString("userId"),
            itemName = json.optString("itemName"),
            estimatedPrice = json.optDouble("estimatedPrice"),
            categoryName = json.optString("categoryName", "Fun & Dopamine"),
            reasonOne = json.optString("reasonOne"),
            reasonTwo = json.optString("reasonTwo"),
            reasonThree = json.optString("reasonThree"),
            coolingHours = json.optLong("coolingHours", 24L),
            startedAtMillis = json.optLong("startedAtMillis"),
            unlockAtMillis = json.optLong("unlockAtMillis"),
            status = json.optString("status"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeReminder(value: SubscriptionReminder): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("name", value.name)
        .put("amount", value.amount)
        .put("dueDayOfMonth", value.dueDayOfMonth)
        .put("isFreeTrial", value.isFreeTrial)
        .put("trialEndMillis", value.trialEndMillis)
        .put("handled", value.handled)
        .put("lastHandledMonthKey", value.lastHandledMonthKey)

    fun decodeReminder(json: JSONObject): SubscriptionReminder {
        requirePayloadVersion(json)
        return SubscriptionReminder(
            id = json.getString("id"),
            userId = json.getString("userId"),
            name = json.optString("name"),
            amount = json.optDouble("amount"),
            dueDayOfMonth = json.optLong("dueDayOfMonth", 1L),
            isFreeTrial = json.optBoolean("isFreeTrial"),
            trialEndMillis = json.optLong("trialEndMillis"),
            handled = json.optBoolean("handled"),
            lastHandledMonthKey = json.optString("lastHandledMonthKey"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeCoachMessage(value: CoachChatEntry): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("isUser", value.isUser)
        .put("text", value.text)
        .putNullable("actionType", value.actionType)
        .putNullable("actionTitle", value.actionTitle)
        .putNullableDouble("actionAmount", value.actionAmount)
        .putNullable("actionCategory", value.actionCategory)
        .put("actionExecuted", value.actionExecuted)
        .put("sentAtMillis", value.sentAtMillis)

    fun decodeCoachMessage(json: JSONObject): CoachChatEntry {
        requirePayloadVersion(json)
        return CoachChatEntry(
            id = json.getString("id"),
            userId = json.getString("userId"),
            isUser = json.optBoolean("isUser"),
            text = json.optString("text"),
            actionType = json.optNullableString("actionType"),
            actionTitle = json.optNullableString("actionTitle"),
            actionAmount = json.optNullableDouble("actionAmount"),
            actionCategory = json.optNullableString("actionCategory"),
            actionExecuted = json.optBoolean("actionExecuted"),
            sentAtMillis = json.optLong("sentAtMillis"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeCashAccount(value: CashAccount): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("name", value.name)
        .put("accountType", value.accountType)
        .put("balance", value.balance)
        .put("creditLimit", value.creditLimit)
        .put("defaultAccount", value.defaultAccount)
        .put("lastReconciledAtMillis", value.lastReconciledAtMillis)

    fun decodeCashAccount(json: JSONObject): CashAccount {
        requirePayloadVersion(json)
        return CashAccount(
            id = json.getString("id"),
            userId = json.getString("userId"),
            name = json.optString("name"),
            accountType = json.optString("accountType"),
            balance = json.optDouble("balance"),
            creditLimit = json.optDouble("creditLimit"),
            defaultAccount = json.optBoolean("defaultAccount"),
            lastReconciledAtMillis = json.optLong("lastReconciledAtMillis"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }

    fun encodeRecurringRule(value: RecurringRule): JSONObject = base(value.id, value.userId, value.createdAt, value.updatedAt)
        .put("title", value.title)
        .put("amount", value.amount)
        .put("entryType", value.entryType)
        .put("categoryId", value.categoryId)
        .put("categoryName", value.categoryName)
        .put("accountId", value.accountId)
        .put("cadence", value.cadence)
        .put("nextDueAtMillis", value.nextDueAtMillis)
        .put("autoLogEnabled", value.autoLogEnabled)
        .put("active", value.active)
        .put("lastLoggedPeriodKey", value.lastLoggedPeriodKey)
        .put("anchorDayOfMonth", value.anchorDayOfMonth)

    fun decodeRecurringRule(json: JSONObject): RecurringRule {
        requirePayloadVersion(json)
        return RecurringRule(
            id = json.getString("id"),
            userId = json.getString("userId"),
            title = json.optString("title"),
            amount = json.optDouble("amount"),
            entryType = json.optString("entryType"),
            categoryId = json.optString("categoryId"),
            categoryName = json.optString("categoryName", "General"),
            accountId = json.optString("accountId"),
            cadence = json.optString("cadence"),
            nextDueAtMillis = json.optLong("nextDueAtMillis"),
            autoLogEnabled = json.optBoolean("autoLogEnabled"),
            active = json.optBoolean("active", true),
            lastLoggedPeriodKey = json.optString("lastLoggedPeriodKey"),
            anchorDayOfMonth = json.optInt("anchorDayOfMonth"),
            createdAt = timestamp(json, "createdAtMillis"),
            updatedAt = timestamp(json, "updatedAtMillis"),
        )
    }


    fun encodePaydayPlan(value: PaydayPlan, revision: Long, editToken: String): JSONObject =
        base("current", "", null, null)
            .put("startDay", value.start.toEpochDay())
            .put("throughDay", value.through.toEpochDay())
            .put("cashCents", value.cashCents)
            .put("revision", revision)
            .put("editToken", editToken)
            .apply {
                PaydayAllocation.entries.forEach { allocation -> put(allocation.field, value.amount(allocation)) }
            }

    fun decodePaydayPlan(json: JSONObject): SavedPaydayPlan {
        requirePayloadVersion(json)
        return SavedPaydayPlan(
            PaydayPlan(
                start = java.time.LocalDate.ofEpochDay(json.getLong("startDay")),
                through = java.time.LocalDate.ofEpochDay(json.getLong("throughDay")),
                cashCents = json.getLong("cashCents"),
                allocations = PaydayAllocation.entries.associateWith { json.getLong(it.field) },
            ),
            json.getLong("revision"),
            json.getString("editToken"),
        )
    }

    fun encodeForecastEvent(value: ForecastEvent, revision: Long, editToken: String): JSONObject =
        base(value.id, "", null, null)
            .put("title", value.title)
            .put("dateDay", value.date.toEpochDay())
            .put("kind", value.kind.name)
            .put("amountCents", value.amountCents)
            .put("reviewed", value.reviewed)
            .put("revision", revision)
            .put("editToken", editToken)

    fun decodeForecastEvent(json: JSONObject): SavedForecastEvent {
        requirePayloadVersion(json)
        return SavedForecastEvent(
            ForecastEvent(
                json.getString("id"),
                json.getString("title"),
                java.time.LocalDate.ofEpochDay(json.getLong("dateDay")),
                ForecastKind.valueOf(json.getString("kind")),
                json.getLong("amountCents"),
                json.getBoolean("reviewed"),
            ),
            json.getLong("revision"),
            json.getString("editToken"),
        )
    }

    fun encodeRegisteredAccount(value: RegisteredAccount): JSONObject =
        base(value.id, "", null, null)
            .put("recordType", "account")
            .put("name", value.name)
            .put("type", value.type.name)

    fun decodeRegisteredAccount(json: JSONObject): RegisteredAccount {
        requirePayloadVersion(json)
        require(json.getString("recordType") == "account") { "Not a registered account payload" }
        return RegisteredAccount(
            json.getString("id"),
            json.getString("name"),
            CanadianAccountType.valueOf(json.getString("type")),
        )
    }

    fun encodeRegisteredEntry(value: RegisteredEntry): JSONObject =
        base(value.id, "", null, null)
            .put("recordType", "entry")
            .put("accountId", value.accountId)
            .put("type", value.type.name)
            .put("kind", value.kind.name)
            .put("amountCents", value.amountCents)
            .put("date", value.date.toString())

    fun decodeRegisteredEntry(json: JSONObject): RegisteredEntry {
        requirePayloadVersion(json)
        require(json.getString("recordType") == "entry") { "Not a registered entry payload" }
        return RegisteredEntry(
            json.getString("id"),
            json.getString("accountId"),
            CanadianAccountType.valueOf(json.getString("type")),
            RegisteredEntryKind.valueOf(json.getString("kind")),
            json.getLong("amountCents"),
            java.time.LocalDate.parse(json.getString("date")),
        )
    }

    fun encodeRegisteredRoom(value: RoomSnapshot): JSONObject =
        base(registeredRoomId(value.type), "", null, null)
            .put("recordType", "room")
            .put("type", value.type.name)
            .put("amountCents", value.amountCents)
            .put("asOf", value.asOf.toString())

    fun decodeRegisteredRoom(json: JSONObject): RoomSnapshot {
        requirePayloadVersion(json)
        require(json.getString("recordType") == "room") { "Not a registered room payload" }
        return RoomSnapshot(
            CanadianAccountType.valueOf(json.getString("type")),
            json.getLong("amountCents"),
            java.time.LocalDate.parse(json.getString("asOf")),
        )
    }

    fun registeredRoomId(type: CanadianAccountType): String = "room_${type.name}"

    private fun base(id: String, userId: String, createdAt: Timestamp?, updatedAt: Timestamp?): JSONObject =
        JSONObject()
            .put("payloadVersion", PAYLOAD_VERSION)
            .put("id", id)
            .put("userId", userId)
            .put("createdAtMillis", createdAt?.toDate()?.time ?: 0L)
            .put("updatedAtMillis", updatedAt?.toDate()?.time ?: 0L)

    private fun requirePayloadVersion(json: JSONObject) {
        require(json.optInt("payloadVersion") == PAYLOAD_VERSION) { "Unsupported local payload version" }
    }

    private fun timestamp(json: JSONObject, key: String): Timestamp? =
        json.optLong(key).takeIf { it > 0L }?.let { Timestamp(Date(it)) }

    private fun strings(values: List<String>): JSONArray = JSONArray().apply { values.forEach { put(it) } }

    private fun stringList(array: JSONArray?): List<String> =
        if (array == null) emptyList() else (0 until array.length()).mapNotNull { index -> array.optString(index).takeIf { it.isNotEmpty() } }

    private fun JSONObject.putNullable(key: String, value: String?): JSONObject = put(key, value ?: JSONObject.NULL)

    private fun JSONObject.putNullableLong(key: String, value: Long?): JSONObject = put(key, value ?: JSONObject.NULL)

    private fun JSONObject.putNullableDouble(key: String, value: Double?): JSONObject = put(key, value ?: JSONObject.NULL)

    private fun JSONObject.optNullableString(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key)

    private fun JSONObject.optNullableLong(key: String): Long? =
        if (!has(key) || isNull(key)) null else optLong(key)

    private fun JSONObject.optNullableDouble(key: String): Double? =
        if (!has(key) || isNull(key)) null else optDouble(key)
}
