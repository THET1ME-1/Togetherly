package com.togetherly.love.widget

import com.togetherly.love.ElapsedParts
import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

/** Числа те же, что в test/utils/elapsed_parts_test.dart. */
class ElapsedPartsTest {
    private fun ms(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0): Long =
        Calendar.getInstance().run {
            clear()
            set(year, month - 1, day, hour, minute, second)
            timeInMillis
        }

    private val start = ms(2026, 9, 1, 20)

    @Test fun dayWaitsForTwentyFourHours() {
        assertEquals(ElapsedParts(0, 0, 10, 5, 0, 0), ElapsedParts.between(start, ms(2026, 9, 12, 1)))
        assertEquals(ElapsedParts(0, 0, 10, 23, 59, 59), ElapsedParts.between(start, ms(2026, 9, 12, 19, 59, 59)))
        assertEquals(ElapsedParts(0, 0, 11, 0, 0, 0), ElapsedParts.between(start, ms(2026, 9, 12, 20)))
    }

    @Test fun shortMonthNeverGoesNegative() {
        assertEquals(0, ElapsedParts.between(ms(2026, 1, 31, 20), ms(2026, 3, 1, 1)).days)
    }

    @Test fun countdownAndEmpty() {
        assertEquals(ElapsedParts(0, 0, 3, 23, 0, 0), ElapsedParts.between(ms(2026, 12, 1, 20), ms(2026, 12, 5, 19)))
        assertEquals(ElapsedParts(0, 0, 0, 0, 0, 0), ElapsedParts.between(start, start))
    }
}
