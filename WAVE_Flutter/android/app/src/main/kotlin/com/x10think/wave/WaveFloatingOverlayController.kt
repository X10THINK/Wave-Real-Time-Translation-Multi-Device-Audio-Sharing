package com.x10think.wave

import android.content.Context
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.SeekBar
import android.widget.TextView
import android.provider.Settings

/**
 * WAVE's compact, opaque white + teal floating controls.
 * This is a normal application overlay, not an AccessibilityService.
 * The owning Audio Share / Call foreground service keeps the feature alive.
 */
internal class WaveFloatingOverlayController(
    context: Context,
    private val onAction: (String, Int) -> Unit,
) {
    data class Config(
        val feature: String,
        val role: String,
        val title: String,
        val status: String,
        val connected: Int = 0,
        val network: String = "",
        val micEnabled: Boolean = false,
        val playing: Boolean = false,
        val volume: Float = .8f,
        val caller: String = "",
        val startedAt: Long = 0L,
        val muted: Boolean = false,
        val speaker: Boolean = true,
    )

    private val appContext = context.applicationContext
    private val manager = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = appContext.getSharedPreferences("wave_floating_controls", Context.MODE_PRIVATE)
    private var root: View? = null
    private var params: WindowManager.LayoutParams? = null
    private var config: Config? = null
    private var expanded = false
    private val density = appContext.resources.displayMetrics.density
    private val touchSlop = ViewConfiguration.get(appContext).scaledTouchSlop

    private fun dp(value: Int): Int = (value * density).toInt()

    private fun panelBackground(): GradientDrawable = GradientDrawable().apply {
        setColor(0xFFFFFFFF.toInt())
        cornerRadius = dp(24).toFloat()
        setStroke(dp(2), 0xFF00A8A3.toInt())
    }

    private fun pillBackground(fill: Int = 0xFFE8FAFD.toInt()): GradientDrawable = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = dp(18).toFloat()
        setStroke(dp(1), 0xFFB7E9E5.toInt())
    }

    fun showAudio(state: Map<String, Any?>, mode: String, roomName: String, micEnabled: Boolean) {
        if (!Settings.canDrawOverlays(appContext) || prefs.getBoolean("userHidden", false)) return
        val host = state["host"] == true
        val connected = (state["connected"] as? Number)?.toInt() ?: 0
        val volume = (state["volume"] as? Number)?.toFloat()?.coerceIn(0f, 1f) ?: .8f
        val playing = state["playbackEnabled"] != false
        val method = when (mode) { "bluetooth" -> "Bluetooth"; "hotspot" -> "Hotspot"; else -> "Wi-Fi" }
        prefs.edit().putBoolean("visible", true).putString("activeFeature", "audio").apply()
        config = Config(
            feature = "audio",
            role = if (host) "Host" else "Receiver",
            title = "WAVE · Audio Share",
            status = if (state["running"] == true) "LIVE" else "Connecting",
            connected = connected,
            network = method,
            micEnabled = micEnabled,
            playing = playing,
            volume = volume,
        )
        render()
    }

    fun showCall(caller: String, startedAt: Long, muted: Boolean, speaker: Boolean) {
        if (!Settings.canDrawOverlays(appContext) || prefs.getBoolean("userHidden", false)) return
        prefs.edit().putBoolean("visible", true).putString("activeFeature", "call").apply()
        config = Config(
            feature = "call",
            role = "One-to-one",
            title = "WAVE Calls",
            status = "LIVE",
            caller = caller,
            startedAt = startedAt,
            muted = muted,
            speaker = speaker,
        )
        render()
    }

    fun hide() {
        prefs.edit().putBoolean("visible", false).putString("activeFeature", "").apply()
        val current = root ?: return
        try { manager.removeView(current) } catch (_: Exception) {}
        root = null
        params = null
    }

    fun hideByUser() {
        prefs.edit().putBoolean("userHidden", true).apply()
        hide()
    }

    fun hideForForeground() {
        prefs.edit().putBoolean("userHidden", false).apply()
        hide()
    }

    fun release() = hide()

    fun onConfigurationChanged() {
        if (root != null && config != null) render()
    }

    private fun render() {
        if (!Settings.canDrawOverlays(appContext)) {
            hide()
            return
        }
        val data = config ?: return
        val width = if (expanded) dp(284) else dp(60)
        val height = if (expanded) WindowManager.LayoutParams.WRAP_CONTENT else dp(60)
        val view = if (expanded) buildExpanded(data) else buildCollapsed(data)
        view.elevation = dp(10).toFloat()
        val existing = root
        val layout = params ?: WindowManager.LayoutParams(
            width,
            height,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = prefs.getInt("x", dp(12))
            y = prefs.getInt("y", dp(220))
        }
        layout.width = width
        layout.height = height
        val metrics = appContext.resources.displayMetrics
        layout.x = layout.x.coerceIn(0, (metrics.widthPixels - width).coerceAtLeast(0))
        layout.y = layout.y.coerceIn(0, (metrics.heightPixels - dp(80)).coerceAtLeast(0))
        prefs.edit().putInt("x", layout.x).putInt("y", layout.y).apply()
        params = layout
        if (existing != null) {
            try {
                manager.removeView(existing)
            } catch (_: Exception) {}
        }
        root = view
        try {
            manager.addView(view, layout)
        } catch (_: Exception) {
            root = null
            params = null
        }
    }

    private fun buildCollapsed(data: Config): View {
        val bubble = FrameLayout(appContext).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xFF00686C.toInt())
                setStroke(dp(3), 0xFF03D9D2.toInt())
            }
            contentDescription = "WAVE ${if (data.feature == "call") "Calls" else "Audio Share"} LIVE floating controls. Tap to expand, drag to move."
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            minimumWidth = dp(56)
            minimumHeight = dp(56)
        }
        bubble.addView(TextView(appContext).apply {
            text = "W"
            textSize = 24f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setTextColor(0xFFFFFFFF.toInt())
            contentDescription = "WAVE"
        }, FrameLayout.LayoutParams(-1, -1))
        bubble.addView(View(appContext).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xFF20C997.toInt())
                setStroke(dp(2), 0xFFFFFFFF.toInt())
            }
            contentDescription = "LIVE"
        }, FrameLayout.LayoutParams(dp(12), dp(12), Gravity.TOP or Gravity.END).apply {
            topMargin = dp(3)
            marginEnd = dp(3)
        })
        attachDrag(bubble) { expanded = true; render() }
        return bubble
    }

    private fun buildExpanded(data: Config): View {
        val panel = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(12))
            background = panelBackground()
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            contentDescription = "WAVE floating quick controls"
        }
        val header = LinearLayout(appContext).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val logo = TextView(appContext).apply {
            text = "W"
            gravity = Gravity.CENTER
            textSize = 17f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(0xFFFFFFFF.toInt())
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xFF00686C.toInt())
            }
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(36))
            contentDescription = "WAVE"
        }
        val heading = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(9), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0, dp(42), 1f)
        }
        heading.addView(label(data.title, 14f, 0xFF101732.toInt(), true))
        heading.addView(label(data.status, 10f, 0xFF008A82.toInt(), true))
        val collapse = smallHeaderButton("⌄", "Collapse WAVE controls") {
            expanded = false
            render()
        }
        val hide = smallHeaderButton("×", "Hide floating controls until WAVE is reopened") { hideByUser() }
        header.addView(logo)
        header.addView(heading)
        header.addView(collapse)
        header.addView(hide)
        attachDrag(header) { expanded = false; render() }
        panel.addView(header)

        val details = when (data.feature) {
            "call" -> "${data.caller.ifBlank { "WAVE User" }} · ${elapsed(data.startedAt)}"
            else -> "${data.role} · ${data.network} · ${data.connected} connected"
        }
        val status = label(details, 11f, 0xFF55647B.toInt(), false).apply {
            setPadding(dp(3), dp(9), dp(3), dp(10))
        }
        panel.addView(status)

        when (data.feature) {
            "call" -> {
                val row = actionRow(
                    actionTile(if (data.muted) "Mic Off" else "Mute", if (data.muted) "Mic" else "Mute") { onAction("call_toggle_mute", 0) },
                    actionTile(if (data.speaker) "Speaker On" else "Speaker", "Audio") { onAction("call_toggle_speaker", 0) },
                    actionTile("End Call", "End", destructive = true) { onAction("call_end", 0) },
                )
                panel.addView(row)
            }
            else -> if (data.role == "Host") {
                panel.addView(actionRow(
                    actionTile(if (data.micEnabled) "Mute" else "Unmute", "Mic") { onAction("toggle_mic", 0) },
                    actionTile(if (data.playing) "Pause" else "Resume", if (data.playing) "Ⅱ" else "▶") { onAction("toggle_audio", 0) },
                    actionTile("Devices", "▦") { onAction("open_devices", 0) },
                    actionTile("Stop", "×", destructive = true) { onAction("stop_session", 0) },
                ))
            } else {
                panel.addView(label("Receiver volume", 11f, 0xFF101732.toInt(), true))
                val volumeRow = LinearLayout(appContext).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                }
                val slider = SeekBar(appContext).apply {
                    max = 100
                    progress = (data.volume * 100).toInt()
                    progressTintList = android.content.res.ColorStateList.valueOf(0xFF00686C.toInt())
                    thumbTintList = android.content.res.ColorStateList.valueOf(0xFF00A8A3.toInt())
                    contentDescription = "Audio Share receiver volume"
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
                    layoutParams = LinearLayout.LayoutParams(0, dp(48), 1f)
                    setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                        override fun onProgressChanged(seekBar: SeekBar?, progress: Int, fromUser: Boolean) {
                            if (fromUser) onAction("receiver_volume", progress)
                        }
                        override fun onStartTrackingTouch(seekBar: SeekBar?) {}
                        override fun onStopTrackingTouch(seekBar: SeekBar?) {}
                    })
                }
                volumeRow.addView(slider)
                panel.addView(volumeRow)
                panel.addView(actionRow(
                    actionTile("Devices", "▦") { onAction("open_devices", 0) },
                    actionTile("Leave", "×", destructive = true) { onAction("stop_session", 0) },
                ))
            }
        }
        return panel
    }

    private fun label(text: String, size: Float, color: Int, bold: Boolean): TextView = TextView(appContext).apply {
        this.text = text
        textSize = size
        setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
        maxLines = 1
        ellipsize = android.text.TextUtils.TruncateAt.END
        gravity = Gravity.CENTER_VERTICAL
        contentDescription = text
    }

    private fun smallHeaderButton(text: String, description: String, action: () -> Unit): TextView = TextView(appContext).apply {
        this.text = text
        textSize = 23f
        gravity = Gravity.CENTER
        setTextColor(0xFF00686C.toInt())
        background = pillBackground()
        contentDescription = description
        isFocusable = true
        minimumWidth = dp(40)
        minimumHeight = dp(40)
        setOnClickListener { action() }
        layoutParams = LinearLayout.LayoutParams(dp(40), dp(40)).apply { marginStart = dp(5) }
    }

    private fun actionRow(vararg buttons: View): LinearLayout = LinearLayout(appContext).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER
        buttons.forEach { button ->
            addView(button, LinearLayout.LayoutParams(0, dp(54), 1f).apply {
                marginStart = dp(3)
                marginEnd = dp(3)
            })
        }
    }

    private fun actionTile(title: String, glyph: String, destructive: Boolean = false, action: () -> Unit): View =
        LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = pillBackground(if (destructive) 0xFFFFECEE.toInt() else 0xFFE8FAFD.toInt())
            minimumWidth = dp(48)
            minimumHeight = dp(50)
            isFocusable = true
            contentDescription = title
            addView(TextView(appContext).apply {
                text = glyph
                gravity = Gravity.CENTER
                textSize = 17f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(if (destructive) 0xFFC62838.toInt() else 0xFF00686C.toInt())
            })
            addView(TextView(appContext).apply {
                text = title
                gravity = Gravity.CENTER
                textSize = 9f
                maxLines = 1
                setTextColor(if (destructive) 0xFFC62838.toInt() else 0xFF00686C.toInt())
            })
            setOnClickListener { action() }
        }

    private fun attachDrag(view: View, onTap: () -> Unit) {
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        view.setOnTouchListener { _, event ->
            val layout = params ?: return@setOnTouchListener false
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    startX = layout.x
                    startY = layout.y
                    dragging = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && (kotlin.math.abs(dx) > touchSlop || kotlin.math.abs(dy) > touchSlop)) dragging = true
                    if (dragging) {
                        val width = root?.width ?: dp(if (expanded) 284 else 60)
                        val height = root?.height ?: dp(60)
                        val metrics = appContext.resources.displayMetrics
                        layout.x = (startX + dx.toInt()).coerceIn(0, (metrics.widthPixels - width).coerceAtLeast(0))
                        layout.y = (startY + dy.toInt()).coerceIn(0, (metrics.heightPixels - height - dp(24)).coerceAtLeast(0))
                        try { root?.let { manager.updateViewLayout(it, layout) } } catch (_: Exception) {}
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (dragging) snapAndSave() else onTap()
                    true
                }
                else -> true
            }
        }
    }

    private fun snapAndSave() {
        val layout = params ?: return
        val metrics = appContext.resources.displayMetrics
        val width = root?.width ?: dp(if (expanded) 284 else 60)
        val center = layout.x + width / 2
        layout.x = if (center < metrics.widthPixels / 2) dp(8) else (metrics.widthPixels - width - dp(8)).coerceAtLeast(0)
        layout.y = layout.y.coerceIn(dp(8), (metrics.heightPixels - (root?.height ?: dp(60)) - dp(24)).coerceAtLeast(dp(8)))
        prefs.edit().putInt("x", layout.x).putInt("y", layout.y).apply()
        try { root?.let { manager.updateViewLayout(it, layout) } } catch (_: Exception) {}
    }

    private fun elapsed(startedAt: Long): String {
        if (startedAt <= 0L) return "Connected"
        val seconds = ((System.currentTimeMillis() - startedAt).coerceAtLeast(0L) / 1000L).toInt()
        return "%02d:%02d".format(seconds / 60, seconds % 60)
    }
}
