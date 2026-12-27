package com.example.finance

import java.text.Normalizer
import java.util.Locale

/** Local, conservative form recognition. Never returns extracted identifiers, amounts or raw text. */
enum class CanadianDocumentType(val code: String) {
    T4("T4"), T4A("T4A"), T4A_P("T4A(P)"), T4A_OAS("T4A(OAS)"),
    T4E("T4E"), T4FHSA("T4FHSA"), T4RSP("T4RSP"), T4RIF("T4RIF"),
    T3("T3"), T5("T5"), T5007("T5007"), T5008("T5008"), T5013("T5013"),
    T2202("T2202"), T2201("T2201"), T2125("T2125"),
    RL1("RL-1"), RL2("RL-2"), RL3("RL-3"), RL8("RL-8"), RL16("RL-16"),
    RRSP_RECEIPT("RRSP / REER"), ASSESSMENT("NOA / ADC"), TAX_RETURN("T1 / TP-1"),
    REGISTERED_STATEMENT("TFSA / FHSA / RRSP / RDSP"), SENSITIVE_TAX_DOCUMENT("")
}

object CanadianDocumentRecognition {
    private fun normalize(value: String): String = Normalizer.normalize(value, Normalizer.Form.NFD)
        .replace(Regex("\\p{M}+"), "").lowercase(Locale.ROOT)
        .replace('’', '\'').replace('–', '-').replace('—', '-')

    private data class Form(val type: CanadianDocumentType, val code: String, val titles: List<String>)
    private val forms = listOf(
        Form(CanadianDocumentType.T4A_P, "t4a\\s*\\(p\\)", listOf("statement of canada pension plan benefits", "etat des prestations du regime de pensions du canada")),
        Form(CanadianDocumentType.T4A_OAS, "t4a\\s*\\(oas\\)", listOf("statement of old age security", "releve de la securite de la vieillesse")),
        Form(CanadianDocumentType.T4FHSA, "t4fhsa", listOf("first home savings account statement", "releve de compte d'epargne libre d'impot pour l'achat d'une premiere propriete")),
        Form(CanadianDocumentType.T4RSP, "t4rsp", listOf("statement of rrsp income", "etat du revenu provenant d'un reer")),
        Form(CanadianDocumentType.T4RIF, "t4rif", listOf("statement of income from a registered retirement income fund", "etat du revenu provenant d'un ferr")),
        Form(CanadianDocumentType.T4E, "t4e", listOf("statement of employment insurance and other benefits", "etat des prestations d'assurance-emploi")),
        Form(CanadianDocumentType.T4A, "t4a(?!\\s*\\()", listOf("statement of pension, retirement, annuity", "etat du revenu de pension, de retraite, de rente")),
        Form(CanadianDocumentType.T4, "t4", listOf("statement of remuneration paid", "etat de la remuneration payee")),
        Form(CanadianDocumentType.T3, "t3", listOf("statement of trust income allocations and designations", "etat des revenus de fiducie")),
        Form(CanadianDocumentType.T5, "t5", listOf("statement of investment income", "etat des revenus de placements")),
        Form(CanadianDocumentType.T5007, "t5007", listOf("statement of benefits", "etat des prestations")),
        Form(CanadianDocumentType.T5008, "t5008", listOf("statement of securities transactions", "etat des operations sur titres")),
        Form(CanadianDocumentType.T5013, "t5013", listOf("statement of partnership income", "etat des revenus d'une societe de personnes")),
        Form(CanadianDocumentType.T2202, "t2202", listOf("tuition and enrolment certificate", "certificat pour frais de scolarite et d'inscription")),
        Form(CanadianDocumentType.T2201, "t2201", listOf("disability tax credit certificate", "certificat pour le credit d'impot pour personnes handicapees")),
        Form(CanadianDocumentType.T2125, "t2125", listOf("statement of business or professional activities", "etat des resultats des activites d'une entreprise ou d'une profession liberale")),
        Form(CanadianDocumentType.RL1, "(?:rl|releve)[ -]?1", listOf("rl-1 slip", "releve 1 - revenus d'emploi")),
        Form(CanadianDocumentType.RL2, "(?:rl|releve)[ -]?2", listOf("rl-2 slip", "releve 2 - revenus de retraite")),
        Form(CanadianDocumentType.RL3, "(?:rl|releve)[ -]?3", listOf("rl-3 slip", "releve 3 - revenus de placement")),
        Form(CanadianDocumentType.RL8, "(?:rl|releve)[ -]?8", listOf("rl-8 slip", "releve 8 - montant pour etudes")),
        Form(CanadianDocumentType.RL16, "(?:rl|releve)[ -]?16", listOf("rl-16 slip", "releve 16 - revenus de fiducie"))
    )

    fun detect(text: String, fileName: String = ""): List<CanadianDocumentType> {
        val normalized = normalize(text)
        val flat = normalized.replace(Regex("\\s+"), " ")
        val name = normalize(fileName)
        val nameWords = name.replace('_', ' ').replace('-', ' ')
        val hits = linkedSetOf<CanadianDocumentType>()
        // A bare form code in general conversation is NOT enough. A standalone OCR header,
        // exact form title, or isolated code embedded within a file name can be a form.
        val formContext = Regex("\\b(?:tax slip|tax year|taxation year|releve fiscal|annee d'imposition|canada revenue agency|agence du revenu du canada|revenu quebec|social insurance number|numero d'assurance sociale|recipient name|nom du beneficiaire)\\b").containsMatchIn(flat)
        for (form in forms) {
            val isolated = "(?<![a-z0-9])(?:${form.code})(?![a-z0-9])"
            val title = form.titles.any { flat.contains(it) }
            val header = Regex("(?m)^\\s*(?:${form.code})\\s*(?:[:.-]\\s*)?$").containsMatchIn(normalized)
            val file = name.isNotEmpty() && Regex(isolated).containsMatchIn(name)
            if (title || header || file || (formContext && Regex(isolated).containsMatchIn(flat))) hits += form.type
        }
        if (listOf("rrsp contribution receipt", "registered retirement savings plan contribution receipt",
                "recu de cotisation reer", "recu de cotisations a un reer", "recu de cotisation a un reer").any { flat.contains(it) || nameWords.contains(it) }) {
            hits += CanadianDocumentType.RRSP_RECEIPT
        }
        if (listOf("notice of assessment", "notice of reassessment", "avis de cotisation", "avis de nouvelle cotisation").any { flat.contains(it) || nameWords.contains(it) }) {
            hits += CanadianDocumentType.ASSESSMENT
        }
        if (Regex("(?<![a-z0-9])(?:noa|adc)(?![a-z0-9])").containsMatchIn(name)) hits += CanadianDocumentType.ASSESSMENT
        if (listOf("income tax and benefit return", "declaration de revenus et de prestations", "declaration de revenus des particuliers").any { flat.contains(it) } ||
            Regex("(?<![a-z0-9])(?:t1|tp[ -]?1)(?![a-z0-9])").containsMatchIn(name)) {
            hits += CanadianDocumentType.TAX_RETURN
        }
        val registeredAccount = Regex("\\b(?:tfsa|fhsa|rrsp|rdsp|celi|celiapp|reer|reei|tax-free savings account|first home savings account|registered retirement savings plan|registered disability savings plan)\\b")
        val statementContext = Regex("\\b(?:account statement|statement period|account number|contribution receipt|releve de compte|numero de compte|periode du releve)\\b")
        if (hits.isEmpty() && ((registeredAccount.containsMatchIn(flat) && statementContext.containsMatchIn(flat)) ||
                (registeredAccount.containsMatchIn(nameWords) && Regex("\\b(?:statement|releve)\\b").containsMatchIn(nameWords)))) {
            hits += CanadianDocumentType.REGISTERED_STATEMENT
        }
        // Even when OCR cannot identify the form, a SIN label with nine digits is a strong cue
        // to route it away from cloud imports. Do not emit or store the matching number.
        val hasSinLabel = Regex("\\b(?:social insurance number|numero d'assurance sociale|sin|nas)\\b").containsMatchIn(flat)
        val nineDigits = Regex("(?<![0-9])(?:[0-9]{3}[ -]?){2}[0-9]{3}(?![0-9])").containsMatchIn(flat)
        if (hits.isEmpty() && ((hasSinLabel && nineDigits) || (formContext && Regex("\\b(?:box [0-9]{2}|case [0-9]{2}|tax slip|releve fiscal)\\b").containsMatchIn(flat)))) {
            hits += CanadianDocumentType.SENSITIVE_TAX_DOCUMENT
        }
        return hits.toList()
    }

    /** Prevent obvious form pastes in Coach while allowing questions about forms.
     * A recognized form heading by itself is not proof that chat text is private data. */
    fun looksLikePrivateDocumentPaste(text: String): Boolean {
        val types = detect(text)
        if (types.isEmpty()) return false
        val flat = normalize(text).replace(Regex("\\s+"), " ")
        val hasIdentifier = Regex("\\b(?:social insurance number|numero d'assurance sociale|sin|nas)\\b").containsMatchIn(flat) &&
            Regex("(?<![0-9])(?:[0-9]{3}[ -]?){2}[0-9]{3}(?![0-9])").containsMatchIn(flat)
        val hasField = Regex("\\b(?:box|case) [0-9]{2}\\b").containsMatchIn(flat) ||
            Regex("\\b(?:recipient name|nom du beneficiaire|account number|numero de compte|tax year|annee d'imposition)\\b").containsMatchIn(flat)
        return hasIdentifier || (hasField && text.lineSequence().count { it.isNotBlank() } >= 3)
    }

}
