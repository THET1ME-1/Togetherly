package com.togetherly.love

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.res.ResourcesCompat

/**
 * Рисунок виджета «Дни вместе» (13.12.2026): две комнатки, как у «Чем заняты».
 *
 * У каждого своя комнатка в горошек с мягким полом и его цветом стены (тот же
 * цвет, что в «Чем заняты»), в ней стоит его аватар, торс на нижнем крае. На
 * стыке бумажный кружок с сердцем и числом, сверху плашка «2 года вместе»,
 * снизу дата. Единица `u` — сотая ширины; числа те же, что в
 * `lib/models/days_rooms.dart` (`DaysRoomsSpec`) и в `DaysStreakStatsWidgets.swift`.
 */
class DaysRoomsPainter(
    private val context: Context,
    private val width: Int,
    private val height: Int,
    dark: Boolean,
) {
    /** Половина: цвет стены и что в ней стоит — аватар, фото или ничего. */
    class Side(val wall: Int, val art: Bitmap?, val photo: Bitmap?)

    class Texts(val caption: String, val days: String, val unit: String, val since: String)

    private val u = width / 100f
    private val paper = if (dark) 0xFFFFF1F3.toInt() else 0xFFFFFDFC.toInt()
    private val pen = 0xFF4B2A31.toInt()
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 0.35f * u
        color = Color.argb(31, Color.red(pen), Color.green(pen), Color.blue(pen))
    }
    private val bold: Typeface = font(R.font.onest_bold, Typeface.DEFAULT_BOLD)
    private val digits: Typeface = font(R.font.unbounded_semibold, Typeface.DEFAULT_BOLD)

    private fun font(id: Int, fallback: Typeface): Typeface = try {
        ResourcesCompat.getFont(context, id) ?: fallback
    } catch (e: Exception) {
        fallback
    }

    /** Сторона холста аватара: по высоте виджета, но лицо не заходит под кружок. */
    val avatarSide: Float get() = minOf(AVATAR_MAX * u, AVATAR_OF_HEIGHT * height)

    /** Сторона картинки аватара с запасом под причёску (512 из 3072 с каждой стороны). */
    val artSide: Float get() = avatarSide * (1f + 2f * HAIR_PAD)

    /**
     * [fallback] — прежний рисунок пары, пока приложение не положило аватары;
     * рисуется поверх комнаток по всей ширине, прижатым к низу.
     */
    fun draw(my: Side, partner: Side, texts: Texts, fallback: Bitmap?, flipFallback: Boolean): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val gap = GAP * u
        val half = (width - gap) / 2f
        val outer = OUTER * u
        val inner = INNER * u

        fill.color = paper
        canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), outer, outer, fill)

        room(canvas, my, 0f, half, floatArrayOf(outer, outer, inner, inner, inner, inner, outer, outer), mine = true)
        room(canvas, partner, half + gap, half, floatArrayOf(inner, inner, outer, outer, outer, outer, inner, inner), mine = false)

        if (fallback != null) {
            val h = width * fallback.height.toFloat() / fallback.width
            val m = Matrix().apply {
                postScale(width.toFloat() / fallback.width, h / fallback.height)
                if (flipFallback) postScale(-1f, 1f, width / 2f, 0f)
                postTranslate(0f, height - h)
            }
            canvas.save()
            canvas.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), outer, outer, Path.Direction.CW) })
            canvas.drawBitmap(fallback, m, bitmapPaint)
            canvas.restore()
        }

        val chipH = CHIP_H * u
        if (texts.caption.isNotEmpty()) chipWithText(canvas, texts.caption, CHIP_EDGE * u, chipH)
        if (texts.since.isNotEmpty()) chipWithText(canvas, texts.since, height - CHIP_EDGE * u - chipH, chipH)
        disc(canvas, texts)
        return bitmap
    }

    private fun room(canvas: Canvas, side: Side, left: Float, w: Float, radii: FloatArray, mine: Boolean) {
        val h = height.toFloat()
        canvas.save()
        canvas.clipPath(Path().apply { addRoundRect(RectF(left, 0f, left + w, h), radii, Path.Direction.CW) })

        // Стена, горошек и пол — как в «Чем заняты».
        canvas.drawColor(side.wall)
        fill.color = DoingWidgetProvider.roomFloor(side.wall)
        val step = 6.2f * u
        var y = 2f * u + step / 2
        while (y < h) {
            var x = left + 1.4f * u + step / 2
            while (x < left + w) {
                canvas.drawCircle(x, y, 0.85f * u, fill)
                x += step
            }
            y += step
        }
        canvas.drawOval(RectF(left - 0.14f * w, h - 11.5f * u, left + w * 1.14f, h + 10.5f * u), fill)

        val art = side.art
        val photo = side.photo
        if (art != null) {
            // Холст аватара стоит на полу, лицом к стыку; запас под причёску вокруг.
            val a = avatarSide
            val canvasLeft = if (mine) left + INSET * u else left + w - INSET * u - a
            val pad = a * HAIR_PAD
            val dst = RectF(canvasLeft - pad, h - a - pad, canvasLeft + a + pad, h + pad)
            canvas.drawBitmap(art, null, dst, bitmapPaint)
        } else if (photo != null) {
            // «Наши фото»: круглое фото посередине комнатки, в бумажном ободке.
            val d = minOf(PHOTO_MAX * u, h - 22f * u).coerceAtLeast(12f * u)
            val cx = left + w / 2f
            val cy = h / 2f + 1.5f * u
            fill.color = paper
            canvas.drawCircle(cx, cy, d / 2f + 0.9f * u, fill)
            canvas.drawCircle(cx, cy, d / 2f + 0.9f * u, ring)
            canvas.drawBitmap(photo, null, RectF(cx - d / 2f, cy - d / 2f, cx + d / 2f, cy + d / 2f), bitmapPaint)
        }
        canvas.restore()
    }

    private fun textPaint(face: Typeface, size: Float) =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = face; color = pen; textSize = size }

    private fun baseline(centerY: Float, paint: Paint): Float = centerY - (paint.descent() + paint.ascent()) / 2f

    /** Бумажная плашка по центру с подписью; длинная подпись режется многоточием. */
    private fun chipWithText(canvas: Canvas, label: String, top: Float, h: Float) {
        val text = textPaint(bold, CHIP_TEXT * u)
        val pad = CHIP_PAD * u
        val shown = TextUtils.ellipsize(label, text, 60f * u - 2 * pad, TextUtils.TruncateAt.END).toString()
        val w = text.measureText(shown) + 2 * pad
        val left = (width - w) / 2f
        val rect = RectF(left, top, left + w, top + h)
        fill.color = paper
        canvas.drawRoundRect(rect, h / 2f, h / 2f, fill)
        canvas.drawRoundRect(rect, h / 2f, h / 2f, ring)
        canvas.drawText(shown, left + pad, baseline(top + h / 2f, text), text)
    }

    /** Кружок на стыке: сердце, число и слово «дня». */
    private fun disc(canvas: Canvas, texts: Texts) {
        val cx = width / 2f
        val cy = height / 2f
        val r = DISC_R * u
        fill.color = paper
        canvas.drawCircle(cx, cy, r, fill)
        canvas.drawCircle(cx, cy, r, ring)

        val number = textPaint(digits, NUM_TEXT * u)
        // Пятизначное число ужимаем, чтобы не вылезло за кружок.
        val maxW = 2f * r - 3.2f * u
        val nw = number.measureText(texts.days)
        if (nw > maxW) number.textSize *= maxW / nw
        val unit = textPaint(bold, UNIT_TEXT * u)

        val heartH = HEART * u
        val numH = number.descent() - number.ascent()
        val unitH = unit.descent() - unit.ascent()
        val total = heartH + 0.3f * u + numH * 0.86f + unitH
        var top = cy - total / 2f

        heart(canvas, cx, top + heartH / 2f, heartH)
        top += heartH + 0.3f * u
        number.textAlign = Paint.Align.CENTER
        canvas.drawText(texts.days, cx, top - number.ascent() * 0.93f, number)
        top += numH * 0.86f
        unit.textAlign = Paint.Align.CENTER
        canvas.drawText(texts.unit, cx, top - unit.ascent(), unit)
    }

    /** Сердечко на сетке 24×24, как в «Чем заняты». */
    private fun heart(canvas: Canvas, cx: Float, cy: Float, size: Float) {
        val s = size / 17f
        val ox = cx - 12f * s
        val oy = cy - 12.8f * s
        val path = Path().apply {
            moveTo(ox + 12f * s, oy + 21f * s)
            cubicTo(ox + 12f * s, oy + 21f * s, ox + 4.5f * s, oy + 16.4f * s, ox + 2.6f * s, oy + 11.7f * s)
            cubicTo(ox + 1.2f * s, oy + 8.3f * s, ox + 3.4f * s, oy + 4.8f * s, ox + 6.9f * s, oy + 4.6f * s)
            cubicTo(ox + 8.9f * s, oy + 4.5f * s, ox + 10.5f * s, oy + 5.6f * s, ox + 12f * s, oy + 7.4f * s)
            cubicTo(ox + 13.5f * s, oy + 5.6f * s, ox + 15.1f * s, oy + 4.5f * s, ox + 17.1f * s, oy + 4.6f * s)
            cubicTo(ox + 20.6f * s, oy + 4.8f * s, ox + 22.8f * s, oy + 8.3f * s, ox + 21.4f * s, oy + 11.7f * s)
            cubicTo(ox + 19.5f * s, oy + 16.4f * s, ox + 12f * s, oy + 21f * s, ox + 12f * s, oy + 21f * s)
            close()
        }
        fill.color = 0xFFE8556F.toInt()
        canvas.drawPath(path, fill)
    }

    companion object {
        const val GAP = 1.1f
        const val OUTER = 7.7f
        const val INNER = 2.6f
        const val CHIP_H = 8f
        const val CHIP_EDGE = 2.2f
        const val CHIP_PAD = 2.6f
        const val CHIP_TEXT = 3.05f
        const val DISC_R = 9.5f
        const val NUM_TEXT = 5.8f
        const val UNIT_TEXT = 2.5f
        const val HEART = 3f
        const val AVATAR_MAX = 43f
        const val AVATAR_OF_HEIGHT = 0.81f
        const val INSET = 1f
        const val PHOTO_MAX = 28f

        /** Запас холста причёсок с каждой стороны, доля стороны (512 из 3072). */
        const val HAIR_PAD = 512f / 3072f
    }
}
