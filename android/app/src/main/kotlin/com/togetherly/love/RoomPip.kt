package com.togetherly.love

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.SystemClock
import android.util.Log
import android.util.Rational
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Фильм маленьким окном поверх других приложений (TOG-125).
 *
 * Свернул приложение, пока в комнате идёт фильм, — система оставляет его
 * окошком. Когда можно, решает Dart: `arm {on, playing, play, pause}` — комната
 * открыта, ролик играет, подписи кнопки. Обратно идут `mode` (окошко открылось
 * или закрылось — страница прячет всё, кроме кадра) и `toggle` (кнопка на нём).
 *
 * С Android 12 система сама сворачивает в окошко по жесту «домой»; раньше
 * просим мы, из `onUserLeaveHint`.
 */
object RoomPip {
    private const val CHANNEL = "love_app/room_pip"
    private const val ACTION = "com.togetherly.love.ROOM_PIP_TOGGLE"

    private var channel: MethodChannel? = null
    private var armed = false
    private var playing = false
    private var playLabel = ""
    private var pauseLabel = ""
    private var receiver: BroadcastReceiver? = null

    /** Экран приложения виден: между `onStart` и `onStop`. */
    var started = false
    private var outgoingAt = 0L

    /** Приложение само открыло другой экран. */
    fun outgoing() {
        outgoingAt = SystemClock.elapsedRealtime()
    }

    fun attach(messenger: BinaryMessenger, activity: MainActivity) {
        channel = MethodChannel(messenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "arm") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                armed = call.argument<Boolean>("on") == true && supported(activity)
                playing = call.argument<Boolean>("playing") == true
                playLabel = call.argument<String>("play").orEmpty()
                pauseLabel = call.argument<String>("pause").orEmpty()
                refresh(activity)
                result.success(armed)
            }
        }
    }

    fun detach(context: Context) {
        channel = null
        armed = false
        listen(context, false)
    }

    /** Человек уходит из приложения (кнопка или жест «домой»). */
    fun leaving(activity: MainActivity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) return
        if (!armed || !playing || SystemClock.elapsedRealtime() - outgoingAt < 1500) return
        safely { activity.enterPictureInPictureMode(params(activity)) }
    }

    fun changed(activity: MainActivity, inWindow: Boolean) {
        listen(activity, inWindow)
        channel?.invokeMethod("mode", inWindow)
    }

    private fun supported(context: Context) = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun refresh(activity: MainActivity) {
        if (!supported(activity)) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) safely { activity.setPictureInPictureParams(params(activity)) }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun params(activity: MainActivity): PictureInPictureParams {
        val label = if (playing) pauseLabel else playLabel
        val icon = if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val tap = PendingIntent.getBroadcast(
            activity, 0, Intent(ACTION).setPackage(activity.packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .setActions(listOf(RemoteAction(Icon.createWithResource(activity, icon), label, label, tap)))
        // На паузе уходят насовсем: окошко с замершим кадром только мешает.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(armed && playing).setSeamlessResizeEnabled(false)
        }
        return builder.build()
    }

    /** Кнопка на окошке слышна, только пока оно открыто. */
    private fun listen(context: Context, on: Boolean) {
        val app = context.applicationContext
        if (on == (receiver != null)) return
        if (!on) {
            safely { app.unregisterReceiver(receiver) }
            receiver = null
            return
        }
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                channel?.invokeMethod("toggle", null)
            }
        }
        ContextCompat.registerReceiver(app, receiver, IntentFilter(ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    /** Оболочка вправе отказать в окошке — комната от этого ломаться не должна. */
    private fun safely(block: () -> Unit) {
        try {
            block()
        } catch (e: RuntimeException) {
            Log.w("RoomPip", "окошко не вышло: ${e.message}")
        }
    }
}
