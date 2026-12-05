package com.togetherly.love.restore

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Канал `love_app/restore_key` для `lib/services/restore_key_service.dart`.
 *
 * - `supported()` → bool: Android 9+.
 * - `ensure({optionsJson})` → `{response}` или `{error}`: создать ключ.
 * - `markCreated({uid, credId})`: сервер ключ принял.
 * - `marker()` → `{uid, credId}` или null.
 * - `restore({optionsJson, timeoutMs})` → `{response}` или `{error}`: войти ключом.
 * - `clear()` → `{}` или `{error}`: стереть ключ и отметку.
 *
 * Ошибка уходит строкой типа, Dart пишет её в Bugsink. Человеку не
 * показывается ничего.
 */
class RestoreKeyBridge(
    private val app: Context,
    private val activity: () -> Activity?,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "love_app/restore_key"
    }

    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "supported" -> result.success(RestoreKeyClient.supported())
            "marker" -> {
                val mark = RestoreMarker.read(app)
                result.success(mark?.let { mapOf("uid" to it.uid, "credId" to it.credId) })
            }
            "markCreated" -> {
                val uid = call.argument<String>("uid").orEmpty()
                val credId = call.argument<String>("credId").orEmpty()
                if (uid.isEmpty()) result.success(false) else {
                    RestoreMarker.write(app, uid, credId)
                    result.success(true)
                }
            }
            "ensure" -> background(result) {
                // Окно не нужно, но системе удобнее живая активность, если она есть.
                RestoreKeyClient.create(activity() ?: app, call.argument<String>("optionsJson").orEmpty())
            }
            "restore" -> background(result) {
                val timeout = call.argument<Number>("timeoutMs")?.toLong() ?: 4_000L
                RestoreKeyClient.get(activity() ?: app, call.argument<String>("optionsJson").orEmpty(), timeout)
            }
            "clear" -> background(result) { RestoreKeyClient.clear(app) }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, job: () -> RestoreKeyClient.Outcome) {
        work.execute {
            val outcome = try {
                job()
            } catch (e: Exception) {
                RestoreKeyClient.Outcome.fail("crash")
            }
            val reply = when {
                outcome.error != null -> mapOf("error" to outcome.error)
                outcome.value != null -> mapOf("response" to outcome.value)
                else -> emptyMap<String, String>()
            }
            main.post { result.success(reply) }
        }
    }
}
