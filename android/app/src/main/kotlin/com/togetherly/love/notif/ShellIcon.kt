package com.togetherly.love.notif

/**
 * Рисует ли оболочка телефона сама цветную иконку приложения слева от
 * уведомления со своим видом (DecoratedCustomViewStyle).
 *
 * HyperOS 4 рисует: тогда наша плитка с иконкой приложения встаёт второй
 * такой же рядом (владелец, 03.12.2026, после обновления до HyperOS 4:
 * «Двойная иконка приложения теперь в уведомлениях»). Плитку с картинкой
 * события (фото, Ту в наряде, значок даты) оставляем: она не повторяет иконку.
 *
 * Разбор без Android, чтобы проверяться на JVM.
 */
object ShellIcon {
    /** Первая версия HyperOS, которая рисует иконку приложения сама. */
    private const val FIRST_HYPER_OS = 4

    /** Имя версии HyperOS из `ro.mi.os.version.name`: «OS4.0.1.0.WOMMIXM» → 4. */
    fun drawsAppIcon(hyperOsName: String?): Boolean {
        val major = Regex("""^OS(\d+)""").find(hyperOsName?.trim().orEmpty())
            ?.groupValues?.get(1)?.toIntOrNull()
            ?: return false
        return major >= FIRST_HYPER_OS
    }

    /** Ответ для этого телефона, свойство читается один раз. */
    val here: Boolean by lazy { drawsAppIcon(systemProperty("ro.mi.os.version.name")) }

    // Системные свойства открыты только через скрытый класс; не вышло — не HyperOS.
    private fun systemProperty(key: String): String? = try {
        val cls = Class.forName("android.os.SystemProperties")
        cls.getMethod("get", String::class.java).invoke(null, key) as? String
    } catch (e: Throwable) {
        null
    }
}
