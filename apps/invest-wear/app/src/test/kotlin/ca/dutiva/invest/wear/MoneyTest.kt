package ca.dutiva.invest.wear

import kotlin.test.Test
import kotlin.test.assertEquals

private const val NB = " "

/** Mirrors packages/dutiva_l10n/test/format_test.dart: both clients format alike. */
class MoneyTest {
    @Test
    fun `English Canadian dollars are never a bare dollar sign`() {
        assertEquals("CA\$1,234.50", formatMoney("1234.5", "CAD", french = false))
        assertEquals("CA\$1,234,567.89", formatMoney("1234567.89", "CAD", french = false))
        assertEquals("CA\$0.00", formatMoney("0", "CAD", french = false))
        assertEquals("−CA\$20.50", formatMoney("-20.5", "CAD", french = false))
    }

    @Test
    fun `French Canadian dollars`() {
        assertEquals("1${NB}234,50$NB\$${NB}CA", formatMoney("1234.5", "CAD", french = true))
        assertEquals("999,00$NB\$${NB}CA", formatMoney("999", "CAD", french = true))
    }

    @Test
    fun `other currencies`() {
        assertEquals("US\$1,234.50", formatMoney("1234.5", "USD", french = false))
        assertEquals("1${NB}234,50$NB\$${NB}US", formatMoney("1234.5", "USD", french = true))
        assertEquals("EUR${NB}1,234.50", formatMoney("1234.5", "EUR", french = false))
        assertEquals("1${NB}234,50${NB}EUR", formatMoney("1234.5", "EUR", french = true))
    }

    @Test
    fun `exact decimals are never rounded through a double`() {
        assertEquals(
            "CA\$9,007,199,254,740,993.10",
            formatMoney("9007199254740993.10", "CAD", french = false),
        )
    }
}
