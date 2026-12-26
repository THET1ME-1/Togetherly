package com.togetherly.love.fortune

import android.content.Context
import android.os.Bundle
import android.os.Message
import android.os.Messenger
import java.io.File
import java.util.concurrent.atomic.AtomicInteger

/**
 * Разговор приложения с процессом стола гадания.
 *
 * Стол живёт в своём процессе (`:fortune`): браузер поднимается и рисует там, и главная с
 * сундуком его не ждут (25.12.2026). Сообщения идут по порядку. Большое (фото, снимок экрана)
 * едет файлом: посылка между процессами держит меньше мегабайта.
 */
internal object FortuneWire {
    // Приложение → стол
    const val HELLO = 1
    const val CREATE = 2
    const val EVAL = 3
    const val ENTER = 4
    const val NOW = 5
    const val SHOW = 6
    const val HIDE = 7
    const val PAUSE = 8
    const val RESUME = 9
    const val DESTROY = 10
    const val ANSWER = 11

    /** Страница на экране: приложение её проявило. */
    const val SEEN = 12

    /** Поднять браузер, пока приложение ещё запускается. */
    const val STOKE = 13

    /** Главную не трогают — самое время нарисовать стол впрок. */
    const val REHEARSE = 14

    // Стол → приложение
    const val CALL = 20
    const val RESULT = 21
    const val FAILED = 22

    /** Готовое окно страницы: приложение вставляет его в своё. */
    const val PANE = 23
    const val RAISE = 24
    const val LOWER = 25

    private const val INLINE = 100_000
    private val seq = AtomicInteger()

    private fun dir(c: Context) = File(c.cacheDir, "fortune_wire").apply { mkdirs() }

    /** Прошлый запуск мог оставить непрочитанное. */
    fun clean(c: Context) = runCatching { dir(c).listFiles()?.forEach { it.delete() } }

    fun file(c: Context, ext: String) = File(dir(c), "${android.os.Process.myPid()}_${seq.incrementAndGet()}.$ext")

    fun put(c: Context, b: Bundle, key: String, v: String) {
        if (v.length < INLINE) return b.putString(key, v)
        val f = file(c, "txt")
        f.writeText(v)
        b.putString("$key.file", f.path)
    }

    fun take(b: Bundle, key: String): String {
        b.getString(key)?.let { return it }
        val f = File(b.getString("$key.file") ?: return "")
        return runCatching { f.readText() }.getOrDefault("").also { f.delete() }
    }

    private fun crash(c: Context) = File(c.filesDir, "fortune_crash.txt")

    /** Падение процесса стола — в файл: приложение отправит его при следующем заходе. */
    fun keepCrash(c: Context) {
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            runCatching { crash(c).writeText(e.stackTraceToString().take(8000)) }
            before?.uncaughtException(t, e)
        }
    }

    fun takeCrash(c: Context): String? {
        val f = crash(c)
        if (!f.exists()) return null
        return runCatching { f.readText() }.getOrNull().also { f.delete() }?.ifBlank { null }
    }

    fun send(to: Messenger?, what: Int, replyTo: Messenger? = null, fill: Bundle.() -> Unit = {}): Boolean {
        val m = Message.obtain(null, what)
        m.data = Bundle().apply(fill)
        m.replyTo = replyTo
        return runCatching { to!!.send(m) }.isSuccess
    }
}
