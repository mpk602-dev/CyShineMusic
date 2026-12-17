package com.cyshine.music

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.text.TextPaint
import android.view.View
import kotlin.math.ceil
import kotlin.math.max

/**
 * One desktop-lyric row, painted directly to the canvas.
 *
 * The in-app renderer (`karaoke_line_text.dart`) paints the whole line once and
 * then composites a horizontal alpha gradient: sung text stays opaque, unsung
 * text drops to 30% alpha. A TextView + Spannable cannot express that. One span
 * colours exactly one character uniformly, so the sweep can only step glyph by
 * glyph, which reads as characters popping instead of a light band travelling
 * across the line.
 *
 * Every row occupies the same slot height, handed down by the overlay through
 * the layout params. Equal slots are what make the scroll transition seamless:
 * the stack can be shifted by exactly one slot, then have its rows rebound one
 * line further, without a single pixel moving. The active row is enlarged with
 * a draw-time scale instead of a larger text size for the same reason — a
 * bigger font would need a taller slot.
 */
class DesktopLyricLineView(context: Context) : View(context) {

    companion object {
        /**
         * Draw-time scale of the *context* rows. The active row stays at 1.0.
         *
         * Enlarging the active row cannot work here: rows are as wide as the
         * window and the text is left-aligned, so a centre-pivot blow-up pushes
         * the first glyph past the window edge and it gets clipped. Shrinking
         * the neighbours instead gives the same "this line stands out" read
         * while keeping every row strictly inside the window.
         */
        const val CONTEXT_SCALE = 0.88f

        /** Translation row, relative to the lyric font size. Kept clearly
         * smaller than the lyric so a two-row window stays readable. */
        private const val SUB_SCALE = 0.72f

        /** Gap between the lyric and its translation, as a fraction of the
         * lyric font size. The sub line used to start a full font box below
         * the lyric baseline, which left ~1.6× the font size of empty space
         * between them — the translation read as equally far from the line
         * above and the line below, so it belonged to neither. */
        private const val SUB_GAP_RATIO = 0.20f

        /** Unsung alpha. Was 0.3, which left most of a not-yet-sung line almost
         * invisible over a busy cover; the sweep still reads because the sung
         * side is fully opaque. */
        private const val DIM_FACTOR = 0.55f

        /** Alpha of the lines above and below the active one. */
        private const val CONTEXT_ALPHA = 0.88f

        /** Breathing room inside a row slot. No shadow is painted any more, so
         * this is pure padding around the glyphs. */
        private const val SHADOW_PAD = 10f

        /** Soft edge behind the playhead, as a fraction of the font size. The
         * player page uses 0.25; a hair wider reads better on a small window. */
        private const val FEATHER_RATIO = 0.30f

        /**
         * Height of one row slot, in pixels. Every row in the overlay uses this
         * exact height — including rows without a translation — so a scroll can
         * shift the whole stack by one slot and land perfectly.
         *
         * Mirrors [contentHeight] exactly: lyric box, gap, translation box, and
         * the extra leading from `lineSpacing` that separates one pair of rows
         * from the next.
         */
        internal fun slotHeight(config: LyricConfig, reserveSub: Boolean): Int {
            val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
            paint.textSize = config.fontSize
            val metrics = paint.fontMetrics
            var content = metrics.descent - metrics.ascent
            if (reserveSub) content += subGap(config) + subBoxHeight(config)
            content += (config.lineSpacing - 1f) * config.fontSize
            return ceil(content + SHADOW_PAD).toInt()
        }

        private fun subGap(config: LyricConfig): Float =
            config.fontSize * SUB_GAP_RATIO

        private fun subBoxHeight(config: LyricConfig): Float {
            val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
            paint.textSize = config.fontSize * SUB_SCALE
            val metrics = paint.fontMetrics
            return metrics.descent - metrics.ascent
        }
    }

    private val mainPaint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
    private val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)

    private var line: DesktopLine? = null
    private var positionMs = 0L
    private var active = false
    private var config: LyricConfig = LyricConfig.from(null)

    /** Left edge of every character, plus one trailing entry for the line end. */
    private var charEdges = FloatArray(0)
    private var baseline = 0f
    private var subBaseline = 0f
    private var subLineHeight = 0f
    private var extraLines: List<String> = emptyList()

    init {
        setWillNotDraw(false)
    }

    internal fun bind(line: DesktopLine?, position: Long, active: Boolean, config: LyricConfig) {
        this.line = line
        this.positionMs = position
        this.active = active
        this.config = config
        if (line == null) {
            charEdges = FloatArray(0)
            extraLines = emptyList()
            requestLayout()
            invalidate()
            return
        }
        rebuild(line)
        requestLayout()
        invalidate()
    }

    /** Per-frame path: only the playhead moved, so nothing needs re-measuring. */
    fun updatePosition(position: Long) {
        if (positionMs == position) return
        positionMs = position
        invalidate()
    }

    private fun rebuild(line: DesktopLine) {
        val size = config.fontSize
        mainPaint.textSize = size
        mainPaint.clearShadowLayer()
        subPaint.textSize = size * SUB_SCALE
        subPaint.clearShadowLayer()

        val subMetrics = subPaint.fontMetrics
        subLineHeight = subMetrics.descent - subMetrics.ascent

        // Only the translation rides under the lyric. The romanisation row is
        // deliberately dropped: on a small always-on-top overlay it doubles the
        // height and fights the main line for attention.
        extraLines = buildList {
            line.translation?.takeIf { it.isNotBlank() }?.let { add(it) }
        }

        val text = line.text
        charEdges = FloatArray(text.length + 1)
        var x = 0f
        for (index in text.indices) {
            charEdges[index] = x
            x += mainPaint.measureText(text, index, index + 1)
        }
        charEdges[text.length] = x
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val contentHeight = contentHeight()
        val slot = if (MeasureSpec.getMode(heightMeasureSpec) == MeasureSpec.EXACTLY) {
            MeasureSpec.getSize(heightMeasureSpec).toFloat()
        } else {
            ceil(contentHeight + SHADOW_PAD)
        }
        // Centre the lyric + translation pair inside the fixed slot. The pair
        // keeps its own tight gap; the leftover becomes the air between one
        // lyric and the next, which is where the eye expects it.
        val top = (slot - contentHeight) / 2f
        val mainMetrics = mainPaint.fontMetrics
        baseline = top - mainMetrics.ascent
        val subMetrics = subPaint.fontMetrics
        subBaseline = baseline + mainMetrics.descent +
            config.fontSize * SUB_GAP_RATIO - subMetrics.ascent
        setMeasuredDimension(width, slot.toInt())
    }

    /** Lyric box + gap + translation box + the `lineSpacing` leading that
     * separates one pair of rows from the next. */
    private fun contentHeight(): Float {
        var height = mainPaint.fontMetrics.descent - mainPaint.fontMetrics.ascent
        if (extraLines.isNotEmpty()) {
            height += config.fontSize * SUB_GAP_RATIO + subLineHeight
        }
        height += (config.lineSpacing - 1f) * config.fontSize
        return height
    }

    override fun onDraw(canvas: Canvas) {
        val current = line ?: return
        if (current.text.isEmpty() || charEdges.size < 2) return

        val peak = if (active) 1f else CONTEXT_ALPHA
        val sweep = active && config.wordColoring && current.words.isNotEmpty()

        if (sweep) {
            val front = frontX(current)
            val feather = mainPaint.textSize * FEATHER_RATIO
            val fadeStart = max(0f, front - feather)
            val fadeEnd = max(fadeStart + 0.5f, front)
            mainPaint.shader = LinearGradient(
                fadeStart,
                0f,
                fadeEnd,
                0f,
                config.playedColor,
                withAlpha(config.playedColor, DIM_FACTOR),
                Shader.TileMode.CLAMP,
            )
            // The gradient lives in absolute x, so one drawText call over the
            // whole line already samples the band per pixel — no per-glyph
            // loop, so no glyph ever moves off the baseline.
            canvas.drawText(current.text, 0, current.text.length, 0f, baseline, mainPaint)
            mainPaint.shader = null
        } else {
            mainPaint.color = if (active) {
                config.playedColor
            } else {
                withAlpha(config.unplayColor, CONTEXT_ALPHA)
            }
            canvas.drawText(current.text, 0, current.text.length, 0f, baseline, mainPaint)
        }

        if (extraLines.isNotEmpty()) {
            subPaint.color = withAlpha(config.unplayColor, 0.92f * peak)
            var y = subBaseline
            extraLines.forEach { text ->
                canvas.drawText(text, 0f, y, subPaint)
                y += subLineHeight
            }
        }
    }

    /** Absolute playhead mapped to a pixel x through the character grid. */
    private fun frontX(line: DesktopLine): Float = charToX(sweepFront(line, positionMs))

    private fun sweepFront(line: DesktopLine, position: Long): Float {
        val end = line.text.length.toFloat()
        if (line.words.isEmpty()) return end
        var front = line.words.first().charStart.toFloat()
        for (word in line.words) {
            if (position < word.startMs) return front
            if (position < word.endMs) {
                val progress = (position - word.startMs).toFloat() /
                    max(1L, word.endMs - word.startMs)
                return word.charStart + (word.charEnd - word.charStart) * progress
            }
            front = word.charEnd.toFloat()
        }
        return end
    }

    private fun charToX(front: Float): Float {
        if (charEdges.size < 2) return 0f
        val maxIndex = charEdges.size - 1
        val clamped = front.coerceIn(0f, maxIndex.toFloat())
        val index = clamped.toInt().coerceAtMost(maxIndex - 1)
        val fraction = clamped - index
        return charEdges[index] + (charEdges[index + 1] - charEdges[index]) * fraction
    }

    private fun withAlpha(color: Int, factor: Float): Int {
        val alpha = (Color.alpha(color) * factor).toInt().coerceIn(0, 255)
        return Color.argb(alpha, Color.red(color), Color.green(color), Color.blue(color))
    }
}
