package com.x10think.wave

import android.app.Service
import android.content.Context
import android.content.res.Configuration
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.provider.Settings

/** Keeps an accepted one-to-one WAVE Call visible and alive while the app is backgrounded. */
class WaveCallForegroundService : Service() {
    companion object {
        const val ACTION_START = "com.x10think.wave.CALL_FOREGROUND_START"
        const val ACTION_STOP = "com.x10think.wave.CALL_FOREGROUND_STOP"
        const val ACTION_SHOW_OVERLAY = "com.x10think.wave.CALL_SHOW_FLOATING_CONTROLS"
        const val ACTION_HIDE_OVERLAY = "com.x10think.wave.CALL_HIDE_FLOATING_CONTROLS"
        const val ACTION_UPDATE_CALL = "com.x10think.wave.CALL_UPDATE_FLOATING_CONTROLS"
        @Volatile var instance: WaveCallForegroundService? = null
            private set
    }

    private var callId = ""
    private var caller = "WAVE User"
    private var startedAt = System.currentTimeMillis()
    private var muted = false
    private var speaker = true
    private var foregroundStarted = false
    private var overlay: WaveFloatingOverlayController? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        overlay = WaveFloatingOverlayController(this, ::handleOverlayAction)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                overlay?.hide()
                if (callId.isBlank()) callId = getSharedPreferences("wave_active_call", Context.MODE_PRIVATE)
                    .getString("callId", "").orEmpty()
                if (callId.isNotBlank()) WaveCallNotifications.cancel(this, callId)
                getSharedPreferences("wave_active_call", Context.MODE_PRIVATE).edit().clear().apply()
                stopForeground(STOP_FOREGROUND_REMOVE)
                foregroundStarted = false
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SHOW_OVERLAY -> {
                showCallOverlay()
                return START_NOT_STICKY
            }
            ACTION_HIDE_OVERLAY -> {
                overlay?.hideForForeground()
                return START_NOT_STICKY
            }
            ACTION_UPDATE_CALL -> {
                muted = intent.getBooleanExtra("muted", muted)
                speaker = intent.getBooleanExtra("speaker", speaker)
                caller = intent.getStringExtra("caller") ?: caller
                startedAt = intent.getLongExtra("startedAt", startedAt)
                val callPrefs = getSharedPreferences("wave_active_call", Context.MODE_PRIVATE)
                if (callId.isBlank()) callId = callPrefs.getString("callId", "").orEmpty()
                if (callId.isNotBlank() && WaveCallNotifications.hasPermission(this) &&
                    checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
                    val notification = WaveCallNotifications.buildOngoingNotification(this, callId, caller, startedAt)
                    if (!foregroundStarted) {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                startForeground(WaveCallNotifications.callNotificationId(callId), notification,
                                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
                            } else startForeground(WaveCallNotifications.callNotificationId(callId), notification)
                            foregroundStarted = true
                        } catch (_: Exception) {}
                    } else {
                        WaveCallNotifications.showOngoing(this, callId, caller, startedAt)
                    }
                }
                callPrefs.edit().putBoolean("muted", muted).putBoolean("speaker", speaker).apply()
                showCallOverlayIfVisible()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                callId = intent.getStringExtra("callId").orEmpty()
                caller = intent.getStringExtra("caller") ?: "WAVE User"
                startedAt = intent.getLongExtra("startedAt", System.currentTimeMillis())
                if (callId.isBlank() || !WaveCallNotifications.hasPermission(this) ||
                    checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                getSharedPreferences("wave_active_call", Context.MODE_PRIVATE).edit()
                    .putBoolean("active", true)
                    .putString("callId", callId)
                    .putString("caller", caller)
                    .putLong("startedAt", startedAt)
                    .putBoolean("muted", muted)
                    .putBoolean("speaker", speaker)
                    .apply()
                val notification = WaveCallNotifications.buildOngoingNotification(this, callId, caller, startedAt)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        startForeground(
                            WaveCallNotifications.callNotificationId(callId),
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                        )
                    } else startForeground(WaveCallNotifications.callNotificationId(callId), notification)
                    foregroundStarted = true
                } catch (_: SecurityException) {
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    manager.notify(WaveCallNotifications.callNotificationId(callId), notification)
                    stopSelf()
                } catch (_: Exception) {
                    stopSelf()
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun showCallOverlay() {
        if (!Settings.canDrawOverlays(this) || callId.isBlank()) return
        overlay?.showCall(caller, startedAt, muted, speaker)
    }

    private fun showCallOverlayIfVisible() {
        val floating = getSharedPreferences("wave_floating_controls", Context.MODE_PRIVATE)
        if (floating.getBoolean("visible", false) && floating.getString("activeFeature", "") == "call") {
            showCallOverlay()
        }
    }

    private fun handleOverlayAction(action: String, value: Int) {
        val intent = Intent(this, MainActivity::class.java).apply {
            putExtra("wave_call_id", callId)
            putExtra("wave_call_action", when (action) {
                "call_toggle_mute" -> "toggleMute"
                "call_toggle_speaker" -> "toggleSpeaker"
                else -> "end"
            })
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        try { startActivity(intent) } catch (_: Exception) {}
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        overlay?.onConfigurationChanged()
    }

    override fun onDestroy() {
        overlay?.release()
        overlay = null
        foregroundStarted = false
        instance = null
        super.onDestroy()
    }
}
