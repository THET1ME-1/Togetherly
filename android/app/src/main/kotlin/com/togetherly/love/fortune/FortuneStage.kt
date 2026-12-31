package com.togetherly.love.fortune

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.MutableContextWrapper
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.util.Base64
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.io.File

/**
 * Страница гадания внутри своего процесса.
 *
 * С Android 12 её окно вставлено прямо в приложение (`SurfaceControlViewHost`): страница
 * готовится в настоящем окне, а по нажатию приложение только показывает готовое. Раньше
 * Android 12 страница готовится без окна и встаёт в [FortuneActivity] — прозрачное окно
 * поверх приложения. В обоих случаях показ — по её слову «shown».
 */
@SuppressLint("StaticFieldLeak", "SetJavaScriptEnabled")
internal object FortuneStage {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var app: Context
    private var web: WebView? = null
    var home: Messenger? = null
    var act: FortuneActivity? = null
        private set

    /** Что сделать, когда окно встанет: войти к столу или показать его снова. */
    private var onWindow: (() -> Unit)? = null

    /** Окно страницы, вставленное в приложение. */
    private var pane: android.view.SurfaceControlViewHost? = null
    private var soft = false
    var up = false
        private set

    val alive get() = web != null

    /** Номер захода от приложения: им подписано каждое слово этого стола. */
    private var turn = 0

    private fun reply(what: Int, fill: Bundle.() -> Unit = {}) =
        FortuneWire.send(home, what) { putInt("turn", turn); fill() }

    /** Что окно открывает: гадание и истории пары (31.12.2026), основным и запасным адресом. */
    fun isOurs(url: String?): Boolean {
        val u = runCatching { java.net.URI(url ?: "") }.getOrNull() ?: return false
        val path = u.path ?: ""
        return u.scheme == "https" && (u.host == "togetherly.day" || u.host == "edge.togetherly.day") &&
            !path.contains("..") && (path.startsWith("/fortune/") || path.startsWith("/stories/"))
    }

    /** Цвет до первого кадра страницы: у гадания тёмное сукно, у истории — свой из списка. */
    val CLOTH = Color.rgb(0x1b, 0x07, 0x12)

    fun handle(c: Context, m: Message) {
        app = c.applicationContext
        val b = m.data
        // Стол один, а копий приложения бывает две (26.12.2026): хозяин — тот, кто завёл стол
        // последним. Прежний узнаёт об этом сразу, и его поздние просьбы чужой стол не трогают.
        if (m.what == FortuneWire.CREATE && home != null && m.replyTo != home) {
            destroy(false)
            fail()
            home = m.replyTo
        }
        if (home == null) home = m.replyTo
        // Поднять браузер впрок может любой: это ещё не стол.
        if (m.what == FortuneWire.STOKE) { if (web == null && spare == null) spare = blank(); return }
        if (m.replyTo != home) return
        when (m.what) {
            FortuneWire.CREATE -> create(b.getInt("turn"), b.getString("url") ?: "", b.getBoolean("debug"), b.getInt("w"), b.getInt("h"), b.getBinder("host"), b.getInt("display"), b.getInt("color", CLOTH))
            FortuneWire.EVAL -> {
                val id = b.getInt("id")
                eval(FortuneWire.take(b, "js")) { r ->
                    reply(FortuneWire.RESULT) { putInt("id", id); r?.let { FortuneWire.put(app, this, "r", it) } }
                }
            }
            FortuneWire.ENTER -> {
                val extra = b.getString("extra") ?: ""
                val shot = b.getString("shot")
                soft = false
                inWindow { enter(extra, shot) }
            }
            // Прямо к столу, без сундука: стол проявляется, а не выскакивает.
            FortuneWire.NOW -> {
                val extra = b.getString("extra") ?: ""
                soft = true
                inWindow { eval("$extra;TG.enter({now:1})") {} }
            }
            FortuneWire.SHOW -> inWindow { raise() }
            FortuneWire.HIDE -> lower(b.getBoolean("fade"))
            FortuneWire.SEEN -> web?.requestFocus()
            FortuneWire.REHEARSE -> rehearse()
            FortuneWire.PAUSE -> web?.onPause()
            FortuneWire.RESUME -> web?.onResume()
            FortuneWire.DESTROY -> destroy(b.getBoolean("fade"))
            FortuneWire.ANSWER -> {
                val json = FortuneWire.take(b, "json").ifEmpty { "null" }
                eval("window.__tgr&&__tgr(${b.getInt("id")},$json)") {}
            }
        }
    }

    private fun eval(js: String, done: (String?) -> Unit) {
        val w = web ?: return done(null)
        w.evaluateJavascript(js) { done(it) }
    }

    private fun fail() {
        reply(FortuneWire.FAILED)
    }

    /** Окно браузера без страницы: первое поднимает весь браузер. */
    private var spare: WebView? = null
    private fun blank(): WebView? = try {
        WebView(MutableContextWrapper(app)).apply {
            // Без ответа здесь сбой браузера, пока он ждёт без страницы, закрыл бы весь процесс.
            webViewClient = object : WebViewClient() {
                override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean {
                    if (v === spare) spare = null
                    v.destroy()
                    return true
                }
            }
        }
    } catch (_: Throwable) { null } // движок обновляется или его нет

    private fun create(number: Int, url: String, debug: Boolean, width: Int, height: Int, host: IBinder?, display: Int, color: Int) {
        // Прежний стол прощается под своим номером, новый говорит под новым.
        destroy(false)
        turn = number
        if (!isOurs(url)) return fail()
        val w = spare ?: blank() ?: return fail()
        spare = null
        web = w
        called = false
        loaded = false
        saidLoading = 0
        if (debug) WebView.setWebContentsDebuggingEnabled(true)
        w.setBackgroundColor(color)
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
            // Ещё качается: приложение ждёт дальше, а не считает стол сломанным.
            override fun onLoadResource(v: WebView, url: String) {
                val now = android.os.SystemClock.uptimeMillis()
                if (v !== web || loaded || now - saidLoading < 1000) return
                saidLoading = now
                tell(0, "load", "null")
            }
            override fun onReceivedError(v: WebView, r: WebResourceRequest, e: WebResourceError) {
                if (r.isForMainFrame && v === web) fail()
            }
            override fun onReceivedHttpError(v: WebView, r: WebResourceRequest, e: WebResourceResponse) {
                if (r.isForMainFrame && v === web) fail()
            }
            override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean {
                if (v === web) { destroy(false); fail() }
                return true
            }
        }
        if (host != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val d = app.getSystemService(android.hardware.display.DisplayManager::class.java).getDisplay(display) ?: return fail()
            val win = app.createDisplayContext(d)
            (w.context as MutableContextWrapper).baseContext = win
            val p = android.view.SurfaceControlViewHost(win, d, host)
            // До нажатия страницу не видно: грузится, но не рисуется — так быстрее.
            w.visibility = View.INVISIBLE
            p.setView(w, width, height)
            backs(w)
            pane = p
            reply(FortuneWire.PANE) { putParcelable("pane", p.surfacePackage) }
        } else if (width > 0 && height > 0) {
            // Окна ещё нет, а странице нужен настоящий размер экрана: по нему она считает стол.
            w.measure(
                View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
            )
            w.layout(0, 0, width, height)
        }
        w.loadUrl(url)
    }

    /**
     * «Назад» клавишей приходит окну, где палец, то есть сюда, а не приложению.
     *
     * На сам жест (`OnBackInvokedDispatcher`) окно НЕ подписывается: новый Android отдаёт его
     * вложенному окну с подпиской раньше, чем приложению, даже спрятанному за краем, и жест
     * пропадал на всех экранах (25.12.2026). Без подписки он приходит приложению, а оно
     * зовёт [back] страницы само.
     */
    private fun backs(w: WebView) {
        w.setOnKeyListener { _, code, e ->
            if (code != android.view.KeyEvent.KEYCODE_BACK) return@setOnKeyListener false
            if (e.action == android.view.KeyEvent.ACTION_UP && !e.isCanceled) back()
            true
        }
    }

    private fun inWindow(run: () -> Unit) {
        called = true
        if (pane != null) { web?.visibility = View.VISIBLE; return run() }
        if (act != null) return run()
        onWindow = run
    }

    fun attached(a: FortuneActivity) {
        // Страница уже стоит окном внутри приложения: второго места ей нет.
        if (pane != null) return a.finish()
        act = a
        val w = web ?: return a.finish()
        (w.parent as? ViewGroup)?.removeView(w)
        (w.context as MutableContextWrapper).baseContext = a
        a.setContentView(w, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        w.onResume()
        onWindow?.invoke()
        onWindow = null
    }

    fun detached(a: FortuneActivity) {
        if (act !== a) return
        act = null
        up = false
        val w = web ?: return
        (w.parent as? ViewGroup)?.removeView(w)
        (w.context as MutableContextWrapper).baseContext = app
    }

    private fun enter(extra: String, shot: String?) {
        val f = shot?.let(::File)
        if (f == null) return eval("$extra;TG.enter({img:\"\"})") {}
        Thread {
            val img = runCatching { Base64.encodeToString(f.readBytes(), Base64.NO_WRAP) }.getOrDefault("")
            f.delete()
            main.post { eval("$extra;TG.enter({img:\"${if (img.isEmpty()) "" else "data:image/jpeg;base64,$img"}\"})") {} }
        }.start()
    }

    private fun raise() {
        up = true
        if (pane != null) reply(FortuneWire.RAISE) { putBoolean("soft", soft) } else act?.reveal(soft)
        soft = false
        web?.requestFocus()
    }

    private fun lower(fade: Boolean) {
        onWindow = null
        up = false
        if (pane != null) reply(FortuneWire.LOWER) { putBoolean("fade", fade) } else act?.conceal(fade)
    }

    /**
     * Загрузилась — рисует себя один раз впрок, за краем экрана, и засыпает. Без этого первый
     * показ собирал весь стол с нуля целую секунду после нажатия. Видеокарта у процессов
     * общая, поэтому время выбирает приложение: пока палец не на экране.
     */
    private fun rehearse() {
        val w = web ?: return
        if (pane == null || up || called) return
        w.visibility = View.VISIBLE
        main.postDelayed({
            if (w !== web || up || called) return@postDelayed
            eval("TG.pause()") {}
            // Окно остаётся видимым: нарисованное не выбрасывается, а спящая страница кадров не просит.
        }, 300)
    }

    /** Человек уже нажал: усыплять нельзя. */
    private var called = false

    /** Страница сказала «готова»; когда последний раз говорила «качаюсь». */
    private var loaded = false
    private var saidLoading = 0L

    private fun destroy(fade: Boolean) {
        val w = web ?: return
        web = null
        val end = {
            (w.parent as? ViewGroup)?.removeView(w)
            w.removeJavascriptInterface("TGNative")
            w.destroy()
        }
        onWindow = null
        up = false
        val p = pane
        pane = null
        if (p != null) {
            reply(FortuneWire.LOWER) { putBoolean("fade", fade); putBoolean("gone", true) }
            // Приложение ещё растворяет окно: снимаем, когда его уже не видно.
            main.postDelayed({
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) p.release()
                end()
            }, if (fade) 260 else 60)
            return
        }
        val a = act
        if (a == null) end() else a.conceal(fade, end)
    }

    /** «Назад»: сперва закрыть то, что открыто поверх стола, а со стола — уйти с экрана. */
    fun back() {
        if (web == null) return
        eval("TG.back()") { if (it != "true") tell(0, "close", "null") }
    }

    private fun tell(id: Int, name: String, json: String) {
        reply(FortuneWire.CALL) {
            putInt("id", id)
            putString("name", name)
            FortuneWire.put(app, this, "data", json)
        }
    }

    /** Просьбы страницы. Ответ возвращается туда же под своим номером. */
    private class Bridge(private val w: WebView) {
        @JavascriptInterface
        fun call(id: Int, name: String, json: String) {
            main.post {
                if (w !== web) return@post
                // Показ и спуск — сразу здесь, без похода в приложение: ни кадра зазора.
                if (name == "ready") loaded = true
                if (name == "shown") raise()
                if (name == "chest") lower(false)
                tell(id, name, json)
            }
        }
    }
}

/** Держит процесс стола живым и принимает просьбы приложения. */
class FortuneRoom : Service() {
    override fun onCreate() {
        super.onCreate()
        FortuneWire.keepCrash(applicationContext)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            // Папка браузера у каждого процесса своя: иначе система роняет второй.
            runCatching { WebView.setDataDirectorySuffix("fortune") }
        }
    }

    private val inbox by lazy {
        Messenger(object : Handler(Looper.getMainLooper()) {
            override fun handleMessage(m: Message) = FortuneStage.handle(this@FortuneRoom, m)
        })
    }

    override fun onBind(intent: Intent): IBinder = inbox.binder
}

/** Окно стола: прозрачное и ненажимаемое, пока страница сама не скажет «на экране». */
class FortuneActivity : Activity() {
    override fun onCreate(saved: Bundle?) {
        super.onCreate(null)
        // Систему попросили вернуть окно, а страницы уже нет.
        if (saved != null || !FortuneStage.alive) return finish()
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        see(0f)
        FortuneStage.attached(this)
    }

    /** Непрозрачность целого окна: страница под ней рисует как видимая. */
    private fun see(alpha: Float) {
        val hidden = WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
        window.attributes = window.attributes.apply {
            this.alpha = alpha
            flags = if (alpha == 0f) flags or hidden else flags and hidden.inv()
        }
    }

    private var fading: android.animation.ValueAnimator? = null

    private fun fade(from: Float, to: Float, ms: Long, end: () -> Unit = {}) {
        fading?.cancel()
        fading = android.animation.ValueAnimator.ofFloat(from, to).apply {
            duration = ms
            addUpdateListener { see(maxOf(0.004f, it.animatedValue as Float)) }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(a: android.animation.Animator) = end()
            })
            start()
        }
    }

    fun reveal(soft: Boolean) {
        // Кнопки навигации поверх стола закрывали бы нарисованные кнопки.
        WindowInsetsControllerCompat(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            isAppearanceLightStatusBars = false
            hide(WindowInsetsCompat.Type.navigationBars())
        }
        if (soft) fade(0f, 1f, 240) else { fading?.cancel(); see(1f) }
    }

    fun conceal(fade: Boolean, end: () -> Unit = {}) {
        val done = {
            end()
            if (!isFinishing) finish()
            @Suppress("DEPRECATION") overridePendingTransition(0, 0)
        }
        if (fade && window.attributes.alpha > 0f) fade(window.attributes.alpha, 0f, 200, done) else done()
    }

    @Deprecated("Назад разбирает страница")
    @Suppress("DEPRECATION", "MissingSuperCall")
    override fun onBackPressed() = FortuneStage.back()

    override fun onDestroy() {
        FortuneStage.detached(this)
        super.onDestroy()
    }
}
