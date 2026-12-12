package com.togetherly.love.location

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * План ведения геопозиции из Dart (`liveLocationTuning` → `love_app/pair_location`):
 * числа как в Dart, пустое и мусор — безопасные значения, сон — без замка.
 */
class LocationPlanTest {
    @Test
    fun `план из Dart`() {
        val p = LocationPlan.from(mapOf("high" to true, "intervalMs" to 60000, "distance" to 40, "wakeLock" to true))
        assertTrue(p.highAccuracy)
        assertEquals(60_000L, p.intervalMs)
        assertEquals(40f, p.minDistance)
        assertTrue(p.wakeLock)
    }

    @Test
    fun `пусто — как фон прежней службы, со спутником и замком`() {
        val p = LocationPlan.from(null)
        assertTrue(p.highAccuracy)
        assertEquals(60_000L, p.intervalMs)
        assertTrue(p.wakeLock)
    }

    @Test
    fun `опрос не чаще раза в секунду и не реже раза в час`() {
        assertEquals(1_000L, LocationPlan.from(mapOf("intervalMs" to 5)).intervalMs)
        assertEquals(3_600_000L, LocationPlan.from(mapOf("intervalMs" to 99_000_000L)).intervalMs)
    }

    @Test
    fun `сон — сеть, редко и без замка процессора`() {
        assertFalse(LocationPlan.SLEEP.highAccuracy)
        assertFalse(LocationPlan.SLEEP.wakeLock)
        assertEquals(600_000L, LocationPlan.SLEEP.intervalMs)
    }
}
