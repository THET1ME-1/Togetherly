package com.togetherly.love

import com.togetherly.love.fortune.FortuneDoor
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.util.Log
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.plugin.common.MethodChannel
import com.togetherly.love.restore.RestoreKeyBridge
import java.lang.ref.WeakReference

class MainActivity : FlutterActivity() {

    // «Поделиться → Togetherly»: текст со ссылкой на товар.
    //
    // Плагина здесь нет намеренно: receive_sharing_intent 1.9 собран под
    // старый Kotlin-DSL Gradle и валит сборку на `kotlin()` в своём
    // build.gradle. Приём ACTION_SEND — двадцать строк, дешевле держать своими.
    //
    // Текст запоминается до того, как Flutter поднимет канал: на холодном
    // старте `configureFlutterEngine` случается позже, чем приходит интент,
    // и без буфера ссылка терялась бы.
    private var pendingSharedText: String? = null
    private var sharedTextChannel: MethodChannel? = null

    // Dynamically-registered receiver for ACTION_USER_PRESENT.
    //
    // On Android 8.0+ implicit broadcasts declared in the manifest are NOT
    // delivered, so the manifest entry for PhotoDayRotationReceiver cannot
    // receive USER_PRESENT on any modern device.  Registering here at runtime
    // solves this: the receiver lives as long as the app process is alive,
    // which covers the common case (user just used the app, locks phone,
    // unlocks → photo changes immediately).  When the process is killed the
    // 15-min AlarmManager fallback takes over.
    //
    // We register on first onStart and unregister only in onDestroy so the
    // receiver stays active even while the activity is in the back-stack.
    private var userPresentReceiver: BroadcastReceiver? = null

    /** Вторая копия рядом с живой: отдаёт ей просьбу и закрывается. */
    private var extra = false

    /** Поднять эту копию на экран. false — её окно внутри чужого приложения, поднять нельзя. */
    private fun comeForward(): Boolean = mainTasks().firstOrNull { it.first == taskId }?.let {
        runCatching { it.second.moveToFront() }.isSuccess
    } ?: false

    /** Карточки приложения в «недавних»: номер и сама карточка. */
    private fun mainTasks(): List<Pair<Int, ActivityManager.AppTask>> =
        getSystemService(ActivityManager::class.java).appTasks.mapNotNull { t ->
            val info = runCatching { t.taskInfo }.getOrNull() ?: return@mapNotNull null
            val name = info.baseIntent.component?.className ?: return@mapNotNull null
            if (name != MainActivity::class.java.name && name.removePrefix(packageName) !in ICON_ALIASES.values) return@mapNotNull null
            @Suppress("DEPRECATION")
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info.taskId else info.persistentId) to t
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Установщик и часть оболочек открывают приложение новым окном рядом с живым, а оба окна
        // живут в одном процессе и делят стол гадания, связь и базу (26.12.2026). Остаётся первое.
        val first = alive.get()?.takeIf { it !== this && !it.isFinishing && !it.isDestroyed }
        extra = first != null && first.comeForward()
        if (!extra) {
            first?.finish()
            alive = WeakReference(this)
        }
        super.onCreate(savedInstanceState)
        if (extra) {
            first?.onNewIntent(intent)
            if (isTaskRoot) finishAndRemoveTask() else finish()
            @Suppress("DEPRECATION") overridePendingTransition(0, 0)
            return
        }
        // Карточка прежнего, уже закрытого запуска: в «недавних» было бы два Togetherly.
        mainTasks().forEach { (id, task) -> if (id != taskId) runCatching { task.finishAndRemoveTask() } }
        WindowCompat.setDecorFitsSystemWindows(window, false)
        takeSharedText(intent)
        // Пересоздание активности (поворот, тема) приносит тот же интент, и пуш
        // открыл бы Wallet второй раз.
        if (savedInstanceState == null) {
            openWalletFromPush(intent)
            ReelsInviteBridge.fromIntent(intent, warm = false)
        }
    }

    // Приложение уже живёт в фоне: система переиспользует активность и шлёт
    // новый интент сюда, а не в onCreate.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        takeSharedText(intent)
        openWalletFromPush(intent)
        ReelsInviteBridge.fromIntent(intent, warm = true)
        pendingSharedText?.let { text ->
            sharedTextChannel?.invokeMethod("shared", text)
            pendingSharedText = null
        }
    }

    // Касание по пушу «Togetherly Wallet вышел» (рассылает
    // `pocketbase/wallet_release.py`). Данные FCM приходят в интент лаунчера
    // дополнениями: `kind`, `package`, `url`. Wallet стоит — открываем его,
    // нет — страницу в магазине.
    private fun openWalletFromPush(intent: Intent?) {
        if (intent == null || intent.getStringExtra("kind") != "wallet") return
        val pkg = intent.getStringExtra("package") ?: "com.togetherly.money"
        val url = intent.getStringExtra("url")
        intent.removeExtra("kind")
        if (launchPackage(pkg)) return
        if (url.isNullOrBlank()) return
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            Log.w("MainActivity", "магазин для Wallet не открылся: ${e.message}")
        }
    }

    // Запуск чужого приложения по имени пакета. false — его нет на телефоне
    // или у него нет экрана запуска.
    private fun launchPackage(pkg: String): Boolean {
        val launch = packageManager.getLaunchIntentForPackage(pkg) ?: return false
        return try {
            startActivity(launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun takeSharedText(intent: Intent?) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        if (intent.type != "text/plain") return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return
        if (text.isNotBlank()) pendingSharedText = text
    }

    override fun onStart() {
        super.onStart()
        RoomPip.started = true
        PushArrivedBridge.onScreen = true
        if (userPresentReceiver == null) {
            userPresentReceiver = PhotoDayRotationReceiver()
            val filter = IntentFilter(Intent.ACTION_USER_PRESENT)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(userPresentReceiver, filter, RECEIVER_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                registerReceiver(userPresentReceiver, filter)
            }
        }
    }

    override fun onStop() {
        RoomPip.started = false
        PushArrivedBridge.onScreen = false
        super.onStop()
    }

    // Фильм из комнаты остаётся окошком поверх других приложений (RoomPip.kt).
    // Сами открываем чужой экран (выбор файла, ссылка) — это не уход «домой».
    @Suppress("DEPRECATION")
    override fun startActivityForResult(intent: Intent, requestCode: Int, options: Bundle?) {
        RoomPip.outgoing()
        super.startActivityForResult(intent, requestCode, options)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        RoomPip.leaving(this)
    }

    override fun onPictureInPictureModeChanged(inWindow: Boolean, config: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(inWindow, config)
        // Человек в другом приложении: сообщения партнёра снова баннером.
        // Закрыли окошко крестиком — система сперва гасит экран (onStop) и лишь
        // потом зовёт сюда: приложение при этом не на экране.
        PushArrivedBridge.onScreen = !inWindow && RoomPip.started
        RoomPip.changed(this, inWindow)
    }

    private var fortune: FortuneDoor? = null

    override fun onDestroy() {
        fortune?.close(applicationContext)
        fortune = null
        // Мосты общие на процесс: если их уже занял новый экран, снимать нельзя.
        if (alive.get() === this) {
            ReelsInviteBridge.detach()
            RoomPip.detach(this)
            PushArrivedBridge.detach()
            // Показ места: движок Dart гибнет с активностью, служба без него не
            // нужна. Поворот экрана активность пересоздаёт — его пропускаем.
            if (!isChangingConfigurations) com.togetherly.love.location.PairLocationBridge.detach()
        }
        userPresentReceiver?.let {
            try { unregisterReceiver(it) } catch (_: Exception) {}
        }
        userPresentReceiver = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        if (extra) return
        super.configureFlutterEngine(flutterEngine)
        ReelsInviteBridge.attach(flutterEngine.dartExecutor.binaryMessenger)
        PushArrivedBridge.attach(flutterEngine.dartExecutor.binaryMessenger)
        RoomPip.attach(flutterEngine.dartExecutor.binaryMessenger, this)
        // Показ места партнёру своей службой с режимом покоя (location/).
        com.togetherly.love.location.PairLocationBridge.attach(flutterEngine.dartExecutor.binaryMessenger, this)
        // Уведомления «А»: свои уведомления Dart рисует тем же видом, что пуш.
        com.togetherly.love.notif.NotifChannel.attach(flutterEngine.dartExecutor.binaryMessenger, this)

        sharedTextChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/shared_text"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Первый кадр Flutter забирает то, что пришло до его старта.
                    "consumePending" -> {
                        result.success(pendingSharedText)
                        pendingSharedText = null
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Сохранение медиа воспоминаний в галерею с датой и местом записи
        // (GallerySaver.kt). Папка одна — Pictures/Togetherly.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            GallerySaver.CHANNEL
        ).setMethodCallHandler(GallerySaver(applicationContext))

        // Файл из чата — открыть системным приложением (ChatFileOpener.kt).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ChatFileOpener.CHANNEL
        ).setMethodCallHandler(ChatFileOpener { if (isFinishing || isDestroyed) null else this })

        // Кусок песни к воспоминанию и подарку «Песня» (SoundClipper.kt)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SoundClipChannel.CHANNEL
        ).setMethodCallHandler(SoundClipChannel())

        // Видна ли клавиатура (KeyboardInsetGuard в Dart): после возврата в
        // приложение Flutter бывает держит место под клавиатуру, которой нет.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/keyboard"
        ).setMethodCallHandler { call, result ->
            if (call.method == "visible") {
                result.success(
                    ViewCompat.getRootWindowInsets(window.decorView)
                        ?.isVisible(WindowInsetsCompat.Type.ime())
                )
            } else {
                result.notImplemented()
            }
        }

        // Стол гадания: свой процесс и своё окно (fortune/).
        fortune = FortuneDoor(flutterEngine.dartExecutor.binaryMessenger) {
            if (isFinishing || isDestroyed) null else this
        }.also { it.ahead(this) }

        // Браузер рекламы и гадания поднимается заранее и по частям (WebStart.kt).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WebStart.CHANNEL
        ).setMethodCallHandler(WebStart(applicationContext))

        // Вибрация стикеров Ту с силой (FxHaptics.kt).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FxHaptics.CHANNEL
        ).setMethodCallHandler(FxHaptics(applicationContext))

        // Возраст из Google Play (AgeSignalsBridge.kt): окну Play нужна живая
        // активность, поэтому канал живёт здесь, а не в фоновом движке.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AgeSignalsBridge.CHANNEL
        ).setMethodCallHandler(AgeSignalsBridge { if (isFinishing || isDestroyed) null else this })

        // Ключ восстановления входа (restore/): на новом телефоне после переноса
        // данных приложение входит само. Требование Google Play с 01.04.2027.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            RestoreKeyBridge.CHANNEL
        ).setMethodCallHandler(RestoreKeyBridge(applicationContext) { if (isFinishing || isDestroyed) null else this })

        // Часовой пояс телефона по имени города (`Europe/Kyiv`): по нему сервер
        // шлёт напоминания «Наших дат» в 9:00 по часам человека, и перевод
        // часов не сдвигает их на час (TOG-61). Смещения `+03:00` для этого мало.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/time_zone"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "name" -> result.success(java.util.TimeZone.getDefault().id)
                else -> result.notImplemented()
            }
        }

        // Запись номеров фото-виджетов для фонового Dart: виджеты, стоявшие
        // до обновления, ещё не успели записать себя сами.
        WidgetIdRegistry.refresh(applicationContext)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/widgets"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // Запасное обновление виджетов раз в 15 минут: приложение
                // ставит его, когда уходит с экрана, и снимает, когда вернулось.
                "scheduleWidgetTick" -> {
                    WidgetRefreshTick.schedule(applicationContext)
                    result.success(true)
                }

                "cancelWidgetTick" -> {
                    WidgetRefreshTick.cancel(applicationContext)
                    result.success(true)
                }

                // Лончер Xiaomi (MIUI, HyperOS) отвечает «умею ставить
                // виджеты», но без разрешения «Ярлыки на рабочем столе» молча
                // ничего не ставит (обращения 25.11.2026). Лист-подсказка
                // показывает таким телефонам кнопку на это разрешение.
                "isXiaomiLauncher" -> {
                    val maker = Build.MANUFACTURER.lowercase()
                    result.success(maker == "xiaomi" || maker == "redmi" || maker == "poco")
                }

                // Окно разрешений приложения: у Xiaomi своё, где лежат
                // «Ярлыки на рабочем столе», у остальных — карточка приложения.
                "openWidgetPermission" -> {
                    val xiaomi = Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                        setClassName(
                            "com.miui.securitycenter",
                            "com.miui.permcenter.permissions.PermissionsEditorActivity",
                        )
                        putExtra("extra_pkgname", packageName)
                    }
                    val details = Intent(
                        android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    )
                    val opened = listOf(xiaomi, details).firstOrNull { intent ->
                        try {
                            startActivity(intent)
                            true
                        } catch (e: Exception) {
                            false
                        }
                    }
                    result.success(opened != null)
                }

                // Кнопка «Добавить на виджет» в галерее рисунков: система сама
                // спросит, куда положить, и откроет выбор холста
                // (`CanvasPickActivity`) — там нужный уже отмечен.
                "pinCanvasWidget" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    if (!manager.isRequestPinAppWidgetSupported) {
                        result.success(false)
                    } else {
                        val size = call.argument<String>("size") ?: "2x3"
                        val provider = when (size) {
                            "2x2" -> CanvasWidget2x2Provider::class.java
                            "4x4" -> CanvasWidget4x4Provider::class.java
                            else -> CanvasWidget2x3Provider::class.java
                        }
                        result.success(
                            manager.requestPinAppWidget(
                                ComponentName(this, provider),
                                null,
                                null,
                            )
                        )
                    }
                }

                "getPhotoDayWidgetIds" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    val legacy = manager.getAppWidgetIds(
                        ComponentName(this, PhotoDayWidgetProvider::class.java)
                    ).toList()
                    val selfIds = manager.getAppWidgetIds(
                        ComponentName(this, SelfPhotoWidgetProvider::class.java)
                    ).toList()
                    val partnerIds = manager.getAppWidgetIds(
                        ComponentName(this, PartnerPhotoWidgetProvider::class.java)
                    ).toList()
                    result.success((legacy + selfIds + partnerIds).distinct())
                }

                "getSelfPhotoWidgetIds" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    val component = ComponentName(this, SelfPhotoWidgetProvider::class.java)
                    result.success(manager.getAppWidgetIds(component).toList())
                }

                "getPartnerPhotoWidgetIds" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    val component = ComponentName(this, PartnerPhotoWidgetProvider::class.java)
                    result.success(manager.getAppWidgetIds(component).toList())
                }

                "getPhotoGridWidgetIds" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    val component = ComponentName(this, PhotoGridWidgetProvider::class.java)
                    result.success(manager.getAppWidgetIds(component).toList())
                }

                "updatePhotoDayCarousel" -> {
                    val widgetId = call.argument<Int>("widgetId")
                    val paths = call.argument<List<String>>("paths")
                    // Flutter computes the display index; use it so native receiver
                    // continues advancing from the correct position.
                    val currentIndex = call.argument<Int>("currentIndex") ?: 0

                    if (widgetId != null && paths != null) {
                        val prefs = getSharedPreferences("HomeWidgetPreferences", android.content.Context.MODE_PRIVATE)
                        val storedIndex = prefs.getInt("photo_day_widget_${widgetId}_current_index", -1)
                        val editor = prefs.edit()
                            .putString(
                                "photo_day_widget_${widgetId}_paths",
                                org.json.JSONArray(paths).toString()
                            )
                            .putInt("photo_day_widget_${widgetId}_current_index", currentIndex)

                        // Only update last_update when Flutter actually advanced the index.
                        // For "unlock" mode Flutter always sends the unchanged storedIndex —
                        // writing last_update = now on every sync would prevent the 15-min
                        // alarm fallback from ever firing and the photo would never change.
                        if (currentIndex != storedIndex) {
                            editor.putLong("photo_day_widget_${widgetId}_last_update", System.currentTimeMillis())
                        }
                        editor.apply()

                        PhotoDayWidgetProvider.scheduleRotationAlarm(this)
                        result.success(true)
                    } else {
                        result.error("INVALID_ARGS", "Missing widgetId or paths", null)
                    }
                }

                // Стереть всё, что виджеты знают о прошлом человеке.
                //
                // Данные виджетов лежат в общем хранилище устройства
                // (HomeWidgetPreferences), а не внутри аккаунта, и привязки
                // «этот виджет — эта пара» тоже. У человека с двумя аккаунтами
                // виджет свежей пары показал фото из прежней: «почему на
                // аккаунте где Настя не присылала ни одного фото, стоит фотка
                // Вики из совсем другого аккаунта» (14.08.2026). После очистки
                // рассылаем обновление всем провайдерам, чтобы на столе не
                // осталось нарисованного кадра.
                "wipeWidgetData" -> {
                    getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
                        .edit().clear().apply()
                    val awm = AppWidgetManager.getInstance(this)
                    awm.installedProviders
                        .filter { it.provider.packageName == packageName }
                        .forEach { info ->
                            val ids = awm.getAppWidgetIds(info.provider)
                            if (ids.isNotEmpty()) {
                                sendBroadcast(
                                    Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE).apply {
                                        component = info.provider
                                        putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                                    }
                                )
                            }
                        }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        // Виджеты, которые в списке телефона видны не всем («Карта дня»: только у
        // тех, кому открыто гадание). Принимаем лишь свои имена.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "love_app/widget_switch").setMethodCallHandler { call, result ->
            val names = call.argument<List<String>>("names").orEmpty().filter { it.startsWith("DayCardWidget") }
            val on = call.argument<Boolean>("on") == true
            if (call.method != "enable") return@setMethodCallHandler result.notImplemented()
            try {
                val state = if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                for (name in names) {
                    val component = ComponentName(packageName, "com.togetherly.love.$name")
                    if (packageManager.getComponentEnabledSetting(component) != state) {
                        packageManager.setComponentEnabledSetting(component, state, PackageManager.DONT_KILL_APP)
                    }
                }
                result.success(true)
            } catch (e: Exception) {
                result.success(false)
            }
        }

        // ── Кастомизация launcher-иконки через activity-alias ──
        // (продолжение ниже; здесь же живёт опрос состояния)
        // Включает выбранный alias и гасит остальные. DONT_KILL_APP — чтобы по
        // возможности не убивать процесс при смене (поведение зависит от лаунчера).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "app_icon"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setIcon" -> {
                    val id = call.argument<String>("id")
                    if (id == null || !ICON_ALIASES.containsKey(id)) {
                        result.error("INVALID_ARGS", "Unknown icon id: $id", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val pm = packageManager
                        for ((aliasId, suffix) in ICON_ALIASES) {
                            val component = ComponentName(packageName, "$packageName$suffix")
                            val state = if (aliasId == id)
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                            else
                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                            pm.setComponentEnabledSetting(
                                component, state, PackageManager.DONT_KILL_APP
                            )
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SET_ICON_FAILED", e.message, null)
                    }
                }

                // Какие alias система считает включёнными ПРЯМО СЕЙЧАС.
                //
                // Нужно, чтобы поймать два ярлыка на рабочем столе: выбранную
                // иконку приложение включает явно, и это переживает обновление,
                // а новый `.IconDefault` приезжает включённым из манифеста —
                // включённых становится два («обновил, стало два», 16.08.2026).
                // Состояние DEFAULT означает «как в манифесте», поэтому его
                // разбираем по нашей же карте: включён там только дефолтный.
                "enabledIcons" -> {
                    try {
                        val pm = packageManager
                        val on = mutableListOf<String>()
                        for ((aliasId, suffix) in ICON_ALIASES) {
                            val component = ComponentName(packageName, "$packageName$suffix")
                            val state = pm.getComponentEnabledSetting(component)
                            val enabled = when (state) {
                                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                                PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
                                else -> aliasId == DEFAULT_ICON_ID
                            }
                            if (enabled) on.add(aliasId)
                        }
                        result.success(on)
                    } catch (e: Exception) {
                        result.error("ENABLED_ICONS_FAILED", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }

        // ── Целость установки ──
        // Приложение из Play приезжает базовым APK плюс докачиваемыми частями
        // под экран и архитектуру. Утилиты переноса на новый телефон, клоны в
        // «двойном пространстве» и APK, вытащенный из чужого телефона, копируют
        // только базовую часть. В таком состоянии библиотека Play Core рисует
        // собственное английское окно «Something went wrong» и закрывает
        // приложение — человек остаётся ни с чем и пишет в поддержку.
        //
        // Спросить об этом Play Core нельзя: он отвечает тем самым окном.
        // Поэтому проверяем сами, ровно по тем же двум признакам, что и он —
        // просит ли манифест докачиваемые части и лежат ли они на устройстве.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/install"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasMissingSplits" -> result.success(hasMissingSplits())
                // Кнопка Togetherly Wallet на главной (`WalletTeaser.open`).
                "launchPackage" -> result.success(
                    launchPackage(call.argument<String>("package") ?: "com.togetherly.money")
                )
                else -> result.notImplemented()
            }
        }

        // ── Экран не гаснет, пока идёт видео ──
        // Смотреть фильм — для системы бездействие, и экран гас по своему
        // таймеру (жалоба 12.10.2026, Xiaomi). Флаг окна действует, только
        // пока приложение на экране, и разрешений не просит. Кто и когда его
        // ставит, решает Dart (`ScreenAwake`).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/screen_awake"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    runOnUiThread {
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // ── Пуши FCM ──
        // Токен в профиль пишет Dart (у него сессия PocketBase), а спрашивает
        // его отсюда. Плагин firebase_messaging не подключаем намеренно: на iOS
        // он перехватывает делегата APNs, где уже работает свой путь.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "love_app/fcm"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // Есть ли на телефоне сервисы Google. Где их нет (кастомные
                // прошивки), пушей не будет вовсе и остаётся foreground-сервис.
                "hasServices" -> {
                    val code = GoogleApiAvailability.getInstance()
                        .isGooglePlayServicesAvailable(this)
                    result.success(code == ConnectionResult.SUCCESS)
                }

                // Сам магазин Google Play: бывает выключен при живых сервисах,
                // и тогда Play Core рисует окно «Check that Google Play is
                // enabled» (TOG-85). Пакет объявлен в <queries> манифеста.
                "hasPlayStore" -> {
                    val enabled = try {
                        packageManager.getApplicationInfo("com.android.vending", 0).enabled
                    } catch (e: PackageManager.NameNotFoundException) {
                        false
                    }
                    result.success(enabled)
                }

                "getToken" -> {
                    try {
                        FirebaseMessaging.getInstance().token
                            .addOnCompleteListener { task ->
                                if (task.isSuccessful) {
                                    result.success(task.result)
                                } else {
                                    // Молчим об ошибке: телефон без сервисов
                                    // Google сюда и приходит, а пуши там не
                                    // работают в принципе.
                                    result.success(null)
                                }
                            }
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    companion object {
        /** Живая копия приложения: в процессе она должна быть одна. */
        private var alive = WeakReference<MainActivity>(null)

        // Alias, включённый в манифесте. Всё, что в состоянии DEFAULT,
        // считается включённым только для него.
        private const val DEFAULT_ICON_ID = "default"

        // id (тема) -> суффикс android:name alias в манифесте.
        private val ICON_ALIASES = linkedMapOf(
            "default" to ".IconDefault",
            "tu" to ".IconTu",
            "halloween" to ".IconHalloween",
            "pink" to ".IconPink",
            "purple" to ".IconPurple",
            "blue" to ".IconBlue",
            "green" to ".IconGreen",
            "midnight" to ".IconMidnight",
            "orange" to ".IconOrange",
            "lavender" to ".IconLavender",
            "cherry" to ".IconCherry",
            "mint" to ".IconMint",
            "sunset" to ".IconSunset",
            "monochrome" to ".IconMonochrome",
            "forest" to ".IconForest",
            "ocean" to ".IconOcean",
        )
    }

    /// Ставилось ли приложение как набор частей, которых теперь нет.
    ///
    /// `com.android.vending.splits.required` в манифест кладёт Play при сборке
    /// бандла, поэтому у одиночного APK флага нет и проверка молчит — там
    /// докачивать нечего по определению.
    private fun hasMissingSplits(): Boolean {
        return try {
            val appInfo = packageManager.getApplicationInfo(
                packageName,
                PackageManager.GET_META_DATA
            )
            val requiresSplits =
                appInfo.metaData?.getBoolean("com.android.vending.splits.required", false)
                    ?: false
            if (!requiresSplits) return false
            val info = packageManager.getPackageInfo(packageName, 0)
            info.splitNames.isNullOrEmpty()
        } catch (e: Exception) {
            // Не смогли выяснить — молчим. Ложная тревога здесь хуже пропуска:
            // она уводит человека переустанавливать исправное приложение.
            false
        }
    }
}
