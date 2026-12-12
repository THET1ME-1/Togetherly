package com.togetherly.love.location

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Мост Dart ↔ [PairLocationService]: `love_app/pair_location` (команды) и
 * `love_app/pair_location/events` (точки и пробуждения). Dart —
 * `lib/services/location/pair_location_android.dart`.
 *
 * Команды: `start {title, text, plan}`, `track {plan}`, `sleep`, `stop`.
 * События: `{t: fix, lat, lng, acc, heading, speed, alt, time, sleeping}` и
 * `{t: motion}`.
 */
object PairLocationBridge {
    const val CHANNEL = "love_app/pair_location"
    const val EVENTS = "love_app/pair_location/events"
    private const val TAG = "PairLocation"

    private val main = Handler(Looper.getMainLooper())
    private var events: EventChannel.EventSink? = null
    private var appContext: Context? = null

    fun attach(messenger: BinaryMessenger, ctx: Context) {
        appContext = ctx.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result -> handle(call, result) }
        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                events = sink
                PairLocationService.sink = { m -> main.post { events?.success(m) } }
            }

            override fun onCancel(arguments: Any?) {
                events = null
                PairLocationService.sink = null
            }
        })
    }

    /**
     * Активность ушла насовсем: движок Dart гибнет вместе с ней, точки писать
     * некому — служба гаснет (как служба geolocator до неё).
     */
    fun detach() {
        events = null
        PairLocationService.sink = null
        appContext?.let { PairLocationService.stop(it) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext ?: return result.error("no_context", null, null)
        try {
            when (call.method) {
                "start" -> {
                    val plan = LocationPlan.from(call.argument<Map<*, *>>("plan"))
                    val running = PairLocationService.instance
                    if (running != null) {
                        running.track(plan)
                    } else {
                        PairLocationService.start(
                            ctx,
                            call.argument<String>("title") ?: "Togetherly",
                            call.argument<String>("text") ?: "",
                            plan,
                        )
                    }
                    result.success(true)
                }
                "track" -> {
                    val s = PairLocationService.instance ?: return result.success(false)
                    s.track(LocationPlan.from(call.argument<Map<*, *>>("plan")))
                    result.success(true)
                }
                "sleep" -> {
                    val s = PairLocationService.instance ?: return result.success(false)
                    s.sleep()
                    result.success(true)
                }
                "stop" -> {
                    PairLocationService.stop(ctx)
                    result.success(true)
                }
                "running" -> result.success(PairLocationService.instance != null)
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            // Старт службы из фона Android 12+ запрещает: Dart подхватит при
            // открытии приложения, как и раньше.
            Log.w(TAG, "${call.method}: $e")
            result.error("failed", e.toString(), null)
        }
    }
}
