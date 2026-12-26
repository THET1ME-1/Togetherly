package com.togetherly.love.widget

import com.togetherly.love.YearMath
import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Calendar

/** Пауза в счёте отношений: числа те же, что в test/models/counter_pause_test.dart. */
class YearMathPauseTest {
    private fun ms(year: Int, month: Int, day: Int, hour: Int = 12): Long = Calendar.getInstance().run {
        clear()
        set(year, month - 1, day, hour, 0, 0)
        timeInMillis
    }

    private val start = ms(2026, 5, 27, 15)

    @Test fun withoutPauseAsBefore() {
        assertEquals(213, YearMath.from(start, ms(2026, 12, 26)).daysTotal)
    }

    @Test fun pausedCounterStands() {
        val frozen = ms(2026, 12, 26, 15)
        assertEquals(213, YearMath.from(start, ms(2026, 12, 26, 0), frozenMs = frozen).daysTotal)
        assertEquals(213, YearMath.from(start, ms(2027, 3, 1), frozenMs = frozen).daysTotal)
    }

    @Test fun afterResumeAnniversaryStaysOnItsDay() {
        // Пауза с 26 декабря по 5 января: приложение сдвинуло начало счёта на десять дней.
        val m = YearMath.from(start, ms(2027, 1, 6), countMs = ms(2026, 6, 6, 15))
        assertEquals(214, m.daysTotal)
        assertEquals(27, m.nextAnniversaryDay)
        assertEquals(5, m.nextAnniversaryMonth)
        assertEquals(141, m.daysToNextAnniversary)
    }
}
