package com.togetherly.love.widget

import com.togetherly.love.PlusWidgetProvider
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Правило замка: закрываем только по прямому решению приложения. */
class PlusWidgetProviderTest {
    private fun locked(gate: String?, until: String? = "") = PlusWidgetProvider.locked(gate, until, 1000L)

    @Test fun lockedOnlyWhenAppSaidSo() {
        assertTrue(locked("locked"))
        assertFalse("приложение после обновления ещё не открывали", locked(null, null))
        assertFalse(locked("open"))
        assertFalse(locked("что-то новое"))
    }

    @Test fun trialEndsOnTime() {
        assertFalse(locked("trial", "1001"))
        assertTrue(locked("trial", "1000"))
        assertFalse("срок не прочитался", locked("trial", "?"))
    }
}
