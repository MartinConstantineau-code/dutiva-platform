package ca.dutiva.invest.wear

import kotlin.test.Test
import kotlin.test.assertEquals

/** Mirrors apps/invest/test/format_test.dart: both clients format alike. */
class MoneyTest {
    @Test
    fun `English Canadian dollars`() {
        assertEquals("\$1,234.50", formatMoney("1234.5", "CAD", french = false))
        assertEquals("\$1,234,567.89", formatMoney("1234567.89", "CAD", french = false))
        assertEquals("\$0.00", formatMoney("0", "CAD", french = false))
        assertEquals("−\$20.50", formatMoney("-20.5", "CAD", french = false))
    }

    @Test
    fun `French Canadian dollars`() {
        assertEquals("1 234,50 \$", formatMoney("1234.5", "CAD", french = true))
        assertEquals("999,00 \$", formatMoney("999", "CAD", french = true))
    }

    @Test
    fun `other currencies carry their code`() {
        assertEquals("1,234.50 USD", formatMoney("1234.5", "USD", french = false))
        assertEquals("1 234,50 USD", formatMoney("1234.5", "USD", french = true))
    }

    @Test
    fun `exact decimals are never rounded through a double`() {
        assertEquals(
            "\$9,007,199,254,740,993.10",
            formatMoney("9007199254740993.10", "CAD", french = false),
        )
    }
}
