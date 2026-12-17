package com.cyshine.music

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.view.animation.LinearInterpolator
import com.cyshine.music.R
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.cosh
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sinh
import kotlin.math.sqrt

data class DesktopWord(
    val text: String,
    val startMs: Long,
    val endMs: Long,
    /** Character range this word occupies inside the display text. */
    val charStart: Int = 0,
    val charEnd: Int = 0,
)

data class DesktopLine(
    val text: String,
    val translation: String?,
    val roman: String?,
    val startMs: Long,
    val endMs: Long,
    val words: List<DesktopWord>,
)

internal data class LyricConfig(
    val singleLine: Boolean,
    val showContext: Boolean,
    val showToggleAnima: Boolean,
    val maxLines: Int,
    val wordColoring: Boolean,
    val fontSize: Float,
    val lineSpacing: Float,
    val unplayColor: Int,
    val playedColor: Int,
    val shadowColor: Int,
    val alpha: Float,
    val hideWhenForeground: Boolean,
    val locked: Boolean,
    val xPercent: Int,
    val yPercent: Int,
    val widthPercent: Int,
) {
    companion object {
        fun from(map: Map<*, *>?): LyricConfig {
            fun int(key: String, fallback: Int) = (map?.get(key) as? Number)?.toInt() ?: fallback
            fun float(key: String, fallback: Float) = (map?.get(key) as? Number)?.toFloat() ?: fallback
            fun bool(key: String, fallback: Boolean) = map?.get(key) as? Boolean ?: fallback
            fun color(key: String, fallback: Int): Int {
                val raw = (map?.get(key) as? Number)?.toInt() ?: return fallback
                return raw
            }
            return LyricConfig(
                singleLine = bool("singleLine", false),
                showContext = bool("showContext", true),
                showToggleAnima = bool("showToggleAnima", true),
                maxLines = int("maxLines", 2).coerceIn(1, 5),
                wordColoring = bool("wordColoring", true),
                fontSize = float("fontSize", 18f).coerceIn(10f, 48f),
                lineSpacing = float("lineSpacing", 1f).coerceIn(0.6f, 2.5f),
                unplayColor = color("unplayColor", Color.WHITE),
                playedColor = color("playedColor", Color.parseColor("#07C556")),
                shadowColor = color("shadowColor", Color.parseColor("#99000000")),
                alpha = float("alpha", 1f).coerceIn(0.2f, 1f),
                hideWhenForeground = bool("hideWhenForeground", true),
                locked = bool("locked", false),
                xPercent = int("x", 8).coerceIn(0, 90),
                yPercent = int("y", 62).coerceIn(0, 95),
                widthPercent = int("width", 80).coerceIn(30, 100),
            )
        }
    }
}

/**
 * System-level floating lyric window. The window is owned by the application
 * context, so it survives Activity recreation (rotation, task switch) and is
 * only destroyed when [hide] or [dispose] is called.
 *
 * Rendering mirrors the LX Music desktop lyric: a fixed-height stack of text
 * rows, the active row scaled up, per-character karaoke colouring driven by a
 * 60fps ticker over reusable spans, and a scroll transition on line change.
 */
object DesktopLyricOverlay {
    private const val TAG = "DesktopLyricOverlay"
    /** ~60fps, matching the in-app karaoke renderer. */
    private const val WORD_TICK_MS = 16L

    /** Line-change spring. Stiffness 260 settles a row in ~440 ms; critical
     * damping (ζ = 1) is the sweet spot between the old over-damped 1.1, which
     * left a slow tail, and a stiffer spring, which would no longer read as
     * motion at all. */
    private const val SCROLL_STIFFNESS = 260f
    private const val SCROLL_DAMPING = 1f
    /** Base delay before a row starts, eased per row by [SCROLL_DELAY_DECAY].
     * At decay 1 the steps are uniform. */
    private const val SCROLL_ROW_DELAY_MS = 36f
    private const val SCROLL_DELAY_DECAY = 1f
    /** Remaining travel, in px, below which a row counts as settled. */
    private const val SCROLL_SETTLE_PX = 0.4f

    private var appContext: Context? = null
    private var windowManager: WindowManager? = null
    private var root: View? = null
    private var rowContainer: LinearLayout? = null
    private var params: WindowManager.LayoutParams? = null
    private val rows = mutableListOf<DesktopLyricLineView>()
    private val handler = Handler(Looper.getMainLooper())

    private var config = LyricConfig.from(null)
    private var lines: List<DesktopLine> = emptyList()
    private var lineStarts = longArrayOf()
    private var playing = false
    private var startElapsed = 0L
    private var startPosition = 0L
    private var activeIndex = -1
    /** Whether the user has enabled the desktop lyric feature at all. */
    private var enabled = false
    /** Whether the app Activity is currently in the foreground. Starts false
     * so a cold start that goes straight to background (e.g. head-unit auto
     * play) still shows the lyric until onResume reports the foreground. */
    private var appInForeground = false
    /** Whether the overlay view is actually attached to the window manager. */
    private var attached = false
    /** Running scroll transition, plus the direction it is travelling in. */
    private var scrollAnimator: ValueAnimator? = null
    private var scrollDirection = 0

    /** Visible rows in the window, and the row pool: one spare row above and
     * one below so a one-slot shift never exposes an empty band. */
    private var rowCount = 1
    private var poolCount = 3
    /** Pixel height of every row slot. Identical for all rows. */
    private var rowHeight = 0f
    /** Whether rows reserve space for a translation under the lyric. */
    private var reserveSub = false
    /** Natural frequency of the line-change spring, rad/s. */
    private val scrollOmega = sqrt(SCROLL_STIFFNESS)
    /** Per-row start delay of the running transition, in ms. */
    private var scrollDelays = FloatArray(0)

    private val tickRunnable = object : Runnable {
        override fun run() {
            if (!enabled || !attached || !playing) return
            render()
            handler.postDelayed(this, WORD_TICK_MS)
        }
    }

    fun attach(context: Context) {
        appContext = context.applicationContext
    }

    fun hasPermission(): Boolean {
        val context = appContext ?: return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            Settings.canDrawOverlays(context)
    }

    fun isShowing(): Boolean = attached

    /**
     * Called from the Activity's onResume/onPause. The Activity lifecycle is
     * the reliable foreground signal even when the Dart isolate is suspended
     * during background playback.
     */
    fun setAppForeground(foreground: Boolean) {
        if (appInForeground == foreground) return
        appInForeground = foreground
        applyVisibility()
    }

    fun show(map: Map<*, *>?, lyricLines: List<Map<*, *>>?, positionMs: Long, isPlaying: Boolean) {
        val context = appContext ?: return
        config = LyricConfig.from(map)
        setLyricsInternal(lyricLines)
        enabled = true
        startPosition = positionMs.coerceAtLeast(0)
        startElapsed = SystemClock.elapsedRealtime()
        playing = isPlaying && lines.isNotEmpty()
        applyVisibility()
        if (attached) render(force = true)
    }

    fun hide() {
        enabled = false
        playing = false
        handler.removeCallbacks(tickRunnable)
        applyVisibility()
    }

    fun dispose() {
        enabled = false
        playing = false
        handler.removeCallbacks(tickRunnable)
        scrollAnimator?.cancel()
        scrollDirection = 0
        detachWindow()
    }

    /** Attach or detach the window to match the enabled + foreground state. */
    private fun applyVisibility() {
        val shouldShow = enabled && (!config.hideWhenForeground || !appInForeground)
        if (shouldShow) {
            attachWindow()
            if (attached) render(force = true)
            if (playing) {
                handler.removeCallbacks(tickRunnable)
                handler.postDelayed(tickRunnable, WORD_TICK_MS)
            }
        } else {
            detachWindow()
        }
    }

    @SuppressLint("InflateParams")
    private fun attachWindow() {
        if (attached) return
        val context = appContext ?: return
        windowManager = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        val view = LayoutInflater.from(context).inflate(R.layout.desktop_lyric_overlay, null)
        root = view
        rowContainer = view.findViewById(R.id.desktop_lyric_rows)
        buildRows()

        val displayMetrics = context.resources.displayMetrics
        val width = (displayMetrics.widthPixels * config.widthPercent / 100f).toInt()
        val layoutParams = WindowManager.LayoutParams(
            width,
            (rowHeight * rowCount).toInt() + view.paddingTop + view.paddingBottom,
            overlayType(),
            windowFlags(),
            PixelFormat.TRANSLUCENT,
        )
        layoutParams.gravity = Gravity.TOP or Gravity.START
        layoutParams.x = (displayMetrics.widthPixels * config.xPercent / 100f).toInt()
        layoutParams.y = (displayMetrics.heightPixels * config.yPercent / 100f).toInt()
        layoutParams.alpha = config.alpha
        params = layoutParams

        view.setOnTouchListener { v, event -> handleTouch(event, v, layoutParams) }
        try {
            windowManager?.addView(view, layoutParams)
            attached = true
        } catch (error: Exception) {
            attached = false
        }
        applyConfigToView()
    }

    /** Remove only the view; keep lyrics, clock and state so returning to the
     * background restores the exact current line immediately. */
    private fun detachWindow() {
        if (!attached) return
        handler.removeCallbacks(tickRunnable)
        scrollAnimator?.cancel()
        scrollDirection = 0
        try {
            root?.let { windowManager?.removeView(it) }
        } catch (_: Exception) {
        }
        root = null
        rowContainer = null
        rows.clear()
        params = null
        windowManager = null
        attached = false
    }

    fun setLyrics(lyricLines: List<Map<*, *>>?) {
        setLyricsInternal(lyricLines)
        if (attached) {
            activeIndex = findLine(currentPosition())
            render(force = true)
        }
    }

    private fun setLyricsInternal(lyricLines: List<Map<*, *>>?) {
        val parsed = mutableListOf<DesktopLine>()
        lyricLines?.forEach { raw ->
            val text = raw["text"] as? String ?: return@forEach
            val start = (raw["startMs"] as? Number)?.toLong() ?: return@forEach
            val end = (raw["endMs"] as? Number)?.toLong() ?: (start + 4000)
            val translation = raw["translation"] as? String
            val roman = raw["roman"] as? String
            val words = mutableListOf<DesktopWord>()
            @Suppress("UNCHECKED_CAST")
            val rawWords = raw["words"] as? List<Map<*, *>>
            var cursor = 0
            rawWords?.forEach { word ->
                val wordText = word["text"] as? String ?: return@forEach
                val wordStart = (word["startMs"] as? Number)?.toLong() ?: return@forEach
                val wordEnd = (word["endMs"] as? Number)?.toLong() ?: (wordStart + 200)
                words.add(
                    DesktopWord(wordText, wordStart, wordEnd, cursor, cursor + wordText.length),
                )
                cursor += wordText.length
            }
            // The karaoke renderer draws the timed words. Only trust word
            // colouring when the timed words reproduce the whole line text;
            // otherwise incomplete timestamps would drop part of the line.
            val timedText = words.joinToString("") { it.text }
            val usableWords = if (timedText == text) words else emptyList()
            val displayText = if (usableWords.isEmpty()) text else timedText
            parsed.add(
                DesktopLine(displayText, translation, roman, start, max(end, start + 1), usableWords),
            )
        }
        parsed.sortBy { it.startMs }
        lines = parsed
        lineStarts = LongArray(lines.size) { lines[it].startMs }
        activeIndex = -1
    }

    fun setPlaying(positionMs: Long, isPlaying: Boolean) {
        startPosition = positionMs.coerceAtLeast(0)
        startElapsed = SystemClock.elapsedRealtime()
        playing = isPlaying && lines.isNotEmpty()
        handler.removeCallbacks(tickRunnable)
        if (attached) {
            activeIndex = findLine(currentPosition())
            render(force = true)
        }
        // The clock is derived from elapsedRealtime, so it keeps advancing
        // while the window is hidden in the foreground. Only the ticker that
        // repaints word colours needs the window to be attached.
        if (playing && attached) handler.postDelayed(tickRunnable, WORD_TICK_MS)
    }

    fun pause() {
        startPosition = currentPosition()
        playing = false
        handler.removeCallbacks(tickRunnable)
    }

    fun updateConfig(map: Map<*, *>?) {
        val previous = config
        config = LyricConfig.from(map)
        if (previous.hideWhenForeground != config.hideWhenForeground) {
            applyVisibility()
        }
        params?.let { p ->
            p.alpha = config.alpha
            p.flags = windowFlags()
            p.x = (appContext!!.resources.displayMetrics.widthPixels * config.xPercent / 100f).toInt()
            p.y = (appContext!!.resources.displayMetrics.heightPixels * config.yPercent / 100f).toInt()
            try { windowManager?.updateViewLayout(root, p) } catch (_: Exception) {}
        }
        applyConfigToView()
        if (previous.maxLines != config.maxLines ||
            previous.singleLine != config.singleLine ||
            previous.showContext != config.showContext
        ) buildRows()
        if (attached) render(force = true)
    }

    fun currentPosition(): Long =
        if (playing) startPosition + (SystemClock.elapsedRealtime() - startElapsed) else startPosition

    private fun overlayType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

    private fun windowFlags(): Int {
        var flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        if (config.locked) flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        return flags
    }

    private fun buildRows() {
        val container = rowContainer ?: return
        container.removeAllViews()
        rows.clear()
        scrollAnimator?.cancel()
        scrollAnimator = null
        scrollDirection = 0

        rowCount = visibleRowCount()
        // Two spare slots: the row above and the row below the window. A scroll
        // reveals one of them while the whole stack travels one slot.
        poolCount = rowCount + 2
        reserveSub = lines.any { !it.translation.isNullOrBlank() }
        rowHeight = DesktopLyricLineView.slotHeight(config, reserveSub).toFloat()
        val slot = rowHeight.toInt()

        repeat(poolCount) {
            val row = DesktopLyricLineView(appContext!!)
            row.layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                slot,
            )
            // Scale from the left edge: a shrunk context row then stays flush
            // with the active row instead of drifting right.
            row.pivotX = 0f
            row.pivotY = rowHeight / 2f
            container.addView(row)
            rows.add(row)
        }
        container.layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            slot * poolCount,
        )
        // Rows may paint past their own bounds when the active one is scaled
        // up; only the window edge should clip them.
        container.clipChildren = false
        container.clipToPadding = false
        container.translationY = -rowHeight
        applyWindowHeight()
    }

    /** Window height follows the visible rows, not the (taller) row pool. */
    private fun applyWindowHeight() {
        val view = root ?: return
        val layoutParams = params ?: return
        val height = (rowHeight * rowCount).toInt() + view.paddingTop + view.paddingBottom
        if (layoutParams.height == height) return
        layoutParams.height = height
        try {
            windowManager?.updateViewLayout(view, layoutParams)
        } catch (_: Exception) {
        }
    }

    private fun visibleRowCount(): Int =
        if (config.singleLine || !config.showContext) 1 else config.maxLines

    private fun findLine(position: Long): Int {
        if (lineStarts.isEmpty()) return -1
        var low = 0
        var high = lineStarts.size - 1
        while (low <= high) {
            val mid = (low + high) ushr 1
            val start = lineStarts[mid]
            val end = if (mid + 1 < lineStarts.size) lineStarts[mid + 1] else lines[mid].endMs
            if (position < start) {
                high = mid - 1
            } else if (position >= end && mid < lineStarts.size - 1) {
                low = mid + 1
            } else {
                return mid
            }
        }
        return (high + 1).coerceIn(0, lineStarts.size - 1)
    }

    private fun render(force: Boolean = false) {
        if (!attached) return
        val position = currentPosition()
        val index = findLine(position)
        if (!force && index == activeIndex) {
            // Keep the karaoke sweep running, but never let the 16 ms ticker
            // cut a scroll transition short.
            updateWordColors(position)
            return
        }
        // A new line landed mid-transition: finish the previous one first so
        // the stack still starts from a known offset.
        settleScroll()
        val previous = activeIndex
        val direction = when {
            previous < 0 || index == previous -> 0
            index > previous -> 1
            else -> -1
        }
        activeIndex = index
        if (direction != 0 && config.showToggleAnima) {
            // Bind the picture as it looked before the advance: the same rows,
            // with the incoming line parked in the off-screen slot it will
            // travel in from.
            renderWindow(position, contentShift = -direction)
            startScroll(direction)
        } else {
            renderWindow(position, contentShift = 0)
            rowContainer?.translationY = -rowHeight
            rows.forEach { it.translationY = 0f }
        }
    }

    private fun renderWindow(position: Long, contentShift: Int) {
        if (needsRebuild()) buildRows()
        if (lines.isEmpty()) {
            rows.forEach { it.bind(null, position, false, config) }
            return
        }
        val base = activeIndex - indexInWindow(activeIndex, rowCount)
        for (slot in 0 until poolCount) {
            // Row 0 is the off-screen row above the window, so the row drawn at
            // the top of the window is pool index 1.
            val lineIndex = base - 1 + slot + contentShift
            val row = rows[slot]
            if (lineIndex < 0 || lineIndex >= lines.size) {
                row.bind(null, position, false, config)
                row.scaleX = 1f
                row.scaleY = 1f
                continue
            }
            val active = lineIndex == activeIndex
            row.bind(lines[lineIndex], position, active, config)
            val scale = if (!active && !config.singleLine) {
                DesktopLyricLineView.CONTEXT_SCALE
            } else {
                1f
            }
            row.scaleX = scale
            row.scaleY = scale
        }
    }

    private fun indexInWindow(active: Int, count: Int): Int {
        if (config.singleLine) return 0
        val wanted = count / 2
        return wanted.coerceIn(0, min(count - 1, active))
    }

    /** Row pool, slot height and window height all depend on the config and on
     * whether the document carries translations. */
    private fun needsRebuild(): Boolean {
        if (rows.size != visibleRowCount() + 2) return true
        val reserve = lines.any { !it.translation.isNullOrBlank() }
        if (reserve != reserveSub) return true
        return DesktopLyricLineView.slotHeight(config, reserve) != rowHeight.toInt()
    }

    /**
     * Per-frame path while the active line is unchanged: hand the new playhead
     * to the one row that animates. The row repaints its gradient in place; no
     * text is re-laid-out and no view is re-measured.
     */
    private fun updateWordColors(position: Long) {
        if (activeIndex < 0 || activeIndex >= lines.size) return
        if (!config.wordColoring || lines[activeIndex].words.isEmpty()) return
        // Mid-transition the pool is bound one line off, so the active row sits
        // one slot further down than it does at rest.
        val shift = if (isScrolling()) scrollDirection else 0
        val rowIndex = indexInWindow(activeIndex, rowCount) + 1 + shift
        rows.getOrNull(rowIndex)?.updatePosition(position)
    }

    private fun isScrolling(): Boolean = scrollDirection != 0

    /**
     * Travels exactly one slot, one row at a time. Every row follows the same
     * spring, but each starts later than the row above it — 140 ms, then 101,
     * 73, 53 — so the move reads as a wave rolling down the stack.
     *
     * At the end the rows are rebound one line further while their offsets
     * return to zero — the two changes cancel out on screen, which is what
     * keeps the transition seamless.
     */
    private fun startScroll(direction: Int) {
        val container = rowContainer ?: return
        if (rowHeight <= 0f || rows.isEmpty()) return
        scrollAnimator?.cancel()
        scrollAnimator = null
        scrollDirection = direction
        container.translationY = -rowHeight
        rows.forEach { it.translationY = 0f }
        scrollDelays = buildDelays(rows.size)

        val settleMs = settleTimeMs()
        val total = (scrollDelays.lastOrNull() ?: 0f) + settleMs + 8f

        val animator = ValueAnimator.ofFloat(0f, 1f)
        animator.duration = total.toLong().coerceAtLeast(1L)
        animator.interpolator = LinearInterpolator()
        animator.addUpdateListener { value ->
            if (scrollDirection == 0) return@addUpdateListener
            applyScrollOffsets(value.animatedFraction * total, direction)
            if (value.animatedFraction >= 1f) settleScroll()
        }
        animator.start()
        scrollAnimator = animator
    }

    private fun buildDelays(count: Int): FloatArray {
        val result = FloatArray(count)
        var step = SCROLL_ROW_DELAY_MS
        for (index in 1 until count) {
            result[index] = result[index - 1] + step
            step /= SCROLL_DELAY_DECAY
        }
        return result
    }

    /** Spring release from `rowHeight` to 0 for every row, delayed by its
     * position in the stack. */
    private fun applyScrollOffsets(elapsedMs: Float, direction: Int) {
        for (index in rows.indices) {
            val delay = scrollDelays.getOrNull(index) ?: 0f
            val remaining = springRemaining((elapsedMs - delay) / 1000f)
            rows[index].translationY = -direction * (rowHeight - remaining)
        }
    }

    /**
     * Closed-form position of a unit spring released from [rowHeight] with zero
     * velocity, `seconds` after release. Three real cases, no integration, so
     * the cost is a couple of transcendentals per row per frame.
     */
    private fun springRemaining(seconds: Float): Float {
        if (seconds <= 0f) return rowHeight
        val t = seconds.toDouble()
        val wn = scrollOmega.toDouble()
        val zeta = SCROLL_DAMPING.toDouble()
        val y = when {
            zeta > 1.001 -> {
                // Over-damped: two real roots, the slow one owns the tail.
                val root = wn * sqrt(zeta * zeta - 1.0)
                rowHeight * exp(-zeta * wn * t) *
                    (cosh(root * t) + (zeta * wn / root) * sinh(root * t))
            }
            zeta < 0.999 -> {
                val wd = wn * sqrt(1.0 - zeta * zeta)
                rowHeight * exp(-zeta * wn * t) *
                    (cos(wd * t) + (zeta * wn / wd) * sin(wd * t))
            }
            else -> rowHeight * (1.0 + wn * t) * exp(-wn * t)
        }
        return y.toFloat()
    }

    /** Milliseconds until a row's residual travel drops below the visible
     * threshold, i.e. how long the spring needs to look finished. */
    private fun settleTimeMs(): Float {
        var t = 0f
        while (t < 6f) {
            if (abs(springRemaining(t)) <= SCROLL_SETTLE_PX) return t * 1000f
            t += 0.004f
        }
        return 1200f
    }

    private fun settleScroll() {
        if (scrollDirection == 0) return
        scrollDirection = 0
        val animator = scrollAnimator
        scrollAnimator = null
        animator?.cancel()
        val container = rowContainer ?: return
        container.translationY = -rowHeight
        rows.forEach { it.translationY = 0f }
        if (rows.size == poolCount && lines.isNotEmpty()) {
            renderWindow(currentPosition(), contentShift = 0)
        }
    }

    /**
     * Opacity lives on the window (`layoutParams.alpha`) only. It used to be
     * applied to the row container as well, which squared it — 70% became 49%
     * — and that is a large part of why the text looked washed out.
     */
    private fun applyConfigToView() {
        rowContainer?.alpha = 1f
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun handleTouch(event: MotionEvent, view: View, layoutParams: WindowManager.LayoutParams): Boolean {
        if (config.locked) return false
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                dragging = true
                lastX = event.rawX
                lastY = event.rawY
            }
            MotionEvent.ACTION_MOVE -> {
                if (!dragging) return false
                val dx = event.rawX - lastX
                val dy = event.rawY - lastY
                lastX = event.rawX
                lastY = event.rawY
                layoutParams.x += dx.toInt()
                layoutParams.y += dy.toInt()
                try { windowManager?.updateViewLayout(view, layoutParams) } catch (_: Exception) {}
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                dragging = false
                val metrics = appContext?.resources?.displayMetrics ?: return true
                config = config.copy(
                    xPercent = (layoutParams.x * 100f / metrics.widthPixels).toInt().coerceIn(0, 90),
                    yPercent = (layoutParams.y * 100f / metrics.heightPixels).toInt().coerceIn(0, 95),
                )
                onPositionChanged?.invoke(config.xPercent, config.yPercent)
            }
        }
        return true
    }

    private var dragging = false
    private var lastX = 0f
    private var lastY = 0f
    var onPositionChanged: ((Int, Int) -> Unit)? = null
}
