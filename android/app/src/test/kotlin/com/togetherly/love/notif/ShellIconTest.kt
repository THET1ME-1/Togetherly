package com.togetherly.love.notif

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * HyperOS 4 сама рисует иконку приложения слева от уведомления, и наша
 * плитка с иконкой становилась второй рядом (03.12.2026).
 */
class ShellIconTest {
    @Test
    fun hyperOs4AndNewerDrawTheIcon() {
        assertTrue(ShellIcon.drawsAppIcon("OS4.0.1.0.WOMMIXM"))
        assertTrue(ShellIcon.drawsAppIcon("OS4.0"))
        assertTrue(ShellIcon.drawsAppIcon(" OS5.1.0.0 "))
        assertTrue(ShellIcon.drawsAppIcon("OS10.0"))
    }

    @Test
    fun olderHyperOsAndOtherPhonesKeepTheTile() {
        assertFalse(ShellIcon.drawsAppIcon("OS3.0.2.0.WOMMIXM"))
        assertFalse(ShellIcon.drawsAppIcon("OS1.0"))
        assertFalse(ShellIcon.drawsAppIcon(""))
        assertFalse(ShellIcon.drawsAppIcon(null))
        assertFalse(ShellIcon.drawsAppIcon("V14.0.3.0"))
        assertFalse(ShellIcon.drawsAppIcon("OS"))
    }
}
