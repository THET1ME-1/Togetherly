package com.togetherly.love

import java.util.Calendar

/**
 * Годы, месяцы, дни и часы между двумя моментами — от одного начала.
 * Перенос `lib/utils/elapsed_parts.dart`, почему так — там же.
 */
data class ElapsedParts(
    val years: Int, val months: Int, val days: Int,
    val hours: Int, val minutes: Int, val seconds: Int,
) {
    companion object {
        fun between(fromMs: Long, toMs: Long): ElapsedParts {
            if (toMs <= fromMs) return ElapsedParts(0, 0, 0, 0, 0, 0)
            val from = Calendar.getInstance().apply { timeInMillis = fromMs }
            val to = Calendar.getInstance().apply { timeInMillis = toMs }
            var years = to.get(Calendar.YEAR) - from.get(Calendar.YEAR)
            var months = to.get(Calendar.MONTH) - from.get(Calendar.MONTH)
            var days = to.get(Calendar.DAY_OF_MONTH) - from.get(Calendar.DAY_OF_MONTH)
            var seconds = secondOfDay(to) - secondOfDay(from)
            if (seconds < 0) {
                seconds += 24 * 3600
                days--
            }
            if (days < 0) {
                months--
                val before = (to.clone() as Calendar).apply { add(Calendar.MONTH, -1) }
                days = (days + before.getActualMaximum(Calendar.DAY_OF_MONTH)).coerceAtLeast(0)
            }
            if (months < 0) {
                years--
                months += 12
            }
            return ElapsedParts(years, months, days, seconds / 3600, seconds / 60 % 60, seconds % 60)
        }

        private fun secondOfDay(c: Calendar): Int =
            c.get(Calendar.HOUR_OF_DAY) * 3600 + c.get(Calendar.MINUTE) * 60 + c.get(Calendar.SECOND)
    }
}
