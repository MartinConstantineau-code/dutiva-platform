package com.example.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.finance.CanadianAccountType
import com.example.finance.CanadianLocale
import com.example.finance.CanadianProvince
import com.example.finance.CanadianRegisteredPlanRules
import com.example.finance.CanadianSalesTax
import java.time.LocalDate

@Composable
fun CanadianFinanceSettings(provinceCode: String, onProvinceSelected: (String) -> Unit) {
    var expanded by rememberSaveable { mutableStateOf(false) }
    var accountsExpanded by rememberSaveable { mutableStateOf(false) }
    val locale = CanadianLocale.current()
    val province = CanadianProvince.fromCode(provinceCode)
    val rate = CanadianSalesTax.standardRate(province, LocalDate.now())
    val uriHandler = LocalUriHandler.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(stringResource(R.string.ca_base_currency), style = MaterialTheme.typography.titleMedium)
        Text(stringResource(R.string.ca_province_purpose), style = MaterialTheme.typography.bodyMedium)
        Box {
            OutlinedButton(
                onClick = { expanded = true },
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("canadian_province_selector")
            ) {
                Text(province?.displayName(locale) ?: stringResource(R.string.ca_province_not_set))
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false },
                modifier = Modifier.heightIn(max = 360.dp)) {
                DropdownMenuItem(
                    text = { Text(stringResource(R.string.ca_province_not_set)) },
                    onClick = { expanded = false; onProvinceSelected("") },
                    modifier = Modifier.heightIn(min = 48.dp)
                )
                CanadianProvince.entries.sortedBy { it.displayName(locale) }.forEach { choice ->
                    DropdownMenuItem(
                        text = { Text(choice.displayName(locale)) },
                        onClick = { expanded = false; onProvinceSelected(choice.name) },
                        modifier = Modifier.heightIn(min = 48.dp).testTag("province_${choice.name}")
                    )
                }
            }
        }
        if (rate != null) {
            val combined = java.text.NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 3 }.format(rate.gstOrHstPercent + rate.provincialPercent)
            Text(stringResource(R.string.ca_standard_tax_rate, combined, rate.source.verifiedOn.toString()),
                style = MaterialTheme.typography.bodyMedium)
        } else if (province != null) {
            Text(stringResource(R.string.ca_tax_unavailable), style = MaterialTheme.typography.bodyMedium)
        }
        TextButton(onClick = { uriHandler.openUri(CanadianSalesTax.source.officialUrl) }) {
            Text(stringResource(R.string.ca_cra_tax_rates))
        }
        OutlinedButton(
            onClick = { accountsExpanded = !accountsExpanded },
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("canadian_account_reference")
        ) {
            Text(stringResource(if (accountsExpanded) R.string.ca_hide_accounts else R.string.ca_show_accounts))
        }
        if (accountsExpanded) {
            Text(stringResource(R.string.ca_account_reference_note), style = MaterialTheme.typography.bodyMedium)
            CanadianAccountType.entries.forEach { account ->
                Text("${account.abbreviation(locale)} — ${account.displayName(locale)}",
                    style = MaterialTheme.typography.titleSmall)
                Text(account.explanation(locale), style = MaterialTheme.typography.bodyMedium)
                val limit = CanadianRegisteredPlanRules.limitFor(account, LocalDate.now())
                if (limit != null) {
                    val label = when (account) {
                        CanadianAccountType.FHSA -> R.string.ca_fhsa_first_year
                        CanadianAccountType.RRSP -> R.string.ca_rrsp_ceiling
                        else -> R.string.ca_tfsa_annual_limit
                    }
                    Text(stringResource(label, CanadianLocale.formatCurrency(limit.amountCad.toDouble(), false),
                        limit.source.validFrom.year), style = MaterialTheme.typography.bodyMedium)
                    TextButton(onClick = { uriHandler.openUri(limit.source.officialUrl) }) {
                        Text(stringResource(R.string.ca_cra_account_rules, account.abbreviation(locale)))
                    }
                }
            }
        }
        CanadianTaxAndBenefits()
    }
}
