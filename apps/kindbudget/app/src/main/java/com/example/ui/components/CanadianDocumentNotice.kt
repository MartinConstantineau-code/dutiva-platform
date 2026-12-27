package com.example.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.finance.CanadianDocumentType

@Composable
fun CanadianDocumentNotice(types: List<CanadianDocumentType>, onReset: () -> Unit, blockedImport: Boolean = true) {
    val uri = LocalUriHandler.current
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(stringResource(if (blockedImport) R.string.plan_doc_import_paused else R.string.plan_doc_result),
                style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading(); liveRegion = LiveRegionMode.Polite })
            Text(stringResource(if (blockedImport) R.string.plan_doc_blocked else R.string.plan_doc_local_result))
            types.distinct().forEach { type ->
                val name = stringResource(documentLabel(type))
                Text(if (type.code.isBlank()) name else "${type.code} — $name", style = MaterialTheme.typography.titleSmall)
            }
            Text(stringResource(R.string.plan_doc_next))
            TextButton(onClick = { uri.openUri("https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/about-your-tax-return/tax-return/completing-a-tax-return/tax-slips.html") },
                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.plan_doc_cra_link)) }
            if (types.any { it.name.startsWith("RL") }) {
                TextButton(onClick = { uri.openUri("https://www.revenuquebec.ca/en/businesses/rl-slips-and-summaries/rl-slips/") },
                    modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.plan_doc_rq_link)) }
            }
            OutlinedButton(onClick = onReset, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text(stringResource(if (blockedImport) R.string.plan_doc_another_import else R.string.plan_doc_clear))
            }
        }
    }
}

private fun documentLabel(type: CanadianDocumentType): Int = when (type) {
    CanadianDocumentType.T4, CanadianDocumentType.RL1 -> R.string.plan_doc_employment
    CanadianDocumentType.T4A -> R.string.plan_doc_pension_other
    CanadianDocumentType.T4A_P -> R.string.plan_doc_cpp
    CanadianDocumentType.T4A_OAS -> R.string.plan_doc_oas
    CanadianDocumentType.T4E -> R.string.plan_doc_ei
    CanadianDocumentType.T4FHSA -> R.string.plan_doc_fhsa
    CanadianDocumentType.T4RSP, CanadianDocumentType.T4RIF, CanadianDocumentType.RL2 -> R.string.plan_doc_retirement
    CanadianDocumentType.T3, CanadianDocumentType.RL16 -> R.string.plan_doc_trust
    CanadianDocumentType.T5, CanadianDocumentType.RL3 -> R.string.plan_doc_investment
    CanadianDocumentType.T5007 -> R.string.plan_doc_benefit
    CanadianDocumentType.T5008 -> R.string.plan_doc_securities
    CanadianDocumentType.T5013 -> R.string.plan_doc_partnership
    CanadianDocumentType.T2202, CanadianDocumentType.RL8 -> R.string.plan_doc_tuition
    CanadianDocumentType.T2201 -> R.string.plan_doc_disability
    CanadianDocumentType.T2125 -> R.string.plan_doc_business
    CanadianDocumentType.RRSP_RECEIPT -> R.string.plan_doc_rrsp_receipt
    CanadianDocumentType.ASSESSMENT -> R.string.plan_doc_assessment
    CanadianDocumentType.TAX_RETURN -> R.string.plan_doc_return
    CanadianDocumentType.REGISTERED_STATEMENT -> R.string.plan_doc_registered
    CanadianDocumentType.SENSITIVE_TAX_DOCUMENT -> R.string.plan_doc_sensitive
}
