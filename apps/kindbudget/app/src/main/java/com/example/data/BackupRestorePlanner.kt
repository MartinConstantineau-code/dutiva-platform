package com.example.data

/**
 * Balances in a backup are snapshots, not an opening balance to which restored ledger rows can
 * safely be applied again. Restore each connected account/debt/transaction/schedule group together.
 * An entirely existing group is an idempotent skip; a mixed group requires reconciliation rather
 * than guessing whether the existing balance already includes a missing transaction.
 */
internal object BackupRestorePlanner {
    const val MAX_ATOMIC_ROWS = 400
    data class Key(val collection: BackupCollection, val id: String)
    fun key(row: BackupRecord) = Key(row.collection,row.id)
    fun components(rows: List<BackupRecord>): List<List<BackupRecord>> {
        val financial = rows.filter { !it.collection.registered }
        val byKey = financial.associateBy(::key)
        val parent = byKey.keys.associateWith { it }.toMutableMap()
        fun root(k: Key): Key {
            var r = k
            while (parent.getValue(r) != r) r = parent.getValue(r)
            var next = k
            while (parent.getValue(next) != next) { val old = parent.getValue(next); parent[next] = r; next = old }
            return r
        }
        fun link(row: BackupRecord, targetCollection: BackupCollection, raw: Any?) {
            val id = (raw as? String)?.takeIf { it.isNotBlank() } ?: return
            val target = Key(targetCollection,id)
            require(target in byKey) { "A linked account or debt is absent from the backup. Restore would be ambiguous." }
            parent[root(key(row))] = root(target)
        }
        for (row in financial) when(row.collection) {
            BackupCollection.TRANSACTIONS -> {
                if (row.fields["accountBalanceDeltaCents"] != null || row.fields["transferToAccountId"] != null) {
                    require(!((row.fields["accountId"] as? String).isNullOrBlank())) { "Linked payment has no source account." }
                    link(row,BackupCollection.CASH_ACCOUNTS,row.fields["accountId"])
                } else {
                    // A historical unlinked ledger row may legitimately outlive a removed account.
                    val id = row.fields["accountId"] as? String
                    if (id != null && Key(BackupCollection.CASH_ACCOUNTS,id) in byKey) link(row,BackupCollection.CASH_ACCOUNTS,id)
                }
                link(row,BackupCollection.CASH_ACCOUNTS,row.fields["transferToAccountId"])
                link(row,BackupCollection.DEBTS,row.fields["linkedDebtId"])
            }
            BackupCollection.RECURRING_RULES -> link(row,BackupCollection.CASH_ACCOUNTS,row.fields["accountId"])
            else -> Unit
        }
        return financial.groupBy { root(key(it)) }.values.toList()
    }

    fun missingComponents(components: List<List<BackupRecord>>, existing: Set<Key>): List<List<BackupRecord>> =
        components.mapNotNull { group ->
            val present = group.count { key(it) in existing }
            require(present == 0 || present == group.size) {
                "Some linked balances or activity already exist. Restore would mix snapshots; reconcile the group first."
            }
            if (present == group.size) null else group.also {
                require(it.size <= MAX_ATOMIC_ROWS) { "Linked account history is too large to restore safely in one transaction." }
            }
        }
}
