package com.togetherly.love.fortune

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.view.PixelCopy
import android.view.SurfaceControlViewHost
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Дверь к столу гадания со стороны приложения: канал `love_app/fortune` для Dart и связь с
 * процессом стола ([FortuneRoom]). Сам браузер в этом процессе не появляется.
 */
class FortuneDoor(messenger: BinaryMessenger, private val activity: () -> Activity?) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "love_app/fortune"
        private const val AWAY = 20_000f

        /** Сборка для замеров: в журнал идут отметки «СТОЛ», страницу видно отладчику. */
        val MEASURE = com.togetherly.love.BuildConfig.BUILD_TYPE != "release"
        fun mark(what: String) { if (MEASURE) android.util.Log.i("СТОЛ", what) }
    }

    private val channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private var room: Messenger? = null
    private var link: ServiceConnection? = null
    private var made = false

    /**
     * Номер захода. Стол заводится заново, пока прежний ещё прощается: его последние слова
     * приходят уже к новому и сняли бы новое окно (26.12.2026, гадание закрывалось с ошибкой).
     * Слова с чужим номером отбрасываются.
     */
    private var turn = 0

    /** Страница заведена внутри нашего окна. Без него показывать её нечем, отдельное окно не годится. */
    private var inside = false

    /** Окно страницы внутри нашего: Android 12 и новее. */
    private var pane: SurfaceView? = null
    private var fading: android.animation.ValueAnimator? = null

    /** Просьбы, пришедшие раньше, чем поднялся процесс стола. */
    private val early = ArrayDeque<(Messenger) -> Unit>()
    private var evals = 0
    private val waits = HashMap<Int, MethodChannel.Result>()

    /** Какая страница сейчас заведена и просил ли её уже Dart. */
    private var url: String? = null
    private var claimed = false
    private val unheard = ArrayDeque<() -> Unit>()

    /**
     * Приложение только запускается, а человек гадает: стол готовится сразу, вместе с ним.
     * Адрес страницы Dart оставил с прошлого раза (`fortune_warm`). К появлению главной стол
     * обычно готов, и нажавший «Погадать» с порога его не ждёт (25.12.2026).
     */
    fun ahead(act: Activity) {
        val am = act.getSystemService(android.app.ActivityManager::class.java)
        if (am.isLowRamDevice || made) return
        val page = act.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString("flutter.fortune_warm", null)
        if (page.isNullOrEmpty() || !FortuneStage.isOurs(page) || !bind(act)) return
        mark("процесс")
        tell(FortuneWire.STOKE)
        // Окно страницы вставляется в наше, а наше появится чуть позже.
        act.window.decorView.post {
            if (!made && activity() === act) create(act, page, MEASURE)
        }
        // Dart за ним не пришёл: вышли из аккаунта или гадание закрыли.
        main.postDelayed({ if (made && !claimed) destroy(false) }, 25_000)
    }

    private fun create(act: Activity, page: String, debug: Boolean, color: Int = FortuneStage.CLOTH) {
        val d = act.window.decorView
        made = true
        url = page
        turn++
        // Прежняя страница на свои вопросы уже не ответит.
        waits.values.forEach { it.success(null) }
        waits.clear()
        val v = hang(act)
        inside = v != null
        tell(FortuneWire.CREATE) {
            putInt("turn", turn)
            if (v != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                putBinder("host", v.hostToken)
                putInt("display", v.display?.displayId ?: 0)
            }
            putString("url", page)
            putBoolean("debug", debug)
            putInt("w", d.width)
            putInt("h", d.height)
            putInt("color", color)
        }
    }

    /** Dart ещё не слушает — слова страницы подождут его. */
    private fun say(run: () -> Unit) {
        if (claimed) run() else unheard.addLast(run)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val act = activity() ?: return result.success(false)
        when (call.method) {
            "create" -> {
                val page = call.argument<String>("url")
                if (!FortuneStage.isOurs(page) || !bind(act)) return result.success(false)
                val same = made && page == url
                if (!same) {
                    unheard.clear()
                    // Цвет приходит из Dart целым без знака и в Int не влезает.
                    val color = call.argument<Number>("color")?.toLong()?.toInt() ?: FortuneStage.CLOTH
                    create(act, page!!, call.argument<Boolean>("debug") == true, color)
                }
                claimed = true
                while (unheard.isNotEmpty()) unheard.removeFirst()()
                result.success(true)
                report(act.applicationContext)
            }
            "eval" -> {
                if (!made) return result.success(null)
                val id = ++evals
                waits[id] = result
                tell(FortuneWire.EVAL) { putInt("id", id); FortuneWire.put(act, this, "js", call.arguments as String) }
            }
            "enter" -> {
                if (!whole()) return result.success(false)
                snapshot(act) { shot ->
                    // Пока снимали экран, стол могли закрыть.
                    if (!whole()) return@snapshot result.success(false)
                    tell(FortuneWire.ENTER) { putString("extra", call.arguments as? String ?: ""); putString("shot", shot) }
                    open(act)
                    result.success(true)
                }
            }
            "now" -> {
                mark("вход")
                if (!whole()) return result.success(false)
                tell(FortuneWire.NOW) { putString("extra", call.arguments as? String ?: "") }
                open(act)
                result.success(true)
            }
            "show" -> {
                if (!whole()) return result.success(false)
                tell(FortuneWire.SHOW)
                open(act)
                result.success(true)
            }
            "hide" -> { tell(FortuneWire.HIDE) { putBoolean("fade", call.arguments == true) }; result.success(true) }
            "rehearse" -> { tell(FortuneWire.REHEARSE); result.success(true) }
            "pause" -> { tell(FortuneWire.PAUSE); result.success(true) }
            "resume" -> { tell(FortuneWire.RESUME); result.success(true) }
            // Наготове страница и так без окна: прятать нечего.
            "park" -> result.success(true)
            "destroy" -> { destroy(call.arguments == true); result.success(true) }
            else -> result.notImplemented()
        }
    }

    /** Место под окно страницы: поверх всего, пока не показано — его нет. */
    private fun hang(act: Activity): SurfaceView? {
        unhang()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val root = act.findViewById<ViewGroup>(android.R.id.content) ?: return null
        val v = SurfaceView(act)
        v.setZOrderOnTop(true)
        // Поверхность готова заранее, но стоит за краем: и не видно, и палец мимо.
        v.translationX = AWAY
        root.addView(v, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        if (v.hostToken == null) { root.removeView(v); return null }
        pane = v
        return v
    }

    private fun unhang() {
        fading?.cancel()
        pane?.let { (it.parent as? ViewGroup)?.removeView(it) }
        pane = null
    }

    private fun fade(v: SurfaceView, to: Float, ms: Long, end: () -> Unit = {}) {
        fading?.cancel()
        fading = android.animation.ValueAnimator.ofFloat(v.alpha, to).apply {
            duration = ms
            addUpdateListener { v.alpha = it.animatedValue as Float }
            addListener(object : android.animation.AnimatorListenerAdapter() {
                override fun onAnimationEnd(a: android.animation.Animator) = end()
            })
            start()
        }
    }

    private fun raise(soft: Boolean) {
        val v = pane ?: return
        v.alpha = if (soft) 0f else 1f
        v.translationX = 0f
        v.requestFocus()
        if (soft) fade(v, 1f, 220)
        tell(FortuneWire.SEEN)
    }

    private fun lower(fade: Boolean, gone: Boolean) {
        val v = pane ?: return
        val end = {
            v.translationX = AWAY
            v.clearFocus()
            if (gone && v === pane) unhang()
            surface(activity()?.findViewById(android.R.id.content))?.let { (it.parent as? View)?.requestFocus() }
            Unit
        }
        if (fade && v.translationX == 0f) fade(v, 0f, 200, end) else end()
    }

    /** Стол заведён, и показать его есть где. Иначе Dart заведёт новый. */
    private fun whole(): Boolean {
        if (made && inside && pane == null) made = false
        return made
    }

    /** Отдельное окно — только странице, которая заведена без нашего: Android до 12. */
    private fun open(act: Activity) {
        if (inside) return
        act.startActivity(Intent(act, FortuneActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION))
    }

    /** Прошлый стол упал: о падении в чужом процессе трекер ошибок сам не узнаёт. */
    private fun report(app: Context) = work.execute {
        val text = FortuneWire.takeCrash(app) ?: return@execute
        main.post { channel.invokeMethod("crashed", text) }
    }

    private fun tell(what: Int, fill: android.os.Bundle.() -> Unit = {}) {
        val r = room
        if (r != null) { FortuneWire.send(r, what, replyTo = inbox, fill = fill); return }
        if (link != null) early.addLast { FortuneWire.send(it, what, replyTo = inbox, fill = fill) }
    }

    private fun bind(act: Activity): Boolean {
        if (link != null) return true
        val app = act.applicationContext
        if (WebView.getCurrentWebViewPackage() == null && Build.VERSION.SDK_INT >= 26) return false
        val l = object : ServiceConnection {
            override fun onServiceConnected(n: ComponentName, b: IBinder) {
                val r = Messenger(b)
                room = r
                FortuneWire.send(r, FortuneWire.HELLO, replyTo = inbox)
                while (early.isNotEmpty()) early.removeFirst()(r)
            }
            // Система закрыла процесс стола: память или сбой браузера.
            override fun onServiceDisconnected(n: ComponentName) = lost(app)
            override fun onBindingDied(n: ComponentName) = lost(app)
        }
        val flags = Context.BIND_AUTO_CREATE
        if (!runCatching { app.bindService(Intent(app, FortuneRoom::class.java), l, flags) }.getOrDefault(false)) return false
        link = l
        work.execute { FortuneWire.clean(app) }
        return true
    }

    private fun lost(app: Context) {
        unbind(app)
        val was = made
        made = false
        url = null
        if (was) channel.invokeMethod("failed", null)
    }

    private fun unbind(app: Context) {
        link?.let { runCatching { app.unbindService(it) } }
        link = null
        room = null
        early.clear()
        unhang()
        waits.values.forEach { it.success(null) }
        waits.clear()
    }

    /** Экран сундука картинкой — странице, она закрутит его в шар. */
    private fun snapshot(act: Activity, done: (String?) -> Unit) {
        val s = surface(act.findViewById(android.R.id.content))
        if (s == null || s.width <= 0 || !s.holder.surface.isValid) return done(null)
        val k = minOf(1f, 900f / s.width)
        val bmp = Bitmap.createBitmap((s.width * k).toInt(), (s.height * k).toInt(), Bitmap.Config.ARGB_8888)
        try {
            PixelCopy.request(s, bmp, { ok ->
                if (ok != PixelCopy.SUCCESS) return@request done(null)
                work.execute {
                    val f = FortuneWire.file(act, "jpg")
                    val saved = runCatching { f.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 88, it) } }.getOrDefault(false)
                    bmp.recycle()
                    main.post { done(if (saved) f.path else null) }
                }
            }, main)
        } catch (_: IllegalArgumentException) {
            done(null)
        }
    }

    private fun surface(v: View?): SurfaceView? {
        if (v is SurfaceView) return if (v === pane) null else v
        if (v is ViewGroup) for (i in 0 until v.childCount) surface(v.getChildAt(i))?.let { return it }
        return null
    }

    fun destroy(fade: Boolean) {
        made = false
        url = null
        claimed = false
        unheard.clear()
        tell(FortuneWire.DESTROY) { putBoolean("fade", fade) }
        // Стол больше не нужен — отпускаем и процесс, система заберёт память.
        val l = link ?: return
        main.postDelayed({ if (link === l && !made) activity()?.applicationContext?.let(::unbind) }, 400)
    }

    /** Приложение закрывается. */
    fun close(app: Context) {
        made = false
        tell(FortuneWire.DESTROY)
        unbind(app)
        work.shutdown()
    }

    private val inbox = Messenger(object : Handler(Looper.getMainLooper()) {
        override fun handleMessage(m: Message) {
            val b = m.data
            if (m.what != FortuneWire.RESULT && b.getInt("turn") != turn) return
            when (m.what) {
                FortuneWire.RESULT -> waits.remove(b.getInt("id"))?.success(FortuneWire.take(b, "r").ifEmpty { null })
                FortuneWire.PANE -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    b.classLoader = SurfaceControlViewHost.SurfacePackage::class.java.classLoader
                    @Suppress("DEPRECATION")
                    b.getParcelable<SurfaceControlViewHost.SurfacePackage>("pane")?.let { pane?.setChildSurfacePackage(it) }
                }
                FortuneWire.RAISE -> raise(b.getBoolean("soft"))
                FortuneWire.LOWER -> lower(b.getBoolean("fade"), b.getBoolean("gone"))
                FortuneWire.FAILED -> {
                    made = false
                    // Ответа на прежние просьбы уже не будет.
                    waits.values.forEach { it.success(null) }
                    waits.clear()
                    say { channel.invokeMethod("failed", null) }
                }
                FortuneWire.CALL -> {
                    val id = b.getInt("id")
                    fun back(json: String) = tell(FortuneWire.ANSWER) {
                        putInt("id", id)
                        activity()?.let { FortuneWire.put(it, this, "json", json) }
                    }
                    val name = b.getString("name")
                    if (name == "ready" || name == "shown") mark(name)
                    val data = FortuneWire.take(b, "data")
                    say {
                    channel.invokeMethod(
                        "call",
                        mapOf("name" to name, "data" to data),
                        object : MethodChannel.Result {
                            override fun success(r: Any?) { if (id > 0) back((r as? String) ?: "null") }
                            override fun error(c: String, t: String?, d: Any?) { if (id > 0) back("null") }
                            override fun notImplemented() { if (id > 0) back("null") }
                        },
                    )
                    }
                }
            }
        }
    })
}
