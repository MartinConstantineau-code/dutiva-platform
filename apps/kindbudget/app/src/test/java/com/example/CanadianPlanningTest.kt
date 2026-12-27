package com.example

import com.example.ai.DropMediaKind
import com.example.ai.ExtractedSourceChunk
import com.example.ai.UniversalDropPayload
import com.example.finance.*
import org.junit.Assert.*
import org.junit.Test
import java.math.BigDecimal

class CanadianPlanningTest {
    @Test fun publishedDownPaymentBoundaryAndExpiry() {
        val min = CanadianMortgagePlanning::standardMinimumDownPayment
        assertEquals(2_000_000L, min(40_000_000, 2026))
        assertEquals(2_500_000L, min(50_000_000, 2026))
        assertEquals(2_500_001L, min(50_000_001, 2026))
        assertEquals(3_500_000L, min(60_000_000, 2026))
        assertEquals(12_500_000L, min(149_999_999, 2026))
        assertEquals(30_000_000L, min(150_000_000, 2026))
        assertEquals(40_000_000L, min(200_000_000, 2026))
        assertNull(min(60_000_000, 2027))
        assertNull(min(0, 2026))
        assertNull(min(-1, 2026))
    }

    @Test fun canadianSemiAnnualMonthlyPaymentAndZeroRate() {
        val payment = CanadianMortgagePlanning::monthlyPrincipalAndInterest
        assertEquals(290_802L, payment(50_000_000, BigDecimal("5"), 25))
        assertEquals(221_389L, payment(40_000_000, BigDecimal("4.5"), 25))
        assertEquals(33_333L, payment(10_000_000, BigDecimal.ZERO, 25))
        assertEquals(0L, payment(0, BigDecimal("4"), 25))
        assertEquals(350_208L, payment(50_000_000, BigDecimal("7"), 25))
        assertNull(payment(-1, BigDecimal("5"), 25))
        assertNull(payment(50_000_000, BigDecimal("-0.01"), 25))
        assertNull(payment(50_000_000, BigDecimal("31"), 25))
        assertNull(payment(50_000_000, BigDecimal("5"), 0))
        assertNull(payment(50_000_000, BigDecimal("5"), 41))
    }

    @Test fun retirementOnlyTotalsEnteredMonthlyResources() {
        val result = CanadianRetirementPlanning.compare(400_000, listOf(100_000, null, 50_000, 0, 100_000, null))!!
        assertEquals(250_000L, result.totalCents)
        assertEquals(150_000L, result.unfilledCents)
        assertEquals(0L, result.aboveTargetCents)
        val above = CanadianRetirementPlanning.compare(100_000, listOf(110_000))!!
        assertEquals(10_000L, above.aboveTargetCents)
        assertEquals(0L, above.unfilledCents)
        assertNull(CanadianRetirementPlanning.compare(100_000, listOf(null, null)))
        assertNull(CanadianRetirementPlanning.compare(0, listOf(100_000)))
        assertNull(CanadianRetirementPlanning.compare(100_000, listOf(-1)))
    }

    @Test fun recognizesFederalAndQuebecFormLabelsWithoutReturningRawData() {
        val detect = CanadianDocumentRecognition::detect
        assertEquals(listOf(CanadianDocumentType.T4),
            detect("T4\nStatement of Remuneration Paid\nBox 14: 50000.00", ""))
        assertEquals(listOf(CanadianDocumentType.T4A_P),
            detect("T4A(P)\nStatement of Canada Pension Plan Benefits", ""))
        assertEquals(listOf(CanadianDocumentType.T5),
            detect("État des revenus de placements\nT5", ""))
        assertEquals(listOf(CanadianDocumentType.RL1),
            detect("Relevé 1\nRevenus d’emploi", ""))
        assertEquals(listOf(CanadianDocumentType.T4FHSA), detect("", "T4FHSA-2025.pdf"))
        assertEquals(listOf(CanadianDocumentType.T5008), detect("", "2025_T5008.pdf"))
        assertEquals(listOf(CanadianDocumentType.ASSESSMENT), detect("", "2025-NOA.pdf"))
        assertEquals(listOf(CanadianDocumentType.TAX_RETURN), detect("", "TP-1-2025.pdf"))
        assertEquals(listOf(CanadianDocumentType.RRSP_RECEIPT), detect("", "RRSP_contribution_receipt.pdf"))
        assertEquals(listOf(CanadianDocumentType.REGISTERED_STATEMENT), detect("", "TFSA_statement.pdf"))
        assertEquals(listOf(CanadianDocumentType.T2201),
            detect("Certificat pour le crédit d’impôt pour personnes handicapées", ""))
    }

    @Test fun recognizesMixedBatchesAndAvoidsOrdinaryReceiptFalsePositive() {
        val sources = listOf(
            ExtractedSourceChunk("groceries.jpg", DropMediaKind.SCREENSHOT_OR_PHOTO, "GROCERY\nTOTAL 12.50", 1),
            ExtractedSourceChunk("T5_2025.pdf", DropMediaKind.PDF_DOCUMENT, "", 1)
        )
        // The relevant form is absent from truncated combined text. Individual source inspection catches it.
        val payload = UniversalDropPayload(sources, "GROCERY\nTOTAL 12.50", emptyList())
        assertEquals(listOf(CanadianDocumentType.T5), payload.detectedCanadianDocuments())
        assertTrue(CanadianDocumentRecognition.detect("Hardware kit T4 19.95\nTOTAL 21.00").isEmpty())
        assertTrue(CanadianDocumentRecognition.detect("Grocery receipt: GST and QST, total 27.84").isEmpty())
        assertFalse(CanadianDocumentRecognition.looksLikePrivateDocumentPaste("What is a notice of assessment?"))
        assertFalse(CanadianDocumentRecognition.looksLikePrivateDocumentPaste("What is a T4 tax slip?"))
        assertTrue(CanadianDocumentRecognition.looksLikePrivateDocumentPaste("T4\nStatement of Remuneration Paid\nBox 14: 50000.00"))
        // Synthetic invalid identifier for testing only.
        assertTrue(CanadianDocumentRecognition.looksLikePrivateDocumentPaste("Social Insurance Number 000 000 000"))
    }

    @Test fun filesAndLongOrStructuredPastesAlwaysRequireReview() {
        fun payload(text: String, name: String = "Pasted Note", kind: DropMediaKind = DropMediaKind.PASTED_TEXT) =
            UniversalDropPayload(listOf(ExtractedSourceChunk(name, kind, text, 1)), text, emptyList())
        assertTrue(payload("Coffee 4.25").canAutoApplyShortPastedNote())
        assertFalse(payload("Coffee 4.25", "receipt.jpg", DropMediaKind.SCREENSHOT_OR_PHOTO).canAutoApplyShortPastedNote())
        assertFalse(payload("Coffee 4.25", "Shared Text").canAutoApplyShortPastedNote())
        assertFalse(payload("Coffee 4.25\nGroceries 12").canAutoApplyShortPastedNote())
        assertFalse(payload("x".repeat(301)).canAutoApplyShortPastedNote())
        assertFalse(payload("T4 Statement of Remuneration Paid").canAutoApplyShortPastedNote())
    }

}
