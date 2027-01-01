package com.togetherly.love

import android.content.Context
import android.content.Intent
import java.security.SecureRandom

/**
 * Метка своего нажатия на виджет.
 *
 * Приёмники виджетов открыты наружу — иначе система не пришлёт обновление, — и
 * команду «нажали» мог прислать кто угодно: отчёт о безопасности 01.01.2027
 * показал это с соседнего приложения. Виджет кладёт в своё нажатие секрет из
 * закрытых настроек приложения, приёмник без него ничего не делает.
 */
object TapKey {
    private const val EXTRA = "tap_key"
    private const val FILE = "WidgetTapKey"

    @Synchronized
    private fun value(context: Context): String {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        prefs.getString(EXTRA, null)?.takeIf { it.length == 32 }?.let { return it }
        val raw = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val made = raw.joinToString("") { "%02x".format(it) }
        prefs.edit().putString(EXTRA, made).commit()
        return made
    }

    fun sign(context: Context, intent: Intent): Intent = intent.putExtra(EXTRA, value(context))

    fun owns(context: Context, intent: Intent): Boolean = intent.getStringExtra(EXTRA) == value(context)
}
