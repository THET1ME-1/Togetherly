package com.togetherly.love

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Стол гадания: страница с сервера в родном окне поверх Flutter (24.12.2026).
 *
 * Внутри Flutter каждый кадр страницы проходил ещё и через его отрисовку, а
 * палец — через его разбор жестов: на телефоне выходило 30 кадров, и ведение
 * пальца до страницы не доходило вовсе. Здесь окно лежит в самой активности:
 * ждёт ПОД экраном сундука (Flutter рисует на своей поверхности и закрывает
 * его) и поднимается наверх, когда страница сама скажет «готова».
 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class FortuneView(
    messenger: BinaryMessenger,
    private val activity: () -> Activity?,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "love_app/fortune"
        private const val ON_TOP = 40f

        /** Страница гадания живёт только на нашем адресе, основном и запасном. */
        fun isOurs(url: String?): Boolean {
            val u = runCatching { java.net.URI(url ?: "") }.getOrNull() ?: return false
            return u.scheme == "https" && (u.host == "togetherly.day" || u.host == "edge.togetherly.day") &&
                (u.path ?: "").startsWith("/fortune/")
        }
    }

    private val channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private var web: WebView? = null
    private var soft = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "create" -> {
                val url = call.argument<String>("url")
                val ok = isOurs(url) && create(url!!, call.argument<Boolean>("debug") == true)
                if (ok && call.argument<Boolean>("parked") == true) park()
                result.success(ok)
            }
            "park" -> { park(); result.success(true) }
            "eval" -> {
                val w = web ?: return result.success(null)
                w.evaluateJavascript(call.arguments as String) { result.success(it) }
            }
            "enter" -> enter(call.arguments as? String ?: "", result)
            // Прямо к столу, без сундука: стол проявляется, а не выскакивает.
            "now" -> {
                soft = true
                val w = web ?: return result.success(false)
                wake(w)
                w.evaluateJavascript("${call.arguments};TG.enter({now:1})", null)
                result.success(true)
            }
            "show" -> { raise(); result.success(true) }
            "hide" -> { lower(call.arguments == true); result.success(true) }
            "pause" -> { web?.onPause(); result.success(true) }
            "resume" -> { web?.onResume(); result.success(true) }
            "destroy" -> { destroy(call.arguments == true); result.success(true) }
            else -> result.notImplemented()
        }
    }

    private fun root(): ViewGroup? = activity()?.findViewById(android.R.id.content)

    private fun create(url: String, debug: Boolean): Boolean {
        val act = activity() ?: return false
        val root = root() ?: return false
        destroy(false)
        val w = try { WebView(act) } catch (_: Throwable) { return false } // движок обновляется или его нет
        web = w
        if (debug) WebView.setWebContentsDebuggingEnabled(true)
        w.setBackgroundColor(Color.rgb(0x1b, 0x07, 0x12))
        w.outlineProvider = null
        w.overScrollMode = View.OVER_SCROLL_NEVER
        w.isVerticalScrollBarEnabled = false
        w.isHorizontalScrollBarEnabled = false
        // Долгое нажатие ничего не выделяет и не зовёт меню, кроме поля вопроса.
        w.setOnLongClickListener { w.hitTestResult.type != WebView.HitTestResult.EDIT_TEXT_TYPE }
        w.isHapticFeedbackEnabled = false
        with(w.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            // Папка версии не меняется никогда: скачанное берётся с телефона.
            cacheMode = WebSettings.LOAD_CACHE_ELSE_NETWORK
            textZoom = 100
            setSupportZoom(false)
            useWideViewPort = true
            loadWithOverviewMode = false
            allowFileAccess = false
            allowContentAccess = false
        }
        w.addJavascriptInterface(Bridge(w), "TGNative")
        w.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest) = !isOurs(r.url.toString())
            override fun onReceivedError(v: WebView, r: WebResourceRequest, e: WebResourceError) {
                if (r.isForMainFrame && v === web) channel.invokeMethod("failed", null)
            }
            override fun onReceivedHttpError(v: WebView, r: WebResourceRequest, e: WebResourceResponse) {
                if (r.isForMainFrame && v === web) channel.invokeMethod("failed", null)
            }
            override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean {
                if (v === web) { destroy(false); channel.invokeMethod("failed", null) }
                return true
            }
        }
        root.addView(w, 0, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        w.loadUrl(url)
        return true
    }

    /** Экран сундука картинкой — сразу странице, она закрутит его в шар. */
    private fun enter(extra: String, result: MethodChannel.Result) {
        val w = web ?: return result.success(false)
        w.onResume()
        wake(w)
        fun go(img: String) {
            if (w !== web) return result.success(false)
            w.evaluateJavascript("$extra;TG.enter({img:\"$img\"})", null)
            result.success(true)
        }
        val s = root()?.let { surface(it) }
        if (s == null || s.width <= 0 || !s.holder.surface.isValid) return go("")
        val k = minOf(1f, 900f / s.width)
        val bmp = Bitmap.createBitmap((s.width * k).toInt(), (s.height * k).toInt(), Bitmap.Config.ARGB_8888)
        try {
            PixelCopy.request(s, bmp, { ok ->
                if (ok != PixelCopy.SUCCESS) return@request go("")
                work.execute {
                    val out = ByteArrayOutputStream(1 shl 18)
                    bmp.compress(Bitmap.CompressFormat.JPEG, 88, out)
                    bmp.recycle()
                    val img = "data:image/jpeg;base64," + Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
                    main.post { go(img) }
                }
            }, main)
        } catch (_: IllegalArgumentException) {
            go("")
        }
    }

    private fun surface(v: View): SurfaceView? {
        if (v is SurfaceView) return v
        if (v is ViewGroup && v !is WebView) for (i in 0 until v.childCount) surface(v.getChildAt(i))?.let { return it }
        return null
    }

    /**
     * Стол наготове под чужим экраном не рисуется вовсе. Видимое окно, даже закрытое Flutter,
     * рисовало каждый кадр страницы, и главный поток, общий с Flutter, ждал его: пока стол
     * готовился, главная стояла секунд пять при каждом входе (25.12.2026).
     */
    private fun park() {
        web?.visibility = View.INVISIBLE
    }

    private fun wake(w: WebView) {
        w.visibility = View.VISIBLE
    }

    private fun raise() {
        val w = web ?: return
        wake(w)
        w.animate().cancel()
        w.alpha = if (soft) 0f else 1f
        w.translationZ = ON_TOP
        if (soft) w.animate().alpha(1f).setDuration(260).start()
        soft = false
        w.requestFocus()
    }

    private fun lower(fade: Boolean) {
        val w = web ?: return
        val down = {
            w.translationZ = 0f
            w.alpha = 1f
            w.clearFocus()
            root()?.let { r -> r.getChildAt(r.childCount - 1)?.takeIf { it !== w }?.requestFocus() }
            Unit
        }
        if (fade && w.translationZ > 0f) w.animate().alpha(0f).setDuration(200).withEndAction(down).start() else down()
    }

    fun destroy(fade: Boolean) {
        val w = web ?: return
        web = null
        val end = {
            (w.parent as? ViewGroup)?.removeView(w)
            w.removeJavascriptInterface("TGNative")
            w.destroy()
        }
        if (fade && w.translationZ > 0f) w.animate().alpha(0f).setDuration(200).withEndAction(end).start() else end()
    }

    /** Просьбы страницы. Ответ возвращается туда же под своим номером. */
    private inner class Bridge(private val w: WebView) {
        @JavascriptInterface
        fun call(id: Int, name: String, json: String) {
            main.post {
                if (w !== web) return@post
                // Показ и спуск — сразу здесь, без похода в Dart: ни кадра зазора.
                if (name == "shown") raise()
                if (name == "chest") lower(false)
                channel.invokeMethod("call", mapOf("name" to name, "data" to json), object : MethodChannel.Result {
                    override fun success(r: Any?) = back(id, (r as? String) ?: "null")
                    override fun error(c: String, m: String?, d: Any?) = back(id, "null")
                    override fun notImplemented() = back(id, "null")
                })
            }
        }

        private fun back(id: Int, json: String) {
            if (w === web) w.evaluateJavascript("window.__tgr&&__tgr($id,$json)", null)
        }
    }
}
