package com.example.ui.screens

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.automirrored.rounded.TrendingUp
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.ai.UniversalMediaExtractor
import com.example.finance.*
import com.example.ui.components.CanadianDocumentNotice
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import java.math.BigDecimal
import java.time.LocalDate

private enum class PlanningTopic(val label: Int, val detail: Int, val icon: ImageVector) {
    DOCUMENTS(R.string.plan_docs, R.string.plan_docs_intro, Icons.Rounded.Description),
    HOME(R.string.plan_home, R.string.plan_home_intro, Icons.Rounded.Home),
    RETIREMENT(R.string.plan_retirement, R.string.plan_retirement_intro, Icons.Rounded.Spa),
    INVESTING(R.string.plan_investing, R.string.plan_investing_intro, Icons.AutoMirrored.Rounded.TrendingUp)
}

/** One optional topic at a time. Inputs use remember, not rememberSaveable or Firestore. */
@Composable
fun CanadianPlanningScreen(onBack: () -> Unit, modifier: Modifier = Modifier) {
    var topicName by rememberSaveable { mutableStateOf("") }
    val topic = PlanningTopic.entries.firstOrNull { it.name == topicName }
    BackHandler(topic != null) { topicName = "" }
    val scroll = rememberScrollState()
    LaunchedEffect(topicName) { scroll.scrollTo(0) }
    Box(
        modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background),
        contentAlignment = Alignment.TopCenter
    ) {
        Column(
            Modifier
                .widthIn(max = 780.dp)
                .fillMaxSize()
                .statusBarsPadding()
                .verticalScroll(scroll)
                .padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 104.dp)
                .testTag("canadian_planning_screen"),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
                ) {
                    IconButton(
                        onClick = { if (topic == null) onBack() else topicName = "" },
                        modifier = Modifier.sizeIn(minWidth = 48.dp, minHeight = 48.dp)
                    ) {
                        Icon(
                            imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                            contentDescription = stringResource(if (topic == null) R.string.reg_back else R.string.plan_back)
                        )
                    }
                }
                Text(
                    text = stringResource(topic?.label ?: R.string.plan_title),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .weight(1f)
                        .semantics { heading() }
                )
            }
            if (topic == null) {
                Text(
                    text = stringResource(R.string.plan_intro),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                PlanningTopic.entries.forEach { section ->
                    Surface(
                        shape = RoundedCornerShape(22.dp),
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(22.dp))
                            .clickable { topicName = section.name }
                    ) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(44.dp)
                                    .clip(CircleShape)
                                    .background(MaterialTheme.colorScheme.primaryContainer),
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(
                                    imageVector = section.icon,
                                    contentDescription = null,
                                    tint = MaterialTheme.colorScheme.onPrimaryContainer,
                                    modifier = Modifier.size(22.dp)
                                )
                            }
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Text(
                                    text = stringResource(section.label),
                                    style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = stringResource(section.detail),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant
                                )
                            }
                            Icon(
                                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            } else {
                key(topic) {
                    when (topic) {
                        PlanningTopic.DOCUMENTS -> DocumentCheckPanel()
                        PlanningTopic.HOME -> MortgageScenarioPanel()
                        PlanningTopic.RETIREMENT -> RetirementScenarioPanel()
                        PlanningTopic.INVESTING -> InvestmentLearningPanel()
                    }
                }
            }
        }
    }
}

@Composable
private fun DocumentCheckPanel() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var checked by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf(false) }
    var types by remember { mutableStateOf<List<CanadianDocumentType>>(emptyList()) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null && !busy) {
            checked = false
            failure = false
            types = emptyList()
            busy = true
            scope.launch {
                try {
                    val payload = withTimeout(30_000) { UniversalMediaExtractor.extractFromUris(context, listOf(uri)) }
                    // No result values, raw text, image, URI, or filename are persisted or sent to an AI.
                    types = payload.detectedCanadianDocuments()
                    checked = true
                } catch (_: TimeoutCancellationException) {
                    failure = true
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    failure = true
                } finally {
                    busy = false
                }
            }
        }
    }
    Text(stringResource(R.string.plan_doc_local_intro))
    Text(stringResource(R.string.plan_doc_local_limits), style = MaterialTheme.typography.bodyMedium)
    Button(onClick = { pick.launch(arrayOf("application/pdf", "image/*", "text/plain")) },
        enabled = !busy, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("local_document_pick")) {
        Text(stringResource(if (busy) R.string.plan_doc_reading else R.string.plan_doc_choose))
    }
    if (busy) Text(stringResource(R.string.plan_doc_reading), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    if (failure) Text(stringResource(R.string.plan_doc_error), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
    if (checked) {
        if (types.isEmpty()) {
            Text(stringResource(R.string.plan_doc_unknown), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite })
            OutlinedButton(onClick = { checked = false }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.plan_doc_clear)) }
        } else CanadianDocumentNotice(types, onReset = { types = emptyList(); checked = false }, blockedImport = false)
    }
}

private fun parseRate(value: String): BigDecimal? =
    parseRegisteredCents(value)?.let { BigDecimal.valueOf(it, 2) }?.takeIf { it <= BigDecimal("30") }

@Composable
private fun MortgageScenarioPanel() {
    var priceText by remember { mutableStateOf("") }
    var downText by remember { mutableStateOf("") }
    var rateText by remember { mutableStateOf("") }
    var yearsText by remember { mutableStateOf("25") }
    var showComparison by remember { mutableStateOf(false) }
    val year = LocalDate.now().year
    val price = parseRegisteredCents(priceText)?.takeIf { it > 0 }
    val down = parseRegisteredCents(downText)?.takeIf { price != null && it <= price }
    val rate = parseRate(rateText)
    val years = yearsText.toIntOrNull()?.takeIf { it in 1..40 }
    val min = price?.let { CanadianMortgagePlanning.standardMinimumDownPayment(it, year) }
    val underMin = min != null && down != null && down < min
    val loan = if (price != null && down != null && !underMin) price - down else null
    val payment = if (loan != null && rate != null && years != null)
        CanadianMortgagePlanning.monthlyPrincipalAndInterest(loan, rate, years) else null
    Text(stringResource(R.string.plan_home_explain))
    PlanAmountField(priceText, { priceText = it }, R.string.plan_home_price, valid = price != null)
    PlanAmountField(downText, { downText = it }, R.string.plan_home_down, valid = down != null)
    if (downText.isNotBlank() && price != null && down == null) Text(stringResource(R.string.plan_home_invalid_down))
    if (min != null) {
        Text(stringResource(R.string.plan_home_min, registeredCurrency(min)), style = MaterialTheme.typography.titleMedium)
        Text(stringResource(R.string.plan_home_rule_date, CanadianMortgagePlanning.CHECKED_ON), style = MaterialTheme.typography.bodySmall)
        if (underMin) Text(stringResource(R.string.plan_home_down_gap, registeredCurrency(min - requireNotNull(down))))
    } else if (year != CanadianMortgagePlanning.RULE_YEAR) Text(stringResource(R.string.plan_home_expired))
    OutlinedTextField(rateText, { rateText = it.take(8) }, label = { Text(stringResource(R.string.plan_home_rate)) },
        supportingText = { Text(stringResource(R.string.plan_home_rate_hint)) },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        isError = rateText.isNotBlank() && rate == null, singleLine = true, modifier = Modifier.fillMaxWidth())
    OutlinedTextField(yearsText, { yearsText = it.take(2) }, label = { Text(stringResource(R.string.plan_home_years)) },
        supportingText = { Text(stringResource(R.string.plan_home_years_hint)) },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        isError = yearsText.isNotBlank() && years == null, singleLine = true, modifier = Modifier.fillMaxWidth())
    if (payment != null && loan != null && price != null && down != null && rate != null && years != null) {
        Card(Modifier.fillMaxWidth()) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(stringResource(R.string.plan_home_payment), style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.semantics { heading() })
                Text(registeredCurrency(payment), style = MaterialTheme.typography.headlineLarge,
                    modifier = Modifier.testTag("mortgage_monthly_payment"))
                Text(stringResource(R.string.plan_home_principal, registeredCurrency(loan)))
                if (down * 5 < price) Text(stringResource(R.string.plan_home_insurance))
                Text(stringResource(R.string.plan_home_exclusions))
                if (loan > 0 && rate <= BigDecimal("28")) {
                    OutlinedButton(onClick = { showComparison = !showComparison }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
                        Text(stringResource(if (showComparison) R.string.plan_home_hide_comparison else R.string.plan_home_show_comparison))
                    }
                    if (showComparison) {
                        val higher = CanadianMortgagePlanning.monthlyPrincipalAndInterest(loan, rate + BigDecimal("2"), years)
                        if (higher != null) Text(stringResource(R.string.plan_home_higher, registeredCurrency(higher), registeredCurrency(higher - payment)))
                        Text(stringResource(R.string.plan_home_higher_note), style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
    } else Text(stringResource(if (underMin) R.string.plan_home_try_down else R.string.plan_home_enter))
    Text(stringResource(R.string.plan_home_first), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
    Text(stringResource(R.string.plan_home_fhsa_hbp))
    PlanningLink(R.string.plan_home_fhsa_link, "https://www.canada.ca/en/revenue-agency/services/tax/individuals/topics/first-home-savings-account.html")
    PlanningLink(R.string.plan_home_hbp_link, CanadianMortgagePlanning.HBP_URL)
    PlanningLink(R.string.plan_home_min_link, CanadianMortgagePlanning.DOWN_PAYMENT_URL)
    PlanningLink(R.string.plan_home_qualify_link, CanadianMortgagePlanning.QUALIFICATION_URL)
    PlanningLink(R.string.plan_home_term_link, "https://www.canada.ca/en/financial-consumer-agency/services/mortgages/mortgage-terms-amortization.html")
}

@Composable
private fun RetirementScenarioPanel() {
    var targetText by remember { mutableStateOf("") }
    var cpp by remember { mutableStateOf("") }
    var oas by remember { mutableStateOf("") }
    var gis by remember { mutableStateOf("") }
    var pension by remember { mutableStateOf("") }
    var savings by remember { mutableStateOf("") }
    var other by remember { mutableStateOf("") }
    var more by remember { mutableStateOf(false) }
    var showBenefits by remember { mutableStateOf(false) }
    val target = parseRegisteredCents(targetText)?.takeIf { it > 0 }
    val raw = listOf(cpp, oas, gis, pension, savings, other)
    val entries = raw.map { parseRegisteredCents(it) }
    val invalid = raw.zip(entries).any { (value, parsed) -> value.isNotBlank() && parsed == null }
    val result = if (!invalid && target != null) CanadianRetirementPlanning.compare(target, entries) else null
    Text(stringResource(R.string.plan_retirement_explain))
    PlanAmountField(targetText, { targetText = it }, R.string.plan_retirement_target, valid = target != null)
    Text(stringResource(R.string.plan_retirement_sources), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
    PlanAmountField(cpp, { cpp = it }, R.string.plan_retirement_cpp)
    PlanAmountField(oas, { oas = it }, R.string.plan_retirement_oas)
    PlanAmountField(gis, { gis = it }, R.string.plan_retirement_gis)
    OutlinedButton(onClick = { more = !more }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text(stringResource(if (more) R.string.plan_retirement_hide_other else R.string.plan_retirement_show_other))
    }
    if (more) {
        PlanAmountField(pension, { pension = it }, R.string.plan_retirement_pension)
        PlanAmountField(savings, { savings = it }, R.string.plan_retirement_savings)
        PlanAmountField(other, { other = it }, R.string.plan_retirement_other)
    } else if (listOf(pension, savings, other).any { it.isNotBlank() }) {
        Text(stringResource(R.string.plan_retirement_other_included))
    }
    if (result != null) {
        Card(Modifier.fillMaxWidth()) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(stringResource(R.string.plan_retirement_total), style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
                Text(registeredCurrency(result.totalCents), style = MaterialTheme.typography.headlineLarge)
                Text(stringResource(if (result.unfilledCents > 0) R.string.plan_retirement_gap else R.string.plan_retirement_above,
                    registeredCurrency(if (result.unfilledCents > 0) result.unfilledCents else result.aboveTargetCents)))
                Text(stringResource(R.string.plan_retirement_unknown, entries.count { it == null }))
                Text(stringResource(R.string.plan_retirement_caution), style = MaterialTheme.typography.bodyMedium)
            }
        }
    } else Text(stringResource(R.string.plan_retirement_enter))
    OutlinedButton(onClick = { showBenefits = !showBenefits }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
        Text(stringResource(if (showBenefits) R.string.plan_retirement_hide_benefits else R.string.plan_retirement_show_benefits))
    }
    if (showBenefits) {
        Text(stringResource(R.string.plan_retirement_cpp_note))
        PlanningLink(R.string.plan_retirement_cpp_link, "https://www.canada.ca/en/services/benefits/publicpensions/cpp/amount.html")
        PlanningLink(R.string.plan_retirement_qpp_link, "https://www.retraitequebec.gouv.qc.ca/en/citizens/work/your-job-quebec-pension-plan/statement-participation")
        Text(stringResource(R.string.plan_retirement_oas_note))
        PlanningLink(R.string.plan_retirement_oas_link, "https://www.canada.ca/en/services/benefits/publicpensions/old-age-security/eligibility.html")
        Text(stringResource(R.string.plan_retirement_gis_note))
        PlanningLink(R.string.plan_retirement_gis_link, "https://www.canada.ca/en/services/benefits/publicpensions/old-age-security/guaranteed-income-supplement/eligibility.html")
    }
    PlanningLink(R.string.plan_retirement_official, "https://www.canada.ca/en/services/benefits/publicpensions/cpp/retirement-income-calculator.html")
}

@Composable
private fun PlanAmountField(value: String, onChange: (String) -> Unit, label: Int, valid: Boolean = parseRegisteredCents(value) != null) {
    OutlinedTextField(value, { onChange(it.take(20)) },
        label = { Text(stringResource(label)) },
        supportingText = { Text(stringResource(if (value.isNotBlank() && !valid) R.string.plan_invalid_amount else R.string.reg_amount_hint)) },
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true,
        isError = value.isNotBlank() && !valid, modifier = Modifier.fillMaxWidth())
}

@Composable
private fun PlanningLink(label: Int, url: String) {
    val uri = LocalUriHandler.current
    TextButton(onClick = { uri.openUri(url) }, modifier = Modifier.heightIn(min = 48.dp)) {
        Text(stringResource(label))
    }
}

private data class LearningTopic(val title: Int, val body: Int, val links: List<Pair<Int, String>>)

@Composable
private fun InvestmentLearningPanel() {
    var expanded by rememberSaveable { mutableIntStateOf(-1) }
    val topics = listOf(
        LearningTopic(R.string.plan_invest_accounts, R.string.plan_invest_accounts_text,
            listOf(R.string.plan_invest_qualified_link to "https://www.canada.ca/en/revenue-agency/services/tax/technical-information/income-tax/income-tax-folios-index/series-3-property-investments-savings-plans/series-3-property-investments-savings-plan-folio-10-registered-plans-individuals/income-tax-folio-s3-f10-c1-qualified-investments-rrsps-resps-rrifs-rdsps-tfsas.html")),
        LearningTopic(R.string.plan_invest_risk, R.string.plan_invest_risk_text,
            listOf(R.string.plan_invest_risk_link to "https://www.ciro.ca/office-investor/investing-basics/why-diversify-your-portfolio")),
        LearningTopic(R.string.plan_invest_fees, R.string.plan_invest_fees_text,
            listOf(R.string.plan_invest_fees_link to "https://www.ciro.ca/office-investor/investing-basics/fees-and-costs")),
        LearningTopic(R.string.plan_invest_protection, R.string.plan_invest_protection_text,
            listOf(R.string.plan_invest_cdic_link to "https://www.cdic.ca/depositors/whats-covered/", R.string.plan_invest_cipf_link to "https://www.cipf.ca/cipf-coverage/about-cipf-coverage")),
        LearningTopic(R.string.plan_invest_check, R.string.plan_invest_check_text,
            listOf(R.string.plan_invest_registration_link to "https://info.securities-administrators.ca/nrsmobile/nrssearch.aspx?lang=EN",
                R.string.plan_invest_ciro_link to "https://www.ciro.ca/office-investor/investing-basics"))
    )
    Text(stringResource(R.string.plan_investing_explain))
    topics.forEachIndexed { i, topic ->
        OutlinedButton(onClick = { expanded = if (expanded == i) -1 else i }, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) {
            Text(stringResource(if (expanded == i) R.string.plan_hide_topic else R.string.plan_show_topic, stringResource(topic.title)))
        }
        if (expanded == i) {
            Card(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(topic.title), style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.semantics { heading() })
                    Text(stringResource(topic.body))
                    topic.links.forEach { (label, url) -> PlanningLink(label, url) }
                }
            }
        }
    }
}
