package com.togetherly.love.location

/**
 * Как вести геопозицию (режим покоя, 12.12.2026). Приходит из Dart
 * (`liveLocationTuning` → `love_app/pair_location`), разбор отдельно от
 * службы — его проверяет JVM-тест.
 *
 * [highAccuracy] — спутник; иначе сеть (вышки и Wi-Fi). [wakeLock] — держать
 * процессор: без замка в фоне координаты не доезжают (август 2026), поэтому
 * его снимает только сон покоя.
 */
data class LocationPlan(
    val highAccuracy: Boolean,
    val intervalMs: Long,
    val minDistance: Float,
    val wakeLock: Boolean,
) {
    companion object {
        /** Страховка сна: редкий сетевой запрос, если датчика движения нет или он промолчал. */
        val SLEEP = LocationPlan(highAccuracy = false, intervalMs = 10 * 60_000L, minDistance = 150f, wakeLock = false)

        fun from(m: Map<*, *>?): LocationPlan {
            fun num(k: String, or: Double) = (m?.get(k) as? Number)?.toDouble() ?: or
            return LocationPlan(
                highAccuracy = m?.get("high") as? Boolean ?: true,
                intervalMs = num("intervalMs", 60_000.0).toLong().coerceIn(1_000L, 3_600_000L),
                minDistance = num("distance", 40.0).toFloat().coerceIn(0f, 1_000f),
                wakeLock = m?.get("wakeLock") as? Boolean ?: true,
            )
        }
    }
}
