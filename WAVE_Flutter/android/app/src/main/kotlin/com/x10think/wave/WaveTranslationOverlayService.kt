package com.x10think.wave

import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

/** Optional WAVE translation bubble. Requires the user's explicit overlay permission. */
class WaveTranslationOverlayService : Service() {
    companion object {
        const val ACTION_SHOW = "com.x10think.wave.TRANSLATION_OVERLAY_SHOW"
        const val ACTION_UPDATE = "com.x10think.wave.TRANSLATION_OVERLAY_UPDATE"
        const val ACTION_HIDE = "com.x10think.wave.TRANSLATION_OVERLAY_HIDE"
    }

    private var windowManager: WindowManager? = null
    private var bubble: android.view.View? = null
    private var expanded = false
    private var micEnabled = false
    private var sessionTitle = "WAVE Translate"

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_HIDE -> {
                removeBubble()
                stopSelf()
            }
            ACTION_UPDATE -> {
                micEnabled = intent.getBooleanExtra("micEnabled", micEnabled)
                if (intent.hasExtra("title")) sessionTitle = intent.getStringExtra("title") ?: sessionTitle
                if (bubble != null) render()
            }
            ACTION_SHOW -> {
                if (!Settings.canDrawOverlays(this)) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                micEnabled = intent.getBooleanExtra("micEnabled", false)
                sessionTitle = intent.getStringExtra("title") ?: "WAVE Translate"
                render()
            }
        }
        return START_NOT_STICKY
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private fun circle(color: Int): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.OVAL
        setColor(color)
        setStroke(dp(1), 0xCCFFFFFF.toInt())
    }

    private fun control(text: String, color: Int, action: () -> Unit): TextView = TextView(this).apply {
        this.text = text
        textSize = 19f
        setTextColor(0xFFFFFFFF.toInt())
        gravity = Gravity.CENTER
        background = circle(color)
        setOnClickListener { action() }
        layoutParams = LinearLayout.LayoutParams(dp(46), dp(46)).apply {
            bottomMargin = dp(7)
        }
        contentDescription = text
    }

    private var edgeY = 0
    private var leftEdge = false
    private fun render() {
        if (!Settings.canDrawOverlays(this)) return
        val manager = windowManager ?: return
        val view = if (expanded) buildExpanded() else buildCollapsed()
        val params = WindowManager.LayoutParams(
            if (expanded) dp(54) else dp(50),
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = (if (leftEdge) Gravity.LEFT else Gravity.RIGHT) or Gravity.CENTER_VERTICAL
            x = dp(8)
            y = edgeY
        }
        if (!expanded) {
            var downY = 0f
            var downX = 0f
            var initialY = 0
            view.setOnTouchListener { v, event ->
                when (event.actionMasked) {
                    android.view.MotionEvent.ACTION_DOWN -> { downX = event.rawX; downY = event.rawY; initialY = edgeY; true }
                    android.view.MotionEvent.ACTION_MOVE -> {
                        val limit = (resources.displayMetrics.heightPixels - dp(90)).coerceAtLeast(0) / 2
                        edgeY = (initialY + (event.rawY - downY).toInt()).coerceIn(-limit, limit)
                        leftEdge = event.rawX < resources.displayMetrics.widthPixels / 2
                        params.gravity = (if (leftEdge) Gravity.LEFT else Gravity.RIGHT) or Gravity.CENTER_VERTICAL
                        params.y = edgeY
                        manager.updateViewLayout(v, params)
                        true
                    }
                    android.view.MotionEvent.ACTION_UP -> {
                        if (kotlin.math.abs(event.rawY-downY) < dp(6) && kotlin.math.abs(event.rawX-downX) < dp(6)) v.performClick()
                        true
                    }
                    else -> false
                }
            }
        }
        val previous = bubble
        if (previous != null) {
            try { manager.removeView(previous) } catch (_: Exception) {}
        }
        bubble = view
        try {
            manager.addView(view, params)
        } catch (_: Exception) {
            bubble = null
            stopSelf()
        }
    }

    private fun buildCollapsed(): TextView = TextView(this).apply {
        text = "≋"
        textSize = 28f
        setTextColor(0xFFFFFFFF.toInt())
        gravity = Gravity.CENTER
        background = circle(0xFF009D98.toInt())
        elevation = dp(8).toFloat()
        contentDescription = sessionTitle
        setOnClickListener {
            expanded = true
            render()
        }
    }

    private fun buildExpanded(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setPadding(dp(3), dp(4), dp(3), dp(4))
        background = GradientDrawable().apply {
            setColor(0xDDF1FFFF.toInt())
            cornerRadius = dp(28).toFloat()
            setStroke(dp(1), 0xCCFFFFFF.toInt())
        }
        elevation = dp(10).toFloat()
        addView(control("↗", 0xFF007C80.toInt()) { launchFlutterAction("open", 74) })
        addView(control("×", 0xFFE56B72.toInt()) {
            expanded = false
            render()
        })
        addView(control(if (micEnabled) "🎙" else "🎤", 0xFF46C879.toInt()) {
            // The session publishes its confirmed microphone state.
            launchFlutterAction("toggleMic", 72)
        })
        addView(control("■", 0xFFE56B72.toInt()) {
            launchFlutterAction("stop", 73)
            removeBubble()
            stopSelf()
        })
    }

    private fun launchFlutterAction(action: String, requestCode: Int) {
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra("wave_translation_overlay_action", action)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val pending = PendingIntent.getActivity(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        try { pending.send() } catch (_: Exception) {}
    }

    private fun removeBubble() {
        val current = bubble ?: return
        try { windowManager?.removeView(current) } catch (_: Exception) {}
        bubble = null
    }

    override fun onDestroy() {
        removeBubble()
        windowManager = null
        super.onDestroy()
    }
}
