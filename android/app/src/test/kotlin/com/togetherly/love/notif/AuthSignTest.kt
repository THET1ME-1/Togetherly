package com.togetherly.love.notif

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Подпись входа: вектор тот же, что у сервера и Dart (посчитан в Python). */
class AuthSignTest {
    private val ts = 1797465600000L

    @Test
    fun `вектор продления совпадает с сервером`() {
        val sig = AuthSign.signature("test-key", ts, "POST", "/api/collections/users/auth-refresh", "{}".toByteArray(), "Bearer tok123")
        assertEquals("0c488a54ce2466cd9bc2860c630b7515cf3d3e8e6ad04bc2fc79fcb371e536c4", sig)
    }

    @Test
    fun `кириллица в теле`() {
        val body = "{\"identity\":\"аня@почта.рф\",\"password\":\"x\"}".toByteArray(Charsets.UTF_8)
        val sig = AuthSign.signature("test-key", ts, "POST", "/api/collections/users/auth-with-password", body, "")
        assertEquals("2dc35cd64f2ae3c2fe56ecfd5aa179b643fd118f21675d52ff4804d13dee65fb", sig)
    }

    @Test
    fun `без ключа и не вход — без заголовков`() {
        assertTrue(AuthSign.headers("", "POST", "/api/restore-key/login", ByteArray(0), "", "b").isEmpty())
        assertTrue(AuthSign.headers("k", "POST", "/api/files/token", ByteArray(0), "", "b").isEmpty())
        assertEquals("android", AuthSign.headers("k", "POST", "/api/restore-key/login", ByteArray(0), "", "b")["X-TG-App"])
    }
}
