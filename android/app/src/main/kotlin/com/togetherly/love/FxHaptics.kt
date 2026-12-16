package com.togetherly.love

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Вибрация стикеров Ту с силой (16.12.2026).
 *
 * Dart сводит дорожку стикера (лёгкий тик, «тук-тук», волна, мурчание) в
 * волну: отрезки по миллисекундам и сила каждого 0…255. Стандартные отклики
 * системы так не умеют — у них одна сила на всё, а стикеру нужна мягкая
 * волна и редкий тяжёлый удар. Мотор без управления силой получает ту же
 * волну без силы: вкл/выкл.
 */
class FxHaptics(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "love_app/fx_haptics"
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "play" -> {
                val timings = (call.argument<List<Number>>("timings") ?: emptyList()).map { it.toLong() }.toLongArray()
                val amps = (call.argument<List<Number>>("amps") ?: emptyList()).map { it.toInt().coerceIn(0, 255) }.toIntArray()
                val v = vibrator()
                if (v == null || !v.hasVibrator() || timings.isEmpty() || timings.size != amps.size) {
                    result.success(false)
                    return
                }
                try {
                    v.cancel()
                    val effect = if (v.hasAmplitudeControl()) {
                        VibrationEffect.createWaveform(timings, amps, -1)
                    } else {
                        // Без силы: отрезок с силой — включён, остальное — пауза.
                        // Шаблон createWaveform идёт «пауза, вкл, пауза, …» и
                        // начинается с паузы (бывает нулевой).
                        val onOff = ArrayList<Long>()
                        var on = false
                        var acc = 0L
                        for (i in timings.indices) {
                            val nowOn = amps[i] > 0
                            if (nowOn != on) {
                                onOff.add(acc)
                                acc = 0
                                on = nowOn
                            }
                            acc += timings[i]
                        }
                        if (acc > 0) onOff.add(acc)
                        VibrationEffect.createWaveform(onOff.toLongArray(), -1)
                    }
                    v.vibrate(effect)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "stop" -> {
                vibrator()?.cancel()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }
}
