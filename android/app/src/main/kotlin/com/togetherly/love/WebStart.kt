package com.togetherly.love

import android.content.Context
import androidx.annotation.OptIn
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewStartUpConfig
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Браузер системы поднимается заранее и по частям.
 *
 * Первый же WebView (рекламы или стола гадания) поднимал его разом на главном потоке, общем с
 * Flutter: экран вставал почти на полсекунды. Здесь тяжёлая часть идёт в фоне, а остаток система
 * раскладывает на короткие куски, если её WebView это умеет.
 */
class WebStart(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "love_app/web_start"
    }

    @OptIn(WebViewCompat.ExperimentalAsyncStartUp::class)
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "start") return result.notImplemented()
        val work = Executors.newSingleThreadExecutor()
        try {
            WebViewCompat.startUpWebView(context, WebViewStartUpConfig.Builder(work).build()) {
                work.shutdown()
                result.success(true)
            }
        } catch (e: Throwable) {
            // Нет WebView или он обновляется прямо сейчас: поднимется, как раньше, сам.
            work.shutdown()
            result.success(false)
        }
    }
}
