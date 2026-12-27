package com.example.ui.components

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.data.SubscriptionReminder

@Composable
fun BillReviewDialog(reminder: SubscriptionReminder, onDismiss: () -> Unit, onConfirm: (Boolean) -> Unit) {
    AlertDialog(onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.payday_review_bill)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(reminder.name, style = MaterialTheme.typography.titleMedium)
                Text(formatCurrency(reminder.amountCents), style = MaterialTheme.typography.titleMedium)
                Text(stringResource(R.string.payday_bill_confirmation))
                Button(onClick = { onConfirm(true) }, enabled = !reminder.isFreeTrial && reminder.amountCents > 0L,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                    Text(stringResource(R.string.payday_log_payment))
                }
                OutlinedButton(onClick = { onConfirm(false) }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                    Text(stringResource(R.string.payday_mark_only))
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.reg_cancel)) } })
}
