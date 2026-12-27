package com.example.ui.components

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.finance.*
import java.text.NumberFormat
import java.time.LocalDate

/** Optional learning tools; province for sales-tax preferences is not inferred as tax residence. */
@Composable
fun CanadianTaxAndBenefits() {
    var showTax by rememberSaveable { mutableStateOf(false) }
    var showBenefits by rememberSaveable { mutableStateOf(false) }
    val uri = LocalUriHandler.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        OutlinedButton(onClick = { showTax = !showTax }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text(stringResource(if (showTax) R.string.reg_hide_tax else R.string.reg_show_tax))
        }
        if (showTax) CanadianIncomeBracketReference()
        OutlinedButton(onClick = { showBenefits = !showBenefits }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text(stringResource(if (showBenefits) R.string.reg_hide_benefits else R.string.reg_show_benefits))
        }
        if (showBenefits) {
            Text(stringResource(R.string.reg_benefits_intro))
            Text(stringResource(R.string.reg_dtc_title), style = MaterialTheme.typography.titleSmall, modifier = Modifier.semantics { heading() })
            Text(stringResource(R.string.reg_dtc_desc))
            TextButton(onClick = { uri.openUri("https://www.canada.ca/en/revenue-agency/services/tax/individuals/segments/tax-credits-deductions-persons-disabilities/disability-tax-credit/eligible-dtc.html") },
                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_dtc_link)) }
            Text(stringResource(R.string.reg_rdsp_title), style = MaterialTheme.typography.titleSmall, modifier = Modifier.semantics { heading() })
            Text(stringResource(R.string.reg_rdsp_desc))
            TextButton(onClick = { uri.openUri("https://www.canada.ca/en/employment-social-development/programs/disability/savings.html") },
                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_rdsp_link)) }
            Text(stringResource(R.string.reg_cdb_title), style = MaterialTheme.typography.titleSmall, modifier = Modifier.semantics { heading() })
            Text(stringResource(R.string.reg_cdb_desc))
            TextButton(onClick = { uri.openUri("https://www.canada.ca/en/services/benefits/disability/canada-disability-benefit/eligibility.html") },
                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_cdb_link)) }
            TextButton(onClick = { uri.openUri("https://www.canada.ca/en/services/benefits/finder.html") },
                modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.reg_benefits_finder)) }
        }
    }
}

@Composable
private fun CanadianIncomeBracketReference() {
    val uri = LocalUriHandler.current
    val currentYear = LocalDate.now().year
    var historical by rememberSaveable { mutableStateOf(false) }
    val year = if (historical) CanadianIncomeTax.YEAR else currentYear
    var expanded by rememberSaveable { mutableStateOf(false) }
    var residence by remember { mutableStateOf("") }
    // Taxable income stays ephemeral; it is never saved to profile, Firestore, or analytics.
    var income by remember { mutableStateOf("") }
    val province = CanadianProvince.fromCode(residence)
    val cents = parseRegisteredCents(income)
    val federal = CanadianIncomeTax.federalBrackets(year)
    val regional = province?.let { CanadianIncomeTax.regionalBrackets(it, year) }
    val nf = NumberFormat.getNumberInstance(CanadianLocale.current()).apply { maximumFractionDigits = 2 }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(stringResource(R.string.reg_tax_intro), style = MaterialTheme.typography.bodyMedium)
        if (currentYear != CanadianIncomeTax.YEAR) {
            Text(stringResource(R.string.reg_tax_expired))
            OutlinedButton(onClick = { historical = !historical }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                Text(stringResource(if (historical) R.string.reg_hide_historical else R.string.reg_show_historical, CanadianIncomeTax.YEAR))
            }
        }
        if (federal != null) {
            Text(stringResource(R.string.reg_tax_year, CanadianIncomeTax.YEAR, CanadianIncomeTax.VERIFIED_ON))
            Text(stringResource(R.string.reg_tax_residence), style = MaterialTheme.typography.labelLarge)
            Box {
                OutlinedButton(onClick = { expanded = true }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                    Text(province?.displayName() ?: stringResource(R.string.reg_tax_select_residence))
                }
                DropdownMenu(expanded, onDismissRequest = { expanded = false }, modifier = Modifier.heightIn(max = 320.dp)) {
                    CanadianProvince.entries.sortedBy { it.displayName() }.forEach { item ->
                        DropdownMenuItem(text = { Text(item.displayName()) }, onClick = { residence = item.name; expanded = false },
                            modifier = Modifier.heightIn(min = 48.dp))
                    }
                }
            }
            OutlinedTextField(income, { income = it.take(20) }, label = { Text(stringResource(R.string.reg_taxable_income)) },
                supportingText = { Text(stringResource(R.string.reg_taxable_hint)) },
                isError = income.isNotBlank() && cents == null,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                singleLine = true, modifier = Modifier.fillMaxWidth())
            if (cents != null) {
                CanadianIncomeTax.rateAt(federal, cents)?.let {
                    Text(stringResource(R.string.reg_federal_rate, nf.format(it)), style = MaterialTheme.typography.titleMedium)
                }
                if (province != null && regional != null) {
                    CanadianIncomeTax.rateAt(regional, cents)?.let {
                        Text(stringResource(R.string.reg_regional_rate, province.displayName(), nf.format(it)), style = MaterialTheme.typography.titleMedium)
                    }
                    if (province == CanadianProvince.QC) Text(stringResource(R.string.reg_qc_note))
                }
                Text(stringResource(R.string.reg_tax_explanation))
            }
        }
        TextButton(onClick = { uri.openUri(if (CanadianLocale.current().language == "fr") CanadianIncomeTax.CRA_FR_URL else CanadianIncomeTax.CRA_URL) }, modifier = Modifier.heightIn(min = 48.dp)) {
            Text(stringResource(R.string.reg_cra_brackets))
        }
        if (province == CanadianProvince.QC || federal == null) TextButton(onClick = { uri.openUri(if (CanadianLocale.current().language == "fr") CanadianIncomeTax.QUEBEC_FR_URL else CanadianIncomeTax.QUEBEC_URL) }, modifier = Modifier.heightIn(min = 48.dp)) {
            Text(stringResource(R.string.reg_qc_brackets))
        }
    }
}
