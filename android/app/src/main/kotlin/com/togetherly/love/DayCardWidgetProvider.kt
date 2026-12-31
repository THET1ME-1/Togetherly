package com.togetherly.love

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * «Карта дня» (27.12.2026): карта гадания, одна на двоих. Пока её сегодня не
 * открыли, лежит рубашкой вверх, рядом Ту. Нажатие ведёт в гадание сразу к карте.
 *
 * Данные кладёт `DayCardWidgetService` (Dart): `daycard_<пара>_table|back` — стол
 * и рубашка пары, `_day|card|line|deed` — что открыли. День сверяется здесь: в
 * полночь карта закрывается сама, приложение для этого не нужно.
 *
 * В манифесте выключен: гадание открыто не всем, виджет включает приложение
 * (канал `love_app/widget_switch`), когда сервер пустил человека к столу.
 */
open class DayCardWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        appWidgetIds.forEach { render(context, appWidgetManager, it, widgetData) }
        if (appWidgetIds.isNotEmpty()) atMidnight(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, appWidgetManager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle) {
        render(context, appWidgetManager, appWidgetId, context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE))
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
    }

    private fun render(context: Context, manager: AppWidgetManager, id: Int, data: SharedPreferences) {
        // Пара — выбранная в приложении, как на iPhone, а не та, что была при
        // установке: нажатие открывает карту выбранной пары, и виджет чужой
        // оставался закрытым навсегда (31.12.2026, «виджет не обновляется»).
        val g = data.getString("daycard_latest_group", null).orEmpty()
        val (cellW, cellH) = WidgetSizing.cellDp(context, manager.getAppWidgetOptions(id))
        val square = this is DayCardWidget2x2Provider
        val wDp = cellW.takeIf { it > 0 } ?: if (square) 158 else 338
        val hDp = cellH.takeIf { it > 0 } ?: 158
        // Картинка едет через Binder: по ширине не больше 960 точек.
        val scale = minOf(context.resources.displayMetrics.density, 960f / wDp)
        val w = (wDp * scale).coerceAtLeast(120f)
        val h = (hDp * scale).coerceAtLeast(120f)

        fun read(key: String) = data.getString("daycard_${g}_$key", null).orEmpty()
        val picture = try {
            val painter = DayCardPainter(context, w, h)
            val side = (minOf(w, h) * 1.1f).toInt()
            val (c, snow) = DayCardPainter.colors(read("table")) ?: DayCardPainter.colors(PLAIN)!!
            val face = if (read("day") == DayCardPainter.today()) WidgetImages.fitted(read("card"), side) else null
            painter.draw(
                DayCardPainter.Look(
                    c[0], c[1], c[2], c[3], snow,
                    // Вшитая рубашка — пока приложение не скачало выбранную парой.
                    back = WidgetImages.fitted(read("back"), side) ?: BitmapFactory.decodeResource(context.resources, R.drawable.day_card_back), face = face,
                    tu = WidgetImages.fitted(data.getString(if (painter.wide) "daycard_tu_wow" else "daycard_tu_look", null), side)
                        ?: BitmapFactory.decodeResource(context.resources, if (painter.wide) R.drawable.day_card_tu_wow else R.drawable.day_card_tu_look),
                    title = WidgetText.get(context, "dc_title", "Карта дня"),
                    one = WidgetText.get(context, "dc_one", "Одна на вас двоих"),
                    open = WidgetText.get(context, "dc_open", "Открыть"),
                    line = read("line"), deed = read("deed"),
                )
            )
        } catch (e: Throwable) {
            null
        }
        manager.updateAppWidget(id, RemoteViews(context.packageName, R.layout.tg_day_card).apply {
            if (picture != null) setImageViewBitmap(R.id.day_card_image, picture)
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("loveapp://open/fortune?card=1")),
            )
        })
    }

    /**
     * Будильник не будит телефон: карта закроется, как только на экран посмотрят.
     * Простой `set` система сдвигала на час, и вчерашняя карта висела до часа ночи
     * (эмулятор, 27.12.2026). Точный не разрешён — окно в десять минут, меньше
     * Android не даёт.
     */
    private fun atMidnight(context: Context) {
        try {
            val ids = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, javaClass))
            val intent = Intent(context, javaClass).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            val pending = PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val midnight = DayCardPainter.nextMidnight()
            if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
                alarms.setExact(AlarmManager.RTC, midnight, pending)
            } else {
                alarms.setWindow(AlarmManager.RTC, midnight, 10 * 60_000L, pending)
            }
        } catch (e: Exception) {
            // не встал — обновит плановый проход раз в полчаса
        }
    }

    companion object {
        private const val PLAIN = "#2b5a6e,#35697e,#22495a,#efc267,star"

        /** Сменили часы или пояс: сегодняшний день мог стать другим, полночь тоже. */
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            for (type in listOf(DayCardWidget4x2Provider::class.java, DayCardWidget2x2Provider::class.java)) {
                val ids = manager.getAppWidgetIds(ComponentName(context, type))
                if (ids.isEmpty()) continue
                context.sendBroadcast(
                    Intent(context, type).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE).putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                )
            }
        }
    }
}

class DayCardWidget4x2Provider : DayCardWidgetProvider()

class DayCardWidget2x2Provider : DayCardWidgetProvider()
