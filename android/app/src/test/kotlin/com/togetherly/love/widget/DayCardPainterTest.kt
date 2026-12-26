package com.togetherly.love.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import com.togetherly.love.DayCardPainter
import java.util.Calendar
import java.util.GregorianCalendar

class DayCardPainterTest {
    private fun at(y: Int, m: Int, d: Int, h: Int, min: Int): Calendar = GregorianCalendar(y, m - 1, d, h, min, 0)

    @Test
    fun `день пишется как в приложении`() {
        assertEquals("2026-12-27", DayCardPainter.today(at(2026, 12, 27, 23, 59)))
        assertEquals("2027-01-05", DayCardPainter.today(at(2027, 1, 5, 0, 0)))
    }

    @Test
    fun `карта закрывается в ближайшую полночь, и через Новый год тоже`() {
        val next = Calendar.getInstance().apply { timeInMillis = DayCardPainter.nextMidnight(at(2026, 12, 31, 22, 10)) }
        assertEquals("2027-01-01", DayCardPainter.today(next))
        assertEquals(0, next.get(Calendar.HOUR_OF_DAY))
        val soon = at(2026, 12, 27, 23, 59)
        assertTrue(DayCardPainter.nextMidnight(soon) - soon.timeInMillis in 60_000L..70_000L)
    }

    @Test
    fun `стол читается из ключа приложения, битый не роняет виджет`() {
        val (c, snow) = DayCardPainter.colors("#a52f3f,#b8404c,#84222f,#efc267,snow")!!
        assertEquals(0xFFA52F3F.toInt(), c[0])
        assertEquals(0xFFEFC267.toInt(), c[3])
        assertTrue(snow)
        for (bad in listOf(null, "", "#a52f3f", "red,#b8404c,#84222f,#efc267,snow", "#zzzzzz,#b8404c,#84222f,#efc267,star")) {
            assertNull(bad, DayCardPainter.colors(bad))
        }
    }
}
