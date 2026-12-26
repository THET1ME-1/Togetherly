package com.togetherly.love

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.res.ResourcesCompat
import java.util.Calendar
import java.util.Locale
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * Рисунок виджета «Карта дня»: сукно со строчкой, карта, Ту и слова. Числа те же,
 * что в `lib/models/day_card_widget.dart` (`DayCardSpec`) и
 * `lib/widgets/fortune/day_card_view.dart`, там же превью приложения.
 */
class DayCardPainter(private val context: Context, private val w: Float, private val h: Float) {

    class Look(
        val cloth: Int, val light: Int, val dark: Int, val stitch: Int, val snow: Boolean,
        val back: Bitmap?, val face: Bitmap?, val tu: Bitmap?,
        val title: String, val one: String, val open: String, val line: String, val deed: String,
    )

    val wide = w / h > 1.45f
    private val s = if (wide) min(h / 158f, w / 280f) else min(w, h) / 158f
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeJoin = Paint.Join.ROUND }

    fun draw(look: Look): Bitmap {
        val bitmap = Bitmap.createBitmap(w.toInt(), h.toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val corner = 28f * min(1f, s) * 1f
        canvas.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, w, h), corner, corner, Path.Direction.CW) })
        cloth(canvas, look)
        val open = look.face != null
        card(canvas, look.face ?: look.back, open)
        if (!open && look.tu != null) canvas.drawBitmap(look.tu, null, tu(), fill)
        if (wide) if (open) words(canvas, look) else invite(canvas, look)
        return bitmap
    }

    private fun cloth(canvas: Canvas, look: Look) {
        canvas.drawColor(look.cloth)
        SPOTS.forEachIndexed { i, (x, y, r) ->
            fill.color = half(if (i % 2 == 1) look.light else look.dark, 128)
            canvas.drawOval(RectF(x * w - r * s, y * h - .8f * r * s, x * w + r * s, y * h + .8f * r * s), fill)
        }
        stroke.strokeCap = Paint.Cap.BUTT
        stroke.color = look.stitch
        stroke.strokeWidth = 1.7f * s
        canvas.drawPath(frame(9f * s, 13f * s), stroke)
        stroke.color = half(look.stitch, 178)
        stroke.strokeWidth = .9f * s
        canvas.drawPath(frame(13.5f * s, 11f * s), stroke)
        val q = 13f * s
        for ((x, y) in listOf(q to q, w - q to q, q to h - q, w - q to h - q)) {
            if (look.snow) {
                stroke.color = 0xFFF7E7C4.toInt()
                stroke.strokeCap = Paint.Cap.ROUND
                stroke.strokeWidth = 1.5f * s
                for (i in 0 until 3) {
                    val dx = cos(i * Math.PI / 3).toFloat() * 5.5f * s
                    val dy = sin(i * Math.PI / 3).toFloat() * 5.5f * s
                    canvas.drawLine(x - dx, y - dy, x + dx, y + dy, stroke)
                }
            } else {
                fill.color = look.stitch
                canvas.drawPath(Path().apply {
                    for (i in 0 until 8) {
                        val a = i * Math.PI / 4 - Math.PI / 2
                        val r = (if (i % 2 == 1) 1.76f else 5.5f) * s
                        val px = x + (cos(a) * r).toFloat()
                        val py = y + (sin(a) * r).toFloat()
                        if (i == 0) moveTo(px, py) else lineTo(px, py)
                    }
                    close()
                }, fill)
            }
        }
        fill.color = Color.BLACK
    }

    private fun frame(d: Float, cut: Float) = Path().apply {
        moveTo(d + cut, d); lineTo(w - d - cut, d); lineTo(w - d, d + cut); lineTo(w - d, h - d - cut)
        lineTo(w - d - cut, h - d); lineTo(d + cut, h - d); lineTo(d, h - d - cut); lineTo(d, d + cut); close()
    }

    private fun card(canvas: Canvas, picture: Bitmap?, open: Boolean) {
        val cw = (if (wide) 93f else if (open) 92f else 86f) * s
        val ch = cw * 160f / 114f
        val left = if (wide) 24f * s else (w - cw) / 2f - (if (open) 0f else 2f * s)
        val top = (h - ch) / 2f - (if (wide || open) 0f else 5f * s)
        val at = RectF(left, top, left + cw, top + ch)
        val tilt = if (wide) -3f else if (open) 0f else -2f
        canvas.save()
        canvas.rotate(tilt, at.centerX() + 6f * s, at.centerY() + 7f * s)
        fill.color = 0x5912060F
        canvas.drawRoundRect(RectF(at).apply { offset(6f * s, 7f * s) }, 8f * s, 8f * s, fill)
        canvas.restore()
        fill.color = Color.BLACK
        if (picture == null) return
        canvas.save()
        canvas.rotate(tilt, at.centerX(), at.centerY())
        canvas.drawBitmap(picture, null, at, fill)
        canvas.restore()
    }

    private fun tu(): RectF {
        val edge = h - (h - 158f * s) / 2f
        return if (wide) RectF(92f * s, edge - 58f * s, 146f * s, edge - 4f * s)
        else RectF(w / 2f + 3f * s, edge - 70f * s, w / 2f + 65f * s, edge - 8f * s)
    }

    private fun font(id: Int): Typeface = try {
        ResourcesCompat.getFont(context, id) ?: Typeface.DEFAULT_BOLD
    } catch (e: Exception) {
        Typeface.DEFAULT_BOLD
    }

    private fun paint(id: Int, size: Float, tone: Int) =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = font(id); textSize = size; color = tone }

    private fun block(text: String, paint: TextPaint, width: Int, lines: Int): StaticLayout =
        StaticLayout.Builder.obtain(text, 0, text.length, paint, width.coerceAtLeast(1))
            .setAlignment(Layout.Alignment.ALIGN_NORMAL).setIncludePad(false).setLineSpacing(0f, 1.06f)
            .setBreakStrategy(Layout.BREAK_STRATEGY_BALANCED).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE)
            .setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END).build()

    /** Строка и дело: мельчают вместе, пока не влезут целиком. */
    private fun words(canvas: Canvas, look: Look) {
        val left = 134f * s
        val width = (w - 24f * s - left).toInt()
        val room = h - 36f * s
        var k = 1f
        while (true) {
            val a = block(look.line, paint(R.font.onest_extrabold, 15.5f * s * k, 0xFFFFE9CC.toInt()), width, 4)
            val b = block(look.deed, paint(R.font.onest_bold, 13.5f * s * k, 0xFFFFE0C8.toInt()), width, 5)
            val gap = 7f * s * k
            val all = a.height + gap + b.height
            if (all <= room || k < .62f) {
                stack(canvas, left, (h - all) / 2f, listOf(a to gap, b to 0f))
                return
            }
            k -= .05f
        }
    }

    private fun invite(canvas: Canvas, look: Look) {
        val left = 158f * s
        val width = (w - 24f * s - left).toInt()
        val a = block(look.title, paint(R.font.unbounded_semibold, 17f * s, 0xFFFFE9CC.toInt()), width, 2)
        val b = block(look.one, paint(R.font.onest_bold, 13.5f * s, 0xFFFFE0C8.toInt()), width, 2)
        val label = paint(R.font.onest_extrabold, 13f * s, 0xFF3A1320.toInt())
        val text = TextUtils.ellipsize(look.open, label, width - 28f * s, TextUtils.TruncateAt.END).toString()
        val pill = 30f * s
        val all = a.height + 7f * s + b.height + 11f * s + pill
        var y = (h - all) / 2f
        stack(canvas, left, y, listOf(a to 7f * s, b to 0f))
        y += a.height + 7f * s + b.height + 11f * s
        fill.color = 0xFFF0CF94.toInt()
        canvas.drawRoundRect(RectF(left, y, left + label.measureText(text) + 28f * s, y + pill), pill / 2f, pill / 2f, fill)
        canvas.drawText(text, left + 14f * s, y + pill / 2f - (label.descent() + label.ascent()) / 2f, label)
    }

    private fun stack(canvas: Canvas, left: Float, top: Float, blocks: List<Pair<StaticLayout, Float>>) {
        var y = top
        for ((b, gap) in blocks) {
            canvas.save()
            canvas.translate(left, y)
            b.draw(canvas)
            canvas.restore()
            y += b.height + gap
        }
    }

    companion object {
        private val SPOTS = listOf(
            Triple(.12f, .85f, 30f), Triple(.38f, .2f, 24f), Triple(.55f, .95f, 34f), Triple(.72f, .3f, 28f),
            Triple(.86f, .75f, 38f), Triple(.97f, .1f, 22f), Triple(.03f, .25f, 26f),
        )

        private fun half(color: Int, alpha: Int) = (color and 0xFFFFFF) or (alpha shl 24)

        /** Сегодняшний день так, как его пишет приложение: «2026-12-27». */
        fun today(now: Calendar = Calendar.getInstance()): String =
            String.format(Locale.US, "%04d-%02d-%02d", now.get(Calendar.YEAR), now.get(Calendar.MONTH) + 1, now.get(Calendar.DAY_OF_MONTH))

        /** Следующая полночь, мс: тогда карта закрывается. */
        fun nextMidnight(now: Calendar = Calendar.getInstance()): Long = (now.clone() as Calendar).apply {
            add(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 3); set(Calendar.MILLISECOND, 0)
        }.timeInMillis

        /** Стол строкой приложения `#a,#b,#c,#d,star`; битая строка — null. */
        fun colors(raw: String?): Pair<List<Int>, Boolean>? {
            val p = raw.orEmpty().split(",")
            if (p.size < 5) return null
            val c = p.take(4).map { v ->
                if (v.length != 7 || v[0] != '#') return null
                (v.substring(1).toLongOrNull(16) ?: return null).toInt() or (0xFF shl 24)
            }
            return c to (p[4] == "snow")
        }
    }
}
