package com.togetherly.love.location

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorManager
import android.hardware.TriggerEvent
import android.hardware.TriggerEventListener
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.togetherly.love.MainActivity
import com.togetherly.love.R

/**
 * Показ места партнёру на Android (режим покоя, 12.12.2026).
 *
 * Раньше точку вёл поток geolocator: его служба держала спутник и замок
 * процессора круглые сутки, даже ночью дома, а перевести её в сон нельзя —
 * настройки потока на лету не меняются, перезапуск заново показывает
 * уведомление, а поднять службу из фона Android 12+ не даёт. Своя служба
 * живёт всё время показа места и переключается сама:
 *
 * * **ведёт** ([track]) — запрос координат по [LocationPlan], замок процессора;
 * * **спит** ([sleep]) — ни спутника, ни замка; будит датчик значимого
 *   движения (аппаратный, без разрешений) и страховочный редкий сетевой
 *   запрос [LocationPlan.SLEEP]. Решает, что пора спать или будить, Dart
 *   (`lib/models/stillness.dart`), служба только исполняет.
 *
 * Fused из сервисов Google — только когда они настоящие
 * (`isGooglePlayServicesAvailable == SUCCESS`); любой сбой Fused — системный
 * `LocationManager` (AOSP и microG роняли geolocator до 5.0.2, обращение 225).
 */
class PairLocationService : Service() {

    companion object {
        private const val TAG = "PairLocation"
        private const val CHANNEL_ID = "pair_location"
        private const val NOTIF_ID = 47110
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        /** Живая служба этого процесса; null — не запущена. */
        @Volatile
        var instance: PairLocationService? = null
            private set

        /** Куда отдавать точки и пробуждения (мост к Dart). */
        @Volatile
        var sink: ((Map<String, Any?>) -> Unit)? = null

        /** План, с которым служба должна начать вести, — из `start`. */
        @Volatile
        var pendingPlan: LocationPlan? = null

        fun start(ctx: Context, title: String, text: String, plan: LocationPlan) {
            pendingPlan = plan
            val i = Intent(ctx, PairLocationService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
            ContextCompat.startForegroundService(ctx, i)
        }

        fun stop(ctx: Context) {
            instance?.shutdown() ?: ctx.stopService(Intent(ctx, PairLocationService::class.java))
        }
    }

    private var fused: FusedLocationProviderClient? = null
    private var fusedCallback: LocationCallback? = null
    private var lmListener: LocationListener? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var motion: TriggerEventListener? = null
    private var sleeping = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        fused = try {
            if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(this) == ConnectionResult.SUCCESS) {
                LocationServices.getFusedLocationProviderClient(this)
            } else {
                null
            }
        } catch (e: Exception) {
            Log.w(TAG, "сервисы Google недоступны: $e")
            null
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Togetherly"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
        try {
            ServiceCompat.startForeground(
                this, NOTIF_ID, notification(title, text),
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
            )
        } catch (e: Exception) {
            // Нет разрешения или старт из фона: без службы показа места нет.
            Log.w(TAG, "startForeground отказан: $e")
            stopSelf()
            return START_NOT_STICKY
        }
        pendingPlan?.let { track(it) }
        pendingPlan = null
        // Процесс убит — служба без Dart не нужна: точки писать некому.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        removeUpdates()
        disarmMotion()
        releaseWake()
        if (instance === this) instance = null
        super.onDestroy()
    }

    // ── Ведение ─────────────────────────────────────────────────────────────

    /** Вести точку по [plan]. Из сна — сразу, без перезапуска уведомления. */
    fun track(plan: LocationPlan) {
        sleeping = false
        disarmMotion()
        request(plan)
        if (plan.wakeLock) holdWake() else releaseWake()
    }

    /** Покой: спутник и замок сняты, будят датчик движения и редкий запрос. */
    fun sleep() {
        sleeping = true
        releaseWake()
        request(LocationPlan.SLEEP)
        armMotion()
    }

    fun shutdown() {
        removeUpdates()
        disarmMotion()
        releaseWake()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    @SuppressLint("MissingPermission")
    private fun request(plan: LocationPlan) {
        removeUpdates()
        val client = fused
        if (client != null) {
            try {
                val req = LocationRequest.Builder(
                    if (plan.highAccuracy) Priority.PRIORITY_HIGH_ACCURACY else Priority.PRIORITY_BALANCED_POWER_ACCURACY,
                    plan.intervalMs,
                )
                    .setMinUpdateDistanceMeters(plan.minDistance)
                    .setMinUpdateIntervalMillis(plan.intervalMs / 2)
                    .build()
                val cb = object : LocationCallback() {
                    override fun onLocationResult(r: LocationResult) {
                        r.lastLocation?.let { deliver(it) }
                    }
                }
                fusedCallback = cb
                client.requestLocationUpdates(req, cb, Looper.getMainLooper())
                    .addOnFailureListener { e ->
                        Log.w(TAG, "Fused отказал, системный: $e")
                        fusedCallback = null
                        fused = null
                        requestSystem(plan)
                    }
                return
            } catch (e: Exception) {
                Log.w(TAG, "Fused упал, системный: $e")
                fusedCallback = null
                fused = null
            }
        }
        requestSystem(plan)
    }

    @SuppressLint("MissingPermission")
    private fun requestSystem(plan: LocationPlan) {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        val listener = object : LocationListener {
            override fun onLocationChanged(l: Location) = deliver(l)
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
            @Deprecated("Android до 10")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        }
        lmListener = listener
        val providers = buildList {
            if (plan.highAccuracy) add(LocationManager.GPS_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
        }.filter { runCatching { lm.isProviderEnabled(it) }.getOrDefault(false) }
        val use = providers.ifEmpty { listOf(LocationManager.GPS_PROVIDER) }
        for (p in use) {
            try {
                lm.requestLocationUpdates(p, plan.intervalMs, plan.minDistance, listener, Looper.getMainLooper())
            } catch (e: Exception) {
                Log.w(TAG, "провайдер $p: $e")
            }
        }
    }

    private fun removeUpdates() {
        fusedCallback?.let { cb -> runCatching { fused?.removeLocationUpdates(cb) } }
        fusedCallback = null
        lmListener?.let { l ->
            runCatching { (getSystemService(Context.LOCATION_SERVICE) as? LocationManager)?.removeUpdates(l) }
        }
        lmListener = null
    }

    private fun deliver(l: Location) {
        // Во сне процессор держим, пока Dart разбирает точку.
        if (sleeping) brief()
        sink?.invoke(
            mapOf(
                "t" to "fix",
                "lat" to l.latitude,
                "lng" to l.longitude,
                "acc" to (if (l.hasAccuracy()) l.accuracy.toDouble() else 0.0),
                "heading" to (if (l.hasBearing()) l.bearing.toDouble() else -1.0),
                "speed" to (if (l.hasSpeed()) l.speed.toDouble() else 0.0),
                "alt" to l.altitude,
                "time" to l.time,
                "sleeping" to sleeping,
            )
        )
    }

    // ── Датчик движения ─────────────────────────────────────────────────────

    private fun armMotion() {
        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        val sensor = sm.getDefaultSensor(Sensor.TYPE_SIGNIFICANT_MOTION) ?: run {
            Log.i(TAG, "датчика значимого движения нет — будит только редкий запрос")
            return
        }
        val l = object : TriggerEventListener() {
            override fun onTrigger(event: TriggerEvent?) {
                motion = null
                brief()
                sink?.invoke(mapOf("t" to "motion"))
            }
        }
        motion = l
        if (!sm.requestTriggerSensor(l, sensor)) motion = null
    }

    private fun disarmMotion() {
        val l = motion ?: return
        motion = null
        runCatching {
            val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
            sm.getDefaultSensor(Sensor.TYPE_SIGNIFICANT_MOTION)?.let { sm.cancelTriggerSensor(l, it) }
        }
    }

    // ── Замок процессора ────────────────────────────────────────────────────

    @SuppressLint("WakelockTimeout")
    private fun holdWake() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "togetherly:pairLocation").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWake() {
        runCatching { wakeLock?.takeIf { it.isHeld }?.release() }
        wakeLock = null
    }

    /** Короткое пробуждение во сне: 15 с, чтобы Dart успел решить и ответить. */
    private fun brief() {
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        runCatching {
            pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "togetherly:pairLocationWake").acquire(15_000)
        }
    }

    // ── Уведомление ─────────────────────────────────────────────────────────

    private fun notification(title: String, text: String): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm?.getNotificationChannel(CHANNEL_ID) == null) {
                nm?.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, title, NotificationManager.IMPORTANCE_LOW).apply {
                        setShowBadge(false)
                    }
                )
            }
        }
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java)
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val open = PendingIntent.getActivity(
            this, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(false)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }
}
