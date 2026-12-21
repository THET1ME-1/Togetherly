package com.togetherly.love

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Родитель всех виджетов, которые входят в Togetherly+.
 *
 * Каталог приложения закрывает платное сам, но поставить виджет можно и из меню
 * лончера, мимо приложения. Поэтому решение проверяется здесь, перед каждой
 * отрисовкой: закрыто — вместо содержимого заставка, нажатие по ней открывает
 * экран Togetherly+. Наследник рисует себя в [render], а просит об этом только
 * через [show].
 *
 * Решение кладёт приложение (`lib/services/widget_plus_gate.dart`). Нет его —
 * открыто: заплативший не должен увидеть замок из-за того, что приложение после
 * обновления ещё не запускали.
 */
abstract class PlusWidgetProvider : HomeWidgetProvider() {

    /** Содержимое виджета. Звать только через [show]. */
    protected abstract fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        data: SharedPreferences,
    )

    /** Название на заставке, на языке приложения. */
    protected abstract fun lockTitle(context: Context): String

    protected fun show(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        data: SharedPreferences,
    ) {
        if (locked(data)) renderLock(context, manager, widgetId, data)
        else render(context, manager, widgetId, data)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { id -> show(context, appWidgetManager, id, widgetData) }
    }

    /** Виджет потянули за край — перерисовываем под новый размер. */
    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val data = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        show(context, appWidgetManager, appWidgetId, data)
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
    }

    private fun renderLock(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        data: SharedPreferences,
    ) {
        val height = manager.getAppWidgetOptions(widgetId)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
        // Полоска 4×1: значок, название и плашка встают в ряд.
        val layout = if (height in 1 until 90) R.layout.tg_plus_lock_row else R.layout.tg_plus_lock
        val theme = WidgetTheme.from(data)
        val views = RemoteViews(context.packageName, layout).apply {
            tint(R.id.bg, theme.primaryContainer)
            tint(R.id.lock_bg, theme.primary)
            tint(R.id.lock_icon, theme.onPrimary)
            tint(R.id.pill_bg, theme.primary)
            setTextColor(R.id.lock_title, theme.onPrimaryContainer)
            setTextColor(R.id.pill, theme.onPrimary)
            setTextViewText(R.id.lock_title, lockTitle(context))
            setOnClickPendingIntent(
                R.id.widget_root,
                HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    Uri.parse("loveapp://open/plus"),
                ),
            )
        }
        manager.updateAppWidget(widgetId, views)
    }

    companion object {
        const val KEY = "plus_gate"
        const val UNTIL = "plus_gate_until"

        fun locked(data: SharedPreferences, nowMs: Long = System.currentTimeMillis()): Boolean =
            locked(data.getString(KEY, null), data.getString(UNTIL, null), nowMs)

        /** Правило то же, что в `PlusLock.swift`. */
        fun locked(gate: String?, until: String?, nowMs: Long): Boolean = when (gate) {
            "locked" -> true
            // Неделя из сундука: срок вышел, а приложение ещё не открывали.
            "trial" -> (until?.toLongOrNull() ?: Long.MAX_VALUE) <= nowMs
            else -> false
        }
    }
}
