package com.togetherly.love

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Виджет «Дни вместе» (с 13.12.2026 — две комнатки, как «Чем заняты»).
 *
 * Вся картинка рисуется на холсте ([DaysRoomsPainter]) в настоящий размер
 * виджета и кладётся в одну ImageView. Приложение даёт данные: число и дату,
 * готовую подпись лет, два аватара (`days_<группа>_ava_me` уже отражён,
 * `_ava_partner`) или фото профилей в режиме «Наши фото». Цвет комнаток — тот
 * же, что в «Чем заняты» (`doing_<группа>_<my|partner>_wall`), без него — роли
 * темы, как там.
 */
class DaysCounterWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId -> render(context, appWidgetManager, widgetId, widgetData) }
    }

    private fun render(context: Context, manager: AppWidgetManager, widgetId: Int, data: SharedPreferences) {
        val g = WidgetGroupHelper.getOrBind(context, "days_counter", widgetId)
        val theme = WidgetTheme.from(data)
        val dark = data.getString("wtheme_dark", null) == "1"

        // ── Размер холста: как у «Чем заняты», не шире 960 точек ──
        val options = manager.getAppWidgetOptions(widgetId)
        val density = context.resources.displayMetrics.density
        val (cellWidth, cellHeight) = WidgetSizing.cellDp(context, options)
        val widthDp = cellWidth.takeIf { it > 0 } ?: 338
        val heightDp = cellHeight.takeIf { it > 0 } ?: 158
        val scale = minOf(density, 960f / widthDp)
        val width = (widthDp * scale).toInt().coerceAtLeast(200)
        val height = (heightDp * scale).toInt().coerceAtLeast(90)

        // ── Число и подписи ──
        val daysStr = if (g.isEmpty()) "0" else data.getString("days_${g}_count", null)
            .takeIf { !it.isNullOrEmpty() } ?: "0"
        // Дни считаем сами от метки начала: готовое число пишет только
        // открытое приложение, и после полуночи виджет стоял на вчерашнем.
        val startMs = if (g.isEmpty()) 0L else data.getString("days_${g}_start_ms", null)?.toLongOrNull() ?: 0L
        val frozenMs = data.getString("days_${g}_frozen_ms", null)?.toLongOrNull() ?: 0L
        val totalDays = if (startMs > 0L) YearMath.from(startMs, frozenMs = frozenMs).daysTotal else daysStr.toIntOrNull() ?: 0
        val startDate = if (g.isEmpty()) "" else data.getString("days_${g}_start_date", null).orEmpty()
        val since = if (g.isEmpty()) "" else data.getString("days_${g}_since", null)?.takeIf { it.isNotEmpty() } ?: startDate
        // Подпись лет собирает приложение (`days_<группа>_caption`): у натива
        // нет ни языков, ни календарных границ лет. Пустая строка — молчание
        // в первый месяц, нет ключа — виджет до обновления.
        val caption = (if (g.isEmpty()) null else data.getString("days_${g}_caption", null))
            ?: legacyYearsText(context, totalDays)
        val texts = DaysRoomsPainter.Texts(caption, totalDays.toString(), WidgetWords.days(context, totalDays), since)

        // ── Комнатки ──
        val myWall = parseColor(data.getString("doing_${g}_my_wall", null)) ?: theme.primaryContainer
        val partnerWall = parseColor(data.getString("doing_${g}_partner_wall", null)) ?: theme.tertiaryContainer

        val painter = DaysRoomsPainter(context, width, height, dark)
        val usePhotos = g.isNotEmpty() && data.getString("days_${g}_use_photos", "0") == "1"
        val photoPx = (28f * width / 100f).toInt().coerceAtLeast(48)
        val myPhoto = if (usePhotos) WidgetImages.circularFromFile(data.getString("days_${g}_my_avatar_path", null), photoPx) else null
        val partnerPhoto = if (usePhotos) WidgetImages.circularFromFile(data.getString("days_${g}_partner_avatar_path", null), photoPx) else null
        val withPhotos = myPhoto != null && partnerPhoto != null

        val artPx = painter.artSide.toInt().coerceAtLeast(64)
        val myArt = if (withPhotos || g.isEmpty()) null else WidgetImages.fitted(data.getString("days_${g}_ava_me", null), artPx)
        val partnerArt = if (withPhotos || g.isEmpty()) null else WidgetImages.fitted(data.getString("days_${g}_ava_partner", null), artPx)

        // Аватаров ещё нет (приложение не открывали после обновления) —
        // прежний рисунок пары по полу, я слева.
        val myGender = if (g.isEmpty()) "male" else data.getString("days_${g}_my_gender", "male") ?: "male"
        val partnerGender = if (g.isEmpty()) "female" else data.getString("days_${g}_partner_gender", "female") ?: "female"
        val fallback = if (withPhotos || (myArt != null && partnerArt != null)) null else try {
            val name = when {
                myGender == "female" && partnerGender == "female" -> "widget_couple_ff"
                myGender == "male" && partnerGender == "male" -> "widget_couple_mm"
                else -> "widget_couple_mf"
            }
            val id = context.resources.getIdentifier(name, "drawable", context.packageName)
            if (id == 0) null else BitmapFactory.decodeResource(context.resources, id)
        } catch (e: Throwable) {
            null
        }

        val picture = try {
            painter.draw(
                DaysRoomsPainter.Side(myWall, if (fallback == null) myArt else null, if (withPhotos) myPhoto else null),
                DaysRoomsPainter.Side(partnerWall, if (fallback == null) partnerArt else null, if (withPhotos) partnerPhoto else null),
                texts,
                fallback,
                flipFallback = myGender == "female" && partnerGender == "male",
            )
        } catch (e: Throwable) {
            null
        }

        val views = RemoteViews(context.packageName, R.layout.days_counter_widget).apply {
            if (picture != null) setImageViewBitmap(R.id.days_image, picture)
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("loveapp://home")),
            )
        }
        manager.updateAppWidget(widgetId, views)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WidgetGroupHelper.clearBindings(context, "days_counter", appWidgetIds)
    }

    /**
     * Подпись для виджета, поставленного до обновления: готовой строки от
     * приложения у него ещё нет. У пары младше года строка молчит.
     */
    private fun legacyYearsText(context: Context, totalDays: Int): String {
        val years = totalDays / 365
        if (years < 1) return ""
        return WidgetText.fmt(
            context, "years_already", "{n} {w} уже ❤️",
            "n" to years, "w" to WidgetWords.years(context, years),
        )
    }

    private fun parseColor(hex: String?): Int? {
        if (hex.isNullOrEmpty()) return null
        return try {
            Color.parseColor(hex)
        } catch (e: IllegalArgumentException) {
            null
        }
    }
}
